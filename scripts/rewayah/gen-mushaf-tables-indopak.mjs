#!/usr/bin/env node
// @ai-generated
/**
 * Generates services/mushaf/mushafTablesIndoPak.generated.ts: IndoPak's own
 * 610 pages of 15 lines, for renderer dk_indopak with Hafs, and the widths
 * of their short lines. The pages are in the line code of PAGE_LINES in
 * mushafTables.generated.ts, whose verse index they share: one string for
 * each page, one character for each line.
 *
 *   node scripts/rewayah/gen-mushaf-tables-indopak.mjs           # rewrite the module
 *   node scripts/rewayah/gen-mushaf-tables-indopak.mjs --check   # exit 1 if it is stale
 *
 * The sources:
 *  - data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db, the pages,
 *    their lines and the word ids of each line;
 *    scripts/indopak/build-indopak-words.mjs checks that DigitalKhatt's
 *    IndoPak text breaks its lines at the same words, on every line;
 *  - scripts/indopak/sources/indopak_15_line_widths.json, the widths
 *    digitalkhatt.org gives the short lines, which
 *    scripts/indopak/vendor-indopak-text.mjs writes (see SOURCES.md there);
 *  - scripts/indopak/sources/indopak_15_line_widths_measured.json, the
 *    widths of the same lines measured on reference renderings of the 610
 *    pages (see SOURCES.md there), which the app draws in their place;
 *  - the verse index in the data of mushafTables.generated.ts, so run this
 *    script after gen-mushaf-tables.mjs, then gen-manifest.mjs.
 * The module records the sha256 of the DB, of both widths files and of the
 * data of mushafTables.generated.ts. gen-manifest.mjs fails when one of them changed
 * (so every release build does, see package.json), and records the sha256 of
 * the module without its header (the comment lines that name those files) as
 * MUSHAF_TABLES_INDOPAK_SHA256. services/mushaf/__tests__/ holds the checks:
 * mushafTablesIndoPak.test.ts runs --check, and rewayahDataManifest.test.ts
 * the manifest's check.
 *
 * It fails unless every one of these holds, each a fact the app relies on:
 *  - 610 pages of 9,131 lines: 114 surah name lines, 8,905 ayah lines and
 *    112 basmala lines;
 *  - 8 lines on pages 1 and 2, 10 on page 610 and 15 on every other page,
 *    numbered from 1 without a gap;
 *  - the ayah lines hold the word ids one after the other, from 1 to the word
 *    total of the verse index, and none more than 26 (the line code's limit);
 *  - every page begins on the first word of a verse and ends on the last
 *    word of one, so no verse is on two pages;
 *  - no page ends on a surah name or basmala line;
 *  - one surah name line for each surah, in order, and a basmala line right
 *    after the surah name line of every surah but al-Fatiha and at-Tawbah,
 *    and nowhere else;
 *  - every width is on an ayah line, but for the basmala of page 2;
 *  - outside pages 1 and 2, the ayah lines the DB centres are the lines with
 *    a vendored width, but for 467:2 (centred, with no width) and 498:7 (a
 *    width, not centred);
 *  - the measured widths name every one of those lines, 467:2 with a width
 *    and 498:7 with none (null): the reference pages centre 467:2 and draw
 *    498:7 as a full line. So after pages 1 and 2 the lines with a width are
 *    the lines the DB centres.
 *
 * Pages 1 and 2 have no entry in the widths: they take the widths the source
 * gives them by a rule (qurantext.service.ts:173-184), line 2 at 0.7 x 0.8,
 * written 0.56, and lines 3 to 8 at 0.7. After them every width is the
 * measured one. A line is centred where the DB centres it and it has a
 * width.
 *
 * Needs Node >= 22.13 (node:sqlite). No other dependency.
 */
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

const REPO_ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
  '..',
);
const SOURCE_DB = 'data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db';
const WIDTHS_FILE = 'scripts/indopak/sources/indopak_15_line_widths.json';
const MEASURED_FILE =
  'scripts/indopak/sources/indopak_15_line_widths_measured.json';
const TABLES_FILE = 'services/mushaf/mushafTables.generated.ts';
const OUT_FILE = 'services/mushaf/mushafTablesIndoPak.generated.ts';

