//! Transport authorization. Never auto-enable, switch, or probe radios.
//! A denied send keeps the draft. Success means authorized, not transmitted.

use crate::compliance::{RadioPolicy, Transport};
use crate::MlsError;

pub struct TransportAdapter {
    policy: RadioPolicy,
}

impl TransportAdapter {
    pub fn new(policy: RadioPolicy) -> Self {
        Self { policy }
    }

    pub fn policy(&self) -> &RadioPolicy {
        &self.policy
    }

    pub fn set_policy(&mut self, policy: RadioPolicy) {
        self.policy = policy;
    }

    pub fn send_ciphertext(&self, transport: Transport, payload: &[u8]) -> Result<(), MlsError> {
        self.policy.allows(transport)?;
        if payload.len() > 16 * 1024 {
            return Err(MlsError::CryptoFailure("Payload too large".into()));
        }
        Ok(())
    }

    /// Authorize a scan. Does not start, enable, or probe a radio.
    pub fn authorize_scan(&self, transport: Transport) -> Result<(), MlsError> {
        if !self.policy.discovery_allowed() && transport == Transport::BleGatt {
            self.policy.allows(transport)?;
            return Err(MlsError::TransportDenied);
        }
        self.policy.allows(transport)
    }

    /// Keep the draft whether the send is authorized or denied.
    pub fn send_or_retain(
        &self,
        transport: Transport,
        msg_id: [u8; 16],
        payload: &[u8],
        drafts: &mut Vec<([u8; 16], Vec<u8>)>,
    ) -> Result<(), MlsError> {
        if !drafts.iter().any(|(id, _)| id == &msg_id) {
            drafts.push((msg_id, payload.to_vec()));
        }
        self.send_ciphertext(transport, payload)
    }

    /// Crew stop clears crew permission. Drafts are left untouched.
    pub fn crew_stop(&mut self, drafts: &[([u8; 16], Vec<u8>)]) {
        self.policy.crew_permission = false;
        debug_assert!(drafts.iter().all(|(_, bytes)| !bytes.is_empty()) || drafts.is_empty());
    }

    /// Crew stop for sessions: clears crew permission, closes the nearby room,
    /// stops the persistent session, and keeps every draft.
    pub fn crew_stop_sessions(
        &mut self,
        nearby: Option<&mut crate::NearbyRoom>,
        persistent: Option<&mut crate::PersistentRoom>,
    ) {
        self.policy.crew_permission = false;
        if let Some(room) = nearby {
            room.close();
        }
        if let Some(room) = persistent {
            room.stop();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::compliance::Region;

    #[test]
    fn c02_unpermitted_radio_does_not_scan_and_retains_draft() {
        let adapter = TransportAdapter::new(RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: false,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        });
        let mut drafts = Vec::new();
        let id = [1u8; 16];
        let err = adapter
            .send_or_retain(Transport::BleGatt, id, b"retained-draft", &mut drafts)
            .unwrap_err();
        assert!(matches!(err, MlsError::TransportDenied));
        assert!(adapter.authorize_scan(Transport::BleGatt).is_err());
        assert_eq!(drafts.len(), 1);
        assert_eq!(drafts[0].1, b"retained-draft");
    }

    #[test]
    fn crew_stop_denies_later_send_and_keeps_draft() {
        let mut adapter = TransportAdapter::new(RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        });
        let mut drafts = vec![([2u8; 16], b"crew-draft".to_vec())];
        adapter.crew_stop(&drafts);
        assert!(adapter
            .send_or_retain(Transport::BleGatt, [2u8; 16], b"crew-draft", &mut drafts)
            .is_err());
        assert_eq!(drafts[0].1, b"crew-draft");
    }

    #[test]
    fn crew_stop_sessions_closes_rooms_and_keeps_drafts() {
        use crate::crypto::LocalCrypto;
        use crate::{CryptoProvider, NearbyRoom, PersistentRoom};

        let crypto = LocalCrypto::new([9u8; 32]);
        let identity = crypto.generate_identity().unwrap();
        let mut nearby = NearbyRoom::new(identity, &crypto).unwrap();
        nearby.retain_draft(b"nearby-draft", &crypto).unwrap();
        let mut persistent = PersistentRoom::new();
        persistent.queue_draft(b"persistent-draft", &crypto).unwrap();
        let mut adapter = TransportAdapter::new(RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        });
        assert!(nearby.can_send());
        assert!(persistent.validate_for_send(0).is_ok());
        adapter.crew_stop_sessions(Some(&mut nearby), Some(&mut persistent));
        assert!(!adapter.policy().crew_permission);
        assert!(nearby.is_closed());
        assert!(!nearby.can_send());
        assert!(persistent.is_stopped());
        assert_eq!(persistent.validate_for_send(0).unwrap_err(), MlsError::SendFrozen);
        assert_eq!(nearby.drafts.len(), 1);
        assert_eq!(persistent.offline_drafts.len(), 1);
        assert!(adapter.send_ciphertext(Transport::BleGatt, b"x").is_err());
    }
}
