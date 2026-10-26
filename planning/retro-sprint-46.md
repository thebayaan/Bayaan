# Retro — Sprint 46 (Pass B: CarPlay, Android Auto and native widgets)

**Closed 2026-10-18.** Interactive run through `qariah-sprint-run`. Branch `sprint-46-qariah-pass-b`, worktree
`.claude/worktrees/loving-chatelet-dbeb8c`, base `qariah-main @ e5c3d75d`. The owner approved GATE 1 on
2026-10-18. Detail: `planning/sprint-46-plan.md`, `planning/sprint-46-tasks.md` and
`planning/handoffs/handoff-sprint-46.md`.

## Headline

Sprint 46 absorbed upstream Bayaan at exactly `fca03eed` (TECH_DEBT #240) with a merge commit and finished all 13
tasks. The Tier-2 release boot gate passed on both platforms at `7d5b5ec6`, version 3.2.2 (2877). The Android
internal beta is out (vc2877, see "Publish"). The iOS beta did not upload: the widget extension needs the App IDs
`com.qariah.app.widget` and `com.qariah.app.beta.widget` (owner item O3), and Xcode could not register them with
the App Store Connect API key.

## What landed

- **Pass B merge** (`c2cddd43`, 16 conflicted files, 39 hand-resolved): CarPlay and Android Auto, the native
  widgets, the Live Activity, App Shortcuts, the RFC-021 seams and upstream's boot in `services/appBoot.ts`.
  Qariah's boot steps run as guarded hooks from `services/qariahBoot.ts`. The Xcode 26 `CarTemplateBuilder.swift`
  fix from Bayaan #349 is in, marked temporary (Pass C retires it).
- **Owner decisions (GATE 1):** a core set of six widgets (ContinueListening, ContinueReading, QuickSurah,
  AyahOfTheDay, LiveActivity, PlaybackControl); Siri off; the CarPlay audio entitlement off; the Qariah Q mark,
  traced from `assets/branding/notification_icon.png`; App Intent strings in Qariah wording
  (`targets/widgets/_shared/Localizable.xcstrings`).
- **Native:** iOS regenerated with `expo prebuild` (`e359d1e3`); a patch for `@bacons/apple-targets` 5.0.0 so a
  second prebuild works (`0dd59fdf`). The Android prebuild output was not committed (TECH_DEBT #291).
- **Fixes:** #270 (`UIRequiresFullScreen: false`), #153 (the ANR watchdog is Android-only), #253 (a Qariah boot
  characterization test; upstream's boot suite runs again), #178 (the archive trap verifies its restore), #254
  (local tsc runs with the default heap), #259 (the iOS regression flows), #258 (the queue ✕), #265 (the List +
  Horizontal landscape page, then the cutouts), #267 (the Android sign-out sheet leak), #250 (the sign-in marker
  race). #280 did not reproduce.
- **Release tooling:** `ios-archive.sh --beta` rewrites the widget id and name; one App Group for the app and both
  extensions in every variant (`1d1dc948`); a `--dry-run` option.
- **Branding:** `scripts/check-branding.sh` (one script for CI and local runs) and
  `scripts/check-native-branding.mjs` (user-visible "Bayaan" in Swift, Kotlin, XML, plist and String Catalogs).
- **Review fixes:** the car snapshot does not load uploads at boot (`b7045d5e`); its first write waits for the
  restored session, a throw in the car setup cannot fail the boot, and the link replay and watchdog know the new
  redirect routes (`c1413e52`); no phone boot sentinel for a car-first boot, and a testID for the Mushaf settings
  control (`7d5b5ec6`).

## Verification

- **Tier 0:** each task ran tsc, eslint on the changed files and targeted Jest, then the two-stage review
  (spec, then a code reviewer). Every High and Medium finding was fixed before the next task.
