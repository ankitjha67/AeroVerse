"""Pack file codec used when a pack arrives as bytes from outside the app.

Layout is AVPACK1, a length-prefixed manifest, then length-prefixed assets.
A truncated file is incomplete and must not replace the last valid pack.
"""

from __future__ import annotations

import struct
from typing import Dict, List, Tuple

from offline_pack import Asset, PackManifest

MAGIC = b"AVPACK1\n"
MAX_FILE_BYTES = 16 * 1024 * 1024
MAX_ASSET_BYTES = 8 * 1024 * 1024
MAX_ASSETS = 32


class PackFileError(ValueError):
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


def safe_asset_name(name: str) -> bool:
    if not name or len(name) > 64 or ".." in name:
        return False
    return all(ch.isalnum() or ch in "._-" for ch in name)


def encode_pack_file(manifest: PackManifest, assets: Dict[str, bytes]) -> bytes:
    lines: List[str] = [
        manifest.pack_id,
        manifest.version,
        str(manifest.schema_version),
        manifest.signature_key_id,
        manifest.signature,
        str(len(manifest.assets)),
    ]
    for asset in manifest.assets:
        lines.extend(
            [
                asset.asset_id,
                asset.sha256,
                str(asset.size_bytes),
                asset.expiry or "",
                "1" if asset.required else "0",
            ]
        )
    manifest_bytes = ("\n".join(lines) + "\n").encode("utf-8")
    parts = [MAGIC, struct.pack("<I", len(manifest_bytes)), manifest_bytes]
    names = sorted(assets)
    parts.append(struct.pack("<I", len(names)))
    for name in names:
        name_bytes = name.encode("utf-8")
        data = assets[name]
        parts.append(struct.pack("<H", len(name_bytes)))
        parts.append(name_bytes)
        parts.append(struct.pack("<I", len(data)))
        parts.append(data)
    return b"".join(parts)


def _take(buf: bytes, offset: int, count: int) -> Tuple[bytes, int]:
    if count < 0 or offset + count > len(buf):
        raise PackFileError("incomplete")
    return buf[offset : offset + count], offset + count


def decode_pack_file(data: bytes) -> Tuple[PackManifest, Dict[str, bytes]]:
    if len(data) > MAX_FILE_BYTES:
        raise PackFileError("too-large")
    if len(data) < 8 or data[:8] != MAGIC:
        raise PackFileError("malformed")
    offset = 8
    raw, offset = _take(data, offset, 4)
    manifest_length = struct.unpack("<I", raw)[0]
    if manifest_length <= 0 or manifest_length > 64 * 1024:
        raise PackFileError("malformed")
    manifest_bytes, offset = _take(data, offset, manifest_length)
    lines = manifest_bytes.decode("utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    if len(lines) < 6:
        raise PackFileError("malformed")
    pack_id, version, schema_text, key_id, signature, count_text = lines[:6]
    try:
        schema_version = int(schema_text)
        asset_count = int(count_text)
    except ValueError as exc:
        raise PackFileError("malformed") from exc
    if (
        not pack_id
        or len(pack_id) > 64
        or asset_count < 1
        or asset_count > MAX_ASSETS
        or len(lines) != 6 + asset_count * 5
    ):
        raise PackFileError("malformed")
    assets_meta: List[Asset] = []
    seen = set()
    for index in range(asset_count):
        base = 6 + index * 5
        asset_id = lines[base]
        digest = lines[base + 1]
        try:
            size = int(lines[base + 2])
        except ValueError as exc:
            raise PackFileError("malformed") from exc
        expiry = lines[base + 3]
        required_flag = lines[base + 4]
        if (
            not safe_asset_name(asset_id)
            or asset_id in seen
            or len(digest) != 64
            or size < 0
            or size > MAX_ASSET_BYTES
            or required_flag not in ("0", "1")
        ):
            raise PackFileError("malformed")
        seen.add(asset_id)
        assets_meta.append(
            Asset(asset_id, digest, size, expiry or None, required_flag == "1")
        )
    raw, offset = _take(data, offset, 4)
    file_count = struct.unpack("<I", raw)[0]
    if file_count != asset_count:
        raise PackFileError("incomplete")
    payload: Dict[str, bytes] = {}
    for _ in range(file_count):
        raw, offset = _take(data, offset, 2)
        name_length = struct.unpack("<H", raw)[0]
        if name_length <= 0 or name_length > 64:
            raise PackFileError("malformed")
        name_bytes, offset = _take(data, offset, name_length)
        name = name_bytes.decode("utf-8")
        raw, offset = _take(data, offset, 4)
        data_length = struct.unpack("<I", raw)[0]
        if (
            not safe_asset_name(name)
            or data_length > MAX_ASSET_BYTES
            or name in payload
        ):
            raise PackFileError("malformed")
        if offset + data_length > len(data):
            raise PackFileError("incomplete")
        chunk, offset = _take(data, offset, data_length)
        payload[name] = chunk
    if offset != len(data):
        raise PackFileError("malformed")
    manifest = PackManifest(
        pack_id=pack_id,
        version=version,
        schema_version=schema_version,
        signature_key_id=key_id,
        assets=assets_meta,
        signature=signature,
    )
    return manifest, payload


def sample_pack_bytes(payload: bytes, version: str = "2", signature: str = "") -> bytes:
    import hashlib

    from offline_pack import PINNED_KEY_ID, sign_manifest

    digest = hashlib.sha256(payload).hexdigest()
    manifest = PackManifest(
        pack_id="del-bom",
        version=version,
        schema_version=1,
        signature_key_id=PINNED_KEY_ID,
        assets=[Asset("map.bin", digest, len(payload), None, True)],
        signature=signature,
    )
    if not signature:
        manifest.signature = sign_manifest(manifest)
    return encode_pack_file(manifest, {"map.bin": payload})
