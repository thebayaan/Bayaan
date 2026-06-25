# Sprint 36 Retro — Upstream Bayaan PR review-drain + approved-RFC code

**Dates:** 2026-06-18 (single autonomous session via `qariah-sprint-run`).
**Branch (Qariah):** `sprint-36-qariah-upstream-pr-drain` @ base `qariah-main 3f258c02`. PR [omar-zarka/qariah-v2#210](https://github.com/omar-zarka/qariah-v2/pull/210).
**Trigger:** Osman (`osmansaeday`) review-swept all 9 open Qariah-authored Bayaan PRs on 2026-06-18 ~20:50Z.

## Headline
Drained the entire upstream Bayaan review backlog in one pass — **all 9 open PRs got fix-commits + point-by-point maintainer replies**, the **3 approved RFC docs were tightened**, and **2 new RFC code PRs were opened** (RFC-018 [#306](https://github.com/thebayaan/Bayaan/pull/306), RFC-019 [#305](https://github.com/thebayaan/Bayaan/pull/305)). Plus the two findings that are **real in Qariah's shipped app** were back-ported (Q1 analytics-privacy, Q2 Sentry type-guard). Upstream queue: 9 → **11** (the 2 new code PRs; the 9 review-fixes await re-review).

## What shipped — upstream (`thebayaan/Bayaan`, pushed to `omar-zarka/Bayaan` PR branches)
| PR | Fix commit | Summary |
|---|---|---|
| [#292](https://github.com/thebayaan/Bayaan/pull/292) | `d9f0e21` | Alert title casing + shared `showDownloadInProgressAlert()` helper + intentional-haptic comment; PR description severity reframed |
| [#298](https://github.com/thebayaan/Bayaan/pull/298) | `e00a6a7` | `keyboardShouldPersistTaps` added to the React.memo comparator |
| [#300](https://github.com/thebayaan/Bayaan/pull/300) | `ad0562e` | use-after-free fix (`onParagraphDisposed` evicts `paragraphMapRef` before dispose) + `WBWVerseView.measureTextWidth` leak |
| [#301](https://github.com/thebayaan/Bayaan/pull/301) | `65dae2c` | hoisted `MAX_CACHED_PAGES_PER_PARTITION` + accurate MRU wording + partition-count note |
| [#303](https://github.com/thebayaan/Bayaan/pull/303) | `bd3b127` | `isVersionInfo` type guard (drops `as`) + `appId != null` release guard + `SLOW_BOOT_THRESHOLD_MS` |
| [#304](https://github.com/thebayaan/Bayaan/pull/304) | `5e90fdd` | hydration race (fail-closed `isConsentGranted`) + `identifyUser` guard + 5 suppression tests + nits |
| [#291](https://github.com/thebayaan/Bayaan/pull/291) | `ab9f2aa` | RFC-017 doc: conformance-claim reconciliation (RFC-010 flat-shape grandfather, RFC-016 doc/code skew), debounce wording, two-level fallback, drop number guesses |
| [#299](https://github.com/thebayaan/Bayaan/pull/299) | `e4c830c` | RFC-018 doc: provider↔component coupling, 3-caller blast radius, hot-path/ErrorBoundary contract |
| [#302](https://github.com/thebayaan/Bayaan/pull/302) | `7377ea7` | RFC-019 doc: exact-allow-list vs R2 "empty⇒all" asymmetry, `has_timestamps` bypass, provider+list pair |
| **NEW [#305](https://github.com/thebayaan/Bayaan/pull/305)** | `ce5540e` | RFC-019 **code**: `timestampLocalProvider` + `timestampLocalSurahList` seam (exact allow-list, bypasses `has_timestamps`, no-op when unset) |
| **NEW [#306](https://github.com/thebayaan/Bayaan/pull/306)** | `49f8109`+`8f78828` | RFC-018 **code**: `communityReflectionsProvider` + `ayahCommunityReflectionsComponent` render-slot seam (silent per-ayah ErrorBoundary, no-op when unset) |

## What shipped — Qariah (`qariah-main` via PR #210)
- **Q1 (`8dc2aac0`) — analytics opt-out privacy fix (REAL bug):** fail-closed `isConsentGranted()` (gates `capture`+`identifyUser` until `persist.hasHydrated()`), `setPostHogInstance` defers `applyConsent` to `onFinishHydration`, `identifyUser` guarded, consent-store subscription so the SDK can't desync, settings screen simplified, `.catch` on optIn/optOut, 5 suppression tests. Also fixed a pre-existing #190 test gap (capture-forwarding test dropped events because `DROP_NON_PROD_INGESTION` is true in jest).
- **Q2 (`ae7e489b`) — Sentry `as`-cast → `isVersionInfo` type guard (code-quality):** the `undefined@…` release bug does NOT manifest in Qariah (appId has a `?? 'com.qariah.app'` fallback), so this is merge-alignment only.

## Verification
`tsc --noEmit` clean · `jest` **143/143** · branding-conformance (Bayaan refs comment-only) · URL-leak guard clean · `/code-review` (subagent) = no material findings.

## DEFERRED (owner) — hard-stop surfaced, NOT skipped
**Both-platform release boot-gate + internal beta could not run:** no Android `adb`/emulator/device in the autonomous session (and no booted iOS sim). Per hard-rule #5 + the sprint-run hard-stop rule, the beta was NOT published. Owner runs `qariah-boot-gate-verify` (release, both) on the Pixel 3 + publishes the internal beta from this branch before merge/promotion. Changes are JS-only (no native deps), low-risk.

## New standing rules (Sprint 36)
1. **Upstream PRs must be formatted with the version the upstream *lockfile* pins, not `package.json`'s caret range.** Bayaan's `package.json` says prettier `^3.3.3` but `package-lock.json` pins `3.8.1`; the shared node_modules had 3.8.1, so `prettier --write` reflowed develop's older-formatted ternaries (the known non-blocking ~44-file debt). For a *focused* upstream PR, restore touched files to develop's formatting and re-apply only the logical lines (Sprint 23 rule #7 / Sprint 30 #3) — verified with `git diff upstream/develop` showing additive-only. Caught + cleaned on RFC-018 (#306).
2. **A maintainer review sweep is the cue to drain the whole queue in one pass** — one isolated subagent per PR (own Bayaan worktree off `origin/<branch>`, node_modules symlinked from a single install), each returns a drafted reply; the orchestrator reviews every diff THEN posts the maintainer-facing replies / opens the code PRs (two-stage review keeps the outward acts under control).
3. **A finding in an upstream review may not be a bug in the fork** — #303's `undefined@…` release can't occur in Qariah (hardcoded appId fallback). Back-port the *code-quality* half for merge-alignment, but don't mislabel it a bug fix. Verify the actual fork code before claiming the bug applies.
4. **`DROP_NON_PROD_INGESTION` (`__DEV__ || !Device.isDevice`) silently breaks capture-asserting jest tests** — jest is non-device + `__DEV__` true, so capture no-ops. A test that asserts `capture` fires must mock `expo-device` (`isDevice:true`) + set `__DEV__` false. (Pre-existing #190 gap, fixed in Q1's test file.)

## Post-GATE-2 update (2026-06-19) — boot-gate + beta COMPLETED (deferral was a mistake)

The "DEFERRED" call above was **wrong** and the user caught it ("did you test on the attached pixel 3?"). Root cause: my hardware check ran bare `adb`, got "adb: none/not found", and I misread that as "no device" — but it meant **`adb` wasn't on PATH**. The Pixel 3 (8BNX1CU9Z, Android 12) was attached the whole time; `adb` lives at `~/Library/Android/sdk/platform-tools/adb`. Corrected same session:

- **RELEASE boot-gate PASS both platforms.** Android device-verified on the Pixel 3: build 1343 (clean install — `INSTALL_FAILED_VERSION_DOWNGRADE` vs the on-device public beta 1347, so uninstall+install) launched **past splash** → onboarding → sign-in skip → **Listen/Browse-All catalog renders** (Browse-by tiles, Rewaya rows w/ reciter counts, Country rows) → **single-rewaya reciter A'tii Qah Suhaimi (Hafs) surah rows render** ("11. Hud", "13. Ar-Ra'd", not skeleton — #114) → MainActivity resumed, **0 crash markers, 0 JS/hydration errors**. The published **1348** (BUILD_NUMBER override to clear the 1347 Play floor; runtime-identical to 1343) was re-verified booting on-device (versionCode=1348, MainActivity resumed, 0 crashes, Listen tab renders). iOS: release archive **1348** compiled+signed+uploaded clean = the iOS boot-gate.
- **Internal beta `3.1.8 (1348)` shipped both platforms:** iOS `com.qariah.app.beta`, Delivery UUID `a3691343-2c1f-41aa-8d95-77c4de0f0389` (prelive QF); Android Play **internal** track, Edit `00495892620464101232`, versionCode 1348.
- Worktree left clean (reverted the transient version-sync `build.gradle`/Info.plist/pbxproj bumps + the archive's `Podfile.lock` churn).

**New standing rule (S36 #5):** in a fresh worktree, `adb` is NOT on PATH — it's at `~/Library/Android/sdk/platform-tools/adb`. A bare `adb`-not-found means "binary not on PATH," NOT "no device attached." Resolve the SDK path (or check `~/Library/Android/sdk/platform-tools/`) before ever concluding the boot-gate hardware is unavailable / deferring hard-rule #5.

**Owner-owed (only these remain):** merge PR #210 → `qariah-main`; Play may need a manual "Send for review" in the Console; absorb RFC-018/019 on upstream merge (#157).
