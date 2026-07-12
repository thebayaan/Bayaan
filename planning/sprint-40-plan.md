# Sprint 40 — Upstream absorption: Expo SDK 55 → 56 + upstream delta (#247)

**Kicked off:** 2026-07-01 (autonomous via `qariah-sprint-run`, GATE-1 approved "SDK 56 absorption (full run)").
**Branch:** `sprint-40-qariah-sdk56-upstream-absorption` (this isolated worktree `.claude/worktrees/infallible-swartz-4b33a3`).
**Base:** `qariah-main @ 0fa69f0e`.
**Autonomy ceiling:** internal TestFlight (`com.qariah.app.beta`) + Play **internal** track only. No public-beta / prod (owner's separate GATE-2 call).

## Goal

Absorb `upstream/develop` (Expo **SDK 55 → 56** upgrade + the feature/chore delta) onto `qariah-main`, preserving every Qariah divergence, and prove it on a real device + an internal verification beta. Resolves the deferred upstream-sync pass (#247).

## Why now

- Owner deferred #247 to "next sprint" on 2026-06-30 (then characterized as a "31-conflict merge, negligible content").
- Upstream has since landed the **Expo SDK 56 upgrade** (`feat/upgrade-expo-sdk-56` #294) → the delta is now genuinely-heavy, not cosmetic.
- Sized via the actual merge (S39 rule #1): **29 commits, 32-conflict merge.**

## Upstream delta (`qariah-main..upstream/develop`, 29 commits)

Headline: **Expo SDK 55 → 56** — `2a16c264` deps bump, `240d23e1` React Compiler enabled in `app.config.js`, react-navigation → expo-router re-exports (`e8f0bf6d`/`3fc737db`/`6901afee`/`4cecf254`), `c2fdfdc3` `absoluteFillObject`→`absoluteFill`, `60964178` inline `EventSubscription`, iOS SDK-56 project/Podfile/Info.plist/entitlements/PrivacyInfo/ShareViewController, Android SDK-56 build.gradle/gradle-wrapper/manifest/styles/splash, `57e72156` `.npmrc` legacy-peer-deps, `90dda5e9` `@react-native/jest-preset`, removals of `sentry.properties` + `ExportOptions.example.plist` + Play metadata. Plus genuinely-new features: **`download-all-for-reciter`** (#307, `d3b7b9fc` + `ea6aba39` guard) and `427923aa` `upload-adhkar-audio` script.

## 32 conflicting files (from the sizing test-merge)

Native config: `android/app/build.gradle`, `AndroidManifest.xml`, `res/values/styles.xml`, 11× `res/drawable*/splashscreen_logo.png`, `ios/Podfile.lock`, `ios/Qariah.xcodeproj/project.pbxproj`, `ios/Qariah/Supporting/Expo.plist`, `ios/Bayaan/Info.plist`, `ios/ExportOptions.example.plist`, `ios/ShareExtension/ShareViewController.swift`.
Play listing: `android/app/src/main/play/*` (title, descriptions, contact, release-notes, feature-graphic, icon).
Deps: `package.json`, `package-lock.json`.
Config: `app.config.js`.
App code: `app/(tabs)/(c.collection)/collection/notes.tsx`, `components/reciter-profile/ReciterProfile.tsx`.

## Stories

### S40.0 — `git merge upstream/develop` + resolve 32 conflicts
Resolution policy (preserve Qariah divergences, take SDK-56 native machinery):
- **`package.json` / `package-lock.json`** — take SDK-56 dep set; re-apply Qariah's fork-only deps (`@quranjs/api`, etc.); keep Qariah scripts (`android` Java-21, `bootstrap`, `verify-*`). Reconcile, then a clean `npm install`.
- **iOS native** (`Podfile.lock`, `project.pbxproj`, `Expo.plist`, `Info.plist`, `ShareViewController.swift`, `ExportOptions.example.plist`) — take upstream SDK-56 changes; re-apply Qariah's bundle id (`com.qariah.app`), display name, `withIosRemoveOAuthCallbackScheme`/scheme handling, DEVELOPMENT_TEAM, App-Group, and the `CFBundleURLTypes` iOS-OAuth-scheme fix (must re-verify: only `qariah` + `exp+qariah`, no `com.qariah.app` URL scheme — 2026-06-17 standing rule). **`ios/ExportOptions.beta.plist` is gitignored — copy from the main checkout before any iOS archive** (Sprint-39 standing rule).
- **Android native** (`build.gradle`, `AndroidManifest.xml`, `styles.xml`) — take SDK-56 gradle/manifest; re-apply Qariah signing config, `applicationId`, POST_NOTIFICATIONS/withAndroidNotificationPermission, `withRemoveAdIdPermission`, `largeHeap`, share-intent filters.
- **11 splash PNGs** (`splashscreen_logo.png`) — **keep Qariah's** (rebranded); do NOT take upstream Bayaan artwork.
- **Play listing metadata** (`play/*`) — **keep Qariah's** (title/descriptions/graphics).
- **`app.config.js`** — Qariah uses `app.config.ts`; keep `app.config.js` **deleted** (S29 pattern). Port the React-Compiler enablement (`240d23e1`) into `app.config.ts` if it isn't there.
- **`ReciterProfile.tsx`** — take upstream SDK-56 import/API changes BUT **re-verify the `tabs.length <= 1` skeleton-gate `useEffect` (#114/#115) survives** — this is the documented S24-rule-#4 recurrence site. Also re-verify the partial-ayah / `branding.initialPlayerVerseKey` seam.
- **`notes.tsx`** — take upstream changes; **preserve the Sprint-18 QF-sync divergence** (`qfNoteId`/`qfPostId`, `syncDeleteToQf`, notes/reflections split).
- **`ios/Bayaan/Info.plist`** — investigate at merge (Qariah's iOS folder is `ios/Qariah`; a stale `ios/Bayaan/Info.plist` may need dropping).
- Absorb genuinely-new: `download-all-for-reciter` (#307) + `upload-adhkar-audio` script.
- **App-wide sweep:** apply the react-navigation → expo-router re-export migration + `absoluteFillObject`→`absoluteFill` + inline `EventSubscription` to any Qariah-only files upstream couldn't touch (Qariah-added components).

**Acceptance:** merge committed; `git diff upstream/develop` on the divergence-bearing files shows only intended Qariah deltas; no leftover conflict markers.

### S40.1 — Re-verify / rebuild patches against SDK 56
- `patches/react-native-mmkv+4.2.0.patch` — SDK 56 may bump MMKV; re-target or drop. (Guards the App-Group `getAppGroupDirectory` boot crash — #69.)
- `patches/react-native-screens+4.23.0.patch` — the iOS-26.5 tab-bar crash patch (RNS #3940); **SDK 56 likely ships a newer RNS** → the patch may be obsolete (verify + drop if so, TECH_DEBT #75) or re-target.
- Confirm `patch-package` applies cleanly post-install (no fail-loud on `npm install`).

**Acceptance:** `npm install` completes with all patches applied (or removed with rationale); no `patch-package` failures.

### S40.2 — Static gates
`npm install` (with the new `.npmrc` legacy-peer-deps) → `tsc --noEmit` (clean) → full **Jest** (SDK-56 `@react-native/jest-preset`; exit 0) → branding-conformance (clean) → `scripts/check-url-leaks.sh` (clean).

### S40.3 — Boot-gate + internal beta
- **Tier-2 RELEASE boot-gate BOTH platforms** via `qariah-boot-gate-verify` (release): Android device-verified on the **Pixel 3 (`8BNX1CU9Z`)** — past splash → Listen + live catalog → single-rewaya reciter profile surah rows render (#114, not skeleton) → audio plays (media-session) → media notification posts; iOS release archive compiles+signs (the SDK-56 iOS native compile IS the iOS gate; no iOS device attached).
- Also exercise the SDK-56-touchy surfaces: Mushaf render (Skia/DK), Settings, download-all (#307), share-extension.
- **Internal verification beta both platforms** `3.1.8 (next)` — iOS `com.qariah.app.beta` + Android Play **internal** track. (S29 rule #5: a large upstream absorption always gets a real-device verification beta.)

## Divergences planned
None new — this sprint *retires* drift by re-aligning to upstream SDK 56. New DIVERGENCE_LEDGER "2026-07-01 — Sprint 40" section documenting the take-ours vs take-upstream conflict resolutions.

## Upstream PRs planned
None (this absorbs upstream; it doesn't push). Note any chore-PR opportunity discovered (e.g. if the RNS patch proves obsolete, or an SDK-56 migration papercut).

## TECH_DEBT
- Resolves the live #247 merge.
- Re-absorb **#145** (`TimestampFetchService` RFC-015 CDN refinements) since S40.0 touches that file — reconcile with the preserved `'local'` source.
- Re-check **#75** (RNS patch) — likely obsolete under SDK 56.
- New rows #167+ for any SDK-56 fallout (React Compiler surprises, patch removals, deprecation follow-ups).
- DATA_VERSION unchanged (**9**) — no catalog schema change.

## Filed-issue pickups / loop-PR adoptions
None. Backlog is owner-gated (Play "won't open" → promote v2→prod) or device-gated (#54 bg-audio, #223 cold-start repro); loop queue empty (`awaiting-merge`=0). Post-sprint Step 0.6 is a no-op.

## Reserved counters
- DIVERGENCE_LEDGER: "2026-07-01 — Sprint 40" section.
- TECH_DEBT: rows **#167+**.
- DATA_VERSION: unchanged (9).

## External-state-write claims
- Internal TestFlight (`com.qariah.app.beta`) + Play **internal** track uploads only.
- **No R2 catalog mutation. No DATA_VERSION bump.** No upstream Bayaan PR pushes.

## Collision check (hard-rule #14)
Zero `Active`/`Closing` sprints in `ACTIVE_SPRINTS.md` at kickoff → branch off `qariah-main`.
**Worktree drift flagged at GATE 1:** `intelligent-meitner-7e04e3` has 16 unmerged app-runtime commits (incl. "restore Continue Listening row"); `compassionate-wozniak-64cfa8` looks stale (its #254 already merged). Not registered sprints; not external-state; a broad SDK-56 merge could conflict git-side if `intelligent-meitner` lands on `qariah-main` mid-sprint (recoverable). No contested external surface.

## Boot-gate verification plan
Both platforms, RELEASE, at close (Tier-2). Pixel 3 device for Android (attached); iOS release archive compile for iOS. The load-bearing gate for an SDK bump is post-merge — the pre-merge baseline (Step 6) is a proportionate toolchain sanity (`npm install` + `tsc`), since the SDK bump replaces node_modules anyway and `qariah-main` is the shipped, Sprint-39-device-verified tree.

## Expected hard-stops (by design)
SDK upgrades routinely need iterate-verify cycles. Surface to the owner (per the runner) on: boot-gate FAIL, a patch that can't be re-targeted, a React-Compiler/SDK-56 regression needing a product/design call, or a High `/code-review` finding.
