#!/usr/bin/env node
// @ai-generated
/**
 * Writes services/mushaf/__fixtures__/indopakJustifierGolden.json: lines of
 * the IndoPak text on IndoPak's own pages (indopak-lines.mjs), each with the
 * justification DigitalKhatt's reference justifier gives it with its IndoPak
 * rules (reference-justifier.mjs). JustificationService.indopak.golden.test.ts
 * checks that JustService justifies each the same.
 *
 *   node scripts/indopak/justifier-golden.mjs <digitalkhatt.org checkout> <harfbuzzjs 0.4.5 folder>
 *
 * The lines: every line of the WHOLE_PAGES, then, rule by rule, lines where
 * the reference applies that rule, until each rule the pages apply at all is
 * applied on at least RULE_LINES lines (or on every line it is), and the same
 * for the outcomes: a line narrowed sideways, a line its spaces alone fill,
 * each feature the rules give. A rule is the one a word takes in
 * applySimpleJust (reference-justifier.mjs, rulesOf), counted where the
 * justified line has a feature on that word. The fixture names the counts
 * over all the pages, so the test can see that it holds every rule that is
 * ever applied, and the tables the lines and widths come from
 * (MUSHAF_TABLES_INDOPAK_SHA256), so the test fails once they change.
 *
 * The reference checkout must be clean at REFERENCE_COMMIT
 * (reference-justifier.mjs): the script refuses any other.
 *
 * Plain Node (>= 22.13), this repo's typescript, nothing else.
 */
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  REFERENCE_COMMIT,
  checkReferenceCheckout,
  loadReferenceJustifier,
} from './reference-justifier.mjs';
import {
  FONT_FILE,
  WORDS_DB,
  indoPakLines,
  indoPakPageCount,
  stockLineUnits,
  tablesSha256,
} from './indopak-lines.mjs';

const ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '../..',
);
const OUT_FILE = path.join(
  ROOT,
  'services/mushaf/__fixtures__/indopakJustifierGolden.json',
);
// Whole pages: 1-3 (pages 1 and 2 with their widths, 2:2's basmala
// among them, and a full page), 50 (an ordinary page), 369 (a much
// narrowed full line), 467 (467:2: centred in the line table, which the
// reference gives no width and the measured widths 0.83), 498 (498:7: a
// full line the reference gives 0.7 and the measured widths none), 548 (a
// narrowed short line), 573 (573:12, at 0.15 the most narrowed line), 604,
// 609 and 610 (the last Madani page number, and pages only IndoPak has;
// 610 holds 10 lines).
const WHOLE_PAGES = new Set([
  1, 2, 3, 50, 369, 467, 498, 548, 573, 604, 609, 610,
]);
const RULE_LINES = 30;
// The width of a full line: a line given less is a centred one.
const UNITS = stockLineUnits();

const sha256 = file =>
  createHash('sha256').update(fs.readFileSync(file)).digest('hex');

/** What a justified line shows: the rules applied on it, and its outcome. */
function labelsOf(line, result, rules) {
  const labels = new Set();
  const featured = result.fontFeatures.map(([index]) => index);
  for (const word of rules) {
    if (!word) continue;
    const [start, end] = word.span;
    if (featured.some(index => index >= start && index <= end)) {
      labels.add(`rule ${word.rule}`);
    }
  }
  for (const [, features] of result.fontFeatures) {
    for (const {name} of features) labels.add(`feature ${name}`);
  }
  if (result.xScale < 1) labels.add('narrowed');
  else if (result.fontFeatures.length === 0) labels.add('spaces only');
  if (line.desiredWidth !== UNITS) labels.add('centred');
  return [...labels].sort();
}

async function main() {
  const [checkout, harfbuzzjs] = process.argv.slice(2);
  if (!checkout || !harfbuzzjs) {
    console.error(
      'usage: justifier-golden.mjs <digitalkhatt.org checkout> <harfbuzzjs folder>',
    );
    process.exit(1);
  }
  checkReferenceCheckout(checkout);
  const reference = await loadReferenceJustifier({
    checkout,
    harfbuzzjs,
    fontFile: FONT_FILE,
  });

  const all = indoPakLines().map(line => {
    const result = reference.justify(line.text, line.desiredWidth);
    const labels = labelsOf(line, result, reference.rulesOf(line.text));
    return {...line, result, labels};
  });

  const counts = {};
  for (const line of all) {
    for (const label of line.labels) counts[label] = (counts[label] ?? 0) + 1;
  }

  const chosen = new Set(all.filter(line => WHOLE_PAGES.has(line.page)));
  const held = label =>
    [...chosen].filter(line => line.labels.includes(label)).length;
  const rarestFirst = Object.keys(counts).sort(
    (a, b) => counts[a] - counts[b] || a.localeCompare(b),
  );
  for (const label of rarestFirst) {
    for (const line of all) {
      if (held(label) >= Math.min(RULE_LINES, counts[label])) break;
      if (line.labels.includes(label)) chosen.add(line);
    }
  }

  const lines = all
    .filter(line => chosen.has(line))
    .map(line => ({
      page: line.page,
      line: line.line,
      text: line.text,
      desiredWidth: line.desiredWidth,
      labels: line.labels,
      expected: line.result,
    }));
  const fixture = {
    source: {
      reference: `digitalkhatt.org ${REFERENCE_COMMIT}, ClientApp/src/app/components/hbmedina/just.service.ts (applySimpleJust)`,
      harfbuzz: 'harfbuzzjs 0.4.5 (hb.wasm of the checkout)',
      fontSha256: sha256(FONT_FILE),
      wordsSha256: sha256(WORDS_DB),
      // The lines and widths: the data of mushafTablesIndoPak.generated.ts.
      tablesSha256: tablesSha256(),
      spaceWidth: reference.spaceWidth,
    },
    pagesOfLayout: indoPakPageCount(),
    linesOfAllPages: all.length,
    labelCountsOfAllPages: Object.fromEntries(
      Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)),
    ),
  };
  // One line of the file a line of the fixture.
  const head = JSON.stringify(fixture, null, 2).replace(/\n}$/, '');
  const body = lines.map(line => `    ${JSON.stringify(line)}`).join(',\n');
  fs.writeFileSync(OUT_FILE, `${head},\n  "lines": [\n${body}\n  ]\n}\n`);
  console.log(
    `[justifier-golden] ${lines.length} of ${all.length} lines, ${Object.keys(counts).length} labels: wrote ${path.relative(process.cwd(), OUT_FILE)}`,
  );
}

main().catch(error => {
  console.error(error);
  process.exit(1);
});
