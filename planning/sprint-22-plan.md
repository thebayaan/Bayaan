# Sprint 22 — Browse-by-Surah ayah-range + Mushaf navigation

**Kicked off:** 2026-05-22 · **Branch:** `sprint-22-qariah-ayah-range-and-mushaf-nav` · **Base:** `qariah-main @ 3e0c94e`

## Goal

On the surah-filtered recitation list (Listen → Surah tile → recitations), show the ayah range for partial recitations, and make tapping a recitation open the Mushaf at the recitation's starting ayah instead of bouncing back to Browse Surahs.

## Background

Sprint 21 S21.U1 reshaped the surah-filtered surface in `components/browse/BrowseReciters.tsx`: when `surahId` is set it renders one `ReciterItem` row per recitation (reciter × rewaya) via `recitationRows`, tap-to-play through `handleRecitationPress`. Two gaps remain, both reported from the TestFlight walkthrough:

1. Rows show only the rewaya label — a partial recitation (e.g. ayahs 1–16 of Al-Baqarah) is indistinguishable from a full one.
2. `handleRecitationPress` plays the audio then calls `router.back()`, dumping the user back on Browse Surahs. They wanted to land in the Mushaf, positioned where the recitation starts.

Sprint 20 already shipped the data path: `Rewayat.surah_metadata` + `getSurahMetadataSync(reciterId, rewayatId, surahId)` + `formatAyahRange(metadata)` in `services/dataService.ts`. This sprint is a fourth consumer of those helpers + a navigation change.

## Stories

### S22.1 — Ayah range on the recitation row (same line)
`components/browse/BrowseReciters.tsx` — in the `surahId`-branch `LegendList` `renderItem`, look up `getSurahMetadataSync(reciter.id, rewaya.id, surahId)`. When it resolves to a partial (`!is_full`), append the `formatAyahRange()` string to the rewaya label on the **same line**, separated by ` · ` (matching Sprint 20's `SurahItem` style): e.g. `Warsh · ayahs 1–45`, or `Warsh · ayah 216` for a single ayah. Full recitations render the rewaya label unchanged.

**Acceptance:** Browse Listen → a surah with a known partial recitation → that row's secondary line shows `<rewaya> · ayahs N–M`; full recitations show only `<rewaya>`.

### S22.2 — Mushaf navigation on recitation tap
`components/browse/BrowseReciters.tsx` — `handleRecitationPress`: keep the `updateQueue` + `play` + `startNewChain` calls (audio keeps playing via the mini-player). Replace the trailing `router.back()` with `router.push('/mushaf', …)`:
- Resolve the start ayah: `getSurahMetadataSync(…)` → partial → `range.from`; full / no metadata → `1`.
- Resolve the page: `digitalKhattDataService.getPageForVerse(`${surahId}:${startAyah}`)`.
- `router.push({pathname: '/mushaf', params: {surah, ayah: startAyah, page}})` — the `/mushaf` route highlights `surah:ayah` for 3s and lands on `page`.

**Acceptance:** tap a full recitation → Mushaf opens at the surah's first page, ayah 1 highlighted. Tap a partial starting at ayah 15 → Mushaf opens on the page containing 15, ayah 15 highlighted. Audio plays in the mini-player on the Mushaf screen. Follow-along highlighting is not expected for partials.

## Divergences

Both stories evolve the existing Sprint-21 S21.U1 divergence in `components/browse/BrowseReciters.tsx` (surah-filtered recitation rows — already Qariah-only). No new `DIVERGENCE_LEDGER.md` area; update the S21.U1 row's body. Not upstream-able — depends on `Rewayat.surah_metadata`, itself a Qariah catalog divergence.

## Upstream PRs

None.

## TECH_DEBT

None bundled — scope is fixed by user direction.

## Boot-gate plan

`tsc --noEmit` clean · branding-conformance lint clean · iOS sim launch past splash + exercise the surah-filtered list + Mushaf nav · Android emulator launch + same. TestFlight beta + Play internal-testing AAB at close (branch-driven → beta / QF prelive).
