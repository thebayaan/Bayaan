#!/usr/bin/env node
// @ai-generated
/**
 * Builds data/mushaf/digitalkhatt/dk_words_indopak.db: DigitalKhatt's IndoPak
 * text (sources/quran_text_indopak_15.json, MIT, see sources/SOURCES.md) in
 * the words schema of the Hafs words DB (digital-khatt-v2.db). Renderer
 * dk_indopak draws it on IndoPak's own 610 pages (PAGE_LINES_INDOPAK, made
 * from the same layout DB this build checks the text against): the same word
 * ids and verse keys as Hafs; only `words.text` differs.
 *
 *   node scripts/indopak/build-indopak-words.mjs           # write the DB
 *   node scripts/indopak/build-indopak-words.mjs --check   # exit 1 if stale
 *
 * The text's lines are DigitalKhatt's own 610-page IndoPak layout. Its tokens
 * (the space-separated words of its ayah lines, verse-end marks included)
 * fill the 83,668 Hafs word slots one to one, in order. One slot takes two
 * tokens: Hafs 72:16:1 is one word where the IndoPak text writes two. The
 * build fails unless all of these hold:
 *  - every token fills a slot, and every slot gets one (two for 72:16:1);
 *  - each verse ends on a slot that is a verse-end mark (U+06DD) and holds
 *    no other;
 *  - the text holds exactly one bidi control character, U+202E before the
 *    number of verse 6 inside 1:7:4, which is dropped (the app draws a line
 *    as one right-to-left run); none is left;
 *  - every code point is in the cmap of data/mushaf/indopak/
 *    DigitalKhattIndoPak.otf, so no glyph is missing;
 *  - the text's lines hold the word ranges, and are of the kinds, of
 *    data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db on all 9,131
 *    lines, and no line ends inside a slot;
 *  - every basmala line is DigitalKhatt's IndoPak basmala, which is the text
 *    of verse 1:1 (the app draws the basmala lines from those slots).
 * The text is copied as it is: no Unicode normalisation, no other change.
 *
 * SQLite writes other bytes for the same rows in another version (the file
 * header records the version that wrote it), so a DB whose content (schema,
 * page size, every row) equals the committed one is left as it is, and
 * --check compares content and says whether the bytes are the same too.
 * After a change of the DB, run node scripts/rewayah/gen-mushaf-tables.mjs
 * and then node scripts/rewayah/gen-manifest.mjs.
 *
 * Needs Node >= 22.13 (node:sqlite). No other dependency.
 */
import {createHash} from 'node:crypto';
import {
  copyFileSync,
  existsSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
} from 'node:fs';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(HERE, '..', '..');
const TEXT_FILE = path.join(HERE, 'sources', 'quran_text_indopak_15.json');
const HAFS_DB = 'data/mushaf/digitalkhatt/digital-khatt-v2.db';
const FONT_FILE = 'data/mushaf/indopak/DigitalKhattIndoPak.otf';
const LEGACY_LAYOUT_DB =
  'data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db';
const OUT_FILE = 'data/mushaf/digitalkhatt/dk_words_indopak.db';

const WORDS_SCHEMA =
  'CREATE TABLE words (id INTEGER PRIMARY KEY, location TEXT, surah INTEGER, ayah INTEGER, word INTEGER, text TEXT)';
const PAGE_SIZE = 4096;

// How DigitalKhatt's QuranTextService tells the kinds of lines apart: a surah
// name line starts with the word sura, a basmala line is this string (the
// first line of 1:1 on page 1 is an ayah line).
const SURAH_WORD = '\u0633\u064f\u0648\u0631\u064e\u0629\u064f';
// Written with escapes: the text puts shadda before fatha (U+0651 U+064E),
// the order an editor that normalises would change.
const BASMALA =
  '\u0628\u0650\u0633\u0652\u0645\u0650 \u0627\u0644\u0644\u0651\u0670\u0647\u0650 ' +
  '\u0627\u0644\u0631\u0651\u064e\u062d\u0652\u0645\u0670\u0646\u0650 ' +
  '\u0627\u0644\u0631\u0651\u064e\u062d\u0650\u064a\u0652\u0645\u0650 \u06dd';
const VERSE_END = '\u06dd';
// Slots that take more than one token, by Hafs location.
const MULTI_TOKEN_SLOTS = new Map([['72:16:1', 2]]);
const RLO = '\u202e';
const BIDI_CONTROLS = /[\u202a-\u202e\u2066-\u2069]/;

