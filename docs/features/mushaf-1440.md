# Mushaf 1440

Mushaf 1440 (`mushafRenderer: 'qcf_v2'`, Mushaf Settings › Font) draws the
King Fahd Complex's 1441H Madinah print glyph for glyph: each word is a glyph
of its page's QCF V4 font, placed on the print's own lines.

![Before and after: tajweed page 414 and plain page 50](../testing/assets/mushaf-1440.png)

## What the reader gets

- The 1441H print's layout: its line breaks, and its surah titles (a title
  that ended a 1421H page opens the next page here, so the page before it has
  15 lines of text).
- Full lines flush with both margins; the print's short lines (the two
  opening pages, the end of some surahs) centred.
- Tajweed colours (day and night palettes) or plain text in the reading
  theme's colour, from the same downloaded font.
- Everything the Digital Khatt pages draw over the text: bookmarks, colour
  highlights, themes, the playback band (also for reciters of other rewayat),
  the recited basmala, selection, the words a Quran search matched (flashed
  for 3 seconds), and recitation tracking (recited ayat, the word being
  recited, mistakes in red with their underline, added-word carets, skipped
  and look-alike ayat, hidden text while memorising, the mistake sheet on a
  tap).
- Bold and medium text weight, Allah's name highlighted, two-page spreads on
  iPad, and the vertical scroll.
- Every rewayah. The printed glyphs are Hafs, so another rewayah's text is
  drawn on the same pages with the Madani 1421 font (Digital Khatt V2), with
  its own verse numbers, basmala and Show differences. Mushaf 1440 stays
  selected, and Hafs returns to its glyphs.

## Files

| File | Role |
|------|------|
| `scripts/build-qcf-1441-layout.mjs` | Builds `data/mushaf/qcf/qcf-pages.json` |
| `services/mushaf/QCFDataService.ts` | Page model: lines (title, basmala, ayah), centred flag, words |
| `services/mushaf/QCFPageLayout.ts` | Pure layout: font size, justification, baselines, hit-testing |
| `services/mushaf/QCFFontLoader.ts` | Downloads page fonts; variants `v4`, `v4-dark`, `v4-mono` |
| `services/mushaf/QCFColorPalette.ts` | In-memory font variants (palette, colour tables hidden) |
| `services/mushaf/qcfDkWordMap.ts` | Maps the shared Digital Khatt overlays onto Mushaf 1440 words |
| `components/mushaf/qcf/QCFPage.tsx` | The page: glyph runs, highlights, gestures |
| `components/mushaf/qcf/qcfDrawing.ts` | Pure drawing data: glyph runs, highlight shapes |
| `components/mushaf/qcf/useDrawsQCF.ts` | Whether pages draw Mushaf 1440 (renderer chosen and Hafs served) |

`components/mushaf/main.tsx` (pages and spreads) and
`components/mushaf/skia/ContinuousMushafView.tsx` (vertical scroll) render a
`QCFPage` instead of a Digital Khatt page when `useDrawsQCF()` is true.

## Data

`qcf-pages.json` (format 2) holds, per page, its lines in order: `k` is `s`
(surah title), `b` (basmala) or `a` (ayah); `s` the surah a title or basmala
opens; `c: 1` a centred line; `w` the words as `[id, "surah:ayah:word",
glyph code]`. A word's id is the Digital Khatt word slot id of the same word.

<!-- @ai-start -->
Refresh both layouts offline with local Content Sync JSON snapshots (Node
22.13+). Append `--check` to compare without writing. Do not commit the raw
snapshots. The Madani generator caches its validated page codes in
`data/mushaf/digitalkhatt/qf-mushaf-1.txt` for ordinary rewayah regeneration
and release checks without the snapshot.

```bash
node scripts/build-qcf-1441-layout.mjs --snapshot /path/to/snap-19.raw
node scripts/rewayah/gen-mushaf-tables.mjs --snapshot /path/to/snap-1.raw
node scripts/rewayah/gen-manifest.mjs
```

`scripts/qf-mushaf.mjs` uses `mushaf_line` for headings, basmalas and
centring, and `mushaf_word` for placement and QCF glyphs. It expands بَعْدَ مَا
at 2:181, 8:6 and 13:37 into two Digital Khatt slots, preserving all 83,668
slots, and keeps the print centres missing from the snapshots. The QCF script
also preserves the existing glyph boundary at 40:77:4–5. For a refresh, ask a backend
maintainer for the original decompressed JSON bytes for `mushafs` 1 and 19.
Before running the commands above, update `scripts/qf-mushaf-inputs.json`
from their headers and `sha256sum` on those files (no reformatting). Review
the generated diff against the print and repeat all three commands with `--check`.
CI checks real first-page slices and synthetic projection cases. The layout
suites use `loadPageLineRows()` like the app. `mushafTables.test.ts` checks
all decoded lines against `qf-mushaf-1.txt`, so a reviewed refresh needs no
separate layout database.

