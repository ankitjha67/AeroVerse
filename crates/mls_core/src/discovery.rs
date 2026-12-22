//! Discovery gates. Tokens are random and carry no PNR, seat, or identity.

use crate::compliance::RadioPolicy;
use crate::random::fill_random;
use crate::MlsError;

#[derive(Debug, Clone, Copy)]
pub struct DiscoveryContext {
    pub age_years: Option<u8>,
    pub stranger: bool,
    pub designated_participant: bool,
    pub mutual_consent: bool,
}

pub fn discovery_permitted(policy: &RadioPolicy, ctx: &DiscoveryContext) -> bool {
    if !policy.discovery_allowed() {
        return false;
    }
    if !ctx.designated_participant {
        return false;
    }
    if ctx.stranger {
        match ctx.age_years {
            Some(age) if age >= 18 => {}
            _ => return false,
        }
    }
    true
}

/// Ephemeral token. Identity is included only after mutual consent, and never here.
pub fn discovery_token() -> Result<[u8; 8], MlsError> {
    let mut token = [0u8; 8];
    fill_random(&mut token)?;
    Ok(token)
}

pub fn discovery_payload(ctx: &DiscoveryContext, identity_hint: &[u8]) -> Result<Vec<u8>, MlsError> {
    let token = discovery_token()?;
    let mut out = token.to_vec();
    if ctx.mutual_consent && !ctx.stranger {
        out.extend_from_slice(identity_hint);
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::compliance::Region;

    fn policy() -> RadioPolicy {
        RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        }
    }

    #[test]
    fn child_and_unknown_age_cannot_discover_strangers() {
        let child = DiscoveryContext {
            age_years: Some(12),
            stranger: true,
            designated_participant: true,
            mutual_consent: false,
        };
        let unknown = DiscoveryContext {
            age_years: None,
            stranger: true,
            designated_participant: true,
            mutual_consent: false,
        };
        let adult = DiscoveryContext {
            age_years: Some(34),
            stranger: true,
            designated_participant: true,
            mutual_consent: false,
        };
        assert!(!discovery_permitted(&policy(), &child));
        assert!(!discovery_permitted(&policy(), &unknown));
        assert!(discovery_permitted(&policy(), &adult));
    }

    #[test]
    fn payload_omits_identity_before_consent() {
        let ctx = DiscoveryContext {
            age_years: Some(40),
            stranger: false,
            designated_participant: true,
            mutual_consent: false,
        };
        let payload = discovery_payload(&ctx, b"PNRSECRET").unwrap();
        assert_eq!(payload.len(), 8);
        assert!(!payload.windows(9).any(|w| w == b"PNRSECRET"));
    }
}