// What the DB holds: 610 pages, 8 lines on the first two, 10 on the last and
// 15 on every other.
const TOTAL_PAGES = 610;
const TOTAL_LINES = 9131;
const LINES_OF_TYPE = {surah_name: 114, ayah: 8905, basmallah: 112};
const linesOfPage = page => {
  if (page <= 2) return 8;
  return page === TOTAL_PAGES ? 10 : 15;
};

// The line codes of mushafTables.generated.ts (gen-mushaf-tables.mjs).
const SURAH_NAME = '#';
const BASMALA = '*';
const MAX_LINE_WORDS = 26;
// The surahs that open without a basmala line: al-Fatiha, whose basmala is
// its first verse, and at-Tawbah.
const NO_BASMALA = new Set([1, 9]);

// The source's widths for pages 1 and 2 (qurantext.service.ts:173-184): line
// 2 at RATIO * 0.8 (0.5599999999999999 in JS), lines 3 to 8 at RATIO.
const FIRST_PAGES = [1, 2];
const FIRST_PAGES_RATIO = 0.7;
const FIRST_PAGES_LINE_2 = 0.8;
const FIRST_PAGES_LAST_LINE = 8;
// The one width on a line that is not an ayah line: the basmala of page 2,
// which the source justifies as text, as it does 1:2 (page_view.ts:129).
const BASMALA_WITH_WIDTH = '2:2';
// Outside pages 1 and 2, the lines where the DB's centring and the widths
// disagree: centred in the DB with no width, and a width but not centred.
const CENTRED_WITHOUT_WIDTH = ['467:2'];
const WIDTH_NOT_CENTRED = ['498:7'];

function fail(message) {
  console.error(`[gen-mushaf-tables-indopak] ${message}`);
  process.exit(1);
}

function sha256(data) {
  return createHash('sha256').update(data).digest('hex');
}

// The data of a generated tables module: the file without its header, the
// comment lines that name its sources (gen-manifest.mjs hashes the same).
function dataOf(source) {
  return source.replace(/^(?:\/\/.*\n)*/, '');
}

/** The word total, the surah count and the verse bounds of the tables. */
function readTables(source) {
  const numbers = name => {
    const body = new RegExp(
      `export const ${name}: readonly number\\[\\] = \\[([^\\]]*)\\]`,
    ).exec(source);
    if (!body) fail(`${TABLES_FILE}: ${name} not found`);
    return body[1]
      .split(',')
      .map(value => value.trim())
      .filter(Boolean)
      .map(Number);
  };
  const surahVerses = numbers('SURAH_VERSE_COUNTS');
  const wordCounts = numbers('VERSE_WORD_COUNTS');
  const verseFirsts = new Set();
  const verseLasts = new Set();
  let next = 1;
  for (const words of wordCounts) {
    verseFirsts.add(next);
    next += words;
    verseLasts.add(next - 1);
  }
  return {
    wordTotal: next - 1,
    surahTotal: surahVerses.length,
    verseFirsts,
    verseLasts,
  };
}

function readRows() {
  const db = new DatabaseSync(path.join(REPO_ROOT, SOURCE_DB), {
    readOnly: true,
  });
  try {
    return db
      .prepare('SELECT * FROM pages ORDER BY page_number, line_number')
      .all();
  } finally {
    db.close();
  }
}

// A value a line type does not have: '' in the layout DB.
const none = value => value === '' || value === null;

/**
 * The lines of each page of the DB, checked: an array of pages, each an
 * array of lines {type, words, centred} (words and centred: ayah lines).
 */
