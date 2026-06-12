# Sprint 33 — Stability landing + background-audio fix + RFC responses + bug triage

**Kicked off:** 2026-06-11 · **Branch:** `sprint-33-qariah-stability-and-bg-audio` · **Base:** `qariah-main @ f52f66c` (after S33.1 merges) · **Worktree:** `~/claude/qariah-v2-sprint-33`

## Goal
Land the diagnostics/stability fixes to `qariah-main`, publish a telemetry-bearing **baseline** public beta, ship the root-caused background-audio-kill fix, answer the three pending Osman RFC reviews, and fix/triage the open user-reported bugs.

## Context
- Background-audio kill ROOT-CAUSED + reproduced on the A35 this session — see `planning/background-audio-kill-diagnosis-2026-06-10.md`. Samsung battery-restriction demotes the media FGS `oom_score_adj` 50→700 → OS stops `AudioControlsService` "due to app idle". Unrestricted survives; only battery-restricted apps die. The Sprint-24 POST_NOTIFICATIONS fix handles the screen-off/notification path but NOT this one.
- 4 stability PRs + 1 triage-guard PR were CI-green/CLEAN and are merged as S33.1.

## Stories

### S33.1 — Land the 5 CI-green PRs (DONE at kickoff)
Squash-merged to `qariah-main`: #102 (boot-splash gates → `711c081`), #103 (reciter-skeleton render gate → `1c01970`), #106 (orientation guards → `ee98635`), #107 (playback/deeplink telemetry → `f52f66c`), #136 (App Store v1-review guard → `990ba48`). Likely closes #122 (boot-not-completed). **Baseline public beta** published off `f52f66c` both platforms (user-directed: a telemetry build in the wild to compare the S33.2 audio-fix build against).

### S33.2 — Background-audio kill fix (TECH_DEBT task #9)
**Acceptance:**
- (a) Declare `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (Android) + an in-app prompt that detects the restricted standby bucket / non-exempt battery state and guides the user to set the app "Unrestricted". Must be dismissible, one-shot (don't nag), and Android-only.
- (b) Close the telemetry gap: `ExpoAudioProvider` currently treats the service-idle stop (process survives, `status.playing → false`) as a graceful `clearPlaybackActive()` ([ExpoAudioProvider.tsx](services/audio/ExpoAudioProvider.tsx) ~L360). Add involuntary-background-stop detection → report `playback-stopped-in-background` (Sentry + PostHog) when playback stops while `AppState !== 'active'` with no user-initiated pause. Report-only, no behavior change.
- Device-verify on the A35 (restricted bucket repro from the diagnosis doc): the prompt appears; the new telemetry fires on the service-idle kill.

### S33.3 — Upstream RFC review responses
Revise + reply to Osman's 2026-06-10 reviews:
- **#291** RFC-017 (server-driven config envelope) — 3 issues incl. envelope-spec vs shipped RFC-016 contradiction.
- **#299** RFC-018 (community-reflections provider seam) — rename `chapterId`/`verseNumber` → `surahNumber`/`ayahNumber` to match the codebase.
- **#302** RFC-019 (bundled timestamp provider seam) — `hasSource` surah-1 presence probe breaks partial-coverage reciters (28/268 rewayat lack surah 1).
- **#292** — re-request review (fix already pushed in `a8c1b4c`).

### S33.4 — Fix #138 (Settings broken links + adhkar route leak)
"Feature requests" + "Help & support" → 404; the adhkar/morning-recitations screen is reachable then unfindable (a flagged-off route leaking). Investigate the link targets + the route exposure; fix.

### S33.5 — Crash triage
- **#143** Play crash libc `SIGABRT` — 1 user, versionCode 1255, ZTE Z2472, API 35.
- **#125** Play crash `java.util.HashMap$Values.iterator` OOM.
Root-cause via Sentry/Play vitals; fix if cheap, else classify + document.

### S33.6 — Feedback triage + deferrals
- **#119 / #123** TestFlight feedback — review + act/close.
- **#120** Spanish UI — **DEFER + DOCUMENT** (user decision): full app i18n effort, no existing localization framework; record as a future track.

### S33.7 — Boot-gate + comparison beta
Release boot-gate both platforms; publish the S33.2 build as the comparison beta. Compare boot-not-completed / playback-stopped telemetry against the S33.1 baseline.

## Divergences (ledger rows)
- Battery-opt exemption: new Android `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` permission + prompt UX (Qariah-side; consider upstream RFC for an audio-app battery-exemption seam).
- `playback-stopped-in-background` telemetry (extends the report-only diagnostics surface).

## Upstream PRs
- RFC-017/018/019 doc revisions (#291/#299/#302) + #292 re-review.
- Possible new RFC: battery-optimization-exemption prompt seam for audio forks.

## Boot-gate plan
Both platforms, **release** build for S33.2 (the battery prompt + telemetry need on-device verification on the A35 against the restricted-bucket repro). iOS sim + Android A35.

## Collision check (hard-rule #14)
ACTIVE_SPRINTS shows zero Active/Closing sprints. Branch off `qariah-main`. External-state writes this sprint: TestFlight + Play beta uploads (baseline + comparison); no R2 catalog mutation; no DATA_VERSION bump. Upstream PR queue: revisions to existing #291/#299/#302/#292 (no new file overlap).
</content>
