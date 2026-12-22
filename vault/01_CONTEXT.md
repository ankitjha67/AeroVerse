# AeroVerse engineering context

Live status for `E:\Python\AeroVerse\aeroverse`. Update this file when implementation or verification changes.

## Snapshot (14 December 2026, after the MVP slice)

- No Git metadata. `git status` fails with "not a git repository".
- Master PRD text and the Offline Encrypted P2P Mesh paper are still not in the tree. Only C02 is sourced in prose.
- MVP target remains before 23 December 2026.
- Local AEAD is ChaCha20-Poly1305 implemented in this repo. It is not OpenMLS and does not link `MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519`.

## What is on disk

- `crates/mls_core`: rooms, fail-closed radio policy, discovery gates, `LocalCrypto`, encrypted record store, SkyQueue.
- `packages/domain/flight_context.py`: observed, estimated, and unknown positions. Schedule interpolation for known airports. Export requires consent.
- `packages/domain/offline_pack.py`: HMAC signature against the local pinned root, size and hash checks, Windows-safe free space, atomic file replace.
- `tests/test_compliance.py`: domain acceptance tests.
- `apps/mobile`: Flutter cabin screen. India default. Carrier confirmation, existing OS radio state, crew permission, draft save, denied send retention, crew stop. The app does not enable radios.
- `docs/REGIONAL_COMPLIANCE.md`: unchanged policy source.

## Invariants

- Radios are never enabled, switched, or probed by this code.
- Send and scan authorization require carrier confirmation, an already enabled OS radio, and crew permission.
- Airplane mode without crew permission denies transport.
- `NearbyConnections` is denied. Unknown region denies every transport except `None`.
- Denied send keeps the draft. Crew stop clears crew permission and keeps drafts.
- Child or unknown age cannot use stranger discovery.
- Discovery payload omits identity before mutual consent.
- No safety-critical queue action and no stranger relay.
- No invented observed GNSS fix.

## Verification observed on 14 December 2026

`cargo test --offline --manifest-path crates\mls_core\Cargo.toml`: 25 passed, 0 failed, no warnings printed.

Named cases include `aead::tests::rfc8439_aead_vector`, `crypto::tests::ciphertext_differs_and_round_trips`, `crypto::tests::nonce_reuse_is_rejected`, `transport::tests::c02_unpermitted_radio_does_not_scan_and_retains_draft`, `store::tests::round_trip_hides_plaintext_and_rejects_wrong_key`, `store::tests::tampered_file_fails_closed`, `queue::tests::denied_radio_retains_ciphertext_and_submit_is_idempotent`, `queue::tests::safety_and_stranger_relay_are_rejected`, `queue::tests::queue_survives_encrypted_store_round_trip`, `discovery::tests::child_and_unknown_age_cannot_discover_strangers`, and `tests::verified_join_sends_again_only_after_commit`.

`python -m pytest -v tests`: 11 passed.

`python -m ruff check packages tests`: all checks passed.

`flutter analyze` in `apps/mobile`: no issues found.

`flutter test` in `apps/mobile`: 5 passed, including `denied send keeps the draft and defaults to India` and `confirmed send is authorized and crew stop keeps the draft`.

The Flutter screen was exercised by widget tests.

On 14 December 2026, `flutter build apk --debug` produced `apps/mobile/build/app/outputs/flutter-apk/app-debug.apk`. `adb -s e3b9507e install -r` reported Success on the OnePlus LE2111, Android 14, serial `e3b9507e`. `am start` resumed `in.aeroverse.aeroverse/.MainActivity`. The uiautomator dump first showed `Device locked`.

Later on 14 December 2026 the phone was unlocked. `python scripts\drive_device.py` drove the installed debug build and printed `DEVICE FLOW PASS`. Observed labels: `Region: India`, `Stranger discovery is closed.`, `window_seat_note`, `Send denied. Draft retained.`, `Authorized for local send. Radio was not enabled by the app.`, `Crew stop. Discovery and sessions stopped. Drafts retained.`, and the draft remained after crew stop and the following denied send.

Draft persistence was then added. `flutter test` reported 7 passed, including `persisted drafts restore in a new session` and `age change refreshes stranger discovery state`. The updated APK was installed. `pm clear` failed with `SecurityException` for `CLEAR_APP_USER_DATA`. The package was uninstalled and installed again. The phone was locked again, so restore-after-restart on the device was not observed in that run. The persistence path is covered by the Flutter test named above.

Later on 14 December 2026 the phone was unlocked. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `Stored drafts restored.` after force-stop and relaunch. `run-as` found `code_cache/aeroverse-store/drafts.avs` at 52 bytes. The file did not contain `window_seat_note` or its base64 form.

The cabin screen now selects Bluetooth, Wi-Fi local, or infrared, shows queue state, and estimates a labeled midpoint for known airports. `flutter analyze` found no issues. `flutter test` reported 10 passed, including `DEL to BOM midpoint is an estimate between the airports`, `flight estimate stays labeled and unknown airports stay unknown`, and `infrared selection is used for the send decision`. After that APK was installed, `python scripts\drive_device.py` again printed `DEVICE FLOW PASS`, plus `PASS labeled flight estimate`. `cargo test --offline` reported 25 passed. `python -m pytest -q tests` reported 11 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

Offline pack controls were added to the cabin screen. `flutter test` reported 14 passed, including `sample pack signature matches the Python local root`, `bad signature and corrupt asset keep the last valid pack`, and `pack controls install and then keep the valid pack`. After the APK was installed on LE2111, `python scripts\drive_device.py` printed `DEVICE FLOW PASS` with `Pack ready: del-bom version 1`, `Pack signature rejected. Last valid pack remains.`, and `Pack asset rejected. Last valid pack remains.` `run-as` read `code_cache/aeroverse-store/map.bin` as `map-bytes-complete` after those rejections. `flutter analyze` found no issues. `cargo test --offline` reported 25 passed. `python -m pytest -q tests` reported 11 passed.

The cabin screen now loads `incoming.pack` from the app store directory through the same signature and hash checks. A valid newer file replaces the installed pack. A bad signature, corrupt asset, truncated file, older version, or expired asset leaves the last valid pack. Installed pack bytes and `pack.meta` restore after restart.

`flutter analyze` found no issues. `flutter test` reported 16 passed, including `incoming pack file installs and bad updates keep the last valid pack` and `load pack file reads the waiting file`. `python -m pytest -v tests` reported 13 passed, including `test_p001_pack_file_round_trip_and_partial_is_incomplete` and `test_p001_pack_file_rejects_path_name`. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed.

The debug APK was installed on LE2111 `e3b9507e`. The first device run stopped because the phone showed `Device locked`. After unlock, `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `Pack ready: del-bom version 2`, `PASS loaded pack file`, rejection of a bad signature and a truncated file, `PASS pack file rejection keeps last valid pack`, and `Pack ready: del-bom version 2` after force-stop and relaunch.

The cabin screen now creates a local nearby room, shows a safety number, and adds a participant only when the confirmed number matches. A join freezes send until the local commit. Coordinator loss freezes send. A persistent room blocks send when the entered epoch differs, and keeps the draft. Prepare discovery token does not scan. When discovery is allowed, the token omits identity.

`flutter analyze` found no issues. `flutter test` reported 19 passed, including `safety number is order independent and join freezes until commit`, `frozen nearby room and stale persistent epoch keep the draft`, and `nearby room controls freeze send until the local commit`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK with room controls was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `Send frozen. Draft retained.`, `Local commit applied. Epoch 1. Members 2.`, `Stale epoch blocked the send. Draft retained.`, and `PASS discovery token omits identity`. Nearby room state stays in memory for the current process.

Nearby and persistent room state is now written to `rooms.avs`, encrypted with the store key. A new session restores epoch, membership, freeze, and queued persistent drafts. A wrong key or a changed byte opens no room.

`flutter analyze` found no issues. `flutter test` reported 20 passed, including `frozen nearby room and persistent epoch restore from the encrypted store`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `Nearby room restored. Send is frozen. Epoch 0. Members 2.`, `Send frozen. Draft retained.`, and `PASS rooms file hides draft text`.

Position export is on the cabin screen and stays local. Without consent it shows `Position export needs consent. Nothing was exported.` and writes no file. With consent, a known airport pair writes `position-export.txt` labeled `source=estimated` and not an observed fix. An unknown airport writes nothing.

`flutter analyze` found no issues. `flutter test` reported 22 passed, including `position export refuses without consent and writes a labeled estimate` and `export position stays blocked until consent`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `Position export needs consent. Nothing was exported.`, `Position exported on this device. This is a schedule estimate, not an observed fix.`, and `PASS position export requires consent`. The on-device export file contained `source=estimated` and `not an observed fix`.

The cabin airport table now matches the 52 reference points in `packages/domain/flight_context.py`. A pair such as PNQ to JAI is a labeled estimate. An unknown code stays unknown.

`flutter analyze` found no issues. `flutter test` reported 23 passed, including `PNQ to JAI and LHR to JFK are labeled estimates`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS PNQ to JAI estimate`.

The cabin screen can record an entered fix as an observed position. Out-of-range coordinates and implausible jumps are rejected and the previous sample stays. A sample older than 30 seconds is shown as an estimate. A sample older than 120 seconds falls back to the schedule estimate, or stays unknown when the airports are unknown. Ground speed is computed only from observed samples. The app does not invent an observed fix.

`flutter analyze` found no issues. `flutter test` reported 25 passed, including `observed samples stay observed and implausible jumps are rejected` and `record observed position rejects an out of range coordinate`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS observed position recorded` and `PASS out of range observed position rejected`.

Observed samples are now written to `samples.avs`, encrypted with the store key. A new session restores them and shows `Observed samples restored.` A wrong key or a changed byte opens no samples. The stored file does not contain the coordinate text.

`flutter analyze` found no issues. `flutter test` reported 26 passed, including `observed samples restore from the encrypted store`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS samples file hides coordinates`, `PASS observed samples restored`, and `PASS out of range observed position rejected`.

