# Handoff — Sprint 33 (Stability landing + background-audio kill fix + RFC responses + triage)

**Closed 2026-06-11.** PR [omar-zarka/qariah-v2#155](https://github.com/omar-zarka/qariah-v2/pull/155) squash-merged to `qariah-main` at `aec8b02`. Branch `sprint-33-qariah-stability-and-bg-audio` (deleted on merge). Worktree `~/claude/qariah-v2-sprint-33` (prune at next kickoff).

## Headline
The **OEM background-audio kill** (the tester's symptom) is fixed and **device-verified on the A35**: a one-time "set Battery to Unrestricted" prompt + `playback-stopped-in-background` telemetry. Plus the 5 stability PRs landed, a **baseline** + **comparison** public beta shipped to soak-compare the fix, all three Osman RFC reviews answered, and the open user-bug/crash queue triaged.

## What landed
- **S33.1** — merged #102 (boot gates) / #103 (reciter skeleton) / #106 (orientation guards) / #107 (playback+deeplink telemetry) / #136 (App Store v1-review triage guard) to `qariah-main`. **Baseline public beta `3.1.8 (1300)`** both platforms (the telemetry-bearing comparison baseline).
- **S33.2** — background-audio kill fix. The existing `playback-killed-in-background` sentinel (process-death variant) now also trips a one-time, dismissible **battery-unrestrict Alert** (`Linking.openSettings`, reactive store, no nag). New `playback-stopped-in-background` telemetry for the foreground silent-death variant. **Device-verified on the A35** (release 1303): process kill → 2 Sentry `playback-killed` events → prompt displayed. New files: `store/backgroundPlaybackStore.ts`, `hooks/useBackgroundPlaybackPrompt.ts`. Diagnosis: `planning/background-audio-kill-diagnosis-2026-06-10.md`.
- **S33.3** — Osman RFC reviews addressed + replied: Bayaan [#291](https://github.com/thebayaan/Bayaan/pull/291) (RFC-017 envelope/table/validation), [#299](https://github.com/thebayaan/Bayaan/pull/299) (RFC-018 surahNumber/ayahNumber rename), [#302](https://github.com/thebayaan/Bayaan/pull/302) (RFC-019 coverage signal + shape-validate); [#292](https://github.com/thebayaan/Bayaan/pull/292) re-review nudged.
- **S33.4** — #138 closed: mailto rows (no 404) + adhkar gating both already fixed on baseline (report was build 992).
- **S33.5/6** — #143/#125/#150–#154 classified `monitoring` (diffuse low-RAM OOM on vc1255, none point-fixable). #149 closed as a measurement artifact (per-page-turn ratio + 40% fresh-install wave; `deferMushafPreload` exonerated). #120 Spanish UI deferred+documented (future i18n track). #119/#123 flagged for a visual-review pass.

## Comparison betas (soak)
- **Baseline `3.1.8 (1300)`** off `qariah-main @ f52f66c` (pre-S33.2): iOS UUID `fc50833b-2c5f-4713-9bb5-2058610fcb3f` (TestFlight Public Link); Android Play beta Edit `04012956557826872128`.
- **Comparison `3.1.8 (1301)`** off `qariah-main @ aec8b02` (with S33.2): iOS UUID `fd763897-13e7-4dd5-8c8c-840b39b02a00`; Android Play beta (versionCode 1301).
- **Soak plan:** a few days. Compare `playback-killed-in-background` / `playback-stopped-in-background` event rates + the battery-prompt impact across 1300 vs 1301. The v2-symptom cohort was un-measurable before this build (the instrument is new) — the soak sizes it.

## Cross-channel symptom investigation (for the morning record)
No other user — v1 or v2 — clearly reports the tester's "audio stops in background" symptom. Sentry/PostHog `playback-killed` (v2-only) shows only the A35 test device; App Store reviews (all v1) are positive about background playback; Play reviews' one symptom-ish hit is a v1 "app stopped working". The tester's own A55 isn't in the kill telemetry — because his path is the service-idle variant the instrument only now catches. **Absence ≠ rarity; the soak is the real measurement.**

## Deferred / next
- **Soak verdict** on 1300 vs 1301 — promote 1301 → prod if the fix holds + no regressions.
- **#149 dashboard fix** (PostHog metric redefinition — per-user funnel + maturity window). Optional once-per-session `mushaf_tab_opened` event for a clean Mushaf-reach KPI.
- **#119/#123** visual-review pass.
- Standing upstream queue: absorb #291/#299/#302 on merge; #294 (Expo SDK 56) review; the ~129-commit upstream-absorption sprint still owed.
- Battery-prompt v2 ideas: a Settings "Background playback" row for discoverability; direct `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` one-tap (needs expo-intent-launcher + Play-policy review).

## New standing rules (Sprint 33)
1. **Device-verify background-audio detection before shipping it.** The A35 verify caught that the foreground-only `playback-stopped` detector never fired (this OEM's restriction-stop is a JS-observed pause that disarms the sentinel). Anchor the user-facing prompt to the *reliably-caught* process-death signal; treat the survive-variant detector as best-effort telemetry.
2. **The OEM background-kill outcome is non-deterministic** (process-death vs service-stop-process-survives vs audio-survives-despite-the-log), even on one device across runs. Don't over-fit detection to one repro; cover both process-death (reliable) and silent player-death (best-effort).
3. **A "playing→false while backgrounded" stop is NOT specific to battery-restriction** — it also fires on calls / audio-focus loss / notification pause. Detecting the OEM kill needs the *silent* signature (sentinel still armed on foreground / process death), not the disarm moment.
4. **PostHog raw event-count ratios mislead at beta scale** (#149): per-page-turn events + fresh-install waves distort `X/app_opened`. Use per-user funnels with a cohort-maturity window.
