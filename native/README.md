# Bayaan Native (Rust Core + Native Swift iOS)

This directory contains the ground-up native architecture of **Bayaan** built around a **shared Rust core (`UniFFI`)** powering a thin native **Swift 6 / SwiftUI / UIKit / AVFoundation** iOS app.

> **Isolation Guarantee:** Everything in `native/` is completely self-contained and does **not** modify or affect the existing React Native / Expo app, its Metro/Babel/TypeScript/ESLint/Jest configuration, or its `ios/` / `android/` directories.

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
│   ├── bayaan-mushaf/         # 604p Madani / 610p IndoPak / QCF layout + bounded LRU page cache
│   ├── bayaan-audio/          # Multi-source audio arbiter FSM (Main / Mushaf / Adhkar / Ambient) + LockScreenMetadata
│   ├── bayaan-hifz/           # Offline Tilawa 2.0 DSP (fbank), VAD, CTC aligner, Which Ayah & Practice engines
│   ├── bayaan-content/        # Home shelves, Adhkar v9 engine, reciters/catalogs, downloads, tafseer/translations, widgets & CarPlay planners
│   └── bayaan-ffi/            # Zero-panic UniFFI facade (`BayaanEngine`) + `uniffi-bindgen` CLI
├── ios/
│   ├── Package.swift          # Swift 6 packages (`BayaanCoreModels`, `BayaanFFI`, `BayaanRustBridge`, `BayaanUI`)
│   ├── project.yml            # XcodeGen spec (`Bayaan`, `BayaanWidgets`, `BayaanShareExtension`, CarPlay)
│   ├── BayaanApp/             # Thin iOS host app, CarPlay scene, App Intents
│   ├── BayaanWidgets/         # Home/Lock Screen widgets, Control Center, Live Activities
│   ├── ShareExtension/        # Native Share Extension
│   ├── Sources/               # SwiftUI / UIKit presentation layer & UniFFI bridge
│   └── Tests/                 # 143 SwiftPM + live Rust UniFFI integration tests
├── docs/                      # Architecture, verified schemas, UI spec, reviewer guide
├── licenses/                  # Third-party license notices (GPL-3.0, NPL-1.2, MIT)
└── scripts/                   # Asset staging, ORT staging, UniFFI bindgen, XCFramework build, Zero-RN audit
```

## Quick Start (macOS + Xcode)

All commands below are run from inside `native/`:

```bash
cd native
```

### 1. Rust Core Verification

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
```

### 2. Run Swift 6 ↔ Live Rust UniFFI Integration Tests (143 tests)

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

# Stage pinned ONNX Runtime XCFramework (for offline Tilawa recitation)
./scripts/stage-ios-ort.sh

# Stage Bayaan databases, fonts, locales, catalogs & audio from the parent checkout
./scripts/stage-ios-assets.sh --profile phone

# Generate Bayaan.xcodeproj (gitignored) and open in Xcode
(cd ios && xcodegen generate)
open ios/Bayaan.xcodeproj
```

### 4. Source-Tree Zero-RN Audit

```bash
./scripts/audit-zero-rn.sh
```

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md)
- [Verified SQLite & Data Schemas](docs/SCHEMAS.md)
- [Reviewer Guide](docs/REVIEW_GUIDE.md)
- [UI Design Specification](docs/UI_DESIGN_SPEC.md)
