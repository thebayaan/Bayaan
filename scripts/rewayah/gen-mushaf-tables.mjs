#!/usr/bin/env node
/**
 * Generates services/mushaf/mushafTables.generated.ts: the verse index (word
 * counts) and the page lines of the Mushaf (a code for each line). Both are
 * the same for every rewayah (this script checks that), so the app does not
 * read them from a database at load. Refresh the compact page source with:
 *   node scripts/rewayah/gen-mushaf-tables.mjs --snapshot snap-1.raw
 *
 *   node scripts/rewayah/gen-mushaf-tables.mjs           # rewrite the module
 *   node scripts/rewayah/gen-mushaf-tables.mjs --check   # exit 1 if it is stale
 *
 * Run it after a change of any of these DBs, then gen-manifest.mjs: the module
 * records the sha256 of each DB it was generated from, gen-manifest.mjs fails
 * when one of them changed (so every release build does, see package.json),
 * and the manifest keys the saved layouts on the sha256 of the module
 * without its header (the comment lines that name the DBs above).
 * services/mushaf/__tests__/rewayahDataManifest.test.ts runs the check.
 *
 * Needs Node >= 22.13 (node:sqlite). No other dependency.
 */
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {parseArgs} from 'node:util'; // @ai
import {lineCode, readSnapshot} from '../qf-mushaf.mjs'; // @ai

const REPO_ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
  '..',
);
const ASSET_DIR = path.join(REPO_ROOT, 'data/mushaf/digitalkhatt');
const OUT_FILE = 'services/mushaf/mushafTables.generated.ts';
const LAYOUT_SOURCE = 'qf-mushaf-1.txt'; // @ai
const WORDS_DBS = [
  'digital-khatt-v2.db',
  'dk_words_shouba.db',
  'dk_words_bazzi.db',
  'dk_words_qumbul.db',
  'dk_words_warsh.db',
  'dk_words_qaloon.db',
  'dk_words_doori.db',
  'dk_words_soosi.db',
  'dk_words_indopak.db', // @ai: the IndoPak text of renderer dk_indopak
];
// One character for each page line (mushafTables.ts decodes it): an ayah line
// of n words is letter n of the alphabet, upper case, or lower case when the
// line is centred.
const SURAH_NAME = '#';
const BASMALA = '*';

function fail(message) {
  console.error(`[gen-mushaf-tables] ${message}`);
  process.exit(1);
}

function readRows(file, sql) {
  const db = new DatabaseSync(path.join(ASSET_DIR, file), {readOnly: true});
  try {
    return db.prepare(sql).all();
  } finally {
    db.close();
  }
}

/** Word counts in verse order, and verses per surah. Checks the contract. */
function readVerseCounts(file) {
  const rows = readRows(
    file,
    'SELECT surah, ayah, MIN(id) AS first, MAX(id) AS last, COUNT(*) AS n FROM words GROUP BY surah, ayah ORDER BY first',
  );
  const wordCounts = [];
  const surahVerses = [];
  let expectedFirst = 1;
  for (const row of rows) {
    if (row.first !== expectedFirst || row.last - row.first + 1 !== row.n) {
      fail(`${file}: ${row.surah}:${row.ayah} is not one id range in order`);
    }
    if (row.ayah === 1) {
      if (row.surah !== surahVerses.length + 1) {
        fail(`${file}: surah ${row.surah} is out of order`);
      }
      surahVerses.push(0);
    }
    surahVerses[surahVerses.length - 1] += 1;
    if (row.ayah !== surahVerses[surahVerses.length - 1]) {
      fail(`${file}: ${row.surah}:${row.ayah} is out of order`);
    }
    wordCounts.push(row.n);
    expectedFirst = row.last + 1;
  }
  return {wordCounts, surahVerses};
}