- **Whole-branch `/code-review` (xhigh):** 10 findings, no High. Fixed: the redirect-route replay, the car
  snapshot at cold start, the car setup guard, the dead export, the car-root sentinel, the Mushaf testID. Skipped
  with rows: #288 (sheet reopen race; the obvious guard breaks the pan-down close), #289 (shared App Group), #290
  (upstream widget flush), and the duplicated version guard (it lives in upstream `_layout.tsx`, hard rule #2).
- **`/security-review`:** no HIGH or MEDIUM finding. The new exported Android components are either not exported
  (`WidgetCommandActivity`), read-only with strict key checks (`CarArtworkProvider`), or gated by a controller
  allowlist (`BayaanLibraryService`).
- **Tier 1** at `7d5b5ec6`: `tsc --noEmit` exit 0 (default heap). Jest with `BAYAAN_OVERLAY_DB_DIR=bundled`: 268
  suites passed, 1 skipped; 3,174 tests passed, 2 skipped. Branding and `check-url-leaks.sh`: clean. Lint: 425
  errors against 417 on `qariah-main`; the 8 new ones are in upstream Pass B files (TECH_DEBT #236 note). One Jest
  worker crashed once with SIGSEGV (`AllahNameHighlightService`); the suite passed alone and on every later run.
- **Baseline:** no new kickoff boot gate. `e5c3d75d` differs from the Sprint 45 Tier-2 commit `4c5c774b` only in
  docs, so that release gate stood as the baseline.
- **Tier 2 (release boot gate, both platforms): PASS** at `7d5b5ec6`, 3.2.2 (2877). Evidence:
  `~/claude/.scratch/sprint-46/tier2/RESULTS.md`.
  - **Android:** release APK `~/qariah-releases/qariah-3.2.2-2877-7d5b5ec6.apk` on the emulator `qariah_pixel_7`.
    Smoke PASS, QP-05 and QP-08 PASS, Stage-2 regression suite 9/9.
  - **iOS:** a Release simulator build on iPhone 17 Pro, iOS 26.5. Smoke 3/4: `01-tabs` is the known #219 (rule
    R6); QP-03 passed by its steps. Stage-2 regression suite 9/9. The iPad Pro 11-inch (M5) simulator passed the
    Split View and Stage Manager page checks.
  - **Counts:** 71 PASS, 10 FAIL, 2 KNOWN, 39 NOT RUN (122 lines). No agent P0 case failed.
  - **The 10 FAIL lines** are five defects, none P0: NEW-1 a page link does not move an open reader (#281, older;
    with LNK-02 and MSH-07), NEW-2 a `mushaf/N` link or the Continue Reading widget stacks a second reader (#282,
    Pass B), NEW-3 iOS cold link into the reader has no way back (#283, older), NEW-5 the Android landscape pager
    offset (#284, older), NEW-6 the Android widget Play starts at 0:00 (#285, Pass B).
  - **Sprint items:** #258 PASS on both platforms; #265 PASS on Android and iPad (iPhone landscape: owner); #267
    PASS on Android signed out (signed in: owner); #280 not reproduced (15 tries each); the widget pickers offer
    exactly the core set with the Qariah name and mark; `qariah://player`, `qariah://quran/18?ayah=10` and
    `qariah://mushaf/50` land correctly cold and warm with no double expand; the iOS QF sign-in sheet opens on
    prelive and Cancel returns.
  - **NOT RUN:** PERF on hardware (no Pixel 3, no physical iPhone), and every case that needs a QF password, a
    lock screen or a seeded production data set (owner list in the handoff).

## Regression suite (Step 6.5)

- **New areas** in `docs/operations/regression-test-plan.md`: WID-01 to WID-09 (widgets, the Live Activity, App
  Shortcuts; WID-01 is `agent`, the rest `both` or `owner`) and CAR-01 to CAR-03 (CarPlay and Android Auto; they do
  not run until O1 / O4). New path-table rows for the widget, car and link-route paths; the boot row names
  `services/appBoot.ts`, `services/qariahBoot.ts` and `entry.ts`.
- **New flow:** `regression/player/queue-remove.yaml` gives PLY-06 a flow on Android (iOS stays an owner part).
- **Changed cases:** PLY-06, LNK-02, MSH-07, QP-10, ROT-02, ROT-05, EDG-20, SET-01, rule R6 (#259 is no longer a
  known flow fault: all 9 regression flows pass on iOS 26.5). Both Mushaf flows assert `id: mushaf-settings-button`.
  `.maestro/README.md` has the Sprint 46 status.
- **Owner-case conversion: none this sprint.** PLY-06 already had Who = agent (it had no flow). The remaining owner
  cases need a QF password, a lock screen, a physical device or a seeded production data set; the new widget cases
  need the home screen and the lock screen of a real phone.
- **Open point:** LNK-02 now matches the code: `qariah://quran/2/255` (the ayah in the path) still opens Home,
  because `app/quran/[surah]/[ayah].tsx` is the upstream stub. One Tier-2 result line says that link opens the
  reader, with no evidence file; recheck it with the #281/#282 work.

## What went well

- The trial-merge sizing and the plan (§6, §7) made a 412-file absorption a single, reviewable merge commit.
- The per-task reviewers caught two real seams before the device run: the car snapshot that opened the uploads DB
  at every cold start (M1), and the beta widget that would read an empty App Group.
- The boot characterization test caught its own fix: a mock gap made `startCarIntegration()` throw, and the new
  guard kept the boot alive.
- The Tier-2 agent found five older defects in the link and landscape paths that the widgets now reach often.

## What went badly

- **The iOS beta failed at signing.** The plan said "automatic signing may create" the widget App IDs (O3). It
  could not: Xcode's provisioning update with the App Store Connect API key failed with "Authentication failed …
  bearer token", and the App IDs do not exist. A read-only API call before the archive would have shown this an
  hour earlier.
- **An obvious review fix was wrong.** "Ignore `onClose` while `isVisible`" would have broken the pan-down close
  and left an invisible sheet that catches touches (the S38.1 class). The existing test named the case; read the
  tests of a component before you change its callback contract.
- **Parallel work in one worktree is not possible here:** `node_modules` is 8.2 GB and the disk had 14–25 GB
  free, so every implementer ran serially.
- `android-archive.sh` has no `-y` flag; one launch failed at once. Read a script's usage line before you run it
  in the background.

## New standing rules (candidates; CLAUDE.md has the folded form)

1. Before the first archive of a new extension target, list the team's bundle ids with the App Store Connect API
   (read-only). Automatic signing with the API key cannot register a new App ID here; the owner creates it.
2. An Android `expo prebuild` without `--clean` is not safe to commit as a whole: review the diff and keep only
   the intended values (TECH_DEBT #291).
3. Before you change a component's callback contract, read its tests: they often name the case that the obvious
   fix breaks (the pan-down close, #288).

## TECH_DEBT delta

- **Resolved (moved to `TECH_DEBT_ARCHIVE.md`, "Sprint 46 closes"):** #153, #178, #240, #250, #253, #254, #258,
  #259, #265, #267, #270, #280.
- **New:** #281–#295. Next id: #296.
- **Annotated:** #236 (8 new lint errors, all upstream), #269 (iPad simulator pass; the scene lifecycle is new),
  #278 (`ContinuousListView.tsx:356`).
