# The Stock Layout (Madani 1421, Madani 1441 and IndoPak)

The Madani 1421 option (`dk_v2`, font family `DigitalKhattV2`) is set the way DigitalKhatt's reference renderer (digitalkhatt.org) sets the New Madina typeface. The IndoPak option (`dk_indopak`, font family `DigitalKhattIndoPak`) is set the way the same renderer sets its IndoPak typeface, with DigitalKhatt's own IndoPak text and IndoPak justification rules, on the lines of Madani 1421, the 1421H print's (see [IndoPak](#indopak)). The code calls this **the stock layout**. Madani 1405 keeps the layout that `justification-engine.md` and `rendering-pipeline.md` describe, which this page calls the older layout.

The Madani 1441 option (`dk_1441`) is Madani 1421's typeface set the same way, on the line breaks of the 1441H print: see [Madani 1441](#madani-1441-the-1441h-prints-lines).

Read this before changing `dkStockLayout.ts`, `dkPageGeometry.ts`, `stockLine.ts`, `stockDrawingProbe.ts`, `mushafLineLayout.ts`, or the stock branches of `JustificationService`, `QuranTextService`, `SkiaLine` and `SkiaPage`.

## What differs from the older layout

|                         | Older layout                                              | Stock layout                                                                                                          |
| ----------------------- | --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| Font units a line holds | 18,000                                                    | 16,400 (`STOCK_LINE_UNITS`), so the letters are about a tenth larger in the same column                               |
| A line that is short    | spaces barely stretch, letters are lengthened             | a space stretches by up to its own width (twice that beside a verse number), then letters are lengthened              |
| A line that is long     | drawn at a smaller size (`fontSizeRatio`)                 | keeps its size and is narrowed sideways (`xScale`)                                                                    |
| How a line is shaped    | word by word, a space widened through its own font size   | the whole line as one right-to-left run, a gap widened through `wordSpacing`                                          |
| Short centred lines     | `madinaLineWidths` in `QuranTextService`                  | `STOCK_LINE_WIDTHS`, 30 lines (`STOCK_LINE_WIDTHS_1441` on the 1441H print's lines)                                   |
| Basmala                 | see `rendering-pipeline.md`                               | the font's `basm` form at 0.9 of the text size (`STOCK_BASMALA_SIZE`), in the text's line box, on the text's baseline |
| Rub' el hizb mark       | joined to the word it opens                               | followed by a space that stretches like the one beside a verse number                                                 |

The font file (`data/mushaf/digitalkhatt/DigitalKhattFont.otf`) is DigitalKhatt's current New Madina build. Every Madani 1421 and Madani 1441 text in the app is drawn with it, not only the mushaf page: React Native text in the `DigitalKhattV2` family, the widgets, the player's verse view, share cards. The file is not behind the switch below: where the start-up check fails, a page keeps the older layout and is still drawn with this file.

## Which pages take it

Every mushaf page drawn in the `DigitalKhattV2` family:

- Madani 1421, in all eight rewayat (no rewayah has a family of its own);
- Madani 1441, in all eight rewayat, on the 1441H print's lines;
- Mushaf 1440's pages of a rewayah other than Hafs, which are drawn in this family (`getDkFontFamily`).

Every mushaf page drawn in the `DigitalKhattIndoPak` family: IndoPak, which is Hafs only, once its text has loaded (see [IndoPak](#indopak)).

The 30 centred-line widths were measured on the Hafs text. Another rewayah's text on such a line can be a little wider than its width, and is then narrowed like any overfull line: of the 30 lines, Hafs has 5 narrowed (the most, 528:9, by 3%) and al-Bazzi and Qunbul 6 (the most, 593:2, by 5%). On the 1441H print's lines Hafs has 4 (the most, 586:1, by 3%) and al-Bazzi and Qunbul 5 (593:2 again).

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

`probeStockDrawing()` returns the families that passed, and `setStockDrawingSupported(families)` turns the stock layout on for those only. A family whose check fails, or where Skia throws, keeps the older layout (with the same font file): Madani 1421 and Madani 1441 where `DigitalKhattV2` fails, IndoPak where `DigitalKhattIndoPak` does. A warning is logged, and Sentry gets one `stock-drawing-unsupported` message for it that names the family, the check and, for 3 and 4, the cut. The other family is set the stock way all the same. So a Skia upgrade that changes one of these behaviours degrades to the older layout and does not draw broken lines. `probeStockDrawing()` never throws: the fonts it is run on load whatever it finds. `stockDrawingProbe.canvaskit.test.ts` runs the probe on CanvasKit, a real Skia, with both fonts.

`stockLine.ts` and the probe read Skia's enums only when a paragraph is built, not when they are imported, so a test that loads the preload service needs no more of its Skia stand-in than before.

Because the answer is only known once fonts have loaded, anything keyed on the layout must ask `usesStockLayout` at use time, never at module scope.

## Geometry

`dkPageGeometry(contentWidth, stockLayout, linePitch, minLinePitch)` in `services/mushaf/dkPageGeometry.ts` is the one place that turns a content width into the text column and the text size. The paged view (`SkiaPage`) and the vertical view (`continuousRenderConstants.ts`) take their numbers from it, so a page is always justified for the size it is drawn at. `MushafPageIcon`, which no screen renders, follows it too.

- The column is the same as the older layout's: margins of 400 units on a page of 17,000.
- The stock layout puts 16,400 units in that column, so `fontSize = lineWidth * FONTSIZE / STOCK_LINE_UNITS`.
- `linePitch` is the distance from one line to the next. Where it is under the family's least line distance at that size (`minLinePitch`, from `stockMinLinePitch(fontFamily)`: `STOCK_MIN_LINE_PITCH`, 1.683 em, or `INDOPAK_MIN_LINE_PITCH`, 1.8 em, for the IndoPak text), the letters are sized down to it, never under the older layout's size, and the column narrows with them. This happens on 375 × 667 pt phones, on an iPad mini in landscape and in an unfolded phone's window, and for the IndoPak text also in the vertical view on every screen, whose lines are at most a tenth of the content width apart: 1.72 em at the full size.
- A line always holds `STOCK_LINE_UNITS` whatever the screen, so one justification of a page serves every screen.

The vertical view stacks its pages with no gap, and the marks under a page's last line are drawn into the first line of the page below (`canvasBottomOverflow`). `SkiaSurahHeader` leaves the top 0.08 of a title's line to the line above it when there is one. For a family set the stock way, whose larger letters reach further down, `MushafPageContent` counts the last line of the page above as that line (`hasLineAbove`) for a title that opens any page but page 1: `DigitalKhattV2` (Madani 1421 and Madani 1441) and `DigitalKhattIndoPak` (IndoPak), each once the start-up check has passed it. Measured with Madani 1421 in Hafs on a 393 × 852 pt phone, the line above then touches 7 of the 31 titles that open a page after page 1 instead of 28, and on a 375 × 667 pt phone 15 instead of 30. Madani 1441 has 49 such titles: see [A title that opens a page](#a-title-that-opens-a-page-in-the-vertical-view). IndoPak, on the same 31 pages as Madani 1421: 1 of them touched instead of 15 on a 393 × 852 pt phone, and 10 instead of 26 on a 375 × 667 pt phone, where its letters are at the older layout's size and its lines 1.72 em apart. The one is the title of page 602 (surah 106), whose frame the tanwin under the last word of 105:5 reaches on every screen measured: on a 430 × 932 pt phone and an 820 × 1180 pt iPad it is the only one touched too, instead of 25 and 22. The older layout and Mushaf 1440's own pages keep a page-opening title at the top of its line.

## The line's text

The stock layout sets a line's text with one change: a rub' el hizb mark (`۞`) is followed by a space. `quranTextService.getStockLine(page, lineIndex)` returns that text (`StockLine.text`), where the spaces were added (`insertedSpaces`), and its words and spaces (`info`).

Every overlay (highlights, tajweed colours, selection, hit testing) still indexes into the line text of `getLineText`. Two pairs of functions convert:

- `toStockIndex` / `toSourceIndex` (`dkStockLayout.ts`) between the line text and the stock text;
- `stockParagraphIndex` / `stockSourceIndex` (`stockLine.ts`) between the line text and the drawn paragraph, which holds one more character at its start (the override).

`JustResultByLine.fontFeatures` of a stock line is keyed by index in the **stock text**.

`getStockLine` reads a stock line's words with three differences from the older layout, each measured on the reference pages of the New Madina typeface. They are not set for the IndoPak family (`getStockLine(page, line, fontFamily)`), which keeps the reference justifier's reading:

- A standalone hamza (`ء`) stays in the subword before it and ends that subword, like any letter that does not join the next one. The letter before it (`شَيْءٍ`, `دِفْءࣱ`) is then not lengthened as a word's last letter.
- The space of `إِلْ يَاسِينَ` (37:130), one word written in two parts, stays inside its word at the font's width (`isInnerWordSpace`). The rewayat that read `ءَالِ يَاسِينَ` there have two words.
- The space before a verse number that follows a teh marbuta or hamza standing alone under an open dammatan (`غَبَرَةࣱ ۝`) is `STOCK_DAMMATAN_GAP_KERN` (70 font units) narrower than its spacing (`stockSpaceKern`, kept in `LineTextInfo.spaceKerns`). All 15 such gaps on the 604 Hafs pages are drawn narrower, and no other ending before a verse number is.

## Justification

`JustService.justifyLine()` hands a stock family to `justifyStockLine()`, which follows digitalkhatt.org's reference justifier:

1. The line and each word are measured as one right-to-left run, in whole font units (`measureStockText`, at one px a unit).
2. If the line is short, every space grows by up to its own width, and the space beside a verse number by up to twice that.
3. If it is still short, letters are lengthened: in `DigitalKhattV2` by the same lookups as the older layout (`applyExperimentalJust`), in `DigitalKhattIndoPak` by the reference's IndoPak rules (`applySimpleJust`, see [IndoPak](#indopak)). A step is taken only while the sum stays under the line's width.
4. What is left goes to the spaces evenly.
5. If the line is long, nothing is lengthened and `xScale = desiredWidth / lineWidth` narrows it where it is drawn. Then `stockNarrowedLengthenings` lengthens the letter after a joining letter that carries a dagger alef, as the reference pages do on a narrowed line: a tah or zah by one step of `cv02` for each full 5% of narrowing, a sad or dad by one step of `cv01` below 0.92, and the alef of `يَٰٓـٔ͏َادَمُ` by one step of `cv02` below 0.93. The line keeps its `xScale` and is drawn that much wider, centred on the column. IndoPak lines are narrowed as the reference justifier narrows them, with no lengthening.

The line's width counts each space's `spaceKerns` off before steps 2 to 5.

`simpleSpacing` and `ayaSpacing` are in font units. `fontSizeRatio` is always 1. A basmala line and a surah header get a neutral result.

`getLineInfo(page, lineIndex, fontFamily)` gives the stock widths of the short centred lines when the family is a stock one, so every caller that justifies or places a line passes the family.

### Known properties

- A lengthening step's gain is measured on its word alone. Where the font sets two words closer than a space apart, the line gains a little more or less than was counted. 55 of the 8,820 Hafs text lines end 100 to 350 font units off their width (page 330 line 12 is 350 wider, about 2%). The reference renderer has the same property. `stockLineX` centres such a line on the column. Do not "fix" this without deciding that the layout should differ from the reference.
- In Madani 1421, 2,590 of the 8,820 Hafs text lines are narrowed sideways, half of them by under 5%, the most by 22% (page 566 line 15). The older layout shrinks 602 lines instead. On the 1441H print's lines (Madani 1441) 2,632 are, the most by 28%: see [How much is narrowed](#how-much-is-narrowed). Of the IndoPak text's 8,820 lines 4,288 are, the most by 29%: see [Numbers](#numbers).
- The reference pages appear to lengthen a letter after a dagger alef by any amount, and the font's lengthenings come in steps (about 60 font units for a tah's `cv02`). A narrowed line with such a letter can be up to 4 px wider or narrower at one word than the reference at 52 px a line's font size. A sad before a reh (456:8, 502:3) and a tatweel before a waw (527:6) have no lengthening in the font, and those lines keep the difference.
- `STOCK_LINE_WIDTHS` was measured, to a hundredth of the line, on an existing rendering of this layout in the same typeface. digitalkhatt.org's own table differs on most of these lines. Three widths of `STOCK_LINE_WIDTHS_1441` could not be measured and are derived (see [Width tables](#width-tables)).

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

- `MushafLayoutCacheService`: `SCHEMA_VERSION` is 14, and `layoutFontKey(fontFamily)` adds `+stock` to the family when it is set the stock way. A stock layout and an older one of the same family are stored apart, so a launch whose probe fails never reads the other's layouts. The layouts of the IndoPak text are kept under its own data identity (`getIndoPakTextIdentityKey`), which the prune keeps beside Hafs's three, one for each line layout (see [Caches of the two line layouts](#caches-of-the-two-line-layouts)).
- `JustService`'s in-memory layouts are kept apart the same way (`getPageLayoutCache`).
- `lineFitCache`: `LINE_FIT_FORMAT` is 2, because the newer font file draws other widths. The IndoPak text did not change it: a fit is keyed by its text and its family, and the IndoPak face now draws only the IndoPak text.
- `quranTextService.clearCaches()` clears the stock lines with the rest.
- Pages on the 1441H print's lines (Madani 1441) are kept apart from those on the 1421H print's, in storage and in memory: see [Caches of the two line layouts](#caches-of-the-two-line-layouts).

## Madani 1441: the 1441H print's lines

Madani 1441 (`dk_1441`, listed right after Madani 1421, `settings:mushafSettings.fonts.dk1441`) draws the same font file in the same family, `DigitalKhattV2`, set the stock way, with the same start-up check and the same fallback. Only its line breaks differ: they are those of the 1441H print, the lines Mushaf 1440 draws its glyphs on (`data/mushaf/qcf/qcf-pages.json`). It takes all eight rewayat, like Madani 1421. It is not the default, and a rewayah IndoPak cannot draw still falls back to Madani 1421 (`REWAYAH_FALLBACK_RENDERER`).

What changes on the page:

- The 604 pages begin and end on the same words, so every verse and every surah keeps its page (`getPageForVerse`, `getSurahStartPages` and `getPageToSurah` give the same answers).
- 375 pages break their lines elsewhere; 229 are the same in every respect, pages 1, 2 and 604 among them. No line of the 1441H print opens with a verse-end mark, where 573 lines of the 1421H layout do.
- 18 surah titles (surahs 4, 10, 22, 23, 24, 26, 27, 32, 33, 37, 38, 45, 47, 53, 60, 64, 65 and 80) open the surah's first page instead of ending the page before: page 76 gives an-Nisa's title to page 77. Those 18 pages hold their words in one line fewer, the 18 before them in one more.
- The list view's surah headers follow the title lines (`getReadingPageItems`), so under Madani 1441 these 18 surahs get theirs on their first page. A page on screen is not mounted again when the font changes, so `ReadingPageView` takes its items again on a change of line layout, for Hafs and for the other rewayat (`readingViews.lineLayout.test.tsx`).

### Where the lines come from

- `scripts/rewayah/gen-mushaf-tables-1441.mjs` writes `services/mushaf/mushafTables1441.generated.ts` (`PAGE_LINES_1441`) from `qcf-pages.json`, in the line code of `mushafTables.generated.ts`, whose verse index it shares. It checks the lines against the 1421H tables (every word once and in order, each page's line count and first and last word, the same 30 centred lines) and records the sha256 of `qcf-pages.json` and of the 1421H tables' data. `gen-manifest.mjs` fails while either changed since, and writes `MUSHAF_TABLES_1441_SHA256`, the sha256 of the module's data. `--check` fails when the module is not what the script would write now (`mushafTables1441.test.ts`).
- `loadPageLineRows(layout)` and `buildMushafLayout(layout)` take `'1421'`, the default for every caller that names none, or `'1441'`.
- `lineLayoutForRenderer(renderer)` (`mushafLineLayout.ts`) is `'1441'` for `dk_1441`, `'1421r'` for Madani 1421 (`dk_v2`, see [Madani 1421: page 254](#madani-1421-page-254)) and `'1421'` for every other font. Mushaf 1440 keeps the 1421H lines on its DigitalKhatt side: its word map (`qcfDkWordMap`) is of those lines.

### Switching

`DigitalKhattDataService.servedLineLayout` is the line layout of the font in the settings store: read on first use, then kept in step by a store subscription (`setLineLayout`), so a launch with Madani 1441 saved serves the 1441H lines whether the saved settings arrive before the pages load or after. A change of line layout:

1. restamps the data identity, whose `layoutSha8` names the tables of the lines served (`MUSHAF_TABLES_SHA256`, `MUSHAF_TABLES_1441_SHA256` or `MADANI_1421_LINES_SHA8`): `hafs@d6f5ffbd.b332b2c8` becomes `hafs@d6f5ffbd.9774529d`;
2. bumps the cache version;
3. runs the `onLineLayoutChange` listeners: `MushafPreloadService` clears the line texts and the in-memory layouts (`quranTextService.clearCaches()`);
4. wakes the cache subscribers, so a page on screen redraws on the new lines, with layouts keyed by the new identity.

A rewayah committed while the line layout changed is stamped with the lines served at the commit. `getRewayahDataIdentity(rewayah, layout)` gives either identity, served or not. The identity of the 1421H lines is the one every font had before Madani 1441, so Madani 1405 and Mushaf 1440 keep their keys, and IndoPak's adds `.indopak-<sha8>` to it (see [The text](#the-text)).

A change between IndoPak and Madani 1441 changes the page text as well. The store subscription that sets the line layout runs before the one that makes the page text follow the renderer, so `setLineLayout` settles the page text too, before step 2, and runs the `onRewayahChange` listeners after step 3 when it changed. From IndoPak to Madani 1441, the cache subscribers are woken once, on the Uthmani words on the 1441H lines: none sees the IndoPak text on those lines, which no font draws. From Madani 1441 to IndoPak, they are woken on the Uthmani words on the 1421H lines, and again once the IndoPak words have loaded (`DigitalKhattDataService.indopak.test.ts`).

### Width tables

`STOCK_LINE_WIDTHS_1441` (`dkStockLayout.ts`) widens or narrows the same 30 centred lines as `STOCK_LINE_WIDTHS`. 27 of them hold the same words on both prints' lines and keep their widths. Three begin one word later on the 1441H lines: the 1421H line opens with the end mark of the verse before, which the 1441H print sets at the end of the line above.

| Line   | Opens the 1421H line with | 1421H width | 1441H width |
| ------ | ------------------------- | ----------- | ----------- |
| 528:9  | ۝٦١                        | 0.52        | 0.48        |
| 600:10 | ۝٩                         | 0.71        | 0.64        |
| 602:11 | ۝٥                         | 0.86        | 0.79        |

No rendering of these lines in this typeface exists to measure, so their widths are derived: each is the width the line's words take with the spaces of the 1421H line at its width, unnarrowed, to a hundredth. That is the 1421H line less the mark and the space after it. The print bears them out to within two hundredths: its own widths of these lines (0.5194, 0.7131 and 0.8494 of a full line of its page), times 0.924, the middle ratio of a stock width to the print's width over the 14 centred lines after page 2 whose words did not move (the upper of the two middle values), give 0.480, 0.659 and 0.785. With every print width taken to three decimals, as first reported, these lines are 0.519, 0.713 and 0.849, the ratio is 0.9236, and they give 0.479, 0.659 and 0.784: only the rounding of the inputs differs.

The older layout, where the start-up check fails, has its own table for these lines (`madinaLineWidths1441` in `QuranTextService`), derived the same way. It changes one line: 600:10, from 0.84 to 0.77 (0.774 for Hafs, 0.775 for Warsh and Qalun). 528:9 and 602:11 have no width there on either print's lines: they are drawn at their natural width (`isNaturalWidthLine`).

### How much is narrowed

The 1441H print sets more words on some lines. On the stock layout, of the 8,820 Hafs text lines:

|                       | 1421H lines         | 1441H lines        |
| --------------------- | ------------------- | ------------------ |
| Narrowed              | 2,590               | 2,632              |
| `xScale` under 0.90   | 473                 | 562                |
| `xScale` under 0.85   | 95                  | 154                |
| `xScale` under 0.80   | 5                   | 22                 |
| The most narrowed     | 566:15, by 22%      | 507:7, by 28%      |

The 18 pages that take a surah title from the page before are the most condensed: their lines' mean `xScale` goes from 0.95 to 0.90, and 59 of their lines are under 0.85 (7 on the 1421H lines). In the other rewayat 2,632 to 2,991 lines are narrowed, the most again 507:7, by 29% in al-Bazzi and Qunbul. These numbers were measured with this justifier on CanvasKit.

### Madani 1421: page 254

The reference pages of Madani 1421 end line 6 of page 254 one word sooner than the 1421H tables: مَا, the second word of بَعْدَ مَا (13:37), opens line 7. The 1421H, 1405H and 1441H prints all keep بَعْدَ مَا together at the end of line 6, so this move is Madani 1421's alone.

- `MADANI_1421_LINE_MOVES` (`mushafLineLayout.ts`) lists it: page 254, line 6. `pageLineCodes('1421r')` (`mushafTables.ts`) takes the 1421H codes and gives each listed line one word fewer and the line after it one more. Every other line, page and verse page is the same as on the 1421H lines.
- The tables' identity is `MADANI_1421_LINES_SHA8`, the first 8 hex digits of the sha256 of `${MUSHAF_TABLES_SHA256}+254:6`. `mushafLineLayout.test.ts` checks it against the moves.
- Changing to Madani 1421 or from it is a change of line layout, run as for Madani 1441 (below): Madani 1421's layouts are stored and kept in memory (`+1421r`) apart from those of Madani 1405, IndoPak and Mushaf 1440, which keep theirs.

### Caches of the two line layouts

- `MushafLayoutCacheService` files a layout under the data identity (`dk:<font>:<rewayah>@<words>.<tables>:<page>`), so the layouts of each line layout are stored apart under the same `SCHEMA_VERSION`. `pruneStaleEntries` keeps those of every identity of a rewayah (`MUSHAF_LINE_LAYOUTS`: `'1421'`, `'1421r'`, `'1441'`), and for Hafs those of the IndoPak text, on the 1421H lines (`getIndoPakTextIdentityKey`).
- `JustService`'s in-memory partitions add `+1441` for pages on the 1441H lines and `+1421r` for Madani 1421's. The partitions of the 1421H lines keep their keys.
- `QuranTextService`'s line texts are kept by page and line index, so they are cleared on every change of line layout (above).

### Review pages

Look at pages 507, 499, 77, 377, 350 and 585 (the most narrowed lines and the most condensed pages), 76 (it gives its title to 77), 528, 600 and 602 (the centred lines whose width is derived), and 1, 2 and 604, in the paged and the vertical view. Switch between Madani 1421 and Madani 1441 with a page open: the page redraws on the other lines and nothing else moves. In the vertical view, scroll from 331 into 332 and from 506 into 507 too: see [A title that opens a page](#a-title-that-opens-a-page-in-the-vertical-view).

### A title that opens a page, in the vertical view

Madani 1441 is set the stock way, so in the vertical view a title that opens a page after page 1 takes the inset of a title in the middle of a page ([Geometry](#geometry)). It has 49 such titles: the 31 of Madani 1421 and the 18 it moves to a surah's first page. Measured in Hafs on a 393 × 852 pt phone, the last line of the page above touches 9 of them instead of 44: the 7 it touches on Madani 1421 (151, 282, 496, 582, 591, 602 and 604), and two moved titles, 415 (by 2 antialiased pixels) and 507. On Madani 1421, where these two end the page before (414:15 and 506:15), the line above touches them as well. On a 375 × 667 pt phone the line above touches 20 of the 49 instead of 48, on a 430 × 932 pt phone 8 instead of 44, and on an 820 × 1180 pt iPad 9 instead of 44.

## IndoPak

### The text

The IndoPak option draws DigitalKhatt's own IndoPak text: the text that digitalkhatt.org sets in its IndoPak 15-line mushaf with the same font (`data/mushaf/indopak/DigitalKhattIndoPak.otf`). `scripts/indopak/sources/` holds a copy of it, converted to JSON with its text unchanged (`SOURCES.md` there gives the commit, the checksums, the conversion and the licence), and `scripts/indopak/build-indopak-words.mjs` turns it into `data/mushaf/digitalkhatt/dk_words_indopak.db`: the text's words in the 83,668 word slots of the Hafs words DB, with the same ids and verse keys, so the verse map, the overlays and the word lookups work on it as on the Uthmani words. `build-indopak-words.mjs --check` fails when the DB is not what the copy gives. The reference renderer's own adjustment of its text (`adjustText`, joiners around a hamza or a madda) changes none of it: the text already has them.

`digitalKhattDataService` serves these words to the page lines (`getLineText`, `getWordText`, `getWordInfo`) only while the reader shows Hafs under `dk_indopak` and the words have loaded: `pageText` is then `'indopak'`. A basmala line then holds the IndoPak basmala (the text of 1:1). Until they load, or where they fail, the page draws the Uthmani words in `DigitalKhattV2`: a page draws the `DigitalKhattIndoPak` face for the IndoPak text and for nothing else (`getPageText` in `pageOverlays.ts`). The words' SHA-256 joins the data identity, Hafs's on the 1421H lines (`.indopak-<sha8>` in the layout identity key, `getIndoPakTextIdentityKey`), so the layouts of one text are never read for the other, and a change of `pageText` notifies like a commit (the cache version, the rewayah listeners, then the cache listeners).

Its verse markers take other forms than the Uthmani ones: pause marks can follow a marker's number, the Fatiha's basmala ends in a marker with no number, and slot 1:7:4 ends in a verse number joined to its word by a disputed-end-of-ayah sign (U+08E2), where the count that does not number the basmala ends the Fatiha's verse 6. `TRAILING_VERSE_MARKER` (`lineWordSpans.ts`) keeps each of these out of its word, so a highlight or a word's text holds the word alone. The 117 U+08E2 signs with no number stay part of their words, like the pause marks joined to every other word.

Outside the mushaf page (the player, the reading and continuous lists, share cards, word study, the settings previews) IndoPak shows the Uthmani words in `DigitalKhattV2` (`getDkFontFamily`); React Native text never loads the IndoPak face. Tajweed colours are off while the IndoPak text is drawn: the tajweed data is mapped onto the Uthmani words.

### The lines

The text is set on the shared 604-page Madani lines (`digital-khatt-15-lines.db`): its pages, line breaks, juz and hizb are Madani 1421's, the 1421H print's (`lineLayoutForRenderer('dk_indopak')` is `'1421'`), not Madani 1441's. A line holds 16,400 units, and the 30 centred lines take the same `STOCK_LINE_WIDTHS`. Its letters are sized for 1.8 em between lines rather than 1.683 (`INDOPAK_MIN_LINE_PITCH`, see [Geometry](#geometry)), because its marks reach further below a line: of the 82 surah headers with a line above them on their page, the marks under that line reached the header's frame at 1.683 em at 58 on a 375 × 667 pt phone (the Madani 1421 text: 38), at 36 on a 360 × 740 pt phone and at 28 in the vertical view of a 393 × 852 pt phone; at 1.8 em, at 35, 4 and 4. A page is justified for 16,400 units a line whatever the size its letters are drawn at, so this leaves the stored layouts valid (no `SCHEMA_VERSION` bump). The font's own space is 200 units, twice the Madani font's. A stored spacing is `SPACEWIDTH` plus what a gap takes over the font's own space, so `stockLine.ts` draws it right for either font, and the older layout widens an IndoPak space through `fontSpaceWidth` (`justifiedSpace.ts`).

### The rules

`JustService` lengthens the letters of a `DigitalKhattIndoPak` line with the rules the reference gives its IndoPak mushaf (`applySimpleJust` in `ClientApp/src/app/components/hbmedina/just.service.ts`), ported into `JustificationService.ts` with its letter patterns (MIT, see `THIRD_PARTY_LICENSES.md`), in the stock layout and in the older one alike. Each word takes one rule at most, found as the reference finds it: a wider final form of its last letter; else, unless the word ends in a yeh, a kashida after a hah or before the ascendant that ends it; else, from its last subword back, the first pattern of the whole set that a subword matches (those two, a kashida before a final letter, between two teeth, before a reh, before a lam or another letter, or a wider kaf). The words are taken from the last to the first, at two levels, and the lengthening stops at the first step that would pass the line's width.

`JustificationService.indopak.golden.test.ts` checks the port on CanvasKit, with the real font, against 238 lines the reference justified (`services/mushaf/__fixtures__/indopakJustifierGolden.json`, written by `scripts/indopak/justifier-golden.mjs`): every rule the reference applies anywhere on the 604 pages is applied on some of them. `scripts/indopak/compare-justifier.mjs <digitalkhatt.org checkout> <harfbuzzjs 0.4.5 folder>` runs the reference on every line of the 604 pages and prints each line where JustService differs; it finds none.

### Numbers

On the 604 pages there are 8,820 lines of text. 2,353 are filled by their spaces alone and 2,179 have letters lengthened. 4,288 are wider than their line and are narrowed sideways: 1,666 of them by under 5%, half by under 6.7%, the most by 29% (page 566 line 15). 9 of the 30 centred lines are narrowed. On its own 610 pages, at the same 16,400 units, the reference narrows 4,018 of the 8,906 lines it justifies, the most by 24% (page 369 line 7): the IndoPak text is wide for this line on either layout.

### What the 610-page layout would add

DigitalKhatt sets the same text on 610 pages of its own (9,131 lines, in `scripts/indopak/sources/quran_text_indopak_15.json`). Drawing those pages would add, on top of this:

- the 610-page lines: a layout of IndoPak's own (pages, line breaks, surah name and basmala lines), which the vendored text already holds and the build already checks against the legacy `qudratullah-indopak-15-lines.db` on all 9,131 lines;
- a page count that is not 604 everywhere a page number is kept or shown: navigation, bookmarks, the page of a verse, the surah, juz and hizb starts, the continuous views, follow-along;
- the reference's IndoPak widths of its 56 centred lines: lines 2 to 8 of pages 1 and 2 (line 2 at 0.56 of the line, the others at 0.7), and the 42 lines of `indoPak15LineWidths` in `ClientApp/src/app/services/qurantext.service.ts` (the last line of a surah, on pages 255 to 610, at 0.3 to 0.9 of the line);
- its own cache identity, beside this one.

Nothing here stands in its way: the words DB keeps the Hafs slots, and the rules and the font do not depend on the lines.

## Changing it safely

1. Keep `justifyStockLine()` identical to the reference justifier unless the difference is the point of the change. The differences now are the narrower spaces, the inner-word space, the hamza subwords and the lengthenings on a narrowed line, above. The Jest suites under `services/mushaf/__tests__/` and `components/mushaf/skia/__tests__/` (`dkStockLayout`, `dkPageGeometry`, `JustificationService.stock`, `JustificationService.indopak.golden`, `QuranTextService.stockLine`, `stockLine`, `stockDrawingProbe`, `stockDrawingProbe.canvaskit`, `stockSkiaLine`) pin the rules above.
2. If you change how a line is built in `buildStockParagraph()`, make the probe check the same construction, or a Skia that mishandles it will not be caught.
3. After a change to the justifier, the geometry or the font file, bump `SCHEMA_VERSION` (and `LINE_FIT_FORMAT` for a font change).
4. Look at pages 1, 2, 50, 255, 566, 600, 602, 603 and 604, in the paged and the vertical view, on a small phone and on an iPad mini in landscape. They hold the centred lines, the most narrowed line, and the screens where the column narrows. Look at Madani 1441's [review pages](#review-pages) too.
5. Check Madani 1405 too. Nothing here should change a pixel of it.
6. A change to Madani 1441 alone (its lines, `STOCK_LINE_WIDTHS_1441`, `madinaLineWidths1441`) must leave every other font as it was: the 1421H lines, their identity (`MUSHAF_TABLES_SHA256`) and their widths. `mushafTables1441.test.ts`, `DigitalKhattDataService.lineLayout.test.ts`, `dkStockLayout.test.ts` and `QuranTextService.lineWidths.test.ts` pin both line layouts; `pageTextIdentity.test.tsx`, `mushaf1440Rewayat.test.ts` and `readingViews.lineLayout.test.tsx` switch between them, and `DigitalKhattDataService.indopak.test.ts` from IndoPak to Madani 1441 and back.
7. After a change to the IndoPak rules, run `scripts/indopak/compare-justifier.mjs` (see [IndoPak](#indopak)), and look at IndoPak pages 1, 2, 3, 50, 566 and 604.
