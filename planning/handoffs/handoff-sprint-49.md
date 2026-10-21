# Handoff — Sprint 49 (a beta build of Bayaan's "Follow my recitation")

**Headline:** the TestFlight beta `com.qariah.app.beta` 3.2.2 (3402) carries upstream's
`feat/recitation-follow-along @ 713f6307` for the owner to try. Tier 1 and the Tier-2 release gate passed on both
platforms. The branch is beta only and never merges (owner, GATE 1, 2026-10-21).

Retro: `planning/retro-sprint-49.md`. Plan: `planning/sprint-49-plan.md`. Tasks: `planning/sprint-49-tasks.md`.

## What landed

- **Branch** `sprint-49-qariah-follow-along-beta` on `origin` (cut from `qariah-main @ 58993c58`). Code commits:
  `cf685250` (the merge), `72e9762c` (the microphone), `98744444` (the branding fix), `075c3d4b` (the RFA-01 flow).
  It stays open. Do not merge it: it carries the mic permission, three native packages and code that upstream has
  not merged.
- **Records** on `qariah-main` through the docs-only PR (this file, the retro, the plan, the tasks, the manifest row,
  TECH_DEBT #331–#337, the CLAUDE.md entry, `buildsToWatch`).

## What did not land

- **Play.** No Android upload (owner, GATE 1): Play internal keeps 3369. The tested release APK is
  `~/qariah-releases/qariah-3.2.2-3401-98744444.apk` (sideload only). It is `com.qariah.app` signed with the upload
  key, so a phone with the Play install must uninstall that first (Play signs with a different key), and its
  data goes with it.
- **RFA-02** (a recitation played to the Pixel's mic): not run, the Mac's output was muted.
- **Not run on the agent side:** EDG-01, EDG-02 (host disk), ROT-01 and ROT-04 frame counts (no recorder on the
  device), PERF-04 (the harness scrolled the welcome screen), FLG-02 (no comparable production build). Details:
  the retro.

## Deferred to the next sprint

Unchanged from Sprint 48: the pickup list is "Deferred to Sprint 49" in `planning/handoffs/handoff-sprint-48.md`
and in `HANDOFF.md`. Sprint 49 took none of it.

New from Sprint 49 (all apply only when Qariah takes the feature for real, except #336 and #337):

- **#336 (Bucket A, next TestFlight beta):** 3.2.2 (3402) is now on `com.qariah.app.beta`. The next `qariah-main`
  beta of 3.2.2 must derive above 3402, or ship as 3.3.0. Check with `node scripts/generate-version.js`.
- **#337 (Bucket A):** four iOS flows fail on iOS 26.5 and pass on iOS 18.2.
- **#331–#335 (Bucket B/C):** Arabic text, the privacy policy and store forms, the model checksum, the iOS audio
  session after a mic failure, the tsc heap.
- **Owner decision, after the trial:** does Qariah want the feature? If yes, the path is upstream first: ask the
  branch owner to open the upstream PR, then absorb it from `upstream/develop` like any other change, then do
  #331, #332 and #335. Do not merge this branch.

## Notes for the upstream branch owner

The owner passes these on (they are in the retro too): the "Bayaan" literal in the mic-denied message; English-only
strings; a SHA-256 pin and an R2 mirror for the model; the iOS `playback` session restore in a `finally`.

## New standing rules

- **A beta-only branch keeps its code on the branch, and its records reach `qariah-main` in a docs-only PR.**
  (Process, agents & docs.)
- **Read an iOS 26 Maestro failure as a flow fault until the same flow fails on iOS 18.2 too** (#337).
  (Verification & testing.)
- **An agent does not change the owner's sound settings.** A case that needs sound from the Mac (a recitation to
  a device mic) goes to the owner when the output is muted. (Verification & testing.)

## Boot-gate result (Tier 2, release, both platforms) — PASS

- **Android:** Pixel 3, release APK 3.2.2 (3401) from `98744444`, QF prelive. Upgrade over 3356 past splash; smoke
  4/4; regression 13/13 (the new `recitation-mic` flow included); RFA-01, RFA-03, RFA-04, RFA-06, MSH-02, PERF-01,
  PERF-05, PERF-07, STB-06, STB-07 PASS. Evidence: `~/claude/.scratch/sprint-49/tier2/`.
- **iOS:** test iPhone 15 Pro (iOS 27.0), Release 3401: past splash, 0 crash logs, Qariah mic string, schemes
  `qariah` and `exp+qariah` only. Simulators: iOS 18.2 passes the 4 flows that fail on iOS 26.5 (KNOWN, #337);
  RFA-01 to the intro sheet PASS. Evidence: `~/claude/.scratch/sprint-49/tier2/`, `~/claude/.scratch/sprint-49/ios-device/`.

## Owner test cases

Owner test cases for 3402 (iPhone, TestFlight "Qariah Beta"):

- **Short path, about 25 min:** RFA-05, RFA-01 (on the device, with the real mic), ROT-01, PLY-07, BGA-01,
  UPG-04, QP-01, QP-03, QP-09.
- **Full list, about 75 min:** QP-01, QP-03 to QP-12; RFA-01, RFA-05; MSH-01, MSH-02, MSH-04, MSH-05, MSH-08;
  ROT-01, ROT-03, ROT-05, ROT-07, ROT-04 (iPad); PLY-01, PLY-07; BGA-01; UPG-01, UPG-02, UPG-03, UPG-04, UPG-06
  (over 3369 on the beta app); PERF-03, PERF-05, PERF-08; FLG-02 (iOS).
- **RFA-05 (new, this sprint only):** recite a page yourself in each view (Mushaf horizontal, Mushaf vertical,
  List) and once with "hide the text" (the eye). The highlight follows ayah by ayah and word by word; hidden words
  show as you recite; the page turns at the end. Also try with Bluetooth headphones: after you stop the mic, a
  surah plays at normal quality (#334).
- **Android owner parts** (STB-03, STB-07, PERF-05): only if you sideload the APK above.
- **Run on the RC:** not applicable. This branch never becomes a release candidate.

## TestFlight build

- **iOS:** `com.qariah.app.beta` 3.2.2 (3402), built from `075c3d4b`, QF prelive. Delivery UUID: fd68cdd2-5d2c-4f82-80a6-5e33cf06a4b0.
  Archive: `~/Library/Developer/Xcode/Archives/2026-10-21/Qariah-beta-3.2.2-3402.xcarchive`.
- **Android:** none (no Play upload). Sideload APK 3.2.2 (3401) above.
- **What it fixes:** nothing. It is a feature trial, so no issue gets a `fixed-in:3402` label.
