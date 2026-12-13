# Bayaan 4.0 (`bayaan-native`) — Reviewer Guide

A fast, scannable walkthrough of the **Bayaan 4.0** Rust core, UniFFI boundary, native Android (Jetpack Compose + Media3), native iOS/macOS (Swift 6 + SwiftUI + AVFoundation), and live cloud CI artifacts.

> For deep architecture rationale and exact SQLite table/column specs, also see [`docs/ARCHITECTURE.md`](ARCHITECTURE.md) and [`docs/SCHEMAS.md`](SCHEMAS.md).

---

## 1. Repository Map (7 Rust Crates + Native Android + Native iOS)

| Layer | Path | Key Responsibility |
| --- | --- | --- |
| **Shared Models** | [`crates/bayaan-models/`](../crates/bayaan-models/src/lib.rs) | Pure value types (`VerseKey`, `SurahMeta`, `PageLayout`, `AudioTrack`, `PlaybackState`, `PlayerCommand`, `BayaanError`) exported directly via UniFFI |
| **Quran Domain** | [`crates/bayaan-quran/`](../crates/bayaan-quran/src/lib.rs) | 114-surah catalog (6,236 verses), all 8 Digital Khatt Rewayat, Madani (604p) & IndoPak (610p) bounds, multi-script normalizer & navigation parser |
| **Localization** | [`crates/bayaan-i18n/`](../crates/bayaan-i18n/src/lib.rs) | 20 shipped languages, exact CLDR cardinal plurals, localized number/digit formatting, lazy 2-language `LocaleStore`, sacred-terminology QA |
| **SQLite Engine** | [`crates/bayaan-db/`](../crates/bayaan-db/src/lib.rs) | Read-only adapters (`SearchDb`, `IrabDb` w/ PR #522 `deflate-raw`, `WordStudyDb`, `WbwDb`, `TimestampsDb`) + WAL `UserDb` + non-destructive RN v2 migrator |
| **Mushaf Engine** | [`crates/bayaan-mushaf/`](../crates/bayaan-mushaf/src/lib.rs) | SQLite/JSON Mushaf reader, deterministic RTL line justification & O(log n) tap hit-testing, strictly bounded LRU cache (`6` / `12` / `24` live pages — prevents RN #482 OOM) |
| **Audio Arbiter** | [`crates/bayaan-audio/`](../crates/bayaan-audio/src/lib.rs) | Deterministic single-owner state machine (`Main`, `Mushaf`, `Adhkar`, `Ambient`), lock-screen arbitration (eliminates RN #503 & #468) |
| **UniFFI Facade** | [`crates/bayaan-ffi/`](../crates/bayaan-ffi/src/lib.rs) | Thread-safe (`Send + Sync`), `#![deny(clippy::unwrap_used)]` [`BayaanEngine`](../crates/bayaan-ffi/src/engine.rs) exported to Kotlin & Swift |
| **Android App** | [`android/`](../android/) | Single-Activity Jetpack Compose + Material 3 shell, single-stack `BayaanNavHost`, Media3 `BayaanMediaService`, live `UniFfiBayaanNativeEngine` |
| **iOS/macOS Kit** | [`ios/`](../ios/) | Swift 6 Package (`BayaanCoreModels`, `BayaanUI`, `BayaanFFI`, `BayaanRustBridge`) with RTL Mushaf reader, 4 themes, iOS 26 `.tabViewBottomAccessory`, `AVFoundation` bridge |

---

## 2. Where to Start Reviewing

### A. Rust Core & Safety Invariants
1. **Zero-panic FFI facade**: [`crates/bayaan-ffi/src/engine.rs`](../crates/bayaan-ffi/src/engine.rs) & [`crates/bayaan-ffi/src/types.rs`](../crates/bayaan-ffi/src/types.rs) (`#![deny(clippy::unwrap_used)]`, compile-time `Send + Sync + 'static` assertion).
2. **End-to-end Rust FFI tests**: [`crates/bayaan-ffi/tests/engine_integration.rs`](../crates/bayaan-ffi/tests/engine_integration.rs) — runs both CI-safe synthetic lifecycle tests (including RN v2 migration) and real `assets-linked/` tests against every production SQLite DB when symlinked locally.
3. **Mushaf memory ceiling (RN #482)**: [`crates/bayaan-mushaf/src/cache.rs`](../crates/bayaan-mushaf/src/cache.rs) — 1,000-page-turn stress test proves bounded live pages (`<= 6` on 2 GB devices) and `on_memory_pressure()` drops to 1 page.
4. **Audio lock-screen ownership (RN #503 & #468)**: [`crates/bayaan-audio/src/coordinator.rs`](../crates/bayaan-audio/src/coordinator.rs) — full transition matrix (`Main` ↔ `Mushaf` ↔ `Adhkar`), paused cross-surah cue protection, ambient isolation, and structured Adhkar Next/Previous/Repeat tracking.
5. **SQLite adapters & PR #522 parity**: [`crates/bayaan-db/src/`](../crates/bayaan-db/src/) — raw-deflate `irab-v2.db` decompression, 120 Hz binary-search `timestamps.db`, base-36 delta postings in `quran-search-v1.db`, and non-destructive RN v2 `UserDb` migration.

### B. UniFFI Boundary & Reproducible Scripts
- [`scripts/build-uniffi.sh`](../scripts/build-uniffi.sh): Builds `bayaan-ffi`, runs `uniffi-bindgen` for Kotlin & Swift, supports `--sync` (updates `android/` & `ios/` copies) and `--check` (enforced in CI so bindings can never drift).
- [`scripts/build-xcframework.sh`](../scripts/build-xcframework.sh): Cross-compiles `aarch64-apple-ios` + `aarch64-apple-ios-sim` staticlibs and packages `ios/Frameworks/BayaanCore.xcframework`.

### C. Native Android (Kotlin / Compose / Media3)
- **Live Rust FFI adapter**: [`UniFfiBayaanNativeEngine.kt`](../android/app/src/main/java/com/bayaan/nativeapp/core/UniFfiBayaanNativeEngine.kt) (maps 1:1 onto generated `com.bayaan.core.ffi.BayaanEngine` with WAL `user.db` in `filesDir`, RAM-tier detection, and graceful fallback when optional content SQLite packs are absent).
- **App & Activity wiring**: [`BayaanApplication.kt`](../android/app/src/main/java/com/bayaan/nativeapp/core/BayaanApplication.kt) (`onTrimMemory` -> Rust cache trim, single `BayaanPlaybackController` + `BayaanAudioRuntime`) and [`MainActivity.kt`](../android/app/src/main/java/com/bayaan/nativeapp/MainActivity.kt) (`MiniPlayerBar`, `FullPlayerSheet`, `QueueSheet` wired into `BayaanNavHost`).
- **Media3 Audio Service**: [`BayaanMediaService.kt`](../android/app/src/main/java/com/bayaan/nativeapp/media/BayaanMediaService.kt), [`BayaanPlaybackController.kt`](../android/app/src/main/java/com/bayaan/nativeapp/media/BayaanPlaybackController.kt), and [`AmbientAudioMixer.kt`](../android/app/src/main/java/com/bayaan/nativeapp/media/AmbientAudioMixer.kt) (22 JVM unit tests in `android/app/src/test/`).

### D. Native iOS / macOS (Swift 6 / SwiftUI / AVFoundation)
- **Live Swift 6 → Rust Bridge**: [`UniFfiBayaanEngine.swift`](../ios/Sources/BayaanRustBridge/UniFfiBayaanEngine.swift) conforming to `BayaanCoreModels.BayaanEngineProtocol`.
- **Live Swift → Rust Integration Tests**: [`RustFfiIntegrationTests.swift`](../ios/Tests/BayaanCoreTests/RustFfiIntegrationTests.swift) — proves live Swift 6 calls over UniFFI into compiled `libbayaan_ffi` (114 surahs / 6,236 verses, `ar`/`fa`/`bn`/`ur`/`fr` number formatting, Turkish/Bengali/Arabic navigation parser, Mushaf takeover + Adhkar Next/Prev, WAL `UserDb` restart durability, and `LowRam2Gb` cache cap).
- **SwiftUI Vertical Slice**: [`BayaanRootView.swift`](../ios/Sources/BayaanUI/Screens/BayaanRootView.swift) (single-stack `TabView` + iOS 26 `.tabViewBottomAccessory`), [`MushafReaderView.swift`](../ios/Sources/BayaanUI/Screens/MushafReaderView.swift), [`BayaanAudioPlayer.swift`](../ios/Sources/BayaanUI/Audio/BayaanAudioPlayer.swift) (`AVPlayer` + `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`), and [`BayaanTheme.swift`](../ios/Sources/BayaanUI/Theme/BayaanTheme.swift).

---

## 3. Running Verification Locally

```bash
# 1. Rust formatting, strict clippy, all 7 crates (incl. real assets-linked/ tests), & bindgen sync check
CARGO_BUILD_JOBS=2 cargo fmt --all -- --check
CARGO_BUILD_JOBS=2 cargo clippy --workspace --all-targets -- -D warnings
CARGO_BUILD_JOBS=2 cargo test --workspace
CARGO_BUILD_JOBS=2 ./scripts/build-uniffi.sh --check
CARGO_BUILD_JOBS=2 cargo check -p bayaan-ffi --no-default-features --lib

# 2. Live Swift 6 <-> Rust FFI tests (macOS)
CARGO_BUILD_JOBS=2 cargo build -p bayaan-ffi
(cd ios && swift test -Xlinker -L../target/debug -Xlinker -lbayaan_ffi -Xlinker -rpath -Xlinker "$(cd ../target/debug && pwd)")
```

---

## 4. Cloud GitHub Actions CI & Downloadable APK Artifact

Every push to `main` runs **3 parallel CI jobs** ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml)):
1. **`Rust fmt, clippy, tests & UniFFI bindgen check`** (`ubuntu-latest`): formatting, `-D warnings` clippy, all workspace tests, `./scripts/build-uniffi.sh --check`, and lean `--no-default-features` check.
2. **`Android NDK Rust cross-compile, Kotlin tests & Debug APK`** (`ubuntu-latest`): cross-compiles 16 KB page-aligned `libbayaan_ffi.so` for `arm64-v8a` and `x86_64` via Android NDK, runs `./gradlew compileDebugKotlin testDebugUnitTest assembleDebug`, and uploads **`bayaan-native-debug-apk`** (`app-debug.apk`) ready to sideload on any Android device or emulator!
3. **`iOS / macOS Swift 6 <-> Rust Live FFI Tests`** (`macos-15`): builds `libbayaan_ffi.dylib` and runs the full Swift 6 + live Rust UniFFI test suite (`11/11` tests).

Download the latest debug APK straight from GitHub CLI:
```bash
gh -R thebayaan/bayaan-native run download --name bayaan-native-debug-apk
```
