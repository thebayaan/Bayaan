# Bayaan v3 — Verified Database & Data Schemas

> **Source of truth**: Extracted directly (read-only) via `sqlite3 .schema` and payload inspection from Bayaan's production databases in `../Bayaan-hifz` and `../Bayaan` (including commit `c47320be` / PR #522 compressed `irab-v2.db`, `feature/indopak-610-pages`, and `origin/feat/global-localization-engine`).
>
> **Important invariant**: Stage 2 Rust crates (`bayaan-db`, `bayaan-mushaf`, `bayaan-quran`, `bayaan-i18n`) **must match these tables, column names, encodings, and word-numbering systems byte-for-byte** so Bayaan v3 reads Bayaan's existing bundled SQLite assets with zero data conversion.

---

## Critical Coordinate System Note: WBW (77,429) vs. Digital Khatt (83,668)

Bayaan's databases use **two distinct word-numbering grids** on Hafs text:

1. **WBW / Word-Study / I'rab grid (77,429 words, 6,236 verses)**:
   - Used by `wbw-en.db`, `irab-v2.db`, `gharib-v1.db`, and `rasm-v1.db`.
   - 1-based `position` per `verse_key` (`"s:a"`), excluding ayah-end markers.
2. **Digital Khatt grid (83,668 rows = 77,432 content words + 6,236 ayah-end markers)**:
   - Used by `digital-khatt-v2.db`, all `dk_words_*.db`, `dk_readings.db`, `quran-search-v1.db`, `qpc-quran-script.db`, and `indopak-nastaleeq.db`.
   - Splits `بَعْدَ مَا` into two words in **`2:181`**, **`8:6`**, and **`13:37`** (+3 content words vs WBW), and appends 1 ayah-end marker token at the end of every verse.
   - Any cross-feature join from a Mushaf tap (Digital Khatt `position`) into `irab-v2.db`, `gharib-v1.db`, `rasm-v1.db`, or `wbw-en.db` **must map the Digital Khatt slot to WBW position first** (owned by `bayaan-quran`).

---

## 1. `assets/data/quran-search-v1.db` (1,732,608 bytes)

Inverted word-form, root, and lemma search index (Hafs Digital Khatt grid, `meta.format = '2'`, `meta.normalizer = '3'`, `meta.complete = '1'`).

### Schema
```sql
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);

CREATE TABLE forms (
  form TEXT PRIMARY KEY,
  postings TEXT NOT NULL,
  whole INTEGER NOT NULL
) WITHOUT ROWID;

CREATE TABLE roots (
  id INTEGER PRIMARY KEY,
  root TEXT NOT NULL UNIQUE,
  words INTEGER NOT NULL,
  ayahs INTEGER NOT NULL
);

CREATE TABLE lemmas (
  id INTEGER PRIMARY KEY,
  root_id INTEGER NOT NULL,
  lemma TEXT,
  words INTEGER NOT NULL,
  ayahs INTEGER NOT NULL,
  postings TEXT NOT NULL
);

CREATE INDEX lemmas_by_root ON lemmas (root_id, words DESC);
```

### Row Counts & Metadata
- `forms`: 21,521 rows | `lemmas`: 4,659 rows | `roots`: 1,642 rows | `meta`: 16 rows
- Key `meta` entries: `format='2'`, `normalizer='3'`, `complete='1'`, `verses='6236'`, `words='77432'`, `postings='125012'`, `content_sha256`, `dk_words_sha256`, `irab_morph_sha256`.

### Postings Encoding (`forms.postings`, `lemmas.postings`)
- Comma-separated **base-36** ascending integers (`^[0-9a-z]+$`).
- First element is absolute; every subsequent element is a **delta** from the previous decoded `code`.
- Bit packing (`code < 2^26`):
  - `slot = code / 32` (`code >> 5`)
  - `verse_index = slot / 256` (`0..6235` in mushaf order)
  - `position = slot % 256` (`1..255`, Digital Khatt 1-based word slot; stride 256 prevents phrases crossing verses)
  - `flags = code % 32` (`code & 0x1F`):
    - bits `0..1` (`flags & 3`): `tier` (`3` = full spelling, `2` = without proclitics, `1` = without article `ال`)
    - bit `2` (`4`): `has_hamza`
    - bit `3` (`8`): `rasm_only`
    - bit `4` (`16`): reserved (`other_rewayah`, `0` in v1)
