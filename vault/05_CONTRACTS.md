# AeroVerse contracts

Current types only. No HTTP API exists. If this file and `vault/04_ARCHITECTURE.md` disagree, this file wins.

## RadioPolicy (`crates/mls_core/src/compliance.rs`)

Fields: `region`, `user_confirmed_carrier_permit`, `os_radio_enabled`, `crew_permission`, `airplane_mode`.

`allows(transport) -> Result<(), MlsError>`:

- Airplane mode and `crew_permission == false` returns `TransportDenied`.
- Missing carrier confirmation returns `TransportDenied`.
- `os_radio_enabled == false` returns `TransportDenied`.
- India: `BleGatt`, `WifiLocal`, `WifiAware`, and `Infrared` return `Ok` after the gates above. Other transports return `RegionalRestriction`.
- United States: `BleGatt` and `WifiLocal` return `Ok` after the gates. Other transports, including `Infrared` and `WifiAware`, return `RegionalRestriction` in the current code. Do not widen this without a PRD line.
- European Union: `BleGatt`, `WifiLocal`, `WifiAware`, and `Infrared` are allowed after the gates. `NearbyConnections` is denied.
- `NearbyConnections` is denied in every region.
- `crew_permission == false` returns `TransportDenied`.
- `Region::Other`: only `Transport::None` is allowed.
- `discovery_allowed` is `allows(BleGatt)` and `crew_permission`.
- `discovery_permitted` also requires a designated participant. Stranger discovery requires a known age of at least 18.

`TransportAdapter::send_ciphertext` returns `TransportDenied` or `RegionalRestriction` from policy, and `CryptoFailure("Payload too large")` when `payload.len() > 16 * 1024`. Success means authorized, not transmitted.

## Rooms

`NearbyRoom::can_send` is true only when not frozen, the local leaf is in `verified`, and the lease is absent or unexpired.

`NearbyRoom::prepare_message` returns `SendFrozen` when `can_send` is false. On success it appends `(msg_id, ciphertext)` to `drafts`.

`PersistentRoom::queue_draft` appends an encrypted draft and does not check epoch.

`PersistentRoom::validate_for_send(current_server_epoch)` returns `StaleEpoch` when `epoch.id` differs.

`MsgId` is 16 random bytes from the OS random source.

`apply_commit` requires `expected_epoch == epoch.id` and `next.id == epoch.id + 1`. A mismatch returns `StaleEpoch` and leaves the room frozen. A successful commit applies pending removals and clears the freeze.

`accept_inbound` returns `ReplayDetected` when the message id was already accepted.

`PersistentRoom::stop` marks the session stopped and keeps `offline_drafts`. `validate_for_send` returns `SendFrozen` for a stopped room before the epoch check. `TransportAdapter::crew_stop_sessions(nearby, persistent)` clears crew permission, closes the nearby room, and stops the persistent session. Drafts in both rooms are kept.

## CryptoProvider

Methods: `generate_identity`, `create_key_package`, `verify_key_package`, `encrypt_application`, `decrypt_application`, `create_commit`, `process_welcome`, `derive_safety_number`.

`LocalCrypto` is the library implementation. Ciphertext is 12-byte nonce, ChaCha20-Poly1305 ciphertext, and a 16-byte tag. The key is HMAC-SHA256 of the provider key and the epoch. AAD is the epoch bytes followed by the caller AAD. Ciphertext differs from plaintext. Decryption with the same epoch and AAD returns the plaintext. A wrong epoch, AAD, or key fails. Reusing a nonce returns `NonceReuse`.

`MockCrypto` remains only inside `lib.rs` tests and copies plaintext. It is not the library provider.

Approved ciphersuite string constant: `MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519`. No implementation of that suite is linked.

## Domain

`PositionSample.source` is `observed`, `estimated`, or `unknown`.

`FlightContext.add_observed` drops a sample when implied ground speed exceeds 1200 km/h. It returns nothing in that case. The dropped sample is not recorded as observed.

`OfflinePack.ingest_chunk` returns false on sha256 mismatch and must not mark the asset ready. `is_ready` is true only when every `required` asset is ready.

