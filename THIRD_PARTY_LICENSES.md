# Third-Party Licenses

Bayaan is distributed under AGPL-3.0-or-later. This file lists the
npm production dependencies (1183 packages) bundled into the app,
along with their licenses.

Additional licensing:
- **Fonts:** See attribution below.
- **Adhkar content & audio:** See attribution below.
- **iOS/Android native dependencies:** See `ios/Podfile.lock` and
  `android/app/build.gradle` for the full list. All are MIT / Apache-2.0 / BSD.

## License distribution

- **MIT**: 947
- **Apache-2.0**: 110
- **ISC**: 47
- **BSD-3-Clause**: 27
- **BSD-2-Clause**: 22
- **BlueOak-1.0.0**: 6
- **CC0-1.0**: 3
- **FSL-1.1-MIT**: 2
- **Unlicense**: 2
- **0BSD**: 2
- **MPL-2.0**: 2
- **(MIT OR CC0-1.0)**: 2
- **MIT AND Apache-2.0**: 1
- **LGPL-3.0-or-later**: 1
- **(Apache-2.0 AND MIT)**: 1
- **(Unlicense OR Apache-2.0)**: 1
- **Python-2.0**: 1
- **CC-BY-4.0**: 1
- **Custom: https://img.shields.io/npm/dt/dafo.svg**: 1
- **MIT***: 1
- **(MIT OR Apache-2.0)**: 1
- **(BSD-3-Clause OR GPL-2.0)**: 1
- **(MIT AND Zlib)**: 1

## Fonts

