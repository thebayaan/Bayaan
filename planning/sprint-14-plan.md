# Sprint 14 — Curation finalization + Listen-tab top reshape + tech-debt sweep

**Kicked off:** 2026-05-14
**Worktree:** `~/claude/qariah-v2-sprint-14`
**Branch:** `sprint-14-qariah-curation-listen-reshape`
**Base:** `qariah-main` post-upstream-sync (`2b9eb31`)

---

## Goal

Land Sprint 13's leftover curation, redesign the Listen-tab top per Mod 1 + Mod 2, and clear five tech-debt rows. Ship to TestFlight 3.1.2.

## Pre-flight (done at kickoff)

- ✅ Upstream sync absorbed (37 non-Qariah commits) — single conflict in `MushafSettingsContent.tsx` was a branding string (kept Qariah's `branding.appName` form). Pushed as `2b9eb31`.
- ✅ Divergence ledger reviewed — no blockers.
- ✅ No open Qariah PRs, no pending sync PRs.

## Stories

### S14.1 — Apply curation CSV + light up gated rows

**Inputs:** `~/claude/qariah-v2-feedback/not-addressed/reciter-metadata - Sheet1.csv` — 63 rows, headers: `slug,name,image_url,date,recitations_count,bio_en,country,paradise,honored,translation`.

**Notable CSV findings:**
- `bio_en` populated for ~55/63 (Sprint 6's deferred bio data finally back).
- `country` populated for all 63 → Browse-by-Country row will fully light.
- `paradise: TRUE` for 7 rows (the رحمها الله deceased reciters).
- `honored` blank for all 63 → row auto-hides.
- `translation` blank for all 63 → row auto-hides; flag stays on.

**Work:**
- Update `scripts/apply-sprint-13-curation.ts` for the new column order + new fields. Rename to `scripts/apply-reciter-metadata.ts` to drop the sprint-13 implication.
- Extend `Reciter` type in `data/reciterData.ts` with `bio_en?: string | null` and `translation?: string | null`.
- Write `bio_en`, `country`, `translation` into `assets/data/catalog.json`.
- Replace `HONORED_RECITER_NAMES`, `PARADISE_RECITER_NAMES` arrays in `data/reciterCollections.ts`.
- Add `getRecitersByTranslation(slug: string)` selector + `TRANSLATION_RECITER_NAMES` Map.
- Flip `qariahCountryRow: false → true` in `config/featureFlags.ts`.
- Render Translations row in `RecitersView.tsx` (auto-hides on empty data; flag on so it lights when data lands).
- Investigate `scripts/generate-catalog.mjs` `Reciter.date` stamping behavior for new entries; doc finding in retro.
- **Out of scope:** bio rendering UI in `ReciterProfile`. Data lands; render in Sprint 15+.

**Acceptance:**
- `assets/data/catalog.json` shows `country` populated for all 63 reciters and `bio_en` for ~55. Diff is reviewed before commit.
- Browse-by-Country row renders in Listen tab on iOS sim with all 63.
- Browse-by-Paradise row shows 7 reciters.
- Honored / Translation rows auto-hide (correct).

### S14.2 — Listen-tab top reshape (H1 + H2 from Mod 1 / Mod 2 sketches)

**H1 — replace top banner region:**

The current Listen-tab top has two stacked banners (`BrowseAllHero` "Every Reciter, One Tap" + `RandomRecitationHero` "Shuffle"). Replace with a 3-tile layout:

```
┌─────────────┬─────────┐
│ Reciters    │         │
├─────────────┤ Shuffle │
│ Surahs      │         │
└─────────────┴─────────┘
```

- Left column: stacked equal-size pills — **Reciters** (top), **Surahs** (bottom). Same dimensions.
- Right column: tall **Shuffle** pill spanning full height.
- Replace existing `BrowseAllHero` use site in `RecitersView.tsx` (and likely `RandomRecitationHero` use site too) with a new component `components/hero/ListenTabTopGrid.tsx`.
- New component composes 3 inner tiles. Reuses existing tap → routes:
  - Reciters → `(a.home)/reciter/browse?view=all` (today's BrowseAllHero target).
  - Surahs → `(a.home)/surahs` (NEW route from H2).
  - Shuffle → existing shuffle action from `RandomRecitationHero`.
- Drop the standalone "Explore by Surah" home row from `RecitersView.tsx`.
- Delete `qariahExploreBySurahRow` flag + the inline `<FlatList>` + `getItemLayout` from S13.

**H2 — Mod 2 destination + surah → reciter list:**

- New route `app/(tabs)/(a.home)/surahs/index.tsx` renders the All-Surahs grid (same component as `(b.surahs)/index.tsx` — extract the grid component if not already shared).
- Surah card `onPress` → `(a.home)/reciter/browse?view=all&surahId={n}` (same destination the now-removed S13 row's surah cards used).
- Per-tab nav stays clean: tapping a surah from the Listen tab keeps you in the Listen tab stack.

**Acceptance:**
- Listen tab cold-launches with the 3-tile top.
- Tap "Reciters" → "Every Reciter" browse list.
- Tap "Surahs" → All-Surahs grid (in Listen-tab stack).
- Tap a surah card → reciter list filtered to that surah.
- Tap Shuffle → starts a random recitation.
- Old "Explore by Surah" row + flag deleted.

### S14.3 — Tech-debt grab-bag

| # | Item | Estimate | Notes |
|---|---|---|---|
| #27 | `scripts/ios-archive.sh` xcpretty SIGPIPE — `command -v xcpretty` check first | 15 min | Saves 3 min per archive |
| #5  | iOS keychain release-checklist — codify the `qariah.auth.v2.*` SecureStore key-prefix bump rule into `CONTRIBUTING-QARIAH.md` | 30 min | Add release-checklist doc |
| #55 | Fully delete `services/userState/migrationShim.ts` — verify zero callers, drop import in `UserStateContext` if any residue, remove file | 30 min | Tombstone → deletion |
| #28 | iOS team ID drift — wire `withIOSTeam.js` config plugin to run on every archive (currently only prebuild) | 1 hr | Or pre-archive sed-replace from `.env.local` |
| #35 | Remaining 39 `react/no-unused-prop-types` ESLint findings — clear all, then flip rule to `'error'` | hard until clean | "keep going till passes" per user |

**Acceptance per row:** marked RESOLVED in `TECH_DEBT.md` with commit SHA + brief disposition.

### S14.4 — Boot-gate + retro + ship

- iOS sim past splash with new top tiles + Mod 2 grid render + surah → reciter list flow.
- Android emulator past splash + same flow (Android overdue 2 sprints).
- `tsc --noEmit` clean.
- Branding-conformance lint green.
- TestFlight 3.1.2 build via `scripts/ios-archive.sh --upload`.
- `planning/retro-sprint-14.md` + `planning/handoffs/handoff-sprint-14.md`.
- Divergence ledger + TECH_DEBT updates.

## Divergences planned (cross-ref ledger)

- New Reciter fields `bio_en` + `translation` extend Qariah's catalog schema. Bayaan's catalog has neither; clean fork-only extension.
- Translation row + `getRecitersByTranslation` are in `data/reciterCollections.ts` — already a Qariah-only file.
- New `app/(tabs)/(a.home)/surahs/` route is Qariah-only navigation.
- `ListenTabTopGrid` component is a Qariah-only home-screen layout. Future-RFC candidate (TECH_DEBT #54 already tracks `branding.homeRowOrder`).

## Upstream PRs planned

None drafted in S14. Two parked from S13 retro:
- TECH_DEBT #45 Java 21 chore PR — pending.
- TECH_DEBT #54 `branding.homeRowOrder` XF-NNN RFC — deferred per user (E in Sprint 14 candidate list).

## Boot-gate plan

End of S14.4. Both platforms must:
- Build past splash.
- Render 3-tile top + populated Country + Paradise rows.
- Surah → reciter-list flow works.
- Existing flows (favorites, sign-in, mushaf) unregressed (smoke).

## Risk

- **#35 ESLint open-ended.** "Keep going till passes" — cap is sprint-end, not budget. If 13 real-bug candidates each need a UX call, surface and split.
- **`(a.home)/surahs/` route + grid reuse.** If `(b.surahs)/index.tsx` is tightly coupled to the Mushaf tab, extracting the grid component is more invasive than a duplicate; pick the cleaner of duplicate-or-extract per code shape.
- **Catalog regen + ID drift.** If `apply-reciter-metadata.ts` rewrites things the live catalog regen pipeline expects to own, future regens could undo our writes. Make the script idempotent + log clearly.

## Sub-agent strategy

- S14.3 #35 ESLint cleanup → its own worktree (`~/claude/qariah-v2-sprint-14-eslint`) — pure file-by-file triage, isolated, won't conflict with anything.
- Everything else sequential in main sprint worktree to avoid the multi-agent shared-config race that bit S13 Phase 0.

## Out of scope (per Sprint 14 candidate decisions)

- B (D2 Cloudflare Worker)
- C (unified player RFC TECH_DEBT #49)
- E (`branding.homeRowOrder` XF-NNN RFC TECH_DEBT #54)
- G (store readiness — screenshots, Play Console push)
- Bio rendering UI in `ReciterProfile` (data lands; UI in Sprint 15+)
