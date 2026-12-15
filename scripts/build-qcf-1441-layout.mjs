#!/usr/bin/env node
// @ai-generated
// Mushaf 1440: node scripts/build-qcf-1441-layout.mjs --snapshot snap-19.raw [--check]
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {parseArgs} from 'node:util';
import {guardLayout, readSnapshot} from './qf-mushaf.mjs';

const {
  values: {snapshot, check},
} = parseArgs({
  options: {snapshot: {type: 'string'}, check: {type: 'boolean'}},
});
assert(snapshot, 'Expected --snapshot <mushaf 19 JSON>');
const pages = readSnapshot(snapshot, 19);

// The glyph stream agrees, but Bayaan assigns the middle glyph to 40:77:4
// instead of :5. Keep the existing word hit targets, not just the line break.
for (const {l} of pages) {
  for (const {w} of l) {
    if (!w) continue;
    const i = w.findIndex(([, key]) => key === '40:77:4');
    if (i < 0) continue;
    assert.equal(w[i + 1]?.[1], '40:77:5');
    const glyphs = w[i][2] + w[i + 1][2];
    w[i][2] = glyphs.slice(0, 2);
    w[i + 1][2] = glyphs.slice(2);
  }
}
const data = JSON.stringify({
  format: 2,
  layout: 'KFGQPC V4 layout (1441H print)',
  pages,
});
guardLayout(19, data);
const out = new URL('../data/mushaf/qcf/qcf-pages.json', import.meta.url);
if (check)
  assert(readFileSync(out, 'utf8') === data, 'qcf-pages.json is stale');
else writeFileSync(out, data);
console.log(
  `qcf-pages.json: ${pages.length} pages ${check ? 'verified' : 'written'}`,
);
