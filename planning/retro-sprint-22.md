# Sprint 22 Retro — Browse-by-Surah ayah-range + Mushaf navigation

**Closed:** 2026-05-22 · **Branch:** `sprint-22-qariah-ayah-range-and-mushaf-nav` · **Base:** `qariah-main @ 3e0c94e` · single-session autonomous run.

## Headline

Both in-scope stories landed in one commit (`+63/−18` on one file, `components/browse/BrowseReciters.tsx`). The surah-filtered recitation list now shows the ayah range for partial recitations, and tapping a recitation opens the Mushaf at the recitation's starting ayah instead of bouncing back to Browse Surahs.

## What landed

- **S22.1 — ayah-range row.** In the `surahId`-branch `LegendList` `renderItem`, each row resolves `getSurahMetadataSync(reciter.id, rewaya.id, surahId)`. A partial recitation appends `formatAyahRange()` to the rewaya label on the same line — `Warsh · ayahs 1–45` (or `· ayah 216` for a single ayah). Full recitations render the rewaya label alone. Fourth consumer of Sprint 20's `getSurahMetadataSync` + `formatAyahRange`, matching the `·`-append style of `SurahItem`/`SurahCard`/`TrackInfo`.
- **S22.2 — Mushaf navigation on tap.** `handleRecitationPress` keeps `updateQueue` + `play` + `startNewChain` (audio plays via the mini-player), then `router.push('/mushaf', …)` instead of `router.back()`. The start ayah is `range.from` for a partial recitation, `1` for a full one; the page is resolved with `digitalKhattDataService.getPageForVerse(`${surahId}:${startAyah}`)`. The `/mushaf` route highlights `surah:ayah` for 3 s on arrival.

## What didn't land

Nothing deferred — both stories were in scope and both shipped.

## Boot-gate

- `tsc --noEmit` — ✅ clean.
- `prettier` — ✅ formatted.
- Branding-conformance lint — ✅ clean (no brand strings in the changed file).
- iOS sim (iPhone 17 Pro) launch past splash — ✅ launched to the Listen tab. (A red `[postsRestore] sync-error QF /posts/my-posts…` toast appeared — a Sprint 21 known caveat: the `postsControllerGetMyPostsByVerse` SDK op's ambiguous scope erroring against QF prelive. Not a Sprint 22 regression; tracked as an S21 carryover.)
- Android emulator (Pixel 7) launch past splash — ✅ launched to the Welcome onboarding screen; **both S22 stories verified end-to-end**: "Browse Reciters - Al-Baqarah" showed `Shu'bah · ayahs 197–202`, `Warsh · ayah 216` (single-ayah), `Hafs · ayahs 1–6`, full recitations bare; tapping Chaima Belmerabta's `Warsh · ayahs 183–186` opened the Mushaf at "Al-Baqarah · Page 28 · Juz 2" (the page holding 2:183) with audio in the mini-player.

## Decisions

- **`router.push` over `router.replace`/`router.back`.** Pushing `/mushaf` leaves the recitation list in the back stack, so the user can back out of the Mushaf and pick another recitation. `router.back()` (the old behavior) was the bug; `replace` would have discarded the recitation list.
- **Ayah-range computed in `renderItem`, not memoized.** `renderItem` runs per-render so it always reflects the current in-memory catalog — no need for the Sprint-20 `useReciterStore(s => s.isInitialized)` memo-dep guard, which applies to `useMemo` reads of `RECITERS`, not to render-body reads.
- **`handleReciterPress`'s dead `surahId` branch left untouched.** That handler only feeds `BrowseGrid`, which renders only when `!surahId` — its `surahId` branch is unreachable. Out of scope; left to keep the diff tight.

## Deferred / new debt

None opened.

## New standing rules

None — the sprint reused established patterns (Sprint 20 metadata helpers, the bookmarks.tsx `getPageForVerse` → `/mushaf` navigation pattern).
