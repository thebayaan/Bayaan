# Retro — low-end Android work (2026-10-26 to 2026-11-07)

Off-sprint work in one session (worktree `samsung-a10s-testing-plan-eed2b4`). The goal: make Qariah usable on low-end Android phones, with the Samsung Galaxy A10s (`SM-A107F`: Android 10, 32-bit only, 1.8 GB RAM) as the reference phone. Close-out PR: see the handoff, `planning/handoffs/handoff-lowend-android-2026-11.md`.

## 1. What landed

| PR | What | Result |
|---|---|---|
| [#702](https://github.com/omar-zarka/qariah-v2/pull/702) (in the close-out PR) | The A10s device plan (`planning/samsung-a10s-device-plan.md`), the A10s performance review, device scripts for several attached devices, `android-archive.sh --lab` (telemetry off) | The scripts lock the right phone when the Pixel 3, the A10s and an emulator are attached. |
| [#703](https://github.com/omar-zarka/qariah-v2/pull/703) (`6b5acc0c`) | The Mushaf data load leaves the splash path (every phone) | A10s cold start to splash hidden: 16.9 s → 10.7 s. |
| [#704](https://github.com/omar-zarka/qariah-v2/pull/704) (`0a697e76`) | Lite mode step 1 (`planning/lite-mode-design.md`), the Mushaf words read on demand, tajweed on demand, the reader restore gate | A10s in Lite mode: cold start 4.73 s, Listen memory 219 MB (320 MB before), UI thread while audio plays 9.5% (79% before). Regression 13/13 on the A10s, the Pixel 3 and the emulator; 16/16 on the test iPhone. |
| [#741](https://github.com/omar-zarka/qariah-v2/pull/741), [#742](https://github.com/omar-zarka/qariah-v2/pull/742) | The Mushaf fallback fonts load once; the player header uses the shared font provider | Fixes #740 (8.8 MB of fonts at every page mount). In internal beta 3813. |
| [#745](https://github.com/omar-zarka/qariah-v2/pull/745) | The iPhone driver types at 6 keys a second | Search flows pass on the test iPhone. |
| [#753](https://github.com/omar-zarka/qariah-v2/pull/753) | The 3.2.4 changelog entry (replaced the placeholder PR #750) | The Release Auditor reads release notes for 3.2.4. |
| [#756](https://github.com/omar-zarka/qariah-v2/pull/756) | PostHog events carry `ram_gb` | Field data can size each RAM group before anyone widens Lite mode beyond 3 GB. |
| [#764](https://github.com/omar-zarka/qariah-v2/pull/764) | TECH_DEBT #399 closed: the 0.75 s cold start lead was a reader restore | No code change. |
| [#773](https://github.com/omar-zarka/qariah-v2/pull/773) (`50da4e0c`) | The worklets frame queue pauses in the background (TECH_DEBT #397, backport of upstream reanimated #10196) | A10s, 60 s in the background: main-thread CPU 406 → 0 ticks (idle), 424 → 31 (playing); 0 background frames on the A10s and the Pixel 3. Bayaan `develop` already has the fix (worklets 0.13.0), so no upstream PR. |

The expert review of 2026-11-05 proposed three more options. Two did not work on the phones (a smaller reader window shows blank pages; a memory release changed nothing), and the telemetry cost is 0.1–0.2 s. The data is in section 7i of the design doc. Only the RAM tag shipped.

## 2. Verification

- **Tier 1** on the close-out branch (`ed851508`): `node scripts/ci-local.mjs --pr`, 7/7 PASS (storage-origin scan, duplicate keys, ESLint, TypeScript, branding, Jest, script tests).
- **Code review** (one `feature-dev:code-reviewer` agent over PR #702's scripts, the #773 patch and the #756 change): one Medium and one Low, both fixed in `ed851508`. The Medium: `android-device-smoke.sh` skipped the device lock when a parent held a lock on another phone. No finding in the worklets patch or the RAM tag. `/security-review`: not run, no branch file touches auth, secrets, signing or an external-state write.
- **Tier 2** (release builds, both platforms): see section 3.

## 3. Tier 2 results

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

**SDK 58 re-run (2026-11-08, after PR #790 merged).** Sprint 52 moved `qariah-main` to Expo SDK 58, and the PR #773 patch went: `react-native-worklets` 0.13.0 has the fix. Build: the JS of `bfd5ccc4d` (telemetry off) in APK 4406 (`971c500d1`, the same native layer), on the Galaxy A10s. SET-08: PASS, 50 of 50 steps. PERF-10: PASS. With nothing playing: 0 frames in 4 s, 9 main-thread ticks in 60 s. With a surah playing: 0 frames, 21 ticks, and the audio still played after 60 s. After the return: 240 frames in 4 s.

## 4. Regression suite (Step 6.5)

- **New:** SET-08 (Lite mode row, chooser, next-launch rule, Lite player card) with the flow `.maestro/flows/regression/settings/lite-mode.yaml` (tag `android-only`); PERF-10 (frames and main-thread CPU in the background, by its steps). Two path rows map the Lite files and the worklets and reanimated patches to these cases.
- **Owner case to agent case:** none could change. The three owner cases that remain need a person: PLY-12 (a human ear), BGA-04 (a physical accessory) and AUTH-05 (a second real account; the owner gives it the weekend of 2026-11-07).
- **Escaped defects** since 2026-10-27 (`scripts/escaped-defects.mjs`): #730 (raw HTML in a copied verse, production 3763) got `components/share/__tests__/rewayahVerseSelection.test.ts` in PR #737. #763 (iOS playback hang, production 3772) got `patches/__tests__/expo-audio-live-offset.test.ts` in PR #779. Neither came from this work.
- **Tests of this work's fixes:** PR #773 has `patches/__tests__/react-native-worklets-background-pause.test.ts` (it fails without the patch). PR #704 has the restore tests (`dkQueryCache.alldbs.test.ts`, `lineFitStore.test.ts`, `readerRestoreGate.test.ts`) and `LiteModeScreens.test.tsx`. The close-out lock fix has no Jest test (a shell script); the manual test is in its commit message.

## 5. Privacy impact

The RAM tag (#756) is a new device characteristic in PostHog events. The Release Auditor found it (owner-queue #778, gate 8 PASS: the policy already names memory under Sentry). The Steward opened PR [#782](https://github.com/omar-zarka/qariah-v2/pull/782) for `planning/legal/`. The qariah.org text still needs a PR in `Qariah/qariah-landingpage`, which the owner merges.

## 5b. Builds and stamps

- **No upload from the close-out** (hard rule #14). Another session published the internal beta 3.2.4 (3942) from `qariah/anr-return-closeout` during this close-out (TestFlight and Play internal, 16:51Z). It carries the JS of this work and its own player fix. Its native layer missed the #773 and #779 patches: that worktree's `node_modules` predated them, and patch-package runs only at install (a correction from that session). It uploaded 3.2.4 (3943) from PR #791 (`f853c740d`) at 18:30Z, built after `npm ci`: 3943 carries all of this work with both patches. An upload of 3951 would have collided with it on both internal tracks. That session was told (cross-session message), and the PERF-09 id stays theirs (this work's case is PERF-10).
- **Stamps (`scripts/stamp-fixed-in.mjs --apply`):** #740 `fixed-in:3813` (PRs #741, #742, in the internal beta of 2026-11-03); #71 and #218 `fixed-in:3942` (PRs #703, #704). Ledger lines in `docs/operations/triage-state.md`. 3942 joins `engagement.buildsToWatch` with the close-out of its own session.
- **Release notes:** the guide https://claude.ai/artifact/9muFj8tHnMNkCYFfc4LFpA asks the owner to sign off the 3.2.4 text before the public beta. After the update from 3.2.3 nothing opens by itself (the update pages stay at 3.2.3), so users read the notes only in Settings › What's New. **Superseded 2026-11-08:** the owner chose 3.2.5 for the next trunk release (App Store 3.2.4 is the iOS hotfix 3774), and PR #802 turned the 3.2.4 entry into the 3.2.5 entry, with iPad first. The background-animations line of this work is in it; the iPhone freeze line went, because the 3.2.5 entry has the same fix (#763). The sign-off belongs to the 3.2.5 text now.

## 6. What went well

- One reference phone found the costs that the Pixel 3 hides. Each change had an A/B on the same build and the same phone, so the three review options that did not work stopped at the lab.
- The frame count (`atrace`, the `Choreographer#doFrame` slices; the first count used `Choreographer#onVsync`, which Android 10 does not have) and the main-thread ticks found the background cost in minutes, and the profile named the library.

## 7. What went wrong, and the rules from it

- **A reader left open confounded the cold-start numbers** (#399). The lab setup ended on the reader, so each cold start restored it, and the splash waits for its page. Rule: start a cold-start measurement from Listen, and record the last screen.
- **The estimates of the expert review were 3–6 times too high** (30–80 MB against 0–12 MB). Rule: measure an option on the phone before you build it into a PR.
- **The first patch-package run took 75,983 lines of build output** (`.cxx`, `build`). Rule: make an Android library patch with `--exclude` for the build folders, and read the patch size before the commit.
- **A `node_modules` from before a patch change builds the old native code with no error.** This close-out met it at the start (the old expo-audio patch stayed applied, and patch-package refused the new one); the other session's 3942 shipped without the #773 and #779 patches. Rule: after a branch move or a merge that changes `patches/`, reverse the old patch and run `npx patch-package` before a native build, and check each changed patch in `node_modules`.
- **A bare `#397` in a PR text links to GitHub issue #397**, an unrelated issue. Rule: write "TECH_DEBT row 397" in GitHub text.
- **The Medium lock defect was in PR #702 for 11 days.** The PR waited for a merge, and nothing reviewed it. Rule: a PR that changes a shared device script gets a code review before it waits.

## 8. Still open (TECH_DEBT)

- #395 — Osman's RFC-023 design changes; the upstream code waits for a public beta with Lite mode (owner's order: `qariah-main`, public beta, upstream).
- #396 — a 400–880 ms stall on the return from the background (Android).
- #398 — background playback with the Mushaf screen open has no hold and no test.
- Lite mode step 1b and step 2 (design doc section 8): thumbnails (an ops-console change), the Arabic review of the 10 Lite strings, the 3-row Listen, plain reciter rows, lazy sheets, Reanimated's synchronous UI props.
- Widen Lite mode to 4 GB phones: waits for `ram_gb` data from a build that carries #756.
- R8 and unused libraries (TECH_DEBT #80); 75 MB of unused assets (an owner decision).
