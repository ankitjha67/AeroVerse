"""Intelligent Flight Packs (P001). Signed, versioned, checksummed, atomic.

Partial content is not ready. A corrupt or unsigned update leaves the last valid pack.
"""

from dataclasses import dataclass
from typing import Dict, List, Optional, Callable
import hashlib
import hmac
import os
import shutil
import tempfile

# Local pinned root for pack authentication. Not a production publisher key.
PINNED_PACK_ROOT = b"aeroverse-local-pack-root-v1"
PINNED_KEY_ID = "local-root-v1"


@dataclass
class Asset:
    asset_id: str
    sha256: str
    size_bytes: int
    expiry: Optional[str]
    required: bool
    path: Optional[str] = None


@dataclass
class PackManifest:
    pack_id: str
    version: str
    schema_version: int
    signature_key_id: str
    assets: List[Asset]
    signature: str = ""


def canonical_manifest(manifest: PackManifest) -> bytes:
    parts = [
        manifest.pack_id,
        manifest.version,
        str(manifest.schema_version),
        manifest.signature_key_id,
    ]
    for asset in sorted(manifest.assets, key=lambda a: a.asset_id):
        parts.append(
            "|".join(
                [
                    asset.asset_id,
                    asset.sha256,
                    str(asset.size_bytes),
                    asset.expiry or "",
                    "1" if asset.required else "0",
                ]
            )
        )
    return "\n".join(parts).encode("utf-8")


def sign_manifest(manifest: PackManifest, root: bytes = PINNED_PACK_ROOT) -> str:
    return hmac.new(root, canonical_manifest(manifest), hashlib.sha256).hexdigest()


def free_bytes(path: str) -> int:
    return shutil.disk_usage(path).free


class OfflinePack:
    def __init__(
        self,
        manifest: PackManifest,
        storage_budget_bytes: int,
        storage_dir: Optional[str] = None,
        space_probe: Optional[Callable[[], int]] = None,
    ):
        self.manifest = manifest
        self.budget = storage_budget_bytes
        self.storage_dir = storage_dir or os.getcwd()
        self.space_probe = space_probe
        self.ready: Dict[str, bool] = {a.asset_id: False for a in manifest.assets}
        self.downloaded: Dict[str, bytes] = {}
        self.last_valid: Dict[str, bytes] = {}
        self.signature_ok = False
        self.quarantine: Dict[str, bytes] = {}

    def verify_signature(self, root: bytes = PINNED_PACK_ROOT) -> bool:
        if self.manifest.signature_key_id != PINNED_KEY_ID:
            self.signature_ok = False
            return False
        expected = sign_manifest(self.manifest, root)
        self.signature_ok = hmac.compare_digest(expected, self.manifest.signature or "")
        return self.signature_ok

    def reserve_space(self) -> bool:
        total = sum(a.size_bytes for a in self.manifest.assets)
        if total > self.budget:
            return False
        buffer = max(int(0.2 * total), 500 * 1024 * 1024)
        available = self.space_probe() if self.space_probe else free_bytes(self.storage_dir)
        return available > total + buffer

    def ingest_chunk(self, asset_id: str, data: bytes, expected_hash: str) -> bool:
        """Promote only a complete asset whose size and hash match."""
        if not self.signature_ok:
            return False
        asset = next((a for a in self.manifest.assets if a.asset_id == asset_id), None)
        if asset is None:
            return False
        if len(data) != asset.size_bytes:
            return False
        digest = hashlib.sha256(data).hexdigest()
        if digest != expected_hash or digest != asset.sha256:
            self.quarantine[asset_id] = data
            return False
        previous = self.downloaded.get(asset_id)
        if previous is not None and self.ready.get(asset_id):
            self.last_valid[asset_id] = previous
        self.downloaded[asset_id] = data
        self.ready[asset_id] = True
        self.last_valid[asset_id] = data
        return True

    def is_ready(self) -> bool:
        if not self.signature_ok:
            return False
        required = [a.asset_id for a in self.manifest.assets if a.required]
        return all(self.ready.get(aid, False) for aid in required)

    def delete_component(self, asset_id: str) -> int:
        if asset_id in self.downloaded:
            size = len(self.downloaded.pop(asset_id))
            self.ready[asset_id] = False
            return size
        return 0

    def write_atomic(self, asset_id: str, dest_dir: str) -> str:
        if not self.ready.get(asset_id) or asset_id not in self.downloaded:
            raise ValueError("asset is not ready")
        os.makedirs(dest_dir, exist_ok=True)
        target = os.path.join(dest_dir, asset_id)
        fd, tmp = tempfile.mkstemp(prefix="pack-", suffix=".tmp", dir=dest_dir)
        try:
            with os.fdopen(fd, "wb") as handle:
                handle.write(self.downloaded[asset_id])
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(tmp, target)
        except Exception:
            if os.path.exists(tmp):
                os.remove(tmp)
            raise
        return target