function readPages(rows, tables) {
  const pages = [];
  const typeCounts = {surah_name: 0, ayah: 0, basmallah: 0};
  let lastWord = 0;
  let surah = 0;
  let previous = null;
  for (const row of rows) {
    const where = `page ${row.page_number}, line ${row.line_number}`;
    if (row.page_number === pages.length + 1) pages.push([]);
    if (row.page_number !== pages.length) fail(`${where}: a page is missing`);
    const page = pages[pages.length - 1];
    if (row.line_number !== page.length + 1) {
      fail(`${where}: a line is missing`);
    }
    if (
      previous?.line_type === 'surah_name' &&
      row.line_type !== 'basmallah' &&
      !NO_BASMALA.has(previous.surah_number)
    ) {
      fail(`${where}: surah ${previous.surah_number} has no basmala line`);
    }
    if (row.line_type === 'surah_name') {
      surah += 1;
      if (row.surah_number !== surah) fail(`${where}: not surah ${surah}`);
      if (!none(row.first_word_id) || !none(row.last_word_id)) {
        fail(`${where}: a surah name line has word ids`);
      }
      if (row.is_centered !== 1) fail(`${where}: is not centred`);
      page.push({type: row.line_type});
    } else if (row.line_type === 'basmallah') {
      if (
        !none(row.first_word_id) ||
        !none(row.last_word_id) ||
        !none(row.surah_number)
      ) {
        fail(`${where}: a basmala line has a word id or a surah`);
      }
      if (row.is_centered !== 1) fail(`${where}: is not centred`);
      if (previous?.line_type !== 'surah_name' || NO_BASMALA.has(surah)) {
        fail(`${where}: a basmala line without its surah name line`);
      }
      page.push({type: row.line_type});
    } else if (row.line_type === 'ayah') {
      const words = row.last_word_id - row.first_word_id + 1;
      if (row.first_word_id !== lastWord + 1) {
        fail(`${where}: does not start at word ${lastWord + 1}`);
      }
      if (!(words >= 1 && words <= MAX_LINE_WORDS)) {
        fail(`${where}: has ${words} words`);
      }
      if (!none(row.surah_number)) fail(`${where}: an ayah line has a surah`);
      if (row.is_centered !== 0 && row.is_centered !== 1) {
        fail(`${where}: is_centered is ${row.is_centered}`);
      }
      page.push({type: row.line_type, words, centred: row.is_centered === 1});
      lastWord = row.last_word_id;
    } else {
      fail(`${where}: unknown line type ${row.line_type}`);
    }
    typeCounts[row.line_type] += 1;
    previous = row;
  }

  if (pages.length !== TOTAL_PAGES || rows.length !== TOTAL_LINES) {
    fail(
      `${pages.length} pages of ${rows.length} lines, not ${TOTAL_PAGES} of ${TOTAL_LINES}`,
    );
  }
  for (const [type, count] of Object.entries(LINES_OF_TYPE)) {
    if (typeCounts[type] !== count) {
      fail(`${typeCounts[type]} ${type} lines, not ${count}`);
    }
  }
  if (lastWord !== tables.wordTotal) {
    fail(`the ayah lines end at word ${lastWord}, not ${tables.wordTotal}`);
  }
  if (surah !== tables.surahTotal) {
    fail(`${surah} surah name lines, not ${tables.surahTotal}`);
  }
  let word = 0;
  pages.forEach((lines, pageIndex) => {
    const where = `page ${pageIndex + 1}`;
    if (lines.length !== linesOfPage(pageIndex + 1)) {
      fail(
        `${where}: ${lines.length} lines, not ${linesOfPage(pageIndex + 1)}`,
      );
    }
    if (lines[lines.length - 1].type !== 'ayah') {
      fail(`${where}: ends on a surah name or basmala line`);
    }
    const first = word + 1;
    for (const line of lines) word += line.words ?? 0;
    if (!tables.verseFirsts.has(first) || !tables.verseLasts.has(word)) {
      fail(`${where}: words ${first}-${word} are not whole verses`);
    }
  });
  return pages;
}

/**
 * The widths of a widths file, {"page:line": width}, as a Map. With
 * `allowNull`, a width may be null: the line has none.
 */
function readWidths(text, file = WIDTHS_FILE, allowNull = false) {
  let data;
  try {
    data = JSON.parse(text);
  } catch (error) {
    fail(`${file}: ${error.message}`);
  }
  if (data === null || typeof data !== 'object' || Array.isArray(data)) {
    fail(`${file}: not an object`);
  }
  const widths = new Map();
  for (const [key, width] of Object.entries(data)) {
    if (!/^[1-9]\d*:[1-9]\d*$/.test(key)) {
      fail(`${file}: ${key} is not "page:line"`);
    }
    if (
      !(width === null && allowNull) &&
      (typeof width !== 'number' || !(width > 0 && width <= 1))
    ) {
      fail(`${file}: ${key}: ${width} is not a share of a line`);
    }
    widths.set(key, width);
  }
  return widths;
}

