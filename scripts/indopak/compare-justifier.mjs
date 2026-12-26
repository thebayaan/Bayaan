#!/usr/bin/env node
// @ai-generated
/**
 * Compares JustService with DigitalKhatt's reference justifier on every line
 * the stock layout justifies, on a range of IndoPak's pages (all of them by
 * default), and prints each line where the two differ. The reference
 * justifies the lines (reference-justifier.mjs), then
 * JustificationService.indopak.golden.test.ts justifies the same lines on
 * CanvasKit, as it does the fixture's, with INDOPAK_JUSTIFIER_CASES naming
 * them and INDOPAK_JUSTIFIER_DIFFS the file it writes the differences to.
 *
 *   node scripts/indopak/compare-justifier.mjs <digitalkhatt.org checkout> <harfbuzzjs 0.4.5 folder> [--pages first-last]
 *
 * The pages go to Jest RUN_PAGES at a time, one run after another. Exits
 * with 1 when a line differs or a run fails. The reference checkout must be
 * clean at REFERENCE_COMMIT (reference-justifier.mjs): the script refuses any
 * other.
 *
 * Plain Node (>= 22.13), this repo's typescript and jest, nothing else.
 */
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  checkReferenceCheckout,
  loadReferenceJustifier,
} from './reference-justifier.mjs';
import {
  FONT_FILE,
  WORDS_DB,
  indoPakLines,
  indoPakPageCount,
  tablesSha256,
} from './indopak-lines.mjs';

const ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '../..',
);
const JEST = path.join(ROOT, 'node_modules/.bin/jest');
const TEST =
  'services/mushaf/__tests__/JustificationService.indopak.golden.test.ts';
const RUN_PAGES = 120;

const sha256 = file =>
  createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function parseArgs(argv, pageCount) {
  const positional = [];
  let pages = [1, pageCount];
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--pages') {
      const match = /^(\d+)-(\d+)$/.exec(argv[++i] ?? '');
      if (!match) return null;
      pages = [Number(match[1]), Number(match[2])];
    } else {
      positional.push(argv[i]);
    }
  }
  const [checkout, harfbuzzjs] = positional;
  const [first, last] = pages;
  if (
    !checkout ||
    !harfbuzzjs ||
    first < 1 ||
    last > pageCount ||
    first > last
  ) {
    return null;
  }
  return {checkout, harfbuzzjs, first, last};
}

/** JustService's differences from `cases`, by the test; null if it did not run. */
function differencesOf(cases, dir, name) {
  const casesFile = path.join(dir, `${name}.cases.json`);
  const diffsFile = path.join(dir, `${name}.diffs.json`);
  fs.writeFileSync(casesFile, JSON.stringify(cases));
  const run = spawnSync(
    process.execPath,
    [JEST, '--runInBand', TEST, '--testNamePattern', 'every line|the font'],
    {
      cwd: ROOT,
      env: {
        ...process.env,
        INDOPAK_JUSTIFIER_CASES: casesFile,
        INDOPAK_JUSTIFIER_DIFFS: diffsFile,
      },
      encoding: 'utf8',
      maxBuffer: 256 * 1024 * 1024,
    },
  );
  if (!fs.existsSync(diffsFile)) {
    console.error(run.stdout, run.stderr);
    return null;
  }
  return JSON.parse(fs.readFileSync(diffsFile, 'utf8'));
}

async function main() {
  const pageCount = indoPakPageCount();
  const args = parseArgs(process.argv.slice(2), pageCount);
  if (!args) {
    console.error(
      `usage: compare-justifier.mjs <digitalkhatt.org checkout> <harfbuzzjs folder> [--pages first-last] (1-${pageCount} by default)`,
    );
    process.exit(1);
  }
  checkReferenceCheckout(args.checkout);
  const reference = await loadReferenceJustifier({
    checkout: args.checkout,
    harfbuzzjs: args.harfbuzzjs,
    fontFile: FONT_FILE,
  });
  const source = {
    fontSha256: sha256(FONT_FILE),
    wordsSha256: sha256(WORDS_DB),
    tablesSha256: tablesSha256(),
    spaceWidth: reference.spaceWidth,
  };
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'indopak-justifier-'));

  let lineCount = 0;
  let differing = 0;
  let failedRuns = 0;
  for (let first = args.first; first <= args.last; first += RUN_PAGES) {
    const last = Math.min(first + RUN_PAGES - 1, args.last);
    const lines = indoPakLines(first, last).map(line => ({
      page: line.page,
      line: line.line,
      text: line.text,
      desiredWidth: line.desiredWidth,
      expected: reference.justify(line.text, line.desiredWidth),
    }));
    const found = differencesOf({source, lines}, dir, `${first}-${last}`);
    if (found === null) {
      failedRuns += 1;
      console.error(
        `[compare-justifier] pages ${first}-${last}: the test did not run`,
      );
      continue;
    }
    for (const {page, line, differences} of found) {
      for (const difference of differences) {
        console.log(`page ${page} line ${line}: ${difference}`);
      }
    }
    lineCount += lines.length;
    differing += found.length;
    console.log(
      `[compare-justifier] pages ${first}-${last}: ${lines.length} lines, ${found.length} differ`,
    );
  }
  fs.rmSync(dir, {recursive: true, force: true});
  console.log(
    `[compare-justifier] pages ${args.first}-${args.last}: ${lineCount} lines, ${differing} differ${failedRuns ? `, ${failedRuns} runs failed` : ''}`,
  );
  if (differing > 0 || failedRuns > 0) process.exit(1);
}

main().catch(error => {
  console.error(error);
  process.exit(1);
});