The cabin screen can read a device location after the user taps Use device location. Permission is requested only after that tap. The Android channel reads the newest last known fix from GPS or network only when that provider is already enabled, and it does not enable a provider or start location updates. A missing permission, a missing fix, or a fix without accuracy records nothing. A fix older than 30 seconds is not labeled observed. A fix older than 120 seconds is stored with its own time and is not shown as observed.

`flutter analyze` found no issues. `flutter test` reported 27 passed, including `device location records a real fix and does not invent one`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The first debug APK with the location channel was installed on LE2111 `e3b9507e`. `python scripts\drive_device.py` printed `DEVICE FLOW PASS` and `PASS device location result: Observed position: 28.48, 76.98. Source is the device fix.` That label did not account for the age of the last known fix. After the age labels were added, `flutter analyze` found no issues and `flutter test` again reported 27 passed. The updated debug APK was installed on the same phone. `python scripts\drive_device.py` printed `DEVICE FLOW PASS` and `PASS device location result: Device fix is older than 120 seconds. It is stored with its time and is not shown as observed.` `samples.avs` was 244 bytes and did not contain `28.48`, `28.55`, `device`, or `lat`.

Carrier confirmation and the already-enabled radio statement are now per selected transport. A Bluetooth confirmation does not authorize infrared. The cabin screen names the selected transport on those two switches.

`flutter analyze` found no issues. `flutter test` reported 28 passed, including `infrared selection is used for the send decision` and `Bluetooth carrier confirmation does not authorize infrared`.

The debug APK was installed on LE2111 `e3b9507e`. The first drive stopped after `Pack signature rejected. Last valid pack remains.` because adb then reported `device unauthorized`. After the phone was authorized again, `python -u scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS Bluetooth confirmation does not authorize infrared`, `PASS device location result: Device fix is older than 120 seconds. It is stored with its time and is not shown as observed.`, and `PASS discovery token omits identity`.

The home screen is a chat list. A chat opens as a thread with outgoing bubbles, a date line, composer, search, and chat info. Cabin controls stay on a separate screen. Chat records persist in `chats.avs`, encrypted with the store key. A send still follows radio policy. A denied send keeps the message and marks it Retained. Status text is local and is not a delivery receipt. Reply, copy, star, pin, edit, forward, delete, named reactions, mute, archive, rename, clear, group members, composer drafts, local file attach, consent-gated position share, and 1-day auto-delete are local actions.

`flutter analyze` found no issues. `flutter test` reported 30 passed, including `chat messages stay local, retain when radio policy denies, and restore encrypted` and `chat list creates a chat and retains a denied message`.

The debug APK was installed on LE2111 `e3b9507e`. `python -u scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS chat message retained` and `PASS chats file hides chat text`. A later screenshot of the chat list showed `cabin_desk`, preview `chat_seat_note`, and `Chats restored.` The thread screenshot showed `chat_seat_note` with `Retained`.

Retry retained rechecks radio policy for messages marked Retained or Frozen. A denied retry keeps the message Retained. After carrier confirmation and an already-enabled radio, a retry marks the message Authorized and still does not claim delivery. A forwarded message increments unread on the target chat until that chat is opened.

`flutter analyze` found no issues. `flutter test` reported 30 passed, including the retry assertions in `chat messages stay local, retain when radio policy denies, and restore encrypted`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python -u scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS retained chat message stays retained on retry`.

Cabin controls can select India, United States, European Union, or Other. The default remains India. Changing region clears carrier confirmation. Other denies the send and keeps the draft. Crew stop marks authorized, frozen, and saved chat messages as Retained and keeps the text.

`flutter analyze` found no issues. `flutter test` reported 31 passed, including `other region denies send and region change clears carrier confirmation`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. The first drive showed `Region: Other` and kept `window_seat_note`, then stopped because `Selected transport: infrared` was off screen. After the driver also scrolled up when a label was missing, `python -u scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS other region denies send and keeps draft`.

Cabin controls can select Wi-Fi Aware and Nearby Connections. Wi-Fi Aware uses its own carrier confirmation and already-enabled statement. In India, Wi-Fi Aware can be authorized after that confirmation. Nearby Connections stays denied and keeps the draft. United States policy still denies Wi-Fi Aware.

`flutter analyze` found no issues. `flutter test` reported 32 passed, including `Wi-Fi Aware needs its own confirmation and Nearby Connections stays denied`. `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

The debug APK was installed on LE2111 `e3b9507e`. `python -u scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS Wi-Fi Aware needs its own confirmation` and `PASS Nearby Connections stays denied`.

Nearby rooms can propose removal of a participant. The member stays until the local commit. Removal freezes send and keeps the draft. Commit then drops the member count and clears the freeze. A room with only the local member refuses removal.

`flutter analyze` found no issues. `flutter test` reported 33 passed, including `participant removal applies on commit and keeps the draft while frozen`.

The debug APK with participant removal was installed on LE2111 `e3b9507e`. `isKeyguardShowing=true` after install and again after waiting, so the removal path was not driven on the phone in this session.

A pending participant removal restores frozen from `rooms.avs` and still applies on the next local commit. Group chat info can remove a named member. The local member `You` stays in the group.

`flutter analyze` found no issues. `flutter test` reported 35 passed, including `pending participant removal restores frozen and applies on commit` and `group member removal stays local and keeps the local member`.

On 15 December 2026 the phone was unlocked. The debug APK was installed on LE2111 `e3b9507e`. `python -u scripts\drive_device.py` printed `DEVICE FLOW PASS`, including `PASS participant removal applies on commit`, `Participant removal pending. Room is frozen until the local commit. Members 2.`, `Send frozen. Draft retained.`, and `Local commit applied. Epoch 2. Members 1.` `cargo test --offline --manifest-path crates\mls_core\Cargo.toml` reported 25 passed. `python -m pytest -q tests` reported 13 passed. `python -m ruff check packages tests scripts apps\mobile\tool_dump_ui.py` passed.

Later on 15 December 2026 a `Close nearby room` control was added. A closed room stays closed after restore, keeps drafts, and refuses commits. `flutter analyze` found no issues. `flutter test` reported 38 passed, including `closed nearby room keeps the draft and stays closed after restore`, `airplane mode without crew permission keeps the draft`, and `United States denies infrared and the European Union denies Nearby Connections`. The rebuilt APK was installed on LE2111. A full `drive_device.py` run printed `DEVICE FLOW PASS` with `PASS closed nearby room keeps draft`. The driver then gained United States, European Union, child-age, and airplane-mode steps. Switch taps now read the `checked` state so a switch is not toggled twice. Taps and swipes follow the current rotation, because the phone was in landscape for part of the session. A later run printed `PASS United States denies infrared and allows Bluetooth`, `PASS European Union allows infrared and denies Nearby Connections`, `PASS child age closes stranger discovery`, `PASS airplane mode without crew permission keeps draft`, and `PASS closed nearby room keeps draft` before the host terminated it.

Crew stop now closes an open nearby room and stops an open persistent session. New rooms are refused while crew permission is off. Closed and stopped state restores from `rooms.avs`. `flutter test` reported 39 passed, including `crew stop closes nearby room and stops persistent session`. The debug APK with that change was rebuilt using the sandbox Gradle cache after a network timeout on the wrapper download. Set `GRADLE_USER_HOME` to `C:\Users\ankit\AppData\Local\Temp\cursor-sandbox-cache\6fa093efc4a98586f0b4c9e85d91fa94\gradle` when the wrapper cannot reach services.gradle.org.

A full baseline `drive_device.py` run on the previous APK printed `DEVICE FLOW PASS`, including `PASS airplane mode without crew permission keeps draft`, `PASS closed nearby room keeps draft`, and `PASS discovery token omits identity`.

The Rust core gained `PersistentRoom::stop` and `TransportAdapter::crew_stop_sessions`. `cargo test --offline` reported 26 passed, including `crew_stop_sessions_closes_rooms_and_keeps_drafts`. The chat list shows `Crew stop is active. Messages stay on this device.` while crew permission is off, and refreshes after returning from cabin controls. `flutter test` reported 41 passed, including `auto-delete removes messages older than one day on this device` and `chat list shows crew stop notice when crew permission is off`.

