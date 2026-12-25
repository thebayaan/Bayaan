# Bayaan Native — Reviewer Guide

A fast, scannable walkthrough of the **Bayaan native architecture** (`native/` on `main` in `thebayaan/Bayaan`): the 9-crate Rust core, UniFFI boundary, native Android (Jetpack Compose + Media3), and native iOS (Swift 6 + SwiftUI + UIKit + AVFoundation).

> For deep architecture rationale and exact SQLite table/column specs, also see [`ARCHITECTURE.md`](ARCHITECTURE.md) and [`SCHEMAS.md`](SCHEMAS.md).

---

## 1. Repository Map (9 Rust Crates + Native Android + Native iOS)

| Layer | Path | Key Responsibility |
| --- | --- | --- |
| **Shared Models** | [`crates/bayaan-models/`](../crates/bayaan-models/src/lib.rs) | Pure value types (`VerseKey`, `SurahMeta`, `PageLayout`, `AudioTrack`, `PlaybackState`, `PlayerCommand`, `BayaanError`) exported directly via UniFFI |
| **Quran Domain** | [`crates/bayaan-quran/`](../crates/bayaan-quran/src/lib.rs) | 114-surah catalog (6,236 verses), all 8 Digital Khatt Rewayat, Madani (604p) & IndoPak bounds, multi-script normalizer & navigation parser |
| **Localization** | [`crates/bayaan-i18n/`](../crates/bayaan-i18n/src/lib.rs) | 20 shipped languages, exact CLDR cardinal plurals, localized number/digit formatting, bundled `en`/`ar` core locales + lazy `LocaleStore`, sacred-terminology QA |
| **SQLite Engine** | [`crates/bayaan-db/`](../crates/bayaan-db/src/lib.rs) | Read-only adapters (`SearchDb`, `IrabDb` w/ `deflate-raw`, `WordStudyDb`, `WbwDb`, `TimestampsDb`) + WAL `UserDb` + non-destructive RN v2.x migrator |
| **Content & Planners** | [`crates/bayaan-content/`](../crates/bayaan-content/src/lib.rs) | Home 12-shelf feed, Adhkar daily progress/streaks, reciter catalog & API sync planner, download coordinator, translations/Tafseer, Widget & Car snapshot planners |
| **Mushaf Engine** | [`crates/bayaan-mushaf/`](../crates/bayaan-mushaf/src/lib.rs) | SQLite/JSON Mushaf reader, `rustybuzz` shaping & deterministic RTL justification, QCF V4 layout, 8-rewayah diffs, Tajweed/Allah spans, bounded LRU cache |
| **Audio Arbiter** | [`crates/bayaan-audio/`](../crates/bayaan-audio/src/lib.rs) | Deterministic single-owner state machine (`Main`, `Mushaf`, `Adhkar`, `Ambient`), `TimingNumberingService`, repeat studio, lock-screen arbitration |
| **Hifz / Tilawa DSP** | [`crates/bayaan-hifz/`](../crates/bayaan-hifz/src/lib.rs) | Offline Tilawa audio frontend (fbank), VAD, 60s PCM ring buffer, CTC aligner, two-pass second-look judge, free-recitation acquire-then-lock, Identify & Practice engines |
| **UniFFI Facade** | [`crates/bayaan-ffi/`](../crates/bayaan-ffi/src/lib.rs) | Thread-safe (`Send + Sync`), `#![deny(clippy::unwrap_used)]` [`BayaanEngine`](../crates/bayaan-ffi/src/engine/), [`FfiHifzEngine`](../crates/bayaan-ffi/src/hifz/), and Share Card layout planner |
| **Android App** | [`android/`](../android/) | Single-Activity Jetpack Compose + Material 3 app, Media3 `BayaanMediaService`, Android Auto, 12 Glance AppWidgets, RN v2 migrator, live JNI, Robolectric & Roborazzi tests |
| **iOS App & Kit** | [`ios/`](../ios/) | Swift 6 package (`BayaanCoreModels`, `BayaanUI`, `BayaanFFI`, `BayaanRustBridge`) + Xcode targets (`Bayaan`, `BayaanWidgets`, `BayaanShareExtension`, CarPlay), SwiftPM + live Rust FFI tests + XCUITest suites |

---

## 2. Where to Start Reviewing

