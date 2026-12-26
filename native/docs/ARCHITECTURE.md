# Bayaan Native Architecture

Bayaan's next-generation native apps (`native/` on `main` in `thebayaan/Bayaan`) are a ground-up native rewrite powered by a **shared 9-crate Rust core** (`UniFFI` 0.33), **Swift 6 / SwiftUI / UIKit / AVFoundation** on iOS (17+), and **Kotlin 2.1 / Jetpack Compose / Material 3 / Media3** on Android (SDK 24–36).

`native/` is completely isolated from the root React Native / Expo app: zero JS runtime, zero Expo/Hermes/Skia dependencies, and read-only asset staging from the enclosing `Bayaan` checkout (`..`) via [`scripts/sync-assets.sh`](../scripts/sync-assets.sh), [`scripts/stage-ios-assets.sh`](../scripts/stage-ios-assets.sh), and [`scripts/stage-android-assets.sh`](../scripts/stage-android-assets.sh).

---

## 1. Crate Dependency DAG (9 Rust Crates)

All domain models, Quran data logic, localization, SQLite access, Mushaf layout/shaping, audio arbitration, content planning, and offline Hifz/Tilawa DSP live in 9 focused Rust crates (Rust Edition 2024, MSRV 1.89) with a strict acyclic dependency graph:

```text
                        ┌──────────────────┐
                        │  bayaan-models   │  (UniFFI Records/Enums/Errors, serde)
                        └────────┬─────────┘
                 ┌───────────────┼────────────────┐
                 ▼               ▼                ▼
        ┌────────────────┐ ┌───────────┐          │
        │  bayaan-quran  │ │bayaan-i18n│          │
        └───────┬────────┘ └─────┬─────┘          │
    ┌───────────┼────────┬───────┴──┬──────────┐  │
    ▼           ▼        ▼          ▼          ▼  │
┌─────────┐┌────────┐┌───────┐┌───────────┐┌──────┐
│bayaan-db││bayaan- ││bayaan-││bayaan-    ││bayaan│
│(SQLite, ││mushaf  ││audio  ││content    ││-hifz │
│ flate2) ││(LRU)   ││(FSM)  ││(shelves,  ││(DSP, │
│         ││        ││       ││ adhkar)   ││ CTC) │
└────┬────┘└───┬────┘└───┬───┘└─────┬─────┘└──┬───┘
     └─────────┴─────────┴──────────┴─────────┘
                         │
                         ▼
                ┌────────────────┐
                │   bayaan-ffi   │  (lib + staticlib + cdylib + uniffi-bindgen)
                └───────┬────────┘
           ┌────────────┴────────────┐
           ▼                         ▼
    Kotlin / Compose           Swift 6 / SwiftUI
    (com.bayaan.core.*)        (BayaanFFI / BayaanModels)
```

### Crate Responsibilities