const pageOf = key => Number(key.split(':')[0]);
const lineOf = key => Number(key.split(':')[1]);
const byPageThenLine = (a, b) => pageOf(a) - pageOf(b) || lineOf(a) - lineOf(b);

/**
 * Every width, "page:line" to a share of the line, sorted by page, then
 * line: the measured ones, in place of the vendored ones, both checked
 * against the lines, and the rule's for pages 1 and 2.
 */
function lineWidths(pages, vendored, measured) {
  const lineAt = key => pages[pageOf(key) - 1]?.[lineOf(key) - 1];
  for (const key of vendored.keys()) {
    if (FIRST_PAGES.includes(pageOf(key))) {
      fail(`${WIDTHS_FILE}: ${key}: pages 1 and 2 take the rule's widths`);
    }
    const line = lineAt(key);
    if (!line) fail(`${WIDTHS_FILE}: ${key} is on no line`);
    if (line.type !== 'ayah') {
      fail(`${WIDTHS_FILE}: ${key} is a ${line.type} line, not an ayah line`);
    }
  }

  const centred = [];
  pages.forEach((lines, pageIndex) => {
    if (FIRST_PAGES.includes(pageIndex + 1)) return;
    lines.forEach((line, lineIndex) => {
      if (line.centred) centred.push(`${pageIndex + 1}:${lineIndex + 1}`);
    });
  });
  const withoutWidth = centred.filter(key => !vendored.has(key));
  const notCentred = [...vendored.keys()]
    .filter(key => !centred.includes(key))
    .sort(byPageThenLine);
  if (withoutWidth.join(' ') !== CENTRED_WITHOUT_WIDTH.join(' ')) {
    fail(`centred lines with no width: ${withoutWidth.join(' ') || 'none'}`);
  }
  if (notCentred.join(' ') !== WIDTH_NOT_CENTRED.join(' ')) {
    fail(`lines with a width, not centred: ${notCentred.join(' ') || 'none'}`);
  }

  // Every vendored line and 467:2 measured; 498:7, and only it, with none.
  const expected = [...vendored.keys(), ...CENTRED_WITHOUT_WIDTH]
    .sort(byPageThenLine)
    .join(' ');
  if ([...measured.keys()].sort(byPageThenLine).join(' ') !== expected) {
    fail(`${MEASURED_FILE}: not the lines of ${WIDTHS_FILE} and 467:2`);
  }
  for (const [key, width] of measured) {
    if ((width === null) !== WIDTH_NOT_CENTRED.includes(key)) {
      fail(
        `${MEASURED_FILE}: ${key}: ${width === null ? 'no width' : width}, ` +
          `but only ${WIDTH_NOT_CENTRED.join(' ')} has none`,
      );
    }
    if (width !== null && Math.round(width * 100) / 100 !== width) {
      fail(`${MEASURED_FILE}: ${key}: ${width} is not in hundredths`);
    }
  }

  const widths = new Map([...measured].filter(([, width]) => width !== null));
  for (const page of FIRST_PAGES) {
    for (let line = 2; line <= FIRST_PAGES_LAST_LINE; line++) {
      const key = `${page}:${line}`;
      const type = key === BASMALA_WITH_WIDTH ? 'basmallah' : 'ayah';
      if (lineAt(key)?.type !== type) fail(`${key} is not a ${type} line`);
      const ratio =
        line === 2 ? FIRST_PAGES_RATIO * FIRST_PAGES_LINE_2 : FIRST_PAGES_RATIO;
      // Two decimals, like every other width: 0.56, not 0.5599999999999999.
      widths.set(key, Math.round(ratio * 100) / 100);
    }
  }
  return new Map(
    [...widths.keys()].sort(byPageThenLine).map(key => [key, widths.get(key)]),
  );
}

/**
 * One string of line codes for each page. An ayah line is centred where the
 * DB centres it and it has a width.
 */
function pageLineCodes(pages, widths) {
  return pages.map((lines, pageIndex) =>
    lines
      .map((line, lineIndex) => {
        if (line.type === 'surah_name') return SURAH_NAME;
        if (line.type === 'basmallah') return BASMALA;
        const centred =
          line.centred && widths.has(`${pageIndex + 1}:${lineIndex + 1}`);
        return String.fromCharCode(
          (centred ? 'a' : 'A').charCodeAt(0) + line.words - 1,
        );
      })
      .join(''),
  );
}

