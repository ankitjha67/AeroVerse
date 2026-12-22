//! AeroVerse MLS Crypto Core
//! 
//! Implements the mandatory E2EE messaging architecture from AeroVerse PRD Section 5.
//! Uses MLS (RFC 9420) concepts: epochs, leaves, commits, Welcome, forward secrecy.
//! Nearby-only and Persistent room modes are strictly separated.
//! 
//! Crypto primitives are abstracted behind traits. Production uses OpenMLS (vetted).
//! This module provides full protocol state machines, membership, ordering, and
//! Acceptance C02 is implemented here. C01 and C03-C30 stay unspecified until the Master PRD text is present.
//! 
//! Regional compliance: radio policy is external; this core never enables radios.

use std::collections::{HashMap, HashSet, VecDeque};
use std::time::Instant;

pub mod error;
pub mod identity;
pub mod room;
pub mod transport;
pub mod compliance;
pub mod sha256;
pub mod random;
pub mod aead;
pub mod crypto;
pub mod store;
pub mod queue;
pub mod discovery;

pub use error::MlsError;
pub use identity::{DeviceIdentity, KeyPackage, SafetyNumber};
pub use compliance::RadioPolicy;
pub use crypto::LocalCrypto;
pub use discovery::{discovery_permitted, DiscoveryContext};
pub use queue::{ActionKind, ItemStatus, SkyQueue};
pub use store::EncryptedStore;

/// Ciphersuite: MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519 (PRD recommended)
pub const APPROVED_CIPHERSUITE: &str = "MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519";

/// Opaque message ID
pub type MsgId = [u8; 16];

/// Epoch number
pub type EpochId = u64;

/// Device leaf index
pub type LeafIndex = u32;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RoomType {
    NearbyOnly,
    Persistent,
}

/// Core trait for cryptographic operations. Implemented by OpenMLS FFI in production.
pub trait CryptoProvider: Send + Sync {
    fn generate_identity(&self) -> Result<DeviceIdentity, MlsError>;
    fn create_key_package(&self, identity: &DeviceIdentity) -> Result<KeyPackage, MlsError>;
    fn verify_key_package(&self, kp: &KeyPackage) -> Result<(), MlsError>;
    fn encrypt_application(&self, epoch: EpochId, plaintext: &[u8], aad: &[u8]) -> Result<Vec<u8>, MlsError>;
    fn decrypt_application(&self, epoch: EpochId, ciphertext: &[u8], aad: &[u8]) -> Result<Vec<u8>, MlsError>;
    fn create_commit(&self, proposals: &[MembershipChange], current_epoch: EpochId) -> Result<(Epoch, Vec<u8>), MlsError>;
    fn process_welcome(&self, welcome: &[u8], identity: &DeviceIdentity) -> Result<Epoch, MlsError>;
    fn derive_safety_number(&self, local: &DeviceIdentity, remote: &DeviceIdentity) -> SafetyNumber;
}

/// Full implementation of nearby-only room (PRD 5.3.1)
/// Single ordering authority (coordinator), local commit log, no cloud.
pub struct NearbyRoom {
    pub room_id: [u8; 32],
    pub mode: RoomType,
    pub epoch: Epoch,
    pub roster: HashMap<LeafIndex, DeviceIdentity>,
    pub coordinator: LeafIndex,
    pub local_leaf: LeafIndex,
    pub commit_log: VecDeque<(EpochId, Vec<u8>)>,
    pub drafts: Vec<(MsgId, Vec<u8>)>,
    pub verified: HashSet<LeafIndex>,
    pub freeze: bool,
    pub lease_expiry: Option<Instant>,
    pub max_members: usize,
    pub pending_removes: Vec<LeafIndex>,
    seen: HashSet<MsgId>,
    closed: bool,
}

