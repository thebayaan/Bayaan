# Handoff — Sprint 32 (Settings-page fixes + privacy hardening)

**Cold-start pointer for the next session.** Full detail: `planning/retro-sprint-32.md` + `planning/sprint-32-plan.md`.

## Headline

All 7 user-reported Settings defects fixed + a privacy-accuracy pass (analytics opt-out toggle upstreamed to Bayaan, unused mic/photo perms removed, stale in-build privacy URL fixed, accurate ToS + Privacy docs). **Release boot-gate PASS (Android device-verified on Pixel 3); BETA published both platforms `3.1.8 (1292)`.** PR #64 open (prod merge deferred).

## What landed (branch `sprint-32-qariah-settings-fixes`, 9 commits)

- **7 Settings fixes** — About copy + feature trim (`about.tsx`); de-Adhkar What's New (`changelog.json`); Help & Support + Feature Requests mailto robustness (`index.tsx` + `LSApplicationQueriesSchemes`); Write-a-Review → `branding.appStoreId = '1594917787'` (was Bayaan's `6648769980`); Community Reflections → QuranReflect learn-more link (`MushafSettingsContent.tsx`); ToS = doc deliverable (no app change — `branding.termsUrl` already correct).
- **Privacy hardening** — analytics opt-out (`store/analyticsConsentStore.ts` + `AnalyticsService` + Settings Privacy toggle); removed unused `NSMicrophoneUsageDescription`/`RECORD_AUDIO`/`NSPhotoLibrary{,Add}UsageDescription` + `expo-audio microphonePermission:false`; fixed `Info.plist NSPrivacyPolicyURL` qariah.app→qariah.org; AsyncStorage jest mock + fake-PostHog `optIn/optOut`.
- **Legal docs** — `planning/legal/terms-of-service.md`, `privacy-policy.md` (rewrite + change-map + status), `privacy-policy-PUBLISH.md` (clean publish-ready).
- **Upstream PR** — analytics opt-out → [thebayaan/Bayaan#304](https://github.com/thebayaan/Bayaan/pull/304) (**CI green**). Open Qariah upstream queue now **8**.
- **Verification:** `tsc` clean · Jest 12 suites/122 tests green · branding-conformance clean · URL-leak clean.

## What didn't land

- **PR [#64](https://github.com/omar-zarka/qariah-v2/pull/64) to `qariah-main`** — opened, **not merged** (prod merge + prod publish deferred until the beta soaks).
- **Owner web/console actions** — publish the privacy page + set store-console privacy URLs (TECH_DEBT #136).

## Deferred to next sprint / owner

- **Run the both-platform boot-gate, then publish the beta** (TestFlight + Play internal/beta), then merge the PR. The whole sprint is JS/config/content — once boot-gate is green it's a normal beta cut. (Build-number note: base was 3.1.8/1282; confirm `git rev-list --count` keeps versionCode/build above the last public beta 1282 before upload.)
- **TECH_DEBT #134** — absorb Bayaan #304 on merge (divergence collapses).
- **TECH_DEBT #135** — mailto-robustness goodwill PR to Bayaan (shares the pattern).
- **TECH_DEBT #136 (owner web/console)** — publish `privacy-policy-PUBLISH.md` at qariah.org/privacy (fill 2 `[DATE]`s + legal pass; replaces the stale 2022 page); set/verify the privacy URL in App Store Connect (App Privacy) + Play Console (App content → Privacy policy) = `https://qariah.org/privacy`. ToS already live at qariah.org/terms.
- **TECH_DEBT #137** — optional: move v1 restore lookup off the public email-hash bucket.
- **TECH_DEBT #138** — `branding.appStoreId` XF RFC (companion to Bayaan #271).
- Standing carryovers from Sprint 31 handoff still apply (perf Phase-2 DB-import defer; #121 `UPSTREAM_SYNC_PAT`; #120 Track-A; etc.).

## New standing rules (promote to CLAUDE.md)

1. Run `npx jest` locally (not just `tsc`) when a change adds a new transitive native-module import (AsyncStorage/MMKV/SecureStore) into a path existing tests import; fix with an auto-applied `__mocks__/` node-module mock.
2. A `canOpenURL`-gated link with a URL fallback is a dead-link trap when the scheme isn't whitelisted and the fallback is an SPA catch-all → use `openURL()` + a non-URL (Alert) fallback; whitelist schemes in `LSApplicationQueriesSchemes`.
3. An SPA marketing site returns 200 + the homepage for every path; probe with a content-hash compare (`/x` vs `/zzz-nonexistent`), not a status code, before declaring a URL live.
4. Committed native config (`Info.plist`/`AndroidManifest.xml`) drifts from `app.config.ts` (build uses committed files unless a prebuild runs) — mirror plugin-driven values + set the plugin option that stops prebuild re-adding removed perms.

## Boot-gate result

**Release boot-gate PASS.** Static gates: `tsc` ✓ · Jest 122 ✓ · branding-conformance ✓ · URL-leak ✓.
- **Android — device-verified PASS on Pixel 3 (`8BNX1CU9Z`, release):** fresh-install → onboarding → onboarded cold-start reach the Listen tab; **#114 reciter-profile surah rows render** (A'tii Qah Suhaimi single-rewayah Hafs — JUZ 11 Hud/JUZ 13 Ar-Ra'd, not skeleton); Settings end-to-end (new About copy; Feedback rows; Terms/Privacy rows; **new Privacy analytics toggle flips**); logcat clean. Screenshots: `/tmp/qariah-bootgate-fresh.png`, `/tmp/qariah-reciter-profile.png`, `/tmp/qariah-settings{2,3}.png`, `/tmp/qariah-about.png`. **Note:** an initial `install -r` over churned state hung on the spinner → clean uninstall+reinstall booted fine (standing-rule-#1 stale-local-state, not a regression).
- **iOS — Release archive compiled+signed+uploaded clean** + Android-release parity (JS + Info.plist-metadata-only delta, no iOS-native code) + the TestFlight build. Separate iOS sim launch not run (documented pattern; hard-rule #13 sim churn).

## TestFlight / Play build

**BETA published both platforms off `sprint-32 @ 1bbd05e` (build 1292 > public-beta floor 1282):**
- **iOS `3.1.8 (1292)`** — `com.qariah.app.beta` (internal TestFlight, QF prelive). Delivery UUID `04d9e16d-2859-4563-89fd-27176981689c`. Archive `~/Library/Developer/Xcode/Archives/2026-06-07/Qariah-beta-3.1.8-1292.xcarchive`.
- **Android `3.1.8 (1292)`** — Play **beta** track (`com.qariah.app`, QF prelive), Edit `04596761556303799447`, versionCode 1292. AAB+APK at `android/app/build/outputs/{bundle,apk}/release/`. **Play may need a manual "Send for review"** in the Console (standing rule 2026-06-04 #4).
- Prior shipped (pre-sprint) = public beta `3.1.8 (1282)`. Prod (App Store/Play production) unchanged — promote after the 1292 beta soaks.
