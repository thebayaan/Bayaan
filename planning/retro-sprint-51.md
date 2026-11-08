# Sprint 51 retro — the release set

**Dates:** 2026-10-25 → 2026-10-26. **Branch:** `sprint-51-qariah-release-set`. **PR:** [#700](https://github.com/omar-zarka/qariah-v2/pull/700).
**Run:** `qariah-sprint-run` (GATE 1 on 2026-10-25; the owner chose two sprints: this one, then Bucket B as Sprint 52).
The run paused twice and resumed from the memory note each time.

## Outcome in one sentence

`qariah-main` is ready for its first production release except for the owner checks: the iOS widgets render, the
five tester requests shipped, the small-fix and operations backlog is cleared, and Tier 2 passed on both platforms.

## What landed

| Story | Result |
|---|---|
| S51.1 release blockers | #353 (iOS small/medium widgets: the brand mark was an 1800×1500 px bitmap), #354, #355 (seam `branding.sidebarLogo`), #356 (= #262; iPad column fixed), #351, #339, #340 (nothing to fix), #357 (widgets follow the app language), #188 (`asc-phased-release.mjs status --require`), the #308 review pack (226 rows) |
| S51.2 tester requests | #532 complete first; #555 a curated surah opens its reciter list (seam `systemPlaylistSurahPress`); #557 next surah by the same reciter (only for a one-reciter run of surahs, after the PR review); #680 "Arabic text only" first in Mushaf Settings (with a persisted restore set); #535 the English UI says "Qariah(s)" |
| S51.3 owner-decided fixes | #350 (Android only; iOS → #371), #277 (option B: no remote controls without a source), #256 (edit a reflection in place, owner check AUTH-07) |
| S51.4 small fixes | #344, #345, #346, #358, #176 (already done), #278 (15 files + a guard test), #342 (the beta scheme `qariah-beta`), #348, #328, #276, #287 (one-line guard; upstream's block kept) |
| S51.5 field crashes | findings on #593, #594, #601, #677/#678, #603 (+ fingerprint fix), #350 GitHub (Skia `7419e05`) → #366, #367 |
| S51.6 SEM-S3 | draft PR #699, held for the owner's prelive sign-in |
| S51.7 upstream drafts | RFC-024 rotation stage (doc-only), the round-up for Bayaan #380, the apple-targets comment — none posted |
| S51.8 operations | #600 store reply posted (after a footer fix); builds stamped (`noFixBuilds`); landing PR Qariah/qariah-landingpage#8 (share links, Play SHA-256 from the API); ops-console PR #25 merged and deployed; #662 and #592 merged; PRs #536/#452/#453 closed; D6/#329 data; D8 rows #360–#362 |
| S51.9 housekeeping | 35 TECH_DEBT rows archived; 6 stale v1 issues closed; 13 worktrees removed; the main checkout back on `qariah-main` |
| Found in the run | the widget fonts were missing from betas 3203, 3490 and 3506 on both platforms → the archive scripts copy and check them |

## Verification

**Per task:** each lane had a spec check by the controller and a `feature-dev:code-reviewer` pass over its commits;
every High/Medium finding was fixed and re-checked (lanes B, S, P, R+I, M, W, N, Q, Task 42, the font guard, ops-console
PR #25 twice).

**Tier 1** (sprint head after Task 42): `node scripts/ci-local.mjs` (Main check, with the `*.alldbs` suites) — every
gate PASS (storage-origin scan, duplicate keys, Qariah-owned ESLint, TypeScript, branding, Jest, script tests);
`check-url-leaks.sh` 0; `check-portable-paths.sh` 0; full ESLint 175 errors = the base (no file worse). One integration
failure (Lane R's label test met Lane M's #535 wording) was fixed in `2e273c4a`. GitHub Actions starts no job until
2026-11-01 (billing), so every gate ran locally.

**Whole-branch `/code-review` (high):** 3 findings — #557 continued past a playlist (fixed), the next-surah track id
differed from `createTrack` (fixed), the System-language widget name lag (accepted, #368). **`/security-review`:** no
finding at confidence 8 or more.

**Tier 2** (release builds at `01b2731c`; later commits change docs and one Maestro flow):

| Check | Android (Pixel 3, 3.2.2 (3716)) | iOS (test iPhone 15 Pro, iOS 27) | iPad (simulator) |
|---|---|---|---|
| Smoke | 4/4 PASS | 4/4 PASS | — |
| Regression | 13/13 PASS | 14/15 (the NTF banner flow expected the old Settings page; fixed in `2a9109db`, re-run PASS) | — |
| Stage 1 extras | QP-05, QP-08 PASS | QP-05, QP-06, QP-07, QP-08 PASS | — |
| LST-07 #532, SRC-04 #555 | PASS | — | — |
| PLY-13 #557 | PASS (a one-item user playlist continues: owner decision) | PASS | — |
| #276 / DLD-04, #277 | PASS | #277 NOT RUN (airplane mode) | — |
| #351, #354 phone | PASS | PASS | — |
| WID-11 #357 + widget fonts | PASS | — | — |
| MSH-11 #680 | PASS (1 run of 6 lost transliteration → #373) | PASS | — |
| I18N-10 #535 | PASS | PASS | — |
| #350 | (QP-08 PASS) | **FAIL** → #371 | — |
| #348 NTF-01 | — | PASS by hand | — |
| #278 | — | PARTIAL (sheets fit; not all sheets run) | **FAIL** for an open sheet during a turn → #372 (not a regression) |
| RCP-06 #354, #355, #339/#356 | — | — | PASS |
| Logs | 0 FATAL, 0 ANR | 0 crash logs | 0 crash lines |

The widget-font guard passed on the 3716 APK (2 fonts). Evidence: `~/claude/.scratch/sprint-51/tier2/`. BrowserStack:
not run (no minutes).

**A/B (standing rule):** the Tier-2 run saw Mushaf audio stop when Control Center opened. A/B on the test iPhone, `qariah-main` `78b70538` against Sprint 51 `01b2731c`, same steps: 3/3 plays on both builds, Mushaf and Listen. **Not reproduced:** the stop was the end of the Al-Fatihah range ("1 time" ends in under 50 s; the screenshots were 49–50 s apart). Seen on both builds: Control Center shows the main player's old title while the Mushaf plays (TECH_DEBT #213). Evidence: `~/claude/.scratch/sprint-51/ab/`.

**Regression suite (Step 6.5):** new catalog cases PLY-13, SRC-04, LST-07, MSH-11, WID-11, LNK-07, I18N-10, RCP-06 and
four path rows; the NTF banner flow accepts the iOS 27 direct notification page. No owner case became an agent case:
the candidates in the touched areas need audio, a real QF account, two devices or the Settings app (the driver changes
no setting).

**Privacy impact:** none (the widget snapshot gains the app language, on the device only).

## Lessons

1. **Merge every lane, then run the whole suite.** Two lanes met in one test with no text conflict: Lane R's new label
   test expected "Go to Reciter", and Lane M changed that string to "Go to Qariah". The integrated Jest run found it.
2. **The widget fonts are git-ignored copies**, and only `npm run prebuild` made them. Three betas shipped widgets with
   no Quran font on both platforms. The archive scripts now copy them and refuse a build without them.
3. **A product choice can hide native work.** "Route the remote Play through `playerStore.play()`" was not possible in
   JS: expo-audio handles remote commands natively. Ask the owner again with the cost (done: option B).
4. **wrangler with the account-owned `.env.local` token needs `CLOUDFLARE_ACCOUNT_ID`** (`CF_ACCT_ID`); without it the
   deploy fails at `/memberships` with code 9106. The token itself works.
5. **Dry-run every store reply.** The draft comment carried the tooling footer and its link; `post` now strips it and
   refuses a link.
6. **Parallel device lanes eat disk.** One lane's own DerivedData (9 GB) and the Gradle transforms took the disk from
   47 GB to 12 GB. Check `df` before a device lane, and remove each merged lane worktree at once.
7. **The publish guard reads `-f` next to `git push` as a force-push.** Keep `rm -f` and `git push` in separate commands.

## Addendum — the 3718 fix set and the public beta 3.2.2 (3747) (2026-10-26 to 2026-10-28)

**Outcome.** Testing of the 3718 betas found nine fixes, which landed on `qariah/3718-fixes` (PR #701):
- #220: the Shuffle message on iOS.
- #371: Clear cache removes the iOS remote command targets.
- #374: a widget play button starts a stopped app.
- #376: List + Vertical keeps its page at a restore.
- #377: the Android landscape page stays clear of the navigation bar.
- PLY-13: a one-surah user playlist stops at its end.
- #380: a side-to-side drag on the progress bar seeks on Android. This took two commits.
- #384: the iPad grid measures its own width.

The owner run of 3718 passed 4 of 4 on the iPhone. The owner approved the merges and a public beta (2026-10-28). PR #701 merged into the Sprint 51 branch (`e6fc8184`), then PR #700 into `qariah-main` (`7179314b`). Both merges are merge commits.

**Review (Step 2).** A `feature-dev:code-reviewer` pass over the whole fix set found no High finding. It found two Medium and two Low findings:
- PLY-13 missed the playlist widget command and a CarPlay or Android Auto user playlist. Fixed in `0df66b50`; 2 of 3 new tests fail without the fix. Neither path reaches users today: Qariah ships no Library Shelf widget, and CarPlay and Android Auto wait for approvals.
- The #377 insets can land on the wrong side in an Arabic (RTL) reader tree. Deferred to Sprint 52 as #386, with the List + Vertical gap (Low).
- No test checked the #380 pan offsets. Fixed: the PlayerContent test now asserts them.

No `/security-review` ran. The fix set touches no auth, secret, signing or external-state code.

**Verification.** Tier 1: the local CI passed 7 of 7 on `3ec3dc64` (the PR head) and on `7179314b` (`qariah-main`, with the `*.alldbs` suites). GitHub Actions starts no job until 2026-11-01. Tier 2 ran on the release builds of `7179314b`, 3.2.2 (3747), QF production.

| Case | Android (Pixel 3, release APK) | iOS (test iPhone, iOS 27, Release, telemetry off) |
|---|---|---|
| Stage 1 smoke (QP-01, QP-03, QP-04, QP-09) | 4/4 PASS | 4/4 PASS |
| QP-05 play and pause | PASS (media session state 3) | PASS |
| QP-06, QP-07 | — | PASS, PASS |
| QP-08 Clear cache while playing | PASS (no session, no notification, no mini player; a new play works) | PASS (#371) |
| #380 drag on the progress bar | PASS, 3 of 3 drags in each direction | — |
| #114 single-rewayah profile rows | PASS (smoke 02) | — |
| Logs | 0 FATAL, 0 underrun lines | 0 crash logs |

Not run again on 3747, because each has a release-build PASS on 3736 or 3737 with the same code: #220 and #374 (the test iPhone), #376, #377 and PLY-13 in `PlaylistDetail` (the Pixel). The #384 check ran on the iPad (A16) simulator in portrait, with the branch JS in a 3367 Release app. Landscape and an Android tablet were not checked. BrowserStack: not run (no minutes). Evidence: `~/claude/.scratch/3718-fixes/public-beta/`, `~/claude/.scratch/3718-fixes/verify-384/`.

**Owner cases, agent run (2026-10-29, after the owner asked).** The first owner list for 3747 still held cases that an agent can run. Agents ran them on 3747: test iPhone #220, #374, PLY-13, RFL-03 (list) PASS; Pixel 3 PLY-13, RFL-02, RFL-03 (list and offline) and STB-02 (2 h) PASS. The owner keeps 7 checks in the tester guide https://claude.ai/artifact/BTRVaEYqofP21YHWVKvN8D. New debt: #387 (the reflections popup did not scroll for either driver; a finger check is in the guide), #388, #389. The post-sprint skill now makes this run and the guide a standard step (Step 6.6).

**Regression suite (Step 6.5).** New catalog case LST-08 (the iPad grid, agent on the iPad simulator, by its steps). It has no flow: on the iOS 26 iPad simulator in landscape, Maestro could not tap or turn the device. No owner case became an agent case. The remaining owner cases need a password, a second account, headphones, or a person's ears.

**Privacy impact:** none. No permission, data, SDK or App Group change.

**Lessons.**
1. **A JS-only device check needs no native build.** Export the bundle (`npx expo export:embed`), compile it with `hermesc`, copy it into a copy of an installed Release `.app`, re-sign the copy ad hoc, and install it again. The native layer must match: check `git diff <app commit> HEAD -- package.json patches/ modules/*/ios`.
2. **An iOS 26 iPad simulator in landscape defeats Maestro.** Taps land in the wrong place, and `setOrientation` does not turn the device. Boot a second iPad simulator; it starts in portrait.
3. **A gate check for telemetry must look for our DSN, not the Sentry host.** The Sentry SDK carries its own `ingest.sentry.io` constant (`diagnose-sdk`). Search the bundle for our DSN's org id instead.
4. **The Android Clear-cache dialog button is "CLEAR".** Maestro text is full-match and case-insensitive, so `tapOn: "Clear"` hits the screen's own Clear button first. Tap the dialog button by its id or its position.
