# AeroVerse architecture

This describes the tree as it exists on 14 December 2026, plus the MVP boundaries that `vault/00_PRD.md` allows. It is not a claim that later boxes are built.

## Shape

```text
Flutter UI (apps/mobile)
    |
    v
Dart policy, draft store, and queue list
    |
    v
crates/mls_core          packages/domain
  rooms, policy, crypto    flight context, packs
    |
    v
Encrypted local store (crates/mls_core/src/store.rs)
```

The Flutter app does not call the Rust library. Both sides implement the same fail-closed rules and are tested separately. The cabin screen holds nearby and persistent room state in Dart and restores it from the encrypted `rooms.avs` file.

`mls_core` is the authority for room state and radio authorization. Domain modules do not enable radios. The Flutter app, when added, calls policy before any platform channel. A platform channel that cannot prove the radio is already user-enabled stays disabled.

There is no HTTP server in this repo.

## mls_core

- `src/lib.rs`: `NearbyRoom`, `PersistentRoom`, `Epoch`, `MembershipChange`, `CryptoProvider`.
- `src/compliance.rs`: `Region`, `Transport`, `RadioPolicy::allows`.
- `src/transport.rs`: `TransportAdapter::send_ciphertext` checks policy and a 16 KiB cap, then returns. It does not touch a radio.
- `src/identity.rs`: `DeviceIdentity`, `KeyPackage`, `SafetyNumber`.
- `src/error.rs`: protocol and policy errors, including variants nothing returns yet.
- `src/room.rs`: re-export only.

Crypto production path named in comments: OpenMLS behind `CryptoProvider`. Not linked. The only implementation is the in-test `MockCrypto`, which returns plaintext.

## Domain

- `FlightContext` stores samples and computes ground speed from two observed samples. Stale samples are supposed to become estimates. The estimate function does not interpolate the leg.
- `OfflinePack` verifies the local HMAC signature, checks size and sha256, and writes a ready asset atomically. A failed update keeps the last valid pack. The Flutter app can install the bundled sample or load `incoming.pack` through the same checks.

## MVP modules to add after the baseline is closed

1. Local store: encrypt records with an authenticated cipher, bind a nonce to each record, refuse nonce reuse, open only with the right key, write via temp file and replace.
2. SkyQueue: persist actions in that store. Evaluate `RadioPolicy` at execution time. Denied radio retains the item. Safety-critical and stranger-relay actions are rejected, not stored as pending sends.
3. Flutter app under `apps/mobile`: India default, confirmation controls, draft screen, queue screen, crew stop. No control that toggles a system radio.

## Milestones

| Id | Meaning | State |
| --- | --- | --- |
| M0 | Baseline rooms, policy, domain files | Closed by M1. |
| M1 | Baseline closed | Verified. See AV-T00 in `vault/02_TASKS.md`. |
| M2 | Encrypted local store | Verified. See AV-T04. |
| M3 | SkyQueue | Verified. See AV-T05. |
| M4 | Flutter consent and retention flow | Verified by widget tests. See AV-T06. |
| M5 | Sourced C01-C30 tests | C02 verified. Other ids blocked on missing criterion text. |

## Decisions

- No new crate download until a session proves network and records the pinned version. The 14 December 2026 `cargo test --offline` run is the reference.
- Pure Rust AEAD is acceptable for M1 if test vectors pass. That still is not an OpenMLS claim.
- India is the default region in any new UI.
- Age unknown fails closed for stranger discovery.
