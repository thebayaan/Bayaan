# Sprint 49 — task plan

Plan: `planning/sprint-49-plan.md`. Branch `sprint-49-qariah-follow-along-beta` (beta only, never merges).

The controller does Task 1 itself: the merge resolution needs the GATE 1 context, and a fresh subagent would
have to find it again. Each task still gets the stage-2 review (`feature-dev:code-reviewer`).

### Task 1: Merge `upstream/feat/recitation-follow-along @ 713f6307`

**Story:** S49.1 · **Files:** the 7 conflicts in the plan, plus `package-lock.json` and `ios/Podfile.lock`
**Change:** `git merge --no-ff 713f6307`; resolve as the plan's table says; `npm install` (the lock keeps every
other package; the diff of `package-lock.json` against `qariah-main` must be additive only).
**Acceptance (Tier 0):** `tsc --noEmit` exit 0; Jest of `components/mushaf`, `store`, `services/recitation`.
**Functional acceptance:** `jest` (the upstream `reveal` and `recitedWord` suites) + `boot-gate` at Tier 2.
**Test cases:** MSH-01..10, ROT-01..07, UPG-01..07, EDG-01, EDG-02, FLG-01, FLG-02 — queued for Tier 2.
**Fork-discipline flags:** upstream merge of an unmerged branch (this branch only); the persisted store v20.

- [x] Task 1

### Task 2: Turn on the microphone with Qariah text

**Story:** S49.2 · **Files:** `app.config.ts`, `ios/Qariah/Info.plist`, `android/app/src/main/AndroidManifest.xml`,
`ios/Podfile.lock`
**Change:** add the `react-native-audio-api` plugin (the upstream options); set the Qariah
`NSMicrophoneUsageDescription`; make sure that no `expo-audio` option removes `RECORD_AUDIO`; mirror both into the
committed native files; `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install`.
**Acceptance (Tier 0):** `tsc` 0; `npx expo config --type introspect` shows the string and the permission.
**Functional acceptance:** `adb-device-step` (the mic prompt, RFA-01, RFA-06) at Tier 2; the shipped IPA plist and
the APK permissions are read at Tier 2.
**Test cases:** RFA-01 agent, RFA-06 agent — queued for Tier 2.
**Fork-discipline flags:** divergence from `qariah-main` (the Sprint 32 mic removal) on this branch only.

- [x] Task 2

### Task 3: Branding and text

**Story:** S49.3 · **Files:** the new follow-along screens, if the check finds a brand string
**Change:** run `bash scripts/check-branding.sh`; fix a user-visible "Bayaan" through the existing seams; list the
follow-along strings with no Arabic.
**Acceptance (Tier 0):** the branding check exits 0.
**Functional acceptance:** `jest` (`config/__tests__/branding-invariants.test.ts`).
**Test cases:** FLG-01 agent — queued for Tier 2.
**Fork-discipline flags:** branding string → read from `config/branding` or the `qariah` i18n namespace.

- [x] Task 3