On 15 December 2026 the user asked for a What's below view that describes the place under the aircraft and keeps changing in flight. It is reachable from `What's below` on the chat home app bar and on cabin controls. `Follow position` asks for permission after the tap and listens on EventChannel `in.aeroverse.aeroverse/location_updates`. Android requests 2-second updates only from GPS or network providers that are already enabled and never enables one. Leaving the page, app pause, crew stop, and `Stop following` remove the updates. With no current fix, a flight plan (airport codes, takeoff `HH:MM` on the phone clock, planned minutes) gives a labeled schedule estimate along the great circle. The plan is stored in `flightplan.avs` (ChaCha20-Poly1305, AAD `flightplan`). Live fixes are not written to disk. Place details come from `data/places/places_v1.csv`, 191 real places: Indian cities and capitals, landmarks, approximate areas (deserts, Himalaya sections, Western Ghats, parks, lakes), offshore water areas, and cities on common international routes. The Flutter asset copy must be byte identical. A `places.csv` in the installed signed pack replaces the list. A malformed pack list falls back to the built-in list.

`python -m pytest -q` reported 25 passed, including `test_places.py` (dataset validation, asset match, water areas exclude coastal cities, Agra, Thar Desert, Bay of Bengal, heading cone, Gurugram). `python -m ruff check .` passed. `flutter analyze` found no issues. `flutter test` reported 52 passed, including `below_test.dart` (parser, describeBelow, observed and aging labels, coarse and jump rejection, derived speed and heading, crew stop and provider errors, lifecycle suspend and resume, flight plan estimate, fix over estimate, encrypted plan with tamper rejection, pack override, and the page widget flow).

On LE2111 `e3b9507e`, `python -u scripts\drive_device.py --below` printed `BELOW FLOW PASS`, including `PASS flight plan estimate: Schedule estimate for DEL to BOM. 51% of planned flight time. This is not an observed fix.`, `PASS estimated headline: Near Ujjain`, `PASS flight plan restored after restart`, `PASS live device fix: Observed device fix from network, 3 s old, accuracy 20 m.`, `PASS stop following`, and `PASS flight plan cleared`. `dumpsys location` showed gps and network `+registration` for `in.aeroverse.aeroverse` at 13:14:03, two network deliveries, and `-registration` for both at 13:14:21 when the driver tapped `Stop following`. Leaving the page during a later manual follow showed `-registration` for both at 13:19:21. A screenshot showed `Near Qutub Minar`, `Delhi, India`, `Observed device fix from network, 13 s old, accuracy 100 m.`, coordinates 28.4790 N, 76.9755 E, and altitude 206 m. Gurugram, Faridabad, Noida, and Ghaziabad were then added so that fix names Gurugram. Indoors only the network provider delivered fixes. A GPS fix in flight and speed and heading from a moving device were not observed on the phone.

On 16 December 2026, chat export was added to `CabinSession.exportChat`. It writes a plain text file `chat-export.txt` to the app store directory with the chat title, kind, members, and all non-deleted messages. Deleted messages are skipped. The export button is on the chat info page. `flutter test` reported 53 passed, including `chat export writes a text file with messages and skips deleted`. `cargo test --offline` reported 26 passed. `python -m pytest -q` reported 25 passed. `python -m ruff check .` passed.

The device drive in `%TEMP%\drive-out.txt` from 15 December was interrupted (76 lines of PASS results, no final `DEVICE FLOW PASS`). AV-T15 stays unit verified.

On 21 December 2026 the added travel pages were checked. Noise level and cabin pressure had shown random simulated values labeled as demo mode. Noise level now measures the microphone and reports dBFS, which is not calibrated dB SPL. Audio is not stored. Cabin pressure now reads the phone barometer and estimates pressure altitude from the standard atmosphere. It no longer shows oxygen or humidity values. LE2111 has no pressure sensor, and the page says so. The packing checklist is saved in encrypted `checklist.avs`. Currency conversion saves the last rate for each pair and uses it offline with the saved time. World clock, meeting planner, and jet lag include daylight saving for Europe, the United States, Sydney, and Auckland. What's below places an offline map of the bundled places underneath the online satellite tiles. Release builds now declare INTERNET, which the online pages need. The chat home moved What's below and Cabin controls to a row under the app bar and put the other tools in More, because the app bar had overflowed and clipped the title.

`flutter test` reported 78 passed. On LE2111, the microphone reading was `-41.2 dBFS`, the checklist restored after restart, and What's below showed `Over Gurugram`.

Later on 21 December 2026, the full device drive failed twice at `could not tap Carrier permits Bluetooth local send` while the on-screen keyboard was open. The driver now closes an open keyboard before searching. The following run reached the age step and failed with `age field missing`, because the discovery status text is not exposed as a separate accessibility label. `fill_age` now locates the age input after the `DISCOVERY` header and checks the entered value. A direct check on the phone printed `PASS age set to 16` and `PASS age set to 21`. A full run started at 12:43 and was still running at 13:12.

Weather and airport METAR now save the last downloaded result in encrypted files and show it offline with the saved time. Missing weather and flight values are shown as not reported. Departures and arrivals keep separate lists. `Choose pack file` on cabin controls and `Attach file` in a chat open the Android document picker. Attachments accept text files up to 64 KB. `flutter analyze` found no issues. `flutter test` reported 86 passed. These additions have not been checked on the phone.

## Still open

- C01 and C03-C30 have no criterion text. They are not marked passed.
- OpenMLS pin and audit remain out of MVP.
- No device radio test, no carrier certification, no app-store build, no hardware crew-stop drill.
- Pack signatures use the local HMAC root `local-root-v1`, not a publisher public key.
- Incoming pack files are read from the app store directory or chosen with `Choose pack file`, which opens the Android document picker.
- Nearby relay forwards encrypted chat only for rooms joined on the device with the shared room name and code. It uses Wi-Fi local UDP broadcast and follows Wi-Fi local radio policy. Stranger forwarding stays denied.
- The full device drive started at 12:43 on 21 December 2026 ended without `DEVICE FLOW PASS`. AV-T15 and AV-T16 remain unit verified.
- Flutter policy is a Dart implementation of the same rules as `RadioPolicy`. It is not an FFI call into `mls_core`.
- Nearby and persistent room state is restored from `rooms.avs` after process death.
- Observed samples are restored from `samples.avs` after process death.
- `Use device location` reads a last known fix. What's below starts location updates only after `Follow position`, only from a provider that is already enabled, and only while the page is open in the foreground.
- What's below has not been observed on a moving aircraft. GPS fixes, device speed, and device heading were not delivered indoors.

## 16 December 2026, UI design system transformation

Applied aviation-themed design system across the Flutter app.

- Created `lib/theme.dart` with AeroColors token set (navy/sky/surface/status), AeroTheme.light() theme data, and reusable widgets (SectionHeader, SourceBadge, StatusChip).
- Transformed `lib/main.dart` cabin controls: grouped sections into cards, added status cards with color-coded feedback, used SectionHeader for visual hierarchy.
- Transformed `lib/chat_ui.dart`: navy app bar, sky-blue accent for unread badges and outgoing bubbles, region/crew-stop status bar, circle avatar initials, proper bubble shapes with shadows, reply preview bars, reaction badges.
- Transformed `lib/below_page.dart`: replaced hardcoded header color with theme token.
- Palette: navy primary (0xFF1A2F52), sky accent (0xFF3B82F6), cloud-white surfaces, amber warnings, green success. No emojis, no icons, plain text labels throughout.
- flutter analyze: no issues. flutter test: 53/53 passed. APK rebuild pending.

## 21 December 2026, Cabin Night redesign

The user selected proposal C, Cabin Night, from `design-proposals/index.html`.

The Flutter theme now uses charcoal surfaces `#141516`, `#1C1D1F`, and `#242527`, warm sand accent `#D8C7A1`, and bundled Figtree 400, 500, and 600 from the installed Astryx neutral theme, with its SIL Open Font License file. App bar, card, and surface gradient tokens are solid fills. Section headers use sentence case. Chat filters are text tabs with a sand underline on the selected tab. Chat avatars are rounded squares. The chat home has a What's below summary that shows the current tracker headline, and bottom navigation with `Chats`, `What's below`, `Cabin controls`, and `Tools`. `Tools` lists the travel tools and `Nearby relay`. `New chat` keeps its visible label. Conversation actions `Retry retained`, `Search`, and `Info` sit on a second row under the conversation title. What's below places the map above the place headline inside one rounded block. Nearby relay shows a thin line drawing of three devices.

The bottom navigation exposes the accessibility labels `What's below` and `Cabin controls` exactly, which `scripts/drive_device.py` matches. The driver accepts the discovery section header as `Discovery` or `DISCOVERY`.

`flutter analyze` found no issues. `flutter test` reported 95 passed. The debug APK was built and installed on LE2111 `e3b9507e` at 14:13. Screenshots showed the chat home with the summary `Position unknown`, text filters, `New chat`, and the four bottom navigation items. Tapping `What's below` opened the What's below page, and tapping `Cabin controls` opened cabin controls with the full title `Cabin controls`. The shortcuts `Packing checklist`, `Emergency info`, `Flight tracker`, and `Cabin chat` appeared in two rows. A temporary chat `Design check` showed its full title, and its message `Cabin night message` appeared in an outgoing bubble with status `Retained` and `Send denied. Message retained.` That chat restored after a restart and was then deleted through `Delete chat`; the list showed `Chat deleted.` and `No chats yet.` The Tools page listed the tools, and Nearby relay showed the line drawing and `Relay is off.`

The full device drive was not rerun after this redesign.

## 21 December 2026, profile and user cards

The user asked for user cards with profile information, a bio, and other details, and for users to configure their profile and seat number during a flight.

`Profile and user cards` is available from the navigation drawer, the More menu, and Tools. The profile has name, bio, cabin status (`Open to chat`, `Resting`, `Working`, `Do not disturb`), languages, interests, home city, travel purpose, meal preference, seat number, flight number, origin and destination airports, and a private note. The private note stays on the device and is excluded from shared cards. The profile is stored encrypted in `profile.avs` with AAD `profile`. Saving the profile sets the name shown with relay messages.

`Share card with room` sends the card only to a relay room joined on this device. Cards received from other participants in joined rooms appear on the profile page ordered by seat, with interests shared with the user's own profile. The latest card from each sender replaces earlier ones. A card removed by deleting its message, or belonging to a room that was left, is no longer listed. `Request seat swap` adds a request message to that room chat. Chat messages that contain a card are shown as a card. Chat export writes the card as readable text. Sending follows the existing relay and radio policy.

`flutter analyze` found no issues. `flutter test` reported 101 passed, including 6 tests in `test/profile_test.dart`.

On LE2111 `e3b9507e`, the profile page opened from the drawer. A test profile named `Profile check` with seat `12A` and flight `AI 101` was saved and showed `Profile saved on this device.` After restarting the app, the drawer showed `Profile check, seat 12A`. `profile.avs` did not contain the name as plain text. The test profile was then cleared, and the drawer showed `Set up your profile and seat number`. Sharing a card between two phones was not observed.

## 21 December 2026, safety, guidelines, and reports

The user asked how communication channels can be prevented from misuse for unlawful activity, how to comply with international laws, and how to help investigators identify culprits, with individual and group chat, blocking, muting, and safety guidelines first.

`Safety and reports` is available from the drawer, More, and Tools. It lists 10 guidelines covering crew instructions, emergencies, joined conversations only, private codes, prohibited content, impersonation, flooding, private information, reporting, and local reports. Joining a relay conversation, turning on relay, and sending or retrying relay messages require acceptance. Withdrawing acceptance turns relay off.

