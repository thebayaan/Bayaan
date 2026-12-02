# The Stock Layout (Madani 1421 and IndoPak)

The Madani 1421 option (`dk_v2`, font family `DigitalKhattV2`) is set the way DigitalKhatt's reference renderer (digitalkhatt.org) sets the New Madina typeface. The IndoPak option (`dk_indopak`, font family `DigitalKhattIndoPak`) is set the way the same renderer sets its IndoPak typeface, with DigitalKhatt's own IndoPak text and IndoPak justification rules, on the Madani 1421 lines (see [IndoPak](#indopak)). The code calls this **the stock layout**. Madani 1405 keeps the layout that `justification-engine.md` and `rendering-pipeline.md` describe, which this page calls the older layout.

Read this before changing `dkStockLayout.ts`, `dkPageGeometry.ts`, `stockLine.ts`, `stockDrawingProbe.ts`, or the stock branches of `JustificationService`, `QuranTextService`, `SkiaLine` and `SkiaPage`.

## What differs from the older layout

|                         | Older layout                                              | Stock layout                                                                                                          |
| ----------------------- | --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| Font units a line holds | 18,000                                                    | 16,400 (`STOCK_LINE_UNITS`), so the letters are about a tenth larger in the same column                               |
| A line that is short    | spaces barely stretch, letters are lengthened             | a space stretches by up to its own width (twice that beside a verse number), then letters are lengthened              |
| A line that is long     | drawn at a smaller size (`fontSizeRatio`)                 | keeps its size and is narrowed sideways (`xScale`)                                                                    |
| How a line is shaped    | word by word, a space widened through its own font size   | the whole line as one right-to-left run, a gap widened through `wordSpacing`                                          |
| Short centred lines     | `madinaLineWidths` in `QuranTextService`                  | `STOCK_LINE_WIDTHS`, 30 lines                                                                                         |
| Basmala                 | see `rendering-pipeline.md`                               | the font's `basm` form at 0.9 of the text size (`STOCK_BASMALA_SIZE`), in the text's line box, on the text's baseline |
| Rub' el hizb mark       | joined to the word it opens                               | followed by a space that stretches like the one beside a verse number                                                 |

The font file (`data/mushaf/digitalkhatt/DigitalKhattFont.otf`) is DigitalKhatt's current New Madina build. Every Madani 1421 text in the app is drawn with it, not only the mushaf page: React Native text in the `DigitalKhattV2` family, the widgets, the player's verse view, share cards. The file is not behind the switch below: where the start-up check fails, a page keeps the older layout and is still drawn with this file.

## Which pages take it

Every mushaf page drawn in the `DigitalKhattV2` family:

- Madani 1421, in all eight rewayat (no rewayah has a family of its own);
- Mushaf 1440's pages of a rewayah other than Hafs, which are drawn in this family (`getDkFontFamily`).

Every mushaf page drawn in the `DigitalKhattIndoPak` family: IndoPak, which is Hafs only, once its text has loaded (see [IndoPak](#indopak)).

The 30 centred-line widths were measured on the Hafs text. Another rewayah's text on such a line can be a little wider than its width, and is then narrowed like any overfull line: of the 30 lines, Hafs has 5 narrowed (the most, 528:9, by 3%) and al-Bazzi and Qunbul 6 (the most, 593:2, by 5%).

## The switch

`usesStockLayout(fontFamily)` in `services/mushaf/dkStockLayout.ts` is the one question every caller asks. It is true when both hold:

1. the family is listed in `STOCK_FAMILIES` (`DigitalKhattV2` and `DigitalKhattIndoPak`);
2. this build's Skia has been seen to draw such a line right in that family.

The second part is a start-up check. `MushafPreloadService.loadSkiaFonts` runs `probeStockDrawing(fontMgr)` (`components/mushaf/skia/stockDrawingProbe.ts`) on the loaded fonts before the font provider is published, so no page draws before the answer is known. For each family the probe sets one line of the text that family draws (`probeTextOf`: 2:3 and the start of 2:4, in the Uthmani words or in the IndoPak ones) and checks four things the layout rests on and no SkParagraph interface promises:

1. a RIGHT-TO-LEFT OVERRIDE character takes no room;
2. a line's width follows its font size (a line is justified at `FONTSIZE` and drawn at the screen's size, with no fit pass after);
3. a line cut into blocks is as wide as the line set in one block;
4. `wordSpacing` on a space and on the word before it widens each gap by exactly that many px, the gaps beside a verse number included.

Checks 3 and 4 measure the line as `buildStockParagraph()` builds it, cut both ways a drawn line is: a block a letter (the finest cut, as where every letter has another colour than the one before it) and a block a word.

`probeStockDrawing()` returns the families that passed, and `setStockDrawingSupported(families)` turns the stock layout on for those only. A family whose check fails, or where Skia throws, keeps the older layout (with the same font file): a warning is logged, and Sentry gets one `stock-drawing-unsupported` message for it that names the family, the check and, for 3 and 4, the cut. The other family is set the stock way all the same. So a Skia upgrade that changes one of these behaviours degrades to the older layout and does not draw broken lines. `probeStockDrawing()` never throws: the fonts it is run on load whatever it finds. `stockDrawingProbe.canvaskit.test.ts` runs the probe on CanvasKit, a real Skia, with both fonts.

`stockLine.ts` and the probe read Skia's enums only when a paragraph is built, not when they are imported, so a test that loads the preload service needs no more of its Skia stand-in than before.

Because the answer is only known once fonts have loaded, anything keyed on the layout must ask `usesStockLayout` at use time, never at module scope.

## Geometry

`dkPageGeometry(contentWidth, stockLayout, linePitch, minLinePitch)` in `services/mushaf/dkPageGeometry.ts` is the one place that turns a content width into the text column and the text size. The paged view (`SkiaPage`), the vertical view (`continuousRenderConstants.ts`) and `MushafPageIcon` all take their numbers from it, so a page is always justified for the size it is drawn at.

- The column is the same as the older layout's: margins of 400 units on a page of 17,000.
- The stock layout puts 16,400 units in that column, so `fontSize = lineWidth * FONTSIZE / STOCK_LINE_UNITS`.
- `linePitch` is the distance from one line to the next. Where it is under the family's least line distance at that size (`minLinePitch`, from `stockMinLinePitch(fontFamily)`: `STOCK_MIN_LINE_PITCH`, 1.683 em, or `INDOPAK_MIN_LINE_PITCH`, 1.8 em, for the IndoPak text), the letters are sized down to it, never under the older layout's size, and the column narrows with them. This happens on 375 × 667 pt phones, on an iPad mini in landscape and in an unfolded phone's window, and for the IndoPak text also in a phone's vertical view, whose lines are at most 1.72 em apart at the full size.
- A line always holds `STOCK_LINE_UNITS` whatever the screen, so one justification of a page serves every screen.

## The line's text

The stock layout sets a line's text with one change: a rub' el hizb mark (`۞`) is followed by a space. `quranTextService.getStockLine(page, lineIndex)` returns that text (`StockLine.text`), where the spaces were added (`insertedSpaces`), and its words and spaces (`info`).

Every overlay (highlights, tajweed colours, selection, hit testing) still indexes into the line text of `getLineText`. Two pairs of functions convert:

- `toStockIndex` / `toSourceIndex` (`dkStockLayout.ts`) between the line text and the stock text;
- `stockParagraphIndex` / `stockSourceIndex` (`stockLine.ts`) between the line text and the drawn paragraph, which holds one more character at its start (the override).

`JustResultByLine.fontFeatures` of a stock line is keyed by index in the **stock text**.

## Justification

`JustService.justifyLine()` hands a stock family to `justifyStockLine()`, which follows digitalkhatt.org's reference justifier:

1. The line and each word are measured as one right-to-left run, in whole font units (`measureStockText`, at one px a unit).
2. If the line is short, every space grows by up to its own width, and the space beside a verse number by up to twice that.
3. If it is still short, letters are lengthened: in `DigitalKhattV2` by the same lookups as the older layout (`applyExperimentalJust`), in `DigitalKhattIndoPak` by the reference's IndoPak rules (`applySimpleJust`, see [IndoPak](#indopak)). A step is taken only while the sum stays under the line's width.
4. What is left goes to the spaces evenly.
5. If the line is long, nothing is lengthened and `xScale = desiredWidth / lineWidth` narrows it where it is drawn.

`simpleSpacing` and `ayaSpacing` are in font units. `fontSizeRatio` is always 1. A basmala line and a surah header get a neutral result.

`getLineInfo(page, lineIndex, fontFamily)` gives the stock widths of the short centred lines when the family is a stock one, so every caller that justifies or places a line passes the family.

### Known properties

- A lengthening step's gain is measured on its word alone. Where the font sets two words closer than a space apart, the line gains a little more or less than was counted. 55 of the 8,820 Hafs text lines end 100 to 350 font units off their width (page 330 line 12 is 350 wider, about 2%). The reference renderer has the same property. `stockLineX` centres such a line on the column. Do not "fix" this without deciding that the layout should differ from the reference.
- 2,590 of the 8,820 text lines are narrowed sideways, half of them by under 5%, the most by 22% (page 566 line 15). The older layout shrinks 662 lines instead.
- `STOCK_LINE_WIDTHS` was measured, to a hundredth of the line, on an existing rendering of this layout in the same typeface. digitalkhatt.org's own table differs on most of these lines.

## Drawing

`SkiaLine` builds a stock line with `buildStockParagraph()` (`components/mushaf/skia/stockLine.ts`):

- The paragraph starts with a RIGHT-TO-LEFT OVERRIDE, which keeps the verse numbers (digits) in the words' run, so SkParagraph shapes the line as one run and the font's spacing between particular words applies, as it did where the line was justified.
- Every block is at one font size. A run of letters with one colour and no feature of its own is one block. A lengthened letter is a block of its own.
- A gap's extra width is set as `wordSpacing` on the space and on every block of the word before it. SkParagraph adds a block's `wordSpacing` after a space only when both the space and the cluster drawn next to it carry one.
- The paragraph is laid out `stockLayoutWidth(pageWidth)` wide (a whole number: SkParagraph lays out in the floor of the width it is given) and placed by `stockLineX()`.
- A narrowed line is drawn through `<Group transform={[{translateX: xPos}, {scaleX: xScale}]}>`. Highlight rects are narrowed the same way, and the hit test divides the touch's x by `xScale` and maps the paragraph's index back with `charIndexOf` (`ParagraphHitInfo`).
- The weight setting strokes the same paragraph. Blocks of one colour share a stroke paint.

A basmala line takes `stockLineSetting(2, fontSize)`: the `basm` feature on the whole line at `STOCK_BASMALA_SIZE` of the text size, with the text's line box, so it stands where a line of text would.

## Caches

- `MushafLayoutCacheService`: `SCHEMA_VERSION` is 13, and `layoutFontKey(fontFamily)` adds `+stock` to the family when it is set the stock way. A stock layout and an older one of the same family are stored apart, so a launch whose probe fails never reads the other's layouts. The layouts of the IndoPak text are kept under its own data identity (`getIndoPakTextIdentityKey`), which the prune keeps beside Hafs's.
- `JustService`'s in-memory layouts are kept apart the same way (`getPageLayoutCache`).
- `lineFitCache`: `LINE_FIT_FORMAT` is 2, because the newer font file draws other widths. The IndoPak text did not change it: a fit is keyed by its text and its family, and the IndoPak face now draws only the IndoPak text.
- `quranTextService.clearCaches()` clears the stock lines with the rest.

## Changing it safely

1. Keep `justifyStockLine()` identical to the reference justifier unless the difference is the point of the change. The Jest suites under `services/mushaf/__tests__/` and `components/mushaf/skia/__tests__/` (`dkStockLayout`, `dkPageGeometry`, `JustificationService.stock`, `JustificationService.indopak.golden`, `QuranTextService.stockLine`, `stockLine`, `stockDrawingProbe`, `stockDrawingProbe.canvaskit`, `stockSkiaLine`) pin the rules above.
2. If you change how a line is built in `buildStockParagraph()`, make the probe check the same construction, or a Skia that mishandles it will not be caught.
3. After a change to the justifier, the geometry or the font file, bump `SCHEMA_VERSION` (and `LINE_FIT_FORMAT` for a font change).
4. Look at pages 1, 2, 50, 255, 566, 600, 602, 603 and 604, in the paged and the vertical view, on a small phone and on an iPad mini in landscape. They hold the centred lines, the most narrowed line, and the screens where the column narrows.
5. Check Madani 1405 too. Nothing here should change a pixel of it.
6. After a change to the IndoPak rules, run `scripts/indopak/compare-justifier.mjs` (see [IndoPak](#indopak)), and look at IndoPak pages 1, 2, 3, 50, 566 and 604.

## IndoPak

### The text

The IndoPak option draws DigitalKhatt's own IndoPak text: the text that digitalkhatt.org sets in its IndoPak 15-line mushaf with the same font (`data/mushaf/indopak/DigitalKhattIndoPak.otf`). `scripts/indopak/sources/` holds a copy of it, vendored unchanged (`SOURCES.md` there gives the commit, the checksums and the licence), and `scripts/indopak/build-indopak-words.mjs` turns it into `data/mushaf/digitalkhatt/dk_words_indopak.db`: the text's words in the 83,668 word slots of the Hafs words DB, with the same ids and verse keys, so the verse map, the overlays and the word lookups work on it as on the Uthmani words. `build-indopak-words.mjs --check` fails when the DB is not what the copy gives. The reference renderer's own adjustment of its text (`adjustText`, joiners around a hamza or a madda) changes none of it: the text already has them.

`digitalKhattDataService` serves these words to the page lines (`getLineText`, `getWordText`, `getWordInfo`) only while the reader shows Hafs under `dk_indopak` and the words have loaded: `pageText` is then `'indopak'`. A basmala line then holds the IndoPak basmala (the text of 1:1). Until they load, or where they fail, the page draws the Uthmani words in `DigitalKhattV2`: a page draws the `DigitalKhattIndoPak` face for the IndoPak text and for nothing else (`getPageText` in `pageOverlays.ts`). The words' SHA-256 joins the data identity (`.indopak-<sha8>` in the layout identity key), so the layouts of one text are never read for the other, and a change of `pageText` notifies like a commit (the cache version, the rewayah listeners, then the cache listeners).

Its verse markers take other forms than the Uthmani ones: pause marks can follow a marker's number, the Fatiha's basmala ends in a marker with no number, and slot 1:7:4 ends in a verse number joined to its word by a disputed-end-of-ayah sign (U+08E2), where the count that does not number the basmala ends the Fatiha's verse 6. `TRAILING_VERSE_MARKER` (`lineWordSpans.ts`) keeps each of these out of its word, so a highlight or a word's text holds the word alone. The 117 U+08E2 signs with no number stay part of their words, like the pause marks joined to every other word.

Outside the mushaf page (the player, the reading and continuous lists, share cards, word study, the settings previews) IndoPak shows the Uthmani words in `DigitalKhattV2` (`getDkFontFamily`); React Native text never loads the IndoPak face. Tajweed colours are off while the IndoPak text is drawn: the tajweed data is mapped onto the Uthmani words.

### The lines

The text is set on the shared 604-page Madani lines (`digital-khatt-15-lines.db`): its pages, line breaks, juz and hizb are Madani 1421's. A line holds 16,400 units, and the 30 centred lines take the same `STOCK_LINE_WIDTHS`. Its letters are sized for 1.8 em between lines rather than 1.683 (`INDOPAK_MIN_LINE_PITCH`, see [Geometry](#geometry)), because its marks reach further below a line: of the 82 surah headers with a line above them on their page, the marks under that line reached the header's frame at 1.683 em at 58 on a 375 × 667 pt phone (the Madani 1421 text: 38), at 36 on a 360 × 740 pt phone and at 28 in the vertical view of a 393 × 852 pt phone; at 1.8 em, at 35, 4 and 4. A page is justified for 16,400 units a line whatever the size its letters are drawn at, so this leaves the stored layouts valid (no `SCHEMA_VERSION` bump). The font's own space is 200 units, twice the Madani font's. A stored spacing is `SPACEWIDTH` plus what a gap takes over the font's own space, so `stockLine.ts` draws it right for either font, and the older layout widens an IndoPak space through `fontSpaceWidth` (`justifiedSpace.ts`).

### The rules

`JustService` lengthens the letters of a `DigitalKhattIndoPak` line with the rules the reference gives its IndoPak mushaf (`applySimpleJust` in `ClientApp/src/app/components/hbmedina/just.service.ts`), ported into `JustificationService.ts` with its letter patterns (MIT, see `THIRD_PARTY_LICENSES.md`), in the stock layout and in the older one alike. Each word takes one rule at most, found as the reference finds it: a wider final form of its last letter; else, unless the word ends in a yeh, a kashida after a hah or before the ascendant that ends it; else, from its last subword back, the first pattern of the whole set that a subword matches (those two, a kashida before a final letter, between two teeth, before a reh, before a lam or another letter, or a wider kaf). The words are taken from the last to the first, at two levels, and the lengthening stops at the first step that would pass the line's width.

`JustificationService.indopak.golden.test.ts` checks the port on CanvasKit, with the real font, against 238 lines the reference justified (`services/mushaf/__fixtures__/indopakJustifierGolden.json`, written by `scripts/indopak/justifier-golden.mjs`): every rule the reference applies anywhere on the 604 pages is applied on some of them. `scripts/indopak/compare-justifier.mjs <digitalkhatt.org checkout> <harfbuzzjs 0.4.5 folder>` runs the reference on every line of the 604 pages and prints each line where JustService differs; it finds none.

### Numbers

On the 604 pages there are 8,820 lines of text. 2,353 are filled by their spaces alone and 2,179 have letters lengthened. 4,288 are wider than their line and are narrowed sideways: 1,666 of them by under 5%, half by under 6.6%, the most by 29% (page 566 line 15). 9 of the 30 centred lines are narrowed. On its own 610 pages, at the same 16,400 units, the reference narrows 4,018 of the 8,906 lines it justifies, the most by 24% (page 369 line 7): the IndoPak text is wide for this line on either layout.

### What the 610-page layout would add

DigitalKhatt sets the same text on 610 pages of its own (9,131 lines, in `scripts/indopak/sources/quran_text_indopak_15.json`). Drawing those pages would add, on top of this:

- the 610-page lines: a layout of IndoPak's own (pages, line breaks, surah name and basmala lines), which the vendored text already holds and the build already checks against the legacy `qudratullah-indopak-15-lines.db` on all 9,131 lines;
- a page count that is not 604 everywhere a page number is kept or shown: navigation, bookmarks, the page of a verse, the surah, juz and hizb starts, the continuous views, follow-along;
- the reference's IndoPak widths of its 56 centred lines: lines 2 to 8 of pages 1 and 2 (line 2 at 0.56 of the line, the others at 0.7), and the 42 lines of `indoPak15LineWidths` in `ClientApp/src/app/services/qurantext.service.ts` (the last line of a surah, on pages 255 to 610, at 0.3 to 0.9 of the line);
- its own cache identity, beside this one.

Nothing here stands in its way: the words DB keeps the Hafs slots, and the rules and the font do not depend on the lines.
