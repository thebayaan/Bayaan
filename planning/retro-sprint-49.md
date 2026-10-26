# Sprint 49 retro — a beta build of Bayaan's "Follow my recitation"

**Dates:** 2026-10-21 (one day, autonomous run through `qariah-sprint-run`).
**Branch:** `sprint-49-qariah-follow-along-beta` — beta only, it never merges (owner, GATE 1).
**Plan:** `planning/sprint-49-plan.md`. **Tasks:** `planning/sprint-49-tasks.md`. **Handoff:** `planning/handoffs/handoff-sprint-49.md`.

## Result

The sprint produced the TestFlight beta `com.qariah.app.beta` 3.2.2 (3402) with upstream's
`feat/recitation-follow-along @ 713f6307`. Tier 1 and the Tier-2 release gate passed on both platforms.
No Play upload (owner, GATE 1). The branch is pushed and stays open; the records reach `qariah-main` in a
docs-only PR.

## What landed (on the branch)

| Commit | What |
|---|---|
| `99e1a10f` | Kickoff: plan and manifest row. |
| `cf685250` | Merge of `713f6307`. 7 conflicts: `app.config.js` and `ios/Bayaan/Info.plist` (Qariah deletions kept), `store/mushafSettingsStore.ts` (Qariah's `guardedJSONStorage` + upstream `version: 20`), `app/mushaf.tsx` and one test (both sides), `package-lock.json` (Qariah's lock + upstream's 4 entries, additive), `ios/Podfile.lock` (made again). The Qariah-only test `MushafScreenLinkPage.test.tsx` got upstream's recitation mocks. |
| `72e9762c` | The microphone on this branch: the Qariah mic string, `recordAudioAndroid: true`, the `react-native-audio-api` plugin with upstream's options; the committed `Info.plist` and manifest mirror them. |
| `98744444` | The mic-denied message reads the app name from `branding` (upstream had "Bayaan"). |
| `075c3d4b` | Maestro flow `.maestro/flows/regression/mushaf/recitation-mic.yaml` (RFA-01). |

## Verification

**Tier 1 (at `98744444`):** `tsc --noEmit` exit 0 with `NODE_OPTIONS=--max-old-space-size=8192` (the default heap
ran out, TECH_DEBT #335); Jest 402 suites, 4,670 tests pass (`BAYAAN_OVERLAY_DB_DIR=bundled`); branding check
pass; URL-leak check pass; Prettier clean on the changed files; ESLint 259 errors in the tree, none in a
follow-along or merged file (advisory).

**Code review:** `feature-dev:code-reviewer` over the merge and the Qariah commits: no High, no Medium. Four Low
notes: the iOS audio session after a mic failure (#334, upstream), English-only strings (#331), no checksum on
the model download (#333), and the iOS 26 "Recite" label in the new flow (fixed in `075c3d4b`).

**`/security-review`:** no findings. Checked: only a user tap starts the mic; the mic stops when the app leaves
the foreground and when the Mushaf closes; no background mode, no foreground service; the PCM goes only to the
local engine; the new analytics events carry no audio, transcript or identity and use the existing consent
gate; `app/recitation-spike.tsx` and the DevMenu item are dev-only in a release build; the download URLs are
fixed HTTPS; the patches pin versions. Hardening note: a SHA-256 pin (#333).

**Tier 2 (release builds):**

| Platform | Build | Result |
|---|---|---|
| Android, Pixel 3 (Android 12) | release APK 3.2.2 (3401) from `98744444`, QF prelive | **PASS.** Upgrade over 3356 launched past splash (Arabic UI, data kept); smoke 4/4; regression 13/13, the new `recitation-mic` flow included; no `FATAL EXCEPTION`. |
| iOS, test iPhone 15 Pro (iOS 27.0) | Release `com.qariah.app` 3.2.2 (3401), telemetry off | **PASS.** Upgrade over the agent build 3356 launched past splash to Listen, data kept; process alive at 20 s; 0 crash logs; `NSMicrophoneUsageDescription` is the Qariah string; URL schemes `qariah` and `exp+qariah` only. |
| iOS, simulator iPhone 17 Pro (iOS 26.5) | Release sim build 3401 | smoke 3/4, regression 9/12. The 4 failures (`01-tabs`, `notification-card`, `newly-added`, `browse-all`) are `KNOWN`: the same build passes all 4 on iOS 18.2 (TECH_DEBT #337). |
| iOS, simulator iPhone 16 Pro (iOS 18.2) | same sim build | the 4 flows above 4/4 PASS; RFA-01 up to the intro sheet PASS. |

BrowserStack: not run (no minutes). The publish archive (3402) is one test-only commit (`075c3d4b`) above the
tested code (`98744444`).

**Case results:**

| Case | Platform | Result |
|---|---|---|
| RFA-01 (mic → intro sheet → OS prompt → 75 MB download → listening) | Android | PASS (by hand on the upgrade, and by the flow on a fresh install: 1 min 13 s) |
| RFA-01 (to the intro sheet) | iOS 18.2 sim | PASS (the live mic not started: a simulator mic can ask the Mac for permission) |
| RFA-02 (play a recitation to the mic) | Android | NOT RUN — the Mac's sound output is muted; the agent does not change it. Owner case. |
| RFA-03 (playback after the mic) | Android | PASS (`PlaybackState state=3`, a `USAGE_MEDIA` AudioTrack started) |
| RFA-04 (Warsh hides the mic) | Android | PASS |
| RFA-06 (mic denied) | Android | PASS ("Microphone is off … for Qariah in Settings", no crash) |
| MSH-01 | Android | PASS (20 page turns in PERF-05) |
| MSH-02 | Android | PASS (every mode shows text, the page stays at 4, the mic shows in each bar) |
| MSH-04 | Android | PASS in part (Warsh text with the tinted differences; the return to Hafs not checked) |
| UPG-01, UPG-04 | Android, iOS device | PASS (over 3356: Continue Listening, the mini player and the Mushaf settings kept) |
| UPG-02 | Android | PASS in part (Mushaf settings kept; no bookmark or note in the old data to check) |
| UPG-06 | Android, iOS | PASS (fresh install: welcome and intro card, smoke `00-launch`) |
| PERF-01 | Android | PASS — median cold start 4,094 ms (3369) → 4,127 ms (3401), +0.8%; content between 2 s and 4 s on both |
| PERF-04 | Android | NOT RUN — the harness scrolled the fresh-install welcome screen (0 frames on both builds) |
| PERF-05 | Android | PASS — janky 5.99% → 5.80%, p90 22 ms on both (20 page turns) |
| PERF-07 | Android | PASS — reader PSS 671 MB → 689 MB (+2.7%; launch PSS 458 → 478 MB, +4.3%) |
| PERF-08 | Android | RECORDED — APK 243.1 MB → 294.2 MB (+51 MB, 2 ABIs); arm64 native libraries +28.9 MB (`libonnxruntime.so` 25.8 MB); plus the 75 MB model on first use |
| STB-06 | Android | PASS (3 launches after `am crash` reach MainActivity) |
| STB-07 | Android | PASS (10 cold starts with BACK or VOLUME on the splash: 0 ANR, 0 crash) |
| FLG-01 | both | PASS (the merge adds no upstream surface except follow-along; the dev screen and DevMenu item are dev-only) |
| FLG-02 | Android | NOT RUN — production (vc2027) is a different code line; the visible change from 3369 is the intended mic and model row |
| EDG-01 (P0), EDG-02 | Android emulator | NOT RUN — the host disk had 14 GB free; the storage guard (`guardedJSONStorage`) is unchanged |
| ROT-01, ROT-04 (P0) | iOS | NOT RUN — no 60 fps recorder on the device; the merge does not touch the rotation stage. Owner cases. |

## What went well

- The trial `git merge-tree --write-tree` at kickoff named the exact 7 conflicts, so GATE 1 could state them.
- A comparison against beta 3369 (same code without the feature) measured the feature's own cost: cold start
  +0.8%, page-turn jank −0.2 points, reader memory +2.7%.
- Adding the 4 lock entries by hand kept `package-lock.json` additive, with the exact upstream versions that the
  two patches need.

## What did not go well

- The disk. It went from 27 GB to 5.5 GB free during the run (three other sessions were active). Deleting each
  build's DerivedData right after the install kept the run going.
- The iOS 26.5 simulator failed 4 flows that pass on iOS 18.2. Without the 18.2 rerun, they read as regressions.
- RFA-02 could not run: the Mac's output was muted.

## Regression suite (Step 6.5)

Added `.maestro/flows/regression/mushaf/recitation-mic.yaml` (RFA-01) on this branch only: the feature never
merges, so no catalog case goes to `qariah-main`. No owner case became an agent case: the follow-along cases need
a voice at the mic, and the agent cannot drive the physical iPhone yet (TECH_DEBT #299).

## New debt

TECH_DEBT #331–#337 (`TECH_DEBT.md` → "Sprint 49 additions").

## Notes for the upstream branch owner (the owner passes them on)

1. The mic-denied message says "Bayaan" as a literal (`RecitationTrackingService.ts`); a branding value lets a fork
   change it without an edit. Qariah's fix: `branding.appName` (`98744444`).
2. The follow-along strings are English literals; i18n keys would let Arabic and the forks translate them (#331).
3. Pin a SHA-256 for the model and the corpus, and mirror them with the NPL-1.2 file (#333).
4. Restore the iOS `playback` session in a `finally` after a mic failure (#334).