Nearby relay lets the user choose `Group chat` or `Individual conversation`. An individual conversation holds messages from another person until the user approves that person's key fingerprint. After approval, messages from other signing keys are ignored and not forwarded.

Each relay message carries an Ed25519 signature, and its sender id is derived from the signing public key. A participant who has the room code cannot sign a message under another participant's sender id without that participant's private key. A person can still create a new key. The signing key identifies a key, not the person using the device.

Long press on a message offers `Report message`. Incoming relay messages also offer `Mute sender` and `Block sender`. Blocked senders' messages are hidden and are not forwarded by this device. Muted senders' messages stay visible and do not increase unread counts. Chat info offers `Mute chat` and `Block conversation`. A blocked conversation hides its messages, refuses sending, and its relay messages are not forwarded. Sending is limited to 30 messages per minute.

Reports stay encrypted on the device until the user copies them or saves them with `Save report to file`. They include the reported message, nearby messages, timestamps, conversation identifiers, sender id, signing public key, signature, signed content, and a SHA-256 checksum. AeroVerse does not monitor conversations in the background and does not send reports anywhere by itself. There is no encryption backdoor.

The encrypted store previously lived in `code_cache/aeroverse-store`. On LE2111, files there were missing after reinstalling the APK. The store now lives in `no_backup/aeroverse-store`, and files from the earlier location are copied once.

`flutter analyze` found no issues. `flutter test` reported 113 passed.

On LE2111 `e3b9507e`, the guidelines were accepted. An individual conversation `Safety test` was joined and showed `Your key fingerprint: 42AC E254 F82E D12F`. A report on its message `Report test message` showed the signing public key, signature, signed content, and `Signature check on the reporting device: Verified when the message was received or created`. `Save report to file` opened the Android save dialog, and saving wrote `safety-report-8d9ca3de54322ea1.txt` in Downloads with the signed text and checksum. Blocking the conversation hid the message and showed `This conversation is blocked. Its messages are hidden and sending is off. Unblock it in Chat info or Safety and reports.` The test conversation, relay room, report, and downloaded file were removed. After the store move, guideline acceptance remained after reinstalling the APK. Approval between two phones and blocking or muting a sender who sent a message to the phone were not observed on the phone. Compliance with laws in each jurisdiction has not been legally reviewed.

## 21 December 2026, OnePlus reply not received on Xiaomi 11i

The OnePlus received both messages from Tanya Jha. Its reply `How are you?` remained `Retained`, and the app showed `Relay could not send on the local Wi-Fi link. Stored messages are kept.` NordVPN was connected on the OnePlus. The route for broadcast address `255.255.255.255` used VPN interface `tun0`, and the route to the VPN broadcast address `10.5.0.255` was unreachable.

Relay broadcast sending now skips VPN, tunnel, and mobile data interfaces and sends to the broadcast addresses of local interfaces. If the UDP socket closes after an error, it is opened again. `flutter analyze` found no issues, and `flutter test` reported 141 passed. The updated APK was installed on both phones. On the OnePlus, `Retry retained` then reported that retained messages were sent on the local Wi-Fi link, and `How are you?` showed `Sent to relay`.

The Xiaomi relay was off after the update and had received 0 messages. It had no pending sender, so no approval option was shown. Approval appears on Nearby relay under the joined individual conversation after a message from that sender arrives. Delivery of `How are you?` to the Xiaomi was not observed.

At 18:28 the user reported that the approval option was not on the Xiaomi. At 18:32 the Xiaomi was on Nearby relay, and its network section said `Relay is on`. Under `Chat with Ankit Kumar` it showed `No person approved yet. When the other person sends a message, approve them here after comparing fingerprints.` Its store had relay enabled, received 0, and no pending or approved peers. Both phones used the same room key for that conversation. The OnePlus stored copy of `How are you?` had repeats 6, the previous repeat limit, and was last sent at 18:26:21. Turning the OnePlus relay off and on did not send it again.

At 18:34:37 a new message, `Delivery check.`, was sent from the OnePlus. At 18:34:53 the Xiaomi store had Ankit Kumar pending approval in `Chat with Ankit Kumar`, and its Nearby relay page showed `Ankit Kumar is waiting for approval`, `Key fingerprint: DAC8 73EF 7624 D79A`, `Approve Ankit Kumar`, and `Decline`. By 18:35:22 the Xiaomi had approved Ankit Kumar's device `dac873ef7624d79af65f71915c727936`, and its conversation showed `Ankit Kumar: Delivery check.` at 18:34 as `Received`.

`How are you?` was still absent from the Xiaomi. At 18:35 the stored encrypted frame for that reply was sent from the OnePlus app context by unicast UDP to the Xiaomi on port 47831. At 18:35:47 the Xiaomi conversation showed `Ankit Kumar: How are you?` at 18:10 as `Received`, below `Ankit Kumar: Delivery check.` The temporary copy of that frame was removed from the computer and from the OnePlus.

Stored messages now repeat about once every 20 seconds until they are 30 minutes old, up to 90 sends, so a device that turns relay on later can receive them. The Nearby relay text about carrying messages to another network was updated to match. `flutter analyze` found no issues, and `flutter test` reported 142 passed, including a test where a receiver turns relay on after more than 6 sends and then receives the stored message. The debug APK was built at 18:37 with SHA-256 `C356EE027FC514153535F9670242801287F46C62BF0C96B51EBF4429C5C6B5BE`. It was not installed. Both phones still have the APK installed at 18:23. Installing an update restarts the app and leaves restored relay off, and the Xiaomi rejects adb input, so its relay would need to be turned on by hand. The repeat change has not been observed on the phones.

## 21 December 2026, message from Xiaomi 11i not received on OnePlus

Both phones were connected by adb. The OnePlus hotspot uses `172.19.232.152/24`, and the Xiaomi 11i is connected to it at `172.19.232.147/24`. Ping worked in both directions. Both phones joined `Chat with Ankit Kumar` with the same room id.

At 18:05, `Hi Ankit` on the Xiaomi was still `Retained`. The Xiaomi relay was off, and the stored frame had repeats 0, so the message had not been transmitted. The stored frame expires at 18:22:55.

On the OnePlus, Wi-Fi local was selected, its carrier and Wi-Fi confirmations were turned on for the test, and relay was turned on. It showed `Relay is on for 1 joined room over Wi-Fi local.` UDP datagrams sent from the Xiaomi reached the OnePlus relay listener, which then showed `Ignored 4`. Xiaomi blocks adb input, so its relay and radio policy could not be changed from the computer. Delivery of `Hi Ankit` was not observed. The individual conversation has no approved peer on either phone, so an arriving message waits until its sender is approved.

## 21 December 2026, personal QR code button

The user reported that `Show my personal QR code` was not working. The profile on LE2111 had no name. The button wrote `Enter the name shown on your card.` near the bottom of the profile page, where it was out of view. With a name, the button added the QR code to the card without opening it in a larger view.

The button now opens `Add your name first` if the name is empty, and `Enter name` moves to the name field. When the QR code is ready, the button opens it in a dialog with the key fingerprint and conversation name.

`flutter analyze` found no issues. `flutter test` reported 140 passed. On LE2111, the missing-name dialog appeared, and with temporary name `QR_check` the personal QR code opened in a dialog. The temporary profile, QR code, and conversation were removed, and the relay display name was restored to `AeroVerse user`.

## 21 December 2026, exporting data before uninstalling

The user asked how data can be exported if someone uninstalls the app.

Uninstalling removes the app's private storage, including the encrypted store in `no_backup/aeroverse-store`. Android backup is disabled. Data that was not saved outside the app before uninstalling cannot be exported afterward. Updating the app without uninstalling it keeps that storage.

`Safety and reports` now has `Export all chats and reports`. It opens the Android save dialog and writes a text file to the location the user chooses. The file contains conversations, including archived conversations, sender signature details for relay messages, safety reports, and blocked and muted senders. `Export chat` now uses the same save dialog. It previously wrote `chat-export.txt` inside the app store.

`flutter analyze` found no issues. `flutter test` reported 139 passed. On LE2111, the full export was saved to Downloads as `aeroverse-data-20261221-100734.txt`. It listed no conversations and no reports because none were stored on the phone. The downloaded file was removed afterward. Uninstalling was not performed.

## 21 December 2026, safety guidelines gate and network participants

The user asked that no feature of the app be usable until the user accepts the safety guidelines, asked how to identify who is relaying on a shared network that anyone can join, and noted that group or family members might be on a different network.

The app opens on the safety guidelines until they are accepted. Withdrawing acceptance returns to that screen and turns relay off. Nearby relay has `Network and participants`, which shows the current Wi-Fi network name, this device's address, the gateway address, whether this device shows a hotspot interface, this device's relay state, and devices that sent verified signed messages in joined conversations. The gateway address usually belongs to the hotspot or router, and it does not identify the person who runs it. Device ids link messages signed by the same key and do not prove a person's identity. Forwarded messages keep the original sender signature, so devices that only passed a message along are not recorded. Joining a Wi-Fi network does not join a conversation.

Relay messages travel only between devices on the same local Wi-Fi network. Group or family members on another network need to join the same Wi-Fi network, when permitted, and the same conversation. A joined participant can carry stored messages to another network only within 6 repeats and 30 minutes, and delivery is not guaranteed.

`flutter analyze` found no issues. `flutter test` reported 136 passed. On LE2111, withdrawal and restart showed the guidelines screen, and acceptance followed by restart opened the chat list. `Check current network` showed `Jio-Joyville-5G_EXT`, address `192.168.29.94`, and gateway `192.168.29.1`. A hotspot host, other participants, and delivery between networks were not observed.

## 21 December 2026, QR codes

The user asked for room codes to be displayed as QR codes that anyone can scan to start the conversation, and for individual users to have personal QR codes displayed in user cards.

