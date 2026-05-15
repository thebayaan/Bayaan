# Sprint 14 Retro — Curation finalization + Listen-tab top reshape + tech-debt sweep

**Closed:** 2026-05-14
**Worktree:** `~/claude/qariah-v2-sprint-14` (+ `~/claude/qariah-v2-sprint-14-eslint` parallel sub-agent)
**Branch:** `sprint-14-qariah-curation-listen-reshape`
**Plan:** [`planning/sprint-14-plan.md`](./sprint-14-plan.md)
**Handoff:** [`planning/handoffs/handoff-sprint-14.md`](./handoffs/handoff-sprint-14.md)

---

## What shipped

### S14.1 — Apply combined reciter metadata CSV

- `Reciter` type extended with `bio_en?: string | null` and `translation?: string | null`.
- `scripts/apply-reciter-metadata.ts` (NEW) replaces Sprint 13's `apply-sprint-13-curation.ts`. New column order, idempotent, handles UTF-8 + Arabic names.
- Catalog: 63/63 country, 58/63 bio, 0/63 translation (placeholder column).
- Collections: 8 paradise (the رحمها الله reciters), 0 honored, 0 translation.
- `qariahCountryRow: false → true`. Honored / Translation rows auto-hide on empty data.

### S14.2 — Listen-tab top 3-tile grid

- New `components/hero/ListenTabTopGrid.tsx` — composes Reciter pill + Surah pill (stacked left, flex 2) + tall Shuffle pill (right, flex 1).
- New `components/hero/SurahPill.tsx` — 75pt-height tile with surah-glyph mosaic background, routes to `(a.home)/browse-all-surahs`.
- Reuses `BrowseAllHero` (Reciter pill, face mosaic) + `RandomRecitationHero` (Shuffle, height-overridden via `style` prop) unchanged.
- Drops the Sprint 13 standalone "Explore by Surah" home row + memo + `SURAHS`/`SurahCard`/`GRADIENT_COLORS` imports.
- Flag: `qariahListenTabTopGrid: true` (rollback safety valve). `qariahExploreBySurahRow: true → false` (telegraph removal for one sprint).
- H2 was already wired — `(a.home)/browse-all-surahs` route exists and uses `BrowseSurahs` which routes tap → `(a.home)/reciter/browse?surahId={n}` (filtered reciter list per surah).

### S14.3 — Tech-debt sweep

| # | Item | Resolution |
|---|---|---|
| #5 | iOS Keychain release-checklist | `CONTRIBUTING-QARIAH.md` "Release checklist" section codifies the `qariah.auth.v2.*` SecureStore key-prefix bump rule + 4 other release-time invariants |
| #27 | xcpretty SIGPIPE wastes 3 min/archive | `command -v xcpretty` check before pipe at both archive + export sites |
| #28 | iOS team ID drift in pbxproj | `DEVELOPMENT_TEAM=$APPLE_TEAM_ID` xcodebuild override on archive + export when env is set |
| #55 | Tombstoned `migrationShim.ts` | File fully deleted; `UserStateContext` import removed; `schema.ts` doc updated |
| #37 | `Reciter.country` empty across catalog | All 63 now populated via S14.1 |
| #35 | Remaining 39 ESLint findings | Sub-agent in parallel worktree (results below) |

### S14.4 — Boot-gate + ship

- TBD on close — fill in after iOS sim + Android emulator verify + TestFlight 3.1.2 upload.

## Pre-flight (kickoff)

- Upstream sync: 37 non-Qariah commits absorbed in `2b9eb31` (single conflict in `MushafSettingsContent.tsx`, branding string only — kept Qariah's `branding.appName` form).
- Divergence ledger reviewed; no blockers.

## Code-review-driven fixes

TBD — fill in after the parallel review sub-agent reports.

## Standing rules added

TBD — note any new patterns worth adding to CLAUDE.md hard rules.

## Deferred to Sprint 15+

- TECH_DEBT #57 — bio_en data is now populated for 58/63 reciters but no UI renders it. Pair with #38 (Translations destination) since both are profile-screen polish.
- TECH_DEBT #58 — drop `qariahExploreBySurahRow` flag entirely (kept this sprint as removal telegraph).
- TECH_DEBT #59 — XF-NNN RFC for `branding.listenTabTopComponent` (pairs with #54).
- TECH_DEBT #54 — XF-NNN RFC for `branding.homeRowOrder`.
- TECH_DEBT #45 — Java 21 npm script chore PR upstream.
- TECH_DEBT #27 + #28 paired upstream PR (both are generic ios-archive.sh improvements).
- D2 Cloudflare Worker (still deferred; no sync complaints).
- B3 dual-player RFC (TECH_DEBT #49).
- TECH_DEBT #38 Translations row destination route.
- TECH_DEBT #53 QF public client registration (owner-coordinated).

## Boot-gate

- TBD.