`reserve_space` compares free disk against asset bytes plus a buffer of `max(20% of total, 500 MiB)`, using `shutil.disk_usage`. It returns false when the total exceeds the storage budget.

`ingest_chunk` requires a verified signature, an exact size match, and a matching sha256. A failure leaves the previous ready bytes in place.

## Encrypted store

File magic is `AVSTORE1`. Each record is a length-prefixed blob: 12-byte nonce plus ChaCha20-Poly1305 ciphertext of the name and value, AAD `aeroverse-record-v1`. The file ends with HMAC-SHA256 of the preceding bytes. A wrong key or a changed byte fails open. Writes go to a temp path and replace the destination.

## SkyQueue

Items are stored under `queue:<id>`. Value layout: kind byte, transport byte, status byte, little-endian length, ciphertext.

`submit` is idempotent by id and keeps the first ciphertext. `SafetyCritical` and `StrangerRelay` return a rejection and are not stored. `execute` sets `Retained` and returns the policy error when the transport is denied. It sets `Authorized` when policy allows. Authorization is not a radio transmission.

## Flutter

The home screen is the chat list. Default region label is `Region: India`. Cabin controls open from `Cabin controls`. `Use India`, `Use United States`, `Use European Union`, and `Use other region` change the region and clear carrier confirmation. `Use other region` shows `Region: Other`. `Request send` uses the selected transport, which starts as Bluetooth. Denial text is `Send denied. Draft retained.` Crew stop marks authorized, frozen, and saved chat messages as `retained` and keeps their text.

Chats persist in `chats.avs` as nonce plus ChaCha20-Poly1305 ciphertext with AAD `chats`. A new session restores them and shows `Chats restored.` A wrong key or a changed byte shows `Stored chats could not be opened.` and opens no chats. `New chat` creates a direct chat or a group. `Send message` stores the text on this device. When radio policy denies the selected transport, the message stays and the thread shows `Send denied. Message retained.` with status `Retained`. An allowed send shows `Authorized` and does not claim delivery. A frozen nearby room stores status `Frozen`. Reply, star, pin, edit, forward, delete, and the reactions Agree, Thanks, and Noted stay local. Position share requires export consent. Attach file reads `outgoing.attach` from the store directory and rejects a missing or invalid file. `Retry retained` rechecks the selected transport. A denied retry shows `Send denied. Message retained.` and keeps status `Retained`. A frozen nearby room keeps status `Frozen` and shows `Send frozen. Message retained.` An allowed retry shows `Authorized for local send. Radio was not enabled by the app.` and marks those messages `Authorized`. A forward into a chat that is not open increases that chat's unread count. Opening the chat sets unread to 0. Carrier confirmation and the already-enabled statement apply only to the selected transport. A Bluetooth confirmation does not authorize Wi-Fi local, Wi-Fi Aware, or infrared. The confirmation switch reads `Carrier permits Bluetooth local send`, `Carrier permits Wi-Fi local send`, `Carrier permits Wi-Fi Aware send`, `Carrier permits Nearby Connections send`, or `Carrier permits infrared local send`. The radio switch reads `Bluetooth is already enabled on this device`, `Wi-Fi is already enabled on this device`, `Wi-Fi Aware is already enabled on this device`, `Nearby Connections is already available on this device`, or `Infrared is already available on this device`. Nearby Connections stays denied and keeps the draft.

Drafts persist under the process temp directory in `aeroverse-store/drafts.avs`, encrypted with a 32-byte key in `store.key`. On the Android debug build that directory is `code_cache/aeroverse-store`. A new session restores draft text and sets status `Stored drafts restored.` A file that fails authentication sets `Stored drafts could not be opened.` and does not invent drafts.

Selected transport is Bluetooth, Wi-Fi local, or infrared. `Request send` uses the selected transport.

`Show estimate` uses origin and destination airport codes. The cabin table has the same 52 airport reference points as `packages/domain/flight_context.py`. A known pair shows `Estimated position:` and states that the value is not an observed fix. An unknown airport shows `Position unknown.` Empty fields show `Enter origin and destination to estimate position.`

