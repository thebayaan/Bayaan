# Handoff — low-end Android work (closed 2026-11-07)

**Headline.** Lite mode step 1, the Mushaf load off the splash path and the background frame fix are on `qariah-main`; the close-out PR adds the A10s device plan (PR #702), a device-lock fix, two catalog cases and the records. Retro: `planning/retro-lowend-android-2026-11.md`. Design and measurements: `planning/lite-mode-design.md`.

## What landed

| PR | Merge commit | What |
|---|---|---|
| #703 | `6b5acc0c` | The Mushaf data load leaves the splash path (every phone). |
| #704 | `0a697e76` | Lite mode step 1 (Android, automatic below 3 GB of RAM or with no 64-bit ABI; Settings → Lite mode). |
| #741, #742 | `7e06e97a`, `ed529f4d` | The Mushaf fallback fonts load once (#740). |
| #745 | `168433b1` | The iPhone driver types at 6 keys a second. |
| #753 | `ef603e32` | The 3.2.4 changelog entry. |
| #756 | `56947078` | PostHog events carry `ram_gb`. |
| #764 | `222545cd` | TECH_DEBT #399 closed (a reader restore, not a defect). |
| #773 | `50da4e0c` | The worklets frame queue pauses in the background (TECH_DEBT #397). |
| [#790](https://github.com/omar-zarka/qariah-v2/pull/790) | (this PR) | PR #702 (A10s plan, multi-device scripts, `android-archive.sh --lab`), the lock fix from its review, SET-08 and PERF-10 with `regression/settings/lite-mode.yaml`, one changelog line (now in the 3.2.5 entry), the records. |

## What did not land

- **Upstream RFC-023 code** (thebayaan/Bayaan #487–#491, #493): held by the owner's order (`qariah-main`, then a public beta with Lite mode, then upstream). Osman's design changes are TECH_DEBT #395. The local fix branches are not pushed (`bayaan-rfc023*` worktrees).
- **No upstream PR for #773:** Bayaan `develop` has react-native-worklets 0.13.0, which has the fix. Remove `patches/react-native-worklets+0.10.1.patch` at the next absorption that takes worklets 0.13.0 or later.
- **The qariah.org privacy text for `ram_gb`:** PR #782 (the Steward) changes `planning/legal/`; the site PR in `Qariah/qariah-landingpage` is owed, and the owner merges it.

## Deferred (pickup list)

1. **Public beta with Lite mode** (the Release Auditor and the Promoter). Then the RFC-023 upstream code, with Osman's changes (TECH_DEBT #395), on phone runs of its own.
2. **TECH_DEBT #396** — a 400–880 ms stall on the return from the background (Android).
3. **TECH_DEBT #398** — background playback with the Mushaf screen open has no hold and no test.
4. **Lite step 1b:** reciter photo thumbnails (an ops-console change, owner-run), the Arabic review of the 10 Lite strings (`planning/pass-c/arabic-review/ui-strings.csv`, rows 377–386), and a Maestro skip of `mushaf-session-restore` in Lite mode.
5. **Lite step 2** (one sprint, design doc section 8): a 3-row Listen, plain reciter rows, a virtualized surah list, lazy sheets, Reanimated's synchronous UI props (own test pass), and a release of the player's foreground service after a long pause.
6. **Widen Lite mode to 4 GB phones:** read `ram_gb` from a build with #756 first (PostHog, per RAM group: `splash-hide-timeout`, ANR, jank).
7. **APK size:** R8 (TECH_DEBT #80) and 75 MB of unused assets (an owner decision).

## New standing rules

Folded into CLAUDE.md ("Android build, devices & emulators", "Fork discipline", "Verification & testing"): three attached devices and the lock set; `android-archive.sh --lab`; read `upstream/develop` before a library backport and `--exclude` the build folders; "TECH_DEBT row N" in GitHub text; start a cold-start measurement from Listen; measure an option on the phone before a PR; frames and ticks for a background cost.

## Boot-gate result

Builds: the lab APK 3.2.4 (3948) from `ed851508` (telemetry off; Pixel 3 and A10s), the store APK 3.2.4 (3951) from `74828c95` (Pixel 3, which `lab-exclusion.mjs` drops), and a Release app 3.2.4 (3948) as `com.qariah.app` with telemetry off (test iPhone). The app code is the same in all three; 3951 adds two lines to `data/changelog.json`. Production 3.2.3 (3763) is the PERF baseline.

| Device | Cases | Result |
|---|---|---|
| Pixel 3 (Android 12) | Smoke | 4/4 PASS |
| Pixel 3 | Regression (Android) | 13/13 PASS, plus SET-08 (`lite-mode.yaml`) PASS after two flow fixes (the placeholder text, a short surah) |
| Pixel 3 | QP-05, QP-08 | PASS: state 3 while playing; after "Clear cache" no media session and no media notification; the next play PASS |
| Pixel 3 | PERF-10 | PASS: idle 0 frames, 0 main-thread ticks in 60 s; playing 0 frames, 37 ticks, audio on; 243 frames in 4 s after the return |
| Pixel 3 | PERF-01, PERF-02, PERF-04, PERF-07 | PASS against 3763: cold `TotalTime` median 266 against 265 ms; warm 46–58 against 40–59 ms; Listen jank 2.52% against 2.55%, p90 26 against 25 ms; Mushaf page 50 PSS 390 against 506 MB |
| Pixel 3 | STB-03, STB-05, STB-06, STB-07 | PASS: player 20 times and tabs 30 times with no freeze; 80 page swipes, PSS 512 → 477 MB; 3 of 3 launches after `am crash`; 10 cold starts with Back and Volume on the splash, 0 ANR |
| Pixel 3 | BGA-01, BGA-02 | PASS: playing at each 10 s check over 2 min on home and 5 min locked; media-key pause → 2, play → 3 |
| Galaxy A10s (Android 10, 1.8 GB) | Smoke | 4/4 PASS |
| Galaxy A10s | QP-05, QP-08 | PASS (as on the Pixel 3) |
| Galaxy A10s | PERF-10 | PASS: idle 0 frames, 0 ticks; playing 0 frames, 31 ticks, audio on; the screen moves after the return |
| Galaxy A10s | Regression, BGA-01 | PASS: regression 14/14, SET-08 included (Lite mode is automatic on this phone); BGA-01 playing at each 10 s check over 2 min on home and 5 min locked |
| Test iPhone (iOS 27) | Smoke, regression (iOS), QP-05 to QP-08 | 22/22 PASS (smoke 4/4, regression 15/15, `play-pause` for QP-05, QP-06, QP-07, QP-08) |

Not run: PERF-03 (needs the store account); PERF-05 and PERF-08 (catalog: not yet run); the PERF-01 time to content (only `TotalTime`); the 10-minute part of PERF-07; the fast row taps and the verse-sheet part of STB-03; the media card text of BGA-02.

## Owner test cases

Owner test cases for 3.2.4 (this close-out): none. The changes map to agent cases only, and the agents ran them (above). One owner decision: R1, the 3.2.4 release-notes sign-off, in the guide https://claude.ai/artifact/9muFj8tHnMNkCYFfc4LFpA (screenshots from the test iPhone and the Pixel 3, the TestFlight text and the store text). The public beta and the store release of 3.2.4 wait for "Approve". **Superseded 2026-11-08:** the owner chose 3.2.5 for the next trunk release (App Store 3.2.4 is the iOS hotfix 3774), and PR #802 turned the 3.2.4 entry into the 3.2.5 entry, with iPad first. The background-animations line of this work is in it; the iPhone freeze line went, because the 3.2.5 entry has the same fix (#763). The sign-off belongs to the 3.2.5 text now. Run on the RC: the standing list, AUTH-05, BGA-04 and PLY-12 (`regression-test-plan.md`).

## Builds

No upload from the close-out (hard rule #14): the internal beta 3.2.4 (3942) from `qariah/anr-return-closeout` (commit `f0b0d1d7`, another session) carries the JS of this work, but not the native #773 and #779 patches (a stale `node_modules`). That session uploaded the internal beta 3.2.4 (3943) of `qariah/anr-return-closeout` (`f853c740d`, PR #791; Play internal Edit `02308267088768170674`, TestFlight `com.qariah.app.beta` Delivery UUID `0704a6c8-8cac-40aa-867d-4fea9f0f537c`) with both patches; it carries all of this work. An upload of 3951 would have collided with it on TestFlight internal and on the Play internal track. Local builds, not uploaded: `~/qariah-releases/qariah-3.2.4-3948-ed8515080-lab.apk` (telemetry off), `~/qariah-releases/qariah-3.2.4-3951-74828c958.apk` (store signing, QF prelive; the AAB was deleted for disk), and the iOS Release test app in `~/claude/.scratch/lowend-close/dd/` (telemetry off). Evidence: `~/claude/.scratch/lowend-close/`.
