#!/usr/bin/env node
// @ai-generated
/**
 * Writes scripts/indopak/sources/quran_text_indopak_15.json, the vendored
 * copy of DigitalKhatt's IndoPak text, from a checkout of digitalkhatt.org
 * (MIT, https://github.com/DigitalKhatt/digitalkhatt.org; see
 * sources/SOURCES.md for the commit and the licence).
 *
 *   node scripts/indopak/vendor-indopak-text.mjs <digitalkhatt.org checkout>
 *   node scripts/indopak/vendor-indopak-text.mjs <checkout> --check
 *
 * The source file is a TypeScript module that holds one array a page, each
 * an array of single-quoted line strings. This script checks the file's
 * sha256, reads the strings exactly as they are (no Unicode normalisation,
 * no other change) and writes them as JSON, an array of pages of lines. The
 * bidi control characters (U+202A..U+202E, U+2066..U+2069) are written as
 * \u escapes, so no file holds them raw; JSON.parse gives them back. --check
 * exits 1 when the committed JSON is not what the checkout gives.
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

function fail(message) {
  console.error(`[vendor-indopak-text] ${message}`);
  process.exit(1);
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

function main() {
  const args = process.argv.slice(2);
  const check = args.includes('--check');
  const positional = args.filter(a => a !== '--check');
  if (positional.length !== 1) {
    fail(
      'usage: vendor-indopak-text.mjs <digitalkhatt.org checkout> [--check]',
    );
  }
  const sourceFile = path.join(positional[0], SOURCE_PATH);
  if (!existsSync(sourceFile)) fail(`${sourceFile} not found`);
  const bytes = readFileSync(sourceFile);
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  if (sha256 !== SOURCE_SHA256) {
    fail(`${SOURCE_PATH} has sha256 ${sha256}, not ${SOURCE_SHA256}`);
  }
  const json = vendoredJson(parseQuranTextModule(bytes.toString('utf8')));
  if (JSON.stringify(JSON.parse(json)) === '[]') fail('no pages read');
  const existing = existsSync(OUT_FILE) ? readFileSync(OUT_FILE, 'utf8') : null;
  if (check) {
    if (existing !== json) fail(`${OUT_FILE} is not what the checkout gives`);
    console.log('[vendor-indopak-text] the vendored text is up to date');
    return;
  }
  if (existing === json) {
    console.log('[vendor-indopak-text] already up to date');
    return;
  }
  writeFileSync(OUT_FILE, json);
  console.log(
    `[vendor-indopak-text] wrote ${path.relative(process.cwd(), OUT_FILE)}`,
  );
}

main();
