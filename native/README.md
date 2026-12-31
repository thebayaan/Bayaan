# Bayaan Native (Rust Core + Native Swift iOS + Native Kotlin Android)

This directory contains the ground-up native architecture of **Bayaan** built around a **shared Rust core (`UniFFI`)** powering thin native **Swift 6 / SwiftUI / UIKit / AVFoundation** (iOS) and **Kotlin / Jetpack Compose / Material 3 / Media3 / Glance** (Android) apps.

> **Isolation Guarantee:** Everything in `native/` is completely self-contained on `main` in `thebayaan/Bayaan` and does **not** modify or affect the root React Native / Expo app, its Metro/Babel/TypeScript/ESLint/Jest configuration, or its `ios/` / `android/` directories. Bundled Quran databases, fonts, locales, catalogs, and audio are staged read-only from the parent checkout (`..`).

## Directory Layout

```text
native/
├── Cargo.toml                 # Rust workspace (resolver 2, edition 2024, 9 crates)
├── Cargo.lock
├── crates/
│   ├── bayaan-models/         # Shared UniFFI value types, VerseKey validation, BayaanError
│   ├── bayaan-quran/          # 114 surahs, 8 Digital Khatt Rewayat, normalizer, nav parser
│   ├── bayaan-i18n/           # 20-language localization engine, plurals, digits, RTL rules
│   ├── bayaan-db/             # SQLite adapters (search, i'rab, word study, WBW, timestamps, WAL UserDb, RN v2 migrator)
│   ├── bayaan-mushaf/         # 604p Madani / 604p IndoPak / QCF V4 layout + bounded LRU page cache
│   ├── bayaan-audio/          # Multi-source audio arbiter FSM (Main / Mushaf / Adhkar / Ambient) + LockScreenMetadata
│   ├── bayaan-hifz/           # Offline Tilawa 2.0 DSP (fbank), VAD, CTC aligner, Which Ayah & Practice engines
│   ├── bayaan-content/        # Home shelves, Adhkar v9 engine, reciters/catalogs, downloads, tafseer/translations, widgets & Car planners
│   └── bayaan-ffi/            # Zero-panic UniFFI facade (`BayaanEngine`) + `uniffi-bindgen` CLI
├── ios/
│   ├── Package.swift          # Swift 6 packages (`BayaanCoreModels`, `BayaanFFI`, `BayaanRustBridge`, `BayaanUI`)
│   ├── project.yml            # XcodeGen spec (`Bayaan`, `BayaanWidgets`, `BayaanShareExtension`, CarPlay)
│   ├── BayaanApp/             # Thin iOS host app, CarPlay scene, App Intents
│   ├── BayaanWidgets/         # Home/Lock Screen widgets, Control Center, Live Activities
│   ├── ShareExtension/        # Native Share Extension
│   ├── Sources/               # SwiftUI / UIKit presentation layer & UniFFI bridge
│   └── Tests/                 # SwiftPM + live Rust UniFFI tests, XCUITest suites
├── android/
│   ├── settings.gradle.kts    # Gradle 8.11.1 / AGP 8.9 / Kotlin 2.1.20 (`:app`, opt-in `:benchmark`)
│   ├── app/                   # Native Jetpack Compose Material 3 app, Media3, Android Auto, 12 Glance widgets, RN v2 migrator, JVM & Robolectric tests
│   └── benchmark/             # Physical-device Macrobenchmark module (`ColdStartupBenchmark`, `MushafScrollBenchmark`)
├── docs/                      # Architecture, verified schemas, UI spec, Android parity matrix, reviewer guide
├── licenses/                  # Third-party license notices (GPL-3.0, NPL-1.2, MIT)
└── scripts/                   # Asset staging (iOS & Android), ORT staging, UniFFI bindgen, XCFramework build, Zero-RN audits
```

## Quick Start

All commands below are run from inside `native/`:

```bash
cd native
```

### 1. Rust Core & UniFFI Verification

```bash
./scripts/sync-assets.sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
./scripts/build-uniffi.sh --check
```

### 2. Run Swift 6 ↔ Live Rust UniFFI Integration Tests (iOS)

```bash
./scripts/sync-assets.sh
cargo build -p bayaan-ffi
(cd ios && swift test -Xlinker -L../target/debug -Xlinker -lbayaan_ffi -Xlinker -rpath -Xlinker "$(cd ../target/debug && pwd)")
```

### 3. Build & Run the Native iOS App (Xcode)

Prerequisites: `rustup target add aarch64-apple-ios aarch64-apple-ios-sim` and `xcodegen`.

```bash
# Build Rust BayaanCore.xcframework (iOS arm64 device + arm64 simulator)
./scripts/build-xcframework.sh

# Stage pinned ONNX Runtime XCFramework (for offline Tilawa recitation). When its download host fails, the
# script takes the same version from Microsoft's NuGet package, pinned by its hash
./scripts/stage-ios-ort.sh

# Stage Bayaan databases, fonts, locales, catalogs & audio from the parent checkout
./scripts/stage-ios-assets.sh --profile phone

# Generate Bayaan.xcodeproj (gitignored) and open in Xcode
(cd ios && xcodegen generate)
open ios/Bayaan.xcodeproj
```

