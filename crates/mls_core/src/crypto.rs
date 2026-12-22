//! Local AEAD provider. This is authenticated encryption for the prototype.
//! It is not OpenMLS and does not claim the MLS ciphersuite is linked.

use std::collections::HashSet;
use std::sync::Mutex;

use crate::aead;
use crate::identity::{DeviceIdentity, KeyPackage, SafetyNumber};
use crate::random::random_array;
use crate::sha256::{hmac_sha256, sha256};
use crate::{CryptoProvider, Epoch, EpochId, MembershipChange, MlsError};

pub struct LocalCrypto {
    key: [u8; 32],
    used_nonces: Mutex<HashSet<[u8; 12]>>,
}

impl LocalCrypto {
    pub fn new(key: [u8; 32]) -> Self {
        Self {
            key,
            used_nonces: Mutex::new(HashSet::new()),
        }
    }

    pub fn generate() -> Result<Self, MlsError> {
        Ok(Self::new(random_array::<32>()?))
    }

    pub fn key(&self) -> [u8; 32] {
        self.key
    }

    fn epoch_key(&self, epoch: EpochId) -> [u8; 32] {
        hmac_sha256(&self.key, &epoch.to_le_bytes())
    }

    pub fn seal_with_nonce(
        &self,
        epoch: EpochId,
        nonce: [u8; 12],
        plaintext: &[u8],
        aad: &[u8],
    ) -> Result<Vec<u8>, MlsError> {
        let mut used = self
            .used_nonces
            .lock()
            .map_err(|_| MlsError::CryptoFailure("nonce lock poisoned".into()))?;
        if !used.insert(nonce) {
            return Err(MlsError::NonceReuse);
        }
        drop(used);
        let mut bound = Vec::with_capacity(8 + aad.len());
        bound.extend_from_slice(&epoch.to_le_bytes());
        bound.extend_from_slice(aad);
        let sealed = aead::seal(&self.epoch_key(epoch), &nonce, &bound, plaintext);
        let mut out = Vec::with_capacity(12 + sealed.len());
        out.extend_from_slice(&nonce);
        out.extend_from_slice(&sealed);
        Ok(out)
    }
}

impl CryptoProvider for LocalCrypto {
    fn generate_identity(&self) -> Result<DeviceIdentity, MlsError> {
        let public_key = random_array::<32>()?.to_vec();
        let fingerprint = sha256(&public_key);
        Ok(DeviceIdentity {
            public_key,
            fingerprint,
        })
    }

    fn create_key_package(&self, identity: &DeviceIdentity) -> Result<KeyPackage, MlsError> {
        let a = sha256(&identity.public_key);
        let b = hmac_sha256(&self.key, &identity.fingerprint);
        let mut bytes = Vec::with_capacity(64);
        bytes.extend_from_slice(&a);
        bytes.extend_from_slice(&b);
        Ok(KeyPackage { bytes })
    }

    fn verify_key_package(&self, kp: &KeyPackage) -> Result<(), MlsError> {
        if kp.bytes.len() < 32 {
            return Err(MlsError::CryptoFailure("key package too short".into()));
        }
        Ok(())
    }

    fn encrypt_application(
        &self,
        epoch: EpochId,
        plaintext: &[u8],
        aad: &[u8],
    ) -> Result<Vec<u8>, MlsError> {
        let nonce = random_array::<12>()?;
        self.seal_with_nonce(epoch, nonce, plaintext, aad)
    }

    fn decrypt_application(
        &self,
        epoch: EpochId,
        ciphertext: &[u8],
        aad: &[u8],
    ) -> Result<Vec<u8>, MlsError> {
        if ciphertext.len() < 12 + 16 {
            return Err(MlsError::CryptoFailure("ciphertext too short".into()));
        }
        let mut nonce = [0u8; 12];
        nonce.copy_from_slice(&ciphertext[..12]);
        let mut bound = Vec::with_capacity(8 + aad.len());
        bound.extend_from_slice(&epoch.to_le_bytes());
        bound.extend_from_slice(aad);
        aead::open(&self.epoch_key(epoch), &nonce, &bound, &ciphertext[12..])
    }

