# AeroVerse

AeroVerse is an offline-first cabin companion for air travelers. It has local chat with individual and group conversations, flight group chats named after the flight number and flight date, nearby relay over local Wi-Fi and Bluetooth between devices that joined the same conversation, profile cards with personal QR codes, safety controls, and cabin tools such as What's below, a flight tracker, a packing checklist, and travel tools.

India is the default region. The radio policy fails closed: AeroVerse never turns on, switches, or probes a radio, and it sends only when the carrier, the device radio setting, and the crew permission all allow the selected transport.

AeroVerse is a development release, version 0.1.4. It is not a certified product, it is not an emergency or safety channel, and it does not use OpenMLS. Local data is encrypted with ChaCha20-Poly1305.

## Documentation

| Guide | Contents |
| --- | --- |
| [Installation](docs/INSTALLATION.md) | Install the Android APK, install or build the iOS app, build from source, update, and uninstall |
| [User guide](docs/USER_GUIDE.md) | First launch, safety guidelines, starting chats with QR codes, chat requests, flight group chat, chat features, profile, and tools |
| [Communication channels](docs/CHANNELS.md) | Wi-Fi local relay, Bluetooth relay, local networks and hotspots, individual and group conversations, and limits |
| [Settings](docs/SETTINGS.md) | Every setting, its default, and the settings required to enable chat and the other features |
| [Safety guidelines](docs/SAFETY_GUIDELINES.md) | The agreement shown on first launch, what happens when it is declined, reports, blocking, and export |
| [Development and CI](docs/DEVELOPMENT.md) | Repository layout, local checks, GitHub Actions workflows, and release builds |
| [Regional compliance](docs/REGIONAL_COMPLIANCE.md) | Transport rules for India, the United States, the European Union, and other regions |

Engineering status is recorded in [vault/01_CONTEXT.md](vault/01_CONTEXT.md). The process is described in [AGENTS.md](AGENTS.md) and [vault/AEROVERSE_STARTUP.md](vault/AEROVERSE_STARTUP.md).

## Features

- **Individual and group chat.** Conversations have replies, emoji and reactions, starred messages, pinning, archiving, muting, editing, forwarding, and deletion. The message field grows with longer text, up to eight lines.
- **Flight group chat.** The group is named after the flight number and flight date, for example `Flight AI101 on 2026-12-22`. Passengers join it with a shared room code or the group QR code. The same flight number on another date is a separate group.
- **QR codes.** Each person can show a personal QR code. Conversations can be shared as QR codes. Scanning a QR code asks you to accept or decline it.
- **Chat requests.** When someone scans a personal QR code and accepts it, the other person receives a request with the key fingerprint and can accept or decline. On Android, the request can also appear as a notification.
- **Nearby relay.** Messages travel between devices that joined the same conversation, over a local Wi-Fi network they have already joined or over Bluetooth on Android. Only participants of joined conversations forward that conversation's messages.
- **Encrypted messages and storage.** Relay message content is encrypted, and each frame is signed by the sending device. Data stored on the device is encrypted with ChaCha20-Poly1305.
- **Profile cards.** A card can include a name, bio, seat number, flight number, cabin status, languages, interests, and other details. A profile photo is saved encrypted on the device on Android.
- **Safety controls.** The safety guidelines must be accepted before any feature is available. Declining leaves every feature unavailable until the app is opened again and the guidelines are accepted. Messages can be reported, and senders can be blocked or muted. Reports stay on the device until they are exported.
- **Cabin tools.** What's below shows nearby places and an offline world map from data stored in the app, using Natural Earth map data and GeoNames places. It needs no Wi-Fi, mobile data, or map API key. While Follow position is on, What's below records the flight path from the device location and draws it on the offline map. Other tools include a packing checklist, emergency information, airport information, a phrasebook, a unit converter, a jet lag calculator, and travel tools.
- **Settings in one place.** Profile, notifications and sounds, region, communication, nearby relay, safety and reports, and app information are on the Settings page.

## Download

