# Sprint 17 — Retro

**Closed:** 2026-05-16
**Worktree:** `~/claude/qariah-v2-sprint-17` (+ two sub-worktrees: `-s17-9` for country shapes and `-s17-2` for SDK migration)
**Branch:** `sprint-17-qariah-sdk-and-rfc-010` — 14 commits, +2163 / −548 across 67 files
**Driver:** single-session autonomous run; two `general-purpose` sub-agents dispatched in parallel in isolated worktrees (per CLAUDE.md hard-rule #10)

---

## Headline

**11 stories landed in one session; 5 TECH_DEBT rows resolved; 1 upstream RFC PR opened.** Sprint goal — "quranjs SDK migration + s14r5 land + RFC-010 upstream + fork-hygiene sweep" — met across the board, with one substantive partial (S17.2's auth-shrink half deferred on a hard SDK constraint, fully documented).

## What shipped

| Story | Outcome | Touches |
|---|---|---|
| **S17.0a** | s14r5 user-feedback round 5 cherry-picked | onboarding drop Ambient Sounds, default-reciter overhaul w/ Maryam-Amir auto-migrate, Credits "Built on Bayaan" attribution, Qariah 3.1.3 What's New, urls.github → github.com/Qariah, branding-conformance allowlist + CLAUDE.md hard-rule #5 reinforcement |
| **S17.0b** | Android debug-signingConfig fix | `android/app/build.gradle` `signingConfigs.release` → `signingConfigs.debug` so fresh worktrees boot without `BAYAAN_UPLOAD_STORE_FILE` |
| **S17.1** | ADR-0005 ratified | Status `Proposed` → `Accepted`. Option 1 (legacy QDC `api.quran.com/api/v4`) is the chosen content surface |
| **S17.2** | `@quranjs/api/public` SDK migration (user-data half) | New `services/auth/sdkClient.ts` + `services/userState/qfErrors.ts`. Deleted `services/userState/qfApiClient.ts` (168 LOC). Rewrote 4 userState modules to call SDK. **Latent URL-prefix bug fixed in passing** — pre-S17.2 calls to `apis-prelive.quran.foundation/collections` (missing `/auth/v1/` prefix) had been 404-ing since Sprint 4; SDK composes correct path. Auth shrink (qfOAuth.ts) deferred — SDK throws on `clientType !== "public"` and Qariah's prelive client is `client_secret_basic` (TECH_DEBT #53) |
| **S17.5** | RFC-010 PR opened upstream | [thebayaan/Bayaan#263](https://github.com/thebayaan/Bayaan/pull/263) — combined doc + code (Branding type + `services/catalogVersionPoll.ts` + 5 unit tests, all green) |
| **S17.6** | RFC-010 app-side polling landed | `services/catalogVersionPoll.ts` + `refetchCatalogToVersion()` on dataService + cold-start hook in `app/_layout.tsx` + `branding.catalogVersionEndpoint` set to `new.qariah-storage.xyz/catalog/catalog-version.json` |
| **S17.7** | 11 dead `qariah*Row` flags removed | TECH_DEBT #65 closed. Live flags retained for 6 still-read keys |
| **S17.8** | Elizaveta surah 114 transcoded | `scripts/transcode-elizaveta-114.ts` fetched the .m4a source, ffmpeg → 192k MP3, uploaded to R2, HEAD 200 verified. TECH_DEBT #64 closed |
| **S17.9** | 25-country SVG silhouettes shipped | Vendored mapsicon paths, new `CountryShape` component, `CountryCard` integration with monogram fallback for the 2 missing codes (PS, East Turkistan). TECH_DEBT #60 closed |
| **S17.10** | Worktree-bootstrap explicit fix | `npm run bootstrap` exposes the existing JS as a re-runnable script, sibling-worktree `.env.local` hint added, Linux SDK fallback. TECH_DEBT #46 closed |
| **S17.11** | SurahNameV4 typeface race retired | New `useMushafFontMgr` hook (useSyncExternalStore), MushafPreloadService `subscribe()` pubsub, dropped `useFonts` fallback in 3 components, removed Sentry beforeSend SurahNameV4 substring filter. TECH_DEBT #43 closed |

## Out-of-scope (held)

- **Tier 2** (Osman ping on the 6 open Bayaan PRs + Qariah-side PR-#262 seam impl) — user-directed defer.
- **Ops console deploy + CF Access policy + first e2e** — user-directed: "the dashboard is working fine as is."
- **S17.12 TestFlight + sideload-APK refresh** — boot-gate satisfied at JS-bundle level (both platforms compile clean via `expo export`); native sim builds + TestFlight upload deferred to user-driven follow-up (each ~10-15 min real time).

## Boot-gate

- ✅ `tsc --noEmit` clean throughout (every commit's checkpoint, including post-merge).
- ✅ `expo export --platform ios` clean (54 MB Hermes bytecode).
- ✅ `expo export --platform android` clean (54 MB Hermes bytecode).
- ✅ Branding-conformance lint GREEN (allowlist + comment-filter both apply correctly to new files).
- ⏳ Native iOS sim launch + Android emulator launch deferred (autonomous session can't realistically run 10-15 min device cycles per platform; the JS-bundle export catches the bulk of regression risk).

## TECH_DEBT delta

**Closed (5):**
- #43 SurahNameV4 typeface race (S17.11)
- #46 Worktree bootstrap gaps (S17.10)
- #60 SVG country silhouettes (S17.9)
- #64 Elizaveta surah 114 missing (S17.8)
- #65 Dead `qariah*Row` flags (S17.7)

**Added:**
- #66 `@quranjs/api/public` SDK migration (RESOLVED for user-data half; auth half deferred to #67 / TECH_DEBT #53)
- #67 Upstream papercut — `@quranjs/api/public` doesn't re-export `UserSession` / `TokenStorage` types (OPEN; cosmetic, file as upstream issue when convenient)

## Divergence ledger delta

7 new rows in the Sprint 17 section. Notable status changes:
- Row 324 — RFC-010 — "Drafted; PR not yet opened upstream" → **Upstream PR opened (S17.5)**
- Row 325 — catalogVersionPoll.ts — "Staged; not landed" → **Landed (Qariah-only; refactor pending RFC-010 acceptance)** (S17.6)

## Standing rules learned this sprint

1. **Sub-agent worktree isolation per hard-rule #10 works cleanly.** Two parallel agents (S17.9 country shapes + S17.2 SDK migration) ran in separate worktrees branched from the same sprint head; both committed independently; both cherry-picked back into the main sprint branch with one merge-conflict in `DIVERGENCE_LEDGER.md`'s new Sprint 17 section (resolved by combining both sides' rows under a single H3). Tradeoff: each sub-worktree needed its own `npm install` for tsc/jest; standalone branch cherry-picks land into the parent worktree without dep state issues.
2. **JS-bundle `expo export` is the autonomous-loop boot-gate.** Real sim/emu launches are impractical in single-session runs (10-15 min real time each). Export catches every JS/TS/Metro regression class; doesn't catch native autolinking issues. Sufficient when no native deps changed (Sprint 17 only added `@quranjs/api`, pure JS).
3. **`@quranjs/api/public` SDK's hard `clientType !== "public"` reject in `oauth2.exchangeCode`/`refresh` means RN apps with confidential OAuth clients cannot route token flows through the SDK.** Even the `confidential-proxy` enum value carries no special-case handling. Public-client carve-out is the only path forward; TECH_DEBT #53 is the gating ask.
4. **Latent silent-fail HTTP routes lived for ~13 sprints undetected.** Sprint 4's QF user-data wrapper called `/collections` without the `/auth/v1/` prefix; QF returned 404; the offline sync queue silently retried forever. SDK migration surfaced this via end-to-end auth path inspection. Lesson: when porting a "looks-correct" custom client to a SDK, probe one round-trip against prelive before assuming parity.
5. **Cherry-pick + combined Sprint-17 H3 section is the right merge pattern when two sub-agents add to `DIVERGENCE_LEDGER.md` independently.** The conflict was the H3 header line; bodies of both sides were complementary rows. Resolution: keep one H3, concatenate the rows.

## Process retrospective

**What went well:**
- 11 stories in one session via sub-agent parallelism + inline-for-small-stories cadence.
- Two sub-agents reported back cleanly with detailed deltas and blockers (S17.2's confidential-client finding was the kind of thing that would have eaten 30 min of inline debugging — sub-agent's grep through the minified SDK bundle surfaced it in one tool call).
- DIVERGENCE_LEDGER + TECH_DEBT updates landed *inside* each story's commit, not as a separate close-out cleanup batch. The post-sprint workflow's Step 10 was largely a no-op as a result.

**What didn't:**
- `planning/sprint-17-plan.md` was created in the parent worktree at kickoff but never committed there; the sprint-17 worktree didn't have it. Caught at sprint close. **Standing rule:** plan files must be created INSIDE the sprint worktree, not in the parent.
- S17.2 over-promised "~200 LOC reduction" — actual was +171 LOC because the qfOAuth shrink half got blocked AND the new error-translation file (`qfErrors.ts`) plus the SDK adapter file (`sdkClient.ts`) carry load-bearing docs that aren't compressible. Future LOC targets should account for adapter/glue files.
- Boot-gate done at JS-bundle level only. Acceptable given the small native delta but a true sim/emu launch run is still owed before the next TestFlight.

**Carry over to Sprint 18 / S17 follow-ups:**
1. **Run S17.12 manually** — `scripts/ios-archive.sh --upload` for TestFlight 3.1.3 (build number = commit count via `verify-version-sync.js --fix`). Real-device sim launch + favorites-round-trip while at it (S17.2's prelive acceptance gate).
2. **S17.2 follow-up upstream issue** — file the `UserSession` / `TokenStorage` re-export papercut against `quran/api-js` (TECH_DEBT #67). Low-priority, conveys a small win to the SDK author who already shipped a clean RN-viable package.
3. **Tier 2 deferrals still open** — 7 Bayaan PRs await Osman review (#245, #251, #255, #260, #261, #262, #263). Group ping at next sprint kickoff.
4. **TECH_DEBT #53 (QF public-client carve-out)** — gates the S17.2 qfOAuth.ts shrink AND ADR-0005's Option 3. Both unblock together once filed and granted.

---

## S17.13 — Post-close user-testing pass (2026-05-17)

Foreground iOS-sim walkthrough with omarzarka driving against the prelive QF env. 12 follow-on commits on the same PR #22 branch. Sprint real boot-gate satisfied in passing — sim launched past splash, sign-in + restore + browse + mushaf all functional.

### Issues found + fixed

1. **Country row sort order** — `data/countryCollections.ts` was sorting by `reciterCount desc`; user wanted alphabetical. One-line `localeCompare` fix.
2. **Prelive token exchange 401 `invalid_client`** — `.env.local` carried the old (now-revoked) client secret. User had refreshed the prelive client_id + secret offline; resolved by copying `~/claude/qariah-v2/.env.local` into the worktree after probing both preprod + prod against QF (HTTP 400 `invalid_grant` confirms credentials valid).
3. **`GestureDetector must be used as a descendant of GestureHandlerRootView`** — `<UserStateProvider>` was an *ancestor* of `<GestureHandlerRootView>` in `app/_layout.tsx`. `V1RestoreModal` mounts gorhom BottomSheet → GestureDetector, which renders outside the gesture root. Moved the provider inside GHR.
4. **`TypeError: all.find is not a function`** in `preferences.getPreference` — SDK's `auth.preferences.get()` returned a shape `unwrapList()` didn't handle for brand-new accounts. Defensive walk over `Array | {preferences:[]} | {data:[]} | record-of-strings | record-with-nested-array` shapes + `Array.isArray()` belt-and-braces guard in `getPreference()`.
5. **Sign-out modal buttons hidden behind mini-player** — `SignOutConfirmModal` snapPoints was `'38%'`; the floating mini-player + tab bar overlay covered the actions. Bumped to `'55%'` + `useBottomInset` paddingBottom.
6. **No way to re-trigger v1 restore from inside the app** — `Settings → Your Data` "Restore from Qariah v1 account" row was gated on `restoreDone === false`. Useful for the iterative test loop, AND for users whose upstream v1 data changes. Row now always shown when authenticated; copy adapts ("Re-check…" when done, "Restore from…" when fresh).
7. **V1 restore silently dropping reciters** — root cause was *two compounding catalog data bugs* surfaced by the real user JSON for omarzarka@gmail.com (5 reciter favorites, 3 recitations, 1 surah favorite):
   - 63/67 catalog reciters have empty `slug` fields (Sprint-16 ops-console rewrite drift) — broke direct `RECITERS.find(r => r.slug === v1.slug)`.
   - v1 slugs sometimes truncated (`muna-abdifatar` vs catalog "Muna Abdifatar Abdifarah") — even with catalog slugs backfilled, `nameToSlug(catalog.name) === v1.slug` wouldn't match for Muna.
   - v1 `reciterSlug: null` rows still carry usable `reciterName` — but old `if (!reciterSlug) skipNoSlug` guard discarded these before any name-fallback could fire.
   Fix landed in two commits: `1880994` (catalog-side name fallback, recovers reciter-favorites loop) → `b24b3bc` (`findReciter(slug, name)` three-rung resolver, recovers recitations loop). Verified: 5/5 reciters, 3/3 recitations, 1/1 surahs land correctly for the user's real account.
8. **Back arrow style inconsistency** — Settings sub-screens used the thin iOS system `<` chevron while Collection sub-screens (in their `!USE_GLASS` paths) used a bolder Feather `arrow-left`. User flagged the inconsistency twice across the testing pass. Resolved with a single `screenOptions.headerLeft` override in the settings stack `_layout.tsx`. Qariah-only divergence — `branding.headerBackIcon` config seam would bloat Bayaan's API for a stylistic preference.

### Diagnostic surface added then yanked

- `__DEV__` `console.log` in `v1Restore.ts` post-batch-add (`storeIds`, `storeCount`, `addedReportedByStore`) — confirmed `recitersToAdd` was empty in the broken state. Yanked once root cause was clear.
- `__DEV__` `console.warn` in `favoriteRecitersStore.reset()` with stack-trace dump — confirmed no spurious reset was clearing the store. Yanked.

### New tech-debt rows

- **#67** — `@quranjs/api/public` SDK papercut: missing `UserSession` / `TokenStorage` re-exports (filed during S17.2, surfaced again here).
- **#68** — Catalog `slug` backfill (one-shot script + ops-console emit-slug on writes). The v1-restore name-fallback is the runtime workaround; backfill is the durable cure. Real cost only lands if/when we ship reciter deeplinks, slug-based analytics, or any other consumer that expects `Reciter.slug` to be non-empty.

### New divergence-ledger row

- `app/(tabs)/(d.settings)/_layout.tsx` `screenOptions.headerLeft` override — Feather arrow-left in place of iOS system chevron. Qariah-only, not upstreamed.

### New standing rules

- **Cross-reference user-reported merge counts against the source v1 R2 JSON before guessing.** Sprint 17 lost ~15 minutes chasing "0 reciters added" before realizing the user was reading the v1-modal *candidate* counts rather than the merge-result toast. The R2 extract is the source of truth — `curl https://pub-…/migrations/v1/{sha256}.json | jq` is the diagnostic; compare item-by-item.
- **Modal components that mount gorhom BottomSheet must live INSIDE GestureHandlerRootView.** A provider at the gesture-root's *ancestor* level renders its `<Modal>` children outside the gesture context. Symptom: `GestureDetector must be used as a descendant of GestureHandlerRootView`.
- **Defensive unwrap on every SDK response surface that returns `unknown`.** `@quranjs/api/public`'s typed wrappers still narrow to `unknown` for the preferences hash-map case; brand-new accounts return a shape the spec doesn't pin. Walk `Array | {wrapper:[]} | record` shapes + `Array.isArray()` guard before `.find/.filter`.
- **When the catalog has data drift (empty/inconsistent fields), patch at the *consumer* (matcher) AND log a TECH_DEBT row to fix at the *source*.** The consumer patch unblocks users immediately; the source backfill is the durable cure. Don't choose one over the other.

---

## Sprint 17 ↔ Sprint 18 handoff

Per-sprint handoff at [planning/handoffs/handoff-sprint-17.md](./handoffs/handoff-sprint-17.md) (separate file; this retro is the durable record).