Observed samples are stored in `samples.avs` as nonce plus ChaCha20-Poly1305 ciphertext with AAD `samples`. A new session restores them and shows `Observed samples restored.` A wrong key or a changed byte shows `Stored observed samples could not be opened.` and opens no samples.

`Record observed position` stores an entered latitude, longitude, and accuracy. Out-of-range coordinates show `Observed position rejected. Coordinates are out of range.` An implausible jump shows `Observed position rejected. The jump is not plausible.` A valid sample shows `Observed position:` and states that the source is the entered fix. `Show current position` keeps a sample observed for 30 seconds, labels it estimated after 30 seconds, and after 120 seconds uses the schedule estimate or `Position unknown.`

`Use device location` asks for location permission only after that tap. It reads the newest last known location from GPS or network only when that provider is already enabled. It does not enable a provider or start location updates. Denied permission shows `Location permission was not granted. No observed position was recorded.` A missing fix, or a fix without accuracy, shows `No device location fix is available. No observed position was recorded.` A fix no older than 30 seconds shows `Observed position:` and `Source is the device fix.` A fix older than 30 seconds and no older than 120 seconds shows `Estimated position:` and `This is not an observed fix.` A fix older than 120 seconds shows `Device fix is older than 120 seconds. It is stored with its time and is not shown as observed.` A timestamp more than 30 seconds ahead of the device shows `Device location time is ahead of this device. No observed position was recorded.` Stored samples keep `source` as `entered` or `device`.

## What's below (user requested on 15 December 2026)

Reachable from `What's below` on the chat home app bar and on cabin controls. `Follow position` asks for location permission only after that tap, then listens on EventChannel `in.aeroverse.aeroverse/location_updates`. Android requests updates every 2 seconds only from GPS or network providers that are already enabled. It never enables a provider, switches a radio, or probes. No enabled provider gives error `no_provider` and the status `Location is off on this phone. AeroVerse does not turn it on. The flight plan estimate still works.` Denied permission gives `Location permission was not granted. The flight plan estimate still works.` A disabled provider emits `provider_disabled`. Cancel, leaving the page, app pause, and activity destroy remove the updates. Resume relistens only if the user was following and crew permission is on.

Fixes need accuracy. Fixes worse than 50 km are ignored. A fix that implies more than 1200 km/h from the last accepted fix is ignored. Older or equal timestamps are dropped. Speed and heading come from the device when present, otherwise from the last two accepted fixes. Live fixes stay in memory and are not written to disk.

Source labels: fix age 30 seconds or less is `Observed device fix from <provider>, <n> s old, accuracy <m> m.` Age above 30 and up to 120 seconds is `Last device fix ... This is not a current fix.` Older fixes fall back to the flight plan estimate, then to `Position unknown. Follow position or set a flight plan.` An estimate is never labeled observed.

Flight plan: origin and destination from the 52-airport table, takeoff `HH:MM` on the phone clock (12 hours or more in the future means yesterday), planned minutes 10 to 1200. The estimate interpolates the great circle by elapsed fraction and is labeled `Schedule estimate for <O> to <D>. ... This is not an observed fix.` The plan is stored in `flightplan.avs` with ChaCha20-Poly1305 and AAD `flightplan`. A tampered file shows `Stored flight plan could not be opened.` `Clear flight plan` deletes the file.

Places: `data/places/places_v1.csv` is canonical and `apps/mobile/assets/places_v1.csv` must be byte identical (pytest). Format `name|kind|region|country|lat|lon|radius_km|summary`. Kinds `city` and `landmark` use radius 0. Kinds `area` and `water` use an approximate radius above 0 and up to 2000 km and are shown under `Below you (approximate area)`. Names are unique. A malformed list fails closed. A valid `places.csv` asset in the installed signed pack replaces the built-in list. A malformed pack list falls back to the built-in list with `Pack places list rejected.` The view shows the nearest point place with distance and 8-point direction, containing areas, up to 6 places within 200 km, and up to 3 places within 400 km and 30 degrees of heading with minutes at the current speed when speed is at least 50 km/h.