// @ai-start
// Keep the checked-in projection small enough for offline CI and rewayah
// updates. Only an explicit snapshot refresh can change this source.
function readPageLines(snapshot, check) {
  const file = path.join(ASSET_DIR, LAYOUT_SOURCE);
  const source = snapshot
    ? readSnapshot(snapshot, 1)
        .map(page => page.l.map(lineCode).join(''))
        .join('\n')
    : readFileSync(file, 'utf8').trimEnd();
  const pages = source.split('\n');
  if (
    pages.length !== 604 ||
    pages.some(
      (page, i) => page.length !== (i < 2 ? 8 : 15) || /[^#*a-zA-Z]/.test(page),
    )
  )
    fail('Invalid Madani layout');
  let slots = 0;
  for (const code of source.toUpperCase()) {
    if (code >= 'A' && code <= 'Z') slots += code.charCodeAt(0) - 64;
  }
  if (slots !== 83668) fail('Invalid Madani slot count');
  if (snapshot) {
    if (check) {
      if (readFileSync(file, 'utf8') !== `${source}\n`)
        fail(`${LAYOUT_SOURCE} is stale`);
    } else {
      writeFileSync(file, `${source}\n`);
    }
  }
  return pages;
}
// @ai-end

// Prettier's output for a number array: as many as fit in 80 columns.
function renderNumbers(name, values) {
  const lines = [`export const ${name}: readonly number[] = [`];
  let line = ' ';
  for (const value of values) {
    const next = `${line} ${value},`;
    if (next.length > 80) {
      lines.push(line);
      line = `  ${value},`;
    } else {
      line = next;
    }
  }
  lines.push(line, '];', '');
  return lines;
}

function sha256(file) {
  return createHash('sha256')
    .update(readFileSync(path.join(ASSET_DIR, file)))
    .digest('hex');
}

function render({wordCounts, surahVerses}, pages) {
  return [
    '// AUTO-GENERATED by scripts/rewayah/gen-mushaf-tables.mjs. Do not edit by hand.',
    '//',
    '// The verse index and the page lines of the Mushaf (the same for every',
    '// rewayah). services/mushaf/mushafTables.ts decodes them on first use.',
    '// Generated from these files (sha256); gen-manifest.mjs fails when one',
    '// of them changes:',
    ...[LAYOUT_SOURCE, ...WORDS_DBS].map(
      file => `//   ${sha256(file)} ${file}`,
    ), // @ai
    '',
    ...renderNumbers('SURAH_VERSE_COUNTS', surahVerses),
    ...renderNumbers('VERSE_WORD_COUNTS', wordCounts),
    `// One string for each page, one character for each line: ${SURAH_NAME} a surah`,
    `// name, ${BASMALA} a basmala, letter n an ayah line of n words (lower case: centred).`,
    'export const PAGE_LINES: readonly string[] = [',
    ...pages.map(codes => `  '${codes}',`),
    '];',
    '',
  ].join('\n');
}

function main() {
  // @ai-start
  const {
    values: {snapshot, check},
  } = parseArgs({
    options: {snapshot: {type: 'string'}, check: {type: 'boolean'}},
  });
  // @ai-end

  const verses = readVerseCounts(WORDS_DBS[0]);
  const reference = JSON.stringify(verses);
  for (const file of WORDS_DBS.slice(1)) {
    if (JSON.stringify(readVerseCounts(file)) !== reference) {
      fail(`${file}: its verse index differs from ${WORDS_DBS[0]}`);
    }
  }

  const wordTotal = verses.wordCounts.reduce((sum, n) => sum + n, 0);
  // @ai-start
  if (
    wordTotal !== 83668 ||
    verses.surahVerses.length !== 114 ||
    verses.wordCounts.length !== 6236
  )
    fail('unexpected Hafs verse index');
  const pages = readPageLines(snapshot, check);
  // @ai-end
  const rendered = render(verses, pages);
  const outPath = path.join(REPO_ROOT, OUT_FILE);
  const existing = existsSync(outPath) ? readFileSync(outPath, 'utf8') : null;
  if (check) {
    // @ai
    if (existing !== rendered) {
      fail(
        `${OUT_FILE} is stale. Run: node scripts/rewayah/gen-mushaf-tables.mjs`,
      );
    }
    console.log(`[gen-mushaf-tables] ${OUT_FILE} is up to date`);
    return;
  }
  if (existing === rendered) {
    console.log(`[gen-mushaf-tables] ${OUT_FILE} already up to date`);
    return;
  }
  writeFileSync(outPath, rendered);
  console.log(`[gen-mushaf-tables] wrote ${OUT_FILE}`);
}

main();
