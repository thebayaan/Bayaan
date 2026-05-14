# Sprint 13 Retro — Listen Tab Redesign + Sprint 11 Polish

**Sprint:** 13
**Kickoff:** 2026-05-13
**Close:** 2026-05-13 (same-day)
**Worktree:** `~/claude/qariah-v2-sprint-13` on branch `sprint-13-qariah-listen-tab`
**Plan:** [`planning/sprint-13-plan.md`](./sprint-13-plan.md)
**Headline:** **10-row curated Listen tab + thinner reciter-face banner + Sprint 11 polish trio resolved, all in 1 PR via 2 parallel worktree agents + 1 code-review agent + inline drive-through.**

---

## What shipped

### S13.1 — Listen tab row reorder (Agent A — worktree)

`components/RecitersView.tsx` rewrite (+278/-111). New order:

1. Continue Listening
2. Explore by Surah ← **NEW** — inline horizontal `FlatList` of `SurahCard` w/ `mushafLink={true}`. Capped at 30 surahs. Agent A picked the inline-FlatList route rather than polluting `Section`'s union type with a one-off surah variant.
3. Explore by Rewaya ← renamed from "Explore by Rewayah"
4. Explore by Country ← reveal-when-`qariahCountryRow`-flips (CSV curation pending)
5. Translations ← stays hidden in this sprint (TECH_DEBT #38 unresolved)
6. Honored Reciters ← **NEW** — empty until curation CSV lands
7. Paradise Reciters ← **NEW** — same pattern
8. Newly Added ← **NEW** — `Reciter.date` within last 30 days; empty today (no recent catalog additions)
9. Full Recording ← **NEW** — rewayat covering all 114 surahs; 2 reciters today (Hajjah Maria Ulfah, Zaynab Talha)
10. Your Favorites
11. Trending This Week

6 hidden rows (still in code, flag-gated `false`): "Most Played by You" (flipped from Sprint-8-default-true), "New to Quran? Start Here", "Featured Reciters", "Your Playlists", "Best for Tajweed", "Best for Memorization", "From your Collection".

### S13.2 — Banner refresh (Agent B — worktree)

`components/hero/BrowseAllHero.tsx` + `RandomRecitationHero.tsx` (+81/-45). Top banner height 150 → `moderateScale(75)`. New face-collage rendering branch threads an optional `imageUrls?: string[]` arg through `generateColumnTiles` → `TileColumn` → per-tile renderer. When `qariahReciterFaceCollage=true` and `RECITERS` is populated, tiles render `<Image>` from `expo-image` (cachePolicy `memory-disk`) inside the existing opacity-dimmed wrapper. Deterministic indexing `imageUrls[(i*7 + colIndex*3) % imageUrls.length]` — varied but reproducible. Flag-off OR empty-catalog → falls back to colored mosaic.

Second banner copy collapsed from 6 `COPY_VARIANTS` cycles to literal "Shuffle" (no subtitle). `COPY_VARIANTS` array left in `random-recitation/types.ts` per fork-discipline.

### S13.3 — Sprint 11 polish trio (inline)

- **#50** — `services/userState/migrationShim.ts` body tombstoned. `MIGRATION_FLAG_KEY` + `runMigrationShimIfNeeded` kept as a no-op for backwards-compat. `UserStateContext.tsx` no longer invokes. Saves ~1 round-trip on every authenticated mount.
- **#51** — Module-level cache in `services/userState/qfUserInfo.ts` keyed by access token. `clearQfUserInfoCache()` exported; `AuthContext.signOut` dynamic-imports + clears it. Settings tab focus no longer fires `/userinfo` per navigation.
- **#52** — New `useFavoriteRecitersStore.addFavoriteRecitersBatch(reciters[])`: single `set()` collapsing all adds + ONE `enqueueFavoritesSync` at the end. `mergeV1IntoLocalStores` switched to it. N enqueues → 1.

### S13.4 — Java 21 in `npm run android` (inline, TECH_DEBT #45)

`package.json` `"android"` now runs `JAVA_HOME=$(/usr/libexec/java_home -v 21 ...) PATH=$JAVA_HOME/bin:$PATH expo run:android`. Mirrors the `"ios"` script's `LANG/LC_ALL` pattern. Linux fallback to existing `$JAVA_HOME`. Bayaan upstream goodwill PR candidate.

### S13.5 — Curation CSV scaffold (inline)

`planning/sprint-13-reciter-curation.csv` — 63 reciters × `{slug, name, date, country, honored, paradise, notes}`. Generated alphabetically by reciter name. `scripts/apply-sprint-13-curation.ts` reads it back (CSV parser handles `#`-prefixed comment lines + quoted fields), writes `country` into `catalog.json`, fills the empty `HONORED_RECITER_NAMES` + `PARADISE_RECITER_NAMES` arrays in `data/reciterCollections.ts`. Idempotent.

### Code-review-driven fixes (inline)

The `feature-dev:code-reviewer` agent caught 2 should-fix items:

- **`v1Restore.ts:228`** — `result.recitationsSkippedNoSlug++` was wrong for the `surahNumber === null` branch (slug IS present there; surah is the missing field). Added new `recitationsSkippedNoSurah` counter; bumped that instead. **Pre-existing Sprint 11 bug** caught while reviewing Sprint 13 changes.
- **`RecitersView.tsx:738`** — new Explore-by-Surah inline `FlatList` lacked `getItemLayout`. Added: `SurahCard` is fixed-width `moderateScale(120)` + the section's `moderateScale(8)` gap. Matches the pattern of every other horizontal list in the file.

Reviewer also flagged one nit (unused `AsyncStorage` import in the tombstoned migrationShim) — captured as TECH_DEBT #55, file slated for eventual deletion anyway.

---

## What went well

- **Parallel worktree agents finished in ~3–4 min each.** Both `RecitersView.tsx` (Agent A) and `hero/*.tsx` (Agent B) cherry-picked into the sprint branch with zero conflicts. The Phase 0 pre-commit (feature flags + reciterCollections stubs) was the critical enabler — both agents built on a stable base with no shared touch points.
- **Code-review agent flagged a real Sprint 11 bug.** Without that pass, the `recitationsSkippedNoSlug` mis-bucketing would have shipped two sprints in a row.
- **Phase 0 inline pre-work prevented config/featureFlags.ts merge conflicts** between the two parallel agents.
- **Comprehensive TECH_DEBT updates in one pass:** #45/#50/#51/#52 flipped to RESOLVED; #54/#55/#56 added for follow-up; ledger has a full Sprint 13 section.
- **CSV-handoff design** keeps the data-gathering off the critical path. The user fills the CSV asynchronously; everything else ships now.

## What we'd do differently

- **JSX comments and the branding-conformance comment-line regex.** Agent A's multi-line JSX comment had a prose continuation line without a `*` prefix, which doesn't match the workflow's `^[^:]+:[0-9]+:[[:space:]]*(//|/\*|\*/|\*([[:space:]]|$))` filter. The comment was caught locally, fixed with `* `-prefixed continuation lines, but it's the second sprint to hit this pattern (Sprint 6 hit a similar lint trip). **Standing rule (Sprint 13):** when writing multi-line JSX `{/* … */}` comments, prefix every continuation line with `* ` so the comment-line filter matches. The Sprint 6 comment-aware lint solved the simple case (single-line `//` and `*` block bodies); multi-line JSX prose is a third case.
- **The `addFavoriteRecitersBatch` design assumed Zustand's `set()` updater runs synchronously.** It does (per Zustand 4.x), but the implementation captures `added` in a closure that mutates outside the updater. Works correctly because of the sync invariant — but worth a note in the JSDoc if we ever upgrade Zustand. Not addressing this sprint; not a real bug today.
- **`Reciter.date` for "Newly Added" returns empty today** because the catalog's `date` field reflects QF api-v3's `created_at`, frozen between 2021-09 and 2024-11. The row will auto-populate as `scripts/generate-catalog.mjs` adds new reciters with current dates — but only if `created_at` gets refreshed on regen. Worth verifying when the next regen happens; the row might silently stay empty if the generator preserves the old `date` for existing reciters.

## Open questions for next sprint

- **Curation CSV turnaround** — once the user fills `country/honored/paradise`, run `npx tsx scripts/apply-sprint-13-curation.ts`. After import: flip `qariahCountryRow: false → true`, verify the Explore by Country / Honored Reciters / Paradise Reciters rows render. Should be ~15 min of post-CSV close-out work.
- **"Newly Added" empty state** — confirm the generator behavior. If `created_at` is preserved for existing reciters, we need a separate `added_at` field (or `last_updated`) that gets stamped on regen for new entries.
- **`qariahReciterFaceCollage` perf** — test on a low-end Android device. 280 `<Image>` tiles with `cachePolicy="memory-disk"` should be fine since `expo-image` dedupes by URL and the catalog has ~63 distinct URLs, but worth a sanity check.
- **D2 Cloudflare Worker** — still deferred. Next trigger to reconsider: a user complaint about cross-device sync, or the 12-month mark since v1-migration JSONs were published.
- **B3 dual-player RFC** — still deferred.
- **TECH_DEBT #38 Translations row** — needs a UX decision on destination route. Pair with a future translation curation effort.
- **TECH_DEBT #53 QF public client registration** — still owner-coordinated externally.

## Boot-gate

- `tsc --noEmit` ✅ COMPLETELY CLEAN throughout (after Phase 0, after Phase 2, after merging both agents, after review fixes).
- Branding-conformance ✅ GREEN (after the JSX-comment lint fix in `c96c807`).
- iOS sim launch verification — to run as part of this close-out's PR boot-gate.
- Android — deferred to post-merge real-device verification (matches Sprint 12 pattern).

## Sprint 13 commits on `sprint-13-qariah-listen-tab`

1. `bbaee30` — feat(s13.0): featureFlags + reciterCollections + CSV scaffold
2. `e652975` — fix(s13.3+s13.4): Sprint 11 polish trio + Java 21 in npm android
3. `a7ca869` — feat(s13.1): Listen tab row reorder + 5 new rows (Agent A)
4. `e65430d` — feat(s13.2): thinner top banner + reciter face collage + Shuffle copy (Agent B)
5. `c96c807` — chore(s13): reformat JSX comment to satisfy branding-conformance comment-line filter
6. + the review-fix commit (this batch) + the close-out docs commit (this batch)

## New standing rules (Sprint 13)

- **Multi-line JSX `{/* … */}` comments need `* `-prefixed continuation lines** so the branding-conformance comment-line filter matches them. Single-line `{/* foo */}` or `// foo` are already covered.
- **When sub-agents touch a shared config file** (`config/featureFlags.ts`, `data/reciterCollections.ts`, etc.), pre-commit the seam inline before dispatching. Phase 0 was the explicit version of this — pays off in zero cherry-pick conflicts.

---

**Total foreground:** ~2–3 hours (Phase 0 + Phase 2 + agent coordination + review + close-out docs).
**Sub-agent foreground:** 2 parallel feature agents (~3–4 min each), 1 code-review agent (~1 min).
