# Retro — Sprint 45 (Pre-Pass-B foundation)

**Closed 2026-10-13.** Autonomous run through `qariah-sprint-run`. Branch `sprint-45-qariah-pre-pass-b`,
worktree `.claude/worktrees/loving-chatelet-dbeb8c`, base `qariah-main @ 2cc50ea6` (the sprint merged
`367a18c1`, PR #582, on 2026-10-12). Sprint PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) is
open. The owner merges it with a merge commit, never a squash. Detail: `planning/sprint-45-plan.md`,
`planning/sprint-45-tasks.md` and `planning/handoffs/handoff-sprint-45.md`.

## Headline

Sprint 45 landed all the work that Pass B (TECH_DEBT #240) waits for, on one branch: the ANR v2 port, Pass A,
the hot-file extraction, the player set, the QF sign-in fixes and the Phase 4 cleanup. The sprint finished all 14 tasks.
The Tier-2 release boot gate passed on both platforms at `c6f9e440` (version 3.2.2, build 2562). The two internal
betas are out: TestFlight 3.2.2 (2562) and Play internal vc2562. One device step did not run: the removal of the
only queue track (TECH_DEBT #258).

## What landed

| Task | Result |
|---|---|
| **T1 (S45.1)** | PR #507 (ANR hotfix v2 port, hard-rule #16) merged by `cde7a184`; PR #471 merged by `d4b1b381`. #471 added nothing: #507 already sends `boot_splash_flag_resolved` one time for each process. `modules/qariah-boot-splash/` is byte-identical to `hotfix/3.2.0-anr-splash`. `services/bootSplash/` was byte-identical at the merge. After T7 it differs in one import: `enrolBootRisk()` now calls `qariahAnalytics` from `services/analytics/qariahEvents.ts`. |
| **T2 (#227)** | `55405337` + `bcf5200a` remove the mini-player ✕ (ports of `d27aa0b2` + `67741e1f` from PR #284). No `mini-player-close` testID, no `playerStore.stop()`, no `LockScreenService.clearMainPlayer()`. The `playOpId` load-race guard stays; its suite is now `playerStore.loadRace.test.ts`. |
| **T3 (#226, Pass A)** | Merge commit `817bc20b` of `upstream/develop` at `8504298b`; ledger and TECH_DEBT in `214c0933`. 34 files conflicted. RFC-018 runs on upstream's `CommunityReflectionsProvider` seam. The `mushafSettingsStore` v17 migration keeps a saved reflections opt-in. `keyboardShouldPersistTaps` is back in `BrowseReciters.tsx` (Bayaan #298). Jest skips the `AppInitializer` characterization test until Pass B. `tsconfig.json` excludes `scripts/rewayah/sources`, and `lint.yml` gives tsc a 6144 MB heap. |
| **T4 (#235)** | `0daa40d1`: Settings → Clear cache pauses the player in `cleanup()` before the reset. No `stop()` call. |
| **T5 (#218 part 5)** | PR #425 merged by `70cf5383`: a play tap before `setPlayer()` waits for the player. Test E3 now uses a superseding op in place of `stop()`. |
| **T6 (#237)** | `ef9c53ff`: `removeFromQueue` clears the loading state that it supersedes, and it reads the autoplay intent before the reload. `8c13a7a2` + `4a2f2a9d`: `pauseForEmptyQueue()` pauses before a write that leaves no current track, and `LockScreenService` clears the main lock-screen controls when the queue has no track. |
| **T7 (#243)** | `a324f979`, `fba10d0b`, `c7c1b437`, `3c6b217a`. The Qariah lines in the hot upstream files went from about 2,410 to about 1,028. `services/analytics/events.ts` is byte-identical to `8504298b`. New Qariah-only files: `services/diagnostics/qariahSentryOptions.ts`, `services/analytics/qariahPostHogClient.ts`, `services/analytics/qariahEvents.ts`, `services/qariahInitConfig.ts`, `components/QariahRootEffects.tsx`, `hooks/useSplashRevealWatchdog.ts`, and `useReciterProfileSurahsWatchdog` in `hooks/useContentReadyWatchdog.ts`. Event names did not change (a script checked it). Task 7 measured a trial merge of `fca03eed` (Pass B): 16 → 15 conflicting files, and 5 → 3 conflict regions in `app/_layout.tsx`. Still open for Pass B: move the `prepare()` extras to upstream's `services/appBoot.ts`. |
| **T8 (#244)** | H1 `65be3723` (one shared token refresh). M1 `bc5ef4d9` (keep the tokens on 5xx, 429 and network errors). M2 `053cddf2` (a 401 stays retryable). H3 `2fec8a2e` + `90918ea1` (an edit or a delete of a pulled reflection acts on its post; the new post goes up before the old one goes). M4 `59540643` + `39a72d90` + `185d683f`: new `services/userState/accountCleanup.ts` and `accountKeys.ts`. The cleanup runs when a DIFFERENT account signs in, not at sign-out. Each account has its own restore flags, keyed by the SHA-256 of the QF `sub`. Legacy flags migrate. A failed post delete goes on a retry list. Notes paging: `4bd5d78e`, `2832d4bb`, `ef9fc07d` (final: `limit` 50 + `cursor`, the shape of QF's own client type). |
| **T9 (#229, #230)** | #229 was already fixed by `fef54bf0` (PR #581). #230: `3a11aac4` removes 7 of the 8 flags. `qariahRecitationStyleFilter` stays, because it hides upstream's "Recitation Styles" filter. |
| **T10 (#231, #232)** | `75e4c326` removes `expo-auth-session` and pins `react-native-mmkv` to `4.2.0`; `patches/react-native-mmkv+4.2.0.patch` applies. |
| **T11 (#234, #246)** | `b15fbae8`: one Google Play token helper, `scripts/lib/google-play-auth.mjs`. `9e123087`: a review-by date (2027-01-15) on each report-only probe. `0f5729de` + `9de9a3f2`: `scripts/lib/sentry-client.mjs`, `posthog-client.mjs` and `app-ids.mjs`; the triage lanes call GitHub through REST in `scripts/lib/triage-common.mjs`. `df560079`: the token CLI runs with `--dns-result-order=ipv4first`. |
| **T12 (#518)** | Loop draft PR [#518](https://github.com/omar-zarka/qariah-v2/pull/518) adopted by `c1c4e592` (refs #516): `branding.associatedDomain = 'qariah.org'`, the iOS `applinks:qariah.org` entitlement and the Android `autoVerify` filter. Share links open the browser until qariah.org serves both `.well-known` files. Today both URLs return the HTML home page. |
| **T13** | Upstream drafts in `planning/upstream-drafts/sprint-45/`: A `237-remove-from-queue.md`, B `235-clear-cache.md`, C `218-early-play.md`, and `315-reply.md`. Local branches `upstream-draft/s45-237`, `upstream-draft/s45-235`, `upstream-draft/s45-218`. The sprint pushed and posted nothing. |
| **T14** | #245 DECIDED (Bayaan sync engine + a Qariah-run BFF at a Pass D absorption). #249 "hold" no longer applies: the same day, a parallel session posted Bayaan [#362](https://github.com/thebayaan/Bayaan/pull/362) and [#363](https://github.com/thebayaan/Bayaan/pull/363). |

**Integration fix-ups:** `e7bdfa16` (`postsRestore.ts` links a pulled post to a note on a split-verse anchor
through `hafsVerseOfAnchor`), `9ee1ea79` (restores the committed `ios/Podfile.lock`; T10 had committed
checksum-only churn), `76f8aa22` (stale flag text in `config/branding.js` and
`docs/operations/regression-test-plan.md`).

**Whole-branch review.** `/code-review` (high) found 7 items. The sprint fixed 4 (merge `d559a228`):

- `e68eeec7`: `app/mushaf.tsx` re-renders when the DK text service becomes ready. Before, it subscribed to the
  preload state only, so a DK init without a preload notify left the spinner on screen.
- `f2ebfc6a`: `MushafPreloadService.ts` stops the settings-hydration wait after 5 s when the
  `mushaf-settings` read fails (QARIAHV2-20). A late read then resyncs the rewayah. This also closes the Pass A
  follow-up (b) in the task plan.
- `3885b659`: `loadTrackAtIndex` checks `playOpId` again after `play()`. It returns `false`, `'loaded'` or
  `'played'`, so an autoplay load writes `'playing'` only after a real `play()`.
- `c8282180`: `listAllNotes()` reports a truncated listing, and the notes restore then keeps its done flag
  unset.

The other 3 are new TECH_DEBT rows #250, #251 and #252. `/security-review`: no findings.

## Verification

- **Tier 0:** each task ran `npx tsc --noEmit`, eslint on the changed files and the targeted Jest suites, then
  the two-stage review. The tasks fixed each High and Medium finding before the merge.
- **Tier 1** (the PR #583 body records the numbers): `tsc --noEmit` exit 0. Jest with
  `BAYAAN_OVERLAY_DB_DIR=bundled`: 185 suites passed, 1 skipped; 2,370 tests passed, 2 skipped.
  `node --test scripts/__tests__/*.test.mjs`: 478 / 478. Duplicate-key check, branding conformance,
  `check-url-leaks.sh` and `check-portable-paths.sh`: clean. Prettier on the changed files: clean.
- **Baseline debug boot gate (kickoff, 2026-10-12): PASS.** iOS 18.2: 4/4 Maestro smoke. Android emulator
  `qariah_pixel_7`: 5/5 plus the #114 reciter-profile check. On iOS 26.5, `01-tabs` fails: that is the known
  TECH_DEBT #219. The run covered the merged commits `8fe2e440`, `90aac5d9` and `fef54bf0` in debug. Evidence:
  `~/claude/.scratch/sprint-45-kickoff-bootgate/`.
- **Tier 2 (release boot gate, both platforms): PASS** at `c6f9e440`, version 3.2.2 (2562). Evidence:
  `~/claude/.scratch/sprint-45-tier2/`.
  - **Android:** a release APK from `scripts/android-archive.sh`
    (`~/qariah-releases/qariah-3.2.2-2562-c6f9e440.apk`) on the emulator `qariah_pixel_7` (Android 14). No
    physical Pixel was attached. `dumpsys` confirms versionCode 2562. Smoke 4/4. Stage-2 regression suite 7/7.
    0 FATAL and 0 ANR.
  - **iOS:** a Release simulator build (`xcodebuild -sdk iphonesimulator`) on iPhone 16 Pro, iOS 18.2. Smoke
    4/4. Regression suite 2/7 as written. The 5 failures are flow-selector faults, not app faults: the flows use
    exact-label matches that iOS joins, and one flow uses the Maestro `back` command, which works on Android
    only. Copies with wildcard selectors pass 5/5 (`ios-adapted-flows/` in the evidence folder). The flow files
    did not change this sprint (TECH_DEBT #259).
  - **Named device steps (Android / iOS):**
    1. Listen rows; no translation row; no "Recitation Styles" row: PASS / PASS.
    2. #114 single-rewayah reciter profile: PASS / PASS.
    3. Mini player has no ✕; play and pause work: PASS / PASS.
    4. Settings → Clear cache stops the audio, hides the mini player and the Android notification, and the
       next play works: PASS / PASS. The simulator cannot show the iOS lock screen.
    5. Remove the only queue track: **NOT RUN.** The queue view shows no ✕ on any row (TECH_DEBT #258).
    6. Next works and the controls respond: PARTIAL. The "remove while the next track loads" case did not run
       (the same finding).
    7. Mushaf renders; a cold-start restore renders page 50 in 1.5 s; rotation renders: PASS / PASS.
    8. Share, Copy, Bookmark (teal), Play from here and one reflections toggle: PASS / PASS. "Word-by-word" is
       hidden because the flag `wordByWordTransliteration` is false, as on `qariah-main`.
    9. Country filter, translation filter, and search with the keyboard open: PASS / PASS.
    10. Translations download control: PASS / PASS.
    11. Theme picker: PASS / PASS.
    12. A `https://qariah.org/reciter/...` link opens the browser: as expected. `assetlinks.json` and
        `apple-app-site-association` return HTML, and `pm get-app-links` shows `qariah.org: 1024`.
  - **Not verifiable here:** the PostHog and Sentry telemetry (a release build and the simulator drop events
    by design), and the QF sign-in (the run entered no credentials). The owner checks both on the beta.
  - **New findings:** TECH_DEBT #258 to #262.
- **Stage 2 (regression suite):** ran locally, as the Tier-2 lines above show. BrowserStack App Automate has had
  no minutes since 2026-09-07.
- **Internal betas (2026-10-13), both at `c6f9e440`:**
  - **iOS:** TestFlight `com.qariah.app.beta` 3.2.2 (2562), QF prelive. Delivery UUID
    `4c2e96ae-54e3-4941-a839-bb0c9015f49d`. Archive:
    `~/Library/Developer/Xcode/Archives/2026-10-13/Qariah-beta-3.2.2-2562.xcarchive`. The first archive try
    stopped on the known version drift; `VERIFY_FIX=1` fixed it (the standing rule).
  - **Android:** Play internal track, versionCode 2562, Edit `16760309419073615837`, committed. An independent
    track read shows internal = 2562 `completed`, and production unchanged (2027 `inProgress` 0.4 and 1717
    `completed`). This was the first real run of the new `scripts/lib/google-play-auth.mjs` token helper. It
    worked.
  - **Play versionCode floor:** the floor is now 2562. A future `hotfix/3.2.0-anr-splash` build must derive
    above 2562, so raise the `VERSION_CODE_OFFSET` of that branch.
- **Fixed-in stamping (post-sprint Step 14b):** `fixed-in:2562` on #282, #291, #296, #312, #317, #519 and #547.
  Two issues are NOT stamped, on purpose:
  - #223: the splash v2 fix is behind the PostHog flag `nonblocking_splash_v2`. The flag targets `$app_build`
    2027 only, so build 2562 runs it OFF.
  - #516: the app side ships, but share links work only after qariah.org serves the `.well-known` files.
- **CI on PR #583 (2026-10-13):** branding and TypeScript passed. Jest and the upstream `Gradle assembleDebug`
  job (`native-build.yml`) were still in progress when this retro was written.

## Regression suite (Step 6.5)

- **Removed:** `.maestro/flows/smoke/04-mini-player-close.yaml`, with the ✕ (#227). The smoke suite now has 4
  flows on both platforms (`00-launch`, `01-tabs`, `02-browse-to-play`, `03-mushaf-open`). Slot `04` stays
  empty. `.maestro/README.md` says so.
- **Added:** no new flow. The sprint changed behaviour on surfaces that the smoke suite already opens. The new
  behaviour needs a device check, not a new standing flow.
- **Device steps queued for the Tier-2 run** (the run used the 12 named steps in "Verification" above. The queue
  removal (item 4), the QF sign-in (item 8) and the telemetry check (item 9) did not run. Item 3 and the Notes
  screen in item 6 have no recorded result):
  1. Mini player: no ✕; play and pause work on both platforms.
  2. Settings → Clear cache while audio plays: the audio stops, the mini player hides, the lock screen
     clears, and the next play works.
  3. Cold start, then a play tap in the first second: the audio starts and the button shows Pause.
  4. Queue sheet: remove the current track while the next track loads. The full-player controls stay live.
  5. Mushaf reflections (RFC-018): the toggle, the inline card and the popup.
  6. Verse actions: Share and Word-by-word. Translations download. Theme picker. Notes screen.
  7. A reciter profile surah list (`SurahCard` `versesCount`, #114). Browse → a country filter and a translation
     filter. The Listen tab shows the same rows as before.
  8. QF sign-in, sign-out, sign-in (both platforms), and one sign-in to a different account.
  9. Release build: Sentry boot breadcrumbs, `cold_start_began` and `boot_splash_flag_resolved` reach their
     destinations.

## What went well

- **Pass A went in before Pass B, as the plan said.** The 34-file merge happened on a base without the CarPlay
  stack, so each conflict had one cause.
- **The hot-file extraction paid off at once.** A trial merge of `fca03eed` after T7 had fewer conflicts, and
  `services/analytics/events.ts` left the merge surface.
- **The reviewers caught real defects.** The per-task reviewer caught the wrong QF paging parameters. The
  whole-branch review caught four seam defects that no single task showed (Mushaf readiness, the hydration
  wait, `playOpId` after `play()`, a truncated notes listing).
- **The upstream drafts are ready to post.** Each draft has a leak check, a Jest proof that its new tests fail
  on `develop`, and a clean three-way merge with the other drafts.

## What went badly

- **The controller sent the wrong QF parameters.** It took `first` / `after` from QF's generic pagination
  section. QF's own client type uses `limit` / `cursor` for notes. Commit `2832d4bb` went in, and `ef9fc07d`
  reverted it after review.
- **Two tasks branched from an older base.** Tasks 8 and 11 started on `367a18c1`, before Pass A. Task 8 merged
  with no textual conflict, but `postsRestore.ts` still compared whole-verse keys, and Pass A stores split-verse
  notes at word anchors. `e7bdfa16` fixed it at integration.
- **A session hook blocked hand-made helper worktrees.** The implementers had to restart with the Agent tool's
  `isolation: worktree`.
- **A rate limit stopped the background agents.** Each agent resumed with SendMessage after a check of its
  worktree state. The agents lost no work.
- **T10 committed checksum-only `ios/Podfile.lock` churn.** `9ee1ea79` restored the base file.
- **The PR #425 merge (`70cf5383`) lost the part-5 text of TECH_DEBT #218.** The PR #425 branch had extended
  the row to five parts. The `TECH_DEBT.md` conflict resolution kept the four-part text. This close puts part 5
  back.
- **The sprint cut draft C 2 minutes before the review fix `3885b659`.** `upstream-draft/s45-218` first had the
  `play()` check but not the `loadTrackAtIndex` part of `3885b659`. The close added that part: the branch is now
  at `89603129`, and the draft text says so.
- **The queue view has no remove ✕, so the #237 fix has Jest coverage only.** The Tier-2 gate found this on both
  platforms (TECH_DEBT #258).
- **The T1 "byte-identical" claim did not survive T7.** `services/bootSplash/index.ts` now differs from the
  hotfix line in one import. This is correct code, but the ledger said otherwise until this close.

## New standing rules (candidates; CLAUDE.md has the folded form)

1. **Parallel implementers use the Agent tool's `isolation: worktree`.** A session hook can block writes
   outside the session worktree, so a hand-made `git worktree add` path fails. Extends hard-rule #10.
2. **Check a third-party API parameter contract against the vendor's own client code for that endpoint.** A
   generic docs section can name other parameters. QF notes page with `limit` + `cursor`, not `first` /
   `after`.
3. **After each integration merge, run tsc and the full Jest suite, and read each seam that the newer base
   moved.** A branch from an older base can merge with no textual conflict and still break a seam.
4. **After a rate-limit stop, check each agent's worktree (`git status`, the last commit), then resume it with
   SendMessage.** Do not start a new agent on the same task.
5. **Run Jest with `BAYAAN_OVERLAY_DB_DIR=bundled` to run the all-DB suites as CI does.** Without it, a local
   run skips them.
6. **Local `tsc` runs out of heap while `ios/Pods` exists.** `tsconfig.json` includes `**/*.json`. Use
   `NODE_OPTIONS=--max-old-space-size=8192` until the TECH_DEBT #254 fix lands.

## TECH_DEBT delta

- **RESOLVED and moved to `TECH_DEBT_ARCHIVE.md`:** #226, #227, #229, #230, #231, #232, #234, #237, #243, #244,
  #246.
- **Updated, still open:** #218 (part 5 text restored; fork side landed; drafts wait for the owner), #223
  (port on the sprint branch), #235 (fork side landed; draft B waits for the owner), #238 (bundle with draft A).
- **NEW:** #250 `closeAccountCheck` marker race (Low, A) · #251 `tokenRefreshFailed` has no reader (Low, C, pair
  with #245) · #252 upstream `native-build.yml` runs on Qariah PRs (owner decision, B) · #253 Jest skips the
  `AppInitializer` characterization test (B, at Pass B) · #254 local `tsc` runs out of heap with
  `ios/Pods` (A) · #255 QF notes paging is not proven live, and a truncated listing re-lists at each launch (B)
  · #256 an edit of a pulled reflection makes a new post (owner decision, B) · #257 upstream the three review
  fixes in upstream files (B).
- **NEW from the Tier-2 gate:** #258 the queue view shows no remove ✕ (Medium, A) · #259 five regression flows
  fail on iOS as written (A) · #260 Android `uiautomator` cannot see the full-player sheet (B) · #261 an iOS deep
  link under an open Mushaf settings sheet (B) · #262 the mini player shows a placeholder image for some
  reciters (B). Next id: #263.

## Addendum 2026-10-16/17: iOS Mushaf rotation fix

**Status:** DONE. Merge `f6f8df93` (fix branch tip `a9522cd7`) fixed the iOS Mushaf rotation artifacts. The
Tier-2 release gate passed again at 3.2.2 (2579). The newest betas are TestFlight 3.2.2 (2579) and Play internal
vc2579. A physical-device check waits for the owner (TECH_DEBT #269). Handoff:
`planning/handoffs/handoff-sprint-45.md`, section "Follow-up 2026-10-16/17".

**What happened.**

- The owner reported on 2026-10-16 that the Mushaf reader showed artifacts when it turned between portrait and
  landscape on iOS. The defect was in every build. It reproduced on the iOS 18.2 simulator.
- Root cause, proved with native logs and frame captures: UIKit animates the reader's view frames over about
  300 ms, while React Native lays out and draws the page at the final size at once. The #258 orientation-key
  remount in `components/mushaf/main.tsx` adds a blank frame. On iOS 26, UIKit also adds property animations with
  suffixed keys. A JS-only fix cannot keep the page in step with the UIKit animation, and a mask treats the
  symptom.
- Fix: the new local Expo module `modules/rotation-stage/` (a Swift view on iOS; a plain `View` on Android and
  web), `components/mushaf/MushafRotationStage.tsx` and `components/mushaf/rotationStageGeometry.ts`. The stage
  covers the reader with a snapshot that moves with the UIKit frame animation. It lifts the snapshot in one
  place: the reader's page painted in the new layout, it is on screen and opaque for 3 frames, and (only where
  the new layout shows less than the snapshot) the morph ended. A touch lifts it at once. A native timeout of
  1.5 s always removes it. A run-loop guard strips only the animations that UIKit adds for the rotation, so an app
  animation inside the reader survives a turn. `pageForSpread` in `main.tsx` keeps the reader's page in an iPad
  (and Android tablet) two-page spread.
- Review: an iOS graphics engineer diagnosed and fixed it. An adversarial reviewer ran three rounds on the iOS 18.2
  iPhone, iOS 26.5 iPhone and iOS 26.5 iPad simulators:
  1. Approve with changes: the iOS 26 and iPad portrait turn was still broken, the geometry of pages 1–2 was
     wrong, touches passed through the cover, and the iPad cover was missing.
  2. Approve with changes: the animation guard stripped app animations.
  3. APPROVE, with one Low finding (an early touch left the guard running), fixed in `e983403c`.
- Gate: Tier-2 release gate at `f6f8df93` (3.2.2 (2579)) passed on both platforms. Android: smoke 4/4,
  regression 8/8. iOS 18.2: smoke 4/4, regression 3/8 as written and 5/5 with wildcard copies (#259). iOS 26.5:
  smoke 3/4 (`01-tabs`, #219). Rotation: 11 turn windows on iOS 18.2 and 13 on iOS 26.5, with 0 blank, cropped or
  overlapping frames, the same page before and after, and a working tap. Evidence:
  `~/claude/.scratch/sprint-45-tier2-r2/`, `~/claude/.scratch/rotation-fix/RESULTS.md` and
  `~/claude/.scratch/rotation-fix/adversarial/`.
- Betas: TestFlight `com.qariah.app.beta` 3.2.2 (2579), Delivery UUID `8e3aad40-25b3-41f3-9a18-0ea4dbdd6718`.
  Play internal versionCode 2579, Edit `07633876016555814423`. An independent read shows internal = 2579
  `completed`, and production unchanged (2027 `inProgress` 0.8, and 1717 `completed`). Play's global floor is now
  2579. `engagement.buildsToWatch` includes 2579 (`1e9ce354`).
- Not tested: a physical iPhone (120 Hz ProMotion), a physical iPad, Stage Manager and other resizes with no
  animation, and iOS 16.4–17.

**What went well.**

- The first fix came from frame evidence, not from a guess. The owner report named a symptom; frame captures and
  native logs named the cause. Then the fix could keep the page in step with UIKit.
- The adversarial reviewer found three real defects that the first fix missed: the iOS 26 and iPad turn, the
  pages 1–2 geometry, and an animation guard that stripped app animations.

**Process lesson.** A cross-platform visual bug that only a device shows needs frame-level evidence before and
after the fix: `simctl recordVideo` plus `ffmpeg` frames, in the same turn windows each time. A screenshot or a
single frame cannot show a 300 ms artifact. Also, an adversarial reviewer who drives the edge cases on iOS 18, iOS
26 and iPad finds defects that the author's own run does not find. All three review rounds found a real defect, and
the fix needed all three.

**TECH_DEBT delta.**

- **RESOLVED and moved to `TECH_DEBT_ARCHIVE.md`:** #263 (the rotation artifacts).
- **NEW:** #264 List and Vertical modes show the shrinking snapshot over an empty page for 3–5 frames at a
  landscape → portrait turn (B) · #265 List view + Horizontal mode in landscape shows an empty grey page all the
  time (A) · #266 Android shows a blank frame of about 0.4 s at a portrait → landscape turn (B) · #267 Android
  shows the closed sign-out sheet's title under the tab bar (A) · #268 upstream the rotation stage and
  `pageForSpread` (B, owner sign-off) · #269 the fix is not proven on a physical iPhone or iPad, Stage Manager or
  iOS 16.4–17 (B, owner device check). Next id: #270.
