"""Compliance checks that Python can own, plus the radio rule documented for C02.

Radio authorization itself is executed by crates/mls_core. These tests cover
the domain rules that sit beside that policy.
"""

from datetime import datetime, timedelta, timezone
from pathlib import Path

import flight_context
import offline_pack
from flight_context import FlightContext, FlightLeg, PositionSource
from offline_pack import Asset, OfflinePack, PackManifest, PINNED_KEY_ID, sign_manifest


def _leg(origin="DEL", destination="BOM"):
    start = datetime(2026, 12, 14, 6, 0, tzinfo=timezone.utc)
    return FlightLeg(
        "AI",
        "AI101",
        origin,
        destination,
        start,
        start + timedelta(hours=2),
    )


def test_f001a_estimate_is_between_airports_and_not_zero():
    ctx = FlightContext(_leg())
    now = datetime(2026, 12, 14, 7, 0, tzinfo=timezone.utc)
    sample = ctx.current_position(now)
    assert sample.source == PositionSource.ESTIMATED
    assert sample.source != PositionSource.OBSERVED
    assert (sample.lat, sample.lon) != (0, 0)
    assert 19.0 < sample.lat < 28.7
    assert 72.0 < sample.lon < 78.0


def test_f001a_observed_stays_observed_and_is_not_mutated():
    ctx = FlightContext(_leg())
    stamp = datetime.now(timezone.utc)
    assert ctx.add_observed(28.55, 77.10, 12.0, 200.0, timestamp=stamp)
    sample = ctx.current_position(stamp + timedelta(seconds=5))
    assert sample.source == PositionSource.OBSERVED
    assert ctx.samples[-1].source == PositionSource.OBSERVED
    stale = ctx.current_position(stamp + timedelta(seconds=45))
    assert stale.source == PositionSource.ESTIMATED
    assert ctx.samples[-1].source == PositionSource.OBSERVED


def test_f001a_unknown_airport_is_unknown_not_an_estimate():
    ctx = FlightContext(_leg("ZZZ", "YYY"))
    sample = ctx.current_position(datetime(2026, 12, 14, 7, 0, tzinfo=timezone.utc))
    assert sample.source == PositionSource.UNKNOWN
    assert sample.source != PositionSource.ESTIMATED


def test_f001a_export_requires_consent():
    ctx = FlightContext(_leg())
    assert ctx.export_position(False) is None
    exported = ctx.export_position(True, datetime(2026, 12, 14, 7, 0, tzinfo=timezone.utc))
    assert exported is not None
    assert exported.source == PositionSource.ESTIMATED


def test_implausible_jump_is_not_stored_as_observed():
    ctx = FlightContext(_leg())
    stamp = datetime(2026, 12, 14, 6, 0, tzinfo=timezone.utc)
    assert ctx.add_observed(28.55, 77.10, 10.0, timestamp=stamp)
    assert not ctx.add_observed(12.99, 80.17, 10.0, timestamp=stamp + timedelta(seconds=2))
    assert len(ctx.samples) == 1
    assert ctx.samples[0].source == PositionSource.OBSERVED


def _manifest(payload: bytes, signature: str = "", key_id: str = PINNED_KEY_ID) -> PackManifest:
    digest = __import__("hashlib").sha256(payload).hexdigest()
    manifest = PackManifest(
        pack_id="del-bom",
        version="1",
        schema_version=1,
        signature_key_id=key_id,
        assets=[
            Asset("map.bin", digest, len(payload), None, True),
            Asset("notes.bin", digest, len(payload), None, False),
        ],
        signature=signature,
    )
    manifest.signature = signature or sign_manifest(manifest)
    return manifest


def test_p001_partial_and_corrupt_do_not_replace_last_valid(tmp_path: Path):
    payload = b"map-bytes-complete"
    pack = OfflinePack(_manifest(payload), storage_budget_bytes=10_000_000, storage_dir=str(tmp_path))
    assert pack.verify_signature()
    digest = pack.manifest.assets[0].sha256
    assert not pack.ingest_chunk("map.bin", payload[:4], digest)
    assert not pack.is_ready()
    assert pack.ingest_chunk("map.bin", payload, digest)
    assert pack.is_ready()
    assert not pack.ingest_chunk("map.bin", b"corrupt-not-the-same!!"[: len(payload)], digest)
    assert pack.downloaded["map.bin"] == payload
    assert pack.is_ready()