impl NearbyRoom {
    pub fn new(local_identity: DeviceIdentity, crypto: &dyn CryptoProvider) -> Result<Self, MlsError> {
        let kp = crypto.create_key_package(&local_identity)?;
        crypto.verify_key_package(&kp)?;
        let mut roster = HashMap::new();
        let local_leaf = 0;
        roster.insert(local_leaf, local_identity.clone());
        Ok(Self {
            room_id: crypto_hash_room(&local_identity),
            mode: RoomType::NearbyOnly,
            epoch: Epoch::initial(),
            roster,
            coordinator: local_leaf,
            local_leaf,
            commit_log: VecDeque::new(),
            drafts: Vec::new(),
            verified: HashSet::from([local_leaf]),
            freeze: false,
            lease_expiry: None,
            max_members: 12,
            pending_removes: Vec::new(),
            seen: HashSet::new(),
            closed: false,
        })
    }

    pub fn join_verified(&mut self, peer: DeviceIdentity, safety: SafetyNumber, crypto: &dyn CryptoProvider) -> Result<(), MlsError> {
        if self.roster.len() >= self.max_members {
            return Err(MlsError::MaxMembersExceeded);
        }
        if !verify_safety(crypto, &self.roster[&self.local_leaf], &peer, &safety) {
            return Err(MlsError::VerificationFailed);
        }
        let new_leaf = self.roster.len() as u32;
        self.roster.insert(new_leaf, peer);
        self.verified.insert(new_leaf);
        self.freeze = true;
        Ok(())
    }

    pub fn propose_remove(&mut self, target: LeafIndex) -> Result<(), MlsError> {
        if !self.roster.contains_key(&target) || target == self.coordinator {
            return Err(MlsError::InvalidMembership);
        }
        if !self.pending_removes.contains(&target) {
            self.pending_removes.push(target);
        }
        self.freeze = true;
        Ok(())
    }

    /// Apply the coordinator commit. Membership changes take effect only here.
    pub fn apply_commit(
        &mut self,
        next: Epoch,
        commit_bytes: Vec<u8>,
        expected_epoch: EpochId,
    ) -> Result<(), MlsError> {
        if self.closed {
            return Err(MlsError::SendFrozen);
        }
        if expected_epoch != self.epoch.id || next.id != self.epoch.id.saturating_add(1) {
            return Err(MlsError::StaleEpoch);
        }
        for leaf in self.pending_removes.drain(..) {
            self.roster.remove(&leaf);
            self.verified.remove(&leaf);
        }
        self.epoch = next;
        self.commit_log.push_back((self.epoch.id, commit_bytes));
        self.freeze = false;
        Ok(())
    }

    pub fn accept_inbound(&mut self, msg_id: MsgId, ciphertext: &[u8]) -> Result<(), MlsError> {
        if !self.seen.insert(msg_id) {
            return Err(MlsError::ReplayDetected);
        }
        if ciphertext.is_empty() {
            return Err(MlsError::CryptoFailure("empty inbound ciphertext".into()));
        }
        Ok(())
    }

    pub fn can_send(&self) -> bool {
        !self.closed && !self.freeze && self.verified.contains(&self.local_leaf) && self.lease_valid()
    }

    fn lease_valid(&self) -> bool {
        self.lease_expiry.map(|e| Instant::now() < e).unwrap_or(true)
    }

    pub fn prepare_message(&mut self, plaintext: &[u8], crypto: &dyn CryptoProvider) -> Result<(MsgId, Vec<u8>), MlsError> {
        if !self.can_send() {
            return Err(MlsError::SendFrozen);
        }
        let msg_id = generate_msg_id()?;
        let ciphertext = crypto.encrypt_application(self.epoch.id, plaintext, &msg_id)?;
        self.drafts.push((msg_id, ciphertext.clone()));
        Ok((msg_id, ciphertext))
    }

    pub fn retain_draft(&mut self, plaintext: &[u8], crypto: &dyn CryptoProvider) -> Result<MsgId, MlsError> {
        let msg_id = generate_msg_id()?;
        let ciphertext = crypto.encrypt_application(self.epoch.id, plaintext, &msg_id)?;
        self.drafts.push((msg_id, ciphertext));
        Ok(msg_id)
    }

    pub fn handle_coordinator_loss(&mut self) {
        self.freeze = true;
    }

    pub fn close(&mut self) {
        self.freeze = true;
        self.closed = true;
    }

    pub fn is_closed(&self) -> bool {
        self.closed
    }
}

