# Handoff — Sprint 50 (an agent drives the physical test iPhone)

## Status

**<!-- STATUS -->**

**What Omar must do:**
<!-- OWNER -->

**Where:**
- Branch `sprint-50-qariah-iphone-driver`; PR <!-- PR -->.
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

<!-- NOT LANDED -->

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

<!-- BOOTGATE -->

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

<!-- BUILDS -->

## External writes

<!-- EXTERNAL -->
