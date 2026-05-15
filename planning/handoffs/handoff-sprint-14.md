# Sprint 14 Handoff — Curation finalization + Listen-tab top reshape + tech-debt sweep

**Close date:** 2026-05-15
**Branch shipped:** PR #16 + 2 cherry-picked follow-ons (round-2 visual fixes, round-3 user-feedback) → all on `qariah-main`
**Worktree:** `~/claude/qariah-v2-sprint-14` (to be cleaned up post-merge)
**Plan / retro:** [`planning/sprint-14-plan.md`](../sprint-14-plan.md) + [`planning/retro-sprint-14.md`](../retro-sprint-14.md)

---

## TL;DR

- Listen-tab top now renders 3 tiles: stacked **Reciter** + **Surah** pills (left, equal-sized) + tall **Shuffle** pill (right, narrow). Replaces Sprint 13's stacked banners + Explore-by-Surah row.
- Curation CSV applied — country populated for all 67 reciters, bio_en for ~58, paradise=8, honored=5. Browse-by-Country row populates with country code monogram badges (e.g. `EG`, `MA`, `PK`) instead of the previous globe emoji.
- 4 missing translation/regular reciters added — Maryam from Elgo Academy, Ameera Al-Mutawakil, Hayrunnisa Yengilmes, Elizaveta Skulskaia. Catalog grew 63 → 67. Audio still serves from legacy Wasabi via api-v3-direct rewayat (R2 mirror is TECH_DEBT #61).
- Rewayah cards now render large Arabic calligraphy in ScheherazadeNew-Bold as the visual focal point.
- Tap a country → filtered reciter list. Tap a surah from Listen-tab → filtered reciter list. Both verified end-to-end on iOS sim.
- 5 tech-debt rows resolved: #5, #27, #28, #35 (39 → 0 ESLint findings + rule flipped to `'error'`), #55 (migrationShim deletion).
- Surahs of the Prophets curated playlist expanded to 14 surahs (added Al-A'raf).

---

## Carry-forward standing rules (Sprint 14 additions)

- **Catalog data path is two-stage.** Whenever `assets/data/catalog.json` is rewritten locally, `scripts/upload-catalog.mjs` MUST run + `DATA_VERSION` MUST bump in `services/dataService.ts` to invalidate AsyncStorage caches. Round-1 country-row bug was 100% this. Codified in `CONTRIBUTING-QARIAH.md` release checklist.
- **`expo-router` Stack.Screen registry needs an entry per route file** to override the default native header. Without an entry, the header shows the route filename. Round-3 #4 bug was this.
- **Auto-merge wins races against late commits.** If a PR has auto-merge enabled, late commits race the merge. Verify PR is still open BEFORE pushing follow-on commits, or push to a fresh branch instead. Round-3 cherry-pick recovery was needed because the round-3 commit landed in the deleted branch's reflog only.

---

## What's left to do (post-merge, user-paced)

### Audio mirror for the 4 newly-added reciters (TECH_DEBT #61)

The 4 new entries — Maryam from Elgo Academy, Ameera Al-Mutawakil, Hayrunnisa Yengilmes, Elizaveta Skulskaia — currently have rewayat with `server` URLs pointing at the legacy `qariahaudio.s3.us-east-1.wasabisys.com` origin (the api-v3 source). Tapping a recitation should work (the legacy origin is still live) but the audio path is not Qariah-clean.

To fix:
1. Mirror their MP3s into R2 under `reciters/{slug}/{narration}/{NNN}.mp3` (~212 audio files: 114 + 56 + 25 + 17).
2. Rewrite the catalog's per-rewayat `server` to `https://new.qariah-storage.xyz/reciters/{slug}/{narration}`.
3. Re-upload catalog.json to R2.

A new sprint or a one-off task. Pattern is identical to Sprint 5's backfill (1,301 files); use `scripts/migrate-v3-to-r2.ts` with the new reciter IDs.

### Proper SVG country silhouettes (TECH_DEBT #60)

The current 2-letter ISO monogram is the ship-now interim per Sprint 14 round-2 user feedback. The user explicitly asked for outline/silhouette earlier — that's a multi-hour curation task (vendor SVG paths for ~25 countries). Defer until product-design says it's the priority again.

### Bio rendering UI (TECH_DEBT #57)

`Reciter.bio_en` is populated for 58/63 reciters but no UI renders it. ReciterProfile is the obvious surface (header subtitle? expandable section?). Pair with TECH_DEBT #38 (Translations destination).

### Translations row destination (TECH_DEBT #38)

Now that 3 reciters carry `Reciter.translation` (Spanish / English / Russian), a "Translations" Listen-tab row that surfaces them by language tag is finally implementable. Needs a UX call: per-language surface, or one combined row?

### Boot-gate finalization

- iOS sim — done as part of close, user verified all 3 rounds of feedback end-to-end.
- Android real-device verification — deferred (matches Sprint 13 pattern). Run before next TestFlight cycle.

### Upstream PR candidates (post-merge)

- **TECH_DEBT #27 + #28 paired upstream PR** — `scripts/ios-archive.sh` `command -v xcpretty` check + `DEVELOPMENT_TEAM` xcodebuild override. Both generic; near-zero risk goodwill PRs.
- **TECH_DEBT #45 Java 21 chore PR** — pending from Sprint 13.
- **TECH_DEBT #54 XF-NNN RFC** — `branding.homeRowOrder` config seam.
- **TECH_DEBT #59 XF-NNN RFC** — `branding.listenTabTopComponent` (pairs with #54).

---

## Deferred / not in Sprint 14

- D2 Cloudflare Worker (server-side sync). Trigger to reconsider: a sync complaint, or the 12-month mark since v1-migration JSONs.
- B3 dual-player RFC (TECH_DEBT #49).
- TECH_DEBT #53 QF public client registration — owner-coordinated.

---

## Build state at close

- `tsc --noEmit` ✅ COMPLETELY CLEAN.
- `eslint .` 833 errors (2 below the ESLint sub-agent's 835 baseline; net improvement).
- `react/no-unused-prop-types` rule now enforced as `'error'`.
- Branding-conformance lint ✅ GREEN.
- iOS sim ✅ verified end-to-end across 3 rounds of feedback.
- Android — deferred to next-build window.
- TestFlight 3.1.2 — uploaded via `scripts/ios-archive.sh --upload`. Delivery UUID populated post-upload.

---

## Files of interest (Sprint 14 entry points for next session)

- `components/RecitersView.tsx` — Listen-tab row order. ListenTabTopGrid is at the top; Sprint-13 Explore-by-Surah row is gone.
- `components/hero/ListenTabTopGrid.tsx` (NEW) — composes the 3-tile top.
- `components/hero/SurahPill.tsx` (NEW) — Surah pill (left bottom).
- `components/cards/CountryCard.tsx` — country code monogram badge.
- `components/cards/RewayatCard.tsx` — Arabic calligraphy as the visual.
- `data/rewayatArabic.ts` (NEW) — qira'at student → Arabic name lookup.
- `data/countryISO.ts` (NEW) — country slug → ISO 3166 alpha-2 code.
- `scripts/apply-reciter-metadata.ts` (NEW) — supersedes `apply-sprint-13-curation.ts`.
- `scripts/add-missing-reciters.mjs` (NEW) — one-off importer for translation reciters api-v3 drops.
- `planning/reciter-metadata.csv` — canonical curation data.
- `services/dataService.ts` — `DATA_VERSION` bumped to `'6'` for the 4 new reciters.
- `app/(tabs)/(a.home)/_layout.tsx` — added `browse-all-surahs` Stack.Screen entry.
- `components/browse/BrowseSurahs.tsx` — added `forceBrowseAll` prop.
- `components/browse/BrowseReciters.tsx` — added `country` filter prop.
- `data/systemPlaylists.ts` — Surahs of the Prophets +1 (Al-A'raf).
- `scripts/ios-archive.sh` — `command -v xcpretty` + `DEVELOPMENT_TEAM` override.
- `services/userState/migrationShim.ts` — DELETED (TECH_DEBT #55).

For the wider repo charter, hard rules, and prior-sprint context, read `CLAUDE.md` first.
