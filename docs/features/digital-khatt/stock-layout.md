# The Stock Layout (Madani 1421)

The Madani 1421 option (`dk_v2`, font family `DigitalKhattV2`) is set the way DigitalKhatt's reference renderer (digitalkhatt.org) sets the New Madina typeface. The code calls this **the stock layout**. Madani 1405 and IndoPak keep the layout that `justification-engine.md` and `rendering-pipeline.md` describe, which this page calls the older layout.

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

The 30 centred-line widths were measured on the Hafs text. Another rewayah's text on such a line can be a little wider than its width, and is then narrowed like any overfull line: of the 30 lines, Hafs has 5 narrowed (the most, 528:9, by 3%) and al-Bazzi and Qunbul 6 (the most, 593:2, by 5%).

## The switch

`usesStockLayout(fontFamily)` in `services/mushaf/dkStockLayout.ts` is the one question every caller asks. It is true when both hold:

1. the family is listed in `STOCK_FAMILIES` (only `DigitalKhattV2`);
2. this build's Skia has been seen to draw such a line right.

The second part is a start-up check. `MushafPreloadService.loadSkiaFonts` runs `probeStockDrawing(fontMgr)` (`components/mushaf/skia/stockDrawingProbe.ts`) on the loaded fonts before the font provider is published, so no page draws before the answer is known. The probe sets one line of text and checks four things the layout rests on and no SkParagraph interface promises:

1. a RIGHT-TO-LEFT OVERRIDE character takes no room;
2. a line's width follows its font size (a line is justified at `FONTSIZE` and drawn at the screen's size, with no fit pass after);
3. a line cut into blocks is as wide as the line set in one block;
4. `wordSpacing` on a space and on the word before it widens each gap by exactly that many px, the gaps beside a verse number included.

Checks 3 and 4 measure the line as `buildStockParagraph()` builds it, cut both ways a drawn line is: a block a letter (the finest cut, as where every letter has another colour than the one before it) and a block a word.

Where a check fails or Skia throws, `setStockDrawingSupported(false)` stays in force: Madani 1421 keeps the older layout (with the same font file), a warning is logged, and Sentry gets one `stock-drawing-unsupported` message that names the check and, for 3 and 4, the cut. So a Skia upgrade that changes one of these behaviours degrades to the older layout and does not draw broken lines. `probeStockDrawing()` never throws: the fonts it is run on load whatever it finds.

`stockLine.ts` and the probe read Skia's enums only when a paragraph is built, not when they are imported, so a test that loads the preload service needs no more of its Skia stand-in than before.

Because the answer is only known once fonts have loaded, anything keyed on the layout must ask `usesStockLayout` at use time, never at module scope.

## Geometry

`dkPageGeometry(contentWidth, stockLayout, linePitch)` in `services/mushaf/dkPageGeometry.ts` is the one place that turns a content width into the text column and the text size. The paged view (`SkiaPage`) and the vertical view (`continuousRenderConstants.ts`) take their numbers from it, so a page is always justified for the size it is drawn at. `MushafPageIcon`, which no screen renders, follows it too.

- The column is the same as the older layout's: margins of 400 units on a page of 17,000.
- The stock layout puts 16,400 units in that column, so `fontSize = lineWidth * FONTSIZE / STOCK_LINE_UNITS`.
- `linePitch` is the distance from one line to the next. Where it is under `STOCK_MIN_LINE_PITCH` (1.683 em) at that size, the letters are sized down to it, never under the older layout's size, and the column narrows with them. This happens on 375 × 667 pt phones, on an iPad mini in landscape and in an unfolded phone's window.
- A line always holds `STOCK_LINE_UNITS` whatever the screen, so one justification of a page serves every screen.

The vertical view stacks its pages with no gap, and the marks under a page's last line are drawn into the first line of the page below (`canvasBottomOverflow`). `SkiaSurahHeader` leaves the top 0.08 of a title's line to the line above it when there is one. For a family set the stock way, whose larger letters reach further down, `MushafPageContent` counts the last line of the page above as that line (`hasLineAbove`) for a title that opens any page but page 1. Measured with Madani 1421 in Hafs on a 393 × 852 pt phone, the line above then touches 7 of the 31 titles that open a page after page 1 instead of 28, and on a 375 × 667 pt phone 15 instead of 30. The older layout and Mushaf 1440's own pages keep a page-opening title at the top of its line.

## The line's text

The stock layout sets a line's text with one change: a rub' el hizb mark (`۞`) is followed by a space. `quranTextService.getStockLine(page, lineIndex)` returns that text (`StockLine.text`), where the spaces were added (`insertedSpaces`), and its words and spaces (`info`).

Every overlay (highlights, tajweed colours, selection, hit testing) still indexes into the line text of `getLineText`. Two pairs of functions convert:

- `toStockIndex` / `toSourceIndex` (`dkStockLayout.ts`) between the line text and the stock text;
- `stockParagraphIndex` / `stockSourceIndex` (`stockLine.ts`) between the line text and the drawn paragraph, which holds one more character at its start (the override).