The same file is the source of the page lines of Madani 1441, which draws
the Digital Khatt font on the print's lines
(`node scripts/rewayah/gen-mushaf-tables-1441.mjs`, see
`digital-khatt/stock-layout.md`). After a change to it, run that script and
then `node scripts/rewayah/gen-manifest.mjs`, which fails until then.
<!-- @ai-end -->

Page fonts are not bundled. Quran Foundation serves the QCF V4 tajweed fonts
for all 604 pages. On first use, `QCFFontLoader` downloads the page from
`https://verses.quran.foundation/fonts/quran/hafs/v4/colrv1/ttf/p{page}.ttf`
and caches it as `documentDirectory/qcf-fonts/p{page}-{FONT_REVISION}.ttf`.
One file serves all three variants.

Bump `FONT_REVISION` when the hosted files change. Each page migrates on its
next use. If the new font cannot be downloaded or loaded, the reader can still
use a cached `p{page}-v4.ttf` or an earlier dated revision offline. The loader
deletes that page's older files only after it creates a typeface from the new
file and no other load of the page is running. It also removes obsolete 1421H
glyph fonts (`QCF2xxx.ttf`) and unfinished downloads from older revisions.

## Layout

The page fonts carry the print's justification in the glyphs themselves:
every full line of a page has nearly the same natural width (16.09 em median,
within about 1% on a page). So:

1. The line width is Digital Khatt's (content width less `MARGIN` on each
   side), so switching fonts keeps the text block in place.
2. A page is drawn at the size that makes its widest ordinary full line (the
   widest within 1.5% of the page's median) exactly the line width.
3. Each full line spreads its spare width over its word gaps. A wider line is
   squeezed by at most 2% of the line width, then its glyphs shrink just
   enough (10 lines of 8,790).
4. Short lines keep their natural spacing and are centred.
5. A line's baseline centres the typical ink of a line (0.45 em below to
   1.19 em above the baseline) in its slot of the 15-line grid.

Glyphs are drawn with `<Glyphs>` at these positions; no paragraph shaping is
involved (the fonts map each code point to one glyph and have no meaningful
substitutions or kerning). A word's extra glyphs are zero-width marks drawn at
its base glyph, as SkParagraph's right-to-left shaping places them.

## Overlays

The shared overlay code works in Digital Khatt line indices and character
offsets. `buildQCFDkPageMap` relates the two layouts of a page by word id:

- a Digital Khatt run maps to the whole words it touches, per 1441H line;
  the two halves of a verse band that a 1421H line break split are joined;
- per-character colours map to per-word colours (a word is one glyph);
- a touch maps to the first character of the word's slot, so the verse-unit
  selection and the mistake sheet use the same code as Digital Khatt.

The Digital Khatt side of these pages stays on the 1421H lines, which this
map is built on (`lineLayoutFor('qcf_v2', rewayah)` is `'1421'`). Only Madani
1441 has the data service serve the 1441H lines.

A word drawn in its own colour (a mistake, Allah's name) uses the `v4-mono`
typeface, also under tajweed. A hidden word is not drawn; ayah markers stay.

## Rewayat

Mushaf 1440 no longer pins Hafs. `isRendererCompatibleWithRewayah` is false
for IndoPak only, the data service never switches on its own, and the picker
and Show differences work under every font. `useDrawsQCF()` follows the text
the data service serves, so a page never draws Mushaf 1440 glyphs over
another rewayah's overlays. The list views draw a non-Hafs rewayah from its
Digital Khatt words.

## Tests

- `QCFDataService.test.ts`: every word once, 15 lines a page, titles and basmalas, centred lines.
- `QCFPageLayout.test.ts`: justification, centring, squeeze, hit-testing; all 604 pages with the real fonts' advances.
- `qcfDkWordMap.test.ts`: both layouts map word for word on all 604 pages (bundled Hafs words).
- `qcfDrawing.test.ts`, `QCFPage.test.tsx`: glyph runs, highlights, recitation marks, hidden text, the mistake sheet, the Quran search word flash (the paged page and `ContinuousQCFPage`).
- `QCFFontLoader.test.ts`, `QCFColorPalette.test.ts`: downloads, variants, a real font's tables.
- `mushaf1440Rewayat.test.ts`: rewayat under Mushaf 1440 with the real store, data service and selection flow.
