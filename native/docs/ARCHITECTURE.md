# Bayaan v3 Architecture

Bayaan v3 (`bayaan-native`) is a ground-up native rewrite built on a **shared Rust core**, **UniFFI** generated bindings, **Kotlin + Jetpack Compose + Media3** on Android, and **SwiftUI + AVFoundation** on iOS.

It lives in a completely isolated private repository (`thebayaan/bayaan-native`) with **zero modifications** to the live React Native repositories (`Bayaan` and `Bayaan-hifz`). Existing SQLite databases, fonts, and locale JSONs are referenced read-only via `scripts/sync-assets.sh` (symlinked into git-ignored `assets-linked/`).

---

## 1. Crate Dependency DAG

All business logic, SQLite access, Mushaf layout computation, audio arbitration, and localization live in 7 focused Rust crates with a strict acyclic dependency graph:

```text
                        ┌──────────────────┐
                        │  bayaan-models   │  (UniFFI Records/Enums/Errors, serde)
                        └────────┬─────────┘
                 ┌───────────────┼────────────────┐
                 ▼               ▼                ▼
        ┌────────────────┐ ┌───────────┐          │
        │  bayaan-quran  │ │bayaan-i18n│          │
        └───────┬────────┘ └─────┬─────┘          │
        ┌───────┼────────┐       │                │
        ▼       ▼        ▼       │                │
  ┌─────────┐┌────────┐┌───────┐ │                │
  │bayaan-db││bayaan- ││bayaan-│ │                │
  │(SQLite, ││mushaf  ││audio  │ │                │
  │ flate2) ││(LRU)   ││(FSM)  │ │                │
  └────┬────┘└───┬────┘└───┬───┘ │                │
       └─────────┴─────────┴─────┴────────────────┘
                        │
                        ▼
               ┌────────────────┐
               │   bayaan-ffi   │  (lib + staticlib + cdylib + uniffi-bindgen)
               └───────┬────────┘
          ┌────────────┴────────────┐
          ▼                         ▼
   Kotlin / Compose           Swift / SwiftUI
   (com.bayaan.core.*)        (BayaanFFI / BayaanModels)
```