- **Manrope** — Apache-2.0 (https://github.com/sharanda/manrope)
- **Scheherazade New** — SIL Open Font License 1.1 (https://software.sil.org/scheherazade/)
- **IBM Plex Sans Arabic** — SIL Open Font License 1.1, © 2017 IBM Corp. (https://github.com/IBM/plex)
- **UthmanicHafs** / **Uthmani** — King Fahd Glorious Qur’an Printing Complex (used with permission)
- **Digital Khatt** (`data/mushaf/digitalkhatt/DigitalKhattFont.otf`) — SIL Open Font License 1.1, © Amine Anane and contributors (https://github.com/DigitalKhatt/DigitalKhatt). The companion Hafs SQLite layout/word databases (`digital-khatt-*.db`) in the same directory are derivative works generated from the Digital Khatt project and are distributed under the same license.
- **DigitalKhatt IndoPak** (`data/mushaf/indopak/DigitalKhattIndoPak.otf`) — SIL Open Font License 1.1 (the font's licence, name IDs 13 and 14: "This Font Software is licensed under the SIL Open Font License, Version 1.1.", at http://scripts.sil.org/OFL). Its copyright notice (name ID 0) begins "Copyright (c) 2024 Amine Anane" and names, after it, a second 2024 copyright holder, a company; the font file carries the full notice. From DigitalKhatt (https://github.com/DigitalKhatt). The mushaf page of the IndoPak option draws its text with it (see *IndoPak text and justification* below).
- **surah_names / surah_names_2** — Custom glyphs bundled with this project

## Icons

- **settings-2** (`components/ActionIcons.tsx`, the iOS reader options icon) from Lucide: ISC License, © Lucide Contributors (https://lucide.dev/license)

## Qur'an texts of the other rewayat

The word text of the seven non-Hafs rewayah databases (`data/mushaf/digitalkhatt/dk_words_<id>.db`: Warsh, Qalun, al-Bazzi, Qunbul, al-Duri, al-Susi, Shu'bah), the highlight and verse-map files derived from it (`<id>-diff.json`, `<id>-versemap.json`), the per-word readings index built from those files (`dk_readings.db`, which repeats words of these texts) and the basmala files (`<id>-basmala.json`) come from the official Uthmanic riwayah texts of the **King Fahd Glorious Qur'an Printing Complex** (KFGQPC, https://qurancomplex.gov.sa), version 2.x; the basmala lines come from KFGQPC's signed Word typesetting of each riwayah. The exact files and their checksums are listed in `scripts/rewayah/sources/SOURCES.md` and `scripts/rewayah/sources/sources.lock.json`. The text is used as published; the only changes are the display adaptations listed in `docs/features/rewayat.md`, needed because the Digital Khatt font cannot draw some riwayah marks. The word rows and page layout these texts are placed into come from Digital Khatt (above).

**Licence status.** KFGQPC offers these packages to developers on its developer page (https://qurancomplex.gov.sa/en/techquran/dev/). No licence or terms of use for the text was found in the packages. The end-user licence embedded in their riwayah fonts covers only those fonts, and Bayaan does not ship them. No written permission from KFGQPC for these texts is recorded in this repository yet. Until one is, this section records where the text comes from, not a licence grant. The same open question covers every file derived from them, `dk_readings.db` included. Details are in `scripts/rewayah/sources/SOURCES.md` (Licence status).

## IndoPak text and justification (DigitalKhatt)

The IndoPak option draws the mushaf page with DigitalKhatt's own IndoPak text, on the pages and with the line widths of DigitalKhatt's IndoPak mushaf, and justifies its lines with DigitalKhatt's IndoPak justification rules, all from the digitalkhatt.org repository (https://github.com/DigitalKhatt/digitalkhatt.org, commit `4213fab9`):

- **The text**: `ClientApp/src/app/services/quran_text_indopak_15.ts`, vendored as `scripts/indopak/sources/quran_text_indopak_15.json`: converted to JSON, its text unchanged. The IndoPak words database (`data/mushaf/digitalkhatt/dk_words_indopak.db`) is built from it by `scripts/indopak/build-indopak-words.mjs` and is distributed under the same licence; its word ids and verse keys are those of the Digital Khatt Hafs words database (above). Where it comes from, its checksums and the conversion are in `scripts/indopak/sources/SOURCES.md`.
- **The justification rules**: the IndoPak rules of `ClientApp/src/app/components/hbmedina/just.service.ts` (`applySimpleJust`, with its letter patterns), ported into `services/mushaf/JustificationService.ts`. The development scripts in `scripts/indopak/` run that file and `harfbuzz.ts` from a checkout of the repository to check the port; neither is bundled.
- **The pages and line widths**: the 610 pages of its IndoPak 15-line mushaf, as the text breaks them into lines, and the widths of their short lines, from `ClientApp/src/app/services/qurantext.service.ts`: `indoPak15LineWidths`, vendored as `scripts/indopak/sources/indopak_15_line_widths.json`, and the widths it gives lines 2 to 8 of pages 1 and 2. `scripts/rewayah/gen-mushaf-tables-indopak.mjs` writes both into `services/mushaf/mushafTablesIndoPak.generated.ts`, taking each line's words from `data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db`, whose lines `scripts/indopak/build-indopak-words.mjs` checks against the text's on all 9,131 lines. Where the widths come from and how they are read is in `scripts/indopak/sources/SOURCES.md`.

All three are under the MIT License:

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

## Recitation follow-along model (Tilawa)

Recitation follow-along runs the **Tilawa** recogniser on the device
(https://github.com/yazinsai/tilawa). The JavaScript SDK `@tilawa/core` is MIT
and is listed with the npm dependencies below. The acoustic model
(`zipformer_a0w_ep1_a05.int8.onnx`) and the phoneme corpus
(`zipformer_quran.json`) are not bundled: the app downloads them on first use
from the Tilawa GitHub releases. Both are Derivatives of **Quran-Lab**'s
`zipformer_p-arabic-v3` (https://huggingface.co/Quran-Lab/zipformer_p-arabic-v3)
and are licensed under the **Quran-Lab NPL-1.2**, whose full text is in
`licenses/NPL-1.2.txt`. NPL-1.2 forbids charging for the Work or any feature it
powers: follow-along is and will stay free, with no paywall or ads. Any copy of
the model Bayaan hosts itself must be served with that licence file.

`services/recitation/followerConstants.npl.json` holds the numbers that were tuned
on this model's output (the word marks and the checks behind them). It is a Derivative
of the model too, so that one file is under the **Quran-Lab NPL-1.2**, not the app's
licence. In the app, numbers tuned on the model's output go in that file and nowhere
else. The app's tests (`__tests__` folders and their fixtures) and the bench under
`scripts/recitation-bench` and `scripts/second-look` use copies of them for their own
checks and replays, and those numbers stay under the same licence wherever they appear
there.

For now that file is built into the app's JavaScript, with no licence file beside it.
That is a known gap: before a public release it must be delivered with the model and
its licence file, as the model is.

## Recitation follow-along (Tilawa v5 / `@tilawa/core` 2.5.1)

Follow-along runs **Tilawa v5** by default (https://github.com/yazinsai/tilawa).

- **SDK:** `@tilawa/core` 2.5.1, listed in `package.json` as `@tilawa/core-v1`. MIT.
- **Acoustic models:** `tilawa-v3-full-c16-l128-int8-1.onnx` / `tilawa-v3-lite-c16-l128-int8-1.onnx`
  and V5 word verifier (`tilawa-v5-word-verifier-int8-1.onnx`), downloaded on first use
  from Tilawa releases. Licensed under **Creative Commons Attribution 4.0**
  (https://creativecommons.org/licenses/by/4.0/), © Tilawa contributors.
  - Its notice says it is not derived from Quran-Lab, so NPL-1.2 does not apply to it.
  - Its teacher is w2v-BERT 2.0, trained on open recitation sets listed in the model
    manifest: `tarteel-ai/tlog` (CC-BY-4.0), `Salama1429/tarteel-ai-everyayah-Quran`,
    `azizbekphd/ikhlas_recitations`, `obadx/muaalem-annotated-v3`, `obadx/qdat` and
    `sobolev210/quran-recitation-errors` (MIT), `fawazahmed0/quran-audio` (CC0-1.0),
    `rabah2026/Quran-Ayah-Corpus` and `zaibihassan/Quranic-Recitation-Data` (Apache-2.0),
    and consented tilawa.dev recordings.
- **Reference:** `ref-v3.json`, downloaded from the `v2.5.1` tag. It holds the Tanzil
  Quran text (Creative Commons Attribution 3.0) phonemized with `quran-transcript` (MIT).
  The app uses it only to number words; it never shows that text.

## Recitation second look model (quran-asr-small)

Before follow-along marks a word as a mistake, it checks the word with
**quran-asr-small** on the device
(https://huggingface.co/Abdou/quran-asr-small). The model
(`model.int8.onnx`, revision `004f898639f3127a74eac1b898a2cb3ef0b5268d`) is not
bundled: the app downloads it with the others. It is MIT licensed; the full text
is in `licenses/quran-asr-small-MIT.txt`. Its card says the training data keeps its
own terms: 36 EveryAyah Hafs reciters, 3 Warsh reciters, `tarteel-ai/tlog` (CC-BY-4.0)
and `IqraEval/Iqra_train` (now under non-commercial terms).

## Quran i'rab (grammatical analysis)

`assets/data/irab-v2.db` is built by `scripts/irab/build-irab-db.ts` from the
sources below. Its `meta` table keeps the notices that the treebank's and the
corpus's licences ask derived files to carry (`treebank_notice`,
`qac_notice`), the version of each source and the changes listed here.

- **The Quranic Treebank** — https://github.com/NoorBayan/Quranic
  (commit `e791af79`), MIT License, Copyright (c) 2025 NoorBayan. Used: its
  word-level syntax (i'rab relations) for the whole Quran. The licence text is
  in `licenses/NoorBayan-Quranic-MIT.txt` and in the database
  (`treebank_notice`). The MIT grant covers NoorBayan's own annotation only:
  the treebank's morphological columns (segmentation, part of speech, case,
  mood, root, lemma, and the feature string it keeps "from source corpus")
  are the Quranic Arabic Corpus annotation, which keeps its own licence and
  terms (next item).
- **Quranic Arabic Corpus** (version 0.4) — https://corpus.quran.com,
  Copyright (C) 2011 Kais Dukes, University of Leeds, GNU General Public
  License. The corpus's download page refers to its licence page
  (https://corpus.quran.com/license.jsp), which gives version 3 of the GPL;
  that text is in `licenses/GPL-3.0.txt`. Used: the morphology above, read
  from the Quranic Treebank. Changes were made: case and mood labels that
  break a rule of grammar are corrected where MASAQ agrees (519 by the word's
  role, `case_fixes`, and the `constraint_*` lists in the database's `meta`
  table), one word's segmentation is fixed (26:86:2, `segmentation_fixes`),
  and the tags are written as Arabic grammar terms. The app's Credits screen
  names the corpus and links to https://corpus.quran.com, as its terms ask.
  The corpus's notice, verbatim from https://corpus.quran.com/download (also
  in `licenses/quranic-arabic-corpus-notice.txt`, and stored byte for byte in
  the database as `qac_notice`):

  ```
  #  Quranic Arabic Corpus (Version 0.4)
  #  Copyright (C) 2011 Kais Dukes
  #  License: GNU General Public License
  #
  #  The Quranic Arabic Corpus includes syntactic and morphological
  #  annotation of the Quran, and builds on the verified Arabic text
  #  distributed by the Tanzil project.
  #
  #  TERMS OF USE:
  #
  #  - Permission is granted to copy and distribute verbatim copies
  #    of this file, but CHANGING IT IS NOT ALLOWED.
  #
  #  - This annotation can be used in any website or application,
  #    provided its source (the Quranic Arabic Corpus) is clearly
  #    indicated, and a link is made to http://corpus.quran.com to enable
  #    users to keep track of changes.
  #
  #  - This copyright notice shall be included in all verbatim copies
  #    of the text, and shall be reproduced appropriately in all works
  #    derived from or containing substantial portion of this file.
  #
  #  Please check updates at: http://corpus.quran.com/download
  ```

- **MASAQ: Morphologically-Analyzed and Syntactically-Annotated Quran
  Dataset** v5 — https://data.mendeley.com/datasets/9yvrzxktmr/5
  (DOI: https://doi.org/10.17632/9yvrzxktmr.5), Majdi Sawalha, Sane Yagi,
  Faisal Alshargi, Bassam Hammo, and Abdallah Alshdaifat, University of
  Jordan, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Used to
  cross-check every word; where it reads a word differently its reading is
  shown as «وجه آخر», and the build drops case signs it does not confirm.
  Changes were made: roles and cases are mapped to Arabic grammar terms.
- **Quranpedia** data dumps — https://quranpedia.net/dumps (version
  2026-08-10): the classical i'rab books *al-Tibyan fi I'rab al-Qur'an* of
  al-Ukbari (d. 616 AH) and *I'rab al-Qur'an* of al-Nahhas (d. 338 AH),
  converted to plain text. Quranpedia's al-Nahhas is the edition of Dar
  al-Kutub al-Ilmiyya (Beirut, 1st edition, 1421 AH), and the dump's licence
  leaves contemporary works with their authors and publishers. So that only
  al-Nahhas's text is shown under his name, the build leaves out the modern
  editor's footnotes and their markers («١», «٢» …) and the publisher's
  introduction (part 1, pages 3–12), which the dump files under the verses of
  surah 114. The database's `meta` table records what was left out
  (`book_318_footnotes_removed`, `book_318_note_markers_removed`,
  `book_318_front_matter_removed`). al-Ukbari's opening pages (his preface
  and his i'rab of the isti'adha and the basmala, part 1, pages 1–4), which
  the dump files under 114:5, are filed with 1:1 instead, unchanged
  (`book_309_opening_refiled`).
- **Open questions.** No answer is recorded yet; ask before release.
  - The corpus's terms say "CHANGING IT IS NOT ALLOWED", while the licence
    they name, the GPL, allows changes (and section 7 of its version 3 lets a
    recipient remove further restrictions added to a GPL work). The build
    corrects case and mood labels, fixes one segmentation and writes the tags
    in Arabic. Whether that counts as a change the terms forbid is not
    stated. The notice is kept in the derived file, as the terms ask.
  - Quranpedia describes the treebank as "building on the Quranic Arabic
    Corpus". Whether NoorBayan's syntax layer derives from the corpus's own
    treebank (GPL), and so whether the MIT grant covers all of it, is not
    stated upstream.
  - The al-Nahhas text keeps the edition's verse headings
    ([سورة … : آية …]), verse references ([القمر: ١٩]), metre labels
    ([الرجز]) and poem numbers (١-). Whether they count as the editor's
    contemporary work is not settled.
  - al-Ukbari's last page (part 2, page 1312) opens with the editor's
    collation lines «وَجَاء فِي آخر (أ)» and «وَفِي آخر (ب)», which quote how
    two manuscripts end. They are shown as printed, under his name.

## Arabic word meanings (gharib) and rasm

`assets/data/gharib-v1.db` and `assets/data/rasm-v1.db` are built by
`scripts/word-study/` from the two inputs pinned in
`scripts/word-study/sources.lock.json`; `scripts/word-study/SOURCES.md`
records how each was obtained.

### Gharib: Ibn al-Ha'im, *al-Tibyan fi Tafsir Gharib al-Qur'an*

- **Quranpedia** data dumps — https://quranpedia.net/dumps, file
  `meanings.json.gz`, **version 2026-11-14** (SHA-256
  `b46ca5ae7baa5287dc08816d5c6037e8ad9282e49cf870357e6bb6184b8d0699`, as
  listed in the dumps' `manifest.json`): book 327, *al-Tibyan fi Tafsir
  Gharib al-Qur'an* (التبيان في تفسير غريب القرآن) by Ibn al-Ha'im (d. 815 AH),
  edited by Dahi Abd al-Baqi Muhammad (Dar al-Gharb al-Islami, 1st edition,
  1423 AH). The work is a classical text. Changes were made: the edition's
  apparatus (the source siglum `[زه]`, bare verse numbers such as `[7]`, and
  footnote markers) was removed; the words the editor restored in square
  brackets are kept, without the brackets; and each entry was placed on the
  words of the verse it explains. The book's own wording is not changed.
- Quranpedia's licence (https://quranpedia.net/dumps/LICENSE.md, version
  2026-11-13), English part, verbatim:

  > ### Ownership
  > The classical works contained in this data — the Quran text in its canonical qira'at, and the classical tafsirs — are the shared heritage of the Muslim ummah; no one claims ownership of them. The digitization, structuring, verification, diacritical correction (dabt), linking, and metadata in this dataset are the work of the **Quranpedia.net** team, compiled and continuously corrected over years. Translations and contemporary works remain the intellectual property of their respective authors and publishers.
  >
  > ### License
  > - **Free to use** inside apps, websites, bots, and research tools — no attribution required (a visible link to https://quranpedia.net is appreciated).
  > - **Republishing this data — in full or in part — as a downloadable database or dataset requires**: (1) crediting **Quranpedia.net** as the source with a link, and (2) stating this dump's version.
  > - The content is **continuously corrected**. Keep any copy current via `https://quranpedia.net/api/v1/changes?since=<version>` — distributing outdated Quranic text is the distributor's responsibility.
  > - Provided as-is, without warranty; verification remains the user's duty.

  The database can be downloaded from this repository on its own, so it is
  credited as republished data: Quranpedia.net, with a link and the dump
  version, here, in the database's `meta` table (`source_327_credit`), and on
  the app's Credits screen. The app's gharib section names the book and
  "Quranpedia (quranpedia.net)". Re-sync with the dump on each release.

### Rasm: Tanzil Quran Text (Simple, version 1.1)

- **Tanzil Project** — https://tanzil.net, Tanzil Quran Text (Simple),
  **version 1.1** (released 2021-02-12), downloaded on 2026-11-14 from
  https://tanzil.net/download/ as text without pause marks (SHA-256
  `f3268cfe7a400add8a8024fe23368d66f58cc8baa51773fe94e323625c66344b`).
  Licensed under Creative Commons Attribution 3.0 (CC BY 3.0,
  https://creativecommons.org/licenses/by/3.0/), with the terms of use in its
  notice below. It is used as the standard (imla'i) spelling the app compares
  with the mushaf's.
  Each verse is split into its words and stored letter for letter, only for
  the 6,913 words whose spelling differs from the mushaf's; the basmala the
  text file puts before verse 1 of each surah is not used. The copyright
  notice is stored in the database's `meta` table (`notice`). The app's rasm
  section names "Tanzil Project (tanzil.net)", and the Credits screen links
  to https://tanzil.net.
- The notice in the downloaded file (stored byte for byte in the database;
  trailing spaces dropped here):

  ```
  # PLEASE DO NOT REMOVE OR CHANGE THIS COPYRIGHT BLOCK
  #====================================================================
  #
  #  Tanzil Quran Text (Simple, Version 1.1)
  #  Copyright (C) 2007-2026 Tanzil Project
  #  License: Creative Commons Attribution 3.0
  #
  #  This copy of the Quran text is carefully produced, highly
  #  verified and continuously monitored by a group of specialists
  #  at Tanzil Project.
  #
  #  TERMS OF USE:
  #
  #  - Permission is granted to copy and distribute verbatim copies
  #    of this text, but CHANGING IT IS NOT ALLOWED.
  #
  #  - This Quran text can be used in any website or application,
  #    provided that its source (Tanzil Project) is clearly indicated,
  #    and a link is made to tanzil.net to enable users to keep
  #    track of changes.
  #
  #  - This copyright notice shall be included in all verbatim copies
  #    of the text, and shall be reproduced appropriately in all files
  #    derived from or containing substantial portion of this text.
  #
  #  Please check updates at: http://tanzil.net/updates/
  #
  #====================================================================
  ```

- **Open questions.** No answer from Tanzil is recorded yet; ask before
  release.
  - Tanzil's FAQ (https://tanzil.net/docs/faq) answers "I want to develop a
    Quranic website/application. Can I use your resources?" with "Sure. We
    have provided all resources used in Tanzil in our resources page. They
    are available for non-commercial purposes." The text's own licence above
    has no such condition. If the FAQ line covers the Quran text too, this
    data is for non-commercial use only, as the Tanzil transliteration in the
    adhkar is (see Adhkar text sources below), and anyone redistributing or
    using the app commercially must obtain permission from Tanzil first.
  - The terms say "CHANGING IT IS NOT ALLOWED". The words are stored letter
    for letter, but split per word and only where they differ from the
    mushaf; whether such excerpts count as a change is not stated. The
    notice is kept in the derived file, as the terms ask.

## Quran word search index

`assets/data/quran-search-v1.db` is built by
`scripts/search/build-quran-search-db.ts` from two files already in this
repository; it adds no outside source:

- **Digital Khatt** Hafs words (`data/mushaf/digitalkhatt/digital-khatt-v2.db`),
  SIL Open Font License 1.1 (see Fonts above). The index stores search
  spellings derived from each word by rule (the Quran text itself is not
  copied into it) with the word's position.
- **Quranic Arabic Corpus** morphology, version 0.4 —
  https://corpus.quran.com, GNU General Public License with the corpus's
  terms of use — as carried by **the Quranic Treebank**
  (https://github.com/NoorBayan/Quranic, MIT License, Copyright (c) 2025
  NoorBayan) and read from the i'rab database (see Quran i'rab above): the
  proclitic segmentation, with which the word search matches a word without
  its proclitics, and the roots and lemmas of the root search. The roots and
  lemmas are stored as they are in the i'rab database. The app's Credits
  screen credits the corpus for the word and root search as well as the
  i'rab.

The database's `meta` table names these sources (`morphology_source`,
`morphology_license`) and holds, byte for byte, the Quranic Arabic Corpus
copyright notice and terms of use (`morphology_notice`, from
`licenses/quranic-arabic-corpus-notice.txt`, as published at
https://corpus.quran.com/download, read on 2026-11-18) and the Quranic
Treebank's MIT licence (`treebank_notice`, from
`licenses/NoorBayan-Quranic-MIT.txt`): the build reads the same files the
i'rab database stores. The corpus's terms ask that its notice be reproduced
in works derived from it.

- **Open question.** The terms also say "CHANGING IT IS NOT ALLOWED" of the
  corpus file. The index stores the corpus's roots and lemmas per word, as
  the i'rab database does; whether that counts as a change is not stated.

The build records, in the database's `meta` table, a sha256 of the Digital
Khatt words and of the morphology it reads (not of the files). The build's
`--imlaei` option, unused in this version, would add the words of an imla'i
Quran text; a text fed in that way needs its own licence check and notice
here first.

## Adhkar content & audio

The Arabic adhkar text and English translations in `data/adhkar.json` are
sourced from **Hisn al-Muslim** (https://www.hisnmuslim.com), the compilation
"Fortress of the Muslim" by Sa'id bin Ali bin Wahf al-Qahtani.

The MP3 recitations bundled in `assets/audio/adhkar/` come from two reciters:

- **Mishary Rashid Alafasy:** the Morning and Evening adhkar and the 40
  Quranic duas. The Morning and Evening recitations are cut from his official
  1434H recordings on his YouTube channel. The Quranic duas are cut from his
  Quran recitation as distributed by mp3quran.net (https://mp3quran.net).
  A further 29 Hisn al-Muslim rows are voiced by him, cut from clips on his
  official YouTube channel. Only categories in which every row has an
  Alafasy clip use him; the rest stay with Hamad al-Duraihim. The categories
  are: Invocation when getting dressed; Invocation when putting on new
  clothes; Invocations for someone who has put on new clothes; What to say
  when undressing; What to say before performing ablution; What to say when
  leaving the home; Invocation for going to the mosque; Invocation for
  entering the mosque; How to recite blessings on the Prophet after the
  Tashahhud; What to say if you are afraid to go to sleep or feel lonely and
  depressed; Invocations for the setting of a debt; Invocation for when you
  find something becoming difficult for you; Invocation for when tragedy
  strikes; Invocation for when it rains; Invocations for breaking the fast;
  Invocations after eating; Invocation for anger; Invocation for riding in a
  vehicle or on an animal; Invocation for entering a market; Invocation for
  when your vehicle or mount begins to fail; Invocation for a layover
  (stopping along the way) on the journey; What a Muslim should say when he
  is praised; What to say to foil the devil's plots. The source clip and time
  range of each row are in `scripts/adhkar-content/alafasy-hisn-cuts.json`.
- **Hamad al-Duraihim, via IslamHouse.com:** all other Hisn al-Muslim audio,
  including rows 72 and 149. These recitations are from the publicly available
  HisnMuslim archive (https://www.hisnmuslim.com) and IslamHouse.com
  (https://islamhouse.com).

Bayaan redistributes this content for non-commercial Islamic use and
attributes the sources here and in the app's Credits screen.

If you are the content owner and have concerns about redistribution, rights
holders can request removal through the support link in the app's Credits
screen, and we will address it promptly.

### Adhkar text sources

The adhkar text in `data/adhkar.json` is generated by
`scripts/adhkar-content/apply-content-fixes.ts` from the inputs in
`scripts/adhkar-content/`, which record the source of each value.

- **hisnmuslim.com** (https://www.hisnmuslim.com): source of the Hisn al-Muslim
  Arabic text, English translations and most transliterations, taken from the
  site's public JSON API (`/api/ar/<chapter>.json`, `/api/en/<chapter>.json`).
  The site publishes no license or terms of use; this entry records where the
  text comes from, not a license grant.
- **Tanzil** (https://tanzil.net/trans/): the "English Transliteration" of the
  Quran (`en.transliteration`), used for the transliteration of Quran passages
  in the adhkar. Tanzil's terms: "The translations provided at this page are
  for non-commercial purposes only. If used otherwise, you need to obtain
  necessary permission from the translator or the publisher. If you are using
  more than three of the following translations in a website or application,
  we require you to put a link back to this page." The app's Credits screen
  links to https://tanzil.net/trans/. The Tanzil transliteration is licensed
  for non-commercial use only. That restriction applies to the 48 adhkar rows
  that carry it (the rows whose transliteration is a Quran passage), and it
  is not lifted by this repository's own license. Anyone redistributing or
  using the app commercially must obtain permission from Tanzil first.
- **Wikipedia contributors, "Names of God in Islam"**
  (https://en.wikipedia.org/wiki/Names_of_God_in_Islam), al-Tirmidhi's list,
  revision 1373211198
  (https://en.wikipedia.org/w/index.php?title=Names_of_God_in_Islam&oldid=1373211198):
  English meanings of the 99 Names, by Wikipedia contributors. Licensed under
  CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/). The Credits
  screen names "Wikipedia contributors" and links to that license.
- **fitrahive/dua-dhikr** (https://github.com/fitrahive/dua-dhikr): the
  transliterations of three morning and evening adhkar (rows 77, evening-77,
  evening-90). MIT License, Copyright (c) 2023 Fitrahive. Permission notice:

  > Permission is hereby granted, free of charge, to any person obtaining a
  > copy of this software and associated documentation files (the "Software"),
  > to deal in the Software without restriction, including without limitation
  > the rights to use, copy, modify, merge, publish, distribute, sublicense,
  > and/or sell copies of the Software, and to permit persons to whom the
  > Software is furnished to do so, subject to the following conditions:
  >
  > The above copyright notice and this permission notice shall be included in
  > all copies or substantial portions of the Software.
  >
  > THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  > IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  > FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  > AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  > LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
  > FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
  > DEALINGS IN THE SOFTWARE.

  The repository snapshot did not include the upstream LICENSE file, so this
  is the standard MIT text with the copyright line recorded in sources.

## npm production dependencies

| Package | Version | License |
| --- | --- | --- |
| @aws-crypto/crc32 | 5.2.0 | Apache-2.0 |
| @aws-crypto/crc32c | 5.2.0 | Apache-2.0 |
| @aws-crypto/sha1-browser | 5.2.0 | Apache-2.0 |
| @aws-crypto/sha256-browser | 5.2.0 | Apache-2.0 |
| @aws-crypto/sha256-js | 5.2.0 | Apache-2.0 |
| @aws-crypto/supports-web-crypto | 5.2.0 | Apache-2.0 |
| @aws-crypto/util | 5.2.0 | Apache-2.0 |
| @aws-sdk/client-s3 | 3.1029.0 | Apache-2.0 |
| @aws-sdk/core | 3.973.27 | Apache-2.0 |
| @aws-sdk/crc64-nvme | 3.972.6 | Apache-2.0 |
| @aws-sdk/credential-provider-env | 3.972.25 | Apache-2.0 |
| @aws-sdk/credential-provider-http | 3.972.27 | Apache-2.0 |
| @aws-sdk/credential-provider-ini | 3.972.29 | Apache-2.0 |
| @aws-sdk/credential-provider-login | 3.972.29 | Apache-2.0 |
| @aws-sdk/credential-provider-node | 3.972.30 | Apache-2.0 |
| @aws-sdk/credential-provider-process | 3.972.25 | Apache-2.0 |
| @aws-sdk/credential-provider-sso | 3.972.29 | Apache-2.0 |
| @aws-sdk/credential-provider-web-identity | 3.972.29 | Apache-2.0 |
| @aws-sdk/middleware-bucket-endpoint | 3.972.9 | Apache-2.0 |
| @aws-sdk/middleware-expect-continue | 3.972.9 | Apache-2.0 |
| @aws-sdk/middleware-flexible-checksums | 3.974.7 | Apache-2.0 |
| @aws-sdk/middleware-host-header | 3.972.9 | Apache-2.0 |
| @aws-sdk/middleware-location-constraint | 3.972.9 | Apache-2.0 |
| @aws-sdk/middleware-logger | 3.972.9 | Apache-2.0 |
| @aws-sdk/middleware-recursion-detection | 3.972.10 | Apache-2.0 |
| @aws-sdk/middleware-sdk-s3 | 3.972.28 | Apache-2.0 |
| @aws-sdk/middleware-ssec | 3.972.9 | Apache-2.0 |
| @aws-sdk/middleware-user-agent | 3.972.29 | Apache-2.0 |
| @aws-sdk/nested-clients | 3.996.19 | Apache-2.0 |
| @aws-sdk/region-config-resolver | 3.972.11 | Apache-2.0 |
| @aws-sdk/signature-v4-multi-region | 3.996.16 | Apache-2.0 |
| @aws-sdk/token-providers | 3.1026.0 | Apache-2.0 |
| @aws-sdk/types | 3.973.7 | Apache-2.0 |
| @aws-sdk/util-arn-parser | 3.972.3 | Apache-2.0 |
| @aws-sdk/util-endpoints | 3.996.6 | Apache-2.0 |
| @aws-sdk/util-locate-window | 3.965.5 | Apache-2.0 |
| @aws-sdk/util-user-agent-browser | 3.972.9 | Apache-2.0 |
| @aws-sdk/util-user-agent-node | 3.973.15 | Apache-2.0 |
| @aws-sdk/xml-builder | 3.972.17 | Apache-2.0 |
| @aws/lambda-invoke-store | 0.2.4 | Apache-2.0 |
| @babel/code-frame | 7.29.0 | MIT |
| @babel/compat-data | 7.29.0 | MIT |
| @babel/core | 7.29.0 | MIT |
| @babel/generator | 7.29.1 | MIT |
| @babel/helper-annotate-as-pure | 7.27.3 | MIT |
| @babel/helper-compilation-targets | 7.28.6 | MIT |
| @babel/helper-create-class-features-plugin | 7.28.6 | MIT |
| @babel/helper-create-regexp-features-plugin | 7.28.5 | MIT |
| @babel/helper-define-polyfill-provider | 0.6.6 | MIT |
| @babel/helper-globals | 7.28.0 | MIT |
| @babel/helper-member-expression-to-functions | 7.28.5 | MIT |
| @babel/helper-module-imports | 7.28.6 | MIT |
| @babel/helper-module-transforms | 7.28.6 | MIT |
| @babel/helper-optimise-call-expression | 7.27.1 | MIT |
| @babel/helper-plugin-utils | 7.28.6 | MIT |
| @babel/helper-remap-async-to-generator | 7.27.1 | MIT |
| @babel/helper-replace-supers | 7.28.6 | MIT |
| @babel/helper-skip-transparent-expression-wrappers | 7.27.1 | MIT |
| @babel/helper-string-parser | 7.27.1 | MIT |
| @babel/helper-validator-identifier | 7.28.5 | MIT |
| @babel/helper-validator-option | 7.27.1 | MIT |
| @babel/helper-wrap-function | 7.28.6 | MIT |
| @babel/helpers | 7.28.6 | MIT |
| @babel/parser | 7.29.0 | MIT |
| @babel/plugin-proposal-decorators | 7.29.0 | MIT |
| @babel/plugin-proposal-export-default-from | 7.27.1 | MIT |
| @babel/plugin-syntax-async-generators | 7.8.4 | MIT |
| @babel/plugin-syntax-bigint | 7.8.3 | MIT |
| @babel/plugin-syntax-class-properties | 7.12.13 | MIT |
| @babel/plugin-syntax-class-static-block | 7.14.5 | MIT |
| @babel/plugin-syntax-decorators | 7.28.6 | MIT |
| @babel/plugin-syntax-dynamic-import | 7.8.3 | MIT |
| @babel/plugin-syntax-export-default-from | 7.28.6 | MIT |
| @babel/plugin-syntax-flow | 7.28.6 | MIT |
| @babel/plugin-syntax-import-attributes | 7.28.6 | MIT |
| @babel/plugin-syntax-import-meta | 7.10.4 | MIT |
| @babel/plugin-syntax-json-strings | 7.8.3 | MIT |
| @babel/plugin-syntax-jsx | 7.28.6 | MIT |
| @babel/plugin-syntax-logical-assignment-operators | 7.10.4 | MIT |
| @babel/plugin-syntax-nullish-coalescing-operator | 7.8.3 | MIT |
| @babel/plugin-syntax-numeric-separator | 7.10.4 | MIT |
| @babel/plugin-syntax-object-rest-spread | 7.8.3 | MIT |
| @babel/plugin-syntax-optional-catch-binding | 7.8.3 | MIT |
| @babel/plugin-syntax-optional-chaining | 7.8.3 | MIT |
| @babel/plugin-syntax-private-property-in-object | 7.14.5 | MIT |
| @babel/plugin-syntax-top-level-await | 7.14.5 | MIT |
| @babel/plugin-syntax-typescript | 7.28.6 | MIT |
| @babel/plugin-transform-arrow-functions | 7.27.1 | MIT |
| @babel/plugin-transform-async-generator-functions | 7.29.0 | MIT |
| @babel/plugin-transform-async-to-generator | 7.28.6 | MIT |
| @babel/plugin-transform-block-scoping | 7.28.6 | MIT |
| @babel/plugin-transform-class-properties | 7.27.1 | MIT |
| @babel/plugin-transform-class-properties | 7.28.6 | MIT |
| @babel/plugin-transform-class-static-block | 7.28.6 | MIT |
| @babel/plugin-transform-classes | 7.28.4 | MIT |
| @babel/plugin-transform-classes | 7.28.6 | MIT |
| @babel/plugin-transform-computed-properties | 7.28.6 | MIT |
| @babel/plugin-transform-destructuring | 7.28.5 | MIT |
| @babel/plugin-transform-export-namespace-from | 7.27.1 | MIT |
| @babel/plugin-transform-flow-strip-types | 7.27.1 | MIT |
| @babel/plugin-transform-for-of | 7.27.1 | MIT |
| @babel/plugin-transform-function-name | 7.27.1 | MIT |
| @babel/plugin-transform-literals | 7.27.1 | MIT |
| @babel/plugin-transform-logical-assignment-operators | 7.28.6 | MIT |
| @babel/plugin-transform-modules-commonjs | 7.28.6 | MIT |
| @babel/plugin-transform-named-capturing-groups-regex | 7.29.0 | MIT |
| @babel/plugin-transform-nullish-coalescing-operator | 7.27.1 | MIT |
| @babel/plugin-transform-nullish-coalescing-operator | 7.28.6 | MIT |
| @babel/plugin-transform-numeric-separator | 7.28.6 | MIT |
| @babel/plugin-transform-object-rest-spread | 7.28.6 | MIT |
| @babel/plugin-transform-optional-catch-binding | 7.28.6 | MIT |
| @babel/plugin-transform-optional-chaining | 7.27.1 | MIT |
| @babel/plugin-transform-optional-chaining | 7.28.6 | MIT |
| @babel/plugin-transform-parameters | 7.27.7 | MIT |
| @babel/plugin-transform-private-methods | 7.28.6 | MIT |
| @babel/plugin-transform-private-property-in-object | 7.28.6 | MIT |
| @babel/plugin-transform-react-display-name | 7.28.0 | MIT |
| @babel/plugin-transform-react-jsx | 7.28.6 | MIT |
| @babel/plugin-transform-react-jsx-development | 7.27.1 | MIT |
| @babel/plugin-transform-react-jsx-self | 7.27.1 | MIT |
| @babel/plugin-transform-react-jsx-source | 7.27.1 | MIT |
| @babel/plugin-transform-react-pure-annotations | 7.27.1 | MIT |
| @babel/plugin-transform-regenerator | 7.29.0 | MIT |
| @babel/plugin-transform-runtime | 7.29.0 | MIT |
| @babel/plugin-transform-shorthand-properties | 7.27.1 | MIT |
| @babel/plugin-transform-spread | 7.28.6 | MIT |
| @babel/plugin-transform-sticky-regex | 7.27.1 | MIT |
| @babel/plugin-transform-template-literals | 7.27.1 | MIT |
| @babel/plugin-transform-typescript | 7.28.6 | MIT |
| @babel/plugin-transform-unicode-regex | 7.27.1 | MIT |
| @babel/preset-react | 7.28.5 | MIT |
| @babel/preset-typescript | 7.27.1 | MIT |
| @babel/preset-typescript | 7.28.5 | MIT |
| @babel/runtime | 7.28.6 | MIT |
| @babel/template | 7.28.6 | MIT |
| @babel/traverse | 7.29.0 | MIT |
| @babel/types | 7.29.0 | MIT |
| @bcoe/v8-coverage | 0.2.3 | MIT |
| @cspotcode/source-map-support | 0.8.1 | MIT |
| @egjs/hammerjs | 2.0.17 | MIT |
| @emotion/is-prop-valid | 0.8.8 | MIT |
| @emotion/memoize | 0.7.4 | MIT |
| @expo-google-fonts/material-symbols | 0.4.25 | MIT AND Apache-2.0 |
| @expo/cli | 55.0.14 | MIT |
| @expo/code-signing-certificates | 0.0.6 | MIT |
| @expo/config | 55.0.8 | MIT |
| @expo/config-plugins | 55.0.6 | MIT |
| @expo/config-types | 55.0.5 | MIT |
| @expo/devcert | 1.2.1 | MIT |
| @expo/devtools | 55.0.2 | MIT |
| @expo/dom-webview | 55.0.3 | MIT |
| @expo/env | 2.1.1 | MIT |
| @expo/fingerprint | 0.16.5 | MIT |
| @expo/image-utils | 0.8.12 | MIT |
| @expo/json-file | 10.0.12 | MIT |
| @expo/local-build-cache-provider | 55.0.6 | MIT |
| @expo/log-box | 55.0.7 | MIT |
| @expo/metro | 54.2.0 | MIT |
| @expo/metro-config | 55.0.9 | MIT |
| @expo/metro-runtime | 55.0.6 | MIT |
| @expo/osascript | 2.4.2 | MIT |
| @expo/package-manager | 1.10.3 | MIT |
| @expo/plist | 0.5.2 | MIT |
| @expo/prebuild-config | 55.0.8 | MIT |
| @expo/require-utils | 55.0.2 | MIT |
| @expo/router-server | 55.0.9 | MIT |
| @expo/schema-utils | 55.0.2 | MIT |
| @expo/sdk-runtime-versions | 1.0.0 | MIT |
| @expo/server | 0.1.0 | MIT |
| @expo/spawn-async | 1.7.2 | MIT |
| @expo/sudo-prompt | 9.3.2 | MIT |
| @expo/vector-icons | 15.1.1 | MIT |
| @expo/ws-tunnel | 1.0.6 | MIT |
| @expo/xcpretty | 4.4.1 | BSD-3-Clause |
| @fawazahmed/react-native-read-more | 3.0.4 | MIT |
| @gorhom/bottom-sheet | 5.2.8 | MIT |
| @gorhom/portal | 1.0.14 | MIT |
| @img/sharp-darwin-arm64 | 0.33.5 | Apache-2.0 |
| @img/sharp-libvips-darwin-arm64 | 1.0.4 | LGPL-3.0-or-later |
| @isaacs/ttlcache | 1.4.1 | ISC |
| @istanbuljs/load-nyc-config | 1.1.0 | ISC |
| @istanbuljs/schema | 0.1.3 | MIT |
| @jest/console | 29.7.0 | MIT |
| @jest/core | 29.7.0 | MIT |
| @jest/create-cache-key-function | 29.7.0 | MIT |
| @jest/diff-sequences | 30.0.1 | MIT |
| @jest/environment | 29.7.0 | MIT |
| @jest/expect | 29.7.0 | MIT |
| @jest/expect-utils | 29.7.0 | MIT |
| @jest/fake-timers | 29.7.0 | MIT |
| @jest/get-type | 30.1.0 | MIT |
| @jest/globals | 29.7.0 | MIT |
| @jest/reporters | 29.7.0 | MIT |
| @jest/schemas | 29.6.3 | MIT |
| @jest/schemas | 30.0.5 | MIT |
| @jest/source-map | 29.6.3 | MIT |
| @jest/test-result | 29.7.0 | MIT |
| @jest/test-sequencer | 29.7.0 | MIT |
| @jest/transform | 29.7.0 | MIT |
| @jest/types | 29.6.3 | MIT |
| @jimp/bmp | 0.16.13 | MIT |
| @jimp/core | 0.16.13 | MIT |
| @jimp/custom | 0.16.13 | MIT |
| @jimp/gif | 0.16.13 | MIT |
| @jimp/jpeg | 0.16.13 | MIT |
| @jimp/plugin-resize | 0.16.13 | MIT |
| @jimp/png | 0.16.13 | MIT |
| @jimp/tiff | 0.16.13 | MIT |
| @jimp/types | 0.16.13 | MIT |
| @jimp/utils | 0.16.13 | MIT |
| @jridgewell/gen-mapping | 0.3.13 | MIT |
| @jridgewell/remapping | 2.3.5 | MIT |
| @jridgewell/resolve-uri | 3.1.2 | MIT |
| @jridgewell/source-map | 0.3.11 | MIT |
| @jridgewell/sourcemap-codec | 1.5.5 | MIT |
| @jridgewell/trace-mapping | 0.3.31 | MIT |
| @jridgewell/trace-mapping | 0.3.9 | MIT |
| @jsamr/counter-style | 2.0.2 | MIT |
| @jsamr/react-native-li | 2.3.1 | MIT |
| @legendapp/list | 1.1.4 | MIT |
| @lokesh.dhakar/quantize | 1.4.0 | MIT |
| @miblanchard/react-native-slider | 2.6.0 | MIT |
| @motionone/animation | 10.18.0 | MIT |
| @motionone/dom | 10.12.0 | MIT |
| @motionone/easing | 10.18.0 | MIT |
| @motionone/generators | 10.18.0 | MIT |
| @motionone/types | 10.17.1 | MIT |
| @motionone/utils | 10.18.0 | MIT |
| @native-html/css-processor | 1.11.0 | MIT |
| @native-html/transient-render-engine | 11.2.3 | MIT |
| @posthog/core | 1.25.2 | MIT |
| @radix-ui/primitive | 1.1.3 | MIT |
| @radix-ui/react-collection | 1.1.7 | MIT |
| @radix-ui/react-compose-refs | 1.1.2 | MIT |
| @radix-ui/react-context | 1.1.2 | MIT |
| @radix-ui/react-dialog | 1.1.15 | MIT |
| @radix-ui/react-direction | 1.1.1 | MIT |
| @radix-ui/react-dismissable-layer | 1.1.11 | MIT |
| @radix-ui/react-focus-guards | 1.1.3 | MIT |
| @radix-ui/react-focus-scope | 1.1.7 | MIT |
| @radix-ui/react-id | 1.1.1 | MIT |
| @radix-ui/react-portal | 1.1.9 | MIT |
| @radix-ui/react-presence | 1.1.5 | MIT |
| @radix-ui/react-primitive | 2.1.3 | MIT |
| @radix-ui/react-roving-focus | 1.1.11 | MIT |
| @radix-ui/react-slot | 1.2.3 | MIT |
| @radix-ui/react-slot | 1.2.4 | MIT |
| @radix-ui/react-tabs | 1.1.13 | MIT |
| @radix-ui/react-use-callback-ref | 1.1.1 | MIT |
| @radix-ui/react-use-controllable-state | 1.2.2 | MIT |
| @radix-ui/react-use-effect-event | 0.0.2 | MIT |
| @radix-ui/react-use-escape-keydown | 1.1.1 | MIT |
| @radix-ui/react-use-layout-effect | 1.1.1 | MIT |
| @react-native-async-storage/async-storage | 2.2.0 | MIT |
| @react-native-community/blur | 4.4.1 | MIT |
| @react-native-community/netinfo | 11.5.2 | MIT |
| @react-native-community/slider | 5.1.2 | MIT |
| @react-native-masked-view/masked-view | 0.3.2 | MIT |
| @react-native-segmented-control/segmented-control | 2.5.7 | MIT |
| @react-native/assets-registry | 0.83.2 | MIT |
| @react-native/babel-plugin-codegen | 0.83.2 | MIT |
| @react-native/babel-preset | 0.83.2 | MIT |
| @react-native/codegen | 0.83.2 | MIT |
| @react-native/community-cli-plugin | 0.83.2 | MIT |
| @react-native/debugger-frontend | 0.83.2 | BSD-3-Clause |
| @react-native/debugger-shell | 0.83.2 | MIT |
| @react-native/dev-middleware | 0.83.2 | MIT |
| @react-native/gradle-plugin | 0.83.2 | MIT |
| @react-native/js-polyfills | 0.83.2 | MIT |
| @react-native/normalize-color | 2.1.0 | MIT |
| @react-native/normalize-colors | 0.73.2 | MIT |
| @react-native/normalize-colors | 0.74.89 | MIT |
| @react-native/normalize-colors | 0.83.2 | MIT |
| @react-native/virtualized-lists | 0.72.8 | MIT |
| @react-native/virtualized-lists | 0.83.2 | MIT |
| @react-navigation/bottom-tabs | 7.15.5 | MIT |
| @react-navigation/core | 7.16.1 | MIT |
| @react-navigation/elements | 2.9.10 | MIT |
| @react-navigation/native | 7.1.33 | MIT |
| @react-navigation/native-stack | 7.14.4 | MIT |
| @react-navigation/routers | 7.5.3 | MIT |
| @remix-run/node | 1.19.3 | MIT |
| @remix-run/router | 1.7.2 | MIT |
| @remix-run/server-runtime | 1.19.3 | MIT |
| @remix-run/web-blob | 3.1.0 | MIT |
| @remix-run/web-fetch | 4.4.2 | MIT |
| @remix-run/web-file | 3.1.0 | MIT |
| @remix-run/web-form-data | 3.1.0 | MIT |
| @remix-run/web-stream | 1.1.0 | MIT |
| @rneui/base | 5.0.0 | MIT |
| @rneui/themed | 5.0.0 | MIT |
| @sentry-internal/browser-utils | 10.37.0 | MIT |
| @sentry-internal/feedback | 10.37.0 | MIT |
| @sentry-internal/replay | 10.37.0 | MIT |
| @sentry-internal/replay-canvas | 10.37.0 | MIT |
| @sentry/babel-plugin-component-annotate | 4.8.0 | MIT |
| @sentry/browser | 10.37.0 | MIT |
| @sentry/cli | 2.58.4 | FSL-1.1-MIT |
| @sentry/cli-darwin | 2.58.4 | FSL-1.1-MIT |
| @sentry/core | 10.37.0 | MIT |
| @sentry/react | 10.37.0 | MIT |
| @sentry/react-native | 7.11.0 | MIT |
| @sentry/types | 10.37.0 | MIT |
| @shopify/flash-list | 2.0.2 | MIT |
| @shopify/react-native-skia | 2.2.12 | MIT |
| @sinclair/typebox | 0.27.10 | MIT |
| @sinclair/typebox | 0.34.48 | MIT |
| @sinonjs/commons | 3.0.1 | BSD-3-Clause |
| @sinonjs/fake-timers | 10.3.0 | BSD-3-Clause |
| @smithy/chunked-blob-reader | 5.2.2 | Apache-2.0 |
| @smithy/chunked-blob-reader-native | 4.2.3 | Apache-2.0 |
| @smithy/config-resolver | 4.4.14 | Apache-2.0 |
| @smithy/core | 3.23.14 | Apache-2.0 |
| @smithy/credential-provider-imds | 4.2.13 | Apache-2.0 |
| @smithy/eventstream-codec | 4.2.13 | Apache-2.0 |
| @smithy/eventstream-serde-browser | 4.2.13 | Apache-2.0 |
| @smithy/eventstream-serde-config-resolver | 4.3.13 | Apache-2.0 |
| @smithy/eventstream-serde-node | 4.2.13 | Apache-2.0 |
| @smithy/eventstream-serde-universal | 4.2.13 | Apache-2.0 |
| @smithy/fetch-http-handler | 5.3.16 | Apache-2.0 |
| @smithy/hash-blob-browser | 4.2.14 | Apache-2.0 |
| @smithy/hash-node | 4.2.13 | Apache-2.0 |
| @smithy/hash-stream-node | 4.2.13 | Apache-2.0 |
| @smithy/invalid-dependency | 4.2.13 | Apache-2.0 |
| @smithy/is-array-buffer | 2.2.0 | Apache-2.0 |
| @smithy/is-array-buffer | 4.2.2 | Apache-2.0 |
| @smithy/md5-js | 4.2.13 | Apache-2.0 |
| @smithy/middleware-content-length | 4.2.13 | Apache-2.0 |
| @smithy/middleware-endpoint | 4.4.29 | Apache-2.0 |
| @smithy/middleware-retry | 4.5.1 | Apache-2.0 |
| @smithy/middleware-serde | 4.2.17 | Apache-2.0 |
| @smithy/middleware-stack | 4.2.13 | Apache-2.0 |
| @smithy/node-config-provider | 4.3.13 | Apache-2.0 |
| @smithy/node-http-handler | 4.5.2 | Apache-2.0 |
| @smithy/property-provider | 4.2.13 | Apache-2.0 |
| @smithy/protocol-http | 5.3.13 | Apache-2.0 |
| @smithy/querystring-builder | 4.2.13 | Apache-2.0 |
| @smithy/querystring-parser | 4.2.13 | Apache-2.0 |
| @smithy/service-error-classification | 4.2.13 | Apache-2.0 |
| @smithy/shared-ini-file-loader | 4.4.8 | Apache-2.0 |
| @smithy/signature-v4 | 5.3.13 | Apache-2.0 |
| @smithy/smithy-client | 4.12.9 | Apache-2.0 |
| @smithy/types | 4.14.0 | Apache-2.0 |
| @smithy/url-parser | 4.2.13 | Apache-2.0 |
| @smithy/util-base64 | 4.3.2 | Apache-2.0 |
| @smithy/util-body-length-browser | 4.2.2 | Apache-2.0 |
| @smithy/util-body-length-node | 4.2.3 | Apache-2.0 |
| @smithy/util-buffer-from | 2.2.0 | Apache-2.0 |
| @smithy/util-buffer-from | 4.2.2 | Apache-2.0 |
| @smithy/util-config-provider | 4.2.2 | Apache-2.0 |
| @smithy/util-defaults-mode-browser | 4.3.45 | Apache-2.0 |
| @smithy/util-defaults-mode-node | 4.2.49 | Apache-2.0 |
| @smithy/util-endpoints | 3.3.4 | Apache-2.0 |
| @smithy/util-hex-encoding | 4.2.2 | Apache-2.0 |
| @smithy/util-middleware | 4.2.13 | Apache-2.0 |
| @smithy/util-retry | 4.3.1 | Apache-2.0 |
| @smithy/util-stream | 4.5.22 | Apache-2.0 |
| @smithy/util-uri-escape | 4.2.2 | Apache-2.0 |
| @smithy/util-utf8 | 2.3.0 | Apache-2.0 |
| @smithy/util-utf8 | 4.2.2 | Apache-2.0 |
| @smithy/util-waiter | 4.2.15 | Apache-2.0 |
| @smithy/uuid | 1.1.2 | Apache-2.0 |
| @supabase/auth-js | 2.98.0 | MIT |
| @supabase/functions-js | 2.98.0 | MIT |
| @supabase/postgrest-js | 2.98.0 | MIT |
| @supabase/realtime-js | 2.98.0 | MIT |
| @supabase/storage-js | 2.98.0 | MIT |
| @supabase/supabase-js | 2.98.0 | MIT |
| @svgr/babel-plugin-add-jsx-attribute | 8.0.0 | MIT |
| @svgr/babel-plugin-remove-jsx-attribute | 8.0.0 | MIT |
| @svgr/babel-plugin-remove-jsx-empty-expression | 8.0.0 | MIT |
| @svgr/babel-plugin-replace-jsx-attribute-value | 8.0.0 | MIT |
| @svgr/babel-plugin-svg-dynamic-title | 8.0.0 | MIT |
| @svgr/babel-plugin-svg-em-dimensions | 8.0.0 | MIT |
| @svgr/babel-plugin-transform-react-native-svg | 8.1.0 | MIT |
| @svgr/babel-plugin-transform-svg-component | 8.0.0 | MIT |
| @svgr/babel-preset | 8.1.0 | MIT |
| @svgr/core | 8.1.0 | MIT |
| @svgr/hast-util-to-babel-ast | 8.0.0 | MIT |
| @svgr/plugin-jsx | 8.1.0 | MIT |
| @svgr/plugin-svgo | 8.1.0 | MIT |
| @testing-library/jest-native | 5.4.3 | MIT |
| @testing-library/react-native | 13.3.3 | MIT |
| @tokenizer/token | 0.3.0 | MIT |
| @tsconfig/node10 | 1.0.12 | MIT |
| @tsconfig/node12 | 1.0.11 | MIT |
| @tsconfig/node14 | 1.0.3 | MIT |
| @tsconfig/node16 | 1.0.4 | MIT |
| @types/babel__core | 7.20.5 | MIT |
| @types/babel__generator | 7.27.0 | MIT |
| @types/babel__template | 7.4.4 | MIT |
| @types/babel__traverse | 7.28.0 | MIT |
| @types/cookie | 0.4.1 | MIT |
| @types/graceful-fs | 4.1.9 | MIT |
| @types/hammerjs | 2.0.46 | MIT |
| @types/istanbul-lib-coverage | 2.0.6 | MIT |
| @types/istanbul-lib-report | 3.0.3 | MIT |
| @types/istanbul-reports | 3.0.4 | MIT |
| @types/lodash | 4.17.24 | MIT |
| @types/ndarray | 1.0.14 | MIT |
| @types/node | 10.17.60 | MIT |
| @types/node | 16.9.1 | MIT |
| @types/node | 22.19.13 | MIT |
| @types/phoenix | 1.6.7 | MIT |
| @types/ramda | 0.27.66 | MIT |
| @types/react | 19.2.14 | MIT |
| @types/react-dom | 19.2.3 | MIT |
| @types/react-native | 0.72.8 | MIT |
| @types/stack-utils | 2.0.3 | MIT |
| @types/urijs | 1.19.26 | MIT |
| @types/ws | 8.18.1 | MIT |
| @types/yargs | 17.0.35 | MIT |
| @types/yargs-parser | 21.0.3 | MIT |
| @ungap/structured-clone | 1.3.0 | ISC |
| @web3-storage/multipart-parser | 1.0.0 | (Apache-2.0 AND MIT) |
| @webgpu/types | 0.1.21 | BSD-3-Clause |
| @xmldom/xmldom | 0.8.11 | MIT |
| @zxing/text-encoding | 0.9.0 | (Unlicense OR Apache-2.0) |
| abort-controller | 3.0.0 | MIT |
| accepts | 1.3.8 | MIT |
| accepts | 2.0.0 | MIT |
| acorn | 8.16.0 | MIT |
| acorn-walk | 8.3.5 | MIT |
| agent-base | 6.0.2 | MIT |
| agent-base | 7.1.4 | MIT |
| anser | 1.4.10 | MIT |
| ansi-escapes | 4.3.2 | MIT |
| ansi-regex | 4.1.1 | MIT |
| ansi-regex | 5.0.1 | MIT |
| ansi-styles | 3.2.1 | MIT |
| ansi-styles | 4.3.0 | MIT |
| ansi-styles | 5.2.0 | MIT |
| any-base | 1.1.0 | MIT |
| anymatch | 3.1.3 | ISC |
| arg | 4.1.3 | MIT |
| arg | 5.0.2 | MIT |
| argparse | 1.0.10 | MIT |
| argparse | 2.0.1 | Python-2.0 |
| aria-hidden | 1.2.6 | MIT |
| asap | 2.0.6 | MIT |
| available-typed-arrays | 1.0.7 | MIT |
| await-lock | 2.2.2 | MIT |
| babel-jest | 29.7.0 | MIT |
| babel-plugin-istanbul | 6.1.1 | BSD-3-Clause |
| babel-plugin-jest-hoist | 29.6.3 | MIT |
| babel-plugin-polyfill-corejs2 | 0.4.15 | MIT |
| babel-plugin-polyfill-corejs3 | 0.13.0 | MIT |
| babel-plugin-polyfill-regenerator | 0.6.6 | MIT |
| babel-plugin-react-compiler | 1.0.0 | MIT |
| babel-plugin-react-native-web | 0.21.2 | MIT |
| babel-plugin-syntax-hermes-parser | 0.32.0 | MIT |
| babel-plugin-syntax-hermes-parser | 0.32.1 | MIT |
| babel-plugin-transform-flow-enums | 0.0.2 | MIT |
| babel-preset-current-node-syntax | 1.2.0 | MIT |
| babel-preset-expo | 55.0.10 | MIT |
| babel-preset-jest | 29.6.3 | MIT |
| badgin | 1.2.3 | MIT |
| balanced-match | 1.0.2 | MIT |
| balanced-match | 4.0.4 | MIT |
| base64-js | 1.5.1 | MIT |
| baseline-browser-mapping | 2.10.0 | Apache-2.0 |
| better-opn | 3.0.2 | MIT |
| big-integer | 1.6.52 | Unlicense |
| bmp-js | 0.1.0 | MIT |
| boolbase | 1.0.0 | ISC |
| bowser | 2.14.1 | MIT |
| bplist-creator | 0.1.0 | MIT |
| bplist-parser | 0.3.1 | MIT |
| brace-expansion | 1.1.12 | MIT |
| brace-expansion | 5.0.4 | MIT |
| braces | 3.0.3 | MIT |
| browserslist | 4.28.1 | MIT |
| bser | 2.1.1 | Apache-2.0 |
| buffer | 5.7.1 | MIT |
| buffer | 6.0.3 | MIT |
| buffer-equal | 0.0.1 | MIT |
| buffer-from | 1.1.2 | MIT |
| burnt | 0.13.0 | MIT |
| bytes | 3.1.2 | MIT |
| call-bind | 1.0.8 | MIT |
| call-bind-apply-helpers | 1.0.2 | MIT |
| call-bound | 1.0.4 | MIT |
| callsites | 3.1.0 | MIT |
| camelcase | 5.3.1 | MIT |
| camelcase | 6.3.0 | MIT |
| camelize | 1.0.1 | MIT |
| caniuse-lite | 1.0.30001776 | CC-BY-4.0 |
| canvaskit-wasm | 0.40.0 | BSD-3-Clause |
| centra | 2.7.0 | MIT |
| chalk | 2.4.2 | MIT |
| chalk | 4.1.2 | MIT |
| char-regex | 1.0.2 | MIT |
| character-entities-html4 | 1.1.4 | MIT |
| character-entities-legacy | 1.1.4 | MIT |
| chrome-launcher | 0.15.2 | Apache-2.0 |
| chromium-edge-launcher | 0.2.0 | Apache-2.0 |
| ci-info | 2.0.0 | MIT |
| ci-info | 3.9.0 | MIT |
| cjs-module-lexer | 1.4.3 | MIT |
| clamp | 1.0.1 | MIT |
| cli-cursor | 2.1.0 | MIT |
| cli-spinners | 2.9.2 | MIT |
| client-only | 0.0.1 | MIT |
| cliui | 8.0.1 | ISC |
| clone | 1.0.4 | MIT |
| co | 4.6.0 | MIT |
| collect-v8-coverage | 1.0.3 | MIT |
| color | 3.2.1 | MIT |
| color | 4.2.3 | MIT |
| color-convert | 1.9.3 | MIT |
| color-convert | 2.0.1 | MIT |
| color-name | 1.1.3 | MIT |
| color-name | 1.1.4 | MIT |
| color-string | 1.9.1 | MIT |
| colorthief | 2.7.0 | MIT |
| commander | 12.1.0 | MIT |
| commander | 2.20.3 | MIT |
| commander | 7.2.0 | MIT |
| compressible | 2.0.18 | MIT |
| compression | 1.8.1 | MIT |
| concat-map | 0.0.1 | MIT |
| connect | 3.7.0 | MIT |
| convert-source-map | 2.0.0 | MIT |
| cookie | 0.4.2 | MIT |
| cookie-signature | 1.2.2 | MIT |
| core-js-compat | 3.48.0 | MIT |
| core-util-is | 1.0.3 | MIT |
| cosmiconfig | 8.3.6 | MIT |
| create-jest | 29.7.0 | MIT |
| create-require | 1.1.1 | MIT |
| cross-fetch | 3.2.0 | MIT |
| cross-spawn | 7.0.6 | MIT |
| css-color-keywords | 1.0.0 | ISC |
| css-in-js-utils | 3.1.0 | MIT |
| css-select | 5.2.2 | BSD-2-Clause |
| css-to-react-native | 3.2.0 | MIT |
| css-tree | 1.1.3 | MIT |
| css-tree | 2.2.1 | MIT |
| css-tree | 2.3.1 | MIT |
| css-what | 6.2.2 | BSD-2-Clause |
| csso | 5.0.5 | MIT |
| csstype | 3.2.3 | MIT |
| cwise-compiler | 1.1.3 | MIT |
| dafo | 0.1.1 | Custom: https://img.shields.io/npm/dt/dafo.svg |
| data-uri-to-buffer | 3.0.1 | MIT |
| debug | 2.6.9 | MIT |
| debug | 3.2.7 | MIT |
| debug | 4.4.3 | MIT |
| decode-uri-component | 0.2.2 | MIT |
| dedent | 1.7.2 | MIT |
| deepmerge | 4.3.1 | MIT |
| defaults | 1.0.4 | MIT |
| define-data-property | 1.1.4 | MIT |
| define-lazy-prop | 2.0.0 | MIT |
| deno | 0.1.1 | MIT |
| depd | 2.0.0 | MIT |
| deprecated-react-native-prop-types | 2.3.0 | MIT |
| deprecated-react-native-prop-types | 5.0.0 | MIT |
| destroy | 1.2.0 | MIT |
| detect-libc | 2.1.2 | Apache-2.0 |
| detect-newline | 3.1.0 | MIT |
| detect-node-es | 1.1.0 | MIT |
| diff | 4.0.4 | BSD-3-Clause |
| diff-sequences | 29.6.3 | MIT |
| dnssd-advertise | 1.1.3 | MIT |
| dom-serializer | 0.2.2 | MIT |
| dom-serializer | 1.4.1 | MIT |
| dom-serializer | 2.0.0 | MIT |
| dom-walk | 0.1.2 | MIT |
| domelementtype | 1.3.1 | BSD-2-Clause |
| domelementtype | 2.3.0 | BSD-2-Clause |
| domhandler | 2.4.2 | BSD-2-Clause |
| domhandler | 4.3.1 | BSD-2-Clause |
| domhandler | 5.0.3 | BSD-2-Clause |
| domutils | 1.7.0 | BSD-2-Clause |
| domutils | 2.8.0 | BSD-2-Clause |
| domutils | 3.2.2 | BSD-2-Clause |
| dooboolab-welcome | 1.3.2 | ISC |
| dot-case | 3.0.4 | MIT |
| dotenv | 16.6.1 | BSD-2-Clause |
| dunder-proto | 1.0.1 | MIT |
| ee-first | 1.1.1 | MIT |
| electron-to-chromium | 1.5.307 | ISC |
| emittery | 0.13.1 | MIT |
| emoji-regex | 8.0.0 | MIT |
| encodeurl | 1.0.2 | MIT |
| encodeurl | 2.0.0 | MIT |
| entities | 1.1.2 | BSD-2-Clause |
| entities | 2.2.0 | BSD-2-Clause |
| entities | 3.0.1 | BSD-2-Clause |
| entities | 4.5.0 | BSD-2-Clause |
| error-ex | 1.3.4 | MIT |
| error-stack-parser | 2.1.4 | MIT |
| es-define-property | 1.0.1 | MIT |
| es-errors | 1.3.0 | MIT |
| es-object-atoms | 1.1.1 | MIT |
| escalade | 3.2.0 | MIT |
| escape-html | 1.0.3 | MIT |
| escape-string-regexp | 1.0.5 | MIT |
| escape-string-regexp | 2.0.0 | MIT |
| escape-string-regexp | 4.0.0 | MIT |
| esprima | 4.0.1 | BSD-2-Clause |
| etag | 1.8.1 | MIT |
| event-target-shim | 5.0.1 | MIT |
| eventemitter2 | 1.0.5 | MIT |
| events | 3.3.0 | MIT |
| execa | 5.1.1 | MIT |
| exif-parser | 0.1.12 | MIT* |
| exit | 0.1.2 | MIT |
| expect | 29.7.0 | MIT |
| expo | 55.0.4 | MIT |
| expo-application | 55.0.8 | MIT |
| expo-asset | 55.0.8 | MIT |
| expo-audio | 55.0.8 | MIT |
| expo-blur | 55.0.8 | MIT |
| expo-clipboard | 55.0.8 | MIT |
| expo-constants | 55.0.7 | MIT |
| expo-crypto | 55.0.14 | MIT |
| expo-dev-client | 55.0.11 | MIT |
| expo-dev-launcher | 55.0.12 | MIT |
| expo-dev-menu | 55.0.11 | MIT |
| expo-dev-menu-interface | 55.0.1 | MIT |
| expo-device | 55.0.9 | MIT |
| expo-document-picker | 55.0.8 | MIT |
| expo-eas-client | 55.0.2 | MIT |
| expo-file-system | 55.0.10 | MIT |
| expo-font | 55.0.4 | MIT |
| expo-glass-effect | 55.0.7 | MIT |
| expo-haptics | 55.0.8 | MIT |
| expo-image | 55.0.5 | MIT |
| expo-json-utils | 55.0.0 | MIT |
| expo-keep-awake | 55.0.4 | MIT |
| expo-linear-gradient | 55.0.8 | MIT |
| expo-linking | 55.0.7 | MIT |
| expo-manifests | 55.0.9 | MIT |
| expo-media-library | 55.0.9 | MIT |
| expo-modules-autolinking | 55.0.8 | MIT |
| expo-modules-core | 55.0.13 | MIT |
| expo-navigation-bar | 55.0.8 | MIT |
| expo-notifications | 55.0.10 | MIT |
| expo-router | 55.0.3 | MIT |
| expo-server | 55.0.6 | MIT |
| expo-share-intent | 6.0.0 | MIT |
| expo-sharing | 55.0.11 | MIT |
| expo-splash-screen | 55.0.10 | MIT |
| expo-sqlite | 55.0.10 | MIT |
| expo-status-bar | 55.0.4 | MIT |
| expo-store-review | 55.0.8 | MIT |
| expo-structured-headers | 55.0.0 | MIT |
| expo-symbols | 55.0.5 | MIT |
| expo-system-ui | 55.0.9 | MIT |
| expo-updates | 55.0.12 | MIT |
| expo-updates-interface | 55.1.3 | MIT |
| expo-web-browser | 55.0.9 | MIT |
| exponential-backoff | 3.1.3 | Apache-2.0 |
| fast-deep-equal | 3.1.3 | MIT |
| fast-json-stable-stringify | 2.1.0 | MIT |
| fast-xml-builder | 1.1.4 | MIT |
| fast-xml-parser | 5.5.8 | MIT |
| fb-dotslash | 0.5.8 | (MIT OR Apache-2.0) |
| fb-watchman | 2.0.2 | Apache-2.0 |
| fbjs | 3.0.5 | MIT |
| fbjs-css-vars | 1.0.2 | MIT |
| fetch-nodeshim | 0.4.9 | MIT |
| file-type | 16.5.4 | MIT |
| fill-range | 7.1.1 | MIT |
| filter-obj | 1.1.0 | MIT |
| finalhandler | 1.1.2 | MIT |
| find-up | 4.1.0 | MIT |
| flow-enums-runtime | 0.0.6 | MIT |
| follow-redirects | 1.15.11 | MIT |
| fontfaceobserver | 2.3.0 | BSD-2-Clause |
| for-each | 0.3.5 | MIT |
| framer-motion | 6.5.1 | MIT |
| framesync | 6.0.1 | MIT |
| fresh | 0.5.2 | MIT |
| fs.realpath | 1.0.0 | ISC |
| fsevents | 2.3.3 | MIT |
| function-bind | 1.1.2 | MIT |
| fuse.js | 7.1.0 | Apache-2.0 |
| generator-function | 2.0.1 | MIT |
| gensync | 1.0.0-beta.2 | MIT |
| get-caller-file | 2.0.5 | ISC |
| get-intrinsic | 1.3.0 | MIT |
| get-nonce | 1.0.1 | MIT |
| get-package-type | 0.1.0 | MIT |
| get-proto | 1.0.1 | MIT |
| get-stream | 6.0.1 | MIT |
| getenv | 2.0.0 | MIT |
| gifwrap | 0.9.4 | MIT |
| glob | 13.0.6 | BlueOak-1.0.0 |
| glob | 7.2.3 | ISC |
| global | 4.4.0 | MIT |
| gopd | 1.2.0 | MIT |
| graceful-fs | 4.2.11 | ISC |
| has-flag | 3.0.0 | MIT |
| has-flag | 4.0.0 | MIT |
| has-property-descriptors | 1.0.2 | MIT |
| has-symbols | 1.1.0 | MIT |
| has-tostringtag | 1.0.2 | MIT |
| hasown | 2.0.2 | MIT |
| hermes-compiler | 0.14.1 | MIT |
| hermes-estree | 0.32.0 | MIT |
| hermes-estree | 0.32.1 | MIT |
| hermes-estree | 0.33.3 | MIT |
| hermes-parser | 0.32.0 | MIT |
| hermes-parser | 0.32.1 | MIT |
| hermes-parser | 0.33.3 | MIT |
| hey-listen | 1.0.8 | MIT |
| hoist-non-react-statics | 3.3.2 | BSD-3-Clause |
| hosted-git-info | 7.0.2 | ISC |
| html-escaper | 2.0.2 | MIT |
| html-parse-stringify | 3.0.1 | MIT |
| htmlparser2 | 7.2.0 | MIT |
| htmlparser2-without-node-native | 3.9.2 | MIT |
| http-errors | 2.0.1 | MIT |
| https-proxy-agent | 5.0.1 | MIT |
| https-proxy-agent | 7.0.6 | MIT |
| human-signals | 2.1.0 | Apache-2.0 |
| hyphenate-style-name | 1.1.0 | BSD-3-Clause |
| i18next | 24.2.3 | MIT |
| iceberg-js | 0.8.1 | MIT |
| ieee754 | 1.2.1 | BSD-3-Clause |
| ignore | 5.3.2 | MIT |
| image-q | 4.0.0 | MIT |
| image-size | 1.2.1 | MIT |
| import-fresh | 3.3.1 | MIT |
| import-local | 3.2.0 | MIT |
| imurmurhash | 0.1.4 | MIT |
| indent-string | 4.0.0 | MIT |
| inflight | 1.0.6 | ISC |
| inherits | 2.0.4 | ISC |
| inline-style-prefixer | 7.0.1 | MIT |
| invariant | 2.2.4 | MIT |
| iota-array | 1.0.0 | MIT |
| is-arguments | 1.2.0 | MIT |
| is-arrayish | 0.2.1 | MIT |
| is-arrayish | 0.3.4 | MIT |
| is-buffer | 1.1.6 | MIT |
| is-callable | 1.2.7 | MIT |
| is-core-module | 2.16.1 | MIT |
| is-docker | 2.2.1 | MIT |
| is-fullwidth-code-point | 3.0.0 | MIT |
| is-function | 1.0.2 | MIT |
| is-generator-fn | 2.1.0 | MIT |
| is-generator-function | 1.1.2 | MIT |
| is-number | 7.0.0 | MIT |
| is-plain-obj | 2.1.0 | MIT |
| is-regex | 1.2.1 | MIT |
| is-stream | 2.0.1 | MIT |
| is-typed-array | 1.1.15 | MIT |
| is-wsl | 2.2.0 | MIT |
| isarray | 1.0.0 | MIT |
| isexe | 2.0.0 | ISC |
| istanbul-lib-coverage | 3.2.2 | BSD-3-Clause |
| istanbul-lib-instrument | 5.2.1 | BSD-3-Clause |
| istanbul-lib-instrument | 6.0.3 | BSD-3-Clause |
| istanbul-lib-report | 3.0.1 | BSD-3-Clause |
| istanbul-lib-source-maps | 4.0.1 | BSD-3-Clause |
| istanbul-reports | 3.2.0 | BSD-3-Clause |
| jest | 29.7.0 | MIT |
| jest-changed-files | 29.7.0 | MIT |
| jest-circus | 29.7.0 | MIT |
| jest-cli | 29.7.0 | MIT |
| jest-config | 29.7.0 | MIT |
| jest-diff | 29.7.0 | MIT |
| jest-diff | 30.2.0 | MIT |
| jest-docblock | 29.7.0 | MIT |
| jest-each | 29.7.0 | MIT |
| jest-environment-node | 29.7.0 | MIT |
| jest-get-type | 29.6.3 | MIT |
| jest-haste-map | 29.7.0 | MIT |
| jest-leak-detector | 29.7.0 | MIT |
| jest-matcher-utils | 29.7.0 | MIT |
| jest-matcher-utils | 30.2.0 | MIT |
| jest-message-util | 29.7.0 | MIT |
| jest-mock | 29.7.0 | MIT |
| jest-pnp-resolver | 1.2.3 | MIT |
| jest-regex-util | 29.6.3 | MIT |
| jest-resolve | 29.7.0 | MIT |
| jest-resolve-dependencies | 29.7.0 | MIT |
| jest-runner | 29.7.0 | MIT |
| jest-runtime | 29.7.0 | MIT |
| jest-snapshot | 29.7.0 | MIT |
| jest-util | 29.7.0 | MIT |
| jest-validate | 29.7.0 | MIT |
| jest-watcher | 29.7.0 | MIT |
| jest-worker | 29.7.0 | MIT |
| jimp-compact | 0.16.1 | MIT |
| jpeg-js | 0.4.4 | BSD-3-Clause |
| js-tokens | 4.0.0 | MIT |
| js-yaml | 3.14.2 | MIT |
| js-yaml | 4.1.1 | MIT |
| jsc-safe-url | 0.2.4 | 0BSD |
| jsesc | 3.1.0 | MIT |
| json-parse-even-better-errors | 2.3.1 | MIT |
| json5 | 2.2.3 | MIT |
| kleur | 3.0.3 | MIT |
| lan-network | 0.2.0 | MIT |
| leven | 3.1.0 | MIT |
| lighthouse-logger | 1.4.2 | Apache-2.0 |
| lightningcss | 1.31.1 | MPL-2.0 |
| lightningcss-darwin-arm64 | 1.31.1 | MPL-2.0 |
| lines-and-columns | 1.2.4 | MIT |
| load-bmfont | 1.4.2 | MIT |
| locate-path | 5.0.0 | MIT |
| lodash | 4.17.23 | MIT |
| lodash.debounce | 4.0.8 | MIT |
| lodash.throttle | 4.1.1 | MIT |
| log-symbols | 2.2.0 | MIT |
| loose-envify | 1.4.0 | MIT |
| lower-case | 2.0.2 | MIT |
| lru-cache | 10.4.3 | ISC |
| lru-cache | 11.2.6 | BlueOak-1.0.0 |
| lru-cache | 5.1.1 | ISC |
| make-dir | 4.0.0 | MIT |
| make-error | 1.3.6 | ISC |
| makeerror | 1.0.12 | BSD-3-Clause |
| marky | 1.3.0 | Apache-2.0 |
| math-intrinsics | 1.1.0 | MIT |
| mdn-data | 2.0.14 | CC0-1.0 |
| mdn-data | 2.0.28 | CC0-1.0 |
| mdn-data | 2.0.30 | CC0-1.0 |
| memoize-one | 5.2.1 | MIT |
| memoize-one | 6.0.0 | MIT |
| merge-options | 3.0.4 | MIT |
| merge-stream | 2.0.0 | MIT |
| metro | 0.83.3 | MIT |
| metro | 0.83.5 | MIT |
| metro-babel-transformer | 0.83.3 | MIT |
| metro-babel-transformer | 0.83.5 | MIT |
| metro-cache | 0.83.3 | MIT |
| metro-cache | 0.83.5 | MIT |
| metro-cache-key | 0.83.3 | MIT |
| metro-cache-key | 0.83.5 | MIT |
| metro-config | 0.83.3 | MIT |
| metro-config | 0.83.5 | MIT |
| metro-core | 0.83.3 | MIT |
| metro-core | 0.83.5 | MIT |
| metro-file-map | 0.83.3 | MIT |
| metro-file-map | 0.83.5 | MIT |
| metro-minify-terser | 0.83.3 | MIT |
| metro-minify-terser | 0.83.5 | MIT |
| metro-resolver | 0.83.3 | MIT |
| metro-resolver | 0.83.5 | MIT |
| metro-runtime | 0.83.3 | MIT |
| metro-runtime | 0.83.5 | MIT |
| metro-source-map | 0.83.3 | MIT |
| metro-source-map | 0.83.5 | MIT |
| metro-symbolicate | 0.83.3 | MIT |
| metro-symbolicate | 0.83.5 | MIT |
| metro-transform-plugins | 0.83.3 | MIT |
| metro-transform-plugins | 0.83.5 | MIT |
| metro-transform-worker | 0.83.3 | MIT |
| metro-transform-worker | 0.83.5 | MIT |
| micromatch | 4.0.8 | MIT |
| mime | 1.6.0 | MIT |
| mime-db | 1.52.0 | MIT |
| mime-db | 1.54.0 | MIT |
| mime-types | 2.1.35 | MIT |
| mime-types | 3.0.2 | MIT |
| mimic-fn | 1.2.0 | MIT |
| mimic-fn | 2.1.0 | MIT |
| min-document | 2.19.2 | MIT |
| min-indent | 1.0.1 | MIT |
| minimatch | 10.2.4 | BlueOak-1.0.0 |
| minimatch | 3.1.5 | ISC |
| minimist | 1.2.8 | MIT |
| minipass | 7.1.3 | BlueOak-1.0.0 |
| mkdirp | 0.5.6 | MIT |
| mkdirp | 1.0.4 | MIT |
| moti | 0.29.0 | MIT |
| mrmime | 1.0.1 | MIT |
| ms | 2.0.0 | MIT |
| ms | 2.1.3 | MIT |
| multitars | 0.2.4 | MIT |
| nanoid | 3.3.11 | MIT |
| natural-compare | 1.4.0 | MIT |
| ndarray | 1.0.19 | MIT |
| ndarray-ops | 1.2.2 | MIT |
| ndarray-pixels | 4.1.0 | MIT |
| negotiator | 0.6.3 | MIT |
| negotiator | 0.6.4 | MIT |
| negotiator | 1.0.0 | MIT |
| no-case | 3.0.4 | MIT |
| noda | 0.1.2 | ISC |
| noda | 0.6.0 | ISC |
| node-fetch | 2.7.0 | MIT |
| node-forge | 1.3.3 | (BSD-3-Clause OR GPL-2.0) |
| node-int64 | 0.4.0 | MIT |
| node-releases | 2.0.36 | MIT |
| node-vibrant | 3.1.6 | MIT |
| normalize-path | 3.0.0 | MIT |
| npm-package-arg | 11.0.3 | ISC |
| npm-run-path | 4.0.1 | MIT |
| nth-check | 2.1.1 | BSD-2-Clause |
| nullthrows | 1.1.1 | MIT |
| ob1 | 0.83.3 | MIT |
| ob1 | 0.83.5 | MIT |
| object-assign | 4.1.1 | MIT |
| object-inspect | 1.13.4 | MIT |
| omggif | 1.0.10 | MIT |
| on-finished | 2.3.0 | MIT |
| on-finished | 2.4.1 | MIT |
| on-headers | 1.1.0 | MIT |
| once | 1.4.0 | ISC |
| onetime | 2.0.1 | MIT |
| onetime | 5.1.2 | MIT |
| open | 7.4.2 | MIT |
| open | 8.4.2 | MIT |
| ora | 3.4.0 | MIT |
| p-limit | 2.3.0 | MIT |
| p-limit | 3.1.0 | MIT |
| p-locate | 4.1.0 | MIT |
| p-try | 2.2.0 | MIT |
| pako | 1.0.11 | (MIT AND Zlib) |
| parent-module | 1.0.1 | MIT |
| parse-bmfont-ascii | 1.0.6 | MIT |
| parse-bmfont-binary | 1.0.6 | MIT |
| parse-bmfont-xml | 1.1.6 | MIT |
| parse-headers | 2.0.6 | MIT |
| parse-json | 5.2.0 | MIT |
| parse-png | 2.1.0 | MIT |
| parseurl | 1.3.3 | MIT |
| path-dirname | 1.0.2 | MIT |
| path-exists | 4.0.0 | MIT |
| path-expression-matcher | 1.5.0 | MIT |
| path-is-absolute | 1.0.1 | MIT |
| path-key | 3.1.1 | MIT |
| path-parse | 1.0.7 | MIT |
| path-scurry | 2.0.2 | BlueOak-1.0.0 |
| path-type | 4.0.0 | MIT |
| peek-readable | 4.1.0 | MIT |
| phin | 2.9.3 | MIT |
| phin | 3.7.1 | MIT |
| picocolors | 1.1.1 | ISC |
| picomatch | 2.3.1 | MIT |
| picomatch | 4.0.3 | MIT |
| pirates | 4.0.7 | MIT |
| pixelmatch | 4.0.2 | ISC |
| pkg-dir | 4.2.0 | MIT |
| plist | 3.1.0 | MIT |
| pngjs | 3.4.0 | MIT |
| popmotion | 11.0.3 | MIT |
| possible-typed-array-names | 1.1.0 | MIT |
| postcss | 8.4.49 | MIT |
| postcss-value-parser | 4.2.0 | MIT |
| posthog-react-native | 4.41.1 | MIT |
| pretty-format | 29.7.0 | MIT |
| pretty-format | 30.2.0 | MIT |
| proc-log | 4.2.0 | ISC |
| process | 0.11.10 | MIT |
| process-nextick-args | 2.0.1 | MIT |
| progress | 2.0.3 | MIT |
| promise | 7.3.1 | MIT |
| promise | 8.3.0 | MIT |
| prompts | 2.4.2 | MIT |
| prop-types | 15.8.1 | MIT |
| proxy-from-env | 1.1.0 | MIT |
| punycode | 1.4.1 | MIT |
| pure-rand | 6.1.0 | MIT |
| qir | 0.1.0 | ISC |
| qs | 6.15.0 | BSD-3-Clause |
| query-string | 7.1.3 | MIT |
| queue | 6.0.2 | MIT |
| ramda | 0.27.2 | MIT |
| range-parser | 1.2.1 | MIT |
| react | 19.2.0 | MIT |
| react-devtools-core | 6.1.5 | MIT |
| react-dom | 19.2.0 | MIT |
| react-fast-compare | 3.2.2 | MIT |
| react-freeze | 1.0.4 | MIT |
| react-i18next | 15.7.4 | MIT |
| react-is | 16.13.1 | MIT |
| react-is | 18.3.1 | MIT |
| react-is | 19.2.4 | MIT |
| react-native | 0.83.2 | MIT |
| react-native-actions-sheet | 10.1.2 | MIT |
| react-native-device-info | 14.1.1 | MIT |
| react-native-draggable-flatlist | 4.0.3 | MIT |
| react-native-gesture-handler | 2.30.0 | MIT |
| react-native-htmlview | 0.17.0 | ISC |
| react-native-image-colors | 1.5.2 | MIT |
| react-native-indicators | 0.17.0 | BSD-3-Clause |
| react-native-is-edge-to-edge | 1.2.1 | MIT |
| react-native-is-edge-to-edge | 1.3.1 | MIT |
| react-native-mmkv | 4.2.0 | MIT |
| react-native-modalize | 2.1.1 | MIT |
| react-native-nitro-modules | 0.35.0 | MIT |
| react-native-reanimated | 4.2.1 | MIT |
| react-native-reanimated-carousel | 3.5.1 | MIT |
| react-native-render-html | 6.3.4 | BSD-2-Clause |
| react-native-safe-area-context | 5.6.2 | MIT |
| react-native-screens | 4.23.0 | MIT |
| react-native-size-matters | 0.4.2 | MIT |
| react-native-svg | 15.15.3 | MIT |
| react-native-svg-transformer | 1.5.3 | MIT |
| react-native-switch-toggle | 2.2.1 | MIT |
| react-native-toggle-element | 2.1.1 | MIT |
| react-native-web | 0.21.2 | MIT |
| react-native-worklets | 0.7.2 | MIT |
| react-reconciler | 0.31.0 | MIT |
| react-refresh | 0.14.2 | MIT |
| react-remove-scroll | 2.7.2 | MIT |
| react-remove-scroll-bar | 2.3.8 | MIT |
| react-style-singleton | 2.2.3 | MIT |
| react-test-renderer | 19.2.0 | MIT |
| readable-stream | 2.3.8 | MIT |
| readable-stream | 4.7.0 | MIT |
| readable-web-to-node-stream | 3.0.4 | MIT |
| redent | 3.0.0 | MIT |
| regenerate | 1.4.2 | MIT |
| regenerate-unicode-properties | 10.2.2 | MIT |
| regenerator-runtime | 0.13.11 | MIT |
| regexpu-core | 6.4.0 | MIT |
| regjsgen | 0.8.0 | MIT |
| regjsparser | 0.13.0 | BSD-2-Clause |
| require-directory | 2.1.1 | MIT |
| resolve | 1.22.11 | MIT |
| resolve-cwd | 3.0.0 | MIT |
| resolve-from | 4.0.0 | MIT |
| resolve-from | 5.0.0 | MIT |
| resolve-workspace-root | 2.0.1 | MIT |
| resolve.exports | 2.0.3 | MIT |
| restore-cursor | 2.0.0 | MIT |
| rimraf | 3.0.2 | ISC |
| rn-sliding-up-panel | 2.4.6 | MIT |
| safe-buffer | 5.1.2 | MIT |
| safe-buffer | 5.2.1 | MIT |
| safe-regex-test | 1.1.0 | MIT |
| sax | 1.5.0 | BlueOak-1.0.0 |
| scheduler | 0.25.0 | MIT |
| scheduler | 0.27.0 | MIT |
| semver | 6.3.1 | ISC |
| semver | 7.6.3 | ISC |
| semver | 7.7.3 | ISC |
| semver | 7.7.4 | ISC |
| send | 0.19.2 | MIT |
| serialize-error | 2.1.0 | MIT |
| serve-static | 1.16.3 | MIT |
| server-only | 0.0.1 | MIT |
| set-cookie-parser | 2.7.2 | MIT |
| set-function-length | 1.2.2 | MIT |
| setimmediate | 1.0.5 | MIT |
| setprototypeof | 1.2.0 | ISC |
| sf-symbols-typescript | 1.0.0 | MIT |
| sf-symbols-typescript | 2.2.0 | MIT |
| shallowequal | 1.1.0 | MIT |
| sharp | 0.33.5 | Apache-2.0 |
| shebang-command | 2.0.0 | MIT |
| shebang-regex | 3.0.0 | MIT |
| shell-quote | 1.8.3 | MIT |
| side-channel | 1.1.0 | MIT |
| side-channel-list | 1.0.0 | MIT |
| side-channel-map | 1.0.1 | MIT |
| side-channel-weakmap | 1.0.2 | MIT |
| signal-exit | 3.0.7 | ISC |
| simple-plist | 1.3.1 | MIT |
| simple-swizzle | 0.2.4 | MIT |
| sisteransi | 1.0.5 | MIT |
| slash | 3.0.0 | MIT |
| slugify | 1.6.6 | MIT |
| snake-case | 3.0.4 | MIT |
| sonner | 2.0.7 | MIT |
| source-map | 0.5.7 | BSD-3-Clause |
| source-map | 0.6.1 | BSD-3-Clause |
| source-map | 0.7.6 | BSD-3-Clause |
| source-map-js | 1.2.1 | BSD-3-Clause |
| source-map-support | 0.5.13 | MIT |
| source-map-support | 0.5.21 | MIT |
| split-on-first | 1.1.0 | MIT |
| sprintf-js | 1.0.3 | BSD-3-Clause |
| stack-utils | 2.0.6 | MIT |
| stackframe | 1.3.4 | MIT |
| stacktrace-parser | 0.1.11 | MIT |
| statuses | 1.5.0 | MIT |
| statuses | 2.0.2 | MIT |
| stream-buffers | 2.2.0 | Unlicense |
| stream-slice | 0.1.2 | MIT |
| strict-uri-encode | 2.0.0 | MIT |
| string_decoder | 1.1.1 | MIT |
| string_decoder | 1.3.0 | MIT |
| string-length | 4.0.2 | MIT |
| string-width | 4.2.3 | MIT |
| stringify-entities | 3.1.0 | MIT |
| strip-ansi | 5.2.0 | MIT |
| strip-ansi | 6.0.1 | MIT |
| strip-bom | 4.0.0 | MIT |
| strip-final-newline | 2.0.0 | MIT |
| strip-indent | 3.0.0 | MIT |
| strip-json-comments | 3.1.1 | MIT |
| strnum | 2.2.3 | MIT |
| strtok3 | 6.3.0 | MIT |
| structured-headers | 0.4.1 | MIT |
| style-value-types | 5.0.0 | MIT |
| styleq | 0.1.3 | MIT |
| supports-color | 5.5.0 | MIT |
| supports-color | 7.2.0 | MIT |
| supports-color | 8.1.1 | MIT |
| supports-hyperlinks | 2.3.0 | MIT |
| supports-preserve-symlinks-flag | 1.0.0 | MIT |
| svg-parser | 2.0.4 | MIT |
| svgo | 3.3.3 | MIT |
| terminal-link | 2.1.1 | MIT |
| terser | 5.46.0 | BSD-2-Clause |
| test-exclude | 6.0.0 | ISC |
| throat | 5.0.0 | MIT |
| timm | 1.7.1 | MIT |
| tinycolor2 | 1.6.0 | MIT |
| tmpl | 1.0.5 | BSD-3-Clause |
| to-regex-range | 5.0.1 | MIT |
| toidentifier | 1.0.1 | MIT |
| token-types | 4.2.1 | MIT |
| toqr | 0.1.1 | MIT |
| tr46 | 0.0.3 | MIT |
| ts-node | 10.9.2 | MIT |
| ts-toolbelt | 6.15.5 | Apache-2.0 |
| tslib | 2.8.1 | 0BSD |
| type-detect | 4.0.8 | MIT |
| type-fest | 0.21.3 | (MIT OR CC0-1.0) |
| type-fest | 0.7.1 | (MIT OR CC0-1.0) |
| typescript | 5.9.3 | Apache-2.0 |
| ua-parser-js | 0.7.41 | MIT |
| ua-parser-js | 1.0.41 | MIT |
| undici-types | 6.21.0 | MIT |
| unicode-canonical-property-names-ecmascript | 2.0.1 | MIT |
| unicode-match-property-ecmascript | 2.0.0 | MIT |
| unicode-match-property-value-ecmascript | 2.2.1 | MIT |
| unicode-property-aliases-ecmascript | 2.2.0 | MIT |
| uniq | 1.0.1 | MIT |
| unpipe | 1.0.0 | MIT |
| update-browserslist-db | 1.2.3 | MIT |
| urijs | 1.19.11 | MIT |
| url | 0.11.4 | MIT |
| use-callback-ref | 1.3.3 | MIT |
| use-latest-callback | 0.2.6 | MIT |
| use-sidecar | 1.1.3 | MIT |
| use-sync-external-store | 1.6.0 | MIT |
| utif | 2.0.1 | MIT |
| util | 0.12.5 | MIT |
| util-deprecate | 1.0.2 | MIT |
| utils-merge | 1.0.1 | MIT |
| uuid | 7.0.3 | MIT |
| v8-compile-cache-lib | 3.0.1 | MIT |
| v8-to-istanbul | 9.3.0 | ISC |
| validate-npm-package-name | 5.0.1 | ISC |
| vary | 1.1.2 | MIT |
| vaul | 1.1.2 | MIT |
| vlq | 1.0.1 | MIT |
| void-elements | 3.1.0 | MIT |
| walker | 1.0.8 | Apache-2.0 |
| warn-once | 0.1.1 | MIT |
| wcwidth | 1.0.1 | MIT |
| web-encoding | 1.1.5 | MIT |
| web-streams-polyfill | 3.3.3 | MIT |
| webidl-conversions | 3.0.1 | BSD-2-Clause |
| whatwg-fetch | 3.6.20 | MIT |
| whatwg-url | 5.0.0 | MIT |
| whatwg-url-minimum | 0.1.1 | MIT |
| which | 2.0.2 | ISC |
| which-typed-array | 1.1.20 | MIT |
| wrap-ansi | 7.0.0 | MIT |
| wrappy | 1.0.2 | ISC |
| write-file-atomic | 4.0.2 | ISC |
| ws | 7.5.10 | MIT |
| ws | 8.19.0 | MIT |
| xcode | 3.0.1 | Apache-2.0 |
| xhr | 2.6.0 | MIT |
| xml-parse-from-string | 1.0.1 | MIT |
| xml2js | 0.5.0 | MIT |
| xml2js | 0.6.0 | MIT |
| xmlbuilder | 11.0.1 | MIT |
| xmlbuilder | 15.1.1 | MIT |
| xtend | 4.0.2 | MIT |
| y18n | 5.0.8 | ISC |
| yallist | 3.1.1 | ISC |
| yaml | 2.8.2 | ISC |
| yargs | 17.7.2 | MIT |
| yargs-parser | 21.1.1 | ISC |
| yn | 3.1.1 | MIT |
| yocto-queue | 0.1.0 | MIT |
| zod | 3.25.76 | MIT |
| zustand | 4.5.7 | MIT |
