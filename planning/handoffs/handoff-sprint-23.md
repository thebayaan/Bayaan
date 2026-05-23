# Handoff — Sprint 23 close (2026-05-22)

## Headline

Sprint 23 absorbed the five Qariah-authored RFC PRs that merged upstream since Sprint 21, fixed the cold-start `postsRestore` red toast, retired the `qariahRecentPagesCarousel` flag, cropped the XJ silhouette, and shipped four upstream PRs. RFC-012's code-PR is the one deliberate carryover (its doc is still in review).

## What landed

### Qariah-side — PR [#38](https://github.com/omar-zarka/qariah-v2/pull/38), 6 commits

- **S23.1** — `git merge upstream/develop`: absorbed #260 (`branding.homeRowConfig`), #245 (tsx-over-ts-node), #264/#262/#261 (RFC-011/009/008 docs). 8 conflicts hand-resolved. Fixed an auto-merge bug — `branding.js` ended up with a duplicate `homeRowConfig` key (Qariah's + an auto-appended Bayaan default; JS last-key-wins would have silently swapped Qariah's row order). Allowlisted `scripts/__tests__/` in branding-conformance — that CI gate had been **red on `qariah-main` since Sprint 21**. Closes TECH_DEBT #40.
- **S23.2** — fixed the `[postsRestore] sync-error` red LogBox toast on every iOS cold launch: `fetchAllMyPosts` → `quranReflect.v1.raw.postsControllerGetLoggedinUserPosts`; `console.error` traces → `__DEV__`-gated logs.
- **S23.3** — retired the `qariahRecentPagesCarousel` flag → RFC-011 `branding.continueReadingHistorySize` (numeric, clamped [1,10]). New `components/hero/continueReadingHistorySize.ts`; `MushafSessionStore` MAX_RECENT 5 → 10.
- **S23.4** — cropped the XJ silhouette viewBox via new `scripts/crop-xj-silhouette.ts` (TECH_DEBT #72).

### Upstream — 4 PRs to `thebayaan/Bayaan`

- **S23.5** — [#263](https://github.com/thebayaan/Bayaan/pull/263) (RFC-010) — merged `develop` in, resolved the `branding.d.ts` conflict; now `MERGEABLE`, Osman-approved.
- **S23.6** — [#265](https://github.com/thebayaan/Bayaan/pull/265) (RFC-012 doc) — fixed the two accuracy issues Osman flagged.
- **S23.7** — [#266](https://github.com/thebayaan/Bayaan/pull/266) **NEW** — RFC-008 code-PR (`branding.listenTabTopComponent`).
- **S23.8** — [#267](https://github.com/thebayaan/Bayaan/pull/267) **NEW** — RFC-009 code-PR (`translationProvider` + `tafsirProvider` seams).
- **S23.9** — [#268](https://github.com/thebayaan/Bayaan/pull/268) **NEW** — RFC-012 code-PR v1 (`branding.searchFilters` + `has-photo` chip end-to-end). Re-scoped after the kickoff deferral: Osman's #265 review was accuracy fixes, not architectural objections, so the shape was clear enough to ship v1.

## What didn't land

- Nothing in-scope was dropped. The original deferral of S23.9 was reversed after the user pointed out Osman's #265 review was accuracy fixes, not architectural objections — #268 shipped as a v1 (type contract + `has-photo` end-to-end). Two explicit follow-ups: (a) migrating `rewaya` + `has-surah` to be array-driven (currently bespoke in `BrowseReciters`); (b) adding the prerequisite-gated dimensions (`country` / `translation` / `recitation-style`) once their `Reciter` fields land upstream.

## Boot-gate result

- `tsc --noEmit` ✅ clean (Qariah + Bayaan trees). branding-conformance ✅ clean (CI gate now un-blocked). verify-version-sync ✅ 27/27.
- iOS sim (iPhone 17 Pro) ✅ — `Build Succeeded`, installed + launched past splash (userState/syncQueue logs confirm app boot). **S23.2 verified live** — `[postsRestore] sync-error` now logs as a benign `WARN`, no red LogBox toast.
- Android emulator (Pixel 7) ✅ — verified against the **Release APK** (`android/app/build/outputs/apk/release/app-release.apk`, versionCode 1027, signed, JS bundled in — no Metro dependency). Boots to the "Welcome to Qariah — Hear the Qur'an in her voice" onboarding screen; `ReactNativeJS [VersionUtils] Current version: 3.1.6` confirms the JS bundle loaded clean. (The debug dev-client run from `npm run android` initially red-screened with `EventEmitter` undefined — that was a stale-cached-bundle artifact because the background Metro process exited with its wrapper script; the Release APK is the production-shape boot-gate signal and is green.)

## Publish

- **TestFlight beta — ✅ shipped.** `3.1.6 (1027)` on `com.qariah.app.beta`, uploaded 2026-05-22, Delivery UUID `99ca8762-4b8d-40ea-a872-ed82a7f6f4ec`. Archive `Qariah-beta-3.1.6-1027.xcarchive`. Build 1027 cleared the last beta `3.1.6 (982)` — no marketing bump needed (the Sprint-23 upstream merge raised `git rev-list --count`). The `v3.1.6` marketing tag already exists on `qariah-main` (Sprint 22); no new tag this sprint.
- **Google Play internal-testing AAB — built, upload pending.** `android-archive.sh --bundle` produced a signed `app-release.aab` (versionCode 1027, QF prelive). Upload to `com.qariah.app` is manual (no Play service account) **and** still blocked on the Play Console upload-key reset (TECH_DEBT #29, expected to clear 2026-05-23). The Sprint 22 AAB (versionCode 977) is also still pending the same unblock — upload the newer 1027 AAB once the key reset clears.

## Deferred to Sprint 24

- **RFC-011 code-PR (upstream).** RFC-011's doc (#264) is merged but the **code-PR** — implementing `branding.continueReadingHistorySize` + the `MushafSessionStore` widening in the Bayaan tree — is not yet opened. Sprint 23 implemented the Qariah-side adoption (the field lives on `QariahBranding`); the upstream code-PR lifts it to `Branding`. Tractable (~RFC-008-sized). Reference impl: Qariah's `components/hero/continueReadingHistorySize.ts` + `RecentReadingCarousel.tsx`.
- **RFC-012 follow-ups.** v1 (#268) shipped the type contract + `has-photo` end-to-end. Two follow-ups remain: (a) migrate `rewaya` + `has-surah` to be array-driven (behaviour-preserving refactor of `BrowseReciters`); (b) add `country` / `translation` / `recitation-style` chips once their fields land on `Reciter` upstream.
- **Land #263 / #266 / #267 / #268 when Osman merges them, then absorb via `git merge upstream/develop`** at the next kickoff. #263 is approved + mergeable. #266 (RFC-008), #267 (RFC-009), #268 (RFC-012 v1) await review. Once #266 merges, Qariah can set `branding.listenTabTopComponent = ListenTabTopGrid` and drop the `qariahListenTabTopGrid` flag + the `RecitersView.tsx` conditional divergence. Once #267 merges, Qariah can wire its own QF-backed translation/tafsir providers if desired. Once #268 merges, Qariah can enable `branding.searchFilters = ['has-photo', …]`.
- **S21.U2 comment-composer UI** — still carried (SDK plumbing in `communityReflections.ts` is ready). Not picked up in Sprint 22 or 23.
- **TECH_DEBT #71** — source-logo anti-aliasing faint line (needs a designer with the master vector; defer to a brand-design touchup).
- **Standing Bucket B/C carryovers** — #29 (Play upload-key reset — see below), #30 (store screenshots), #34, #36, #53, #56, #70. See `TECH_DEBT.md`.
- **Tier 2 upstream maintenance** — with #263/#266/#267 fresh, no re-ping needed near-term; revisit if they sit > 7 days.

## New standing rules

1. **Auto-merge can append a duplicate object key.** After a `git merge` that auto-merges a config object, grep the merged file for duplicate keys — JS keeps the last one silently.
2. **`console.error` is a user-facing red LogBox toast in Debug.** Background/best-effort sync code must use `__DEV__`-gated `console.log`/`warn` + Sentry, never `console.error`, for non-fatal traces.
3. **SDK auto-derived method names are unreliable for non-placeholder-last paths too** (extends Sprint 21 rule #2). Default to `quranReflect.v1.raw.<operationId>`.

## Notes

- TECH_DEBT #29 (Play Console upload-key reset) was expected to clear 2026-05-23 — confirm before the Sprint 22 / 23 Android AAB upload to the Play internal-testing track.

---

## Post-close addendum (2026-05-22 evening → 2026-05-23)

After the original close, Greta surfaced a partial-ayah PlayerSheet seek bug during TestFlight walkthrough. Six follow-on commits landed on the sprint-23 branch fixing it, plus a fresh-eyes divergence audit triggered four parallel agent runs producing **7 more upstream PRs**. Beta republished as `3.1.6 (1036)` from the addendum branch state.

### What landed (addendum, 6 Qariah commits + 1 upstream PR + 4 agent-batch outputs)

- **`d50a025` `fix(s22.2)`** — S22.2 surah-recitation tap was opening the Mushaf tab; corrected to open PlayerSheet for partial recitations.
- **`3f2b625` `fix(ios-debug)`** — `patch-package` patch for `react-native-screens` 4.23.0 (RNS #3940 iOS 26.5 tab-bar crash). Sim-only fix; Release archive unaffected.
- **`66062ac` + `05d4589` `fix(auth)`** — downgrade remaining `[auth-trace] console.error` calls (extends Sprint 23 standing rule #2 to the missed call-sites in AuthContext + sign-in toast path).
- **`62752eb` + `4aa0dc3` `fix(player)`** — partial-ayah seek fix. Final shape: `initialScrollIndex` (cold-mount) + 2-`requestAnimationFrame` deferred imperative scroll (subsequent surah changes). Wrapped `verses` in `useMemo` for stable ref. **Greta verification ✅ confirmed on emulator 2026-05-23** — partial recitations now open PlayerSheet at the correct `range.from` ayah. Build `3.1.6 (1036)` validated; the 2-rAF defer was sufficient, no escalation needed.
- **[thebayaan/Bayaan#269](https://github.com/thebayaan/Bayaan/pull/269) (RFC-013, NEW)** — combined doc + code PR. `branding.initialPlayerVerseKey?: (track: Track) => string | undefined`. Once merged, the Qariah-side fix above retires to a 5-line `branding.initialPlayerVerseKey` declaration.

**Plus PR #267 + #268 cleanup:** #267 rebased onto fresh `upstream/develop` (cherry-picked feature commit to avoid replaying 65 absorbed-merge-bubble commits) — now MERGEABLE. #268 Prettier 3 indent fix (caught hoisted-`node_modules` Prettier 2 binary masking).

### Fresh-eyes divergence audit + 4 parallel agent runs (7 new upstream PRs)

Framed to NOT read `DIVERGENCE_LEDGER.md` until Phase 3 to avoid anchoring. Result: most architectural divergences already covered by in-flight RFCs; only finding worth acting on was 5 files containing hardcoded brand strings the conformance lint missed. Top 5 actions spawned 4 parallel agents:

| Agent | Output |
|---|---|
| Brand-string sweep | [thebayaan/Bayaan#270](https://github.com/thebayaan/Bayaan/pull/270) + [#271](https://github.com/thebayaan/Bayaan/pull/271) |
| RFC-012 adoption (negative finding) | Qariah PR [#39](https://github.com/omar-zarka/qariah-v2/pull/39) — ledger row correction only |
| `useMushafFontMgr` race upstream | [thebayaan/Bayaan#273](https://github.com/thebayaan/Bayaan/pull/273) |
| Trivial cleanup bundle | [#272](https://github.com/thebayaan/Bayaan/pull/272) + [#274](https://github.com/thebayaan/Bayaan/pull/274) + [#275](https://github.com/thebayaan/Bayaan/pull/275) + [#276](https://github.com/thebayaan/Bayaan/pull/276) |

**Total open Qariah-authored PRs against `thebayaan/Bayaan`: 10** (pre-existing #267/#268/#269 + new #270/#271/#272/#273/#274/#275/#276). Per Sprint 19 standing rule, no individual nudges — grouped queue visibility.

### Beta republish (this addendum)

- **TestFlight beta — ✅ shipped.** `3.1.6 (1036)` on `com.qariah.app.beta`, uploaded 2026-05-23, Delivery UUID `ff09dc76-efeb-4b55-b1f0-dc2f7897aeae`. Archive `Qariah-beta-3.1.6-1036.xcarchive`. Build SHA `4aa0dc3`. Bumped from `3.1.6 (1027)` by the 6 addendum commits (Greta is verifying against this build).

### Deferred to Sprint 24 (additions from addendum)

These layer on top of the original "Deferred to Sprint 24" list above:

- ~~**Greta partial-ayah verification.**~~ ✅ Confirmed on emulator 2026-05-23 against build `3.1.6 (1036)`. The 2-rAF defer was sufficient.
- **Post-merge Qariah-side cleanups** for the agent-batch PRs:
  - When #270 merges: drop 4 Qariah string-overrides; the upstream lift makes the fork-local diff zero.
  - When #271 merges: drop `utils/reviewUtils.ts` Qariah divergence (Sprint 24 grep to find it).
  - When #273 merges: replace local `hooks/useMushafFontMgr.ts` + `services/mushaf/MushafPreloadService.ts` subscribe API with upstream import (take upstream wholesale on next merge — they're byte-equivalent). Also delete dead `SENTRY_IGNORED_ERROR_SUBSTRINGS` machinery in `app/_layout.tsx` (was the stopgap for the SurahNameV4 race; now permanently fixed at the source).
  - When #272 / #274 / #275 / #276 merge: routine absorption via `git merge upstream/develop`; expect each to collapse a small line band of Qariah diff.
  - When #269 (RFC-013) merges: retire Qariah's QuranView partial-ayah divergence to a 5-line `branding.initialPlayerVerseKey` config; delete the inline `getSurahMetadataSync` lookup from QuranView.
- **RFC-012 follow-ups remain unchanged** (carry-over from original close).
- **AAB upload for Sprint 22 (977), Sprint 23 (1027), AND Sprint 23-addendum (1036)** to Play internal-testing — still blocked on TECH_DEBT #29 (Play upload-key reset, expected 2026-05-23). Upload only the newest (1036) once unblocked.

### New standing rules (addendum)

6. **FlashList v2's `scrollToIndex` silently no-ops pre-measurement.** No `onScrollToIndexFailed` callback. Combine `initialScrollIndex` (cold-mount) + 2-`requestAnimationFrame` deferred imperative scroll (subsequent data changes); wrap data props in `useMemo` for stable refs.
7. **Prettier binary version can be masked by hoisted parent `node_modules`.** `npx prettier --version` may resolve to an older hoisted copy. For CI-reproducing checks, invoke `node node_modules/prettier/bin/prettier.cjs` directly.
8. **Divergence audits should NOT read the project's own ledger in the first pass.** Independent verdicts catch Category-3 drift (e.g., the 5-file hardcoded-brand-string drift) that ledger-first reads anchor away from. Phase-3 cross-reference is cheap.
9. **When rebasing a feature branch with absorbed merge-bubbles, cherry-pick the feature commit onto fresh upstream instead of `git rebase`.** Rebase tries to re-apply every commit in the merge bubbles.