### Crate Responsibilities
| Crate | Dependencies | Owns |
| --- | --- | --- |
| `bayaan-models` | `serde`, `thiserror`, `uniffi` | All domain records, enums, `VerseKey` validation (6,236 verses), `BayaanError`. |
| `bayaan-quran` | `bayaan-models`, `unicode-normalization`, `serde_json` | 114-surah catalog, Juz/Hizb boundaries, Arabic search normalizer v3, query parser, Digital Khatt <-> WBW word position mapping (`2:181`, `8:6`, `13:37`). |
| `bayaan-i18n` | `bayaan-models`, `serde_json` | 20-language registry (`LanguageConfig`), CLDR localized digit formatting, RTL/script guardrails, 9-namespace locale loader. |
| `bayaan-db` | `bayaan-models`, `bayaan-quran`, `rusqlite` (bundled), `flate2`, `lru` | Read-only engines for `quran-search-v1.db`, `irab-v2.db` (both uncompressed and PR #522 `deflate-raw` BLOB), `gharib-v1.db`, `rasm-v1.db`, `matching-ayah.db`, `mutashabihat.db`, `ayah-themes.db`, `wbw-en.db`, `timestamps.db`, plus read-write local user store. |
| `bayaan-mushaf` | `bayaan-models`, `bayaan-quran`, `rusqlite`, `lru` | 604-page Madani (`1405`/`1421`/`1441`), 610-page IndoPak, QCF V1/V2 layouts; 8-rewayah word stores & `dk_readings.db`; bounded `LruCache<PageKey, PageLayout>`. |
| `bayaan-audio` | `bayaan-models`, `bayaan-quran` | Pure deterministic audio arbiter across `Main`, `Mushaf`, `Adhkar`, and `Ambient`; single `LockScreenMetadata` generator; ayah-timestamp sync & Hifz repeat ranges. |
| `bayaan-ffi` | All 6 crates + `uniffi` | Proc-macro UniFFI facade (`#[uniffi::export]`), `cdylib`/`staticlib` build targets, and `uniffi-bindgen` binary for Kotlin & Swift codegen. |

---

## 2. UniFFI Boundary Design

- **Proc-macro first (zero `.udl` drift)**: `bayaan-models` invokes `uniffi::setup_scaffolding!("bayaan_models")` and derives `uniffi::Record`, `uniffi::Enum`, and `uniffi::Error`; `bayaan-ffi` invokes `uniffi::setup_scaffolding!("bayaan_ffi")` and exports functions/objects via `#[uniffi::export]`.
- **Lean mobile binaries**: `bayaan-ffi` gates `uniffi/cli` behind the `bindgen-cli` feature (enabled by default for desktop tooling/CI). Mobile builds pass `--no-default-features --lib` so `clap` and bindgen dependencies are never linked into `.so` or `.xcframework`.
- **Immutable snapshots across FFI**: Native UI layers (Compose `StateFlow` / SwiftUI `@Observable`) consume immutable value snapshots (`PageLayout`, `PlaybackState`, `LockScreenMetadata`, `Vec<SearchHit>`) and dispatch typed commands (`PlayerCommand`), keeping thread-safety and state transitions 100% deterministic in Rust.

---

## 3. Structural Resolution of React Native Regressions

Bayaan v3 eliminates the root architectural causes of recurring React Native production bugs rather than patching symptoms:

| Legacy RN Issue | Root Cause in RN | Structural Fix in Bayaan v3 |
| --- | --- | --- |
| **#482** — Mushaf memory grows 417 MB -> 713 MB across 40 page turns on 2 GB phones | Unbounded JS bridge copies, Skia native surface/JNI retention across recycled views. | Native Android Canvas / iOS CoreText drawing directly from a **strictly bounded Rust `LruCache`** in `bayaan-mushaf` (fixed page budget, deterministic drop, zero JS heap or Skia JNI bridge). |
| **#529** — iPad reciter Hafs list stops drawing rows after first batch | RN `FlatList` virtualization + iPad context-menu layout breakage over 114-surah batches. | Native Jetpack Compose `LazyColumn` and SwiftUI `List` reading indexed Rust slices with standard platform recycling and context menus. |
| **#468** — Android Quran player missing media notification; adhkar Next/Previous don't move session | Split JS/native track-player bridges and disconnected adhkar audio hooks. | Single Jetpack **Media3 `MediaSessionService`** bound directly to `bayaan-audio`'s `PlayerCommand::SkipNext` / `SkipPrevious` reducer for every `AudioSourceKind`. |
| **#503** — `activateMushafPlayer()` uncalled; lock-screen ownership & handover races | Multiple independent JS player instances fighting over OS lock-screen registration. | Single Rust audio arbiter in `bayaan-audio` owns `active_source: Option<AudioSourceKind>` (`Main \| Mushaf \| Adhkar \| Ambient`) and emits one authoritative `LockScreenMetadata` to Media3 / `MPNowPlayingInfoCenter`. |
| **#517** — Tab screens opening in a second copy of the tabs | Expo Router / React Navigation nested stack duplication bugs. | Typed native navigation graphs (`NavigationStack` inside one root SwiftUI `TabView`; single Navigation Compose root host). |
| **#524** — Mini player broken on Search tab in Arabic (iOS 26 NativeTabs RTL `BottomAccessory`) | RN wrapper bridging around iOS 26 native tab accessory in RTL mode. | First-class SwiftUI `TabView` + `.tabViewBottomAccessory` with native `\.layoutDirection` driven by `bayaan-i18n` `TextDirection`. |

---

## 4. v2 -> v3 User Data Migration Plan

Existing Bayaan v2 (React Native) users store bookmarks, notes, highlights, reading progress, Hifz state, and preferences in AsyncStorage / MMKV / local SQLite (and optionally Quran Foundation cloud sync):

1. **Non-destructive one-time importer** (runs inside native app startup before opening v3's user SQLite DB):
   - Reads legacy v2 storage locations (iOS `NSUserDefaults` / MMKV directory / AsyncStorage manifest; Android `SharedPreferences` / MMKV / `RKStorage` SQLite) in **read-only** mode.
   - Maps legacy keys into strongly-typed `bayaan-models` records (`Bookmark`, `VerseNote`, `VerseHighlight`, last-read `VerseKey`, `RewayahId`, `MushafScript`, `LanguageCode`).
   - Writes atomically into v3's schema-versioned SQLite user database (`user_data_v3.db`) inside a single transaction, recording `migration_v2_completed = 1` + timestamp.
2. **Cloud-sync reconciliation**:
   - Preserves `created_at_ms` / `updated_at_ms` and stable IDs so Quran Foundation / Bayaan sync merges cleanly without duplicating bookmarks or notes.
3. **Rollback safety**:
   - Legacy v2 files are never deleted during initial beta upgrades so downgrade recovery remains lossless.

---

## 5. Isolation Guarantee

- `bayaan-native` never writes to `../Bayaan` or `../Bayaan-hifz`.
- Large binary assets (~105+ MB of SQLite DBs, OTF/TTF fonts, audio files, and locales) are **never committed to Git**; `scripts/sync-assets.sh` creates read-only symlinks into `assets-linked/` (git-ignored) for local Rust integration tests and mobile dev builds.