Crew stop stops following with `Crew stop. Location following stopped.` While crew permission is off, `Follow position` is refused with `Crew stop is active. Location following is paused. The flight plan estimate still works.` The flight plan estimate uses no sensor and keeps working.

Offline map: What's below draws `assets/offline_map/offline_map.bin.gz` from Natural Earth 1:10m, public domain, and merges `assets/offline_map/world_places.tsv.gz` from GeoNames, CC BY 4.0, with the active places list. A worldwide place is skipped when the active list has the same name within 25 km. No map request uses the network, and no API key is used. The map binary starts with `AVOMAP01` and version 1. Damaged, unsupported, truncated, or trailing data is rejected. The map shows `Offline map. Map data: Natural Earth. Places: GeoNames, CC BY 4.0.` If the map cannot load, the page says `The offline map could not be loaded. The places list is still shown.` On iOS, `LocationBridge.swift` serves `in.aeroverse.aeroverse/location` and `in.aeroverse.aeroverse/location_updates` through CoreLocation. It compiled in the iOS release build of GitHub Actions CI run 51046969682 and has not been observed on an iPhone.

Flight path: while Follow position is on, each accepted device fix is added to the recorded path held in memory. Fixes ignored by validation are not added. Movement below 20 m does not add a point. More than 10 minutes between recorded fixes, stopping, or suspending in the background marks the next point as the start of a new segment, and distance across that break is excluded. Above 20,000 points the path is thinned while keeping segment starts. The map draws the path in amber and the flight plan route in cyan. `Clear flight path` requires confirmation. The path is not written to disk.

`Export position` requires `I consent to export this position`. Without consent it shows `Position export needs consent. Nothing was exported.` and writes no file. With consent, a known pair writes `position-export.txt` in the store directory with `source=estimated` and a note that the value is not an observed fix. The screen then shows `Position exported on this device. This is a schedule estimate, not an observed fix.` An unknown airport shows `Position unknown. Nothing was exported.`

Offline pack signatures are HMAC-SHA256 over the canonical manifest, using the local root `aeroverse-local-pack-root-v1` and key id `local-root-v1`. `Install signed pack` shows `Pack ready: del-bom version 1` and writes `map.bin`. `Try bad signature` shows `Pack signature rejected. Last valid pack remains.` `Try corrupt asset` shows `Pack asset rejected. Last valid pack remains.` Neither rejection replaces `map.bin`.

A pack file starts with `AVPACK1` and a newline, then a little-endian manifest length, the manifest lines, a little-endian asset count, and each asset as a little-endian name length, name, little-endian data length, and bytes. `Load pack file` reads `incoming.pack` from the store directory. A valid newer file shows `Pack ready: <pack id> version <version>` and writes the assets plus `pack.meta`. A bad signature, corrupt or missing required asset, truncated file, older version of the same pack, or expired asset leaves the last valid pack. Asset names are a single segment of letters, digits, dot, underscore, or hyphen. A new session restores `pack.meta` and the stored assets.

Nearby and persistent room state is stored in `rooms.avs` as nonce plus ChaCha20-Poly1305 ciphertext with AAD `rooms`. A new session restores the nearby epoch, member count, freeze, and the persistent epoch and queued drafts. A wrong key or a changed byte shows `Stored rooms could not be opened.` and opens no room. A restored frozen nearby room shows `Nearby room restored. Send is frozen. Epoch <n>. Members <n>.`

