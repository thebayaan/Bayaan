# Handoff — Sprint 45 (Pre-Pass-B foundation)

**Closed 2026-10-13.** Follow-ups: the iOS rotation fix (section "Follow-up 2026-10-16/17") and the release test plan, five fixes and PR #610 (section "Follow-up 2026-10-17/18"). The newest betas are 3.2.2 (2620).
Branch `sprint-45-qariah-pre-pass-b` (worktree
`.claude/worktrees/loving-chatelet-dbeb8c` under the main checkout), base `qariah-main @ 2cc50ea6`, with
`367a18c1` (PR #582) merged in. Sprint PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) is open.
Companion docs: `planning/retro-sprint-45.md`, `planning/sprint-45-plan.md`, `planning/sprint-45-tasks.md`.

## Status

1. **Status:** DONE. All 14 tasks and the whole-branch review fixes are on the branch. The Tier-2 release boot
   gate passed on both platforms at `c6f9e440` (3.2.2 (2562)). Both internal betas are out. One device step did
   not run: the removal of the only queue track (TECH_DEBT #258). The follow-up fixed the iOS Mushaf rotation
   artifacts (merge `f6f8df93`); the newest betas are 3.2.2 (2579).
2. **What Omar must do** (GATE 2):
   - Merge PR [#583](https://github.com/omar-zarka/qariah-v2/pull/583) with a merge commit (never squash).
     The Tier-2 result below says PASS.
   - Test a QF sign-in on the beta 3.2.2 (2579). The Tier-2 runs entered no credentials. Also check the iOS lock
     screen after Settings → Clear cache: the simulator cannot show it.
   - Turn the Mushaf reader between portrait and landscape on a physical iPhone and a physical iPad. Use the
     TestFlight build 3.2.2 (2579) of `com.qariah.app.beta`, in each reading mode. Report any artifact
     (TECH_DEBT #269).
   - Say whether an agent may write the upstream PRs for the rotation stage and `pageForSpread`. Reply "go" or
     "hold" (TECH_DEBT #268). Nothing is posted.
   - Decide the four items in "Owner decisions" below: (i), (j), (g) and (c).
   - Read the upstream drafts in `planning/upstream-drafts/sprint-45/` and say which to post. Decide the order
     of drafts A and B (merge order, or a stacked branch).
   - Get qariah.org to serve `/.well-known/apple-app-site-association` and `/.well-known/assetlinks.json`
     (site repo `Qariah/qariah-landingpage`; issue [#516](https://github.com/omar-zarka/qariah-v2/issues/516)).
     An agent can write the two files; reply "go".
3. **Where each thing is:**
   - Sprint PR: [#583](https://github.com/omar-zarka/qariah-v2/pull/583), branch `sprint-45-qariah-pre-pass-b`.
   - Upstream drafts: `planning/upstream-drafts/sprint-45/` and the local branches
     `upstream-draft/s45-237`, `upstream-draft/s45-235`, `upstream-draft/s45-218` (not pushed).
   - Kickoff boot-gate evidence: `~/claude/.scratch/sprint-45-kickoff-bootgate/`.
   - Tier-2 evidence: `~/claude/.scratch/sprint-45-tier2/`. The release APK is
     `~/qariah-releases/qariah-3.2.2-2562-c6f9e440.apk`.
   - Newest internal betas (rotation fix): TestFlight `com.qariah.app.beta` 3.2.2 (2579), Delivery UUID
     `8e3aad40-25b3-41f3-9a18-0ea4dbdd6718`; Play internal versionCode 2579, Edit `07633876016555814423`.
   - First internal betas (Tier-2 gate 1): TestFlight 3.2.2 (2562), Delivery UUID
     `4c2e96ae-54e3-4941-a839-bb0c9015f49d`; Play internal versionCode 2562, Edit `16760309419073615837`.
     Section "TestFlight build" below has the detail.
   - Rotation fix evidence: `~/claude/.scratch/rotation-fix/RESULTS.md`, `~/claude/.scratch/rotation-fix/adversarial/`
     and the Tier-2 re-run in `~/claude/.scratch/sprint-45-tier2-r2/`.

## Headline

Sprint 45 landed every change that Pass B (TECH_DEBT #240) waits for. Pass B and Pass C (#242) were out of scope
by the GATE 1 decision. Nothing went upstream from this run: every Bayaan post is a draft for the owner.

## What landed

- **ANR v2 port (hard-rule #16):** PR #507 (`cde7a184`) and PR #471 (`d4b1b381`). `modules/qariah-boot-splash/`
  is byte-identical to `hotfix/3.2.0-anr-splash`. `services/bootSplash/index.ts` differs in one import since
  T7 (`qariahAnalytics` in place of `analyticsService`).
- **Pass A (#226):** merge commit `817bc20b` of upstream `8504298b`; 34 files conflicted. RFC-018 is on
  upstream's provider seam; the v17 migration keeps a saved reflections opt-in.
- **Player:** #227 ✕ removed (`55405337`); #235 Clear cache pauses first (`0daa40d1`); #218 part 5, PR #425
  (`70cf5383`); #237 `removeFromQueue` (`ef9c53ff`); `pauseForEmptyQueue()` and the lock-screen clear
  (`8c13a7a2`, `4a2f2a9d`).
- **#243 hot-file extraction:** Qariah lines in the hot upstream files about 2,410 → about 1,028;
  `services/analytics/events.ts` is byte-identical to upstream.
- **#244 QF sign-in:** H1, M1, M2, H3, M4, and notes paging with `limit` + `cursor`. New
  `services/userState/accountCleanup.ts` and `services/userState/accountKeys.ts`.
- **Phase 4:** #229 (already fixed by `fef54bf0`), #230 (7 of 8 flags removed), #231, #232, #234, #246.
- **Adopted loop draft PR [#518](https://github.com/omar-zarka/qariah-v2/pull/518)** (`c1c4e592`, refs #516).
- **Whole-branch review fixes** (merge `d559a228`): `e68eeec7`, `f2ebfc6a`, `3885b659`, `c8282180`.
- **iOS rotation fix (follow-up 2026-10-16/17):** merge `f6f8df93`. The new native module
  `modules/rotation-stage/` keeps the Mushaf reader coherent while iOS rotates. Section "Follow-up 2026-10-16/17"
  below has the detail.
- **Size (at the 2026-10-13 close, before the follow-up):** 50 Qariah commits and 14 merge commits on top of `qariah-main`. `git diff 367a18c1..HEAD`: 535
  files, +255,657 / −96,842 lines (most of it is the upstream content from Pass A).

## What did not land

- **Pass B (#240) and Pass C (#242):** out of scope by the GATE 1 decision.
- **#233 (retire `release/3.2.0-pre-sdk56`):** the trigger has not fired. No `qariah-main` build is in
  production on either store.
- **Upstream posts:** drafts only, by the GATE 1 decision.
- **3 of the 7 whole-branch review findings:** recorded as TECH_DEBT #250, #251 and #252.

## Owner decisions (GATE 2)

- **(i) Pass A visible changes.** The policy took upstream's RFC-018 components. The owner checks these on the
  beta:
  - The reflections toggle moved in the Mushaf settings, and it lost the "Learn more about QuranReflect" link.
  - The reflections popup has no Arabic verse and no "View all" footer.
  - The inline card sits under the Arabic line.
  - The bookmark tint is upstream's teal (it was yellow).
- **(j) Sign-out dialog copy.** It does not say that synced notes leave the device when a different account
  signs in (M4 cleanup). The owner writes the copy, or says "keep".
- **(g) H3 trade-off (TECH_DEBT #256).** An edit of a pulled reflection makes a new post, so its likes and
  comments go with it. QF has `PATCH /v1/posts/{id}` (`postsControllerEdit`) with a body that the docs do not
  give. Decide: accept, or let an agent probe the endpoint.
- **(c) Upstream workflow `.github/workflows/native-build.yml` (TECH_DEBT #252).** Pass A brought it in. It runs
  `Gradle assembleDebug` on Java 17 on every Qariah PR that touches `package.json`, `android/`, `plugins/` or
  `patches/`. Its first run on PR #583 was in progress on 2026-10-13. Decide: keep it, guard it to the upstream
  repository, or disable it.

## Deferred to Sprint 46

1. **Pass B (TECH_DEBT #240)** — merge exactly `fca03eed` (CarPlay, Android Auto, widgets, RFC-021 seams). Plan:
   `planning/upstream-absorption-carplay-widgets-plan.md` §6. PR #583 must merge first. Owner items first
   (plan §4):
   - O1: the Apple CarPlay audio entitlement (requested 2026-10-12). Until Apple grants it, set
     `carPlayAudioEntitlement: false`.
   - O2: Siri on the App ID: enable it, or set `siri: false`.
   - O3: App IDs `com.qariah.app.widget` and `com.qariah.app.beta.widget` with the App Group
     `group.com.qariah.app`.
   - O4: no Android Auto Play Console opt-in during Pass B.
   - O5: which widgets Qariah ships (`config/nativeWidgets.config.js`).
   - O6: the Qariah mark as a single-colour vector.
   - The #243 item that moves to #240: hook the Qariah `prepare()` extras onto upstream's
     `services/appBoot.ts`.
   - TECH_DEBT #253: replace the skipped `AppInitializer` characterization test with a Qariah one.
2. **Pass C (TECH_DEBT #242)** — Expo SDK 57 + Arabic UI, after Pass B and its beta. Owner decision 2026-10-13:
   ship the Arabic UI (plan §6b).
3. **#233** — carry. Retire `release/3.2.0-pre-sdk56` only after a `qariah-main` build is in production on both
   stores.
4. **Upstream drafts (owner first)** — `planning/upstream-drafts/sprint-45/`:
   - Draft A `237-remove-from-queue.md`, draft B `235-clear-cache.md`, draft C `218-early-play.md`, and
     `315-reply.md`.
   - Draft B depends on draft A. Without A, B clears the lock screen while the audio plays.
   - Rename each branch to a `fix/` name before the push (upstream `CONTRIBUTING.md`).
   - Draft C is complete: `upstream-draft/s45-218` at `89603129` has the `loadTrackAtIndex` part of the review
     fix `3885b659`. Its leak check is CLEAN, and it merges with drafts A and B with no conflict.
   - TECH_DEBT #218, #235, #238 and #257 track these posts.
5. **#516 share links** — qariah.org must serve the two `.well-known` files. The beta App ID
   `com.qariah.app.beta` needs the Associated Domains capability (`-allowProvisioningUpdates` can add it at the
   archive).
6. **Queue view has no remove ✕ (TECH_DEBT #258, Bucket A).** Both platforms, 1 track or 114. Find the cause and
   fix it. Then run the device steps that did not run in Sprint 45: remove the only queue track, and remove the
   current track while the next track loads.
7. **iOS regression flows (TECH_DEBT #259, Bucket A).** Five `.maestro/flows/regression/*` flows fail on iOS as
   written. Make them platform-safe with testIDs or wildcard selectors.
8. **New TECH_DEBT rows:** #250 (Bucket A), #251 (C, with #245), #252 (B, owner), #253 (B, at Pass B), #254 (A),
   #255 (B, device check), #256 (B, owner), #257 (B, upstream). From the Tier-2 gate: #258 (A), #259 (A), #260
   (B), #261 (B), #262 (B). From the rotation fix: #263 is RESOLVED (in `TECH_DEBT_ARCHIVE.md`); the open rows are
   #264 (B), #265 (A), #266 (B), #267 (A), #268 (B, upstream) and #269 (B, device check). Next id: #270.
9. **Still open from earlier sprints:** #245 waits for upstream `feature/qf-integration`; #247 (Bucket B);
   #248 (hydration-guard draft and the RFC-007 questions wait for the owner); #249 (answer reviews on Bayaan
   [#362](https://github.com/thebayaan/Bayaan/pull/362) and [#363](https://github.com/thebayaan/Bayaan/pull/363)).

10. **Rotation follow-ups (from the 2026-10-16/17 fix):**
    - #265 (Bucket A): List view + Horizontal mode in landscape shows an empty grey page all the time.
      `ReadingPageView` uses fixed portrait sizes. The defect is older than the fix.
    - #267 (Bucket A): Android shows the closed sign-out sheet's title "Sign out of Qariah?" at the bottom of
      Settings, under the tab bar. File: `components/auth/SignOutConfirmModal.tsx`.
    - #264 (Bucket B): in List and Vertical modes, a landscape → portrait turn shows the shrinking snapshot over
      an empty page for 3–5 frames (it was about 9 blank frames).
    - #266 (Bucket B): Android shows a blank frame of about 0.4 s at a portrait → landscape turn. The stage is
      iOS-only.
    - #268 (Bucket B): upstream the stage and `pageForSpread` to Bayaan, after the owner agrees.
    - #269 (Bucket B): the owner checks a physical iPhone and iPad, Stage Manager and iOS 16.4–17.

## Follow-up 2026-10-16/17: iOS rotation fix

1. **Status:** DONE. The iOS Mushaf rotation artifacts are fixed on the sprint branch (merge `f6f8df93`). The
   Tier-2 release gate passed again. The betas 3.2.2 (2579) are out on both stores. One check waits for the
   owner: a physical device (TECH_DEBT #269).
2. **What Omar must do:**
   - Turn the Mushaf reader on the TestFlight build 3.2.2 (2579), on a physical iPhone and iPad, in each reading
     mode (#269).
   - Reply "go" or "hold" for the upstream PRs of the stage and `pageForSpread` (#268).
3. **Where each thing is:**
   - Code: `modules/rotation-stage/`, `components/mushaf/MushafRotationStage.tsx`,
     `components/mushaf/rotationStageGeometry.ts` and `components/mushaf/rotationTurnState.ts`. Sprint PR:
     [#583](https://github.com/omar-zarka/qariah-v2/pull/583).
   - Design: `DIVERGENCE_LEDGER.md`, the entries dated 2026-10-16.
   - Evidence: `~/claude/.scratch/rotation-fix/RESULTS.md`, `~/claude/.scratch/rotation-fix/adversarial/` and
     `~/claude/.scratch/sprint-45-tier2-r2/`.

**Problem (owner report, 2026-10-16).** On iOS, the Mushaf reader showed artifacts when it turned between
portrait and landscape. The defect was in every build; it is not new. It reproduced on the iOS 18.2 simulator.

**Root cause** (proved with native logs and frame captures):

- UIKit animates the frames of the reader's views over about 300 ms.
- React Native lays out and draws the page at the final size at once. The result is a cropped page going to
  landscape, a squeezed page going to portrait, and a two-page seam.
- The #258 orientation-key remount in `components/mushaf/main.tsx` adds a blank frame. The cells unmount, and the
  new page stays hidden until its text draws.
- On iOS 26, UIKit also adds property animations with suffixed keys.
- A JS-only fix cannot keep the page in step with the UIKit animation. A mask treats the symptom.

**Fix** (merge `f6f8df93`; the fix branch tip was `a9522cd7`):

- A new local Expo module `modules/rotation-stage/`. It is a Swift view on iOS and a plain `View` on Android and
  web.
- New files `components/mushaf/MushafRotationStage.tsx` and `components/mushaf/rotationStageGeometry.ts`.
  `main.tsx` wraps the four page lists in the stage. The page renderers report when their text painted.
- The stage covers the reader with a snapshot that moves with the UIKit frame animation. It lifts the snapshot in
  one place, when all of these are true:
  - The reader's page has painted in the new layout.
  - That page is on screen and opaque for 3 frames.
  - Only where the new layout shows less than the snapshot: the morph has ended.
- A touch lifts the snapshot at once. A native timeout of 1.5 s always removes it.
- A run-loop guard strips only the animations that UIKit adds for the rotation. They have the same begin time,
  duration and curve as the morph. They run once. They do not repeat, do not autoreverse, and do not stay after
  the end. An app animation inside the reader survives a turn.
- `pageForSpread` in `main.tsx` keeps the reader's page in an iPad (and Android tablet) two-page spread. It is a
  separate bug fix in shared JS. Upstream Bayaan has the same defect.
- Bayaan has the same rotation bug. The fix has no brand name, so it can go upstream. It is a candidate. Nothing
  is posted (TECH_DEBT #268).

**Review.** An iOS graphics engineer diagnosed and fixed the defect. An adversarial reviewer ran three rounds on
the iOS 18.2 iPhone, iOS 26.5 iPhone and iOS 26.5 iPad simulators:

1. Approve with changes. The iOS 26 and iPad portrait turn was still broken. The geometry of pages 1–2 was wrong.
   Touches passed through the cover. The iPad cover was missing.
2. Approve with changes. The animation guard stripped app animations.
3. APPROVE, with one Low finding. An early touch left the guard running. Commit `e983403c` fixed it.

**Tier-2 release gate at `f6f8df93`, version 3.2.2 (2579): PASS on both platforms.** Evidence:
`~/claude/.scratch/sprint-45-tier2-r2/`.

- **Android:** smoke 4/4, regression 8/8. The named steps pass. Step 5 did not run (TECH_DEBT #258).
- **iOS 18.2:** smoke 4/4, regression 3/8 as written, and 5/5 with wildcard copies (TECH_DEBT #259).
- **iOS 26.5:** smoke 3/4 (`01-tabs` fails, TECH_DEBT #219).
- **Rotation:** iOS 18.2 had 11 turn windows and iOS 26.5 had 13. Each had 0 blank, cropped or overlapping
  frames. The page was the same before and after, and a tap worked. On Android the page stayed, with no new
  artifact.

**Betas.** Section "TestFlight build" below has the 2562 record.

- TestFlight `com.qariah.app.beta` 3.2.2 (2579), Delivery UUID `8e3aad40-25b3-41f3-9a18-0ea4dbdd6718`.
- Play internal versionCode 2579, Edit `07633876016555814423`. An independent track read shows internal = 2579
  `completed`, and production unchanged (2027 `inProgress` 0.8, and 1717 `completed`).
- Play's global versionCode floor is now 2579. This replaces the 2562 floor in the notes above. A future
  `hotfix/3.2.0-anr-splash` build must derive above 2579.
- `engagement.buildsToWatch` includes 2579. Commit `1e9ce354` added it, and it also merged `qariah-main` (#598),
  where vc2027 is at 80%.

**Not tested:** a physical iPhone (120 Hz ProMotion), a physical iPad, Stage Manager and other resizes with no
animation, and iOS 16.4–17. The owner checks these on the 2579 build (TECH_DEBT #269).

**TECH_DEBT:** #263 RESOLVED (in `TECH_DEBT_ARCHIVE.md`). New open rows: #264–#269 (see "Deferred to Sprint 46",
item 10). Next id: #270.

## Follow-up 2026-10-17/18: release test plan, device run, five fixes, PR #610

1. **Status:** DONE. The betas 3.2.2 (2620) are out on both stores. They carry five fixes from a device test
   run and the PostHog URL scrub (PR #610). The Tier-2 release gate passed on both platforms at `4c5c774b`.
2. **Test plan and catalog.** `planning/test-plan-3.2.2.md` is the release plan for this build. The 135
   cases live in `docs/operations/regression-test-plan.md`, and each case names its stage (Stage 1, 2 or 3).
   The kickoff, execute, post-sprint and sprint-run skills now select cases by risk (`2779b2a3`).
3. **Device run on 2579** (`~/claude/.scratch/test-run-2579/`): about 90 agent cases passed on the
   Android emulator, the iPhone simulators and the iPad simulator. It found five defects. All five are
   older than 2579.
4. **The five fixes** (each passed three adversarial review rounds; rows in `TECH_DEBT_ARCHIVE.md`):
   - #271 (`1f666fd7`): a restored playlist track plays after a force-stop. The saved queue comes first,
     and `playerStore.play()` loads the shown track when the player holds no source. The owner confirmed
     on 2026-10-18 that this is allowed under #207.
   - #272 (`cc4e9c15`): the rotation stage keeps a whole-page portrait snapshot, and drops it on any page
     draw. On a slowed app, the turn back showed an empty area for 25–263 ms on 2579, and 0–17 ms on 2620.
   - #273: the Continue Reading card follows the window width.
   - #274: the back arrow in the reader is not covered in landscape.
   - #275: a window resize on an iPad (and on Android) keeps the reader's page.
5. **PR #610 / issue #609** (merge `f8cc555f`, fix `4c5c774b`): the PostHog `before_send` URL scrub is in
   `services/analytics/qariahPostHogClient.ts`. The provider ignores its `options` when it gets a `client`,
   so the PR's original place did nothing on this branch. A test builds the real client and fails without
   the hook. A read-only search found 3 PostHog events with a code (Android 1717) and no Sentry event.
6. **Gate r3** (`~/claude/.scratch/sprint-45-tier2-r3/`): PASS on both platforms. Known items only: #259,
   #219, #266, #267, and the iPad spread strip that 2579 also shows.
7. **Betas:**
   - iOS: TestFlight `com.qariah.app.beta` 3.2.2 (2620), Delivery UUID `36d91e12-f976-4345-b9c8-dbdf94877d24`.
   - Android: Play internal vc2620, edit `00196879312236174475`. Play's global versionCode floor is now 2620.
   - #609 is stamped `fixed-in:2620`.
8. **Owner items:**
   - #609: delete the 3 stored PostHog events (support request), or not.
   - #269: turn the reader on a physical iPhone and iPad with 2620. The rotation stage changed again.
9. **New open rows:** #276, #277, #278, #279, #280 (`TECH_DEBT.md`).

## New standing rules

Folded into `CLAUDE.md` "Standing rules" (Process; QF; Verification):

1. Parallel implementers use the Agent tool's `isolation: worktree`, not a hand-made `git worktree add` path.
2. Check a third-party API parameter contract against the vendor's own client code for that endpoint.
3. After each integration merge, run tsc and the full Jest suite, and read each seam that the newer base moved.
4. After a rate-limit stop, check each agent's worktree, then resume it with SendMessage.
5. Run Jest with `BAYAAN_OVERLAY_DB_DIR=bundled` to match CI.
6. Local `tsc` needs `NODE_OPTIONS=--max-old-space-size=8192` while `ios/Pods` exists (TECH_DEBT #254).

## Boot-gate result

- **Kickoff baseline (debug), 2026-10-12: PASS.** iOS 18.2 simulator: 4/4 Maestro smoke. Android emulator
  `qariah_pixel_7`: 5/5 plus the #114 reciter-profile check. iOS 26.5 `01-tabs` fails (known, TECH_DEBT
  #219). It covered `8fe2e440`, `90aac5d9` and `fef54bf0` in debug.
- **Environment notes:** `com.qariah.app.alpha` also claims `exp+qariah://` on the emulator, so start the app
  with `am start -p com.qariah.app`. The new simulator `iPhone 16 Pro (iOS 18.2) boot-gate` stays.
- **Tier-2 release boot gate, both platforms: PASS** at `c6f9e440`, version 3.2.2 (2562). Evidence:
  `~/claude/.scratch/sprint-45-tier2/`. The retro (`planning/retro-sprint-45.md`, "Verification") has the 12
  named device steps.
  - **Android:** the release APK from `scripts/android-archive.sh` on the emulator `qariah_pixel_7` (Android
    14). No physical Pixel was attached. `dumpsys` confirms versionCode 2562. Smoke 4/4. Stage-2 regression
    suite 7/7. 0 FATAL and 0 ANR.
  - **iOS:** a Release simulator build on iPhone 16 Pro, iOS 18.2. Smoke 4/4. Regression suite 2/7 as written.
    The 5 failures are flow-selector faults (exact-label matches that iOS joins, and one Maestro `back`, which
    works on Android only). Copies with wildcard selectors pass 5/5 (`ios-adapted-flows/` in the evidence
    folder). The flow files did not change this sprint (TECH_DEBT #259).
  - **Did not run:** the removal of the only queue track (TECH_DEBT #258). The remove-while-loading case is also
    open.
  - **Not verifiable here:** the PostHog and Sentry telemetry, and the QF sign-in. The owner checks them on the
    beta.
- **Stage 2:** ran locally, as above. BrowserStack still has no minutes.
- **Tier-2 re-run after the rotation fix, 2026-10-17: PASS** at `f6f8df93`, version 3.2.2 (2579) on both
  platforms. Section "Follow-up 2026-10-16/17" above has the result.

## TestFlight build

The newest betas are 3.2.2 (2620): see "Follow-up 2026-10-17/18" above. The record below is the first beta, 3.2.2
(2562).

- **Version 3.2.2, build 2562** (both platforms, commit `c6f9e440`). The build number derives from the commit
  count plus `VERSION_CODE_OFFSET` 359 (`node scripts/generate-version.js`).
- **iOS:** `com.qariah.app.beta` TestFlight — build 2562, Delivery UUID
  `4c2e96ae-54e3-4941-a839-bb0c9015f49d`, QF prelive. Archive:
  `~/Library/Developer/Xcode/Archives/2026-10-13/Qariah-beta-3.2.2-2562.xcarchive`. The first archive try
  stopped on the known version drift; `VERIFY_FIX=1` fixed it (the standing rule).
- **Android:** Play internal track — versionCode 2562, Edit ID `16760309419073615837`, committed. An
  independent track read shows internal = 2562 `completed`, and production unchanged (2027 `inProgress` 0.4
  and 1717 `completed`). This was the first real run of `scripts/lib/google-play-auth.mjs`; it worked.
- **Hotfix line:** Play's global versionCode floor was 2562 after this beta. It is now 2579 (the rotation-fix
  beta). A future `hotfix/3.2.0-anr-splash` build must derive above 2579, so raise the `VERSION_CODE_OFFSET` of
  that branch.
- **Fixed-in stamping (Step 14b):** `fixed-in:2562` on #282, #291, #296, #312, #317, #519 and #547. NOT stamped,
  on purpose: #223 (the splash v2 fix is behind the PostHog flag `nonblocking_splash_v2`, which targets
  `$app_build` 2027 only, so build 2562 runs it OFF) and #516 (share links work only after qariah.org serves the
  `.well-known` files). Build 2562 is in `engagement.buildsToWatch`.
- No R2 write. `DATA_VERSION` stays 9. `VERSION_CODE_OFFSET` stays 359.
