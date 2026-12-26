#!/usr/bin/env node
// @ai-generated
/**
 * Generates services/mushaf/mushafTables1441.generated.ts: the page lines of
 * the 1441H print, which the Madani 1441 option (dk_1441) draws in the
 * DigitalKhatt font. They are in the line code of PAGE_LINES in
 * mushafTables.generated.ts (the 1421H layout), whose verse index they share:
 * one string for each page, one character for each line.
 *
 *   node scripts/rewayah/gen-mushaf-tables-1441.mjs           # rewrite the module
 *   node scripts/rewayah/gen-mushaf-tables-1441.mjs --check   # exit 1 if it is stale
 *
 * The source is data/mushaf/qcf/qcf-pages.json (scripts/build-qcf-1441-layout.mjs
 * built it for Mushaf 1440), whose word ids are the DigitalKhatt word ids. The
 * checks below are against mushafTables.generated.ts, so run this script after
 * that one, then gen-manifest.mjs. The module records the sha256 of
 * qcf-pages.json and of the data of mushafTables.generated.ts, gen-manifest.mjs
 * fails when one of them changed (so every release build does, see
 * package.json), and the manifest keys the saved layouts of Madani 1441 on the
 * sha256 of the module without its header (the comment lines that name those
 * files). services/mushaf/__tests__/mushafTables1441.test.ts runs --check, and
 * rewayahDataManifest.test.ts the manifest's check.
 *
 * It fails unless every one of these holds, each a fact the app relies on:
 *  - 604 pages, their lines numbered from 1 without a gap;
 *  - the ayah lines hold the word ids one after the other, from 1 to the word
 *    total of the verse index;
 *  - one surah name line for each surah, in order, and a basmala line right
 *    after the surah name line of every surah but al-Fatiha and at-Tawbah;
 *  - no page ends on a surah name or basmala line;
 *  - every page has as many lines as the 1421H page, and begins and ends on
 *    the same word (so a verse's page, a surah's first page and a page's line
 *    count are the same in both layouts: only lines move);
 *  - the same lines are centred as in the 1421H layout (dkStockLayout.ts gives
 *    them their widths).
 *
 * Plain Node (>= 18), no dependencies.
 */
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const REPO_ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
  '..',
);
const SOURCE_FILE = 'data/mushaf/qcf/qcf-pages.json';
const TABLES_FILE = 'services/mushaf/mushafTables.generated.ts';
const OUT_FILE = 'services/mushaf/mushafTables1441.generated.ts';
const TOTAL_PAGES = 604;
// The line codes of mushafTables.generated.ts (gen-mushaf-tables.mjs).
const SURAH_NAME = '#';
const BASMALA = '*';
const MAX_LINE_WORDS = 26;
// The surahs that open without a basmala line: al-Fatiha, whose basmala is
// its first verse, and at-Tawbah.
const NO_BASMALA = new Set([1, 9]);

function fail(message) {
  console.error(`[gen-mushaf-tables-1441] ${message}`);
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

/** PAGE_LINES, the word total and the surah count of the 1421H tables. */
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
  const lines =
    /export const PAGE_LINES: readonly string\[\] = \[([^\]]*)\]/.exec(source);
  if (!lines) fail(`${TABLES_FILE}: PAGE_LINES not found`);
  return {
    pages: [...lines[1].matchAll(/'([^']*)'/g)].map(match => match[1]),
    wordTotal: numbers('VERSE_WORD_COUNTS').reduce((sum, n) => sum + n, 0),
    surahTotal: numbers('SURAH_VERSE_COUNTS').length,
  };
}

const isAyahCode = code => code !== SURAH_NAME && code !== BASMALA;
const isCentredCode = code => isAyahCode(code) && code >= 'a';

/** First and last word id of each page of a list of page codes. */
function pageWordRanges(pages) {
  const ranges = [];
  let last = 0;
  for (const codes of pages) {
    const first = last + 1;
    for (const code of codes) {
      if (!isAyahCode(code)) continue;
      last += code.charCodeAt(0) - (isCentredCode(code) ? 97 : 65) + 1;
    }
    ranges.push([first, last]);
  }
  return ranges;
}

/** Page:line keys of the centred ayah lines of a list of page codes. */
function centredLines(pages) {
  const keys = [];
  pages.forEach((codes, pageIndex) => {
    [...codes].forEach((code, lineIndex) => {
      if (isCentredCode(code)) keys.push(`${pageIndex + 1}:${lineIndex + 1}`);
    });
  });
  return keys;
}

