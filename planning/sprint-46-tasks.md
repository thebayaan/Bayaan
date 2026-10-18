# Sprint 46 — task plan

Plan: `planning/sprint-46-plan.md`. Branch `sprint-46-qariah-pass-b`. Work serially in the sprint worktree
(`node_modules` is 8.2 GB and the disk has about 25 GB free, so no parallel worktrees with their own install).
A task is DONE when its Tier 0 passes and both review stages pass.

Tier 0 for every code task: `NODE_OPTIONS=--max-old-space-size=8192 npx tsc --noEmit` · `npx eslint --fix <changed files>`
· targeted Jest with `BAYAAN_OVERLAY_DB_DIR=bundled` · boot-gate-lite when the task touches boot, render or native.

### Task 1: Merge upstream `fca03eed` (B1)

**Story:** S46.1 · **Files:** the upstream delta (about 412 files); conflicts expected in `app/_layout.tsx`,
`services/AppInitializer.ts`, `services/player/utils/restoreSession.ts`, `services/audio/*`, `ios/`, `android/`,
`app.config.js` (delete/modify), `package.json`, `package-lock.json`.
**Change:** `git merge --no-ff --no-commit fca03eed`. Resolve each conflict by plan §6 B1 and §7, and by the
DIVERGENCE_LEDGER rows (keep every Qariah divergence, take upstream elsewhere). Keep `app.config.ts`; delete
`app.config.js`; port its new keys into `app.config.ts` (`siri: false`, `carPlayAudioEntitlement: false`). Port the
`CarTemplateBuilder.swift` fix from Bayaan #349 (`6d0e9807`). Keep the Qariah boot and ANR instrumentation working
(re-home into `services/appBoot.ts` where upstream moved the boot). Native trees: take the side that keeps them
buildable now; Task 2 regenerates them. Lockfile by `npm install` (never `--no-package-lock`). Grep merged config
object literals for duplicate keys.
**Acceptance (Tier 0):** one merge commit (parents `e5c3d75d`… and `fca03eed`); tsc 0; full Jest green (the #253
skip stays until Task 3); branding grep clean apart from the B4 identifiers.
**Functional acceptance:** Jest; device checks queued for Tier 2.
**Test cases:** UPG, PLY, BGA, MSH, ROT, LNK, FLG, STB, PERF areas (agent and both, at Tier 2); UPG-06, EDG-04,
STB-07, STB-08, PERF-01, AUTH-01.
**Fork-discipline flags:** upstream absorption (merge commit, never squash); ledger entry at close.

- [x] Task 1

### Task 2: Regenerate the native trees; #270; #153 (B1)

**Story:** S46.2 · **Files:** `ios/**`, `android/**`, `app.config.ts`, `modules/qariah-anr-watchdog/expo-module.config.json`.
**Change:** `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 npx expo prebuild --platform ios` (and Android); verify the
customizations of plan B1 (OAuth scheme strip, App Group, Sentry phase, icons, ShareExtension, widget target, scene
manifest, entitlements, `BayaanURLScheme`). `UIRequiresFullScreen: false` in `app.config.ts`. Anr-watchdog platform
`android` only.
**Acceptance (Tier 0):** debug build and launch on the iOS simulator and the Android emulator; built Info.plist has
`UIRequiresFullScreen` false and URL schemes `qariah` + `exp+qariah` only.
**Functional acceptance:** boot-gate-lite both platforms.
**Test cases:** STB, PERF (Tier 2); EDG-20, DEV-03, ROT-04, ROT-06, UPG-07 (iPad, queued for Tier 2 / owner).
**Fork-discipline flags:** native config; Tier 2 owed.

- [x] Task 2

### Task 3: Boot instrumentation in `services/appBoot.ts`; Qariah characterization test (#243, #253)

**Story:** S46.3 · **Files:** `services/appBoot.ts`, `app/_layout.tsx`, `services/__tests__/*`, `package.json` (jest ignore).
**Change:** confirm (or finish) the re-home of plan §7. Replace the ignored upstream
`AppInitializer.characterization.test.ts` with a Qariah test that asserts the boot steps, the flag-gated services and
the instrumentation events.
**Acceptance (Tier 0):** tsc; the new test green; full Jest green.
**Functional acceptance:** Jest; device check of `cold_start_began` / `boot_*` events at Tier 2.
**Test cases:** UPG-06, EDG-04, STB-07, STB-08, PERF-01.
**Fork-discipline flags:** ledger update (the Pass A row "revisit in Pass B").