`Create nearby room` opens a local room at epoch 0 with one member and does not start a scan. The safety number is the first 16 bytes of SHA-256 over the two fingerprints in byte order, shown as hex. `Confirm participant` adds the participant only when the entered number matches, then freezes send. A wrong number shows `Safety number did not match. Participant was not added.` While frozen, `Request send` shows `Send frozen. Draft retained.` after radio policy allows. `Apply local commit` advances the epoch and clears the freeze. `Mark coordinator lost` freezes send and keeps drafts. `Remove participant` keeps the member until the local commit, freezes send, and shows `Participant removal pending. Room is frozen until the local commit. Members <n>.` A room with one member shows `No participant is available to remove.` After commit, the removed member is gone and the member count decreases. Pending removals persist in `rooms.avs`. A restored pending removal shows `Nearby room restored. Send is frozen.` and still applies on the next local commit. `Close nearby room` freezes and closes the room and shows `Nearby room closed. Drafts retained.` A closed room stays closed after restore. `Request send` then shows `Nearby room is closed. Draft retained.`, chat send and retry show `Nearby room is closed. Message retained.`, and `Apply local commit` shows `Nearby room is closed.` Airplane mode with crew permission off denies send and keeps the draft. Turning crew permission back on allows the confirmed transport. `Crew stop` clears crew permission, closes an open nearby room, stops an open persistent session, marks queue and chat messages retained, and keeps drafts. While crew stop is active, `Create nearby room` and `Create persistent room` are refused. A stopped persistent room keeps queued drafts and shows `Persistent session stopped. Draft retained.` on send. Closed nearby and stopped persistent state restore from `rooms.avs`. `Remove member` removes a named group member. Removing `You` shows `The local member stays in the group.`

Nearby relay: a device joins a room from `More` > `Nearby relay` with a room name and a code of at least 12 characters. A code with fewer than 6 different characters, or made only of consecutive characters, is refused. The room key is derived from the name and code. Frames start with `AVRL3` and carry room id, two 16 byte fields of random bytes, hop count, creation and expiry times, and a nonce. They encrypt text, sender name, time, the Ed25519 public key, the Ed25519 signature, the message id `mid`, and the sender id `sid` with ChaCha20-Poly1305 using the full header as associated data. Frames that start with `AVRL1` or `AVRL2` are rejected. Seen messages are tracked per room until they expire and are stored with their expiry in `relay.avs`. Stored frames record their sender id for blocking and individual conversation checks. Incoming frames are processed in order. A joined room accepts at most 600 incoming packets per minute, each sender at most 60 new messages per minute, and at most 600 frames wait for processing. The signature covers the room id, message id, sender id, creation and expiry times, public key, text, sender name, and message time, each length-prefixed, and excludes the hop count so forwarding keeps the original signature. The sender id must equal the first 16 bytes of SHA-256 of the public key. Unsigned `AVRL1` frames are rejected. The signing seed is stored in encrypted `relay.avs`. In an individual conversation, messages from a sender wait until the user approves that sender, and after approval messages from other sender ids are ignored and not forwarded. Messages from blocked senders and messages for blocked conversations are ignored and not forwarded. A frame is accepted only for a joined room and only when it authenticates, has not expired, and has not been seen. An accepted frame with hops left is forwarded with one fewer hop. A frame for a room the device has not joined is ignored and is not forwarded, with `Ignored a message for a room this device has not joined. It was not forwarded.` Transmission uses UDP broadcast on Wi-Fi local port 47831 and requires the relay switch on and radio policy allowing Wi-Fi local. Denied policy shows `Relay is waiting. Wi-Fi local send is denied by radio policy. Stored messages are kept.` Crew stop shows `Crew stop. Relay stopped. Stored messages are kept.` Relay state is stored in `relay.avs` with AAD `relay`. After restart the relay stays off until the user turns it on. Outgoing room messages show `Sent to relay` when sent on the local link and `Retained` otherwise. Incoming messages show `Received`. These statuses are not delivery receipts. Relay text is limited to 700 bytes.

QR codes: a room QR code is `AVROOM1`, a newline, and JSON with `n` room name, `c` room code, and `k` equal to `group` or `direct`. A personal QR code is `AVUSER1`, a newline, and JSON with `n` person name, `r` individual conversation name, `c` conversation code, and `p` the owner's Ed25519 public key in hex. Payloads over 1200 bytes, codes that fail the room code rules, unknown types, and invalid public keys are rejected. Joined rooms store their code as `code` in encrypted `relay.avs`. The personal invitation is stored as `personalQr` in encrypted `profile.avs`. A shared card may contain the personal invitation as `qr`. A received card's personal QR code is shown only when `p` equals the public key that signed the card message and that signature was verified. Scanning asks for confirmation before joining, and joining uses the same guideline and code checks as manual joining.