`JustResultByLine.fontFeatures` of a stock line is keyed by index in the **stock text**.

`getLineInfo` reads a stock line's words with three differences from the older layout, each measured on the reference pages:

- A standalone hamza (`ء`) stays in the subword before it and ends that subword, like any letter that does not join the next one. The letter before it (`شَيْءٍ`, `دِفْءࣱ`) is then not lengthened as a word's last letter.
- The space of `إِلْ يَاسِينَ` (37:130), one word written in two parts, stays inside its word at the font's width (`isInnerWordSpace`). The rewayat that read `ءَالِ يَاسِينَ` there have two words.
- The space before a verse number that follows a teh marbuta or hamza standing alone under an open dammatan (`غَبَرَةࣱ ۝`) is `STOCK_DAMMATAN_GAP_KERN` (70 font units) narrower than its spacing (`stockSpaceKern`, kept in `LineTextInfo.spaceKerns`). All 15 such gaps on the 604 Hafs pages are drawn narrower, and no other ending before a verse number is.

## Justification

`JustService.justifyLine()` hands a stock family to `justifyStockLine()`, which follows digitalkhatt.org's reference justifier:

1. The line and each word are measured as one right-to-left run, in whole font units (`measureStockText`, at one px a unit).
2. If the line is short, every space grows by up to its own width, and the space beside a verse number by up to twice that.
3. If it is still short, the same lookups as the older layout lengthen letters (`applyExperimentalJust`). A step is taken only while the sum stays under the line's width.
4. What is left goes to the spaces evenly.
5. If the line is long, nothing is lengthened and `xScale = desiredWidth / lineWidth` narrows it where it is drawn. Then `stockNarrowedLengthenings` lengthens the letter after a joining letter that carries a dagger alef, as the reference pages do on a narrowed line: a tah or zah by one step of `cv02` for each full 5% of narrowing, a sad or dad by one step of `cv01` below 0.92, and the alef of `يَٰٓـٔ͏َادَمُ` by one step of `cv02` below 0.93. The line keeps its `xScale` and is drawn that much wider, centred on the column.

The line's width counts each space's `spaceKerns` off before steps 2 to 5.

`simpleSpacing` and `ayaSpacing` are in font units. `fontSizeRatio` is always 1. A basmala line and a surah header get a neutral result.

`getLineInfo(page, lineIndex, fontFamily)` gives the stock widths of the short centred lines when the family is a stock one, so every caller that justifies or places a line passes the family.

### Known properties

- A lengthening step's gain is measured on its word alone. Where the font sets two words closer than a space apart, the line gains a little more or less than was counted. 55 of the 8,820 Hafs text lines end 100 to 350 font units off their width (page 330 line 12 is 350 wider, about 2%). The reference renderer has the same property. `stockLineX` centres such a line on the column. Do not "fix" this without deciding that the layout should differ from the reference.
- 2,590 of the 8,820 text lines are narrowed sideways, half of them by under 5%, the most by 22% (page 566 line 15). The older layout shrinks 662 lines instead.
- The reference pages appear to lengthen a letter after a dagger alef by any amount, and the font's lengthenings come in steps (about 60 font units for a tah's `cv02`). A narrowed line with such a letter can be up to 4 px wider or narrower at one word than the reference at 52 px a line's font size. A sad before a reh (456:8, 502:3) and a tatweel before a waw (527:6) have no lengthening in the font, and those lines keep the difference.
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

- `MushafLayoutCacheService`: `SCHEMA_VERSION` is 13, and `layoutFontKey(fontFamily)` adds `+stock` to the family when it is set the stock way. A stock layout and an older one of the same family are stored apart, so a launch whose probe fails never reads the other's layouts.
- `JustService`'s in-memory layouts are kept apart the same way (`getPageLayoutCache`).
- `lineFitCache`: `LINE_FIT_FORMAT` is 2, because the newer font file draws other widths.
- `quranTextService.clearCaches()` clears the stock lines with the rest.

## Changing it safely

1. Keep `justifyStockLine()` identical to the reference justifier unless the difference is the point of the change. The differences now are the narrower spaces, the inner-word space, the hamza subwords and the lengthenings on a narrowed line, above. The Jest suites under `services/mushaf/__tests__/` and `components/mushaf/skia/__tests__/` (`dkStockLayout`, `dkPageGeometry`, `JustificationService.stock`, `QuranTextService.stockLine`, `stockLine`, `stockDrawingProbe`, `stockSkiaLine`) pin the rules above.
2. If you change how a line is built in `buildStockParagraph()`, make the probe check the same construction, or a Skia that mishandles it will not be caught.
3. After a change to the justifier, the geometry or the font file, bump `SCHEMA_VERSION` (and `LINE_FIT_FORMAT` for a font change).
4. Look at pages 1, 2, 50, 255, 566, 600, 602, 603 and 604, in the paged and the vertical view, on a small phone and on an iPad mini in landscape. They hold the centred lines, the most narrowed line, and the screens where the column narrows.
5. Check Madani 1405 and IndoPak too. Nothing here should change a pixel of them.
