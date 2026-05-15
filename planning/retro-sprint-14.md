# Sprint 14 Retro — Curation finalization + Listen-tab top reshape + tech-debt sweep + 2 user-feedback rounds

**Closed:** 2026-05-15
**Worktree:** `~/claude/qariah-v2-sprint-14` (+ `~/claude/qariah-v2-sprint-14-eslint` parallel sub-agent)
**Branches:** `sprint-14-qariah-curation-listen-reshape` (PR #16, merged) + 2 follow-on commits cherry-picked direct to `qariah-main`
**Plan:** [`planning/sprint-14-plan.md`](./sprint-14-plan.md)

---

## What shipped

### Phase 1 — Original sprint scope (PR #16)

**S14.1 — Apply combined reciter metadata CSV.** Sprint 6 bios + Sprint 13 country/honored/paradise + Sprint 14 translation column. Catalog has country for all 63 reciters, bio_en for 58, paradise=8, country/translation rows ready for runtime. New `scripts/apply-reciter-metadata.ts` supersedes Sprint 13's curation script; both old script + old CSV deleted.

**S14.2 — Listen-tab top 3-tile grid.** Replaced stacked BrowseAllHero + RandomRecitationHero with `ListenTabTopGrid` (stacked Reciter + Surah pills left, tall Shuffle right). Drop the Sprint-13 Explore-by-Surah row — the new Surah pill replaces its entry point.

**S14.3 — Tech-debt sweep.** Resolved TECH_DEBT #5 (release checklist), #27 (xcpretty SIGPIPE), #28 (iOS team ID drift), #35 (39 → 0 ESLint findings + rule flipped to `'error'`), #55 (delete tombstoned migrationShim).

### Phase 2 — User-feedback round 1 (post-merge)

After cold-launch test, two issues:
- **Country row didn't render.** Live R2 catalog hadn't been re-uploaded after S14.1's local rewrite; `scripts/upload-catalog.mjs` pushed it; `DATA_VERSION` 4 → 5 invalidated stale AsyncStorage caches.
- **Shuffle pill too wide.** `flex: 1` → fixed `moderateScale(88)` so it fits "SHUFFLE" cleanly.

Three further visual asks:
- **Country click → filtered list.** `BrowseReciters` gains a `country` prop; route at `(a.home)/reciter/browse` threads the URL param through; filter slug-compares to `Reciter.country`.
- **Rewayah Arabic glyphs.** `RewayatCard` renders the rewayah's Arabic name in `ScheherazadeNew-Bold` as the visual focal point. Mapping in `data/rewayatArabic.ts` (17 entries covering all standard qira'at students); falls back to Latin transliteration for any unmapped name.
- **Country code badges.** `CountryCard` replaces the globe-emoji fallback with a stylized 2-letter ISO 3166 monogram badge in a bordered chip. Lookup in `data/countryISO.ts` covers all 25 catalog countries. Filed proper SVG silhouettes as TECH_DEBT for next sprint.

### Phase 3 — User-feedback round 2 (post-merge round 2)

Five fixes:
1. **Re-import metadata** with the user's updated CSV. Honored collection went 0 → 5 (Bara'a Mahfouz, Ruwaida, Sondos, Iman, Rawan); paradise unchanged at 8.
2. **4 missing reciters added** — Maryam from Elgo Academy (Spain, Spanish translation, 114 surahs), Ameera Al-Mutawakil (US, English translation, 56), Hayrunnisa Yengilmes (East Turkistan, Hafs, 25), Elizaveta Skulskaia (Russia, Russian translation, 17). All four were dropped by `generate-catalog.mjs` because their styles are translation-typed; new `scripts/add-missing-reciters.mjs` fetches from api-v3 by `_id`, builds catalog entries with `Reciter.translation` set on the 3 translation ones. Catalog 63 → 67. `DATA_VERSION` 5 → 6.
3. **Surahs of the Prophets expanded** to include Al-A'raf (id=7) — total now 14 surahs.
4. **browse-all-surahs fixed** — Stack.Screen entry hides the duplicate native header (was rendering above the custom Header); new `forceBrowseAll` prop on BrowseSurahs short-circuits the askEveryTime sheet so taps go straight to the filtered reciter list.
5. **Calligraphy cutoff fixed** — fontSize 28 → 24, `adjustsFontSizeToFit` + `minimumFontScale=0.6`, paddingHorizontal + width 100% so longer transliterations like السوسي / الدوري shrink gracefully.