Joined rooms on Nearby relay have `Show QR code`. The user card has a personal QR code created with `Show my personal QR code`, and shared cards include it when they fit. Received cards show the sender's personal QR code when it matches the key that signed the card. Scanning is available from Nearby relay and Profile and user cards, using the camera or an image. A confirmation appears before joining. Guidelines acceptance and individual conversation approval still apply. A room QR code contains the room code, so anyone who sees it can join that conversation.

`flutter analyze` found no issues. `flutter test` reported 131 passed. On LE2111, the personal QR code and the room QR code were displayed, the personal QR code remained after restart, and both saved QR images were read by `Scan QR code from image`. The room chat opened from the scan result. Test data was removed afterward. Live camera recognition and scanning between two phones were not observed.

## 21 December 2026, relay protection on a shared Wi-Fi hotspot

The user asked that there be no way to abuse or game the system, network, or users, and asked how to stop someone on a Wi-Fi hotspot from penetrating the relay, stealing messages, or acting as a man in the middle to capture packets.

Relay frames now start with `AVRL3`. The message id and sender id are inside the encrypted payload, and the header positions they used before contain random bytes. Message text and sender names stay encrypted with ChaCha20-Poly1305, and the header is authenticated, so changed packets are rejected. Each message carries an Ed25519 signature from its sender. Duplicate message ids are remembered for each room until the message expires, and that memory is restored after restart. Incoming frames are processed one at a time, with limits of 600 packets per minute for a joined room and 60 new messages per minute for each sender. New room codes need at least 12 characters and are refused when they are easy to guess. Android backup is disabled.

Limits remain. Anyone on the same network, including the hotspot owner, can capture packets. Captured packets show the room id, hop count, and times, and packets can be dropped or delayed. Anyone who knows the room name and code can read the conversation. A modified app can ignore limits that apply only on the sending device. These protections reduce abuse and exposure. They do not make abuse impossible.

`flutter analyze` found no issues. `flutter test` reported 123 passed, including `test/relay_security_test.dart`. On LE2111, the installed package did not list `ALLOW_BACKUP`, Nearby relay showed the explanation about captured packets, and a short room code was refused with `Enter the room code. It has at least 12 characters. Use Create room code for a random code.`

## 21 December 2026, profile photos

The user asked for personal cards to have an option to upload and save profile photos.

`Profile and user cards` shows `Upload profile photo` under the user's card. It opens the Android document picker limited to images, with a 15 MB limit on the chosen file. Android applies the image orientation, scales the longest side to at most 512 pixels, and saves a JPEG of at most 150 KB. Re-encoding leaves out the original metadata, including location. The photo is stored encrypted in `photo.avs`. The card shows the photo in place of the initial, and tapping it opens a larger view. The buttons become `Change profile photo` and `Remove profile photo`. Removing asks for confirmation, and `Clear profile` also removes the photo. The user's own shared card in a chat on this device shows the photo. Shared cards sent to other participants do not include the photo, because relay messages are limited to 700 bytes.

`flutter analyze` found no issues. `flutter test` reported 115 passed, including photo storage, restore, invalid input, removal, and profile page tests.

On LE2111 `e3b9507e`, the image picker opened with `Images in Downloads`. A synthetic 1600x1200 JPEG named `aeroverse-photo-test.jpg` was selected. The card then showed `Profile photo`, with `Change profile photo` and `Remove profile photo`, and `photo.avs` was 6339 bytes. After restarting the app, the card still showed `Profile photo`. Tapping it opened a larger view. After confirming `Remove photo`, the card showed `Profile initial ?` and `Upload profile photo`, and `photo.avs` was gone. The synthetic image was removed from Downloads.

## 21 December 2026, emojis, notification sounds, and one Settings page

The user asked for emojis and notification sounds, and said the settings were complicated and cluttered around the app, asking for them in one place for easy access.

Conversations have an `Emoji` button beside the message field. It opens a picker with Smileys, Gestures, Hearts, Travel, and Food. Tapping an emoji inserts it into the message. Long press on a message shows emoji reactions at the top of the message actions: thumbs up, heart, laughing, surprised, crying, folded hands, clapping, and celebration. The word reactions Agree, Thanks, and Noted remain below. Reactions are saved on this device.

Settings contains Profile and user cards, Notifications, Region, Communication, Discovery, Chats and relay, Privacy and safety, and About. Notification options are `Message notifications`, sound choices Chime, Bell, Soft, and Off, and `Show message text in notifications`, which is off by default. Choosing a sound plays it. Notification choices are saved encrypted in `settings.avs`. A new relay message in a conversation that is not open, muted, or blocked, and whose sender is not muted, posts an Android notification with the selected sound. If Android does not post it, the selected sound plays while AeroVerse is open.

Region choices, transport choices, radio policy switches, Crew stop, and `Age in years` moved from Cabin controls to Settings. Profile and user cards, Safety and reports, and About were removed as separate entries from More, Tools, and the navigation drawer, and are reached from Settings. Nearby relay remains in More and Tools and is also in Settings. Settings can be opened from the gear in the chat home app bar, More, Tools, the navigation drawer, and Cabin controls. Pin, mute, archive, block, and auto-delete for one conversation stay in that conversation under Info, now headed `Conversation options`.

`flutter analyze` found no issues. `flutter test` reported 151 passed. The debug APK, SHA-256 `3D4CBC53A9F4777391EBFBB89D02B022B7D437359ED2F286B4796F0BBB01C50E`, was installed on the OnePlus LE2111 at 18:52:48. The Xiaomi 11i still has the APK installed at 18:23:36.

On the OnePlus, the emoji picker opened in `Chat with Ankit Kumar`, and tapping an emoji put it in the message field. The chat list showed `Draft:` with that emoji. The draft was cleared afterward. Long press on `Tanya Jha: Hi Ankit` showed the emoji reactions at the top. Tapping thumbs up showed `Reaction saved.` and the reaction on that message. Tapping it again showed `Reaction removed.`, and the reaction was gone. At 18:53 the permission notice `Android notifications are off for AeroVerse` was readable across the card, with `Allow notifications` below it. At 18:57 `Allow notifications` opened `Allow AeroVerse to send you notifications?`, and after `Allow`, `POST_NOTIFICATIONS` was `granted=true` and the notice was gone. The sound was returned to `Notification sound: Chime`, and `settings.avs` was written at 18:57. Scrolling Settings showed Region, Communication and its radio policy, Discovery with age 34, Nearby relay, Conversation options, Safety and reports, and About. More, Tools, and the drawer showed Settings without separate Profile and user cards or Safety and reports entries. Cabin controls showed one Settings button. A notification caused by a message arriving from the other phone was not observed on the device. `scripts/drive_device.py` still looks for region and radio controls on Cabin controls, and it was not run.

## 21 December 2026, QR chat requests and declining the safety guidelines

The user asked that people can start chatting easily, that scanning a QR code makes a notification pop up with Accept or Decline, that accepting turns on all chat settings, and that chat settings are off by default. The user also reported that opening the app showed no option to decline the safety guidelines, and asked that after declining, nothing works until the app is reopened and the guidelines are accepted.

After a QR code is read, the confirmation shows `Decline` and `Accept`. Accepting joins the conversation, selects Wi-Fi local, confirms carrier permission and that Wi-Fi is already enabled for Wi-Fi local, turns on relay chat, and sends an encrypted, signed chat request. AeroVerse still does not turn Wi-Fi on. The person who receives the request sees an in-app dialog, `<name> wants to chat`, with the conversation, key fingerprint, `Decline`, and `Accept`. Android also posts a notification with `Accept` and `Decline` actions when notification permission is allowed. Accepting on the receiving side approves the person in an individual conversation and turns on the same chat settings. Declining records that sender as declined for that conversation. While relay chat is off, an Android device with accepted guidelines, crew permission, an allowed region, and at least one joined conversation listens on UDP port 47831 for chat requests. Listening does not transmit. After the app restarts, relay chat is off again.

The safety guidelines screen has `I accept the safety guidelines` and `Decline the safety guidelines`. `Safety and reports` also has `Decline the safety guidelines`. Declining opens `Safety guidelines declined`, which says nothing in AeroVerse is available and offers `Close AeroVerse`. The decline lasts for that launch. Opening AeroVerse again shows the guidelines with both choices, and acceptance is required before use.

`flutter analyze` found no issues. `flutter test` reported 157 passed, including `test/chat_request_test.dart`. The final debug APK, SHA-256 `B7D65BD4F1D1D5F4AC1AB8A1E8BAE9C6AAE754D2E5FFF0541E507D0AD36A0CBC`, was installed on the OnePlus at 19:49:14 and on the Xiaomi 11i at 19:49:23.

On the OnePlus, declining the guidelines showed `Safety guidelines declined`. After force-stop and reopening, the guidelines showed `I accept the safety guidelines` and `Decline the safety guidelines`. Accepting returned to the chat list. `Safety and reports` showed `Decline the safety guidelines` below `Withdraw acceptance`.

At 19:33 the OnePlus read an image of the Xiaomi personal QR code for Tanya Jha through `Scan QR code from image`. The confirmation showed `Start an individual conversation with Tanya Jha?`, fingerprint `F150 3CD9 EE54 20B4`, `Decline`, and `Accept`. After `Accept`, it showed `Chat request sent for Chat with Tanya Jha. The other person can accept or decline it. Chat settings for local Wi-Fi are on.` The Xiaomi was locked and dozing, and its stored relay state did not show the request. The same stored request frame was then delivered to the Xiaomi listener through `127.0.0.1` from the Xiaomi shell, and the Xiaomi stored a pending request from `Ankit Kumar` in `Chat with Tanya Jha` while its relay stayed off. The Xiaomi screen and notification for that request were not observed because the phone was locked. Its notification permission is `granted=false`. That pending request is still stored on the Xiaomi.

