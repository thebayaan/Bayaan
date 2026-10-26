<!-- PR title: fix(mushaf): phone landscape — cutout, pages 1-2, page labels -->
<!-- Branch: fix/mushaf-phone-landscape, base: develop -->

## Summary

Three Mushaf layout fixes for phone landscape (and one iPad case), one commit each:

1. The page stays out of the iPhone cutout.
2. Pages 1-2 start at the top instead of below the fold.
3. The surah / juz / page-number labels stay on screen under the iOS 26 glass chrome.

## 1. The cutout

In landscape a notched or Dynamic Island iPhone reports its sensor housing as a left/right safe-area inset (on both sides, for example 59/59). The phone-landscape branch of `getMushafLayout` ignores those insets and draws the page edge to edge (`components/mushaf/constants.ts:237-238`: `pageWidth: width, pageOffsetX: 0`), so the housing covers the outer glyphs of each line.

Fix: inset the page by the left/right insets, on iOS only. On Android the same fields carry the navigation bar of the edge-to-edge app, and the page may sit under it, so they stay ignored there. `screenWidth` stays the full window width, so pager snapping does not change. The paged view pads its scroll content by `pageOffsetX`; the continuous view already offsets its canvas by it. Phone landscape keeps its book-edge decoration. Cost: the glyphs follow `contentWidth`, so on an iPhone 15 Pro they are about 14% smaller in landscape.

## 2. Pages 1-2

`calculateLineYPositions` centres the short pages 1-2 block inside `contentHeight` (`constants.ts:515`). In phone landscape the page is about three times taller than its `ScrollView`, so the centred block starts below the fold and Al-Fatiha looks blank until the user scrolls.

Fix: a `centerShortPages` option (default `true`) on `calculateLineYPositions` and `SkiaPage`. Both renderers (`SkiaPage` and `QCFPage`) turn it off when the page renders inside the phone-landscape scroll viewport. Every other layout keeps the centering.

## 3. Page labels

`main.tsx` draws the surah / juz labels at `paddingTop - 30` (`main.tsx:311`, `:324`) and the page number at `paddingBottom - 35` (`:219`). With the glass chrome, `main.tsx:647-648` pass `headerHeight = toolbarHeight = 0`, so the phone-landscape bottom gutter can be 29pt (page number at -6) and an iPad without a home indicator gets 32pt (-3). The screen edge clips the label.

Fix:

- Phone landscape: both gutters are at least `PAGE_LABEL_BAND` (52pt). The page already scrolls and the glyphs follow `contentWidth`, so no text moves.
- iPad: only the bottom gutter has a floor, the page-number offset plus 8pt (`TABLET_MIN_PADDING_BOTTOM`). Only a glass iPad with no home indicator moves (32 → 43pt).
- The label placement moves into `getPageLabelOffsets` in `constants.ts`, next to the floors, so the tests check it against the gutters.

Non-glass layouts already clear the floors and do not move.

## Tests

New `components/mushaf/__tests__/mushafLayout.test.ts`, 21 tests: the cutout cases (Dynamic Island, notch, one-sided, the Android guard, no change without a cutout, portrait and iPad unchanged), pages 1-2 (the defect, the option, the default), and the labels on every inset shape for phone and iPad in both page layouts, with the iPad top gutter and the non-glass gutters unchanged. On `develop`, 7 of the 15 cutout and pages-1-2 cases fail; the label cases need the new `getPageLabelOffsets`.

## Verification

- `npx tsc --noEmit` (with `NODE_OPTIONS=--max-old-space-size=8192`): no errors
- Jest: every suite under `components/mushaf/` plus `QCFLayoutCacheService.test.ts`: 20 suites, 209 tests pass (2 `*.alldbs` suites skip, as on `develop`). I did not run the full suite.
- `prettier --check` (3.8.1): clean on all six files. ESLint: the same findings as `develop` (no new ones).
- #354 also edits `main.tsx`, at other lines (imports near line 8 and 46, and lines 101, 738, 890, 1094). This PR's `main.tsx` hunks are small and do not touch those lines.
- No Bayaan build and no device run. A downstream fork shipped these three fixes in its builds, with the same logic (this branch has shorter comments and keeps `develop`'s `QCFPage` sizing).

## Checklist

- [x] Ran prettier on all changed files
- [x] Ran `npx tsc --noEmit`: no new type errors
- [x] Branch targets `develop`
- [x] No `console.log` debug statements left in
- [x] AI assistance used: yes, the AI-written blocks are marked with `// @ai`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
