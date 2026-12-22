/// Device identity: generated locally, OS-backed key wrapping in production.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceIdentity {
    pub public_key: Vec<u8>, // Ed25519 + X25519
    pub fingerprint: [u8; 32],
}

/// Single-use KeyPackage, signed, expires, consumed.
#[derive(Debug, Clone)]
pub struct KeyPackage {
    pub bytes: Vec<u8>,
}

/// QR / safety number derived from both credential fingerprints.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SafetyNumber(pub [u8; 16]);

impl SafetyNumber {
    pub fn display(&self) -> String {
        // 60-digit or hex groups for user comparison
        hex::encode(&self.0) // hex crate not available; use simple
    }
}

// Minimal hex for display
mod hex {
    pub fn encode(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }
}
