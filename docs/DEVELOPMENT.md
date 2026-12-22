# Development and CI

## Tools

| Tool | Version used |
| --- | --- |
| Flutter | 3.47.2, stable channel |
| Dart | 3.13.2 |
| Rust | stable, 1.100.1 |
| Python | 3.13, with pytest 9.1.1 and ruff 0.15.20 |
| JDK | 17 |
| Android SDK | compile SDK 36 |
| Xcode | for iOS builds on macOS |

## Local checks

From the repository root:

```text
cargo test --offline --manifest-path crates/mls_core/Cargo.toml
python -m pytest -v tests
python -m ruff check packages tests
```

From `apps/mobile`:

```text
flutter pub get
flutter analyze
flutter test
```

## Builds

Android release APK, from `apps/mobile`:

```text
flutter build apk --release
```

Output: `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`.

iOS release app, from `apps/mobile` on macOS:

```text
flutter build ios --release --no-codesign
```

Output: `apps/mobile/build/ios/iphoneos/Runner.app`. Add an Apple signing identity to produce an app that can be installed on a device. See [Installation](INSTALLATION.md#ios).

The Flutter debug banner is disabled with `debugShowCheckedModeBanner: false` in `apps/mobile/lib/main.dart`, for Android and iOS.

## GitHub Actions

### CI

`.github/workflows/ci.yml` runs on every push and pull request, and can be started manually.

| Job | Runner | Steps |
| --- | --- | --- |
| Rust | Ubuntu | `cargo test` for `crates/mls_core` |
| Python | Ubuntu | `python -m pytest -v tests` and `python -m ruff check packages tests` |
| Flutter | Ubuntu | `flutter analyze` and `flutter test` |
| Android release APK | Ubuntu | `flutter build apk --release`, checks that the APK is not debuggable and that it is signed with the expected release key, and uploads `AeroVerse-0.1.4-android.apk` |
| iOS release app | macOS | `flutter build ios --release --no-codesign`, checks the app name and that the build is a release build, and uploads `AeroVerse-0.1.4-ios-unsigned.ipa` |

### Release

`.github/workflows/release.yml` runs when a tag starting with `v` is pushed, and can be started manually. It runs the same checks, builds the Android and iOS release files, writes `SHA256SUMS.txt`, and attaches the files to a GitHub release for that tag.

```text
git tag v0.1.4
git push origin v0.1.4
```

## Project notes

- The Android release build is signed with the key described in `apps/mobile/android/key.properties` when that file exists. Without it, the build uses the debug signing key of the build machine. GitHub Actions restores the signing key from the repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`, and checks the APK signing certificate. See [Installation](INSTALLATION.md#build-from-source).
- On Android, the encrypted store is in the app's `no_backup` directory. On iOS, it is in `Library/Application Support`.
- Native Android code in `apps/mobile/android/app/src/main/kotlin/in/aeroverse/aeroverse/` implements Bluetooth relay, notifications, file selection and saving, location, microphone, pressure, and network information. The iOS project does not implement these channels yet.
- Screenshots captured from test phones and exported data are excluded from the repository by `.gitignore`.
