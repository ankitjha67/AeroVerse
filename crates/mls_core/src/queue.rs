//! SkyQueue: offline action policy. Denied radio retains ciphertext.
//! Safety-critical and stranger-relay actions are rejected.

use crate::compliance::{RadioPolicy, Transport};
use crate::store::{EncryptedStore, StoreError};
use crate::MlsError;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActionKind {
    SendDraft = 1,
    SafetyCritical = 2,
    StrangerRelay = 3,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ItemStatus {
    Pending = 0,
    Retained = 1,
    Authorized = 2,
    Rejected = 3,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QueueItem {
    pub id: String,
    pub kind: ActionKind,
    pub transport: Transport,
    pub ciphertext: Vec<u8>,
    pub status: ItemStatus,
}

#[derive(Debug)]
pub enum QueueError {
    Store(StoreError),
    Policy(MlsError),
    Rejected(&'static str),
    Missing,
    Invalid,
}

impl From<StoreError> for QueueError {
    fn from(value: StoreError) -> Self {
        QueueError::Store(value)
    }
}

pub struct SkyQueue {
    items: Vec<QueueItem>,
}

impl SkyQueue {
    pub fn new() -> Self {
        Self { items: Vec::new() }
    }

    pub fn load(store: &EncryptedStore) -> Result<Self, QueueError> {
        let mut items = Vec::new();
        for name in store.names() {
            if let Some(id) = name.strip_prefix("queue:") {
                let raw = store.get(&name).ok_or(QueueError::Missing)?;
                items.push(decode_item(id, raw)?);
            }
        }
        items.sort_by(|a, b| a.id.cmp(&b.id));
        Ok(Self { items })
    }

    pub fn save(&self, store: &mut EncryptedStore) -> Result<(), QueueError> {
        let existing: Vec<String> = store
            .names()
            .into_iter()
            .filter(|n| n.starts_with("queue:"))
            .collect();
        for name in existing {
            store.delete(&name)?;
        }
        for item in &self.items {
            let key = format!("queue:{}", item.id);
            store.put(&key, &encode_item(item))?;
        }
        Ok(())
    }

    pub fn submit(
        &mut self,
        id: &str,
        kind: ActionKind,
        transport: Transport,
        ciphertext: &[u8],
    ) -> Result<&QueueItem, QueueError> {
        if id.is_empty() || id.len() > 128 || ciphertext.is_empty() {
            return Err(QueueError::Invalid);
        }
        if let Some(index) = self.items.iter().position(|item| item.id == id) {
            return Ok(&self.items[index]);
        }
        let status = match kind {
            ActionKind::SafetyCritical => {
                return Err(QueueError::Rejected("safety-critical action is not queued"));
            }
            ActionKind::StrangerRelay => {
                return Err(QueueError::Rejected("stranger relay is not queued"));
            }
            ActionKind::SendDraft => ItemStatus::Pending,
        };
        self.items.push(QueueItem {
            id: id.to_string(),
            kind,
            transport,
            ciphertext: ciphertext.to_vec(),
            status,
        });
        Ok(self.items.last().unwrap())
    }

    pub fn get(&self, id: &str) -> Option<&QueueItem> {
        self.items.iter().find(|item| item.id == id)
    }

    pub fn items(&self) -> &[QueueItem] {
        &self.items
    }

    pub fn execute(&mut self, id: &str, policy: &RadioPolicy) -> Result<ItemStatus, QueueError> {
        let index = self
            .items
            .iter()
            .position(|item| item.id == id)
            .ok_or(QueueError::Missing)?;
        if self.items[index].status == ItemStatus::Rejected {
            return Err(QueueError::Rejected("item was rejected"));
        }
        if matches!(
            self.items[index].kind,
            ActionKind::SafetyCritical | ActionKind::StrangerRelay
        ) {
            self.items[index].status = ItemStatus::Rejected;
            return Err(QueueError::Rejected("action kind is not allowed"));
        }
        let transport = self.items[index].transport;
        if let Err(err) = policy.allows(transport) {
            self.items[index].status = ItemStatus::Retained;
            return Err(QueueError::Policy(err));
        }
        self.items[index].status = ItemStatus::Authorized;
        Ok(ItemStatus::Authorized)
    }

    pub fn crew_stop(&mut self) {
        for item in &mut self.items {
            if item.status != ItemStatus::Rejected {
                item.status = ItemStatus::Retained;
            }
        }
    }
}

impl Default for SkyQueue {
    fn default() -> Self {
        Self::new()
    }
}

fn encode_item(item: &QueueItem) -> Vec<u8> {
    let mut out = Vec::new();
    out.push(item.kind as u8);
    out.push(transport_code(item.transport));
    out.push(item.status as u8);
    out.extend_from_slice(&(item.ciphertext.len() as u32).to_le_bytes());
    out.extend_from_slice(&item.ciphertext);
    out
}

fn decode_item(id: &str, raw: &[u8]) -> Result<QueueItem, QueueError> {
    if raw.len() < 7 {
        return Err(QueueError::Invalid);
    }
    let kind = match raw[0] {
        1 => ActionKind::SendDraft,
        2 => ActionKind::SafetyCritical,
        3 => ActionKind::StrangerRelay,
        _ => return Err(QueueError::Invalid),
    };
    let transport = transport_from(raw[1]).ok_or(QueueError::Invalid)?;
    let status = match raw[2] {
        0 => ItemStatus::Pending,
        1 => ItemStatus::Retained,
        2 => ItemStatus::Authorized,
        3 => ItemStatus::Rejected,
        _ => return Err(QueueError::Invalid),
    };
    let len = u32::from_le_bytes(raw[3..7].try_into().unwrap()) as usize;
    if raw.len() != 7 + len {
        return Err(QueueError::Invalid);
    }
    Ok(QueueItem {
        id: id.to_string(),
        kind,
        transport,
        ciphertext: raw[7..].to_vec(),
        status,
    })
}

fn transport_code(transport: Transport) -> u8 {
    match transport {
        Transport::BleGatt => 1,
        Transport::WifiLocal => 2,
        Transport::WifiAware => 3,
        Transport::NearbyConnections => 4,
        Transport::Infrared => 5,
        Transport::None => 0,
    }
}

fn transport_from(code: u8) -> Option<Transport> {
    Some(match code {
        1 => Transport::BleGatt,
        2 => Transport::WifiLocal,
        3 => Transport::WifiAware,
        4 => Transport::NearbyConnections,
        5 => Transport::Infrared,
        0 => Transport::None,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::compliance::Region;
    use crate::store::EncryptedStore;

    fn denied_india() -> RadioPolicy {
        RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: false,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        }
    }

    fn allowed_india() -> RadioPolicy {
        RadioPolicy {
            region: Region::India,
            user_confirmed_carrier_permit: true,
            os_radio_enabled: true,
            crew_permission: true,
            airplane_mode: false,
        }
    }

    #[test]
    fn denied_radio_retains_ciphertext_and_submit_is_idempotent() {
        let mut queue = SkyQueue::new();
        queue
            .submit("m1", ActionKind::SendDraft, Transport::BleGatt, b"cipher-body")
            .unwrap();
        queue
            .submit("m1", ActionKind::SendDraft, Transport::BleGatt, b"other")
            .unwrap();
        assert_eq!(queue.get("m1").unwrap().ciphertext, b"cipher-body");
        let err = queue.execute("m1", &denied_india()).unwrap_err();
        assert!(matches!(err, QueueError::Policy(_)));
        let item = queue.get("m1").unwrap();
        assert_eq!(item.status, ItemStatus::Retained);
        assert_eq!(item.ciphertext, b"cipher-body");
        assert_eq!(
            queue.execute("m1", &allowed_india()).unwrap(),
            ItemStatus::Authorized
        );
    }

    #[test]
    fn safety_and_stranger_relay_are_rejected() {
        let mut queue = SkyQueue::new();
        assert!(matches!(
            queue.submit("s", ActionKind::SafetyCritical, Transport::BleGatt, b"x"),
            Err(QueueError::Rejected(_))
        ));
        assert!(matches!(
            queue.submit("r", ActionKind::StrangerRelay, Transport::BleGatt, b"x"),
            Err(QueueError::Rejected(_))
        ));
        assert!(queue.get("s").is_none());
        assert!(queue.get("r").is_none());
    }

    #[test]
    fn queue_survives_encrypted_store_round_trip() {
        let mut path = std::env::temp_dir();
        path.push(format!("aeroverse-queue-{}.avs", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let mut store = EncryptedStore::create(&path, [6u8; 32]).unwrap();
        let mut queue = SkyQueue::new();
        queue
            .submit("q1", ActionKind::SendDraft, Transport::Infrared, b"kept-cipher")
            .unwrap();
        queue.execute("q1", &denied_india()).unwrap_err();
        queue.save(&mut store).unwrap();
        let opened = EncryptedStore::open(&path, [6u8; 32]).unwrap();
        let loaded = SkyQueue::load(&opened).unwrap();
        let item = loaded.get("q1").unwrap();
        assert_eq!(item.status, ItemStatus::Retained);
        assert_eq!(item.ciphertext, b"kept-cipher");
        assert!(crate::store::file_hides_plaintext(&path, b"kept-cipher").unwrap());
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn crew_stop_retains_items() {
        let mut queue = SkyQueue::new();
        queue
            .submit("c1", ActionKind::SendDraft, Transport::BleGatt, b"draft")
            .unwrap();
        queue.crew_stop();
        assert_eq!(queue.get("c1").unwrap().status, ItemStatus::Retained);
        assert_eq!(queue.get("c1").unwrap().ciphertext, b"draft");
    }
}
