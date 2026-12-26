# Bayaan Documentation

This is the documentation hub for the Bayaan open-source Quran app.

- **Native stack (`native/`):** Rust (Edition 2024, 9 crates, UniFFI 0.33) · Swift 6 / SwiftUI / UIKit / AVFoundation (iOS 17+) · Kotlin 2.1 / Jetpack Compose / Material 3 / Media3 (Android SDK 24–36)
- **React Native stack (root):** React 19.3 · React Native 0.88 · Expo SDK 58 · Expo Router 58 · TypeScript 6.0 · `expo-audio` · Zustand · `expo-sqlite` · MMKV · Skia 2.14

---

## Getting started

New to the project? Start here:

1. [README.md](../README.md) — project overview, features, quick start (Native & React Native)
2. [CONTRIBUTING.md](../CONTRIBUTING.md) — setup guide, code standards, PR workflow
3. [Native README](../native/README.md) — building and testing the Rust + Swift + Kotlin apps under `native/`
4. [Native architecture](../native/docs/ARCHITECTURE.md) — Rust 9-crate DAG, UniFFI boundary, iOS/Android layers
5. [React Native architecture](architecture/current-state.md) — startup, audio, navigation, state, database
6. [Self-hosting guide](contributing/self-hosting.md) — running your own backend

---

## Native Architecture (`native/`)

| Document | Description |
|----------|-------------|
| [native/README.md](../native/README.md) | Native directory layout, Rust/iOS/Android build commands, tests, and Zero-RN audits |
| [native/docs/ARCHITECTURE.md](../native/docs/ARCHITECTURE.md) | 9-crate Rust core DAG, UniFFI boundary, iOS & Android native layers, RN v2 upgrade migrator |
| [native/docs/SCHEMAS.md](../native/docs/SCHEMAS.md) | Byte-exact SQLite & JSON schemas across bundled Bayaan databases and WBW/DK word grids |
| [native/docs/REVIEW_GUIDE.md](../native/docs/REVIEW_GUIDE.md) | Fast reviewer walkthrough of Rust core, UniFFI scripts, Android, iOS, and verification |
| [native/docs/UI_DESIGN_SPEC.md](../native/docs/UI_DESIGN_SPEC.md) | Native 1:1 UI parity specification against production Bayaan |
| [native/docs/ANDROID_PARITY_MATRIX.md](../native/docs/ANDROID_PARITY_MATRIX.md) | Android feature, sheet, asset, and upgrade parity matrix |

---

## Design

| Document | Description |
|----------|-------------|
| [design/README.md](design/README.md) | Design docs hub: start here before any UI work |
| [design/design-system.md](design/design-system.md) | The design system as built: themes, color tokens, typography, spacing, scaling, components |
| [design/ipad-standards.md](design/ipad-standards.md) | **Standard** for iPad and large tablets: width classes, type ramp, layout, sheets, orientation, multitasking, accessibility |
| [design/ipad-review-checklist.md](design/ipad-review-checklist.md) | Checklist for every PR that touches UI |

---

## Architecture (React Native)

| Document | Description |
|----------|-------------|
| [current-state.md](architecture/current-state.md) | Full React Native architecture overview: startup, audio, navigation, state, database |
| [playback-migration.md](architecture/playback-migration.md) | **[ARCHIVED]** Historical plan for migrating from TrackPlayer to `expo-audio` |
| [auth-removal.md](architecture/auth-removal.md) | **[ARCHIVED]** Log of authentication removal for initial release |

---

## Features

### Implemented features

| Document | Description |
|----------|-------------|
| [player.md](features/player.md) | Audio player architecture, `ExpoAudioService`, `playerStore`, queue |
| [queue.md](features/queue.md) | Queue management, track shape, repeat modes |
| [downloads.md](features/downloads.md) | Offline download system, `downloadStore`, file path resolution |
| [ambient-sounds.md](features/ambient-sounds.md) | Ambient audio, `AmbientAudioService`, ambient store |
| [verse-interactions.md](features/verse-interactions.md) | Verse annotations — bookmarks, notes, highlights |
| [ayah-timestamps.md](features/ayah-timestamps.md) | Ayah timestamp fetch, cache, and follow-along system |
| [reciter-profile.md](features/reciter-profile.md) | Reciter profile screen components |
| [whats-new.md](features/whats-new.md) | What's New / changelog feature |
| [uploads.md](features/uploads.md) | User-uploaded recitations feature |
| [mushaf-page.md](features/mushaf-page.md) | Mushaf page feature overview (see `digital-khatt/` for rendering details) |
| [digital-khatt-rendering.md](features/digital-khatt-rendering.md) | Digital Khatt rendering overview |
| [mushaf-1440.md](features/mushaf-1440.md) | Mushaf 1440: the 1441H Madinah print, glyph for glyph (layout, fonts, overlays, rewayat) |
| [adhkar-feature-plan.md](features/adhkar-feature-plan.md) | Adhkar feature — implementation reference |
| [rewayat.md](features/rewayat.md) | Multi-qira'at (rewayat) support — 8 KFGQPC readings across mushaf, player, and UGC |
| [quran-search.md](features/quran-search.md) | Full-text Quran search architecture and index |
| [shareable-links.md](features/shareable-links.md) | Deep link sharing (`bayaan://` and universal links) |
| [widgets.md](features/widgets.md) | Home/Lock Screen widgets and Live Activities |
| [carplay-android-auto.md](features/carplay-android-auto.md) | CarPlay & Android Auto integration |
| [analytics.md](features/analytics.md) | Analytics & listening insights — Phase 1 shipped (PostHog events, local aggregation, Sentry) |

### Digital Khatt (Mushaf rendering)

