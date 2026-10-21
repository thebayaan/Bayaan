# Sprint 49 — a beta build of Bayaan's "Follow my recitation"

**Goal:** one internal TestFlight build (`com.qariah.app.beta`) that carries Bayaan's
`feat/recitation-follow-along` branch, so that the owner can try the feature.

- **Kickoff:** 2026-10-21, autonomous run (`qariah-sprint-run`). GATE 1 approved 2026-10-21.
- **Status:** COMPLETE 2026-10-21. S49.1–S49.6 done; TestFlight `com.qariah.app.beta` 3.2.2 (3402). Results: `planning/retro-sprint-49.md`.
- **Branch:** `sprint-49-qariah-follow-along-beta`, cut from `qariah-main @ 58993c58`.
- **Worktree:** `.claude/worktrees/qariah-bayaan-recitation-beta-6ac7c8` (the session worktree).
- **Upstream input:** `upstream/feat/recitation-follow-along @ 713f6307` (2026-10-17, 27 commits, no upstream PR).
  Its merge base with `upstream/develop` is `2f6fb158`. `qariah-main` already holds all of `upstream/develop`
  (`5a813e23`), so the merge adds only the 27 branch commits.

## Owner decisions at GATE 1 (2026-10-21)

1. **The branch is beta-only and never merges** into `qariah-main` (the `qariah/one-player-alpha` pattern).
   `qariah-main` gets no microphone permission, no ONNX binary and no unmerged upstream code. Only the
   sprint records (this plan, the retro, the handoff, the manifest row, the TECH_DEBT rows) reach
   `qariah-main`, in a docs-only PR.
