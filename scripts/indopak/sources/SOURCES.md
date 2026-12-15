# Sources of the IndoPak text and line widths

`quran_text_indopak_15.json` is DigitalKhatt's IndoPak text: the text that
digitalkhatt.org typesets in its IndoPak 15-line mushaf with the
DigitalKhatt IndoPak font (`data/mushaf/indopak/DigitalKhattIndoPak.otf`).
`build-indopak-words.mjs` turns it into the IndoPak words DB
(`data/mushaf/digitalkhatt/dk_words_indopak.db`) that renderer `dk_indopak`
draws on the mushaf page. Do not edit it: `vendor-indopak-text.mjs` writes
it, and `vendor-indopak-text.mjs <checkout> --check` fails when it is not
what the source file gives.

| | |
|---|---|
| Repository | https://github.com/DigitalKhatt/digitalkhatt.org |
| Commit | `4213fab9892774f74f7164c70a70dd84a14f0215` (2026-01-14) |
| File | `ClientApp/src/app/services/quran_text_indopak_15.ts` |
| File SHA-256 | `35310a914f08379e370592d5d28ecae6224bba570cda1e97bab093d23f4cd3df` |
| Vendored copy | `quran_text_indopak_15.json`, SHA-256 `d57a3b8e69768f987a08ed873128e8c7aa800217359012538deb90dfcf560ab3` |
| Size | 610 pages, 9,131 lines |
| Licence | MIT, see [Licence](#licence) |

## Conversion

The source file is a TypeScript module, `let quranText = [...]`: one array a
page, each an array of single-quoted line strings, in DigitalKhatt's own
610-page IndoPak layout. `vendor-indopak-text.mjs` checks the file's SHA-256,
reads each line string exactly as it is and writes the pages as JSON (an
array of pages of lines, two-space indent). Nothing in the text changes: no
Unicode normalisation, no other edit. One thing changes in how it is
written: the bidi control characters (U+202A..U+202E, U+2066..U+2069) are
written as `\u` escapes, so the file holds none of them raw. The text has
one, a U+202E before the number of verse 6 inside the word slot 1:7:4
(page 1, line 7); `JSON.parse` gives it back.

To refresh the copies (the text, and the widths below) from a checkout of
the repository:

```sh
node scripts/indopak/vendor-indopak-text.mjs <digitalkhatt.org checkout>
node scripts/indopak/build-indopak-words.mjs
node scripts/rewayah/gen-mushaf-tables.mjs
node scripts/rewayah/gen-mushaf-tables-indopak.mjs
node scripts/rewayah/gen-manifest.mjs
```

A new commit of either source file has another SHA-256: update
`SOURCE_SHA256` or `WIDTHS_SOURCE_SHA256` in `vendor-indopak-text.mjs`, and
the tables here, only after reading the change.

## What the words DB takes from it

`build-indopak-words.mjs` splits the ayah lines into their space-separated
tokens (verse-end marks included) and puts them, in order, into the 83,668
word slots of the Hafs words DB (`digital-khatt-v2.db`): same ids, locations
and verse keys, only `words.text` differs. One slot takes two tokens: Hafs
72:16:1 is one word where the IndoPak text writes two. It drops the one
U+202E (the app draws a line as one right-to-left run). It fails unless every
token fills a slot, each verse ends on its own verse-end slot, every code
point is in the font's cmap, the 112 basmala lines are the text of verse 1:1,
and the text's lines hold the word ranges of
`data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db` on all 9,131
lines. `--check` rebuilds the DB in a temporary file and fails when its
content (schema, page size, every row) is not the committed one. With the
same SQLite version the bytes are the same too; another version writes
another file header, which `--check` reports but does not fail on.

The app draws these words on the source's own 610 pages
(`PAGE_LINES_INDOPAK`, see [The line widths](#the-line-widths)) while the
reader shows Hafs under IndoPak. Every other font keeps the 604 Madani pages.

## The line widths

`indopak_15_line_widths.json` holds the widths digitalkhatt.org gives the
short lines of its IndoPak 15-line mushaf, as a share of the full line: the
42 entries of `indoPak15LineWidths`, keyed `"page:line"` (both from 1),
sorted by page, then line. Do not edit it: `vendor-indopak-text.mjs` writes
it with the text, and its `--check` fails when it is not what the source
file gives.

| | |
|---|---|
| File | `ClientApp/src/app/services/qurantext.service.ts`, same repository and commit |
| File SHA-256 | `afa9ef1d2e6879b669be36a512f8a51f365ffaaf42de90528496e05efeb75e5c` |
| Lines | 63-106 (`indoPak15LineWidths`), 173-184 (pages 1 and 2) |
| Vendored copy | `indopak_15_line_widths.json`, SHA-256 `71f91122a8f7e1adcf099547ca20efcc3a397bc5e5a5dcae1ecac65acdb36e66` |
| Size | 42 lines, on pages 255 to 610 |
| Licence | MIT, see [Licence](#licence) |

The source writes each key as `P * 15 + L` (`[349 * 15 + 15, 0.9]`) and
looks a line up as `(pageIndex + 1) * 15 + lineIndex + 1`, so P and L are
the page and the line, both from 1; the copy keeps them as written. Pages 1
and 2 have no entry: the source sets their lines 2 to 8 by a rule (line 2 at
0.7 × 0.8, lines 3 to 8 at 0.7), which `gen-mushaf-tables-indopak.mjs`
applies itself, writing line 2's width as 0.56.

### The measured widths

`indopak_15_line_widths_measured.json` is not vendored: it holds the widths
of the same lines measured on reference renderings of all 610 pages of this
IndoPak layout in the DigitalKhatt IndoPak typeface (2026-12-15), and the
app draws these in place of the vendored ones. Each is the line's ink width
as a share of a full line's, to a hundredth. The rendered pages draw most of
these lines narrower than the vendored widths say (255:4 at 0.77, not 0.9);
they centre 467:2 (at 0.83) and draw 498:7 as a full line, so 498:7 is
written `null`. It names the 42 vendored lines and 467:2, and nothing else.
With these widths every centred line meets the rendered
pages to within 0.5% of the line width, word by word.

`gen-mushaf-tables-indopak.mjs` writes the widths, with the pages and lines
of `data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db`, into
`services/mushaf/mushafTablesIndoPak.generated.ts`. It fails unless every
vendored width is on an ayah line (or on 2:2, the basmala of page 2) and,
after page 2, the lines the DB centres are the lines with a vendored width,
but for two: 467:2, centred in the DB with no width, and 498:7, not centred
in the DB, with a width of 0.7. The measured widths settle both, as above:
after page 2 the tables give a width to the lines the DB centres, and only
to them, and centre them.

## The pages and line breaks

This repository does not record where
`data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db` came from. Its
line breaks are those of DigitalKhatt's MIT-licensed IndoPak text above:
`build-indopak-words.mjs --check` fails unless the text and the DB agree on
the page, the line, the kind and the first and last word of all 9,131 lines.

## Licence

```
MIT License

Copyright (c) 2024 DigitalKhatt

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