Deep documentation of the Uthmani Mushaf rendering system:

| Document | Description |
|----------|-------------|
| [README.md](features/digital-khatt/README.md) | Hub — reading order, TL;DR, primary source files |
| [architecture.md](features/digital-khatt/architecture.md) | System architecture |
| [data-pipeline.md](features/digital-khatt/data-pipeline.md) | Data loading pipeline |
| [rendering-pipeline.md](features/digital-khatt/rendering-pipeline.md) | Skia rendering pipeline |
| [justification-engine.md](features/digital-khatt/justification-engine.md) | Line justification engine |
| [mmkv-layout-cache-proposal.md](features/digital-khatt/mmkv-layout-cache-proposal.md) | MMKV layout cache design |
| [debugging-playbook.md](features/digital-khatt/debugging-playbook.md) | Debugging guide |
| [development-guide.md](features/digital-khatt/development-guide.md) | Development guide |
| [glossary.md](features/digital-khatt/glossary.md) | Terminology glossary |

### Planned / future features

| Document | Description |
|----------|-------------|
| [cloud-sync.md](features/cloud-sync.md) | Cloud sync (planned) |
| [smartwatch.md](features/smartwatch.md) | Smartwatch integration |
| [tv-app.md](features/tv-app.md) | TV app |
| [web-app.md](features/web-app.md) | Separate web app |
| [player-transition.md](features/player-transition.md) | Player UI transition improvements |
| [translations-tafaseer-research.md](features/translations-tafaseer-research.md) | Translations and Tafaseer research |

---

## Development

| Document | Description |
|----------|-------------|
| [app-initialization.md](development/app-initialization.md) | `AppInitializer` system, priorities, registering new services |
| [git-workflow.md](development/git-workflow.md) | Trunk-based Git workflow (`main`), branching conventions, PR & release process |
| [android-performance-enhancements.md](development/android-performance-enhancements.md) | Android performance audit and improvements |
| [performance-postmortem.md](development/performance-postmortem.md) | **[ARCHIVED]** Playback performance postmortem (TrackPlayer era) |
| [whats-new-implementation.md](development/whats-new-implementation.md) | What's New feature implementation notes |
| [i18n/README.md](i18n/README.md) | Translations and RTL: language registry, rules, adding strings and languages, glossary |

---

## Contributing

| Document | Description |
|----------|-------------|
| [CONTRIBUTING.md](../CONTRIBUTING.md) | Setup, code standards, PR workflow |
| [ai-guidelines.md](contributing/ai-guidelines.md) | AI-assisted development policy and code marking convention |
| [self-hosting.md](contributing/self-hosting.md) | Running your own backend (API, EAS) |

---

## Deployment

| Document | Description |
|----------|-------------|
| [deployment.md](deployment/deployment.md) | Full build and release process for iOS and Android |
| [terminal-ios-release.md](deployment/terminal-ios-release.md) | Terminal iOS archive & upload guide |
| [version-management.md](deployment/version-management.md) | Git-based versioning, `generate-version.js`, build numbers |

---

## Research

| Document | Description |
|----------|-------------|
| [native-tabs-inset-issues.md](research/native-tabs-inset-issues.md) | NativeTabs safe area issues |
| [native-tabs-quick-fixes.md](research/native-tabs-quick-fixes.md) | NativeTabs quick fix workarounds |
| [download-systems-analysis.md](download-systems-analysis.md) | Download codepath consolidation analysis |
| [surah-app-feature-gaps.md](research/surah-app-feature-gaps.md) | Surah app vs Bayaan feature comparison (study content first) |

---

## Performance (Android)

| Document | Description |
|----------|-------------|
| [00-tracker.md](android-perf/00-tracker.md) | Android performance work tracker (phases 1–5) |
| [android-performance-audit.md](android-performance-audit.md) | Original Android performance audit |
| [phase-2-handoff.md](android-perf/phase-2-handoff.md) | Phase 2 handoff notes |
| [phase-3-handoff.md](android-perf/phase-3-handoff.md) | Phase 3 handoff notes |

---

## Testing

| Document | Description |
|----------|-------------|
| [download-testing.md](testing/download-testing.md) | Manual download regression test checklist |
| [mushaf-1440.md](testing/mushaf-1440.md) | Mushaf 1440 test notes |
| [argent-flows.md](testing/argent-flows.md) | Argent test flows |
| [.maestro/README.md](../.maestro/README.md) | CI Simulator Maestro E2E flows |

---

## Implementation plans (shipped)

These documents were written before implementation and are kept for historical reference.

| Document | Feature |
|----------|---------|
| [2026-03-04-word-by-word-translation-design.md](plans/2026-03-04-word-by-word-translation-design.md) | Word-by-word translation design |
| [2026-03-04-word-by-word-implementation.md](plans/2026-03-04-word-by-word-implementation.md) | Word-by-word implementation plan |
| [2026-03-06-android-floating-ui.md](plans/2026-03-06-android-floating-ui.md) | Android floating tab bar + player |
| [2026-03-06-android-floating-ui-design.md](plans/2026-03-06-android-floating-ui-design.md) | Android floating UI design |
| [2026-03-07-on-demand-timestamps.md](plans/2026-03-07-on-demand-timestamps.md) | On-demand timestamp fetch |
| [2026-03-07-mushaf-thematic-highlighting.md](plans/2026-03-07-mushaf-thematic-highlighting.md) | Mushaf thematic highlighting |
| [2026-10-29-reciter-images-cdn.md](plans/2026-10-29-reciter-images-cdn.md) | Reciter images CDN migration |
| [2026-11-14-word-study/README.md](plans/2026-11-14-word-study/README.md) | Word Study (I'rab, Gharib, Rasm, Readings, Search) |
