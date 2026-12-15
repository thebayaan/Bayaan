#!/usr/bin/env node
// @ai-generated
/**
 * Writes services/mushaf/__fixtures__/indopakJustifierGolden.json: lines of
 * the IndoPak text on the Madani lines (indopak-lines.mjs), each with the
 * justification DigitalKhatt's reference justifier gives it with its IndoPak
 * rules (reference-justifier.mjs). JustificationService.indopak.golden.test.ts
 * checks that JustService justifies each the same.
 *
 *   node scripts/indopak/justifier-golden.mjs <digitalkhatt.org checkout> <harfbuzzjs 0.4.5 folder>
 *
 * The lines: every ayah line of pages 1 to 3, 50 and 604, then, rule by rule,
 * lines where the reference applies that rule, until each rule the 604 pages
 * apply at all is applied on at least RULE_LINES lines (or on every line it
 * is), and the same for the outcomes: a line narrowed sideways, a line its
 * spaces alone fill, each feature the rules give. A rule is the one a word
 * takes in applySimpleJust (reference-justifier.mjs, rulesOf), counted where
 * the justified line has a feature on that word. The fixture names the
 * counts over the 604 pages, so the test can see that it holds every rule
 * that is ever applied.
 *
 * Plain Node (>= 22.13), this repo's typescript, nothing else.
 */
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {loadReferenceJustifier} from './reference-justifier.mjs';
import {FONT_FILE, WORDS_DB, indoPakLines} from './indopak-lines.mjs';

const ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '../..',
);
const OUT_FILE = path.join(
  ROOT,
  'services/mushaf/__fixtures__/indopakJustifierGolden.json',
);
const WHOLE_PAGES = new Set([1, 2, 3, 50, 604]);
const RULE_LINES = 30;

const sha256 = file =>
  createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function commitOf(checkout) {
  try {
    return execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
      encoding: 'utf8',
    }).trim();
  } catch {
    return 'unknown';
  }
}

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
  if (line.desiredWidth !== 16400) labels.add('centred');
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
  const reference = await loadReferenceJustifier({
    checkout,
    harfbuzzjs,
    fontFile: FONT_FILE,
  });

  const all = indoPakLines(1, 604).map(line => {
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
      reference: `digitalkhatt.org ${commitOf(checkout)}, ClientApp/src/app/components/hbmedina/just.service.ts (applySimpleJust)`,
      harfbuzz: 'harfbuzzjs 0.4.5 (hb.wasm of the checkout)',
      fontSha256: sha256(FONT_FILE),
      wordsSha256: sha256(WORDS_DB),
      spaceWidth: reference.spaceWidth,
    },
    linesOf604Pages: all.length,
    labelCountsOf604Pages: Object.fromEntries(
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
