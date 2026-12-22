use std::fmt;

#[derive(Debug, PartialEq, Eq)]
pub enum MlsError {
    VerificationFailed,
    MaxMembersExceeded,
    InvalidMembership,
    SendFrozen,
    StaleEpoch,
    CryptoFailure(String),
    TransportDenied,
    RegionalRestriction(String),
    ReplayDetected,
    NonceReuse,
}

impl fmt::Display for MlsError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{:?}", self)
    }
}

impl std::error::Error for MlsError {}