## Pre-flight (kickoff)

- 37-commit upstream sync absorbed in `2b9eb31` (single conflict in `MushafSettingsContent.tsx`, branding string only).
- Divergence ledger reviewed; no blockers.

## Code-review-driven fixes

- **Sub-agent code review** (post-S14.3) flagged 3 issues. 2 were real and fixed in `ff47592`:
  - `apply-reciter-metadata.ts` rewrote `catalog.json` even on no-change runs → gated on counter > 0.
  - `SurahPill.tsx` used percentage strings for `left`/`top` on `<Text>` (undocumented RN behavior) → switched to `moderateScale` pixel positions.
  - 3rd flagged issue (regex fragility on `];`-containing names) was hypothetical-future-bug, filed for later.

## Standing rules added

- **Catalog data path is two-stage.** `assets/data/catalog.json` is the bundled fallback; runtime fetches from `branding.catalog.liveUrl` (R2). Whenever the local catalog is rewritten, `scripts/upload-catalog.mjs` MUST run + `DATA_VERSION` MUST bump to invalidate AsyncStorage caches. Round-1 country-row bug was 100% this. Add to release checklist.
- **`expo-router` Stack.Screen registry needs an entry per route file** to override the default native header. Without an entry the header shows the route filename ("browse-all-surahs"). Round-2 #4 bug was this.
- **Auto-merge wins races against late commits.** PR #16 was auto-merged before the round-3 commit was pushed; the local branch was reset, the round-3 commit lived only in reflog. Cherry-picked forward into `qariah-main`. Future rule: when pushing late commits to an already-open PR, verify PR is still open BEFORE pushing; if auto-merge is enabled, push to a follow-on branch instead.

## Deferred to Sprint 15+

- **TECH_DEBT #57** — `Reciter.bio_en` populated for 58/63 reciters but no UI renders it. Pair with #38 (Translations destination).
- **TECH_DEBT #58** — drop `qariahExploreBySurahRow` flag entirely (kept Sprint 14 as removal telegraph).
- **TECH_DEBT #59** — XF-NNN RFC for `branding.listenTabTopComponent` (pairs with #54).
- **TECH_DEBT #60 (NEW)** — proper SVG country silhouettes (currently 2-letter monograms).
- **TECH_DEBT #61 (NEW)** — audio mirror to R2 for the 4 newly-added reciters (currently serve from legacy Wasabi origin via api-v3-direct rewayat).
- **TECH_DEBT #62 (NEW)** — `apply-reciter-metadata.ts` regex fragility if a reciter name contains `];`. Hypothetical today.
- **TECH_DEBT #54** — XF-NNN RFC for `branding.homeRowOrder`.
- **TECH_DEBT #45** — Java 21 npm script chore PR upstream.
- **TECH_DEBT #27 + #28 paired upstream PR** — both are generic ios-archive.sh improvements.
- D2 Cloudflare Worker (still deferred; no sync complaints).
- B3 dual-player RFC (TECH_DEBT #49).
- TECH_DEBT #38 Translations row destination route.
- TECH_DEBT #53 QF public client registration (owner-coordinated).

## Boot-gate

- iOS sim 18.2 / iPhone 16 Pro: launched past splash, user verified the new top grid + country filter + rewayah glyphs end-to-end across rounds 1 + 2 of feedback.
- Android emulator: deferred (matches Sprint 13 pattern).
- TestFlight 3.1.2 build: shipped via `scripts/ios-archive.sh --upload`.
