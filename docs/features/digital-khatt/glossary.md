# Digital Khatt Glossary

Short definitions used across Digital Khatt documentation and code.

## Terms

- `DigitalKhatt`: the Uthmani font/rendering path used by Bayaan's Skia Mushaf.
- `DKLine`: one layout row from `dk_layout.db` (`surah_name`, `basmallah`, or `ayah`).
- `lineType`:
  - `0` = ayah
  - `1` = surah_name
  - `2` = basmallah
- `lineWidthRatio`: multiplicative width factor for special lines/pages.
- `lineTextInfo`: tokenized line data from `QuranTextService` (words + spaces + indexes).
- `SpaceType.Simple`: regular word separator spacing.
- `SpaceType.Aya`: spacing around ayah marker context.
- `base letter`: Arabic base character used in joining/terminal checks.
- `isLastBase`: check whether a base character is terminal in its word.
- `JustResultByLine`: line-level shaping output consumed by `SkiaLine`.
- `fontFeatures`: map of line char index -> OpenType feature array.
- `cv01`..`cv18`: custom stylistic/justification OpenType features in the font.
- `basm`: OpenType feature used for basmallah styling on specific lines.
- `kashida` (in this codebase): practical term for glyph expansion behavior achieved via feature alternates, not literal tatweel insertion.
- `matchingCondition`: lookup-level validator deciding whether a regex match is eligible.
- `condition`: final gate that can block a matched lookup before applying actions.
- `shapeWord`: re-shapes one word with candidate features to validate width changes.
- `desiredWidth`: target synthetic width for one line in justification engine.
- `fontSizeRatio`: fallback shrink ratio when line overflows target width.
- `stock layout`: DigitalKhatt's reference layout of the New Madina and IndoPak typefaces, used for Madani 1421, Madani 1441 and IndoPak (`usesStockLayout`, see `stock-layout.md`). `older layout`: the one every other family keeps.
- `line layout`: the print whose line breaks the pages follow (`MushafLineLayout`, `mushafLineLayout.ts`): `'1441'`, the 1441H print's, for Madani 1441; `'1421r'`, the 1421H lines with page 254's line 6 one word shorter, for Madani 1421; `'indopak'`, IndoPak's own 610 pages, for IndoPak while the reader shows Hafs; `'1421'` for every other font and rewayah. `servedLineLayout` is the one the pages are set on now (`lineLayoutFor`).
- `page edition`: how the pages served are numbered (`PageEdition`, `mushafLineLayout.ts`): `'madani'`, pages 1 to 604, on the 1421H, Madani 1421's and 1441H lines, which put every verse on the same page; `'indopak'`, pages 1 to 610, on IndoPak's own. `servedPageEdition` is the one served now. A page number stored or linked without an edition is a Madani page; `pageEditions.ts` converts a page from one edition to the other.
- `STOCK_LINE_UNITS`: font units a full line of the stock layout holds (16,400; the older layout holds 18,000).
- `xScale`: on a stock line only, the factor an overfull line is narrowed by sideways where it is drawn. Its letters keep their size.
- `stock text`: a line's text as the stock layout sets it, with a space after each rub' el hizb mark (`getStockLine`).
- `dk_layout_*`: AsyncStorage namespace for persisted justification layouts.

## Component Names

- `MushafViewer`: top-level reader container choosing Digital Khatt or Mushaf 1440.
- `UthmaniPageView`: Uthmani page component that combines `SkiaPage` + header overlays.
- `SkiaPage`: page orchestrator handling geometry and per-line layout retrieval.
- `SkiaLine`: line renderer that builds and draws Skia paragraph objects.

## Data Stores

- `dk_words.db`: runtime SQLite DB for word text rows.
- `dk_layout.db`: runtime SQLite DB for page/line layout rows.
- `wordsById`: in-memory map from word id to text.
- `pageLines`: in-memory map from page number to list of `DKLine`.
- `surahStartPages`: map of surah number to first page.
- `pageToSurah`: map of page number to owning surah.