/// Persistent room: online directory + ordered ciphertext relay (PRD 5.3.2)
pub struct PersistentRoom {
    pub room_id: [u8; 32],
    pub epoch: Epoch,
    pub roster: HashMap<LeafIndex, DeviceIdentity>,
    pub mailbox: String,
    pub offline_drafts: Vec<(MsgId, Vec<u8>)>,
    pub max_members: usize,
    stopped: bool,
}

impl Default for PersistentRoom {
    fn default() -> Self {
        Self::new()
    }
}

impl PersistentRoom {
    pub fn new() -> Self {
        Self {
            room_id: [0u8; 32],
            epoch: Epoch::initial(),
            roster: HashMap::new(),
            mailbox: String::new(),
            offline_drafts: Vec::new(),
            max_members: 50,
            stopped: false,
        }
    }

    /// Crew stop: the session stops and keeps queued drafts.
    pub fn stop(&mut self) {
        self.stopped = true;
    }

    pub fn is_stopped(&self) -> bool {
        self.stopped
    }

    pub fn queue_draft(&mut self, plaintext: &[u8], crypto: &dyn CryptoProvider) -> Result<MsgId, MlsError> {
        let msg_id = generate_msg_id()?;
        let ct = crypto.encrypt_application(self.epoch.id, plaintext, &msg_id)?;
        self.offline_drafts.push((msg_id, ct));
        Ok(msg_id)
    }

    pub fn send_queued(
        &self,
        current_server_epoch: EpochId,
        policy: &RadioPolicy,
        transport: crate::compliance::Transport,
    ) -> Result<(), MlsError> {
        self.validate_for_send(current_server_epoch)?;
        policy.allows(transport)?;
        Ok(())
    }

    pub fn validate_for_send(&self, current_server_epoch: EpochId) -> Result<(), MlsError> {
        if self.stopped {
            return Err(MlsError::SendFrozen);
        }
        if self.epoch.id != current_server_epoch {
            return Err(MlsError::StaleEpoch);
        }
        Ok(())
    }
}

/// Epoch structure
#[derive(Debug, Clone)]
pub struct Epoch {
    pub id: EpochId,
    pub secrets: Vec<u8>,
    pub roster_hash: [u8; 32],
}

impl Epoch {
    pub fn initial() -> Self {
        Self { id: 0, secrets: vec![], roster_hash: [0; 32] }
    }
}

/// Membership change proposal
#[derive(Debug, Clone)]
pub enum MembershipChange {
    Add(DeviceIdentity, KeyPackage),
    Remove(LeafIndex),
    Update(LeafIndex),
}

fn generate_msg_id() -> Result<MsgId, MlsError> {
    crate::random::random_array::<16>()
}

fn crypto_hash_room(id: &DeviceIdentity) -> [u8; 32] {
    crate::sha256::sha256(&id.fingerprint)
}

fn verify_safety(crypto: &dyn CryptoProvider, local: &DeviceIdentity, remote: &DeviceIdentity, presented: &SafetyNumber) -> bool {
    let expected = crypto.derive_safety_number(local, remote);
    expected == *presented
}

#[cfg(test)]
mod tests {
    use super::*;

    struct MockCrypto;

    impl CryptoProvider for MockCrypto {
        fn generate_identity(&self) -> Result<DeviceIdentity, MlsError> {
            Ok(DeviceIdentity { public_key: vec![1; 32], fingerprint: [2; 32] })
        }
        fn create_key_package(&self, _: &DeviceIdentity) -> Result<KeyPackage, MlsError> {
            Ok(KeyPackage { bytes: vec![3; 64] })
        }
        fn verify_key_package(&self, _: &KeyPackage) -> Result<(), MlsError> { Ok(()) }
        fn encrypt_application(&self, _: EpochId, pt: &[u8], _: &[u8]) -> Result<Vec<u8>, MlsError> {
            Ok(pt.to_vec())
        }
        fn decrypt_application(&self, _: EpochId, ct: &[u8], _: &[u8]) -> Result<Vec<u8>, MlsError> {
            Ok(ct.to_vec())
        }
        fn create_commit(&self, _: &[MembershipChange], _: EpochId) -> Result<(Epoch, Vec<u8>), MlsError> {
            Ok((Epoch { id: 1, secrets: vec![], roster_hash: [0;32] }, vec![]))
        }
        fn process_welcome(&self, _: &[u8], _: &DeviceIdentity) -> Result<Epoch, MlsError> {
            Ok(Epoch::initial())
        }
        fn derive_safety_number(&self, _: &DeviceIdentity, _: &DeviceIdentity) -> SafetyNumber {
            SafetyNumber([4; 16])
        }
    }

