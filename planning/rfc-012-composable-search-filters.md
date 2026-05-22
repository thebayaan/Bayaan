# RFC-012 (XF-NNN draft): composable filter dimensions in the Search tab

**Status:** Draft (Qariah-side; doc-only PR planned for upstream first per fork standing-rule #4)
**Authors:** Omar Zarka (Qariah)
**Targets:** `thebayaan/Bayaan` `develop`
**Related:** RFC-007 (multi-tenant config seam, merged), RFC-008 (component slot), Sprint 21 user-feedback

---

## Summary

Move filter composition into the Search tab. Today, "Browse by X" tiles on the Listen/Home tab each route into the existing `BrowseReciters` screen with a single pre-set filter param (`country`, `translation`, `teacher`/`student`, `surahId`), but the filter is invisible to the user once they're there — they can't see *what* filtered them in, and can't *combine* dimensions. This RFC proposes consolidating reciter filtering into the Search tab with composable, user-editable filter chips covering every dimension `Reciter` exposes (Country, Rewaya, Translation, Style, Honored, Paradise, Has-surah, Has-photo, …) and reducing the Browse-by-X tiles on the Home/Listen tab to preset deeplinks into Search with those chips pre-applied.

Default behavior for Bayaan is preserved via opt-in: a new `branding.searchFilters?: SearchFilterDimension[]` (or component-slot equivalent — see Alternatives) lets each tenant declare which dimensions to surface and in what order. If undefined, Search behaves exactly as today.

---

## Motivation

The destination is *already* unified — `app/(tabs)/(a.home)/reciter/browse.tsx` + `app/(tabs)/(b.search)/reciter/browse.tsx` both render `components/browse/BrowseReciters.tsx`, which accepts `surahId | country | translation | teacher | student | rewayatName | countryName | translationName` as URL params. Every "Browse by X" tile constructs one of these param sets and deeplinks in.

The user complaint that triggered this RFC (Qariah TF beta `3.1.5 (979)` walkthrough, 2026-05-19) crystallized the problem: tapping "Surah Al-Baqarah" from the Listen tab dropped the user into a reciter list filtered to Al-Baqarah, but the user couldn't tell *why* the list was filtered, couldn't relax the filter to see more reciters, and couldn't add a second filter ("show me Spanish-translation reciters who have Al-Baqarah"). The hidden-filter UX masks the platform's actual capability.

Sprint 21's S21.U1 shipped a targeted fix for the Al-Baqarah case (cross-reciter recitations flat list), but the deeper pattern remains: each new Browse-by-X tile is bespoke UI on the Listen tab, and the filtering capability stays invisible. RFC-012 proposes the structural fix.

---

## Design

### Concept

```
┌─ Search ────────────────────────────────────────┐
│  🔍 Search reciters, surahs…                    │
├─────────────────────────────────────────────────┤
│  Filters:                                       │
│  [Country: Algeria ×]  [Rewaya: Hafs ×]  [+]   │
├─────────────────────────────────────────────────┤
│  Results: 8 reciters, 14 recitations            │
│  ┌────┐ Reciter Name              [Hafs]      │
│  │ 👤 │ Algeria                                 │
│  └────┘                                         │
│  …                                              │
└─────────────────────────────────────────────────┘
```

### Two shape options for the multi-tenant seam

#### Option A — Declarative config

```typescript
// config/branding.d.ts
export interface Branding {
  /**
   * Filter dimensions surfaced as composable chips in the Search tab.
   * Order = visual order of the chip-picker. If undefined, the Search
   * tab renders no filter chips (today's behavior).
   *
   * Each dimension lifts an existing BrowseReciters URL param into a
   * user-editable chip. The Search screen owns the chip UI uniformly;
   * each tenant just declares which subset matters.
   */
  searchFilters?: SearchFilterDimension[];
}

export type SearchFilterDimension =
  | 'country'        // Reciter.country  (slug-compare)
  | 'rewaya'         // Reciter.rewayat[].name → teacher/student
  | 'translation'    // Reciter.translation  (slug-compare)
  | 'has-surah'      // surah picker → Reciter.rewayat[].surah_list includes
  | 'has-photo'      // Reciter.image_url present
  | 'recitation-style'; // Qariah-only — Reciter.rewayat[].style
```

Bayaan adopts with `searchFilters: ['country', 'rewaya', 'translation']`. Qariah adds `['has-surah', 'recitation-style']` on top.

Pro: each chip dimension lives in Bayaan's shared chip UI. New filter dims need a code PR per dim (the chip's value picker, label, predicate).
Con: extensibility requires a code PR — but the cost is small (each new dim is ~50 LOC).

#### Option B — Component slot (mirrors RFC-008)

```typescript
// config/branding.d.ts
export interface Branding {
  /**
   * React component slot rendered above the search results. Used to
   * compose filter chips. Tenants own the chip set entirely; the Search
   * screen wires the resulting filter state into BrowseReciters' existing
   * URL params (or a new equivalent prop drill).
   */
  searchFiltersComponent?: React.ComponentType<SearchFiltersSlotProps>;
}

export interface SearchFiltersSlotProps {
  onFiltersChange: (filters: Record<string, string | string[]>) => void;
  initialFilters?: Record<string, string | string[]>;
}
```

Pro: each tenant fully owns their chip UI; zero code in Bayaan beyond the slot wiring.
Con: greater divergence — each fork builds its own composer; no shared UI / interaction patterns. Component-slot RFC-008 is the pattern reference.

### Browse-by-X tile reduction