function render(codes, widths, measuredCount, sources) {
  return [
    '// AUTO-GENERATED by scripts/rewayah/gen-mushaf-tables-indopak.mjs. Do not edit by hand.',
    '//',
    `// IndoPak's own ${TOTAL_PAGES} pages of 15 lines (renderer dk_indopak, Hafs), in the line`,
    '// code of mushafTables.generated.ts, whose verse index they share, and the',
    '// widths of their short lines. services/mushaf/mushafTables.ts decodes the',
    '// lines on first use; dkStockLayout.ts reads the widths.',
    '// Generated from these files (sha256: the layout DB, the two widths, and the',
    '// data of mushafTables.generated.ts without its header); gen-manifest.mjs',
    '// fails when one of them changes:',
    ...sources.map(([file, hash]) => `//   ${hash} ${path.basename(file)}`),
    '',
    `// One string for each page, one character for each line: ${SURAH_NAME} a surah`,
    `// name, ${BASMALA} a basmala, letter n an ayah line of n words (lower case: centred).`,
    'export const PAGE_LINES_INDOPAK: readonly string[] = [',
    ...codes.map(pageCodes => `  '${pageCodes}',`),
    '];',
    '',
    '// The width of a line as a share of the full line, "page:line" (both from 1):',
    `// measured on reference renderings of the pages (${measuredCount}), and digitalkhatt.org's`,
    `// rule for pages 1-2 (${widths.size - measuredCount}).`,
    'export const INDOPAK_LINE_WIDTHS: Readonly<Record<string, number>> = {',
    ...[...widths].map(([key, width]) => `  '${key}': ${width},`),
    '};',
    '',
  ].join('\n');
}

function main() {
  const args = process.argv.slice(2);
  const unknown = args.filter(a => a !== '--check');
  if (unknown.length > 0) fail(`unknown argument(s): ${unknown.join(' ')}`);

  for (const file of [SOURCE_DB, WIDTHS_FILE, MEASURED_FILE, TABLES_FILE]) {
    if (!existsSync(path.join(REPO_ROOT, file))) fail(`${file} not found`);
  }
  const dbBytes = readFileSync(path.join(REPO_ROOT, SOURCE_DB));
  const widthsBytes = readFileSync(path.join(REPO_ROOT, WIDTHS_FILE));
  const measuredBytes = readFileSync(path.join(REPO_ROOT, MEASURED_FILE));
  const tablesSource = readFileSync(path.join(REPO_ROOT, TABLES_FILE), 'utf8');

  const pages = readPages(readRows(), readTables(tablesSource));
  const vendored = readWidths(widthsBytes.toString('utf8'));
  const measured = readWidths(
    measuredBytes.toString('utf8'),
    MEASURED_FILE,
    true,
  );
  const widths = lineWidths(pages, vendored, measured);
  const measuredCount = [...measured.values()].filter(w => w !== null).length;
  const rendered = render(pageLineCodes(pages, widths), widths, measuredCount, [
    [SOURCE_DB, sha256(dbBytes)],
    [WIDTHS_FILE, sha256(widthsBytes)],
    [MEASURED_FILE, sha256(measuredBytes)],
    [TABLES_FILE, sha256(dataOf(tablesSource))],
  ]);
  const outPath = path.join(REPO_ROOT, OUT_FILE);
  const existing = existsSync(outPath) ? readFileSync(outPath, 'utf8') : null;
  if (args.includes('--check')) {
    if (existing !== rendered) {
      fail(
        `${OUT_FILE} is stale. Run: node scripts/rewayah/gen-mushaf-tables-indopak.mjs`,
      );
    }
    console.log(`[gen-mushaf-tables-indopak] ${OUT_FILE} is up to date`);
    return;
  }
  if (existing === rendered) {
    console.log(`[gen-mushaf-tables-indopak] ${OUT_FILE} already up to date`);
    return;
  }
  writeFileSync(outPath, rendered);
  console.log(`[gen-mushaf-tables-indopak] wrote ${OUT_FILE}`);
}

main();