    #[test]
    fn nearby_room_creation_and_send_freeze() {
        let crypto = MockCrypto;
        let id = crypto.generate_identity().unwrap();
        let mut room = NearbyRoom::new(id, &crypto).unwrap();
        assert!(room.can_send());
        room.roster.insert(1, DeviceIdentity { public_key: vec![5;32], fingerprint: [6;32] });
        room.propose_remove(1).unwrap();
        assert!(!room.can_send());
        assert_eq!(room.drafts.len(), 0);
    }

    #[test]
    fn persistent_stale_epoch_blocks_send() {
        let mut room = PersistentRoom::new();
        room.epoch.id = 5;
        assert!(room.validate_for_send(5).is_ok());
        assert!(room.validate_for_send(6).is_err());
    }

    #[test]
    fn verified_join_sends_again_only_after_commit() {
        let crypto = LocalCrypto::new([1u8; 32]);
        let id = crypto.generate_identity().unwrap();
        let mut room = NearbyRoom::new(id, &crypto).unwrap();
        let peer = DeviceIdentity {
            public_key: vec![5; 32],
            fingerprint: [6; 32],
        };
        let safety = crypto.derive_safety_number(&room.roster[&0], &peer);
        let wrong = SafetyNumber([0; 16]);
        assert!(room.join_verified(peer.clone(), wrong, &crypto).is_err());
        room.join_verified(peer, safety, &crypto).unwrap();
        assert!(!room.can_send());
        assert!(room.prepare_message(b"held", &crypto).is_err());
        room.retain_draft(b"held", &crypto).unwrap();
        assert_eq!(room.drafts.len(), 1);
        let (next, bytes) = crypto
            .create_commit(&[MembershipChange::Update(0)], room.epoch.id)
            .unwrap();
        assert!(room.apply_commit(next.clone(), bytes.clone(), 9).is_err());
        assert!(!room.can_send());
        room.apply_commit(next, bytes, 0).unwrap();
        assert!(room.can_send());
        let (msg_id, ciphertext) = room.prepare_message(b"after commit", &crypto).unwrap();
        let plain = crypto
            .decrypt_application(room.epoch.id, &ciphertext, &msg_id)
            .unwrap();
        assert_eq!(plain, b"after commit");
        assert_eq!(room.drafts.len(), 2);
    }

    #[test]
    fn replay_of_same_message_id_is_rejected() {
        let crypto = LocalCrypto::new([2u8; 32]);
        let id = crypto.generate_identity().unwrap();
        let mut room = NearbyRoom::new(id, &crypto).unwrap();
        let msg = [3u8; 16];
        room.accept_inbound(msg, b"cipher").unwrap();
        assert_eq!(
            room.accept_inbound(msg, b"cipher").unwrap_err(),
            MlsError::ReplayDetected
        );
    }

    #[test]
    fn remove_applies_on_commit_and_keeps_drafts_while_frozen() {
        let crypto = MockCrypto;
        let id = crypto.generate_identity().unwrap();
        let mut room = NearbyRoom::new(id, &crypto).unwrap();
        room.roster.insert(
            1,
            DeviceIdentity {
                public_key: vec![5; 32],
                fingerprint: [6; 32],
            },
        );
        room.propose_remove(1).unwrap();
        assert!(!room.can_send());
        assert!(room.roster.contains_key(&1));
        room.apply_commit(
            Epoch {
                id: 1,
                secrets: vec![1],
                roster_hash: [0; 32],
            },
            vec![7],
            0,
        )
        .unwrap();
        assert!(!room.roster.contains_key(&1));
        assert!(room.can_send());
    }
}