Profile and user cards: `profile.avs` stores the local profile, including its private note, and the sender ids of received cards, encrypted with ChaCha20-Poly1305 and AAD `profile`. A shared card is a chat message that starts with `AVCARD1` and a newline, followed by JSON with name, bio, seat, flight number, origin, destination, languages, interests, home city, cabin status, travel purpose, and meal preference. The private note is not included. The encoded card is limited to 700 bytes. Seat numbers use a row from 1 to 999 and a letter from A to K. A card is sent only to a relay room joined on the device. Received cards are associated with the authenticated relay sender id, and the latest card from each sender in a room is shown.

Data export: `Export all chats and reports` calls `exportAllData` and saves the text through Android `ACTION_CREATE_DOCUMENT` under the name `aeroverse-data-<UTC timestamp>.txt`. The text includes all conversations, including archived conversations, relay sender signature details, all safety reports, and blocked and muted senders. It excludes attachment contents, profile photos, the store key, and the relay signing key. `Export chat` saves `aeroverse-chat-<title>.txt` through the same Android save dialog and no longer writes `chat-export.txt` in the app store.

Guidelines gate: `GuidelinesGate` in the `MaterialApp` builder replaces the navigator content with `GuidelinesRequiredPage` until `guidelinesAccepted` is true. Withdrawing acceptance restores that page. While acceptance is missing, the relay engine in `CabinSession` refuses to turn on and ignores incoming frames.

Network information: Android method `currentNetwork` on `in.aeroverse.aeroverse/relay` returns `ssid`, `ssidUnavailable`, `gateway`, `address`, and `connected` for the Wi-Fi network that does not have the VPN transport. It requires `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, and, for the network name, fine location permission. It does not scan for networks or change Wi-Fi. The participant list contains verified incoming senders whose room is still joined, excluding this device.

Safety and reports: `safety.avs` stores guideline acceptance and its time, blocked senders, muted senders, blocked conversations, sender information for relay messages, and reports, encrypted with ChaCha20-Poly1305 and AAD `safety`. Every app feature requires accepted guidelines through the guidelines gate. Joining a relay conversation, turning on relay, and sending or retrying relay messages require accepted guidelines. Sending more than 30 messages in one minute keeps later messages retained. A report records the reason, details, conversation, relay ids, sender id and name, message time and text, up to two messages before and after, whether the sender was blocked, the sender signing public key, signature, signed content, signed text, and verification result. The exported text ends with a SHA-256 checksum of that evidence. `Save report to file` writes the report through Android `ACTION_CREATE_DOCUMENT` to the location the user chooses.

Profile photo: `photo.avs` stores `{"jpeg": base64}` encrypted with ChaCha20-Poly1305 and AAD `photo`. Android method `prepareProfilePhoto` on `in.aeroverse.aeroverse/files` returns a JPEG whose longest side is at most 512 pixels and whose size is at most 150 KB. `pickFile` accepts `imagesOnly` to restrict the document picker to `image/*`. Chosen source files are limited to 15 MB. The photo is excluded from `AVCARD1` shared cards. Removing the photo or clearing the profile deletes `photo.avs`.

Encrypted store location on Android: `no_backup/aeroverse-store` in the app data directory. Files in the earlier `code_cache/aeroverse-store` are copied there once with their key and then removed.

Cabin Night appearance: background `#141516`, surfaces `#1C1D1F` and `#242527`, text `#F2F2F0`, accent `#D8C7A1`, outgoing bubble `#3A352B`. Typeface is bundled Figtree. The chat home bottom navigation labels are `Chats`, `What's below`, `Cabin controls`, and `Tools`. Conversation actions `Retry retained`, `Search`, and `Info` remain visible below the conversation title. Section headers are shown in sentence case.

`Create persistent room` starts at epoch 0. `Send persistent draft` compares the entered current room epoch with the local epoch. A mismatch shows `Stale epoch blocked the send. Draft retained.` `Prepare discovery token` does not scan. When discovery is closed it shows `Discovery stayed closed. No scan was started.` When discovery is allowed it shows a token and states that identity is omitted.

