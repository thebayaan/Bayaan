# Retro — Sprint 32 (Settings-page fixes + privacy hardening)

**Dates:** kicked off + worked 2026-06-07 (single session). **Branch:** `sprint-32-qariah-settings-fixes`. **Base:** `qariah-main @ c70f043` (public beta 3.1.8/1282). **Worktree:** `.claude/worktrees/strange-jennings-f87983` (reused agent worktree). **User-directed scope** (7 Settings items), expanded mid-sprint to legal-copy + privacy hardening + an upstream PR on user request.

## Headline

All 7 user-reported Settings defects fixed, plus a privacy-accuracy pass that the Settings work surfaced: an analytics opt-out toggle (upstreamed to Bayaan, CI green), removal of unused microphone/photo permissions, a corrected stale in-build privacy URL, and accurate ToS + Privacy documents matching what v2 actually collects. No app-runtime regressions; boot-gate + beta publish pending at close.

## What landed

| Item | Outcome |
|---|---|
| 1. ToS bad link | `branding.termsUrl` already correct; qariah.org is an SPA with no /terms page → drafted `planning/legal/terms-of-service.md`. **User published a derivative at qariah.org/terms.** |
| 2. About copy + features | Rewrote 3 sections in Qariah's voice; removed Personalization / Word-by-Word Follow Along / Learning Tools. |
| 3. Adhkar in What's New | Removed the Adhkar highlight + adhkar/dhikr mentions from the v3.1.3 changelog entry. |
| 4 & 5. Help & Support / Feature Requests | Root cause was the `canOpenURL('mailto')` guard → dead `supportUrl` fallback; fixed to direct `openURL` + Alert; `mailto` added to `LSApplicationQueriesSchemes`. |
| 6. Write a Review | Hardcoded `6648769980` was **Bayaan's** App Store id → `branding.appStoreId = '1594917787'` (Qariah's verified listing); `reviewUtils` reads it. |
| 7. Community Reflections | "Learn more about QuranReflect" link added under the Mushaf-settings toggle. |
| + Privacy (user follow-on) | Analytics opt-out toggle (Settings → Privacy), upstreamed as Bayaan [#304](https://github.com/thebayaan/Bayaan/pull/304); removed unused mic/`RECORD_AUDIO`/photo strings; fixed `NSPrivacyPolicyURL` qariah.app→qariah.org; recommended privacy-policy rewrite + clean publish-ready copy. |

**Commits (9 on the sprint branch):** kickoff scaffolding → 7 Settings fixes → privacy-policy doc → privacy app-fixes + opt-out → CI fix → publish-ready privacy doc, plus the ledger/TECH_DEBT/retro/handoff close-out.

**Verification:** `tsc --noEmit` clean throughout; full Jest suite green (12 suites / 122 tests); branding-conformance clean (no new strings); URL-leak guard clean; Bayaan PR #304 CI green (Jest + Prettier/ESLint/TS).

## What didn't land (deferred / owner action)

- **Boot-gate (both platforms) + beta publish** — pending at close (see handoff; user-gated).
- **Legal-page publish + store-console privacy URLs** — owner web/console actions (TECH_DEBT #136).
- **#304 absorption** — on merge (TECH_DEBT #134).

## What went well

- **Ramp-up caught two "looks-correct-but-broken" bugs before scoping**: items 4/5 weren't missing mailto — they fell through a `canOpenURL` guard to a dead marketing-homepage fallback; item 6's "Qariah" store id was literally Bayaan's. Verifying actual behavior (iTunes lookup, SPA catch-all probe, Info.plist read) beat trusting the surface.
- **Privacy work was evidence-driven**: a code audit (PostHog/Sentry/QF/QuranReflect/v1-restore/permissions) drove the policy, so the rewrite is accurate rather than boilerplate.
- **Upstream-first honored**: the opt-out was built generically and ported to Bayaan as a clean +86-line PR; the AnalyticsService was byte-identical inherited so the port was mechanical.

## What to improve

- **The opt-out broke the inherited Jest suite** (AsyncStorage-backed store imported into a test with no AsyncStorage mock + a fake PostHog missing `optIn/optOut`). Caught by Bayaan's CI, not locally — Qariah's close usually leans on `tsc`. **Run `npx jest` locally when a change adds a transitive native-module import.** (New standing rule.)
- **Stale committed native config** (`Info.plist` `NSPrivacyPolicyURL` = qariah.app) drifted from `app.config.ts`. A prebuild would have fixed it; the committed plist is the shipped source of truth. Worth a periodic `app.config.ts`↔committed-plist drift check.

## New standing rules (Sprint 32)

1. **Run `npx jest` locally (not just `tsc`) when a change adds a new transitive import of a native-backed module** (AsyncStorage, MMKV, SecureStore, etc.) into a path that existing tests import. The inherited test env may not mock it. The standard fix is an auto-applied node-module mock under `__mocks__/` (e.g. `@react-native-async-storage/async-storage` → its official jest mock).
2. **A `canOpenURL(scheme)`-gated link with a URL fallback is a dead-link trap when the scheme isn't whitelisted and the fallback is an SPA catch-all.** Prefer `openURL()` directly + a non-URL fallback (Alert with the address). On iOS, whitelist custom schemes in `LSApplicationQueriesSchemes` if any code path still uses `canOpenURL`.
3. **A single-page-app marketing site returns 200 (and renders the homepage) for every path** — a 200 + matching content-hash across `/x` and `/zzz-nonexistent` means the link is effectively dead. Probe with a content-hash compare, not just a status code, before declaring a URL "works."
4. **Committed native config (`ios/*/Info.plist`, `AndroidManifest.xml`) can drift from `app.config.ts`** because the build uses the committed files unless a prebuild runs. Mirror config-plugin-driven values into the committed files (with a cross-reference comment) AND set the plugin option that prevents prebuild from re-adding what you removed (e.g. `expo-audio microphonePermission:false` for the mic perm).
