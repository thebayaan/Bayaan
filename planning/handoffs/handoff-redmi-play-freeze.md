# Handoff — Redmi Note 9 play-time UI freeze hotfix (+ first-run nav fix)

**Type:** feedback-driven hotfix (not a numbered sprint; no `ACTIVE_SPRINTS` row).
**Dates:** 2026-06-19 → 2026-06-22. **Branch:** merged to `qariah-main`.

## Headline
The slow-Xiaomi-Redmi-Note-9 play-time UI freeze is **fixed + tester-confirmed + curated-clean-merged** (PR [#214](https://github.com/omar-zarka/qariah-v2/pull/214), `e7643ad1`). Two stacked bugs: **H1** (expo-audio `play()`/`replace()` `runBlocking` the JS thread → `launchOnMain` patch + event-driven `waitForLoaded`) and **H3** (gorhom `BottomSheetBackdrop` ate touches on the closed sheet → gate `renderBackdrop` on logical `sheetMode` + Body guard); plus `forceDarkAllowed=false` (MIUI main-thread pressure). A follow-up first-run **nav fix** (`d3b66155`) disabled the S35.3 `onboardingReciterNudge` (it landed first-run on Browse All; now lands on the Listen home). Full record: `planning/redmi-play-freeze-investigation.md` + `planning/retro-redmi-play-freeze.md` + CLAUDE.md "2026-06-20" (7 standing rules).

## What landed
- **PR #214** (freeze fix, curated): H1 + H3 + forceDark + **retained guarded telemetry** (play-path `diagBreadcrumb`s + foreground-gated main-thread-stall watchdog). Dropped throwaway diagnostics + ruled-out experiments (reciter-profile progressive mount, QuranView mount-gate, Driver perf).
- **Nav fix** (`d3b66155`): `onboardingReciterNudge: false`. Pixel-3 fresh-install-verified (lands on Listen home).
- **`VERSION_CODE_OFFSET` 246→255** (squash-merge dropped the count below Play floor 1348).
- **Internal betas:** Android Play **internal** vc **1352** (freeze + nav fix); iOS `com.qariah.app.beta` **1351** (freeze fix only — nav fix rides the next iOS cut).
- **Upstream:** Bayaan PR [#308](https://github.com/thebayaan/Bayaan/pull/308) (H3 backdrop fix — originated from Bayaan #26).

## Verification
Tester-confirmed on the real Redmi (build 1365). Pixel-3 full regression PASS on the off-main build (boots → catalog → reciter profile #114 → play `state=3` → full-player expand → pause/resume 3→2→3 → Mushaf + Settings tabs → 0 crashes). `tsc` clean.

## Deferred / owner-owed (pickup list)
1. **Promote to prod** once the betas soak (carries freeze + nav fix). 1352 (Android) is the candidate.
2. **iOS public-beta / next iOS cut** must include the nav fix (`d3b66155`) — iOS internal is still 1351 without it.
3. **expo-audio `launchOnMain` → expo/expo** — ❌ **NO LONGER OWED.** The A/B (item 4) proved H1 isn't load-bearing → patch reverted, nothing to upstream. TECH_DEBT #156(a) RESOLVED-MOOT.
4. **No-H1 A/B test** — ✅ **RESOLVED 2026-06-22.** Tester confirmed the `launchOnMain`-reverted APK (shipped fix minus only H1; H3 + forceDark + event-driven `waitForLoaded` retained) **stays responsive** on the real Redmi → H1 redundant, **H3 is the load-bearing fix**. Patch dropped on `qariah-main` (PR [#227](https://github.com/omar-zarka/qariah-v2/pull/227), `577c11f1`). Kept the event-driven `waitForLoaded` (strictly safer than the old busy-poll). Shipped in **beta `3.1.8 (1356)`** (iOS `com.qariah.app.beta` Delivery UUID `bece63df-4417-4cf2-bda9-9ca8c5a91380`; Android Play **internal** vc1356) alongside fix PRs [#224](https://github.com/omar-zarka/qariah-v2/pull/224) (RNS iOS-26) + [#225](https://github.com/omar-zarka/qariah-v2/pull/225) (deep-link cold-boot).
5. **TECH_DEBT #157** — no low-end device in the regression matrix (both bugs were slow-CPU races invisible on Pixel 3 / A35; BrowserStack masks the *touch* class).
6. **Play "Send for review"** on the internal/beta track (the upload API commits but may not auto-roll).

## Boot-gate
Android RELEASE PASS on Pixel 3 (`8BNX1CU9Z`), both the merged build and the 1352 nav-fix build. iOS = clean Release archive + the TestFlight build (H1 is Android-only; H3 is shared JS).