The live reciter catalogue is off until the build sets `BAYAAN_API_KEY`. Release builds pass
`BAYAAN_API_KEY=...` as an `xcodebuild` build setting, and `BAYAAN_KILLSWITCH_URL=...` to be able to
switch the backend off remotely. A blank value means off.

### 4. Build & Verify the Native Android App (Linux / Android SDK 36 + NDK r27)

Prerequisites: JDK 17, Android SDK 35/36, NDK r27 (`27.2.12479018`), `rustup target add armv7-linux-androideabi aarch64-linux-android i686-linux-android x86_64-linux-android`, and `cargo-ndk`.

```bash
# Cross-compile 16 KB page-size aligned Rust JNI libraries for every ABI the app ships
CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384" \
CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384" \
CARGO_TARGET_I686_LINUX_ANDROID_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384" \
CARGO_TARGET_X86_64_LINUX_ANDROID_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384" \
cargo ndk --platform 24 -t armeabi-v7a -t arm64-v8a -t x86 -t x86_64 -o android/app/src/main/jniLibs \
  build --manifest-path crates/bayaan-ffi/Cargo.toml --release --no-default-features --lib

# Stage offline databases, fonts, locales, catalogs, licenses & audio
./scripts/stage-android-assets.sh --profile phone

# Run unit, live-JNI, Robolectric & Roborazzi tests or build Release APK/AAB
(cd android && ./gradlew testDebugUnitTest lintDebug assembleRelease bundleRelease)
```

A release build that reports crashes (`BAYAAN_SENTRY_DSN`) also needs `BAYAAN_PROGUARD_UUID`, a new UUID for each build. Upload the mapping under the same UUID, otherwise the stack traces stay obfuscated:

```bash
sentry-cli upload-proguard --uuid "$BAYAAN_PROGUARD_UUID" android/app/build/outputs/mapping/release/mapping.txt
```

### 5. Source-Tree Zero-RN Audits (iOS & Android)

```bash
./scripts/audit-zero-rn.sh
./scripts/audit-android-zero-rn.sh --source-only
```

### 6. Use the Running Apps (Emulator & Simulator)

`.github/workflows/native.yml` opens both apps after every push and uses them the way a person does. The
same scripts run on your own machine; each explains its options and prerequisites at the top.

| Script | What it does |
| --- | --- |
| `smoke-android.sh`, `smoke-ios.sh` | Opens every main screen, also in Arabic, in the dark, with large text and on a tablet, and saves a picture of each. |
| `walk-android.py`, `walk-ios.sh` | Plays, reads, bookmarks, takes notes, highlights, searches, makes a playlist, restarts, and checks what the screen shows. On iOS the flows are the UI tests `AppWalk*UITests`. |
| `interrupt-android.py` | Phone calls, an alarm, unplugged headphones, headset buttons, a lost network and a killed app during playback. |
| `walk-android-<part>.py`, `AppWalk<Part>UITests` | Longer walks through one part of the app each: browsing, listening, reading, adhkar and widgets, hard conditions such as a full disk. |
| `walk-android-monkey.py` | Random taps, swipes and keys that look for crashes. |
| `walk-android-memory.py` | The same action many times over, such as 120 page turns, to see whether memory, threads or open files keep growing. |
| `upgrade-lab.py`, `upgrade-lab-ios.py` | Fills the React Native app with data, installs the native app over it and compares every saved item. Fails when one is lost or changed. |

The longer ones are in `.github/workflows/native-on-request.yml` and do not run after every push. A push
starts them when its message asks for them. Once the file is on `main`, GitHub's Actions page starts them
too; write the names there without brackets.

| In the message | What starts |
| --- | --- |
| `[android-walks]`, `[ios-walks]` | All longer walks; `[android-walks-browse]` or `[ios-walks-browse]` starts only that part. |
| `[old-android]`, `[ios-18]` | The screens and the first walk on Android 8 to 11, 13, 14 and 16, and on iOS 18, the oldest iOS the app runs on. iOS 18 also gets touches beside the floating bars and a swipe through a sheet, where it behaves unlike iOS 26. |
| `[android-store]` | The bundle for Google Play: built, audited, and run with its code for 64-bit and for 32-bit phones. |
| `[upgrade-lab]`, `[upgrade-lab-ios]` | The update from the React Native app. For iOS this only builds both apps. |
| `[compare-android]`, `[compare-ios]` | Pictures of the same screens in both apps, to look at side by side. |
| `[upgrade-lab] [disk]` | The same with a full disk only. The published APK holds arm64 code only and does not start on this emulator. |
| `[upgrade-lab-ios-run]` | The update on an iPhone simulator, with the apps built last. |

Every run keeps its pictures as an artifact. A walk can pass while the text in a picture is broken, so
look at them before a release.

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md)
- [Verified SQLite & Data Schemas](docs/SCHEMAS.md)
- [Android Feature Parity Matrix](docs/ANDROID_PARITY_MATRIX.md)
- [Reviewer Guide](docs/REVIEW_GUIDE.md)
- [UI Design Specification](docs/UI_DESIGN_SPEC.md)
