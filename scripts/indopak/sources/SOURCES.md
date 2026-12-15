# Source of the IndoPak text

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

To refresh the copy from a checkout of the repository:

```sh
node scripts/indopak/vendor-indopak-text.mjs <digitalkhatt.org checkout>
node scripts/indopak/build-indopak-words.mjs
node scripts/rewayah/gen-mushaf-tables.mjs
node scripts/rewayah/gen-manifest.mjs
```

A new commit of the source file has another SHA-256: update `SOURCE_SHA256`
in `vendor-indopak-text.mjs` and the table above only after reading the
change.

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

The app draws these words on the shared 604-page Madani lines, not on the
610-page lines of the source.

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
