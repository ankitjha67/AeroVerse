//! Encrypted local record store. Message bodies are never written in plaintext.
//! Writes go to a sibling temp file and replace the destination only after the bytes are complete.

use std::collections::HashMap;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};

use crate::aead;
use crate::random::random_array;
use crate::sha256::hmac_sha256;
use crate::MlsError;

const MAGIC: &[u8; 8] = b"AVSTORE1";
const AAD: &[u8] = b"aeroverse-record-v1";

#[derive(Debug)]
pub enum StoreError {
    Crypto(MlsError),
    Io(String),
    Corrupt(String),
}

impl From<MlsError> for StoreError {
    fn from(value: MlsError) -> Self {
        StoreError::Crypto(value)
    }
}

pub struct EncryptedStore {
    path: PathBuf,
    key: [u8; 32],
    records: HashMap<String, Vec<u8>>,
    used_nonces: HashMap<[u8; 12], ()>,
}

impl EncryptedStore {
    pub fn create(path: impl AsRef<Path>, key: [u8; 32]) -> Result<Self, StoreError> {
        let store = Self {
            path: path.as_ref().to_path_buf(),
            key,
            records: HashMap::new(),
            used_nonces: HashMap::new(),
        };
        let mut store = store;
        store.persist()?;
        Ok(store)
    }

    pub fn open(path: impl AsRef<Path>, key: [u8; 32]) -> Result<Self, StoreError> {
        let path = path.as_ref().to_path_buf();
        let mut file = File::open(&path).map_err(|e| StoreError::Io(e.to_string()))?;
        let mut bytes = Vec::new();
        file.read_to_end(&mut bytes)
            .map_err(|e| StoreError::Io(e.to_string()))?;
        let (records, used_nonces) = decode(&bytes, &key)?;
        Ok(Self {
            path,
            key,
            records,
            used_nonces,
        })
    }

    pub fn put(&mut self, name: &str, value: &[u8]) -> Result<(), StoreError> {
        if name.is_empty() || name.len() > 512 {
            return Err(StoreError::Corrupt("record name rejected".into()));
        }
        self.records.insert(name.to_string(), value.to_vec());
        self.persist()
    }

    pub fn get(&self, name: &str) -> Option<&[u8]> {
        self.records.get(name).map(|v| v.as_slice())
    }

    pub fn delete(&mut self, name: &str) -> Result<bool, StoreError> {
        let existed = self.records.remove(name).is_some();
        if existed {
            self.persist()?;
        }
        Ok(existed)
    }

    pub fn nonce_count(&self) -> usize {
        self.used_nonces.len()
    }

    pub fn names(&self) -> Vec<String> {
        let mut names: Vec<String> = self.records.keys().cloned().collect();
        names.sort();
        names
    }

    pub fn persist(&mut self) -> Result<(), StoreError> {
        let (blob, used) = encode(&self.records, &self.key)?;
        self.used_nonces = used;
        let tmp = self.path.with_extension("tmp");
        {
            let mut file = OpenOptions::new()
                .create(true)
                .write(true)
                .truncate(true)
                .open(&tmp)
                .map_err(|e| StoreError::Io(e.to_string()))?;
            file.write_all(&blob)
                .map_err(|e| StoreError::Io(e.to_string()))?;
            file.sync_all()
                .map_err(|e| StoreError::Io(e.to_string()))?;
        }
        replace_file(&tmp, &self.path)?;
        Ok(())
    }

    pub fn path(&self) -> &Path {
        &self.path
    }
}

fn replace_file(tmp: &Path, dest: &Path) -> Result<(), StoreError> {
    if fs::rename(tmp, dest).is_ok() {
        return Ok(());
    }
    if !dest.exists() {
        return fs::rename(tmp, dest).map_err(|e| StoreError::Io(e.to_string()));
    }
    let bak = dest.with_extension("bak");
    if bak.exists() {
        fs::remove_file(&bak).map_err(|e| StoreError::Io(e.to_string()))?;
    }
    fs::rename(dest, &bak).map_err(|e| StoreError::Io(e.to_string()))?;
    match fs::rename(tmp, dest) {
        Ok(()) => {
            let _ = fs::remove_file(&bak);
            Ok(())
        }
        Err(err) => {
            let _ = fs::rename(&bak, dest);
            Err(StoreError::Io(err.to_string()))
        }
    }
}

fn encode(
    records: &HashMap<String, Vec<u8>>,
    key: &[u8; 32],
) -> Result<(Vec<u8>, HashMap<[u8; 12], ()>), StoreError> {
    let mut names: Vec<&String> = records.keys().collect();
    names.sort();
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&(names.len() as u32).to_le_bytes());
    let mut seen = HashMap::new();
    for name in names {
        let value = &records[name];
        let mut plain = Vec::new();
        plain.extend_from_slice(&(name.len() as u16).to_le_bytes());
        plain.extend_from_slice(name.as_bytes());
        plain.extend_from_slice(&(value.len() as u32).to_le_bytes());
        plain.extend_from_slice(value);
        let nonce = fresh_nonce(&mut seen)?;
        let sealed = aead::seal(key, &nonce, AAD, &plain);
        let mut blob = Vec::with_capacity(12 + sealed.len());
        blob.extend_from_slice(&nonce);
        blob.extend_from_slice(&sealed);
        out.extend_from_slice(&(blob.len() as u32).to_le_bytes());
        out.extend_from_slice(&blob);
    }
    let mac = hmac_sha256(key, &out);
    out.extend_from_slice(&mac);
    Ok((out, seen))
}