At 19:42 a signed chat request sent from the Xiaomi shell over the local Wi-Fi network reached the OnePlus while OnePlus relay chat was off. The OnePlus showed `Request sender wants to chat`, `Conversation: Request checky`, fingerprint `D504 BB7F 7214 DB93`, `Decline`, and `Accept`. The notification shade showed `Request sender wants to chat` with `Accept` and `Decline`. Tapping `Accept` on the notification approved that sender and stored relay as enabled. The in-app dialog stayed open afterward. The dialog now closes when its request has been accepted or declined from the notification. At 19:47 a second request, `Decline sender wants to chat` in `Decline check`, was declined from its notification. The dialog closed, the sender was stored as declined, and relay stayed off.

Before the socket fix, the OnePlus had two UDP sockets on port 47831 and the Xiaomi had three. Opening and closing the socket now happen one at a time. After the fix, each phone had one socket on that port. An automatic notification permission request at startup was removed after the Xiaomi showed the Android permission screen and its AeroVerse process was no longer running. Notification permission can be allowed from Settings with `Allow notifications`.

The conversations created for these checks on the OnePlus, `Chat with Tanya Jha`, `Request checky`, and `Decline check`, were deleted. The OnePlus chat list shows `Chat with Ankit Kumar`, and relay is off. The QR image copied to OnePlus Downloads was removed. Live camera scanning between the two phones was not observed.

## 22 December 2026, chat request delivery and Bluetooth relay

At 05:48 the Xiaomi 11i stored an acceptance from Tanya Jha addressed to Ankit Kumar for `Chat with Tanya Jha`, and approved Ankit Kumar in that conversation. The stored acceptance had been sent once. The OnePlus no longer had `Chat with Tanya Jha`, because that conversation had been deleted during cleanup on 21 December, so the acceptance was not applied there. The acceptance expired at 06:18.

Changes:
- A joined participant that has relay chat on now passes chat requests and chat responses on to other participants of the same joined conversation, with the hop count reduced. Control frames for conversations the device has not joined are ignored.
- While relay chat is off and the device listens for chat requests, stored chat requests and responses are repeated when radio policy allows Wi-Fi local. Other stored messages are not sent while relay chat is off.
- Declining a chat request reports whether the decline was sent or is saved until local Wi-Fi sending is allowed.
- Leaving or deleting a conversation removes its chat request state. Restoring relay state removes request state for conversations that are no longer joined.
- Chat request notifications whose request is no longer waiting are removed. At startup, request notifications from an earlier run are removed, and notifications for requests that are still waiting are posted again.
- Nearby relay has `Bluetooth relay`, off by default. When it is on, encrypted relay frames for joined conversations are carried over Bluetooth Low Energy between nearby AeroVerse devices, in addition to local Wi-Fi. Each device advertises the AeroVerse Bluetooth service and connects to other devices that advertise it. Frames are split into chunks that fit the Bluetooth connection. The app does not turn Bluetooth on. Turning on Bluetooth relay asks for the Android nearby devices permission. Declining the guidelines, withdrawing acceptance, and crew stop stop Bluetooth relay.

`flutter analyze` found no issues. `flutter test` reported 160 passed, including `test/chat_request_relay_test.dart`. The debug APK, SHA-256 `C857CDED28320728796EC3EEBF9CD9F2EF80922B49E083BB4F4F390A2804E3AF`, was installed on the OnePlus and the Xiaomi 11i.

On the OnePlus, the two chat request notifications from the earlier checks, for `Request sender` and `Decline sender`, are listed only in the notification archive. No AeroVerse notification is active.

On the OnePlus, turning on `Bluetooth relay` showed the Android prompt `Allow AeroVerse to find, connect to, and determine the relative position of nearby devices?`. After `Allow`, the first build showed `Bluetooth is off on this device...`, because the OnePlus Bluetooth state was `BLE_ON` while classic Bluetooth was off. After Bluetooth Low Energy availability was checked as well, Nearby relay showed `Bluetooth relay is on. No nearby AeroVerse device is connected over Bluetooth yet.`, and `dumpsys bluetooth_manager` listed `Service 7a3e0c10-5b2f-4d6a-9c41-2f8e6b0a9d31, started true` for AeroVerse. Bluetooth relay was then turned off, and the saved setting is `bluetoothRelayEnabled: false`. The nearby devices permission remains allowed on the OnePlus because revoking it through adb was refused. The Xiaomi Bluetooth permissions are not granted, and granting them through adb was refused. A Bluetooth connection and message delivery between the two phones were not observed.

## 22 December 2026, Bluetooth test at 09:16

At 09:16 the Xiaomi 11i reported Bluetooth `enabled: true`, `state: ON`, and `bluetooth_on` 1. The OnePlus reported Bluetooth `enabled: false`, `state: BLE_ON`, and `bluetooth_on` 0. Both phones had AeroVerse Bluetooth relay saved as off, and relay chat was off on both.

At 09:17 `Bluetooth relay` was turned on in Nearby relay on the OnePlus. The screen showed `Bluetooth relay is on. No nearby AeroVerse device is connected over Bluetooth yet.` The AeroVerse GATT service `7a3e0c10-5b2f-4d6a-9c41-2f8e6b0a9d31` was registered and started. The AeroVerse Bluetooth scan failed with `java.lang.SecurityException: Need BLUETOOTH PRIVILEGED permission`. The Bluetooth scan statistics for AeroVerse showed `LE scans (started/stopped): 0 / 0`. `mAdvertisingServiceUuids` was empty, and no advertising start was logged. Bluetooth relay remains on in the saved OnePlus settings.

The Xiaomi stayed on the Settings page. Its saved setting is `bluetoothRelayEnabled: false`. Its permissions `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, and `BLUETOOTH_ADVERTISE` are `granted=false`. Xiaomi rejects adb input injection with `Injecting input events requires the caller ... to have the INJECT_EVENTS permission`, so Bluetooth relay could not be turned on there from the computer.

Stored chat messages on both phones are unchanged since 21 December. A Bluetooth connection and message delivery between the two phones were not observed.

## 22 December 2026, Bluetooth check at 09:37

At 09:37 the OnePlus reported Bluetooth `enabled: true` and `state: ON`. Its Bluetooth history shows it was disabled at 09:32:38 and enabled at 09:32:40. Nearby relay still showed `Bluetooth relay is on. No nearby AeroVerse device is connected over Bluetooth yet.`, but `dumpsys bluetooth_manager` no longer listed AeroVerse among registered Bluetooth apps, and the AeroVerse service `7a3e0c10-5b2f-4d6a-9c41-2f8e6b0a9d31` was absent. The app has no handling for Bluetooth being turned off and on again.

At 09:38 Bluetooth relay on the OnePlus was turned off and on again. After that, AeroVerse was registered as a Bluetooth scanner and server, the service `7a3e0c10-5b2f-4d6a-9c41-2f8e6b0a9d31` was started, and its scan statistics showed `LE scans (started/stopped): 1 / 0`. `mAdvertisingServiceUuids` was empty. The screen still showed `Bluetooth relay is on. No nearby AeroVerse device is connected over Bluetooth yet.` At 09:38 `Relay chat for joined rooms` on the OnePlus was on, and the stored relay state has `enabled: true`. At 09:37 it was off.

OnePlus Wi-Fi is disabled, and the OnePlus has no UDP socket on port 47831. The Xiaomi is connected to Wi-Fi `Jio-Joyville-5G_EXT` at `192.168.29.87`.

The Xiaomi reported Bluetooth `enabled: true` and `state: ON`. It stayed on the Settings page, its saved setting is `bluetoothRelayEnabled: false`, and its Bluetooth permissions remain `granted=false`. No AeroVerse Bluetooth service is registered on the Xiaomi.

Stored chat messages on both phones are unchanged since 21 December. A Bluetooth connection and message delivery between the two phones were not observed.

## 22 December 2026, Bluetooth connection and delivery at 09:41

At 09:41 both phones reported Bluetooth `enabled: true` and `state: ON`. On the Xiaomi, Bluetooth relay was on, relay chat was on, and `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, and `BLUETOOTH_ADVERTISE` were granted. Both phones showed `Bluetooth relay is on. Connected to 1 nearby AeroVerse device over Bluetooth.`

The Xiaomi Bluetooth history recorded `12-22 09:40:52.963 BLE-CONNECTED ac:d6:18 OnePlus 9 status = Success`. The Xiaomi AeroVerse GATT client was connected to `AC:D6:18:DA:7F:7E`, which is the OnePlus Bluetooth address. Both phones enabled notifications on characteristic `7a3e0c12-5b2f-4d6a-9c41-2f8e6b0a9d31`.

At 09:42:33 `Bluetooth delivery check.` was sent from the OnePlus in `Chat with Ankit Kumar`. The OnePlus stored it as outgoing `relayed`. The Xiaomi stored `Ankit Kumar: Bluetooth delivery check.` as incoming `received`, with the same relay frame id `5c66a744076ccaf9989dcaf9dabfc996`. The Xiaomi received count changed from 2 to 3. OnePlus Wi-Fi was disabled during this send. At 09:42:33 the OnePlus Bluetooth stack logged a GATT characteristic write to `4C:E0:DB:53:9A:67`.

The OnePlus conversation showed `Message sent on the local Wi-Fi link for Chat with Ankit Kumar. Delivery is not confirmed.` while Wi-Fi was disabled. Delivery from the Xiaomi to the OnePlus over Bluetooth was not tested, because the Xiaomi rejects adb input.

## 22 December 2026, Bluetooth delivery from the Xiaomi at 09:54

The user reported that Bluetooth chat was working after testing it. At 09:56 both phones had Wi-Fi disabled and Bluetooth `enabled: true`, `state: ON`. Both had the AeroVerse Bluetooth service `7a3e0c10-5b2f-4d6a-9c41-2f8e6b0a9d31` started, relay chat on, and Bluetooth relay on.