| Crate | Core Responsibility |
| --- | --- |
| `bayaan-models` | Shared UniFFI records, enums, `VerseKey` validation (6,236 verses), 14 canonical reading themes, `BayaanError`. |
| `bayaan-quran` | 114-surah catalog, Juz/Hizb/Rub boundaries, 8 canonical KFGQPC rewayat, multi-script Arabic normalizer v3, navigation parser, Digital Khatt ↔ WBW word-position mapping (`2:181`, `8:6`, `13:37`). |
| `bayaan-i18n` | 20-language registry (`LanguageConfig`), CLDR cardinal plurals, localized digit formatting, RTL/script guardrails, bundled `en`/`ar` core locales + lazy `LocaleStore`. |
| `bayaan-db` | Read-only SQLite engines (`quran-search-v1.db`, `irab-v2.db` with `deflate-raw` BLOBs, `gharib-v1.db`, `rasm-v1.db`, `matching-ayah.db`, `mutashabihat.db`, `ayah-themes.db`, `wbw-en.db`, `timestamps.db`), WAL `UserDb` (bookmarks, notes, highlights, playlists, uploads, downloads, settings), and crash-safe RN v2.x upgrade migrator. |
| `bayaan-content` | Home shelves & situational picks, Adhkar engine & daily progress, reciter catalog & sync planner, download coordinator, translations & Tafseer, Widget & CarPlay/Android Auto snapshot planners. |
| `bayaan-mushaf` | 604-page Madani (`1405`/`1421`/`1441`), IndoPak, and QCF V1/V2/V4 layouts, `rustybuzz` shaping & kashida justification, 8-rewayah overlays & `dk_readings.db`, Tajweed & Allah-name spans, Verse-by-Verse reading projection, bounded `LruCache`. |
| `bayaan-audio` | Deterministic audio arbiter across `Main`, `Mushaf`, `Adhkar`, and `Ambient`, unified `LockScreenMetadata`, ayah-timestamp sync (`TimingNumberingService`), and verse repeat studio. |
| `bayaan-hifz` | Offline Tilawa DSP (fbank), VAD, 60-second PCM ring buffer, CTC aligner, two-pass second-look mistake verification, free-recitation acquire-then-lock, "Which Ayah?" identify engine, and practice engine. |
| `bayaan-ffi` | Zero-panic (`#![deny(clippy::unwrap_used)]`), `Send + Sync` UniFFI facade (`BayaanEngine`, `FfiHifzEngine`, Share Card layout planner) + `uniffi-bindgen` CLI. |

---

## 2. UniFFI Boundary Design

- **Proc-macro scaffolding (zero `.udl` drift)**: `bayaan-models` invokes `uniffi::setup_scaffolding!("bayaan_models")` and `bayaan-ffi` invokes `uniffi::setup_scaffolding!("bayaan_ffi")`. `./scripts/build-uniffi.sh --sync` / `--check` keeps checked-in Swift (`ios/Sources/BayaanFFI/`) and Kotlin (`android/app/src/main/java/com/bayaan/core/`) bindings strictly synchronized.
- **Lean mobile binaries**: `bayaan-ffi` gates `uniffi/cli` behind the `bindgen-cli` feature. Mobile builds pass `--no-default-features --lib` so CLI dependencies are never linked into `.so` or `.xcframework`.
- **Phased non-blocking cold launch**: `BayaanEngine::open_fast()` opens WAL `UserDb` and embedded `en`/`ar` locales immediately without blocking startup, while heavy read-only content/Mushaf databases hydrate asynchronously off the main thread and push typed `EngineEvent` callbacks to the UI.
- **Immutable snapshots across FFI**: Native UI layers (SwiftUI `@Observable` / Compose `StateFlow`) consume immutable snapshots and dispatch typed commands, keeping state transitions deterministic in Rust.

---

## 3. Native Platform Layers

### iOS (`native/ios/`)
- **SwiftPM (`BayaanKit`)**: `BayaanCoreModels`, `BayaanFFIInternal`, `BayaanFFI`, `BayaanRustBridge` (`UniFfiBayaanEngine`), and `BayaanUI`.
- **Xcode targets (`project.yml`)**: `Bayaan` (iOS 17+, iPhone & iPad), `BayaanWidgets` (14 WidgetKit widgets + 2 Live Activities + Control Center + 23 AppIntents), `BayaanShareExtension`, CarPlay scene, and `BayaanUITests`.
- **Rendering & ML**: Native CoreGraphics / CoreText Digital Khatt and QCF V4 COLR/CPAL Mushaf canvases, `AVFoundation` + `MPNowPlayingInfoCenter` audio backend, and pinned `onnxruntime.xcframework` for offline Tilawa recitation.

### Android (`native/android/`)
- **Gradle modules**: `:app` (Kotlin 2.1.20, Jetpack Compose + Material 3, Navigation Compose, Media3/ExoPlayer `BayaanMediaService`, 12 Glance AppWidgets, Android Auto, Share-In) and opt-in `:benchmark` (Macrobenchmark).
- **16 KB page alignment**: Rust `libbayaan_ffi.so` is cross-compiled for `armeabi-v7a`, `arm64-v8a`, `x86` and `x86_64` with `-Wl,-z,max-page-size=16384`.
- **Build-time recitation gating**: Release Android builds default to `RECITATION_AVAILABLE=false` (zero ONNX Runtime overhead); opt-in via `-PbayaanEnableAndroidRecitation=true`.