    fn create_commit(
        &self,
        proposals: &[MembershipChange],
        current_epoch: EpochId,
    ) -> Result<(Epoch, Vec<u8>), MlsError> {
        let mut material = Vec::new();
        material.extend_from_slice(&current_epoch.to_le_bytes());
        for change in proposals {
            match change {
                MembershipChange::Add(id, kp) => {
                    material.push(1);
                    material.extend_from_slice(&id.fingerprint);
                    material.extend_from_slice(&kp.bytes);
                }
                MembershipChange::Remove(leaf) => {
                    material.push(2);
                    material.extend_from_slice(&leaf.to_le_bytes());
                }
                MembershipChange::Update(leaf) => {
                    material.push(3);
                    material.extend_from_slice(&leaf.to_le_bytes());
                }
            }
        }
        let digest = hmac_sha256(&self.key, &material);
        let next = current_epoch.saturating_add(1);
        let epoch = Epoch {
            id: next,
            secrets: digest.to_vec(),
            roster_hash: sha256(&material),
        };
        let mut bytes = Vec::new();
        bytes.extend_from_slice(&next.to_le_bytes());
        bytes.extend_from_slice(&epoch.secrets);
        bytes.extend_from_slice(&epoch.roster_hash);
        Ok((epoch, bytes))
    }

    fn process_welcome(&self, welcome: &[u8], _identity: &DeviceIdentity) -> Result<Epoch, MlsError> {
        if welcome.len() != 8 + 32 + 32 {
            return Err(MlsError::CryptoFailure("welcome length rejected".into()));
        }
        let mut id_bytes = [0u8; 8];
        id_bytes.copy_from_slice(&welcome[..8]);
        let mut roster_hash = [0u8; 32];
        roster_hash.copy_from_slice(&welcome[40..72]);
        Ok(Epoch {
            id: u64::from_le_bytes(id_bytes),
            secrets: welcome[8..40].to_vec(),
            roster_hash,
        })
    }

    fn derive_safety_number(&self, local: &DeviceIdentity, remote: &DeviceIdentity) -> SafetyNumber {
        let (a, b) = if local.fingerprint <= remote.fingerprint {
            (local.fingerprint, remote.fingerprint)
        } else {
            (remote.fingerprint, local.fingerprint)
        };
        let mut both = [0u8; 64];
        both[..32].copy_from_slice(&a);
        both[32..].copy_from_slice(&b);
        let digest = sha256(&both);
        let mut out = [0u8; 16];
        out.copy_from_slice(&digest[..16]);
        SafetyNumber(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ciphertext_differs_and_round_trips() {
        let crypto = LocalCrypto::new([7u8; 32]);
        let pt = b"cabin draft";
        let ct = crypto.encrypt_application(1, pt, b"aad").unwrap();
        assert_ne!(&ct[12..12 + pt.len()], pt);
        let back = crypto.decrypt_application(1, &ct, b"aad").unwrap();
        assert_eq!(back, pt);
        assert!(crypto.decrypt_application(2, &ct, b"aad").is_err());
        assert!(crypto.decrypt_application(1, &ct, b"other").is_err());
        let other = LocalCrypto::new([8u8; 32]);
        assert!(other.decrypt_application(1, &ct, b"aad").is_err());
    }

    #[test]
    fn nonce_reuse_is_rejected() {
        let crypto = LocalCrypto::new([3u8; 32]);
        let nonce = [9u8; 12];
        crypto.seal_with_nonce(0, nonce, b"one", b"").unwrap();
        let err = crypto.seal_with_nonce(0, nonce, b"two", b"").unwrap_err();
        assert!(matches!(err, MlsError::NonceReuse));
    }
}
