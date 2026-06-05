# Sprint 30 Retrospective — Cold-start + binary-size + Mushaf-memory performance

**Closed:** 2026-06-04 · **Branch:** `sprint-30-qariah-perf-cold-start-and-memory` · **Base:** `qariah-main @ cae7bb0`

## Headline

A performance-audit-driven sprint, all device-measured on the connected **Pixel 3 (release builds)**. Landed five flag-guarded Qariah-side wins (B1/B7 cold-start, B2 first-launch, B3 re-renders, B4 binary size) + addressed Osman's review on the upstream download-guard PR (#292) on both sides. **The honest result: B1 is ~0.6s (not the ~2s the prior doc estimated)** — and isolating that on-device is the sprint's most valuable output, because it redirects the cold-start strategy to the real next lever (the bundled DB imports). F3 (54 MB audio) and B5 (splash) were deferred by user decision.

## What landed

| Story | Commit | Device validation |
|---|---|---|
| B1+B7 — defer Mushaf preload + DK OTFs (flag `deferMushafPreload`) | `d06ee37`, `5b0cfb1` | Clean A/B (same commit+env, AOT, 5 runs): **4.80s→4.20s (~0.6s)**; Mushaf renders correctly, no crash |
| B2 — bundle-first catalog (flag `bundleFirstCatalog`) | `69ab204` | Offline first-launch reaches content instead of hanging on the 10s fetch |
| B3 — narrow recentlyPlayedStore subscriptions (11 files) | `ee896dd` | Zero behavior change (selectors return identical values); zero new lint |
| B4 — sideload APK phone-only ABIs | `19e48c5` | APK **221.7 MB**, arm64+armv7 only, no x86 (−72 MB); AAB untouched |
| #292 download-guard own-state fix | `b588da6` | tsc + lint clean; addresses Osman's review |

Plus the perf audit (`planning/perf-audit-2026-06-04.md`) and sprint plan as durable artifacts.

## What didn't land (deferred, with decisions)

- **F3 — gate the 54 MB adhkar/ambient audio.** User chose **upstream A8 seam only**. `utils/adhkarAudio.ts` is inherited-verbatim; a Qariah-side Metro exclusion would diverge `metro.config.js` + couple to `featureFlags.adhkar`. Defer the 54 MB; open a doc-first Bayaan RFC as the queue permits. After it lands, APK → ~167 MB. TECH_DEBT #118.
- **B5 — branded splash logo (#111).** User deferred. Root cause diagnosed (small/low-contrast sage logo on sage bg on the Android-12 SplashScreen API; `splashscreen_logo` drawables exist + `imageWidth:500`). Design-led; handle separately. #111 stays open.

## Key finding — measure-in-isolation paid off

The S28 investigation estimated Mushaf-preload-defer at **~2s**. The clean Pixel-3 A/B (flag-ON vs flag-OFF, same build + env) measured **~0.6s**. Mushaf Preload runs in a *parallel non-critical batch* in `AppInitializer`, so removing it only drops cold-start to the next-slowest service (~1.4s, almost certainly the bundled Tafseer/translation DB imports). **The real path to ~3s is a follow-on story: defer/optimize the DB-import services** (Sprint 31 candidate). Shipping B1 anyway is correct — it's a real, safe, flag-guarded win that composes with that follow-on, and it's the change S29 dropped purely for lack of clean on-device proof.

## New standing rules (Sprint 30)

1. **Hold the env constant by A/B-ing a flag, not by comparing against a prior build.** The cleanest cold-start measurement was flag-ON vs flag-OFF from the *same commit + same env* — it sidesteps the catalog-env confound (media-native vs standard) that got Mushaf-defer dropped in S29 entirely. Build both arms, don't compare against the installed prior build.
2. **A "parallel non-critical batch" hides the real bottleneck.** Removing the *named* slowest service (Mushaf, ~2s) only buys you down to the *next* one. Estimate cold-start wins from the batch's max, not from any single service's cost.
3. **`prettier --write` over a drifted hot file is a reformat-the-world trap.** The lockfile pins prettier 3.8.1 but `app/_layout.tsx` carried older-prettier drift (57 standing findings); a full `--write` reflowed ~80 unrelated lines into the diff. For a hot upstream-shared file, restore base + re-apply only the logical lines (format just those by hand) to keep the divergence minimal. (Extends Sprint 23 rule #7.)
4. **The restored-screen confound in TTI screenshot brackets.** `restoreSession` restores the last-viewed screen, so a screenshot-bracket TTI after navigating into the Mushaf measures "time to restored Mushaf," not "time to Listen tab" — not comparable across arms. Use the `am start -W` first-frame number (destination-agnostic) for the A/B, or reset last-session between arms.
5. **Arm64-only is a valid stand-in for a Pixel-3 cold-start measurement AND a B4 preview.** Android extracts only the matching ABI even from a universal APK, so an `arm64-v8a`-only build is byte-identical in loaded native libs on an arm64 device — and builds ~3× faster. Use `ORG_GRADLE_PROJECT_reactNativeArchitectures=arm64-v8a` for fast measurement builds.

## Boot-gate

- Android: **release-validated on Pixel 3** — consolidated APK (1264) launched past splash to Listen tab; Mushaf reading page renders (full Skia glyphs); offline first-launch reaches onboarding; no FATAL/SIGSEGV/SIGABRT across the session.
- iOS: sim boot-gate at close-out (see handoff for result).

## Deferred to Sprint 31

- **Defer the DB-import services** (the real ~1.4s next cold-start lever) — the headline follow-on.
- **F3 upstream A8 RFC** (lazy/flag-gated adhkar audio) — then Qariah-side adoption → −54 MB.
- **B5 splash** (#111) — design-led.
- **Track A goodwill PRs** (A1 Skia paragraph disposal, A2 pageLayoutsCache cap, A3 card memo, A5 virtualize profile list, A6 ReciterImage cachePolicy, A7 follow-along) — as the Bayaan queue drains.
- **R8** (#80) — its own QA sprint.
- Standing carryovers from S29 (#71, #94, #95, #97, #99, #104, #106, #112).