/** One string of line codes for each page of qcf-pages.json, checked. */
function readPageLines(sourceText, tables) {
  const data = JSON.parse(sourceText);
  if (data.format !== 2) fail(`${SOURCE_FILE}: format ${data.format}, not 2`);
  if (data.pages.length !== TOTAL_PAGES) {
    fail(`${SOURCE_FILE}: ${data.pages.length} pages, not ${TOTAL_PAGES}`);
  }
  const pages = [];
  let lastWord = 0;
  let surah = 0;
  let previous = null;
  for (const page of data.pages) {
    if (page.p !== pages.length + 1) {
      fail(`page ${pages.length + 1} is missing`);
    }
    let codes = '';
    for (const line of page.l) {
      const where = `page ${page.p}, line ${line.n}`;
      if (line.n !== codes.length + 1) fail(`${where}: a line is missing`);
      const words = line.w ?? [];
      if (
        previous?.k === 's' &&
        line.k !== 'b' &&
        !NO_BASMALA.has(previous.s)
      ) {
        fail(`${where}: surah ${previous.s} has no basmala line`);
      }
      if (line.k === 's') {
        surah += 1;
        if (line.s !== surah) fail(`${where}: not surah ${surah}`);
        if (words.length > 0) fail(`${where}: a surah name line has words`);
        codes += SURAH_NAME;
      } else if (line.k === 'b') {
        if (words.length > 0) fail(`${where}: a basmala line has words`);
        if (previous?.k !== 's' || NO_BASMALA.has(surah)) {
          fail(`${where}: a basmala line without its surah name line`);
        }
        if (line.s !== undefined && line.s !== surah) {
          fail(`${where}: not the basmala of surah ${surah}`);
        }
        codes += BASMALA;
      } else if (line.k === 'a') {
        if (!(words.length >= 1 && words.length <= MAX_LINE_WORDS)) {
          fail(`${where}: has ${words.length} words`);
        }
        for (const [id] of words) {
          if (id !== lastWord + 1) {
            fail(`${where}: word ${id} follows word ${lastWord}`);
          }
          lastWord = id;
        }
        if (line.c !== undefined && line.c !== 1) {
          fail(`${where}: c is ${line.c}`);
        }
        codes += String.fromCharCode(
          (line.c === 1 ? 'a' : 'A').charCodeAt(0) + words.length - 1,
        );
      } else {
        fail(`${where}: unknown line kind ${line.k}`);
      }
      previous = line;
    }
    if (previous?.k !== 'a') {
      fail(`page ${page.p}: ends on a surah name or basmala line`);
    }
    pages.push(codes);
  }
  if (lastWord !== tables.wordTotal) {
    fail(`the ayah lines end at word ${lastWord}, not ${tables.wordTotal}`);
  }
  if (surah !== tables.surahTotal) {
    fail(`${surah} surah name lines, not ${tables.surahTotal}`);
  }

  const here = pageWordRanges(pages);
  const there = pageWordRanges(tables.pages);
  for (let i = 0; i < TOTAL_PAGES; i++) {
    if (pages[i].length !== tables.pages[i].length) {
      fail(
        `page ${i + 1}: ${pages[i].length} lines, the 1421H page has ${tables.pages[i].length}`,
      );
    }
    if (here[i][0] !== there[i][0] || here[i][1] !== there[i][1]) {
      fail(
        `page ${i + 1}: words ${here[i].join('-')}, the 1421H page has ${there[i].join('-')}`,
      );
    }
  }
  const centred = centredLines(pages).join(' ');
  if (centred !== centredLines(tables.pages).join(' ')) {
    fail(`other lines are centred than in the 1421H layout: ${centred}`);
  }
  return pages;
}

function render(pages, sourceSha256, tablesDataSha256) {
  return [
    '// AUTO-GENERATED by scripts/rewayah/gen-mushaf-tables-1441.mjs. Do not edit by hand.',
    '//',
    '// The page lines of the 1441H print (Madani 1441), in the line code of',
    '// mushafTables.generated.ts, whose verse index they share.',
    '// services/mushaf/mushafTables.ts decodes them on first use.',
    '// Generated from these files (sha256: qcf-pages.json, and the data of',
    '// mushafTables.generated.ts without its header); gen-manifest.mjs fails',
    '// when one of them changes:',
    `//   ${sourceSha256} qcf-pages.json`,
    `//   ${tablesDataSha256} mushafTables.generated.ts`,
    '',
    `// One string for each page, one character for each line: ${SURAH_NAME} a surah`,
    `// name, ${BASMALA} a basmala, letter n an ayah line of n words (lower case: centred).`,
    'export const PAGE_LINES_1441: readonly string[] = [',
    ...pages.map(codes => `  '${codes}',`),
    '];',
    '',
  ].join('\n');
}

function main() {
  const args = process.argv.slice(2);
  const unknown = args.filter(a => a !== '--check');
  if (unknown.length > 0) fail(`unknown argument(s): ${unknown.join(' ')}`);

  const sourcePath = path.join(REPO_ROOT, SOURCE_FILE);
  const tablesPath = path.join(REPO_ROOT, TABLES_FILE);
  if (!existsSync(sourcePath)) fail(`${SOURCE_FILE} not found`);
  if (!existsSync(tablesPath)) fail(`${TABLES_FILE} not found`);
  const sourceBytes = readFileSync(sourcePath);
  const tablesSource = readFileSync(tablesPath, 'utf8');

  const pages = readPageLines(
    sourceBytes.toString('utf8'),
    readTables(tablesSource),
  );
  const rendered = render(
    pages,
    sha256(sourceBytes),
    sha256(dataOf(tablesSource)),
  );
  const outPath = path.join(REPO_ROOT, OUT_FILE);
  const existing = existsSync(outPath) ? readFileSync(outPath, 'utf8') : null;
  if (args.includes('--check')) {
    if (existing !== rendered) {
      fail(
        `${OUT_FILE} is stale. Run: node scripts/rewayah/gen-mushaf-tables-1441.mjs`,
      );
    }
    console.log(`[gen-mushaf-tables-1441] ${OUT_FILE} is up to date`);
    return;
  }
  if (existing === rendered) {
    console.log(`[gen-mushaf-tables-1441] ${OUT_FILE} already up to date`);
    return;
  }
  writeFileSync(outPath, rendered);
  console.log(`[gen-mushaf-tables-1441] wrote ${OUT_FILE}`);
}

main();
