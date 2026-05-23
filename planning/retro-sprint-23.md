# Retro — Sprint 23 (Upstream-RFC absorption + cold-start stabilization)

**Closed:** 2026-05-22 — single-session autonomous run.
**Branch:** `sprint-23-qariah-upstream-rfc-absorption` · PR [#38](https://github.com/omar-zarka/qariah-v2/pull/38)

## Headline

Absorbed the five Qariah-authored RFC PRs that merged upstream since Sprint 21, fixed the cold-start `postsRestore` red toast, retired the `qariahRecentPagesCarousel` flag in favour of the RFC-011 numeric config, cropped the XJ silhouette, and shipped four upstream PRs (#263 updated, #265 fixed, #266 + #267 NEW code-PRs).

## What landed

### Qariah-side (PR #38, 6 commits)
- **S23.1** — `git merge upstream/develop` absorbed #260 (`branding.homeRowConfig`), #245 (tsx-over-ts-node), #264/#262/#261 (RFC-011/009/008 docs). 8 conflicts hand-resolved. Caught + fixed an auto-merge bug: `branding.js` had ended up with **two** `homeRowConfig` keys (Qariah's + an auto-appended Bayaan default) — JS last-key-wins would have silently replaced Qariah's row order with Bayaan's. Also allowlisted `scripts/__tests__/` in branding-conformance — that CI gate had been **red on `qariah-main` since Sprint 21** (the upstream-absorbed `verify-version-sync.test.js` uses `ios/Bayaan/Info.plist` fixtures). Closed TECH_DEBT #40.
- **S23.2** — fixed the `[postsRestore] sync-error` red LogBox toast firing on every iOS cold launch. Two root causes: (a) `fetchAllMyPosts` called the auto-derived `quranReflect.v1.posts.myPosts` shape, which the SDK doesn't reliably expose for a non-placeholder-last path → switched to `raw.postsControllerGetLoggedinUserPosts`; (b) the sync-complete/sync-error traces used `console.error`, which red-boxes every Debug cold launch → downgraded to `__DEV__`-gated logs (Release observability stays via the caller's Sentry capture).
- **S23.3** — retired the `qariahRecentPagesCarousel` boolean flag → RFC-011 numeric `branding.continueReadingHistorySize` (5 = carousel, 1 = single hero), clamped [1,10]. New single-read-path helper `components/hero/continueReadingHistorySize.ts`. `MushafSessionStore` MAX_RECENT 5 → 10 to satisfy the full RFC range.
- **S23.4** — cropped the XJ (Xinjiang / East-Turkistan) silhouette viewBox to the path data's true bounding box via new `scripts/crop-xj-silhouette.ts` (TECH_DEBT #72).

### Upstream (4 PRs)
- **S23.5** — [#263](https://github.com/thebayaan/Bayaan/pull/263) (RFC-010) — merged `develop` in, resolved the `branding.d.ts` conflict with #260; now `MERGEABLE`.
- **S23.6** — [#265](https://github.com/thebayaan/Bayaan/pull/265) (RFC-012 doc) — fixed the two accuracy issues Osman flagged (non-existent `BrowseReciters` URL params; `Reciter.country`/`.translation` treated as existing fields).
- **S23.7** — [#266](https://github.com/thebayaan/Bayaan/pull/266) NEW — RFC-008 code-PR (`branding.listenTabTopComponent` slot).
- **S23.8** — [#267](https://github.com/thebayaan/Bayaan/pull/267) NEW — RFC-009 code-PR (`translationProvider` + `tafsirProvider` seams).
- **S23.9** — [#268](https://github.com/thebayaan/Bayaan/pull/268) NEW — RFC-012 code-PR v1 (`branding.searchFilters` + `has-photo` chip end-to-end). Re-evaluated after the user pushed back on the deferral: Osman's #265 review was accuracy fixes, not architectural objections, so the code-PR shape was clear enough to proceed. v1 scope: type contract + one exists-today dimension (`has-photo`) end-to-end. Migrating `rewaya`/`has-surah` to be array-driven, and adding the prerequisite-gated dimensions (`country` / `translation` / `recitation-style`), are explicitly deferred.

## What didn't land

- **S23.4 nuance** — the TECH_DEBT #72 premise ("renders in the upper-left ... inherits the full China viewBox") was partly mistaken: the source IS a Xinjiang-framed location map, and the silhouette already filled ~95% of its viewBox. The crop is still a real (if small) improvement — content was offset ~5% high; the crop re-centres it. Verified by rasterising with `@resvg/resvg-js`.
- **Migrating `rewaya` + `has-surah` to be array-driven** — currently both work as bespoke logic in `BrowseReciters` (teacher/student chip system + `surahId` prop). RFC-012's vision is lifting them into `branding.searchFilters`; #268's v1 stops short of that refactor to keep the shape PR small. Pick up once #268 lands.

## Boot-gate result

- `tsc --noEmit` ✅ clean throughout (Qariah + Bayaan trees).
- branding-conformance scan ✅ clean (and the CI gate is now un-blocked after 3 red sprints).
- verify-version-sync ✅ 27/27 unit tests green.
- iOS sim (iPhone 17 Pro) ✅ launched past splash; S23.2 verified live (postsRestore now a benign `WARN`, no red box).
- Android emulator (Pixel 7) ✅ — verified against the **Release APK** (versionCode 1027, signed). Boots to onboarding ("Welcome to Qariah"). The debug dev-client red-screened initially because the background Metro process exited with its wrapper script (stale-bundle artifact); the Release APK with bundled JS is the production-shape signal and is green. Standing rule added (see below).

## New standing rules

1. **Auto-merge can append a duplicate object key.** When `git merge` cleanly auto-merges a config object (`branding.js`) and both sides added the same key at different positions, you get two keys and JS silently keeps the last. Always grep the merged config for duplicate keys after an upstream merge.
2. **`console.error` is a user-facing red box in Debug.** RN's LogBox surfaces every `console.error` as a red toast. Background/best-effort sync code must not use `console.error` for non-fatal traces — use `__DEV__`-gated `console.log`/`warn` + Sentry for Release observability.
3. **SDK auto-derived method names are a guess for non-placeholder-last paths too.** Sprint 21 rule #2 covered placeholder-last shapes; Sprint 23 confirms `/v1/posts/my-posts` (non-placeholder last segment) also doesn't reliably resolve. Default to `raw.<operationId>` for any `quranReflect.v1.*` call.
4. **`topResumedActivity` is not a boot-gate signal — verify with a screencap or against the Release APK.** A foregrounded `MainActivity` will register as `topResumedActivity` even when the JS bundle red-screens at runtime init. The proper Android boot-gate is either (a) screencap the emulator and visually confirm the app rendered past splash, or (b) install the Release APK (bundled JS, no Metro dependency) — that one passes only if the production-shape build actually boots.
5. **Don't trust a debug dev-client boot when the Metro process exited with its wrapper.** Background-launched `npm run android` starts Metro as a child process; when the shell wrapper returns, Metro can die with it, leaving the dev-client to serve a stale cached bundle on next reload. Either keep Metro alive in the foreground for the duration of the boot-gate, or boot-gate against the Release APK instead.

## Deferred to Sprint 24

See `planning/handoffs/handoff-sprint-23.md`.

---

## Post-close addendum (2026-05-22 evening → 2026-05-23)

After the original close, Greta started TestFlight walkthrough of `3.1.6 (1027)` and surfaced a partial-ayah seek bug in the PlayerSheet — Hajar Boussaq's Al-Baqarah Warsh (partial recitation, range 197-286) opened the ayah list at ayah 1 instead of the range's start. Six follow-on commits landed on the sprint-23 branch in response, then a fresh-eyes architectural audit triggered four parallel agent runs that opened 7 more upstream PRs.

### Partial-ayah seek fix (6 commits)

- **`d50a025` `fix(s22.2)`** — S22.2 had been routing surah-recitation tap to the Mushaf tab, but the intent was always the PlayerSheet for partial recitations. Fixed.
- **`3f2b625` `fix(ios-debug)`** — `patch-package` patch for `react-native-screens` 4.23.0 covering RNS issue #3940 (iOS 26.5 tab-bar crash on first render). Sim-only; Release archive unaffected.
- **`66062ac` + `05d4589` `fix(auth)`** — downgraded the remaining `[auth-trace] console.error` calls in `AuthContext` (and one stray in the sign-in toast path) to `__DEV__`-gated logs. Same standing-rule #2 from the main sprint applied to two missed call-sites.
- **`62752eb` `fix(player)`** — first attempt at the seek fix: naive `scrollToIndex` in a `useEffect` triggered on surah change. **Did not work** — FlashList v2's `scrollToIndex` silently no-ops if called pre-measurement and has no `onScrollToIndexFailed` callback (unlike FlatList).
- **`4aa0dc3` `fix(player)`** — working version: combine **`initialScrollIndex` prop** (consumed at construction during the initial layout pass — handles cold-mount) **+ 2-`requestAnimationFrame` deferred imperative scroll** (lets FlashList lay out the new data prop before scrolling — handles subsequent surah changes). Wrapped `verses` in `useMemo` to give stable reference (incidentally cleared two pre-existing `react-hooks/exhaustive-deps` warnings).

**Greta verification:** ✅ **confirmed on emulator 2026-05-23.** Partial-ayah recitations now open the PlayerSheet at the correct `range.from` ayah on build `3.1.6 (1036)`. The 2-rAF defer was sufficient; no escalation to 3-rAF or `onLoad` callback needed. The empirical-not-principled `2` held; if a future regression surfaces, the next escalation step is documented.

### Osman PR queue resolution (Bayaan PRs #267 + #268)

While Greta was testing, addressed Osman's outstanding feedback on open Bayaan PRs from earlier sprints:

- **[thebayaan/Bayaan#267](https://github.com/thebayaan/Bayaan/pull/267) (RFC-009)** — needed rebase after #266 merged. Naive `git rebase` tried to re-apply 65 historical commits because the branch had absorbed-merge bubbles from prior `git merge develop` cycles. Aborted, cherry-picked the single feature commit `f8bc906` onto a fresh `upstream/develop` checkout, resolved the `config/branding.d.ts` conflict (keeping all four optional fields side-by-side: `catalogVersionEndpoint` + `listenTabTopComponent` + `translationProvider` + `tafsirProvider`). Now MERGEABLE.
- **[thebayaan/Bayaan#268](https://github.com/thebayaan/Bayaan/pull/268) (RFC-012 v1)** — Osman flagged a Prettier formatting nit. **Discovered Prettier-binary masking:** `npx prettier --version` returned `2.8.8` from a hoisted parent `node_modules`, even though local was `3.8.1`. Fixed by invoking `node node_modules/prettier/bin/prettier.cjs --write` directly. Indent on a nested ternary moved from 4-space (Prettier 2) to 6-space (Prettier 3).

### RFC-013 — combined doc + code PR opened

[thebayaan/Bayaan#269](https://github.com/thebayaan/Bayaan/pull/269) — `branding.initialPlayerVerseKey?: (track: Track) => string | undefined`. Follows the RFC-008 + RFC-011 + RFC-013-itself precedent of shipping the doc + code together when the shape is small and clearly opt-in. Once it merges, the Qariah-side QuranView partial-ayah fix (`4aa0dc3` above) retires to a 5-line `branding.initialPlayerVerseKey` declaration in `config/branding.ts`.

### Fresh-eyes divergence audit + 4 parallel agent runs

User requested an independent architectural review of Qariah vs Bayaan divergences, deliberately framed to avoid anchoring on `DIVERGENCE_LEDGER.md` until Phase 3. A general-purpose agent surveyed all 476 diverged files, bucketed them into categories A–F, deep-dived ~40 of the 146 bucket-E (architectural) files, formed independent verdicts, **then** cross-referenced against the ledger.

**Headline:** Most large divergences are already covered by in-flight RFCs (007/008/010/011/012/013) — discipline is sound. **Only finding worth acting on:** 5 files contain hardcoded "Qariah"/"Bayaan" string literals the conformance lint missed (passes because they read "Qariah", but they're the same shape of merge-conflict footgun the lint exists to prevent).

Top 5 ranked actions spawned 4 parallel agents (each in own git worktree per hard-rule #10):

| Agent | Action | Output |
|---|---|---|
| #1 | Brand-string sweep into `branding.appName` | [thebayaan/Bayaan#270](https://github.com/thebayaan/Bayaan/pull/270) (4 files, +9/−5) + [#271](https://github.com/thebayaan/Bayaan/pull/271) (`reviewUtils.ts` — used existing `branding.appSlug` so emitted `@Bayaan:hasRated` AsyncStorage key is byte-identical, zero migration risk) |
| #2 | Adopt RFC-012 in Qariah `BrowseReciters.tsx` | Clean negative finding — RFC-012 merged **doc-only** as #265; v1 code-PR is our own #268 (intentionally narrow: `has-photo` end-to-end). Qariah PR [#39](https://github.com/omar-zarka/qariah-v2/pull/39) updates ledger rows #414/#428/#429 with corrected trigger gates. |
| #3 | Upstream `useMushafFontMgr` race fix | [thebayaan/Bayaan#273](https://github.com/thebayaan/Bayaan/pull/273) — confirmed race exists upstream; 5 files +61/−45 |
| #4 | Bundled trivial cleanup PRs | [#272](https://github.com/thebayaan/Bayaan/pull/272) (SheetManager.hide await race) + [#274](https://github.com/thebayaan/Bayaan/pull/274) (BrowseGrid bottomInset) + [#275](https://github.com/thebayaan/Bayaan/pull/275) (`ListRenderItemInfo` type-narrowing across 5 files) + [#276](https://github.com/thebayaan/Bayaan/pull/276) (`paletteForKey` djb2 helper) |

**Tally:** 7 new upstream PRs + 1 Qariah-side ledger correction in one parallel batch. Plus pre-existing open: #267 (now MERGEABLE) + #268 + #269. **10 open Qariah-authored PRs against `thebayaan/Bayaan`.** Per the Sprint 19 standing rule on grouped pings, no individual nudges — Osman will see the queue.

### User feedback on audit accuracy

User pushed back on Agent #2's no-op conclusion: "I don't follow why we didn't need to make changes for rfc-012 — the idea was to have a more scalable filter view." Verified by grep against Qariah's actual Search tab (`SearchView.tsx`, `ExploreView.tsx`): **zero filter-chip UI**. Confirmed agent's reasoning was correct, but clarified the distinction in the response — Qariah's current divergences (S21.U1 result-row swap + country/translation URL params on BrowseReciters) are *extensions of the OLD hidden-filter anti-pattern* that RFC-012 wants to retire, not the composable-chip UX RFC-012 proposes to introduce. The composable-chip UX hasn't been built yet on either side; it's gated on #268 merging + field prerequisites (`Reciter.country`, `Reciter.translation`) landing upstream + more dims wired beyond `has-photo`. User accepted the read and decided to wait for the upstream PRs to merge rather than fast-tracking the build.

### New standing rules (post-close addendum)

These are additive to the 5 rules from the main sprint above:

6. **FlashList v2's `scrollToIndex` silently no-ops pre-measurement** — unlike FlatList, there's no `onScrollToIndexFailed` callback to recover from it. For imperative scroll-on-data-change, combine `initialScrollIndex` (consumed at construction, handles cold-mount) + 2-`requestAnimationFrame` deferred imperative scroll (handles subsequent data prop changes). Wrap data in `useMemo` to give stable references — a churning `verses = enhancedVersesBySurah[currentSurah] ?? []` re-renders the list on every parent tick.
7. **Prettier binary version can be masked by hoisted parent `node_modules`** — `npx prettier --version` may resolve to a hoisted older version even when local `node_modules/prettier/package.json` shows the newer one. Invoke `node node_modules/prettier/bin/prettier.cjs` directly to reproduce CI behavior. Caught when Osman's "Prettier nit" on PR #268 wouldn't reproduce locally via `npx`.
8. **For divergence audits, frame the agent's first pass to NOT read the project's own ledger.** Independent verdicts caught a Category-3 drift (5 hardcoded brand strings the lint missed because they read "Qariah" not "Bayaan") that wouldn't have surfaced in a ledger-first read. The Phase-3 cross-reference is cheap and turns a one-shot opinion into something triageable.
9. **When rebasing a feature branch that has absorbed merge-bubbles, cherry-pick the feature commit onto fresh upstream instead.** `git rebase upstream/develop` tries to re-apply every commit in the merge bubbles (65 of them in PR #267's case). Cherry-pick gives you just the feature delta + a clean rebase.

### Boot-gate result (post-close addendum)

- `tsc --noEmit` ✅ clean on every commit (4aa0dc3 verified).
- Branding-conformance lint ✅ clean — local grep flagged only pre-existing comments + the archived `packages/bayaan-*` directories + Quranic content references (`Tafsir Ahsanul Bayaan`). CI gate stays green.
- iOS Release archive ✅ — beta `3.1.6 (1036)` on `com.qariah.app.beta`, uploaded 2026-05-23. Delivery UUID `ff09dc76-efeb-4b55-b1f0-dc2f7897aeae`. Archive `Qariah-beta-3.1.6-1036.xcarchive`. Build SHA `4aa0dc3` (the partial-ayah seek fix commit).
- Greta sim verification ✅ **confirmed on emulator 2026-05-23** (build `3.1.6 (1036)`).
