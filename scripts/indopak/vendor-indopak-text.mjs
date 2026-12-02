#!/usr/bin/env node
// @ai-generated
/**
 * Writes scripts/indopak/sources/quran_text_indopak_15.json, the vendored
 * copy of DigitalKhatt's IndoPak text, and
 * scripts/indopak/sources/indopak_15_line_widths.json, the widths it gives
 * the short lines of its IndoPak 15-line mushaf, from a checkout of
 * digitalkhatt.org (MIT, https://github.com/DigitalKhatt/digitalkhatt.org;
 * see sources/SOURCES.md for the commit and the licence).
 *
 *   node scripts/indopak/vendor-indopak-text.mjs <digitalkhatt.org checkout>
 *   node scripts/indopak/vendor-indopak-text.mjs <checkout> --check
 *
 * The text's source file is a TypeScript module that holds one array a page,
 * each an array of single-quoted line strings. This script checks the file's
 * sha256, reads the strings exactly as they are (no Unicode normalisation,
 * no other change) and writes them as JSON, an array of pages of lines. The
 * bidi control characters (U+202A..U+202E, U+2066..U+2069) are written as
 * \u escapes, so no file holds them raw; JSON.parse gives them back.
 *
 * The widths are indoPak15LineWidths of qurantext.service.ts, whose sha256
 * is checked too, written as JSON: {"page:line": width}, sorted by page,
 * then line. scripts/rewayah/gen-mushaf-tables-indopak.mjs writes them into
 * the tables of IndoPak's own pages. --check exits 1 when either committed
 * JSON is not what the checkout gives.
 *
 * Plain Node (>= 18), no dependencies.
 */
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SOURCE_PATH = 'ClientApp/src/app/services/quran_text_indopak_15.ts';
const SOURCE_SHA256 =
  '35310a914f08379e370592d5d28ecae6224bba570cda1e97bab093d23f4cd3df';
const OUT_FILE = path.join(HERE, 'sources', 'quran_text_indopak_15.json');
const BIDI_CONTROLS = /[\u202a-\u202e\u2066-\u2069]/g;
const WIDTHS_SOURCE_PATH = 'ClientApp/src/app/services/qurantext.service.ts';
const WIDTHS_SOURCE_SHA256 =
  'afa9ef1d2e6879b669be36a512f8a51f365ffaaf42de90528496e05efeb75e5c';
const WIDTHS_OUT_FILE = path.join(
  HERE,
  'sources',
  'indopak_15_line_widths.json',
);
// The lines of a page in the source's keys, P * 15 + L.
const LINES_PER_PAGE = 15;

function fail(message) {
  console.error(`[vendor-indopak-text] ${message}`);
  process.exit(1);
}

/** The bytes of a source file of the checkout, after a check of its sha256. */
function readSource(checkout, file, expectedSha256) {
  const sourceFile = path.join(checkout, file);
  if (!existsSync(sourceFile)) fail(`${sourceFile} not found`);
  const bytes = readFileSync(sourceFile);
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  if (sha256 !== expectedSha256) {
    fail(`${file} has sha256 ${sha256}, not ${expectedSha256}`);
  }
  return bytes;
}

/** The pages of lines of the source module, checked line by line. */
function parseQuranTextModule(source) {
  const lines = source.split('\n');
  if (lines[0] !== 'let quranText = [') fail('unexpected first line');
  const pages = [];
  let page = null;
  let i = 1;
  for (; i < lines.length; i++) {
    const line = lines[i];
    if (line === '  [') {
      if (page) fail(`line ${i + 1}: a page inside a page`);
      page = [];
    } else if (line === '  ],') {
      if (!page) fail(`line ${i + 1}: a page ends that never began`);
      pages.push(page);
      page = null;
    } else if (line === ']') {
      break;
    } else {
      const match = /^ {4}'([^'\\]*)',$/.exec(line);
      if (!match || !page) fail(`line ${i + 1}: not a line string`);
      page.push(match[1]);
    }
  }
  if (page) fail('the last page never ends');
  const rest = lines.slice(i + 1).join('\n');
  if (rest !== 'export { quranText };\n' && rest !== 'export { quranText };') {
    fail('unexpected end of the module');
  }
  return pages;
}