const EXPECTED = {pages: 610, lines: 9131, slots: 83668, tokens: 83669};

function fail(message) {
  console.error(`[build-indopak-words] ${message}`);
  process.exit(1);
}

function repoPath(file) {
  return path.join(REPO_ROOT, file);
}

function readAll(file, sql) {
  const db = new DatabaseSync(file, {readOnly: true});
  try {
    return db.prepare(sql).all();
  } finally {
    db.close();
  }
}

/** The code points the font maps to a glyph (cmap formats 4 and 12). */
function cmapCodePoints(fontFile) {
  const buf = readFileSync(fontFile);
  const numTables = buf.readUInt16BE(4);
  let cmap = -1;
  for (let i = 0; i < numTables; i++) {
    const record = 12 + 16 * i;
    if (buf.toString('latin1', record, record + 4) === 'cmap') {
      cmap = buf.readUInt32BE(record + 8);
    }
  }
  if (cmap < 0) fail(`${FONT_FILE} has no cmap`);
  const mapped = new Set();
  const subtables = buf.readUInt16BE(cmap + 2);
  for (let i = 0; i < subtables; i++) {
    const platform = buf.readUInt16BE(cmap + 4 + 8 * i);
    const encoding = buf.readUInt16BE(cmap + 6 + 8 * i);
    const unicode =
      platform === 0 || (platform === 3 && [1, 10].includes(encoding));
    if (!unicode) continue;
    const at = cmap + buf.readUInt32BE(cmap + 8 + 8 * i);
    const format = buf.readUInt16BE(at);
    if (format === 4) {
      const segments = buf.readUInt16BE(at + 6) / 2;
      const ends = at + 14;
      const starts = ends + 2 * segments + 2;
      const deltas = starts + 2 * segments;
      const rangeOffsets = deltas + 2 * segments;
      for (let s = 0; s < segments; s++) {
        const end = buf.readUInt16BE(ends + 2 * s);
        const start = buf.readUInt16BE(starts + 2 * s);
        const delta = buf.readUInt16BE(deltas + 2 * s);
        const rangeOffsetAt = rangeOffsets + 2 * s;
        const rangeOffset = buf.readUInt16BE(rangeOffsetAt);
        for (let c = start; c <= end && c !== 0xffff; c++) {
          let glyph;
          if (rangeOffset === 0) {
            glyph = (c + delta) % 0x10000;
          } else {
            glyph = buf.readUInt16BE(
              rangeOffsetAt + rangeOffset + 2 * (c - start),
            );
            if (glyph !== 0) glyph = (glyph + delta) % 0x10000;
          }
          if (glyph !== 0) mapped.add(c);
        }
      }
    } else if (format === 12) {
      const groups = buf.readUInt32BE(at + 12);
      for (let g = 0; g < groups; g++) {
        const group = at + 16 + 12 * g;
        const start = buf.readUInt32BE(group);
        const end = buf.readUInt32BE(group + 4);
        const glyph = buf.readUInt32BE(group + 8);
        for (let c = start; c <= end; c++) {
          if (glyph + (c - start) !== 0) mapped.add(c);
        }
      }
    }
  }
  if (mapped.size === 0) fail(`${FONT_FILE}: no Unicode cmap subtable read`);
  return mapped;
}

/** The vendored text: pages of line strings, U+202E dropped. */
function readText() {
  const pages = JSON.parse(readFileSync(TEXT_FILE, 'utf8'));
  const isPage = page =>
    Array.isArray(page) && page.every(line => typeof line === 'string');
  if (!Array.isArray(pages) || !pages.every(isPage)) {
    fail(`${TEXT_FILE} is not an array of pages of lines`);
  }
  const lineCount = pages.reduce((n, page) => n + page.length, 0);
  if (pages.length !== EXPECTED.pages || lineCount !== EXPECTED.lines) {
    fail(
      `${pages.length} pages and ${lineCount} lines, not ${EXPECTED.pages} and ${EXPECTED.lines}`,
    );
  }
  let overrides = 0;
  const cleaned = pages.map(page =>
    page.map(line => {
      overrides += line.split(RLO).length - 1;
      const text = line.split(RLO).join('');
      if (BIDI_CONTROLS.test(text)) fail(`a bidi control is left in: ${text}`);
      return text;
    }),
  );
  if (overrides !== 1) fail(`${overrides} U+202E in the text, not 1`);
  return cleaned;
}

