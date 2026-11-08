# Retro: the Android ANR on return from the background (off-sprint, 2026-11-03 to 2026-11-07)

## Result

A long listen with the full player open froze Android on return. On the Samsung Galaxy A10s after 60 min, the longest frame fell from 5,965 ms to 767–881 ms. PR [#748](https://github.com/omar-zarka/qariah-v2/pull/748) merged on 2026-11-04 (`f3638022f`). The close-out PR adds the review fixes and the lab test. Root cause and data: `planning/android-anr-background-return-rca-2026-11-03.md`. Tracking issue: [#749](https://github.com/omar-zarka/qariah-v2/issues/749).

## What landed

| Item | Where |
|---|---|
| The UI holds the position and the queue in the background | PR #748 (`services/player/store/foregroundPlayerState.ts`) |
| Review fix: the player sheet, the love button, the tablet controls and the timestamp loader read the held queue | Close-out PR |
| Lab test for the stall | `scripts/lab/return-stall.sh`, `scripts/lab/frame-trace.mjs`, catalog case PERF-09 |
| Track-change case | Catalog case PLY-14 |
| Non-blocking splash for every Android device | PostHog flag `nonblocking_splash_v2` (914347), 2026-11-03 (owner) |
| Upstream question to Osman | [thebayaan/Bayaan#506](https://github.com/thebayaan/Bayaan/issues/506) |
| React Native report | Not filed (owner, D2 skip, 2026-11-06) |

## What went wrong in the work

- **The first claim was too strong.** I said that the position tick was the root cause. The A10s showed that it removed only 30% of the stall. The React probe then showed the real cost: a new verse list on each track change, from the Qariah-only `key={currentSurah}`. Measure the fix on the device before you name the cause.
- **Four A10s runs were invalid.** The phone stayed on the lock screen and nothing played. The lab script now dismisses the lock screen, waits until audio plays, and exits 9 with `INVALID` when the state is wrong.
- **Two device touches without the lock.** One was `svc power stayon false` after a failed lock call joined with `;`. Use `&&` after a lock call (the existing standing rule).
- **The exit record of one paused run was lost.** Another session reinstalled the app on the A10s before I read it. Read `dumpsys activity exit-info` at once when a run loses its process.
- **Builds 3942 shipped without two native patches.** The worktree `node_modules` came from an install before #773 and #779 added `patches/` files, and patch-package does not run on a branch move. The full Jest run caught it (the two patch tests). `npm ci` fixed it, and 3943 replaced 3942 on both tracks (TECH_DEBT #401).
- **The iOS boot gate failed once from my own cleanup.** I restored `ios/Podfile.lock` between two builds. Restore it only after the last build.
- **SSH to GitHub had no key.** Fetch and push used HTTPS with the `gh` login.

## Verification

- **Tier 1:** local CI 7/7 on the PR #748 head; tsc and the player Jest suites (512 tests) on the close-out branch.
- **Code review:** a reviewer agent read PR #748: no High. Two Medium findings: four live queue readers (fixed in the close-out PR) and the Android pause that reports `background` under a system dialog (accepted, TECH_DEBT #400). Three Low findings accepted: the rewayah toast fires on return, one storage write on each return, a second `background` event moves the hold.
- **Tier 2 (PR #748 head `41754a5b9`):** Pixel 3 smoke 4/4 (JS-only swap on the native layer of 3791); test iPhone smoke 4/4 (Release build, telemetry off).
- **A10s cases:** PERF-09 playing 881 ms and 767 ms; paused 465 ms. PLY-14 PASS on the emulator.
- **Close-out builds 3.2.4 (3943), both platforms:** Pixel 3 smoke 4/4, QP-05, QP-08; test iPhone smoke 4/4, QP-05 to QP-08. A10s PERF-09 playing 738 ms and paused 367 ms (on 3942: the same JS). Builds and UUIDs: `planning/handoffs/handoff-sprint-51.md`, "ANR close-out".

## Regression suite

Extended: PERF-09 (the return stall, a runnable lab script) and PLY-14 (a track change in the background). No Maestro flow, because each case waits 7 to 60 minutes; the play step is a flow (`scripts/lab/return-stall-play.yaml`). No owner case changed: this work had no owner case.

## Escaped defects

`node scripts/escaped-defects.mjs --since=2026-11-03` lists one: #763 (the iOS 3.2.3 playback hang). Another session fixed it in PR #779; it is not part of this work.

## Privacy impact

None. The change holds UI state on the device. The flag change sends no new data.

## Open debt

- TECH_DEBT #396: a stall of 400–880 ms remains.
- TECH_DEBT #398: the Mushaf screen has no hold and no test.
- TECH_DEBT #400: a system dialog over the app holds the player UI.
- TECH_DEBT #397 (background frames) closed in PR #773 by another session.