### A. Rust Core & Safety Invariants
1. **Zero-panic FFI facade**: [`crates/bayaan-ffi/src/engine/`](../crates/bayaan-ffi/src/engine/) & [`crates/bayaan-ffi/src/types/`](../crates/bayaan-ffi/src/types/) (`#![deny(clippy::unwrap_used)]`, compile-time `Send + Sync + 'static` assertion, phased `open_fast` + async hydration).
2. **End-to-end Rust FFI tests**: [`crates/bayaan-ffi/tests/`](../crates/bayaan-ffi/tests/) — synthetic lifecycle tests, RN v2 migration verification, search snippet regressions, and real-asset tests when `./scripts/sync-assets.sh` has been run.
3. **Mushaf memory ceiling (RN #482)**: [`crates/bayaan-mushaf/src/cache/`](../crates/bayaan-mushaf/src/cache/) — 1,000-page-turn stress test proving bounded live pages (`<= 6` on 2 GB devices) and `on_memory_pressure()` eviction.
4. **Audio lock-screen ownership (RN #503 & #468)**: [`crates/bayaan-audio/src/coordinator/`](../crates/bayaan-audio/src/coordinator) — deterministic transition matrix (`Main` ↔ `Mushaf` ↔ `Adhkar`), ambient isolation, and structured Adhkar playback tracking.
5. **SQLite adapters & RN v2 migrator**: [`crates/bayaan-db/src/`](../crates/bayaan-db/src/) — raw-deflate `irab-v2.db`, `timestamps.db`, base-36 delta postings in `quran-search-v1.db`, WAL `UserDb`, and crash-safe MMKV v4 / `RKStorage` / SQLite RN upgrade migrator.
6. **Offline Hifz & Tilawa engine**: [`crates/bayaan-hifz/src/`](../crates/bayaan-hifz/src/) — streaming aligner, two-pass second-look goldens, free-recitation acquire-then-lock, Identify, and Practice engines.
7. **Tafsir lookup**: [`crates/bayaan-content/src/tafseer/query.rs`](../crates/bayaan-content/src/tafseer/query.rs) — Quran.com files most editions under the first verse of a passage, but `170`, `381`, `817` and `818` under the last one. The React Native app reads all of them as filed under the first, so for these four the text here differs from it on purpose.

### B. UniFFI Boundary & Build Scripts
- [`scripts/build-uniffi.sh`](../scripts/build-uniffi.sh): Builds `bayaan-ffi`, runs `uniffi-bindgen` for Kotlin & Swift, supports `--sync` (updates `android/` & `ios/` bindings) and `--check` (fails on any binding drift).
- [`scripts/build-xcframework.sh`](../scripts/build-xcframework.sh): Syncs UniFFI bindings, cross-compiles `aarch64-apple-ios` + `aarch64-apple-ios-sim` release staticlibs, and packages `ios/Frameworks/BayaanCore.xcframework`.
- [`scripts/sync-assets.sh`](../scripts/sync-assets.sh), [`scripts/stage-ios-assets.sh`](../scripts/stage-ios-assets.sh), [`scripts/stage-android-assets.sh`](../scripts/stage-android-assets.sh): Read-only asset symlinking/staging from the parent `Bayaan` checkout (`..`).
- [`scripts/audit-zero-rn.sh`](../scripts/audit-zero-rn.sh) & [`scripts/audit-android-zero-rn.sh`](../scripts/audit-android-zero-rn.sh): Zero-RN / Zero-Expo / Zero-JS-runtime / 16 KB ELF certification audits.

### C. Native Android (Kotlin / Compose / Media3)
- **Live Rust FFI adapter**: [`UniFfiBayaanNativeEngine.kt`](../android/app/src/main/java/com/bayaan/nativeapp/core/UniFfiBayaanNativeEngine.kt) and [`RustBayaanRepository.kt`](../android/app/src/main/java/com/bayaan/nativeapp/core/RustBayaanRepository.kt), each with one part per topic beside it (`UniFfi*Store.kt`, `Rust*Repository.kt`: Mushaf, study, content, audio, timing, listening).
- **App & Activity wiring**: [`BayaanApplication.kt`](../android/app/src/main/java/com/bayaan/nativeapp/core/BayaanApplication.kt) (`onTrimMemory` → Rust cache trim, audio runtime) and [`MainActivity.kt`](../android/app/src/main/java/com/bayaan/nativeapp/MainActivity.kt).
- **Media3 Audio & Android Auto**: [`BayaanMediaService.kt`](../android/app/src/main/java/com/bayaan/nativeapp/media/BayaanMediaService.kt), [`BayaanPlaybackController.kt`](../android/app/src/main/java/com/bayaan/nativeapp/media/BayaanPlaybackController.kt), [`AmbientAudioMixer.kt`](../android/app/src/main/java/com/bayaan/nativeapp/media/AmbientAudioMixer.kt), and [`media/car/`](../android/app/src/main/java/com/bayaan/nativeapp/media/car/).
- **Sizes**: [`UiScale.kt`](../android/app/src/main/java/com/bayaan/nativeapp/ui/theme/UiScale.kt) makes every `dp` and `sp` of the activity larger by the factor of `moderateScale` (`utils/scale.ts`), so the code writes the numbers of the React Native app unscaled. `RealDensity` is for what that app does not scale (Mushaf page, mini player, tablet sidebar), `verticalDp` for its `verticalScale`. Breakpoints compare the window's real size.
- **Tests**: under [`android/app/src/test/`](../android/app/src/test/) covering live JNI, Robolectric interactions, and Roborazzi visual snapshots.

### D. Native iOS (Swift 6 / SwiftUI / UIKit / AVFoundation)
- **Live Swift 6 → Rust Bridge**: [`UniFfiBayaanEngine`](../ios/Sources/BayaanRustBridge/Engine/) and [`BayaanAppMain.swift`](../ios/BayaanApp/BayaanAppMain.swift).
- **Core UI & Features**: [`BayaanRootView.swift`](../ios/Sources/BayaanUI/Screens/BayaanRootView.swift) (single-stack `TabView` + `.tabViewBottomAccessory`), [`MushafReaderView.swift`](../ios/Sources/BayaanUI/Screens/MushafReaderView.swift), [`BayaanAudioPlayer.swift`](../ios/Sources/BayaanUI/Audio/BayaanAudioPlayer.swift), [`RecitationController.swift`](../ios/Sources/BayaanUI/Hifz/RecitationController.swift), and [`BayaanWidgets/`](../ios/BayaanWidgets/).
- **Tests**: SwiftPM + live Rust UniFFI tests under [`ios/Tests/BayaanCoreTests/`](../ios/Tests/BayaanCoreTests/) and XCUITest suites under [`ios/Tests/BayaanUITests/`](../ios/Tests/BayaanUITests/).

---

## 3. Running Verification Locally

Run from inside `native/`:

```bash
cd native

# 1. Link read-only assets from the parent Bayaan checkout
./scripts/sync-assets.sh

# 2. Rust formatting, strict clippy, all 9 crates, bindgen sync, and lean mobile check
CARGO_BUILD_JOBS=2 cargo fmt --all -- --check
CARGO_BUILD_JOBS=2 cargo clippy --workspace --all-targets -- -D warnings
CARGO_BUILD_JOBS=2 cargo test --workspace
CARGO_BUILD_JOBS=2 ./scripts/build-uniffi.sh --check
CARGO_BUILD_JOBS=2 cargo check -p bayaan-ffi --no-default-features --lib

# 3. Live Swift 6 <-> Rust FFI tests (macOS)
CARGO_BUILD_JOBS=2 cargo build -p bayaan-ffi
(cd ios && swift test -Xlinker -L../target/debug -Xlinker -lbayaan_ffi -Xlinker -rpath -Xlinker "$(cd ../target/debug && pwd)")

# 4. Full iOS Simulator build (macOS with Xcode + xcodegen)
CARGO_BUILD_JOBS=2 ./scripts/build-xcframework.sh
./scripts/stage-ios-ort.sh
./scripts/stage-ios-assets.sh --profile phone
(cd ios && xcodegen generate)
xcodebuild -project ios/Bayaan.xcodeproj -scheme Bayaan -destination 'generic/platform=iOS Simulator' -configuration Debug build

# 5. Android unit tests & lint (requires JDK 17 + Android SDK 36)
(cd android && ./gradlew testDebugUnitTest lintDebug)

# 6. Zero-RN certification audits (source-tree)
./scripts/audit-zero-rn.sh
./scripts/audit-android-zero-rn.sh --source-only
```