/** Every line with its kind and, for an ayah line, its tokens. */
function readLines(pages) {
  const lines = [];
  pages.forEach((page, p) => {
    page.forEach((text, l) => {
      const at = {page: p + 1, line: l + 1};
      if (text.startsWith(`${SURAH_WORD} `)) {
        lines.push({...at, kind: 'surah_name', text, tokens: []});
      } else if (text === BASMALA && !(at.page === 1 && at.line === 2)) {
        lines.push({...at, kind: 'basmallah', text, tokens: []});
      } else {
        const tokens = text.split(' ');
        if (tokens.some(token => token === '')) {
          fail(`page ${at.page} line ${at.line}: an empty token`);
        }
        lines.push({...at, kind: 'ayah', text, tokens});
      }
    });
  });
  return lines;
}

/** The Hafs slots in id order: id, location, surah, ayah, word. */
function readHafsSlots() {
  const hafs = repoPath(HAFS_DB);
  const schema = readAll(
    hafs,
    "SELECT sql FROM sqlite_master WHERE name = 'words'",
  );
  if (schema.length !== 1 || schema[0].sql !== WORDS_SCHEMA) {
    fail(`${HAFS_DB}: the words schema is not ${WORDS_SCHEMA}`);
  }
  const slots = readAll(
    hafs,
    'SELECT id, location, surah, ayah, word FROM words ORDER BY id',
  );
  slots.forEach((slot, i) => {
    if (slot.id !== i + 1) fail(`${HAFS_DB}: ids are not 1..n`);
  });
  if (slots.length !== EXPECTED.slots) {
    fail(`${HAFS_DB}: ${slots.length} slots, not ${EXPECTED.slots}`);
  }
  return slots;
}

/** Fills the slots with the tokens, in order. */
function fillSlots(lines, slots) {
  const tokens = [];
  for (const line of lines) {
    for (const token of line.tokens) tokens.push({token, line});
  }
  if (tokens.length !== EXPECTED.tokens) {
    fail(`${tokens.length} tokens, not ${EXPECTED.tokens}`);
  }
  const texts = [];
  let next = 0;
  for (const slot of slots) {
    const take = MULTI_TOKEN_SLOTS.get(slot.location) ?? 1;
    const taken = tokens.slice(next, next + take);
    if (taken.length !== take)
      fail(`the tokens end before slot ${slot.location}`);
    for (const t of taken) t.slotId = slot.id;
    texts.push(taken.map(t => t.token).join(' '));
    next += take;
  }
  if (next !== tokens.length) {
    fail(`${tokens.length - next} tokens are left after the last slot`);
  }
  // Each verse ends on its verse-end mark, and holds no other.
  for (let i = 0; i < slots.length; i++) {
    const last =
      i + 1 === slots.length ||
      slots[i + 1].surah !== slots[i].surah ||
      slots[i + 1].ayah !== slots[i].ayah;
    const isMark = texts[i].startsWith(VERSE_END) && !texts[i].includes(' ');
    if (last !== isMark || (!last && texts[i].includes(VERSE_END))) {
      fail(`slot ${slots[i].location} (${texts[i]}) breaks the verse ends`);
    }
  }
  return {texts, tokens};
}

/** The text's lines against the legacy IndoPak layout DB, line by line. */
function checkLines(lines) {
  const legacy = readAll(
    repoPath(LEGACY_LAYOUT_DB),
    'SELECT page_number, line_number, line_type, first_word_id, last_word_id FROM pages ORDER BY page_number, line_number',
  );
  if (legacy.length !== lines.length) {
    fail(
      `${LEGACY_LAYOUT_DB} has ${legacy.length} lines, the text ${lines.length}`,
    );
  }
  let previousLast = 0;
  lines.forEach((line, i) => {
    const row = legacy[i];
    const first = line.kind === 'ayah' ? line.firstSlot : '';
    const last = line.kind === 'ayah' ? line.lastSlot : '';
    if (
      row.page_number !== line.page ||
      row.line_number !== line.line ||
      row.line_type !== line.kind ||
      row.first_word_id !== first ||
      row.last_word_id !== last
    ) {
      fail(
        `page ${line.page} line ${line.line}: ${line.kind} ${first}..${last}, the legacy layout has ${row.line_type} ${row.first_word_id}..${row.last_word_id}`,
      );
    }
    if (line.kind === 'ayah') {
      if (line.firstSlot === previousLast) {
        fail(
          `page ${line.page} line ${line.line} begins inside slot ${line.firstSlot}`,
        );
      }
      previousLast = line.lastSlot;
    }
  });
}