- `forms.whole == 1`: form matches only a whole typed word (never a prefix match).
- `lemmas.lemma` is nullable (`NULL` holds root words without a lemma).

---

## 2. `assets/data/irab-v2.db` (20,242,432 bytes uncompressed / 12,656,640 bytes compressed in PR #522 `c47320be`)

Word-level syntactic i'rab, morphology (NoorBayan Quranic Treebank + Quranic Arabic Corpus + MASAQ cross-check), and two classical i'rab books:
- Book `309`: `التبيان في إعراب القرآن` — `أبو البقاء العكبري (ت ٦١٦هـ)`
- Book `318`: `إعراب القرآن` — `أبو جعفر النحاس (ت ٣٣٨هـ)`

### Schema — Compressed v2 Format (PR #522 / commit `c47320be`, canonical target)
```sql
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);

CREATE TABLE word_irab (
  verse_key TEXT NOT NULL,
  position INTEGER NOT NULL,
  entries TEXT NOT NULL,
  agreed INTEGER NOT NULL,
  morph TEXT NOT NULL,
  PRIMARY KEY (verse_key, position)
) WITHOUT ROWID;

CREATE TABLE books (
  id INTEGER PRIMARY KEY,
  name_ar TEXT NOT NULL,
  author_ar TEXT NOT NULL
);

CREATE TABLE passages (
  id INTEGER PRIMARY KEY,
  book_id INTEGER NOT NULL,
  part TEXT,
  page TEXT,
  text BLOB NOT NULL
);

CREATE TABLE verse_passages (
  verse_key TEXT NOT NULL,
  book_id INTEGER NOT NULL,
  ord INTEGER NOT NULL,
  passage_id INTEGER NOT NULL,
  PRIMARY KEY (verse_key, book_id, ord)
) WITHOUT ROWID;
```

### Backward-Compatibility Note (`irab-v2.db` Pre-PR #522 vs. PR #522)
- In the pre-`c47320be` DB currently checked into `Bayaan-hifz/assets/data/irab-v2.db`:
  - `meta` lacks `passages_encoding`
  - `passages.text` is plain `TEXT NOT NULL` (UTF-8)
  - `verse_passages` PK is `(book_id, verse_key, ord)`
- In the PR #522 (`c47320be`) compressed DB:
  - `meta.passages_encoding = 'deflate-raw'`
  - `passages.text` is `BLOB NOT NULL` containing **raw-deflated UTF-8** (no zlib/gzip header — decode with `flate2::read::DeflateDecoder`)
  - `verse_passages` PK is `(verse_key, book_id, ord)` (optimizing single-verse lookups!)
- **Requirement for `bayaan-db`**: Check `meta.passages_encoding` and handle **both** `ValueRef::Text` (uncompressed) and `ValueRef::Blob` (raw-deflate via `flate2::read::DeflateDecoder`) transparently!

### Row Counts & Payload Encodings
- `word_irab`: 77,429 rows | `texts`: 13,345 interned strings (`id = 0` is `""`) | `books`: 2 | `passages`: 2,720 | `verse_passages`: 11,861
- `word_irab.entries` JSON array: `[[kind_code, label_text_id, body_text_id, span_from?, span_to?], ...]`
  - `kind_code`: `"p"` (Prefix), `"s"` (Stem), `"x"` (Suffix), `"i"` (Implied), `"h"` (Phrase), `"a"` (Alt)
  - `label_text_id`, `body_text_id`: indices into `texts(id)`
  - `span_from`, `span_to`: optional `"s:a:w"` strings for multi-word phrase spans