2. **Publish to TestFlight only.** Android passes the release boot gate (hard-rule #5), but the build does not
   go to Play. The release APK goes to `~/qariah-releases/` for a sideload. Play internal keeps 3369, so the
   Sprint 48 promotion is not touched.
3. **Sprint 48 carryover is out of scope.** A fix on a branch that never merges would be lost.

## Baseline boot gate

Reused, not run again. The Sprint 48 follow-up release builds at `e42e6d1b` passed smoke 4/4 on the Android
emulator and on the iOS 18.2 simulator (`planning/handoffs/handoff-sprint-48.md`, "Follow-up 2026-10-20").
`git diff --stat e42e6d1b 58993c58` shows three docs files only, so the baseline code is identical.

## Collision check (Step 0.5)

No sprint is `Active` or `Closing`. External writes of this sprint: one TestFlight upload to
`com.qariah.app.beta`. The Sprint 48 promotion writes `com.qariah.app` (a different app record). No R2, no Play,
no upstream PR, no PostHog flag.

**Reserved counters:** TECH_DEBT #331–#340 (beta-branch rows; they are recorded on `qariah-main`).
No DIVERGENCE_LEDGER row on `qariah-main` (the divergence lives on this branch only; this branch records it
in its own ledger entry). No `DATA_VERSION` bump. `VERSION_CODE_OFFSET` stays 359.

**Build-number note:** this branch has about 28 more commits than `qariah-main`, so its build number derives
about 28 higher. A later `qariah-main` beta of 3.2.2 on `com.qariah.app.beta` must derive above this build
(App Store Connect wants a higher build for the same version). The 3.3.0 version bump removes the problem.

## Stories

### S49.1 — Merge the follow-along branch

A trial `git merge-tree --write-tree` gives 7 conflicts:

| File | Resolution |
|---|---|
| `app.config.js` (modify/delete) | Keep the Qariah deletion. Port the changes into `app.config.ts` (S49.2). |
| `ios/Bayaan/Info.plist` (modify/delete) | Keep the Qariah deletion. Port the change into `ios/Qariah/Info.plist` (S49.2). |
| `store/mushafSettingsStore.ts` | Keep `guardedJSONStorage('mushaf-settings')` (PR #331). Take upstream `version: 20` and its migrate step. |
| `app/mushaf.tsx` | Keep both import sets. |
| `components/mushaf/__tests__/MushafScreenLoadError.test.tsx` | Keep the Qariah `expo-router` mock (`useRoute`, #281) and add the upstream recitation mocks. |
| `package-lock.json` | Take `qariah-main`, then add the 3 new packages with a lockfile-exact install. |
| `ios/Podfile.lock` | Make it again with `pod install`. |

**Acceptance:** a merge commit with both parents; `tsc --noEmit` exit 0; full Jest green
(`BAYAAN_OVERLAY_DB_DIR=bundled`); `git show --remerge-diff --stat` lists only the files above.

### S49.2 — The microphone, on this branch only

Since Sprint 32, Qariah removes the microphone permission (`expo-audio` `microphonePermission: false`,
`recordAudioAndroid: false`). The feature needs it.

- iOS `NSMicrophoneUsageDescription`: "Qariah uses the microphone to follow along as you recite. Audio stays on
  your device." In `app.config.ts` and the committed `ios/Qariah/Info.plist`.
- Android `RECORD_AUDIO`: from the `react-native-audio-api` plugin (`androidPermissions`), in `app.config.ts` and
  the committed `android/app/src/main/AndroidManifest.xml`. No `expo-audio` option may remove it again.
- The FFmpeg-off flags (`ios/Podfile` `DISABLE_AUDIOAPI_FFMPEG`, `android/gradle.properties`
  `disableAudioapiFFmpeg`) and the Metro resolver for `@tilawa/core` (`metro.config.js`).
- Native trees: `expo prebuild --no-clean` only where a plugin output must reach the committed files.

**Acceptance:** the release IPA `Info.plist` has the Qariah microphone string and only the `qariah` and
`exp+qariah` URL schemes; the release APK manifest (`aapt dump permissions`) has `RECORD_AUDIO`; the mic
prompt shows on the first tap of the mic button on both platforms.

### S49.3 — Branding and text

- `bash scripts/check-branding.sh` passes (no user-visible "Bayaan" in the new screens and the native files).
- A follow-along string with no Arabic text: record it in TECH_DEBT, do not translate it (beta only).

### S49.4 — Verification

Tier 1 (tsc, full Jest, branding, URL leaks, portable paths), `/code-review` (high) on the merge and the
Qariah changes, `/security-review` (the microphone and the model download), then the Tier-2 release gate on
both platforms (Pixel 3 and the test iPhone 15 Pro; the iPhone 16 Pro simulator as the iOS fallback).

### S49.5 — Publish

`scripts/ios-archive.sh --upload` from the sprint worktree (auto-resolves to `com.qariah.app.beta`), QF
prelive. No Play upload.

### S49.6 — Close

Retro, handoff, the TECH_DEBT rows and the `ACTIVE_SPRINTS.md` row reach `qariah-main` in a docs-only PR. The
sprint branch is pushed to `origin` and stays open; it never merges.

## Divergences (this branch only)

- The microphone permission (Qariah removes it on `qariah-main`).
- The 3 native dependencies of the feature: `onnxruntime-react-native`, `react-native-audio-api`, `@tilawa/core`.
- The model download (about 75 MB) from `github.com/yazinsai/tilawa` releases on first use (NPL-1.2).

## Upstream PRs

None. Findings for the branch owner go in the handoff as notes for the owner to pass on.

## Test cases

Changed paths and their areas (`regression-test-plan.md` → path table):

- `components/mushaf/`, `app/mushaf.tsx`, `hooks/useMushafAutoPageTurn.ts` → **MSH, ROT**:
  MSH-01 both, MSH-02 both, MSH-03 agent, MSH-04 both, MSH-05 owner, MSH-07 agent, MSH-08 owner, MSH-09 agent,
  MSH-10 agent; ROT-01 both, ROT-02 agent, ROT-03 both, ROT-04 both, ROT-05 both, ROT-06 agent, ROT-07 both.
- `services/audio/AudioCoordinator.ts` (the audio session after a recording) → PLY-01 both, PLY-07 both,
  BGA-01 owner.

Risk triggers (`verification-tiers.md` → "When to run the full regression"):

1. **New or changed native module** (`package.json` native deps, `ios/Podfile`, `android/gradle.properties`, an
   Expo config plugin) → **STB, PERF**: STB-03 both, STB-05 agent, STB-06 agent, STB-07 both, STB-01/02/08 owner
   (Stage 3); PERF-01 agent, PERF-02 agent, PERF-03 owner, PERF-04 agent, PERF-05 both, PERF-07 agent,
   PERF-08 both (record the install size: the ONNX runtime adds to it).
2. **Persisted-data migration** (`mushaf-settings` v19 → v20) → **UPG, EDG-01, EDG-02**: UPG-01 both,
   UPG-02 both, UPG-03 both, UPG-04 both, UPG-05 owner, UPG-06 both, UPG-07 agent; EDG-01 agent, EDG-02 agent.
   iOS upgrade path: over beta 3369 on `com.qariah.app.beta` (the beta app cannot upgrade a production install).
3. **Upstream merge** (not `upstream/develop`, but the same risk) → the areas of the hand-resolved files
   (MSH) plus **FLG**: FLG-01 agent, FLG-02 agent (Android) / owner (iOS).

New cases for this feature (not in the catalog; this sprint only):

- **RFA-01 (agent, both):** Mushaf → Hafs → the mic button shows in the bottom bar. Tap it. The OS mic prompt
  shows the Qariah string. Allow. The model downloads (about 75 MB) and the status changes to listening (red
  live mic).
- **RFA-02 (agent, Android best effort):** with RFA-01 on page 1, play an Al-Fatihah recitation from the Mac
  speaker near the Pixel. The ayah and word highlight move with the audio.
- **RFA-03 (agent, both):** stop the mic, then play a surah from Listen. The audio plays at normal volume through
  the speaker (the audio session goes back to playback, upstream `685daac3`).
- **RFA-04 (agent, both):** switch to Warsh. The mic button is not offered, or it says Hafs only.
- **RFA-05 (owner, both):** recite a page yourself in each view (Mushaf horizontal, Mushaf vertical, list) and
  with "hide the page". The highlight follows; the hidden words show as you recite; the page turns.
- **RFA-06 (agent, both):** deny the mic prompt. The app shows a clear state and does not crash; nothing else in
  the Mushaf changes.