def test_p001_wrong_signature_rejects_ingest():
    payload = b"signed-pack"
    manifest = _manifest(payload)
    manifest.signature = "00" * 32
    pack = OfflinePack(manifest, storage_budget_bytes=10_000_000)
    assert not pack.verify_signature()
    assert not pack.ingest_chunk("map.bin", payload, manifest.assets[0].sha256)
    assert not pack.is_ready()


def test_p001_full_disk_and_budget_refuse_reservation(tmp_path: Path):
    payload = b"abc"
    pack = OfflinePack(
        _manifest(payload),
        storage_budget_bytes=10_000_000,
        storage_dir=str(tmp_path),
        space_probe=lambda: 1024,
    )
    assert pack.reserve_space() is False
    roomy = OfflinePack(
        _manifest(payload),
        storage_budget_bytes=10_000_000,
        storage_dir=str(tmp_path),
        space_probe=lambda: 2 * 1024 * 1024 * 1024,
    )
    assert roomy.reserve_space() is True
    tight = OfflinePack(_manifest(payload), storage_budget_bytes=1, storage_dir=str(tmp_path))
    assert tight.reserve_space() is False


def test_p001_reserve_space_works_on_this_host(tmp_path: Path):
    pack = OfflinePack(_manifest(b"abc"), storage_budget_bytes=10_000_000, storage_dir=str(tmp_path))
    assert isinstance(pack.reserve_space(), bool)
    assert offline_pack.free_bytes(str(tmp_path)) > 0


def test_p001_atomic_write_replaces_file(tmp_path: Path):
    payload = b"map-bytes-complete"
    pack = OfflinePack(_manifest(payload), storage_budget_bytes=10_000_000, storage_dir=str(tmp_path))
    assert pack.verify_signature()
    assert pack.ingest_chunk("map.bin", payload, pack.manifest.assets[0].sha256)
    written = pack.write_atomic("map.bin", str(tmp_path / "ready"))
    assert Path(written).read_bytes() == payload
    assert not list((tmp_path / "ready").glob("*.tmp"))


def test_p001_pack_file_round_trip_and_partial_is_incomplete():
    from pack_file import PackFileError, decode_pack_file, sample_pack_bytes

    payload = b"map-bytes-from-file"
    encoded = sample_pack_bytes(payload, version="2")
    manifest, assets = decode_pack_file(encoded)
    assert manifest.pack_id == "del-bom"
    assert manifest.version == "2"
    assert assets["map.bin"] == payload
    try:
        decode_pack_file(encoded[: len(encoded) - 3])
        raise AssertionError("partial pack file was accepted")
    except PackFileError as err:
        assert err.reason == "incomplete"


def test_p001_pack_file_rejects_path_name():
    from pack_file import PackFileError, encode_pack_file

    payload = b"abc"
    digest = __import__("hashlib").sha256(payload).hexdigest()
    manifest = PackManifest(
        pack_id="del-bom",
        version="2",
        schema_version=1,
        signature_key_id=PINNED_KEY_ID,
        assets=[Asset("../map.bin", digest, len(payload), None, True)],
        signature="00" * 32,
    )
    encoded = encode_pack_file(manifest, {"map.bin": payload})
    from pack_file import decode_pack_file

    try:
        decode_pack_file(encoded)
        raise AssertionError("unsafe asset name was accepted")
    except PackFileError as err:
        assert err.reason == "malformed"


def test_compliance_source_still_requires_fail_closed_radio():
    text = Path(__file__).resolve().parents[1].joinpath("crates", "mls_core", "src", "compliance.rs").read_text(encoding="utf-8")
    assert "user_confirmed_carrier_permit" in text
    assert "NearbyConnections" in text
    assert flight_context.PositionSource.ESTIMATED.value == "estimated"
