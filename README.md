# AeroVerse

AeroVerse is an offline-first cabin companion for air travelers. It has local chat with individual and group conversations, nearby relay over local Wi-Fi and Bluetooth between devices that joined the same conversation, profile cards with personal QR codes, safety controls, and cabin tools such as What's below, a flight tracker, a packing checklist, and travel tools.

India is the default region. The radio policy fails closed: AeroVerse never turns on, switches, or probes a radio, and it sends only when the carrier, the device radio setting, and the crew permission all allow the selected transport.

AeroVerse is a development release, version 0.1.1. It is not a certified product, it is not an emergency or safety channel, and it does not use OpenMLS. Local data is encrypted with ChaCha20-Poly1305.

## Documentation

| Guide | Contents |
| --- | --- |
| [Installation](docs/INSTALLATION.md) | Install the Android APK, install or build the iOS app, build from source, update, and uninstall |
| [User guide](docs/USER_GUIDE.md) | First launch, safety guidelines, starting chats with QR codes, chat requests, chat features, profile, and tools |
| [Communication channels](docs/CHANNELS.md) | Wi-Fi local relay, Bluetooth relay, local networks and hotspots, individual and group conversations, and limits |
| [Settings](docs/SETTINGS.md) | Every setting, its default, and the settings required to enable chat and the other features |
| [Safety guidelines](docs/SAFETY_GUIDELINES.md) | The agreement shown on first launch, what happens when it is declined, reports, blocking, and export |
| [Development and CI](docs/DEVELOPMENT.md) | Repository layout, local checks, GitHub Actions workflows, and release builds |
| [Regional compliance](docs/REGIONAL_COMPLIANCE.md) | Transport rules for India, the United States, the European Union, and other regions |

Engineering status is recorded in [vault/01_CONTEXT.md](vault/01_CONTEXT.md). The process is described in [AGENTS.md](AGENTS.md) and [vault/AEROVERSE_STARTUP.md](vault/AEROVERSE_STARTUP.md).

## Download

Release builds are attached to the [GitHub releases](https://github.com/ankitjha67/AeroVerse/releases) page:

- `AeroVerse-0.1.1-android.apk`: Android release build.
- `AeroVerse-0.1.1-ios-unsigned.ipa`: iOS release build without an Apple distribution signature. It must be signed with an Apple developer identity before it can be installed on an iPhone or iPad. See [Installation](docs/INSTALLATION.md#ios).
- `SHA256SUMS.txt`: checksums of the release files.

The Flutter debug banner is turned off, so neither the Android app nor the iOS app shows a DEBUG label.

## Quick start

1. Install and open AeroVerse.
2. Read the safety guidelines and tap **I accept the safety guidelines**. Until you accept, no other feature is available.
3. Open **Settings**, then **Profile and user cards**, enter your name, and tap **Save profile**.
4. Tap **Show my personal QR code** and let the other person scan it, or scan their QR code with **Scan QR code**.
5. Accept the confirmation. Accepting turns on the chat settings for local Wi-Fi and sends a chat request.
6. The other person gets a request with **Accept** and **Decline**. Accepting approves the conversation and turns on their chat settings for local Wi-Fi.
7. For Bluetooth, open **Tools**, then **Nearby relay**, and turn on **Bluetooth relay** on each device. Bluetooth must already be on in the device settings, and the nearby devices permission must be allowed.

Details are in the [User guide](docs/USER_GUIDE.md) and [Settings](docs/SETTINGS.md).

## Platform support

| Feature | Android | iOS |
| --- | --- | --- |
| Local chats, drafts, and encrypted storage | Yes | Yes |
| Safety guidelines, reports, blocking, and muting | Yes | Yes |
| QR codes shown on screen | Yes | Yes |
| QR code scanning with the camera | Yes | Yes |
| Wi-Fi local relay | Yes, observed between two Android phones | Built, not observed on an iPhone. iOS requires Apple's multicast networking entitlement for broadcast traffic on the local network, and this build does not include that entitlement. |
| Bluetooth relay | Yes, observed between two Android phones | Not available. The Bluetooth switch says that Bluetooth relay is available on Android phones. |
| Message and chat request notifications and notification sounds | Yes | Not available. The iOS notification channel is not implemented. Chat requests still appear as a dialog inside the app while it is open. |
| File attachments, profile photo selection, QR code from an image, and export to a file | Yes | Not available. These use the Android file picker. |
| Device location for What's below, microphone for noise level, and pressure sensor | Yes, when the device provides them | Not available |
| Flight tracker, weather, map tiles, and currency rates | Need an internet connection | Need an internet connection |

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
