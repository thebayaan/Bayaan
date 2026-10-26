# Handoff — Sprint 50 (an agent drives the physical test iPhone)

## Status

**PARTIAL — closed 2026-10-22; PR [#668](https://github.com/omar-zarka/qariah-v2/pull/668) MERGED 2026-10-23
(merge commit `6af73748`). The internal betas 3.2.2 (3490) are uploaded on both platforms. Everything in the approved scope landed
except #289 (the beta App Group), which waits for your Apple Developer portal step.**

**What Omar must do:**
1. ~~Merge PR #668~~ — done 2026-10-23 (`6af73748`), after every check passed.
2. ~~#289 portal step~~ — done 2026-10-23 (the owner); the data move passed on the test iPhone, branch `qariah/289-beta-app-group`. (Checked 2026-10-22 10:10 PDT: still MISSING.) In the Apple Developer portal, add the App Group
   `group.com.qariah.app.beta` to the App IDs `com.qariah.app.beta`, `com.qariah.app.beta.share-extension` and
   `com.qariah.app.beta.widget` (the Parts A and B that I gave you on 2026-10-21). Then reply "go": an agent merges
   branch `s50-task16`, builds, and checks the data move on the test iPhone.
3. **Merge and deploy [omar-zarka/qariah-ops-console#21](https://github.com/omar-zarka/qariah-ops-console/pull/21)**
   (`npm run deploy` from a clean `main`). It closes #318, #322 and #70 (b).
4. **Test the betas** with the owner cases below (about 3 h).
5. **Decide the GATE 2 items** in "Owner decisions".

**Where:**
- Branch `sprint-50-qariah-iphone-driver`; PR [#668](https://github.com/omar-zarka/qariah-v2/pull/668).
- Plan `planning/sprint-50-plan.md`; tasks `planning/sprint-50-tasks.md`; retro `planning/retro-sprint-50.md`;
  driver probe `planning/sprint-50-iphone-driver-probe.md`.
- #289 code: branch `s50-task16` (tip `05d2c6f7`), not merged.
- Ops console: [omar-zarka/qariah-ops-console#21](https://github.com/omar-zarka/qariah-ops-console/pull/21) (open).
- Device evidence: `~/claude/.scratch/sprint-50/` (`tier2/`, `qp06/`, `qp10/`, `qp12/`, `a11y-sheet/`, `driver/`).

## Headline

An agent now drives the physical test iPhone (iOS 27) with no person, through WebDriverAgent: install, tap, type,
swipe, system alerts, the screen tree, screen video, Control Center, and the `.maestro` flows. Its first runs found
two iOS P0 defects that were already on `qariah-main` (QP-07: a 5 s wait on the first play after a launch; QP-08: a
tab tap that iOS 26.1+ dropped), and three places that VoiceOver could not reach (the bottom sheets, the full
player, Browse Reciters). The sprint fixed all five.

## What landed

Per story, with commits: `planning/retro-sprint-50.md` → "What landed".

- **S50.1 the iPhone driver** (#299, #219): `scripts/iphone/`, `scripts/iphone.sh`, `scripts/iphone-device-test.sh`,
  tests `scripts/__tests__/iphone-driver.test.mjs`. Usage: `qariah-boot-gate-verify` step 8, `.maestro/README.md`.
- **S50.2 iOS owner cases → agent:** QP-05, QP-06, QP-07, QP-08, QP-10, QP-12, NTF-01 (banner), NTF-08 (both
  halves), PLY-04 (iOS).
- **S50.3 Bucket A:** #320, #321/#335, #323, #326, #330.
- **S50.4** `VERSION_CODE_OFFSET` 359 → 385 (#336): the next 3.2.2 beta derives above 3402.
- **S50.6** #70 (a)(c) in the app (a partial upload plays from its suffixed path), #224.
- **S50.7** #262, #261, #316, #315 (found on the iPhone: the reader was blank for one launch after a device-language change), #269; the labels and testIDs of the full player (owner request).
- **S50.8** #236 (three rules-of-hooks defects, the lint pass, a blocking ESLint gate on Qariah-owned files).
- **S50.9** #174, #175, #189, #181, #298.
- **Found by the driver:** the sheets and Browse Reciters were one accessibility element each (`accessible={false}`);
  QP-08 (`patches/react-native-screens+4.29.0.patch`, a backport of react-native-screens PR #4862); QP-07
  (`services/audio/ExpoAudioService.ts`: the first load of a player accepts its first ready status).

## What did not land

- **#289** (the beta App Group): the code is on branch `s50-task16` (reviewed), held for the portal step (owner item 2).
- **The ops console deploy** (#318, #322, #70 (b)): PR #21 is open (owner item 3).
- **#70 (a)(c) cannot show on a device yet:** no live catalog entry has `audio_path: 'suffixed'` until the ops console
  deploys; unit tests cover the branch, and the existing partial cards play (LST-06).
- **Not run at Tier 2:** EDG-02 (it tests the Mushaf database on a low disk, which this sprint does not change) and
  STB-07/STB-08 (the two `modules/*/index.ts` changes only put a comment in an empty function).
- **New defect, not fixed:** #351 (on Android in Arabic, the sticky title of a reciter profile loses its first
  letter when the name ends in "…").

## Owner decisions (GATE 2)

- **(a) #289, the beta App Group.** The code is on branch `s50-task16` (reviewed), not on this PR. It needs the
  owner's Apple Developer portal step first (the App IDs `com.qariah.app.beta.share-extension` and
  `com.qariah.app.beta.widget` with the App Group `group.com.qariah.app.beta`). Check:
  `./scripts/ios-archive.sh --dry-run --beta` must show OK or UNCONFIRMED, not MISSING (it showed MISSING on
  2026-10-22). After that an agent merges `s50-task16`, builds, and checks the data move on the test iPhone.
- **(b) The QP-07 fix and the #207 decision.** TECH_DEBT #207 says "no stall notice, no re-load, no recovery". The
  QP-07 fix adds none of those; it removes a wrong 5 s wait. Object here if you read it as an exception.
- **(c) Upstream.** Nothing went upstream. Each Sprint 50 ledger section names its upstream candidate: the sheets'
  `accessible={false}`, the player labels, the react-native-screens backport (Bayaan has the same version), the
  QP-07 first-load rule, #70 `audio_path`, #262 artwork, #261, #316, #320. Choose which to offer to Osman.
- **(d) The owner checks that the agent cannot do on iOS** (TECH_DEBT #350): the lock-screen look after "Clear
  cache" (Control Center keeps an empty "Qariah" entry); the NTF-01 banner after the first cold Settings open
  (#348).

## Deferred to Sprint 51

1. **Owner-dependent:** #289 (portal step, then merge `s50-task16`); qariah-ops-console PR #21 merge and deploy
   (#318, #322, #70 (b)); #350; #324 (the iOS background run of the notifications); #308 (the native-speaker
   review of the Arabic).
2. **Bucket A (an agent can do it):** #340 (`localeCompare` tie in `data/translationCollections.ts`), #344 (the
   ESLint job name with `scripts/configure-branch-protection.sh`), #341 (after the first beta release that moves the
   #289 data), #351 (the Arabic sticky title on Android loses its first letter).
3. **Bucket B/C:** #352 (driver speed), #339 (iPad player labels), #342 (two apps register `qariah://`), #343,
   #345, #346, #347, #348, #349 (remove the screens patch at 4.30.0), #325, #327, #328, #329, #309, #300, #305,
   #291, #294.
4. **Carried:** server push (Phase 2) only if Phase 1 moves retention; #516 share links; the tester requests #531,
   #532, #535, #555, #557; #233 (retire the release branch after a `qariah-main` production release); the Sprint 49
   follow-along decision (PR #662).

## New standing rules

Folded into CLAUDE.md "Standing rules" (Sprint 50): the iPhone driver; iOS blanks lock-screen screenshots;
accessibility is the test surface (gorhom `BottomSheet` and `TouchableWithoutFeedback` are accessible by default);
an A/B on the baseline build before a defect is called a regression; APFS clones of `node_modules` for parallel
implementers; the react-native-screens 4.29.0 tab-selection patch.

## Review results

- Per task: 23 tasks, each with a spec check and a code-quality review; the review fixes are in each task's commits
  (`planning/sprint-50-tasks.md`).
- `/code-review` (high), whole branch: 8 findings, all in the iPhone driver; 7 fixed in `60a4378e`, 1 (driver speed)
  → TECH_DEBT #352.
- `/security-review`: no finding at confidence 8 or more.
- Tier 1 at `ceed018b`: `npm run typecheck` 0; `node scripts/lint-qariah-owned.mjs` (blocking) 0; full ESLint
  (advisory) 164 errors, none new (the 3 changed files that have errors have the same errors on `qariah-main`);
  Jest 413 of 414 suites and 4,801 tests passed, 2 skipped; the one failure was a pre-existing timing race in
  `hooks/__tests__/adhkarLayoutGate.qariah.test.tsx` (1 in 3 under load), fixed on fake timers in `ceed018b`
  (6 of 6 pass; it still fails without the cancel); `npm run test:scripts` 908/908; branding and URL-leak checks
  clean.

## Boot-gate result

Tier 2 release gate: PASS on both platforms (case table: `planning/retro-sprint-50.md` → "Verification").
- **Android** (Pixel 3, release 3474 from `60a4378e`): smoke 4/4, regression 13/13, the persisted-data cases (upgrade
  3369 → 3474, EDG-01 on a full disk, NTF-05/#330), LNK-02, #320 (English), #323; logcat 0 FATAL, 0 ANR. The publish
  build 3490 (`28ee3e00`) then passed smoke 4/4 and the two Mushaf regression flows on the Pixel, 0 FATAL, and its
  reader turns the right way.
- **iOS** (test iPhone 15 Pro, iOS 27, Release 3474 from `5d5d8ca6`, driven by the new driver): smoke 4/4, regression
  15/15 after two flow fixes (`7a58fb5a`), QP-06, QP-07 and QP-08 PASS; #315 reproduced 2/2, fixed, 2/2 PASS, and the
  three Mushaf flows 3/3 on the fixed build. The 3490 beta itself is not installable on the test iPhone (App Store
  signing); its app code is the same as the fixed build.
- BrowserStack: not run (no minutes). Evidence: `~/claude/.scratch/sprint-50/tier2/` and `~/claude/.scratch/sprint-50/publish/`.

## Owner test cases

Owner test cases for the Sprint 50 betas (about 3 h, plus the STB-02 soak of 2 h and two nights for NTF-10):

- **First (what this sprint changed):**
  - EDG-18: VoiceOver on the iPhone and TalkBack on Android, through the mini player, the full player and the sheets.
    The full player now has a label on each control; before Sprint 50 VoiceOver could not reach them.
  - LNK-01 (#261): open a shared link while a sheet is open; the sheet closes, and the link opens.
  - TECH_DEBT #350: after "Clear cache" while audio plays, look at the lock screen (iOS); after the first cold open of
    Settings from the Notifications banner, check that it opens the app page (#348).
  - PLY-04 on Android (the agent ran it on iOS).
- **Stage 1:** on Android, QP-00 to QP-12. On the iPhone, QP-01, QP-03, QP-04, QP-05, QP-09 and QP-11 only: the agent
  ran QP-06, QP-07, QP-08, QP-10 and QP-12, and QP-00 and QP-02 do not apply to the beta app.
- **Areas:** PLY-07, PLY-08, BGA-01, BGA-04, BGA-05, BGA-06, MSH-05, MSH-08, VRS-03, VRS-04, LST-02, RCP-03, I18N-07,
  NTF-02, NTF-04, NTF-06 (iOS), NTF-10, STB-01, STB-02, STB-03, STB-07, STB-08, PERF-03, PERF-05, PERF-08, UPG-02,
  UPG-03, UPG-04 (owner parts).
- **Run on the RC:** UPG-01, UPG-05.

## Builds

- **iOS:** TestFlight `com.qariah.app.beta` 3.2.2 (3490), Delivery UUID `2411f9ac-e751-432a-bbef-3cc07d2343e5`, QF
  prelive, built from `28ee3e00` (archive
  `~/Library/Developer/Xcode/Archives/2026-10-22/Qariah-beta-3.2.2-3490.xcarchive`).
- **Android:** Play internal versionCode 3490, Edit `09067137031204777808` committed and sent for review (no "NOT in
  review" warning), QF prelive, built from `28ee3e00`. AAB `~/qariah-releases/qariah-3.2.2-3490-28ee3e00.aab` (APK
  beside it). The Play global versionCode floor is now 3490, so a future `hotfix/3.2.0-anr-splash` build must derive
  above 3490.
- **Stamp (Step 14b):** this build fixes no filed GitHub issue (its fixes are TECH_DEBT rows and defects that the driver
  found), so `stamp-fixed-in.mjs` stamped nothing. 3490 is in `engagement.buildsToWatch`.

## External writes

- TestFlight `com.qariah.app.beta` 3490 and Play internal 3490 (above).
- `origin/sprint-50-qariah-iphone-driver` pushed; PR #668 opened.
- qariah-ops-console PR #21 (opened earlier in the sprint; not merged, not deployed).
- No R2 write, no upstream PR, no production change.
