//! Regional and carrier compliance for radio transports.
//! Never auto-enable radios. User must confirm carrier permits specific transport.
//! Default deny if uncertain. No continuous mesh forwarding of strangers.

use super::MlsError;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Transport {
    BleGatt,
    WifiLocal,
    WifiAware,
    NearbyConnections,
    Infrared,
    None,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Region {
    India,
    UnitedStates,
    EuropeanUnion,
    Other,
}

#[derive(Debug, Clone)]
pub struct RadioPolicy {
    pub region: Region,
    pub user_confirmed_carrier_permit: bool,
    pub os_radio_enabled: bool,
    pub crew_permission: bool,
    pub airplane_mode: bool,
}

impl RadioPolicy {
    /// Check if a transport may be used. Fail closed.
    pub fn allows(&self, transport: Transport) -> Result<(), MlsError> {
        if transport == Transport::None {
            return Ok(());
        }
        if self.airplane_mode && !self.crew_permission {
            return Err(MlsError::TransportDenied);
        }
        if !self.user_confirmed_carrier_permit {
            return Err(MlsError::TransportDenied);
        }
        if !self.os_radio_enabled {
            return Err(MlsError::TransportDenied);
        }
        if !self.crew_permission {
            return Err(MlsError::TransportDenied);
        }
        if transport == Transport::NearbyConnections {
            return Err(MlsError::RegionalRestriction(
                "Nearby Connections is disabled because the adapter cannot guarantee radio restrictions".into(),
            ));
        }

        match (self.region, transport) {
            (Region::India, Transport::BleGatt)
            | (Region::India, Transport::WifiLocal)
            | (Region::India, Transport::WifiAware)
            | (Region::India, Transport::Infrared) => Ok(()),
            (Region::UnitedStates, Transport::BleGatt | Transport::WifiLocal) => Ok(()),
            (Region::EuropeanUnion, Transport::BleGatt)
            | (Region::EuropeanUnion, Transport::WifiLocal)
            | (Region::EuropeanUnion, Transport::WifiAware)
            | (Region::EuropeanUnion, Transport::Infrared) => Ok(()),
            _ => Err(MlsError::RegionalRestriction(
                "Transport not permitted or uncertain under regional spectrum rules".into(),
            )),
        }
    }

    /// Discovery requires an allowed BLE path and crew permission.
    /// Age and stranger rules are applied by `discovery::discovery_permitted`.
    pub fn discovery_allowed(&self) -> bool {
        self.allows(Transport::BleGatt).is_ok() && self.crew_permission
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn india(confirmed: bool) -> RadioPolicy {
        RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: confirmed,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: true,
        }
    }

    #[test]
    fn india_ble_requires_confirmation() {
        let policy = india(false);
        assert!(policy.allows(Transport::BleGatt).is_err());

        let ok = india(true);
        assert!(ok.allows(Transport::BleGatt).is_ok());
        assert!(ok.allows(Transport::Infrared).is_ok());
        assert!(ok.allows(Transport::NearbyConnections).is_err());
    }

    #[test]
    fn airplane_mode_without_crew_permission_denies() {
        let policy = RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: false,
            airplane_mode: true,
        };
        assert!(policy.allows(Transport::BleGatt).is_err());
        assert!(!policy.discovery_allowed());
    }

    #[test]
    fn eu_denies_nearby_connections_and_unknown_region_fails_closed() {
        let eu = RadioPolicy {
            region: Region::EuropeanUnion,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        };
        assert!(eu.allows(Transport::BleGatt).is_ok());
        assert!(eu.allows(Transport::NearbyConnections).is_err());
        let other = RadioPolicy {
            region: Region::Other,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        };
        assert!(other.allows(Transport::BleGatt).is_err());
        assert!(other.allows(Transport::None).is_ok());
    }

    #[test]
    fn us_allows_ble_and_wifi_only() {
        let us = RadioPolicy {
            region: Region::UnitedStates,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        };
        assert!(us.allows(Transport::BleGatt).is_ok());
        assert!(us.allows(Transport::WifiLocal).is_ok());
        assert!(us.allows(Transport::Infrared).is_err());
        assert!(us.allows(Transport::WifiAware).is_err());
    }
}