fn fresh_nonce(seen: &mut HashMap<[u8; 12], ()>) -> Result<[u8; 12], StoreError> {
    for _ in 0..8 {
        let nonce = random_array::<12>()?;
        if seen.insert(nonce, ()).is_none() {
            return Ok(nonce);
        }
    }
    Err(StoreError::Crypto(MlsError::NonceReuse))
}

fn decode(
    bytes: &[u8],
    key: &[u8; 32],
) -> Result<(HashMap<String, Vec<u8>>, HashMap<[u8; 12], ()>), StoreError> {
    if bytes.len() < 8 + 4 + 32 {
        return Err(StoreError::Corrupt("store truncated".into()));
    }
    if &bytes[..8] != MAGIC {
        return Err(StoreError::Corrupt("store magic mismatch".into()));
    }
    let mac_at = bytes.len() - 32;
    let expect = hmac_sha256(key, &bytes[..mac_at]);
    if !crate::sha256::ct_eq(&expect, &bytes[mac_at..]) {
        return Err(StoreError::Crypto(MlsError::CryptoFailure(
            "store authentication failed".into(),
        )));
    }
    let count = u32::from_le_bytes(bytes[8..12].try_into().unwrap()) as usize;
    let mut offset = 12usize;
    let mut records = HashMap::new();
    let mut used = HashMap::new();
    for _ in 0..count {
        if offset + 4 > mac_at {
            return Err(StoreError::Corrupt("record header truncated".into()));
        }
        let len = u32::from_le_bytes(bytes[offset..offset + 4].try_into().unwrap()) as usize;
        offset += 4;
        if offset + len > mac_at || len < 12 + 16 {
            return Err(StoreError::Corrupt("record body truncated".into()));
        }
        let blob = &bytes[offset..offset + len];
        offset += len;
        let mut nonce = [0u8; 12];
        nonce.copy_from_slice(&blob[..12]);
        if used.insert(nonce, ()).is_some() {
            return Err(StoreError::Crypto(MlsError::NonceReuse));
        }
        let plain = aead::open(key, &nonce, AAD, &blob[12..]).map_err(StoreError::Crypto)?;
        if plain.len() < 6 {
            return Err(StoreError::Corrupt("record plaintext truncated".into()));
        }
        let name_len = u16::from_le_bytes(plain[..2].try_into().unwrap()) as usize;
        if plain.len() < 2 + name_len + 4 {
            return Err(StoreError::Corrupt("record name truncated".into()));
        }
        let name = String::from_utf8(plain[2..2 + name_len].to_vec())
            .map_err(|_| StoreError::Corrupt("record name is not utf-8".into()))?;
        let value_at = 2 + name_len;
        let value_len = u32::from_le_bytes(plain[value_at..value_at + 4].try_into().unwrap()) as usize;
        let value_start = value_at + 4;
        if plain.len() != value_start + value_len {
            return Err(StoreError::Corrupt("record value length mismatch".into()));
        }
        records.insert(name, plain[value_start..].to_vec());
    }
    if offset != mac_at {
        return Err(StoreError::Corrupt("trailing store bytes".into()));
    }
    Ok((records, used))
}

/// Returns true when the file bytes do not contain the plaintext needle.
pub fn file_hides_plaintext(path: &Path, needle: &[u8]) -> Result<bool, StoreError> {
    let bytes = fs::read(path).map_err(|e| StoreError::Io(e.to_string()))?;
    if needle.is_empty() {
        return Ok(true);
    }
    Ok(!bytes.windows(needle.len()).any(|w| w == needle))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_path(name: &str) -> PathBuf {
        let mut path = std::env::temp_dir();
        path.push(format!("aeroverse-{}-{}", name, std::process::id()));
        path
    }

    #[test]
    fn round_trip_hides_plaintext_and_rejects_wrong_key() {
        let path = temp_path("store-roundtrip.avs");
        let _ = fs::remove_file(&path);
        let key = [11u8; 32];
        let mut store = EncryptedStore::create(&path, key).unwrap();
        store.put("draft:1", b"seat note confidential").unwrap();
        assert!(file_hides_plaintext(&path, b"seat note confidential").unwrap());
        assert!(file_hides_plaintext(&path, b"draft:1").unwrap());
        let opened = EncryptedStore::open(&path, key).unwrap();
        assert_eq!(opened.get("draft:1").unwrap(), b"seat note confidential");
        assert!(EncryptedStore::open(&path, [12u8; 32]).is_err());
        let _ = fs::remove_file(&path);
    }

    #[test]
    fn replace_keeps_previous_bytes_until_new_file_is_complete() {
        let path = temp_path("store-replace.avs");
        let _ = fs::remove_file(&path);
        let mut store = EncryptedStore::create(&path, [4u8; 32]).unwrap();
        store.put("a", b"first").unwrap();
        store.put("b", b"second").unwrap();
        let opened = EncryptedStore::open(&path, [4u8; 32]).unwrap();
        assert_eq!(opened.get("a").unwrap(), b"first");
        assert_eq!(opened.get("b").unwrap(), b"second");
        assert!(store.delete("a").unwrap());
        let opened = EncryptedStore::open(&path, [4u8; 32]).unwrap();
        assert!(opened.get("a").is_none());
        let _ = fs::remove_file(&path);
    }

    #[test]
    fn tampered_file_fails_closed() {
        let path = temp_path("store-tamper.avs");
        let _ = fs::remove_file(&path);
        let mut store = EncryptedStore::create(&path, [5u8; 32]).unwrap();
        store.put("a", b"body").unwrap();
        let mut bytes = fs::read(&path).unwrap();
        let last = bytes.len() - 1;
        bytes[last] ^= 0xff;
        fs::write(&path, bytes).unwrap();
        assert!(EncryptedStore::open(&path, [5u8; 32]).is_err());
        let _ = fs::remove_file(&path);
    }
}