The latest release is [AeroVerse 0.1.4](https://github.com/ankitjha67/AeroVerse/releases/tag/v0.1.4). All release builds are on the [GitHub releases](https://github.com/ankitjha67/AeroVerse/releases) page:

- [`AeroVerse-0.1.4-android.apk`](https://github.com/ankitjha67/AeroVerse/releases/download/v0.1.4/AeroVerse-0.1.4-android.apk): Android release build.
- [`AeroVerse-0.1.4-ios-unsigned.ipa`](https://github.com/ankitjha67/AeroVerse/releases/download/v0.1.4/AeroVerse-0.1.4-ios-unsigned.ipa): iOS release build without an Apple distribution signature. It must be signed with an Apple developer identity before it can be installed on an iPhone or iPad. See [Installation](docs/INSTALLATION.md#ios).
- [`SHA256SUMS.txt`](https://github.com/ankitjha67/AeroVerse/releases/download/v0.1.4/SHA256SUMS.txt): checksums of the release files.

The Flutter debug banner is turned off, so neither the Android app nor the iOS app shows a DEBUG label.

### Updating Android

From version 0.1.2, the Android release APK is signed with one key, and GitHub Actions checks its signing certificate. Release 0.1.3 installed over the earlier builds on the two Android test phones, and both phones kept their original first installation time.

The Android APKs in releases 0.1.0 and 0.1.1 were signed with different keys. Android refuses to install an update signed with a different key. If you installed one of those APKs, export your data from **Settings**, then **Safety and reports**, before you uninstall it and install 0.1.4. See [Installation](docs/INSTALLATION.md#build-from-source).

## Quick start

1. Install and open AeroVerse.
2. Read the safety guidelines and tap **I accept the safety guidelines**. Until you accept, no other feature is available.
3. Open **Settings**, then **Profile and user cards**, enter your name, and tap **Save profile**.
4. Tap **Show my personal QR code** and let the other person scan it, or scan their QR code with **Scan QR code**.
5. Accept the confirmation. Accepting turns on the chat settings for local Wi-Fi and sends a chat request.
6. The other person gets a request with **Accept** and **Decline**. Accepting approves the conversation and turns on their chat settings for local Wi-Fi.
7. For Bluetooth, open **Tools**, then **Nearby relay**, and turn on **Bluetooth relay** on each device. Bluetooth must already be on in the device settings, and the nearby devices permission must be allowed.

### Join a flight group chat

1. Open **New chat**, choose **Flight group chat**, and tap **Continue**.
2. Check the **Flight number** and the **Flight date**.
3. Tap **Create room code** to start the group, or enter the **Room code** shared by the person who started it.
4. Tap **Join flight group chat**.
5. Tap **Show group QR code** to share the group with other passengers on the flight.

Anyone who has the room code or QR code can join and read the group, so share it only with passengers on this flight who should join.

Details are in the [User guide](docs/USER_GUIDE.md) and [Settings](docs/SETTINGS.md).

## Platform support

| Feature | Android | iOS |
| --- | --- | --- |
| Local chats, drafts, and encrypted storage | Yes | Yes |
| Safety guidelines, reports, blocking, and muting | Yes | Yes |
| QR codes shown on screen | Yes | Yes |
| QR code scanning with the camera | Yes | Yes |
| Flight group chat | Yes. Joining was checked in automated tests. Delivery of flight group messages between phones was not observed. | Joining is available in the app. Message delivery depends on Wi-Fi local relay, which was not observed on an iPhone. |
| Wi-Fi local relay | Yes, observed between two Android phones | Built, not observed on an iPhone. iOS requires Apple's multicast networking entitlement for broadcast traffic on the local network, and this build does not include that entitlement. |
| Bluetooth relay | Yes, observed between two Android phones | Not available. The Bluetooth switch says that Bluetooth relay is available on Android phones. |
| Message and chat request notifications and notification sounds | Yes | Not available. The iOS notification channel is not implemented. Chat requests still appear as a dialog inside the app while it is open. |
| File attachments, profile photo selection, QR code from an image, and export to a file | Yes | Not available. These use the Android file picker. |
| Device location for What's below, microphone for noise level, and pressure sensor | Yes, when the device provides them | Location support is included in the iOS app built by GitHub Actions and has not been observed on an iPhone. Microphone and pressure sensor are not available. |
| Offline map and worldwide places in What's below | Yes, stored in the app | Yes, stored in the app. The iOS app built by GitHub Actions contains these files and has not been observed on an iPhone. |
| Flight tracker, weather, and currency rates | Need an internet connection | Need an internet connection |

## Checks

```text
cargo test --offline --manifest-path crates/mls_core/Cargo.toml
python -m pytest -v tests
python -m ruff check packages tests
cd apps/mobile
flutter analyze
flutter test
```

GitHub Actions runs these checks, builds the Android release APK, and builds the iOS release app on a macOS runner. See [Development and CI](docs/DEVELOPMENT.md).

## Repository layout

```text
apps/mobile/        Flutter app for Android and iOS
crates/mls_core/    Rust room state, radio policy, encrypted store, and queue
packages/domain/    Python domain logic for flight context, offline packs, and places
tests/              Python tests
data/places/        Offline places list used by What's below
apps/mobile/assets/offline_map/  Offline map from Natural Earth and worldwide places from GeoNames, with attribution
scripts/build_offline_map.py  Converts the downloaded Natural Earth and GeoNames files into the bundled offline map
docs/               Installation, usage, channels, settings, safety, and CI guides
vault/              PRD, live context, tasks, handoff, architecture, and contracts
design-proposals/   Design previews for the Cabin Night interface
scripts/            Device test helper
.github/workflows/  Continuous integration and release builds
```

## Limits

- Chat status is local. It does not confirm that the other device received or read a message.
- Anyone who knows a conversation's room name and code can read that conversation. Share codes only with its participants.
- Anyone on the same Wi-Fi network can capture packets. Message content is encrypted, but captured packets still show the room id, hop count, and times, and packets can be dropped or delayed.
- A device id links messages signed by the same key. It does not prove who uses the device.
- C01 and C03 to C30 from the Master PRD have no source text in this repository and remain open.
- Compliance with the laws of each country and airline has not been legally reviewed.
