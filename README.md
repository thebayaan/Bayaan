# Bayaan

**Open-source Quran recitation, Mushaf, and study app for iOS and Android**

Bayaan lets you listen to Quran recitations from 200+ reciters with background audio support, read a full Uthmani Mushaf across all 8 canonical KFGQPC rewayat, study verses word-by-word (with I'rab, Gharib, Rasm, roots, and Tafseer), track daily Adhkar, download recitations offline, and mix ambient sounds.

[![Rust](https://img.shields.io/badge/Rust-2024_Edition-000000?logo=rust)](native/README.md)
[![Swift](https://img.shields.io/badge/Swift-6.0_iOS_17+-F05138?logo=swift&logoColor=white)](native/README.md)
[![Kotlin](https://img.shields.io/badge/Kotlin-2.1_Compose-7F52FF?logo=kotlin&logoColor=white)](native/README.md)
[![React Native](https://img.shields.io/badge/React_Native-0.88_Expo_58-61DAFB?logo=react)](https://reactnative.dev)
[![TypeScript](https://img.shields.io/badge/TypeScript-6.0-3178C6?logo=typescript)](https://www.typescriptlang.org)
[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)

---

## Repository Tracks

This repository currently contains **two side-by-side application tracks** sharing the same bundled Quran databases, Mushaf fonts, locales, catalogs, and audio assets:

1. **Native Apps ([`native/`](native/README.md)) — Next-Generation Architecture**: A ground-up native rewrite powered by a shared **9-crate Rust core (`UniFFI`)** driving **Swift 6 / SwiftUI / UIKit / AVFoundation** on iOS and **Kotlin / Jetpack Compose / Material 3 / Media3** on Android. Zero React Native, Expo, Hermes, or Skia runtime dependencies.
2. **React Native / Expo App (repository root) — Current Shipped Release**: React Native 0.88 + Expo SDK 58 + TypeScript 6.0 app powering current production releases and serving as the feature/UX parity reference during native stabilization.

---

## Features

- **Quran Player** — Stream or download recitations from 200+ reciters across multiple rewayat. Background playback, lock screen controls, sleep timer, playback speed, queue management, and verse repeat ranges.
- **Digital Mushaf** — Full Uthmani text rendered with [Digital Khatt](docs/features/digital-khatt/README.md) (Madani 1405 / 1421 / 1441H, QCF V1/V2/V4, and IndoPak), verse follow-along synced to audio playback, dual-page spread on iPad/tablets, verse-by-verse mode, and 14 reading themes.
- **Multi-Qira'at (Rewayat)** — All 8 canonical KFGQPC [rewayat](docs/features/rewayat.md) selectable from settings (Hafs, Shu'bah, Al-Bazzi, Qunbul, Warsh, Qalun, Al-Duri, Al-Susi) with published-mushaf-style difference highlighting flowing through player text, share surfaces, and saved annotations.
- **Word Study & Annotations** — Tap any word or verse for Word-by-Word meanings, I'rab (grammatical analysis), Gharib, Rasm, Arabic root/lemma lookups, Related Verses, Shared Phrases, translations, Tafseer, bookmarks, notes, and highlights.
- **Unified Search** — Full-text Quran search (`quran-search-v1.db` with Arabic normalization, roots, and lemmas) alongside fast search across reciters, surahs, and Adhkar.
- **Adhkar** — Comprehensive collection of daily Adhkar and Du'a with audio playback, tasbih counters, daily progress, and saved favorites.
- **Offline Downloads & User Uploads** — Download any reciter's complete Quran for offline playback, manage storage, and import personal audio recitations.
- **Playlists & Ambient Sounds** — Create custom SQLite-backed playlists and layer ambient sounds (rain, ocean, forest, etc.) over recitation audio.
- **System Integrations** — Home/Lock Screen widgets, iOS Live Activities, CarPlay & Android Auto, Share Cards, and deep links (`bayaan://`).
- **Offline Recitation Follow-Along** — On-device Tilawa audio tracking & Hifz practice engine (`native/crates/bayaan-hifz/` + ONNX Runtime).
- **Localization & RTL** — Full English and Arabic RTL support plus 20-language localization infrastructure.

---

## Tech Stack

### Native Architecture (`native/`)

| Layer | Technology |
| --- | --- |
| Shared Core | Rust (Edition 2024, MSRV 1.89) across 9 crates + `UniFFI` 0.33 |
| Local Databases | Bundled SQLite (`rusqlite`, WAL `UserDb`, raw-deflate `irab-v2.db`) + non-destructive RN v2 migrator |
| iOS App | Swift 6.0, SwiftUI, UIKit, CoreGraphics/CoreText, AVFoundation, WidgetKit, ActivityKit, CarPlay, iOS 17+ |
| Android App | Kotlin 2.1.20, Jetpack Compose + Material 3, Media3/ExoPlayer, Glance AppWidgets, Android Auto, SDK 24–36 |
| Offline Recitation | Rust DSP/VAD/CTC aligner (`bayaan-hifz`) + ONNX Runtime |

See [`native/README.md`](native/README.md) and [`native/docs/ARCHITECTURE.md`](native/docs/ARCHITECTURE.md) for the full native build and architecture guide.

### React Native / Expo App (Root)

| Layer | Technology |
| --- | --- |
| Runtime | React 19.3 + React Native 0.88 + Expo SDK 58 |
| Language | TypeScript 6.0 (strict) |
| Navigation | Expo Router (file-based, v58) |
| Audio | `expo-audio` with background playback |
| Mushaf rendering | `@shopify/react-native-skia` 2.14 (Digital Khatt) |
| State management | Zustand (31 modules under `store/` + player stores) |
| Local database | `expo-sqlite` (SQLite + FTS5) |
| Fast key-value storage | `react-native-mmkv` |
| Lists & animations | `@shopify/flash-list`, `react-native-reanimated`, `expo-image` |
| i18n | `react-i18next` with RTL support |
| Backend (optional) | Bayaan REST API (Hono/Bun); runs offline out of the box with bundled fallback data |
| Observability (opt-in) | Sentry + PostHog (disabled when env keys are absent) |

---

## Getting Started

### Option A: Native Apps (`native/` — Rust + Swift / Kotlin)

Prerequisites: Rust 1.89+ (`rustup`), Xcode 16+ & `xcodegen` (for iOS), JDK 17 & Android SDK 36 / NDK r27 (for Android).

```bash
git clone https://github.com/thebayaan/Bayaan.git
cd Bayaan/native

# 1. Link read-only databases, fonts, catalogs, and locales from the parent checkout
./scripts/sync-assets.sh

# 2. Verify Rust workspace
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# 3. Build iOS XCFramework, stage assets, generate Xcode project
./scripts/build-xcframework.sh
./scripts/stage-ios-ort.sh
./scripts/stage-ios-assets.sh --profile phone
(cd ios && xcodegen generate)
open ios/Bayaan.xcodeproj
```

For Android NDK cross-compilation, SwiftPM live Rust FFI tests, and Zero-RN audits, see [`native/README.md`](native/README.md).

### Option B: React Native / Expo App (Root)

Prerequisites: Node.js 20+, macOS with Xcode 16+ (for iOS), Android Studio + JDK 17 (for Android). Expo CLI is bundled with the project — invoke it via `npx expo`.

```bash
git clone https://github.com/thebayaan/Bayaan.git
cd Bayaan
npm install
cp .env.example .env

# Start the Expo dev server
npm start

# Run on simulator / emulator
npm run ios
npm run android
```

The app runs out of the box with bundled reciter data — no API keys required. See [CONTRIBUTING.md](CONTRIBUTING.md#environment-variables) for optional environment variables.

---

## Project Structure

```text
Bayaan/
├── native/                 # Native rewrite (shared Rust core + Swift iOS + Kotlin Android)
│   ├── crates/             # 9 Rust crates (models, quran, i18n, db, content, mushaf, audio, hifz, ffi)
│   ├── ios/                # Swift 6 / SwiftUI / UIKit app, Widgets, Share Extension, CarPlay
│   ├── android/            # Kotlin / Jetpack Compose / Media3 app, Glance Widgets, Android Auto
│   ├── scripts/            # Asset staging, UniFFI bindgen, XCFramework, Zero-RN audits
│   └── docs/               # Native architecture, SQLite schemas, reviewer guide, parity matrix
├── app/                    # Expo Router screens (RN app)
│   ├── (tabs)/             # Main 5-tab navigator (home, search, surahs, collection, settings)
│   ├── share/              # Deep link share targets
│   └── mushaf.tsx          # Full-screen Mushaf reader
├── components/             # Reusable React Native UI components
├── services/               # RN business logic and service singletons (audio, mushaf, database, recitation)
├── store/                  # Zustand stores (31 modules)
├── packages/               # Workspace packages (bayaan-audio, bayaan-test-utils, etc.)
├── targets/                # Native RN widget targets
├── i18n/                   # Localization JSON bundles (shared with native/)
├── data/                   # Static catalogs, WBW DB, and Mushaf layout/font data (shared with native/)
├── assets/                 # Databases, fonts, reciter images, Adhkar/ambient audio (shared with native/)
├── scripts/                # Data pipelines, verification scripts, and benchmarks
└── docs/                   # Project documentation hub
```

---

## Documentation

Full documentation lives in [docs/](docs/README.md) and [native/docs/](native/README.md#documentation):

- [Native README & Quick Start](native/README.md)
- [Native Architecture (Rust + Swift + Kotlin)](native/docs/ARCHITECTURE.md)
- [Verified SQLite & Data Schemas](native/docs/SCHEMAS.md)
- [Native Reviewer Guide](native/docs/REVIEW_GUIDE.md)
- [React Native Architecture Overview](docs/architecture/current-state.md)
- [Digital Khatt / Mushaf Pipeline](docs/features/digital-khatt/README.md)
- [Multi-Qira'at (Rewayat)](docs/features/rewayat.md)
- [Design System & iPad Standards](docs/design/README.md)
- [Git Workflow (`main` trunk-based)](docs/development/git-workflow.md)
- [Deployment Guide](docs/deployment/deployment.md)
- [Contributing Guide](CONTRIBUTING.md)
- [Self-hosting Guide](docs/contributing/self-hosting.md)

---

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

Key points:

- Branch off `main` and open PRs targeting `main`
- For React Native changes: run `npx prettier --write` and `npx tsc --noEmit`
- For `native/` changes: run `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo test --workspace`, `./scripts/build-uniffi.sh --check`, and platform tests
- Test on both iOS and Android

---

## License

Bayaan is open source under the **GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later)**.

In plain English:

- You are free to use, study, modify, and redistribute this code.
- If you run a modified version as a network service, you must make your modified source code available to users of that service.
- Any fork or derivative must be licensed under AGPL-3.0-or-later as well.
- "Bayaan" and the Bayaan logo are trademarks and are **not** licensed under AGPL. Forks must rebrand before distribution. See [TRADEMARKS.md](TRADEMARKS.md) for details.

See [LICENSE](LICENSE) for the full terms.

---

Built with care for the Muslim community.
