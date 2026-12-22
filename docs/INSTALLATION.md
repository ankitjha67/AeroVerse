# Installation

## Requirements

| Platform | Requirement |
| --- | --- |
| Android | Android phone. Tested on Android 13 and Android 14. Allow installation from the source you use to open the APK. |
| iOS | iPhone or iPad with iOS 15.0 or later, and an Apple developer identity to sign the app. |
| Building from source | Flutter 3.47.2 with Dart 3.13.2, Android SDK with build tools, JDK 17, Rust stable for `crates/mls_core`, and Python 3.13 with `pytest` and `ruff`. Building the iOS app also needs macOS and Xcode. |

## Android

### Install the release APK

1. Open the [GitHub releases](https://github.com/ankitjha67/AeroVerse/releases) page and download `AeroVerse-0.1.1-android.apk`.
2. Optionally compare its SHA-256 checksum with `SHA256SUMS.txt`.
3. Open the APK on the phone. If Android asks, allow installation from that app, such as the browser or file manager.
4. Tap **Install**, then open **AeroVerse**.
5. Accept the safety guidelines as described in [Safety guidelines](SAFETY_GUIDELINES.md).

The app name on the home screen is **AeroVerse**. The release build does not show a DEBUG label.

### Install with adb

```text
adb devices
adb -s <device-serial> install -r AeroVerse-0.1.1-android.apk
```

`-r` updates an existing installation and keeps its data when the installed app has the same signature.

### Android permissions

AeroVerse asks for a permission only when the feature that needs it is used.

| Permission | Used for |
| --- | --- |
| Nearby devices: Bluetooth scan, connect, and advertise | Bluetooth relay, when you turn it on |
| Notifications | New message notifications and chat request notifications on Android 13 and later |
| Camera | Scanning AeroVerse QR codes |
| Location | What's below and sharing a position when you choose to. Reading the Wi-Fi network name on the Nearby relay page |
| Microphone | Noise level |
| Photos and files | Profile photo, QR code from an image, attachments, and export |

## iOS

The iOS release on GitHub is `AeroVerse-0.1.1-ios-unsigned.ipa`. It is built in release mode on a macOS runner and is not signed with an Apple distribution certificate. Apple requires every app installed on an iPhone or iPad to be signed, so sign it before installing.

The iOS app shows the name **AeroVerse** and does not show a DEBUG label.

### Build and sign with Xcode

1. On a Mac, install Flutter 3.47.2 and Xcode, and sign in to Xcode with your Apple ID under **Xcode**, **Settings**, **Accounts**.
2. Get the source:
   ```text
   git clone https://github.com/ankitjha67/AeroVerse.git
   cd AeroVerse/apps/mobile
   flutter pub get
   ```
3. Open `ios/Runner.xcworkspace` in Xcode.
4. Select the **Runner** target, open **Signing & Capabilities**, turn on **Automatically manage signing**, and choose your team.
5. If Xcode reports that the bundle identifier `in.aeroverse.aeroverse` is not available to your team, change it to an identifier that belongs to your team.
6. Connect the iPhone, select it as the run destination, and choose **Product**, **Run**. For a release build, use **Product**, **Archive**, then distribute it with Xcode.
7. On the iPhone, if iOS asks you to trust the developer, open **Settings**, **General**, **VPN & Device Management**, and trust the developer certificate.

From the command line, a release build for a connected device is:

```text
cd apps/mobile
flutter build ios --release
```

An unsigned build, as produced by CI, is:

```text
flutter build ios --release --no-codesign
```

### iOS permissions

The iOS app includes usage descriptions for Bluetooth, the camera, location, the microphone, the photo library, and the local network. iOS shows these when a feature asks for access.

### iOS feature limits

Bluetooth relay, notifications, file selection, export to a file, device location, the microphone, and the pressure sensor use native Android code that has no iOS counterpart in this release. Wi-Fi local relay on iOS needs Apple's multicast networking entitlement to send and receive broadcast traffic, and this build does not include it. The table in the [README](../README.md#platform-support) lists what works on each platform.

## Build from source

```text
git clone https://github.com/ankitjha67/AeroVerse.git
cd AeroVerse/apps/mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The Android release APK is written to `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`.

The release build is signed with the Android debug key from the build machine, as configured in `apps/mobile/android/app/build.gradle.kts`. This lets it update an earlier installation signed with the same key. Builds from different machines can have different debug keys. If Android refuses an update because the signatures differ, export your data first as described in [Safety guidelines](SAFETY_GUIDELINES.md#keep-a-copy-before-uninstalling), uninstall the old app, and install the new one. For distribution through an app store, configure your own release signing key.

## Update

Install the new APK over the existing app. Updating without uninstalling keeps chats, reports, and settings stored inside the app. After an update, relay chat that was on before the update is restored as off. Turn on **Relay chat for joined rooms** again under **Tools**, then **Nearby relay**, if you want to keep sending and receiving relay messages.

## Uninstall

Uninstalling removes the chats, safety reports, and other data stored inside the app. Export a copy first: open **Settings**, then **Safety and reports**, and tap **Export all chats and reports**.