/** JSON of the pages, with every bidi control character escaped. */
function vendoredJson(pages) {
  return `${JSON.stringify(pages, null, 2).replace(
    BIDI_CONTROLS,
    c => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`,
  )}\n`;
}

/**
 * indoPak15LineWidths of qurantext.service.ts as {"page:line": width}: the
 * source writes each key as `P * 15 + L` and looks a line up as
 * (pageIndex + 1) * 15 + lineIndex + 1, so P and L are the page and line,
 * both from 1. Kept as written, sorted by page, then line.
 */
function parseIndoPakWidths(source) {
  const block = /private indoPak15LineWidths = new Map\(\[([\s\S]*?)\]\);/.exec(
    source,
  );
  if (!block) fail(`${WIDTHS_SOURCE_PATH} has no indoPak15LineWidths`);
  const entries = [
    ...block[1].matchAll(/\[(\d+) \* 15 \+ (\d+), ([\d.]+)\]/g),
  ].map(([, page, line, width]) => [Number(page), Number(line), Number(width)]);
  if (entries.length !== (block[1].match(/\[/g) ?? []).length) {
    fail('an entry of indoPak15LineWidths is not [P * 15 + L, width]');
  }
  if (entries.length === 0) fail('no widths read');
  for (const [page, line, width] of entries) {
    // Another line would be a line of the next page in the source's lookup.
    if (page < 1 || line < 1 || line > LINES_PER_PAGE) {
      fail(`[${page} * 15 + ${line}, ...]: not a page and a line from 1`);
    }
    if (!(width > 0 && width <= 1)) {
      fail(`${page}:${line}: the width ${width} is not a share of a line`);
    }
  }
  entries.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const widths = Object.fromEntries(
    entries.map(([page, line, width]) => [`${page}:${line}`, width]),
  );
  if (Object.keys(widths).length !== entries.length) {
    fail('indoPak15LineWidths gives a line two widths');
  }
  return widths;
}

/**
 * Writes `json` to `file`, or under --check fails unless the committed file
 * is `json`. `what` names the file in the messages.
 */
function writeOrCheck(file, json, check, what) {
  const existing = existsSync(file) ? readFileSync(file, 'utf8') : null;
  if (check) {
    if (existing !== json) fail(`${file} is not what the checkout gives`);
    console.log(`[vendor-indopak-text] the vendored ${what} up to date`);
    return;
  }
  if (existing === json) {
    console.log(
      `[vendor-indopak-text] the vendored ${what} already up to date`,
    );
    return;
  }
  writeFileSync(file, json);
  console.log(
    `[vendor-indopak-text] wrote ${path.relative(process.cwd(), file)}`,
  );
}

function main() {
  const args = process.argv.slice(2);
  const check = args.includes('--check');
  const positional = args.filter(a => a !== '--check');
  if (positional.length !== 1) {
    fail(
      'usage: vendor-indopak-text.mjs <digitalkhatt.org checkout> [--check]',
    );
  }
  const bytes = readSource(positional[0], SOURCE_PATH, SOURCE_SHA256);
  const json = vendoredJson(parseQuranTextModule(bytes.toString('utf8')));
  if (JSON.stringify(JSON.parse(json)) === '[]') fail('no pages read');
  const widthsBytes = readSource(
    positional[0],
    WIDTHS_SOURCE_PATH,
    WIDTHS_SOURCE_SHA256,
  );
  const widthsJson = `${JSON.stringify(
    parseIndoPakWidths(widthsBytes.toString('utf8')),
    null,
    2,
  )}\n`;
  // Both are read and checked before either is written.
  writeOrCheck(OUT_FILE, json, check, 'text is');
  writeOrCheck(WIDTHS_OUT_FILE, widthsJson, check, 'widths are');
}

main();
