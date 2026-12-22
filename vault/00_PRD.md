# AeroVerse living PRD

## Source limit

`aeroverse_project.zip` did not contain a Master PRD or the Offline Encrypted P2P Mesh research paper. This file records only what `README.md`, `docs/REGIONAL_COMPLIANCE.md`, and the current source state as requirements. Where those files name an acceptance id without defining it, the id stays unspecified.

If a later drop adds the Master PRD, that text overrides this file on conflict. Update this file in the same session. Do not silently expand scope.

## Product

AeroVerse is a local-first cabin app for travelers and crew-approved groups.

- Nearby-only rooms: one ordering authority, local commit log, no cloud.
- Persistent rooms: ordered ciphertext relay and an offline draft queue. A stale epoch blocks send.
- Flight context and signed offline packs are supporting domain modules, not a second product.
- The app is not a certified avionics system and not a safety-critical communications channel.

## MVP cutoff

A usable MVP is due before 23 December 2026.

MVP means all of the following are true on this machine, with named tests:

1. The baseline gaps in `vault/01_CONTEXT.md` are closed and re-tested.
2. An encrypted local store round-trips drafts and queue items, refuses a wrong key, and replaces files atomically.
3. SkyQueue will not transmit when `RadioPolicy` denies the transport, and it keeps the ciphertext.
4. A Flutter app defaults to India, requires explicit carrier confirmation, and shows a retained draft when radio policy denies send.
5. Every acceptance id that this PRD actually defines has a failing-then-passing test. Ids that this PRD marks unspecified are listed as open, not marked passed.

Out of MVP until a separate decision: OpenMLS integration, app-store submission, carrier legal certification, sub-GHz firmware, cloud accounts.

## Radio and compliance

From `docs/REGIONAL_COMPLIANCE.md`:

- Never automatically enable, switch, or probe radios.
- The user must confirm that the carrier permits the specific local transport for this flight.
- Default discovery radios stay off.
- If an adapter cannot guarantee radio restrictions, it stays disabled onboard.
- No continuous mesh forwarding by strangers. Designated participants only.
- Crew stop disables discovery and sessions immediately and retains encrypted drafts.
- India is the primary market. BLE and Wi-Fi in 2.4 GHz are the smartphone transports discussed there. Infrared is the optical short-range fallback. LoRa and amateur bands are not in the smartphone app.
- United States: unlicensed ISM use only in this design. No Part 97 encrypted amateur use.
- European Union: smartphone BLE and Wi-Fi only. Sub-GHz duty cycle is out of initial scope.
- Uncertain region or transport is denied.

## Acceptance ids that are sourced

| Id | Statement in the repo | Code status on 14 December 2026 |
| --- | --- | --- |
| C02 | Unpermitted radio: no scan and no transmission; retain the draft. Named in `docs/REGIONAL_COMPLIANCE.md`. | Implemented. Evidence is in `vault/02_TASKS.md` under AV-T01. |
| F001-A | Observed and estimated positions stay distinct. No upload without consent. Comment in `packages/domain/flight_context.py`. | Implemented, including cabin export that stays on the device and refuses without consent, entered observed samples that stay distinct from estimates, and a device last-known fix that is labeled by its age. Evidence is in `vault/02_TASKS.md` under AV-T02. |
| P001 | Packs are signed, versioned, checksummed, and atomic. Partial download is not ready. Corrupt chunk does not replace the last valid pack. Comment in `packages/domain/offline_pack.py`. | Implemented with a local HMAC signature. Evidence is in `vault/02_TASKS.md` under AV-T03. |

## Acceptance ids that are not sourced

`README.md` and `crates/mls_core/src/lib.rs` name C01-C30. The archive defines only C02 in prose. C01 and C03-C30 are unspecified. Do not invent their text in tests and call the suite complete.

When the Master PRD arrives, paste each criterion here before writing the matching test.

## Explicit non-goals for the current tree

- Automatic radio control.
- Stranger discovery, including any discovery where age is minor or unknown.
- Safety-of-flight messaging, aircraft telemetry claims, or unlabeled position estimates.
- A production claim that mock plaintext copy is MLS or OpenMLS.