- `word_irab.morph` JSON array: `[[label_text_id, value_text_id], ...]`
- `word_irab.agreed`: `1` when Treebank and MASAQ agree, `0` otherwise.
- Word placeholders inside strings: `{{w}}` (same verse, 1-based word position) or `{{s:a:w}}` (cross-verse ref). Never display treebank Quran spellings verbatim; substitute from Bayaan's own mushaf word store.

---

## 3. `assets/data/gharib-v1.db` (647,168 bytes)

Classical Arabic rare-word explanations (Gharib al-Quran), `meta.format = '1'`, `meta.kind = 'gharib'`.

### Schema
```sql
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);

CREATE TABLE sources (
  id INTEGER PRIMARY KEY,
  ord INTEGER NOT NULL,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  author_ar TEXT NOT NULL,
  author_en TEXT NOT NULL,
  via_ar TEXT NOT NULL,
  via_en TEXT NOT NULL,
  url TEXT NOT NULL,
  version TEXT NOT NULL
);

CREATE TABLE texts (id INTEGER PRIMARY KEY, text TEXT NOT NULL);

CREATE TABLE gharib (
  verse_key TEXT NOT NULL,
  source_id INTEGER NOT NULL,
  ord INTEGER NOT NULL,
  word_from INTEGER,
  word_to INTEGER,
  tier INTEGER NOT NULL,
  candidate TEXT NOT NULL,
  headword_id INTEGER NOT NULL,
  gloss_id INTEGER NOT NULL,
  note_id INTEGER NOT NULL,
  part TEXT NOT NULL,
  page TEXT NOT NULL,
  PRIMARY KEY (verse_key, source_id, ord)
) WITHOUT ROWID;
```

