# Regional Compliance for AeroVerse Transports

Source: AeroVerse PRD §3.1 and Offline Encrypted P2P Mesh Communications research (late 2026).

## Core Rules (MUST)

- Never automatically enable, switch, or probe radios.
- User must explicitly confirm that the carrier permits the specific local transport for this flight.
- Default radios for discovery disabled.
- If transport adapter cannot guarantee radio restrictions, disable it onboard.
- No continuous mesh forwarding by strangers. Designated participant only.
- Crew stop command disables discovery and sessions immediately; retain encrypted drafts.
- No communication is safety-critical. Crew instructions always prevail.

## India (Primary Market)

- BLE (2.4 GHz) and Wi-Fi (2.4 GHz) are license-exempt under WPC rules (GSR 1047(E) for 2.4–2.4835 GHz; 865–867 MHz LoRa capped at 1 W but not used in smartphone app).
- Bitchat was removed from Indian app stores in October 2026 after protests and code-level takedown attempts. AeroVerse must not market as a general mesh/protest tool.
- Encryption is prohibited on amateur radio frequencies. Do not use or encourage ham bands.
- App must provide clear consent, no stranger discovery for children, and offline-first without requiring internet for core.
- IR (infrared) is optical short-range, generally permissible for line-of-sight device-to-device when BLE/WiFi restricted.

## United States

- FCC Part 15 for ISM (902–928 MHz, 2.4 GHz). Encryption lawful on unlicensed bands.
- Amateur radio (Part 97) prohibits encryption that obscures meaning.

## European Union

- EU868 strict 1% duty cycle for sub-GHz. Smartphone BLE/WiFi unaffected.
- Firmware must throttle airtime if any sub-GHz used (not in initial smartphone scope).

## Implementation

See `crates/mls_core/src/compliance.rs` `RadioPolicy::allows()`.
Fail closed on uncertainty. All transports require:
1. OS radio already enabled by user
2. Explicit user confirmation of carrier permission
3. Crew/operator permission state
4. Not in prohibited airplane mode without confirmation

Acceptance: C02 (unpermitted radio → no scan/transmission, retain draft).