The Xiaomi stored two outgoing messages in `Chat with Ankit Kumar`: `T bluetooth delivery check` at 09:54:40 and `Bluetooth delivery check again` at 09:55:29, both `relayed`. The OnePlus stored both as incoming from Tanya Jha with status `received`: `Tanya Jha: T bluetooth delivery check` and `Tanya Jha: Bluetooth delivery check again`. The OnePlus conversation showed both as `Received` at 09:54 and 09:55. The OnePlus received count was 4.

The Xiaomi still stored `Ankit Kumar: Bluetooth delivery check.` from 09:42 as received. Bluetooth delivery was observed in both directions. Both conversations still showed `Message sent on the local Wi-Fi link for Chat with Ankit Kumar. Delivery is not confirmed.` while Wi-Fi was disabled.

## 22 December 2026, send status, message field, and send button

The send status in a conversation now names the transport selected in Settings. With `Use Bluetooth` selected, the OnePlus showed `Message sent over Bluetooth for Chat with Ankit Kumar. Delivery is not confirmed.` after `Status check.` was sent at 10:09. Retry status for retained messages uses the same selected transport name.

The message field starts at one line and grows as more lines are entered, up to 8 lines. On the OnePlus, a draft with five lines expanded the field to show all five lines. The draft was cleared without sending. The `Send message` text button is now a round icon button with a send icon. Its accessibility label and tooltip remain `Send message`.

`flutter analyze` found no issues. `flutter test` reported 161 passed, including a widget test for the expanding field and icon button. The debug APK, SHA-256 `ABEB93E3AC991A1F919FDE31BBDB7582B2E8158038A3AC854CC5DD4023D90038`, was installed on the OnePlus at 10:06:33 and on the Xiaomi at 10:06:42.

After installation, relay chat was off on both phones. On the OnePlus it was on again by 10:09, and its stored relay state had `enabled: true`. The Xiaomi relay chat remained off. The Xiaomi was dozing and locked, and `Status check.` was not stored in its conversation. The OnePlus Bluetooth client listed a connection to `4C:E0:DB:53:9A:67` that started at 10:06:57.

## 22 December 2026, Debug label and release build

`apps/mobile/lib/main.dart` sets `debugShowCheckedModeBanner: false` on `MaterialApp`, which hides the Flutter DEBUG banner on Android and iOS. A widget test checks that the banner is disabled and that no `CheckedModeBanner` is shown.

The iOS project was generated under `apps/mobile/ios` with bundle identifier `in.aeroverse.aeroverse` and deployment target 15.0. `CFBundleDisplayName` and `CFBundleName` are `AeroVerse`, and usage descriptions were added for Bluetooth, camera, location, microphone, photo library, and local network. On iOS, the encrypted store is kept in `Library/Application Support/aeroverse-store`, and chat request listening is allowed on iOS as well as Android. The iOS project has no native implementation of the Bluetooth, notification, file, location, microphone, or pressure channels used on Android.

`flutter build apk --release` built `apps/mobile/build/app/outputs/flutter-apk/app-release.apk` at 10:22:39, 75,470,742 bytes, SHA-256 `713A16D298C1EE07C8570494C2B6C4715DE8EC5AA21CD117C98BBCA6F394C86F`. `aapt dump badging` reported `application-label:'AeroVerse'` and no `application-debuggable`. The compiled manifest does not contain `debuggable`. The APK is signed with the certificate `CN=Android Debug`, the same certificate as the debug APK. It was installed on the OnePlus at 10:22:55 and on the Xiaomi at 10:22:58, and the installed APK hash matched on both. Screenshots of both phones at 10:23 showed the chat list with no DEBUG banner. Both installed packages had `pkgFlags=[ HAS_CODE ALLOW_CLEAR_USER_DATA ]`.

`flutter analyze` found no issues. `flutter test` reported 163 passed. `cargo test` for `crates/mls_core` reported 26 passed. `python -m pytest -q tests` reported 25 passed. `python -m ruff check packages tests` passed.

The iOS app was not built on this Windows computer. Installation on an iPhone and iOS behavior were not observed.

Documentation for installation, use, communication channels, settings, safety guidelines, and CI was added in `README.md` and `docs/`. GitHub Actions workflows for CI and release builds were added in `.github/workflows/`.

The private repository `https://github.com/ankitjha67/AeroVerse` was created and `main` was pushed. The first CI run, 50976083135, failed before any job started because line 63 of `.github/workflows/ci.yml` had an unquoted value containing a colon. After quoting that command, CI run 50976205466 on commit `187c437` passed all five jobs: Flutter analyze and tests, Python, Rust, iOS release app, and Android release APK.

The CI artifacts were downloaded. `AeroVerse-0.1.0-android.apk` is 75,470,642 bytes, SHA-256 `4FC1EA1818C44913ED6FF49BF5A955EE64E779D74206D4D86AD12CD2EE81A10D`, with label `AeroVerse` and signature certificate `CN=Android Debug`. `AeroVerse-0.1.0-ios-unsigned.ipa` is 8,311,640 bytes, SHA-256 `78BB906DF5ACEB6D272437DEA88F7F6EB1D84C95EB8355411282F9390D356B10`. Its `Info.plist` has `CFBundleDisplayName` AeroVerse, bundle identifier `in.aeroverse.aeroverse`, and minimum iOS 15.0. It contains the compiled `App.framework` and no `kernel_blob.bin`. The app bundle has no distribution signature or provisioning profile. It was not installed on an iPhone.

Device screenshots and exported data under `design-proposals` subfolders are excluded from the repository.

## 22 December 2026, flight group chat

The user noted that many competitor apps create a group chat based on the flight number, and chose: "Name the group after the flight number and date, and join it with a shared room code or QR code".

The new Flight group chat page has `Flight number`, filled from the profile when the profile has a flight number, `Flight date` in YYYY-MM-DD with a calendar picker, and `Room code` with `Create room code`. `Join flight group chat` joins a group named `Flight <flight number> on <date>`, for example `Flight AI101 on 2026-12-22`, as a group chat. Spaces in the flight number are ignored. The room key depends on the group name and the room code, using the existing room derivation. The page says that the flight number and date are public, that the room code keeps the group limited to people who received it, and that anyone who has the room code or QR code can join and read the group. Joining turns on the chat settings for local Wi-Fi. After joining, the page offers `Show group QR code` and `Open flight group chat`, and lists joined flight group chats.

The page opens from `New chat` with the `Flight group chat` choice, from `Flight group chat` under `Join a conversation` on Nearby relay, and from `Flight group chat` below `Flight number` on Profile and user cards. The existing room QR code carries the group name and code, so scanning it joins the same group.

`flutter analyze` found no issues. `flutter test` reported 169 passed, including 6 tests in `test/flight_group_test.dart`: the same flight number, date, and code give the same room on two sessions; a scanned group QR code joins that room; a different date or code gives a different room; invalid input and unaccepted or declined guidelines are rejected; the page joins from the profile flight number and shows the QR code; and New chat opens the page.

`flutter build apk --release` built the release APK at 11:57:32, 76,060,806 bytes, SHA-256 `03DC8F622B9EECDE1CF5D2EA996E2DB9F4264BDC5792767798B54A978FA1A41A`, label `AeroVerse`, signed with the local certificate whose SHA-256 is `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`. It was installed on the OnePlus and the Xiaomi, and the installed hash matched on both. At 11:58 both phones were locked, with `mDreamingLockscreen=true`, so the flight group chat was not opened on either phone. Delivery of flight group messages between the phones was not observed. These changes were committed in `6b29ff6` and published in release 0.1.1.

## 22 December 2026, releases and Android signing

Commit `6b29ff6`, "Add flight group chat and prepare version 0.1.1", was pushed to `main`. CI run 50991277935 passed. Tag `v0.1.1` started release workflow run 50992968875, which published https://github.com/ankitjha67/AeroVerse/releases/tag/v0.1.1 at 2026-12-22T06:55:44Z with `AeroVerse-0.1.1-android.apk`, `AeroVerse-0.1.1-ios-unsigned.ipa`, and `SHA256SUMS.txt`.

The downloaded Android APKs from releases 0.1.0 and 0.1.1 had signing certificate SHA-256 `2c0a382ead21292b191d7b5857af585145422615026e479186fc493f2b27e7b2` and `30d44e23ed59469f185c351319b24523104a70b15ac280a756de922586bab6fd`. The apps installed on the OnePlus and the Xiaomi had certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`. Android refuses an update signed with a different certificate.

`apps/mobile/android/app/build.gradle.kts` now signs release builds with the key in `apps/mobile/android/key.properties` when that file exists. The file is ignored by Git. GitHub Actions restores the keystore from the repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`, and checks the APK certificate. The version is 0.1.2 with versionCode 3. Commit `6e72839` pushed these changes. CI run 50996590721 failed in the Android certificate check. apksigner 37.0.0 on the runner prints `V2 Signer: certificate SHA-256 digest:`, and the check looked only for `Signer #1 certificate SHA-256 digest:`. Commit `1093f82` accepts either label and prints the apksigner output. CI run 50998849805 then passed all five jobs, and its Android APK had certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`.

Local checks before the signing commit: `flutter analyze` found no issues, `flutter test` reported 169 passed, pytest reported 25 passed, ruff passed, and the Rust tests reported 26 passed. The local release APK for 0.1.2 had versionCode 3 and certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`.

Tag `v0.1.2` points to commit `1093f82`. Release workflow run 51000825006 passed Checks, Android release APK, iOS release app, and Publish GitHub release. https://github.com/ankitjha67/AeroVerse/releases/tag/v0.1.2 was published at 2026-12-22T07:41:36Z and is the latest release.

| File | Size in bytes | SHA-256 |
| --- | --- | --- |
| `AeroVerse-0.1.2-android.apk` | 76,060,714 | `d07493f8a23a8f1b782316c5947e2282402e0fc2ec3ad9e5cb4460ac304b0b94` |
| `AeroVerse-0.1.2-ios-unsigned.ipa` | 8,389,306 | `a2aa1f313f7decd93434fbea1f2cd65825c7435fee607b52988a8644068042b6` |