- [x] Task 3

### Task 4: Widget core set, Siri off, App Intent strings, the Qariah mark (B3, B5)

**Story:** S46.4 · **Files:** `config/nativeWidgets.config.js`, `targets/widgets/Localizable.xcstrings` (new),
`targets/widgets/Assets.xcassets/BrandMark.imageset/*`, `android/app/src/main/res/drawable/bayaan_mark.xml`.
**Change:** core set (ContinueListening, ContinueReading, QuickSurah, AyahOfTheDay, LiveActivity, PlaybackControl);
App Intent strings in Qariah wording; trace the mark from the icon art into a PDF/SVG and a 600×500 vector drawable.
**Acceptance (Tier 0):** prebuild writes the list; Jest config test; the iOS and Android builds include the assets.
**Functional acceptance:** device: add each widget, check name, mark, tap target (Tier 2).
**Test cases:** FLG, LNK.
**Fork-discipline flags:** fork config, ledger rows.

- [x] Task 4

### Task 5: Branding lint for the new modules (B4)

**Story:** S46.4 · **Files:** `.github/workflows/branding-conformance.yml`, any local branding check script.
**Change:** allowlist the module identifiers; add a check for brand literals in `.swift`, `.kt`, `.xml` under
`modules/` and `targets/` (identifiers and the documented fallbacks excluded).
**Acceptance:** the check runs locally and is green; a planted literal makes it fail.
**Test cases:** none.

- [x] Task 5

### Task 6: iOS release tooling for the widget extension (B2, #178)

**Story:** S46.5 · **Files:** `scripts/ios-archive.sh`, `scripts/verify-version-sync.js`.
**Change:** `--beta` rewrites `com.qariah.app.widget` → `com.qariah.app.beta.widget`; the EXIT trap verifies the
restore (#178 a, b); version sync checks the extension plists.
**Acceptance:** `bash -n`; the archive pre-flight passes; the trap leaves a clean tree (proved at the Tier-2 beta).
**Test cases:** none.

- [x] Task 6

### Task 7: Local tsc heap (#254)

**Story:** S46.6 · **Files:** `tsconfig.json`.
**Acceptance:** `npx tsc --noEmit` passes with the default heap while `ios/Pods` exists.
**Test cases:** none.

- [x] Task 7

### Task 8: `settings-subscreens` flow on both platforms (#259)

**Story:** S46.7 · **Files:** `.maestro/flows/regression/settings-subscreens.yaml` (+ a testID if needed).
**Acceptance:** the flow passes on the Android emulator and the iOS simulator.
**Test cases:** SET (agent).

- [x] Task 8

### Task 9: Queue view remove ✕ (#258)

**Story:** S46.8 · **Files:** `components/player/v2/PlayerContent/QueueList.tsx`, `TrackItem.tsx`.
**Acceptance:** RNTL test; device: remove a track, the only track, and the current track while the next one loads.
**Test cases:** PLY (agent at Tier 2).

- [x] Task 9

### Task 10: List + Horizontal mode in landscape (#265)

**Story:** S46.9 · **Files:** `components/mushaf/reading/ReadingPageView.tsx` (+ test).
**Acceptance:** test; device check both orientations, both platforms.
**Test cases:** MSH, ROT.

- [x] Task 10

### Task 11: Android sign-out sheet title under the tab bar (#267)

**Story:** S46.10 · **Files:** `components/auth/SignOutConfirmModal.tsx`.
**Acceptance:** test or screencap; the closed sheet draws nothing.
**Test cases:** AUTH, UPG-05.

- [x] Task 11

### Task 12: `closeAccountCheck()` race (#250)

**Story:** S46.11 · **Files:** `services/userState/accountCleanup.ts` (+ test).
**Acceptance:** a Jest race test.
**Test cases:** AUTH, UPG-05, EDG-06, EDG-08, EDG-10.

- [x] Task 12

### Task 13: Reproduce the second Mushaf reader (#280)

**Story:** S46.12 · Runs inside the Tier-2 deep-link checks. Fix if it reproduces.
**Test cases:** LNK, AUTH-01.

- [ ] Task 13