---

## 4. Structural Resolution of React Native Regressions

Bayaan's native rewrite addresses the architectural root causes behind recurring React Native production issues:

| Legacy RN Issue | Root Cause in RN | Structural Fix in `native/` |
| --- | --- | --- |
| **#482** — Mushaf memory grows 417 MB → 713 MB across 40 page turns on 2 GB phones | Unbounded JS bridge copies and Skia native surface/JNI retention across recycled views. | Native Android Canvas / iOS CoreGraphics drawing directly from a **strictly bounded Rust `LruCache`** in `bayaan-mushaf` with memory-pressure eviction. |
| **#529** — iPad reciter Hafs list stops drawing rows after first batch | RN `FlatList` virtualization + iPad context-menu layout breakage over 114-surah batches. | Native Jetpack Compose `LazyColumn` and SwiftUI `List` reading indexed Rust slices. |
| **#468** — Android Quran player missing media notification; Adhkar Next/Previous broken | Split JS/native track-player bridges and disconnected Adhkar audio hooks. | Single Jetpack **Media3 `MediaSessionService`** bound directly to `bayaan-audio` commands for every `AudioSourceKind`. |
| **#503** — `activateMushafPlayer()` uncalled; lock-screen handover races | Multiple independent JS player instances competing for OS lock-screen registration. | Single Rust audio arbiter in `bayaan-audio` owns `active_source` (`Main \| Mushaf \| Adhkar \| Ambient`) and emits one authoritative `LockScreenMetadata`. |
| **#517** — Tab screens opening in a second copy of the tabs | Expo Router / React Navigation nested stack duplication bugs. | Single root SwiftUI `TabView` / single Navigation Compose root host. |
| **#524** — Mini player broken on Search tab in Arabic (iOS 26 NativeTabs RTL `BottomAccessory`) | RN wrapper bridging around native iOS tab bottom accessory in RTL mode. | First-class SwiftUI `TabView` + `.tabViewBottomAccessory` with native `\.layoutDirection` driven by `bayaan-i18n`. |

---

## 5. Crash-Safe RN v2.x → Native User Data Migration

Because native builds preserve the same bundle ID / application ID (`com.bayaan.app`), existing React Native users upgrading in place are migrated automatically before UI stores hydrate:

1. **Read-only legacy discovery**: Inspects legacy v2 storage locations (iOS `NSUserDefaults`, MMKV v4, `RCTAsyncLocalStorage_V1` / `RKStorage`, and 8 legacy SQLite databases; Android `SharedPreferences`, MMKV, `RKStorage`, and SQLite DBs) without modifying or deleting legacy files.
2. **Atomic transactional import**: Maps legacy preferences, bookmarks, notes, highlights, playlists, loved items, listening history, downloads, and uploads into strongly-typed `bayaan-models` records inside WAL `user_data_v3.db`, recording completion and verification checksums.
3. **Zero-loss rollback safety**: Legacy v2 files remain untouched during migration so crashes or rollbacks never lose user data.

---

## 6. Isolation & Asset Staging Guarantee

- `native/` never writes to the root React Native app or modifies its JS/Expo configuration.
- Large binary assets (SQLite DBs, OTF/TTF fonts, reciter images, audio, and locales) are **never duplicated in Git** inside `native/`; `./scripts/sync-assets.sh`, `./scripts/stage-ios-assets.sh`, and `./scripts/stage-android-assets.sh` source them read-only from the parent `Bayaan` checkout (`..`) into git-ignored local staging directories.
- Zero-RN compliance is enforced by [`scripts/audit-zero-rn.sh`](../scripts/audit-zero-rn.sh) (iOS) and [`scripts/audit-android-zero-rn.sh`](../scripts/audit-android-zero-rn.sh) (Android).