The downloaded files matched `SHA256SUMS.txt`. The Android APK has package `in.aeroverse.aeroverse`, versionCode 3, versionName 0.1.2, label `AeroVerse`, and certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`. The iOS app has display name AeroVerse, version 0.1.2, build 3, the compiled `App.framework`, no `kernel_blob.bin`, and no provisioning profile.

`adb install -r` with the released Android APK succeeded on the OnePlus at 13:12:41 and on the Xiaomi at 13:12:48. Both phones then reported versionName 0.1.2 and versionCode 3. The OnePlus kept firstInstallTime 2026-12-14 10:33:45, and the Xiaomi kept firstInstallTime 2026-12-21 17:50:58. The APK pulled from each phone had the release SHA-256. Both phones were locked, so chats stored in the app were not checked after the update.

The repository has only the `main` branch and no pull requests. All commits were made on `main`. The signing key used for these releases is the Android debug key of the development computer, whose certificate name is `CN=Android Debug`.

## 22 December 2026, README update and release 0.1.3

The README was updated to mention flight group chat, list the app features, link directly to the release installation files, explain Android updates and the different signing keys of releases 0.1.0 and 0.1.1, add steps for joining a flight group chat, and add flight group chat to the platform support table.

Version 0.1.3 with versionCode 4 was prepared so the release includes the updated README. Version references in the app, documentation, and workflows were updated to 0.1.3. Local checks: `flutter analyze` found no issues, `flutter test` reported 169 passed, pytest reported 25 passed, ruff passed, and the Rust tests reported 26 passed. The local release APK had versionCode 4, versionName 0.1.3, and certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`.

Commit `6bcda2c`, "Update the README and prepare version 0.1.3", was pushed to `main`. CI run 51006338644 passed all five jobs, and its Android check reported certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`.

Tag `v0.1.3` points to commit `6bcda2c`. Release workflow run 51008581729 passed. https://github.com/ankitjha67/AeroVerse/releases/tag/v0.1.3 was published at 2026-12-22T08:28:11Z and is the latest release.

| File | Size in bytes | SHA-256 |
| --- | --- | --- |
| `AeroVerse-0.1.3-android.apk` | 76,060,714 | `9fb891b460dd733dc0921c08a96680ec79764c29abd9285f422e1182a9ff4a17` |
| `AeroVerse-0.1.3-ios-unsigned.ipa` | 8,389,318 | `a816c757d8074e51eca0d87abf6b1c0c5f1028f7fda5dd257b8558d7388da1cf` |

The downloaded files matched `SHA256SUMS.txt`. The Android APK has versionCode 4, versionName 0.1.3, label `AeroVerse`, and certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`. The iOS app has display name AeroVerse, version 0.1.3, build 4, no `kernel_blob.bin`, and no provisioning profile. The README at tag `v0.1.3` contains the Features section and names 0.1.3 as the latest release.

Before the update, both phones had versionName 0.1.2. `adb install -r` with the released 0.1.3 Android APK succeeded on the OnePlus at 13:59:34 and on the Xiaomi at 13:59:42. Both then reported versionName 0.1.3 and versionCode 4, kept their original firstInstallTime, and the APK pulled from each phone matched the release SHA-256.

The README on `main` was read from GitHub and contains the Features section. GitHub reports the repository visibility as public.

## Release 0.1.4 (22 December 2026)

https://github.com/ankitjha67/AeroVerse/releases/tag/v0.1.4 was published at 2026-12-22T12:22:11Z from commit `bcb1f55`. It is the latest release and contains the offline What's below map, worldwide places, and the recorded flight path. `AeroVerse-0.1.4-android.apk` is 82,678,355 bytes, SHA-256 `64f0c31f2c4e5da9d53c17cac737b7b8221a959a0421ce23b23d2685c3fcb3f9`, versionName 0.1.4, versionCode 5, signed with certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`. `AeroVerse-0.1.4-ios-unsigned.ipa` is 15,649,306 bytes, SHA-256 `9187e42b86adf9c87eb7ff3b9c3b14e36dded8cc78eec260fea3b1ddad31b8c5`, version 0.1.4, build 5. Both files contain the offline map assets and matched `SHA256SUMS.txt`. The released Android APK updated both phones from 0.1.3, and both kept their original firstInstallTime. Release workflow run 51050944739 succeeded after a rerun of the iOS job, whose first attempt did not receive a macOS runner. CI run 51049188610 passed.

## Offline map for What's below (22 December 2026)

The user asked: "Use all Free and Open source API Keys for Maps from any provider and What's Below should always work without WiFi or Data."

What's below no longer requests online Esri tiles. The map is drawn from `apps/mobile/assets/offline_map/offline_map.bin.gz`, 5,951,807 bytes, built from Natural Earth 1:10m version 5.1.1, which is public domain. It contains land, minor islands, lakes, rivers, country borders, state borders, marine areas, and geographic regions. `apps/mobile/assets/offline_map/world_places.tsv.gz`, 1,367,051 bytes, contains 70,232 populated places from GeoNames `cities5000`, licensed CC BY 4.0. These places are merged with the built-in list, and the page reported 70294 places offline. `ATTRIBUTION.txt` records both sources and states that no API key is used. `scripts/build_offline_map.py` converts the downloaded source files. The map shows attribution `Offline map. Map data: Natural Earth. Places: GeoNames, CC BY 4.0.`

The section `Where you are` names the country, state or region, water, lake, geographic area, and continent from the bundled map. Over water outside a country, the headline names the sea or lake. At 18.9000 N, 72.6000 E, off Mumbai, the headline changed from `Over Western Ghats (north)` to `Over the Arabian Sea`.

Rendering fixes: moving each longitude on its own toward the map center tore outlines that crossed the antimeridian relative to the center. Preview images then showed the Pacific Ocean and the upper Bay of Bengal in land color and Jaipur in water color. Each ring is now kept continuous and moved as a whole. Overlapping outlines are filled separately from holes, so overlaps do not cancel. Antarctica, which reaches the south pole, is closed along the bottom of the map, and features that span the world are drawn in neighboring copies. After these fixes, preview renders showed land color at Jaipur, the Alps, and Antarctica at 75 S 0 E, 72 S 140 E, 78 S 120 W, and 85 S 179.5 E, and water color over the Bay of Bengal, the Pacific Ocean, and the Caspian Sea. The Great Lakes showed lake color. Fiji near the antimeridian showed its islands. The vertical line along the antimeridian in Antarctica was removed by leaving the cut to the pole out of the outline. Map labels use the bundled Figtree font.

`apps/mobile/ios/Runner/LocationBridge.swift` implements the iOS location method and event channels for What's below. It requests when-in-use permission only when asked and does not change system settings. It is registered in `AppDelegate.swift` and included in the Xcode project. It was not compiled on this Windows computer. GitHub Actions CI run 51046969682 on commit `93af939` passed all five jobs, including the iOS release build. The downloaded iOS app `AeroVerse-0.1.4-ios-unsigned.ipa`, 15,649,305 bytes, SHA-256 `8F20BF647300035A43056C0A136B2379970F1AE20A9A69F346CDC82C5580582A`, has version 0.1.4 and build 5, display name AeroVerse, the offline map files, no debug kernel, and no provisioning profile. Its `Runner` executable contains `LocationBridge` and the channel name `in.aeroverse.aeroverse/location_updates`. It has not been observed on an iPhone. The downloaded Android APK `AeroVerse-0.1.4-android.apk`, 82,678,355 bytes, SHA-256 `E6CC57533B81A7B1610DFFB12F5B86C442B66F5502E5173DF7E8748780829021`, has versionName 0.1.4, versionCode 5, label AeroVerse, signing certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`, and the offline map files. The Flutter job reported 179 tests passed.

`flutter analyze` found no issues. `flutter test` reported 177 passed, including `test/offline_map_test.dart`. The release APK built at 15:01:33 is 82,662,079 bytes, SHA-256 `E05DECCB263A809E428B151647BB759FC7A897F32A09636F20856CA502439C10`, versionName 0.1.3, versionCode 4, label AeroVerse, certificate SHA-256 `d39c4ce7e48a56b560b9135b5ca587253c762b92f24442c3c3c1b9ade25190c6`. It contains the offline map, the worldwide places, and the attribution file. `adb install -r` succeeded on the OnePlus at 15:01:56 and on the Xiaomi at 15:02:01. The APK on each phone matched that SHA-256. Both phones reported `Active default network: none` and were dozing and locked, so What's below was not opened on either phone. These changes are not in release 0.1.3 and are included in release 0.1.4.

Flight path, requested on 22 December 2026: "Follow Position should use all free and open source API keys to track the Flight path". While Follow position is on, accepted device fixes are kept in memory as the flight path. The map draws it as an amber line, and the planned route from the flight plan stays cyan. The Flight path card shows the number of recorded positions, their time range, and the distance along the path. A gap of more than 10 minutes between fixes, stopping, or the app going to the background starts a new segment. Clear flight path asks for confirmation. Preview renders showed 8 positions and 232.7 km from Delhi to Jaipur, and 5 positions and 174.6 km across the antimeridian near Fiji. `flutter analyze` found no issues and `flutter test` reported 179 passed. The release APK built at 15:18:28 is 82,678,463 bytes, SHA-256 `0B217FC2EBADFE605B8E810BED911D01541CFF4C102A0CC2968AB130AA205FB0`. It was installed on the OnePlus at 15:18:42 and the Xiaomi at 15:18:46, and both installed copies matched that hash. Both phones were locked, so the flight path was not viewed on them. The recorded path uses the device location and needs no network connection or API key. It is not saved to disk and is lost when AeroVerse closes.

The offline map has coastlines, borders, rivers, lakes, and labels. It has no satellite imagery or street detail. A position still needs a location fix from a provider that is already on, or a flight plan estimate. What's below has not been observed on a moving aircraft. GPS reception inside an aircraft cabin depends on the device and where it is placed.