Whichever option lands, the per-tile Listen-tab JSX collapses to a single helper:

```tsx
<BrowseByTile
  filter={{country: 'algeria'}}
  label="Algeria"
  icon={<CountryShape code="DZ" .../>}
/>
// → routes to /(tabs)/(b.search)/reciter?country=algeria
```

The Search screen reads the param, surfaces it as a chip the user can remove, and shows results filtered.

### BrowseReciters changes

Largely additive. The existing param shape stays; we add a `useURLFiltersAsChips` hook (or similar) that derives chip state from URL params + user interactions. Filter mutations rewrite the URL via `router.setParams` so deeplinks remain shareable.

### What does NOT change

- `BrowseReciters.tsx` data-shape logic (filtering predicates, rendering grid vs flat list).
- Listen-tab tile gating (`branding.homeRowConfig` from RFC-007 / Sprint 15 still controls visibility + order).
- Surah-tile cross-reciter recitations behavior (Sprint 21 S21.U1 stays).

---

## Alternatives considered

### Status quo
Each "Browse by X" tile builds its own filtered list. Works today. Loses to user-empowerment + duplicated UI across N hidden-filter screens.

### Filters on BrowseReciters (not Search tab)
Add composable chips to BrowseReciters directly; Listen-tab tiles still deeplink in with pre-set chips. Considered and rejected in Sprint 21 because Search is where users *expect* filters to live; BrowseReciters is a "render a filtered list" surface, not a "compose a query" surface. Adding chips there muddles the two surfaces.

### Don't lift to Bayaan — Qariah-only divergence
Qariah ships chips on the Search tab; Bayaan doesn't. Loses the multi-tenant-first principle (hard-rule #1) — Bayaan would benefit equally from composable filters when they grow their reciter catalog.

---

## Migration plan

1. **Land config seam upstream** (this RFC + its accompanying code PR). Bayaan ships with `searchFilters: undefined` (no chips visible) — zero behavior change.
2. **Bayaan adopts** with `['country', 'rewaya', 'translation']` (or chosen subset). Each Browse-by-X Home tile flips its `href` to deeplink into Search with the chip pre-set. The carousel rows stay; the destination changes.
3. **Qariah adopts** the same seam with the extended dim set. Sprint 21's `recitationRows` view migrates into the Search screen when `has-surah` chip is set.
4. **Deprecate per-screen filter knobs** that BrowseReciters has accumulated (style filter, etc) over time — they all become Search-tab chips. Several sprints of cleanup.

---

## Open questions

1. **Multi-value chips:** does a chip hold one value (Country: Algeria) or many (Country: Algeria + Morocco)? Multi-value adds chip UX complexity; single-value matches the Listen-tab tile deeplink semantics most naturally. Recommend single-value v1 with `OR`-across-dims, multi-value follow-up if usage data warrants.
2. **Chip set ordering:** alphabetical by label, or matching the `branding.searchFilters` declaration order? Recommend declaration order — gives tenants control.
3. **"Recitation" vs "Reciter" result mode:** the `has-surah` chip implies the result row is a (reciter, rewaya) tuple, not a reciter card. Sprint 21 S21.U1 ships this for the surahId path. RFC-012 inherits — the result-row component switches based on the chip set.
4. **Deeplink stability:** lifting filters into the URL means every chip change rewrites the URL. Acceptable for share/back-stack? Recommend `router.setParams` (in-place URL update) over `router.push` so back-navigation isn't polluted by filter twiddling.
5. **Mobile-first chip ergonomics:** chip count > 3 wraps to multiple rows on narrow phones; Filter sheet (modal) for chip *picking* but inline chip *display*. The chip count itself is bounded by the dim list, so multi-row wrap is probably fine.

---

## Code-PR plan (after shape clears)

This RFC is doc-only on landing. The code PR follows:

1. Sprint 21 S21.U1's `recitationRows` view extracted from BrowseReciters into a shared `<RecitationsList>` component.
2. `<SearchFilters>` chip composer in `components/search/`. Reads `branding.searchFilters`; renders one chip widget per declared dim.
3. Sub-pickers per dim (existing `CountryCard`-style picker for country; `getAllTranslations` picker for translation; surah picker reusing `BrowseSurahs`).
4. `useURLFiltersAsChips` hook owns the URL-state ↔ chip-state derivation.
5. Listen-tab Browse-by-X tiles flip `href` to deeplink into Search.

Estimated PR size: ~600 LOC across ~10 files; 1 sprint of focused work after Bayaan accepts the shape.

---

## Risks

- **UX flavor disagreement:** chip placement (above list / sheet / chip drawer), chip removal affordance (× / long-press / drag), chip-pick affordance (tap / sheet / dropdown) all have legitimate variations. Bayaan may want a different flavor than Qariah. Mitigation: ship the Option-A declarative version (shared UI, tenant-declared dims) — flavor is shared, content is local.
- **Bundle-size:** each new chip dim's value picker is potentially a chunky component (country card, surah card). Tree-shaking + lazy-loading mitigations available.
- **Discoverability:** if Browse-by-X tiles deeplink straight to Search-with-chip, users might not realize the filter is editable. Mitigation: chip styling (close button visible, hover/long-press affordance) + a one-time onboarding tooltip the first time they land via tile.

---

## Acceptance for the doc-only PR

This RFC PR lands when the shape (Option A vs B) is decided. The accompanying code PR is a separate review cycle.

Per Sprint 15 standing rule: mock-first for visual features. Mock to be drafted by the implementing sprint before any code lands (chip placement, chip styling, picker sheet design).