### Row Counts & Semantics
- `gharib`: 2,746 rows (2,694 word-aligned, 52 verse-level) | `sources`: 1 (`id=327`, Ibn al-Ha'im's *al-Tibyan fi Tafsir Gharib al-Qur'an*) | `texts`: 5,439 rows | `meta`: 10 rows.
- `word_from` / `word_to` are `NULL` for verse-level entries (not attached to a specific word; display `headword` only for verse-level entries).
- `headword_id`, `gloss_id`, `note_id` join against `texts(id)` (`0` == `""`).

---

## 4. `assets/data/rasm-v1.db` (479,232 bytes)

Orthographic comparison between standard Imla'i spelling (Tanzil Simple v1.1) and Uthmani Mushaf Rasm, `meta.format = '1'`, `meta.kind = 'rasm'`.

### Schema
```sql
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);

CREATE TABLE sources (
  id INTEGER PRIMARY KEY,
  ord INTEGER NOT NULL,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  author_ar TEXT NOT NULL,
  author_en TEXT NOT NULL,
  via_ar TEXT NOT NULL,
  via_en TEXT NOT NULL,
  url TEXT NOT NULL,
  version TEXT NOT NULL
);

CREATE TABLE rasm (
  verse_key TEXT NOT NULL,
  word_from INTEGER NOT NULL,
  word_to INTEGER NOT NULL,
  imlaei TEXT NOT NULL,
  notes TEXT NOT NULL,
  reviewed INTEGER NOT NULL,
  PRIMARY KEY (verse_key, word_from)
) WITHOUT ROWID;
```

### Row Counts & `notes` JSON Encoding
- `rasm`: 6,913 rows (6,900 shown) | `sources`: 1 (Tanzil v1.1) | `meta`: 15 rows.
- `rasm.notes` JSON array: `[[kind_code, standard, mushaf, mark_from, mark_to, basis_code], ...]`
  - `kind_code`: `"h"` (hadhf), `"z"` (ziyada), `"b"` (badal), `"m"` (hamz), `"w"` (wasl), `"f"` (fasl)
  - `mark_from`, `mark_to`: UTF-16 code-unit offsets `[from, to)` into `imlaei`, or `-1` when no highlight applies
  - `basis_code`: `"s"` (sign), `"r"` (rule), `"v"` (reviewed), `"u"` (unconfirmed — **hidden from UI**)

---

## 5. `assets/data/matching-ayah.db` (126,976 bytes)

Precomputed similar-verse pairs.

### Schema
```sql
CREATE TABLE similar_ayahs (
  verse_key TEXT,
  matched_ayah_key TEXT,
  matched_words_count INTEGER,
  coverage INTEGER,
  score INTEGER,
  match_words_range TEXT
);
```
- `similar_ayahs`: 3,552 rows.
- `match_words_range`: JSON array of inclusive `[from, to]` 1-based word ranges (e.g. `"[[5,8]]"`).

---

## 6. `assets/data/mutashabihat.db` (294,912 bytes)

Recurring Quranic phrase clusters (Mutashabihat).

### Schema
```sql
CREATE TABLE phrases (
  id INTEGER PRIMARY KEY,
  source_verse TEXT NOT NULL,
  source_from INTEGER NOT NULL,
  source_to INTEGER NOT NULL,
  surahs INTEGER NOT NULL,
  ayahs INTEGER NOT NULL,
  count INTEGER NOT NULL
);

CREATE TABLE phrase_matches (
  phrase_id INTEGER NOT NULL,
  verse_key TEXT NOT NULL,
  word_from INTEGER NOT NULL,
  word_to INTEGER NOT NULL,
  FOREIGN KEY (phrase_id) REFERENCES phrases(id)
);

CREATE TABLE phrase_verses (
  verse_key TEXT NOT NULL,
  phrase_id INTEGER NOT NULL
);

CREATE INDEX idx_phrase_matches_phrase_id ON phrase_matches(phrase_id);
CREATE INDEX idx_phrase_verses_verse_key ON phrase_verses(verse_key);
CREATE INDEX idx_phrase_verses_phrase_id ON phrase_verses(phrase_id);
```
- `phrases`: 814 rows | `phrase_matches`: 3,558 rows | `phrase_verses`: 3,555 rows.

---

## 7. `assets/data/ayah-themes.db` (126,976 bytes)

Thematic verse ranges for study & navigation.

### Schema
```sql
CREATE TABLE themes (
  theme TEXT,
  surah_number INTEGER,
  ayah_from INTEGER,
  ayah_to INTEGER,
  keywords TEXT,
  total_ayahs INTEGER
);
```
- `themes`: 1,049 rows.

---

## 8. `data/wbw/wbw-en.db` (8,531,968 bytes)

English word-by-word translation, transliteration, Uthmani/IndoPak text, and word audio paths.

### Schema
```sql
CREATE TABLE words (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  verse_key TEXT NOT NULL,
  position INTEGER NOT NULL,
  text_uthmani TEXT,
  text_indopak TEXT,
  translation TEXT NOT NULL,
  transliteration TEXT,
  audio_url TEXT
);

CREATE INDEX idx_words_verse ON words (verse_key, position);
```
- `words`: 77,429 rows (`audio_url` e.g. `"wbw/001_001_001.mp3"`).

---

## 9. `assets/data/timestamps.db` (42,057,728 bytes — in `../Bayaan/assets/data/`)

Ayah-level recitation timing index for verse-synced Mushaf playback.

### Schema
```sql
CREATE TABLE timestamp_meta (
  rewayat_id TEXT PRIMARY KEY,
  slug TEXT NOT NULL,
  source TEXT NOT NULL DEFAULT 'qurancom',
  audio_source TEXT NOT NULL DEFAULT 'quranicaudio',
  version INTEGER NOT NULL DEFAULT 1,
  total_ayahs INTEGER NOT NULL,
  has_word_segments INTEGER NOT NULL DEFAULT 0,
  audio_url_pattern TEXT,
  url_padding TEXT NOT NULL DEFAULT 'padded'
);

CREATE TABLE ayah_timestamps (
  rewayat_id TEXT NOT NULL,
  surah_number INTEGER NOT NULL,
  ayah_number INTEGER NOT NULL,
  timestamp_from INTEGER NOT NULL,
  timestamp_to INTEGER NOT NULL,
  duration_ms INTEGER NOT NULL,
  PRIMARY KEY (rewayat_id, surah_number, ayah_number)
);

CREATE INDEX idx_timestamps_surah ON ayah_timestamps(rewayat_id, surah_number);
```
- `timestamp_meta`: 43 reciter-rewayat streams | `ayah_timestamps`: 268,096 rows (millisecond timestamps).

---

## 10. Mushaf Layout, Words & Readings Databases (`data/mushaf/`)

### 10.1 Page Layout Databases (`pages` + `info`)
Identical schema shared by:
- `data/mushaf/digitalkhatt/digital-khatt-15-lines.db` — 604 pages, 15 lines, 9,046 rows (`Digital Khatt (QPC v2 1421H layout`)
- `data/mushaf/qcf/qpc-mushaf-layout.db` — 604 pages, 15 lines, 9,046 rows (`QCF V2 ( 1421H print )`)
- `data/mushaf/legacy/mushaf_layout.db` — 604 pages, 15 lines, 9,046 rows
- `data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db` — **610 pages**, 15 lines, 9,131 rows (`Indopak 15 lines(Qudratullah) `)

```sql
CREATE TABLE pages (
  page_number INTEGER,
  line_number INTEGER,
  line_type TEXT,
  is_centered INTEGER,
  first_word_id INTEGER,
  last_word_id INTEGER,
  surah_number INTEGER
);

CREATE TABLE info (
  name TEXT,
  number_of_pages INTEGER,
  lines_per_page INTEGER,
  font_name TEXT
);
```
- `line_type` distinct values: `'ayah'`, `'basmallah'`, `'surah_name'`.
- Note: For `'surah_name'` and `'basmallah'` rows, `first_word_id` / `last_word_id` may be stored as empty string `''` or `NULL` in SQLite (handle gracefully in `bayaan-mushaf`!).
- **Madani 1441H layout**: Derived from `data/mushaf/qcf/qcf-pages.json` (`format: 2`, 604 pages) rendered with the Digital Khatt V2 font on 1441H print line breaks.

### 10.2 Word Databases (`words` — 83,668 rows each)
Identical schema across all 11 word databases:
- `data/mushaf/digitalkhatt/digital-khatt-v2.db` (Hafs)
- `data/mushaf/digitalkhatt/dk_words_warsh.db`
- `data/mushaf/digitalkhatt/dk_words_qaloon.db`
- `data/mushaf/digitalkhatt/dk_words_doori.db`
- `data/mushaf/digitalkhatt/dk_words_soosi.db`
- `data/mushaf/digitalkhatt/dk_words_shouba.db`
- `data/mushaf/digitalkhatt/dk_words_qumbul.db`
- `data/mushaf/digitalkhatt/dk_words_bazzi.db`
- `data/mushaf/digitalkhatt/dk_words_indopak.db`
- `data/mushaf/qcf/qpc-quran-script.db` (QCF glyph codepoints; `id` has no `PRIMARY KEY` constraint in DDL)
- `data/mushaf/legacy/indopak/indopak-nastaleeq.db` (`id` has no `PRIMARY KEY` constraint in DDL)

```sql
CREATE TABLE words (
  id INTEGER PRIMARY KEY,
  location TEXT,
  surah INTEGER,
  ayah INTEGER,
  word INTEGER,
  text TEXT
);
```
- `location`: `"<surah>:<ayah>:<word>"` (e.g., `"1:1:1"`).

### 10.3 Cross-Rewayah Word Readings Index (`data/mushaf/digitalkhatt/dk_readings.db`, 1,556,480 bytes)
Format 1 index covering all 8 rewayat per Hafs content slot where any rewayah differs.

```sql
CREATE TABLE info (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;

CREATE TABLE slots (
  verse_key TEXT NOT NULL,
  position INTEGER NOT NULL,
  word_id INTEGER NOT NULL,
  data TEXT NOT NULL,
  PRIMARY KEY (verse_key, position)
) WITHOUT ROWID;
```
- `info`: 3 rows (`format='1'`, `rewayat='hafs,shubah,al-bazzi,qunbul,warsh,qalun,al-duri-abi-amr,al-susi'`, `inputs` JSON sha256 map).
- `slots`: 9,505 rows (slots absent from `slots` read identically across all 8 rewayat).
- `slots.data` JSON object (member index `0..7` follows `info.rewayat`):
  - `t: string[]` — stored span texts (`t[0]` is Hafs)
  - `g: [kind, text_idx, member_indices[]][]` — `'h'` (as Hafs), `'d'` (differs), `'o'` (not read)
  - `m?: { [member]: { x?: number, s?: number[], v?: number, w?: number } }` — own text index `x`, silah UTF-16 char indices `s`, verse-end override `v`, word-count override `w`
  - `span?: [first_word_id, last_word_id]` — two Hafs slots merged into one span
  - `u?: number[]` — `1:1` only: members that do not number al-Fatihah's basmala

### 10.4 Per-Rewayah JSON Overlays (`data/mushaf/digitalkhatt/<prefix>-*.json`)
Prefixes: `warsh`, `qaloon`, `doori`, `soosi`, `shouba`, `qumbul`, `bazzi`.
- `<prefix>-diff.json` (`__format: 2`): keyed by `"s:a"` -> `{ major?: [...], mukhtalif?: [...] }`
- `<prefix>-versemap.json` (`__format: 1`): maps Hafs verse coordinates to the rewayah's native verse numbering
- `<prefix>-basmala.json` (`__format: 1`): `bySurah` map of `{ dk, official }` basmala renderings

---

## 11. Static JSON & TypeScript Data Catalogs (`data/` & `i18n/`)

| File | Records / Structure | Maps to `bayaan-models` |
| --- | --- | --- |
| `data/surahData.json` | Array of **114** surahs (`id`, `name`, `revelation_place` `"Makkah"\|"Madinah"`, `revelation_order`, `bismillah_pre`, `name_arabic`, `verses_count`, `pages` `"start-end"`, `translated_name_english`) | `SurahMeta`, `RevelationPlace` |
| `data/adhkar.json` | Object with `categories` (**134** items), `adhkar` (**412** items), `meta`, `super_category_dhikr_ids`, `super_category_audio_overrides` | `AdhkarCategory`, `DhikrItem` |
| `data/reciters-fallback.json` | Array of **224** reciters (`id`, `name`, `date`, `image_url`, `rewayat[]` with `id`, `reciter_id`, `name`, `style`, `server`, `surah_total`, `surah_list`) | `Reciter`, `ReciterRewayah`, `RecitationStyle` |
| `data/availableTranslations.ts` | Array of **117** `RemoteTranslationEdition` entries (`identifier`, `language`, `name`, `englishName`, `format`, `type`, `direction`) | `TranslationEdition`, `TextDirection` |
| `data/availableTafaseer.ts` | Array of **20** `TafseerEdition` entries (`identifier`, `language`, `name`, `englishName`, `authorName`, `format`, `type`, `direction`) | `TafseerEdition`, `TextDirection` |
| `data/rewayat.ts` + `data/rewayat-slugs.json` | Canonical Qira'at registry + backend alias/style normalizer map | `RewayahId`, `RecitationStyle` |
| `i18n/languages.ts` + `i18n/locales/<lang>/*.json` | **20 languages** on `origin/feat/global-localization-engine` (`en, ar, id, ur, tr, fr, bn, ms, fa, es, de, ru, hi, sw, ha, uz, bs, nl, ml, ta`) × 9 namespaces (`collection, common, content, hifz, home, player, reader, settings, sheets`) | `LanguageCode`, `TextDirection`, `NumberingSystem` |
