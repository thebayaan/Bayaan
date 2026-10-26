# Sprint 50 retro — an agent drives the physical test iPhone

**Dates:** 2026-10-21 → 2026-10-22. **Branch:** `sprint-50-qariah-iphone-driver`.
**Run:** `qariah-sprint-run` (autonomous after GATE 1). The owner asked for "Sprint 49"; that number
belongs to the beta-only follow-along run (PR #662), so this run is Sprint 50.

## Outcome in one sentence

An agent now drives the physical test iPhone (iOS 27) with no person: it installs, taps, types,
swipes, answers system alerts, reads the screen tree, records the screen, uses Control Center and
runs the `.maestro` flows. The first use found two iOS P0 defects that were already on
`qariah-main`, and the sprint fixed both.

## What landed

| Story | Result |
|---|---|
| S50.1 iPhone driver (#299, #219) | WebDriverAgent route (`planning/sprint-50-iphone-driver-probe.md`); `scripts/iphone/`, `scripts/iphone.sh`, `scripts/iphone-device-test.sh`; smoke 4/4 on the phone |
| S50.2 iOS owner cases → agent | QP-05, QP-06, QP-07, QP-08, QP-10, QP-12, NTF-01 (banner), NTF-08 (both halves) |
| S50.3 Bucket A | #320, #321/#335, #323, #326, #330 |
| S50.4 build floor (#336) | `VERSION_CODE_OFFSET` 359 → 385 |
| S50.5 ops console | qariah-ops-console PR #21: #318, #322, #70 (b) (not deployed: owner) |
| S50.6 audio for partial uploads | #70 (a)(c) in the app; #224 |
| S50.7 iOS fixes | #262, #261, #316, #315 (the reader after a device-language change), #269 (rotation proof on a physical iPhone), the labels of the full player (owner request) |
| S50.8 release readiness | #236 (three flag-guard hooks defects, the lint pass, blocking ESLint on Qariah-owned files); #289 on branch `s50-task16`, waiting for the owner's portal step |
| S50.9 ops scripts | #174, #175, #189, #181, #298 |
| Found by the driver | the sheets were one accessibility element (VoiceOver could not reach any player control); Browse Reciters was one element; QP-08 (react-native-screens tab-selection bug, patched); QP-07 (a 5 s wait on a player's first source) |

## Verification

**Tier 1** (at `5d5d8ca6`, with the test fix `ceed018b`): `npm run typecheck` 0; `node scripts/lint-qariah-owned.mjs`
(blocking) 0; full ESLint (advisory) 164 errors, none new; Jest 413 of 414 suites, 4,801 tests passed (the one failure
was a pre-existing timing race in `hooks/__tests__/adhkarLayoutGate.qariah.test.tsx`, fixed on fake timers);
`npm run test:scripts` 908/908; branding and URL-leak checks clean. `/code-review` (high): 8 findings in the driver,
7 fixed (`60a4378e`), 1 → #352. `/security-review`: no finding at confidence 8 or more.

**Tier 2, Android** (Pixel 3, Android 12, release 3.2.2 (3474) from `60a4378e`; later commits change no app code):

| Check | Result |
|---|---|
| Stage 1 smoke (`.maestro/flows/smoke/`) | 4/4 PASS (the first run failed 4/4 on a screen that was off) |
| Regression (`--include-tags=regression --exclude-tags=ios-only,wip`) | 13/13 PASS; the 3 flows changed at Tier 2 then 3/3 PASS |
| NTF-05 / #330 | PASS: 2 alarms after a play, 0 after `am force-stop`, the same 2 after the open (Fri 09:00 Al-Kahf, Sun 09:00 continue listening) |
| Upgrade 3369 → 3474 (same signer; persisted-data trigger) | PASS: the restored track, the dark theme, no first-run screen, play works, 0 FATAL. The install had 0 notification alarms on both builds (probably the 15% holdout; not checked) |
| EDG-01 (on the Pixel, 0 bytes free) | PASS for no crash and no reset: a theme change and a favorite saved on the full disk and stayed after the relaunch; the playlist from before stayed. No store write failed, so the toast did not show (only PostHog's own file write failed) |
| EDG-02 | NOT RUN: it tests the Mushaf database on a low disk, which this sprint does not change; the upgrade path passed above |
| #320 | PASS in English. In Arabic the title loses its first letter when it ends in "…" → TECH_DEBT #351 |
| #323 | PASS: الجزائر, أستراليا, الكاميرون (Algeria, Australia, Cameroon), the same as iOS |
| LNK-02 (#261 area) | PASS: the 6 links, cold and warm (`/quran/2/255` opens the home tab, as the case expects) |
| logcat | 0 FATAL, 0 crash-buffer lines, 0 ANR |
| STB-07, STB-08 (`modules/` trigger) | NOT RUN: the two `modules/*/index.ts` changes only put a comment in an empty function |

**Tier 2, iOS** (test iPhone 15 Pro, iOS 27, Release 3.2.2 (3474) from `5d5d8ca6`, no Sentry DSN and no PostHog key):

| Check | Result |
|---|---|
| Stage 1 smoke | 4/4 PASS |
| Regression (15 flows, `system-playlist` is `wip`) | first run 13/15; the 2 FAIL were flow faults, fixed and then PASS: `newly-added` (the open sheet is now modal for VoiceOver, so the mini player behind it is not in the tree) and `playlist-session-restore` (the driver typed while the keyboard moved in and lost keys) |
| QP-06, QP-07, QP-08 (case scripts) | PASS |
| Now on iOS too | the queue ✕ (PLY-06) and the #271 elapsed-time check, since the full player is no longer one element |
| #315 | Reproduced 2 of 2 on the Release build (a blank reader, and a swipe to page 49 after Arabic → English); fixed (the pagers follow the native direction); after the fix 2 of 2 PASS (page 50 with text, the swipe to 51); the three Mushaf flows on the fixed build: 3/3 PASS |

**Publish build** 3.2.2 (3490) from `28ee3e00`: on the Pixel, smoke 4/4 and the two Mushaf regression flows PASS, 0
FATAL, and the reader turns the right way (50 → 51 → 50). The iOS beta cannot install on the test iPhone (App Store
signing); its app code is the same as the fixed build above.

Evidence: `~/claude/.scratch/sprint-50/tier2/` and `~/claude/.scratch/sprint-50/publish/`.

## Lessons

1. **A device driver finds what a simulator and a person miss.** QP-07 and QP-08 were owner cases on
   iOS. A person taps later than 2 s after a launch and switches tabs by habit, so both defects
   stayed hidden. The driver hit them on its first run.
2. **Accessibility is the test surface.** XCUITest sees exactly what VoiceOver sees. Each place the
   driver could not reach (the sheets, the full player, Browse Reciters) was also unreachable for a
   VoiceOver user.
3. **iOS blanks every screenshot of the locked screen.** Read the system media controls in Control
   Center instead; they use the same remote commands.
4. **Prove "pre-existing" with an A/B on the baseline build before you call a defect a regression.**
   Both P0 defects failed on the `qariah-main` build too.
5. **Disk is the limiting resource for parallel agents.** APFS clones of `node_modules` (`cp -cR`)
   cost almost nothing; merged agent worktrees and DerivedData must go at once.
6. **An accessibility fix changes what every UI test sees.** After `accessible={false}` on the sheets, the iOS tree
   showed the full player's controls and hid the mini player behind the open sheet. Two flows that were written
   around the old tree failed on the first full iPhone run. Run the whole suite on both platforms after an
   accessibility change.
7. **A physical keyboard needs time.** Keys that the driver typed while the iPhone keyboard moved in were lost
   ("Walrus" became "Wrus"). The simulator did not show this. The driver now waits for the keyboard and types at
   15 keys a second.
