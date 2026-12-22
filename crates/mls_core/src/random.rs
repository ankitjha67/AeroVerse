//! OS randomness. Fail closed if the OS source is unavailable.

use crate::MlsError;

pub fn fill_random(buf: &mut [u8]) -> Result<(), MlsError> {
    if buf.is_empty() {
        return Ok(());
    }
    fill_os(buf)
}

#[cfg(windows)]
fn fill_os(buf: &mut [u8]) -> Result<(), MlsError> {
    #[link(name = "bcrypt")]
    extern "system" {
        fn BCryptGenRandom(
            algorithm: *mut core::ffi::c_void,
            buffer: *mut u8,
            length: u32,
            flags: u32,
        ) -> i32;
    }
    const BCRYPT_USE_SYSTEM_PREFERRED_RNG: u32 = 0x0000_0002;
    let mut offset = 0usize;
    while offset < buf.len() {
        let chunk = (buf.len() - offset).min(u32::MAX as usize) as u32;
        let status = unsafe {
            BCryptGenRandom(
                std::ptr::null_mut(),
                buf[offset..].as_mut_ptr(),
                chunk,
                BCRYPT_USE_SYSTEM_PREFERRED_RNG,
            )
        };
        if status != 0 {
            return Err(MlsError::CryptoFailure("OS random source failed".into()));
        }
        offset += chunk as usize;
    }
    Ok(())
}

#[cfg(not(windows))]
fn fill_os(buf: &mut [u8]) -> Result<(), MlsError> {
    use std::io::Read;
    let mut file = std::fs::File::open("/dev/urandom")
        .map_err(|_| MlsError::CryptoFailure("OS random source unavailable".into()))?;
    file.read_exact(buf)
        .map_err(|_| MlsError::CryptoFailure("OS random source failed".into()))
}

pub fn random_array<const N: usize>() -> Result<[u8; N], MlsError> {
    let mut out = [0u8; N];
    fill_random(&mut out)?;
    Ok(out)
}