/** Content of a words DB: its schema, page size and rows. */
function contentOf(file) {
  const db = new DatabaseSync(file, {readOnly: true});
  try {
    return JSON.stringify({
      schema: db.prepare('SELECT type, name, sql FROM sqlite_master').all(),
      pageSize: db.prepare('PRAGMA page_size').get().page_size,
      rows: db
        .prepare(
          'SELECT id, location, surah, ayah, word, text FROM words ORDER BY id',
        )
        .all()
        .map(r => [r.id, r.location, r.surah, r.ayah, r.word, r.text]),
    });
  } finally {
    db.close();
  }
}

function writeDb(file, slots, texts) {
  const db = new DatabaseSync(file);
  try {
    db.exec(`PRAGMA page_size = ${PAGE_SIZE}`);
    db.exec(WORDS_SCHEMA);
    const insert = db.prepare(
      'INSERT INTO words (id, location, surah, ayah, word, text) VALUES (?, ?, ?, ?, ?, ?)',
    );
    db.exec('BEGIN');
    slots.forEach((slot, i) => {
      insert.run(
        slot.id,
        slot.location,
        slot.surah,
        slot.ayah,
        slot.word,
        texts[i],
      );
    });
    db.exec('COMMIT');
    db.exec('VACUUM');
  } finally {
    db.close();
  }
}

function sha256(file) {
  return createHash('sha256').update(readFileSync(file)).digest('hex');
}

function main() {
  const args = process.argv.slice(2);
  const unknown = args.filter(a => a !== '--check');
  if (unknown.length > 0) fail(`unknown argument(s): ${unknown.join(' ')}`);
  const check = args.includes('--check');

  const lines = readLines(readText());
  const slots = readHafsSlots();
  const {texts, tokens} = fillSlots(lines, slots);
  for (const line of lines) {
    const own = tokens.filter(t => t.line === line);
    if (own.length > 0) {
      line.firstSlot = own[0].slotId;
      line.lastSlot = own[own.length - 1].slotId;
    }
  }
  checkLines(lines);

  // The basmala lines are the text of verse 1:1.
  const fatihaFirst = slots.filter(s => s.surah === 1 && s.ayah === 1);
  const verse11 = fatihaFirst.map(s => texts[s.id - 1]).join(' ');
  if (verse11 !== BASMALA) fail(`verse 1:1 is not the basmala: ${verse11}`);
  const basmalaLines = lines.filter(line => line.kind === 'basmallah');
  if (basmalaLines.length !== 112) {
    fail(`${basmalaLines.length} basmala lines, not 112`);
  }

  const mapped = cmapCodePoints(repoPath(FONT_FILE));
  const used = new Set();
  for (const text of texts) for (const c of text) used.add(c.codePointAt(0));
  const missing = [...used].filter(c => !mapped.has(c));
  if (missing.length > 0) {
    fail(
      `code points the font does not map: ${missing.map(c => `U+${c.toString(16).toUpperCase().padStart(4, '0')}`).join(' ')}`,
    );
  }

  const dir = mkdtempSync(path.join(tmpdir(), 'indopak-words-'));
  try {
    const built = path.join(dir, 'dk_words_indopak.db');
    writeDb(built, slots, texts);
    const out = repoPath(OUT_FILE);
    const sameContent = existsSync(out) && contentOf(out) === contentOf(built);
    const sameBytes = sameContent && sha256(out) === sha256(built);
    const summary = `${slots.length} slots from ${tokens.length} tokens, ${used.size} code points, all in the font`;
    if (check) {
      if (!sameContent) {
        fail(
          `${OUT_FILE} is stale. Run: node scripts/indopak/build-indopak-words.mjs`,
        );
      }
      console.log(
        `[build-indopak-words] ${OUT_FILE} is up to date (${summary}; ${
          sameBytes
            ? 'the bytes are the same too'
            : 'same content; another SQLite version writes other bytes'
        })`,
      );
      return;
    }
    if (sameContent) {
      console.log(
        `[build-indopak-words] ${OUT_FILE} already up to date (${summary})`,
      );
      return;
    }
    // Copied beside the DB, then renamed over it: the temporary folder can be
    // on another filesystem than the repo (a tmpfs /tmp, another drive),
    // where a rename out of it fails (EXDEV), and a rename within one folder
    // replaces the DB whole or not at all.
    const next = `${out}.tmp-${process.pid}`;
    try {
      copyFileSync(built, next);
      renameSync(next, out);
    } finally {
      rmSync(next, {force: true});
    }
    console.log(`[build-indopak-words] wrote ${OUT_FILE} (${summary})`);
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
}

main();
