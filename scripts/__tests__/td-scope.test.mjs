// @ai
//
// scripts/__tests__/td-scope.test.mjs
// -----------------------------------
// Tests for scripts/lib/td-scope.mjs (the TECH_DEBT scoping lane), and a read of the real
// TECH_DEBT.md so that a change of the register shape fails here, not in the Monday run.
//
// Run:  node --test scripts/__tests__/td-scope.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join, dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  MARKER,
  MAX_PER_WEEK,
  classify,
  fileProblems,
  filedThisWeek,
  nextOrder,
  parseRows,
  report,
  scopedIndex,
  tdIdsIn,
} from '../lib/td-scope.mjs';
import {checkScope} from '../lib/scope-block.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');

const MD = [
  '| # | Item | Source | Cost-of-delay | Status |',
  '|---|---|---|---|---|',
  '| 10 | **A row with no plan.** Something is slow. | src | Low | OPEN |',
  '| 11 | **Needs a device check.** | src | Low | **RESOLVED (pending the device check)** — move to the archive after VRS-05 on the Pixel 3. |',
  '| 12 | **Upstream.** | src | Low | OPEN | **2026-11-26 (owner):** posted as thebayaan/Bayaan#564. Close the row when it merges. |',
  '| 13 | **Probe.** | src | Low | N | **OPEN — review-by 2027-01-15.** |',
  '| 14 | **Done.** | src | Low | **RESOLVED 2026-11-14 (issue #900).** |',
  '| 15 | **Has a plan.** **Fix path:** move the helper to `utils/`. | src | Low | OPEN |',
  '| #16 | Old shape | detail | cost | N | B |',
  '| 17 | **Auth.** `services/auth/qfOAuth.ts` | src | Low | OPEN |',
].join('\n');

const scopeBody = (source = 'TECH_DEBT #10') =>
  [
    '### Scope',
    `- Source: ${source}`,
    '- Kind: tech-debt',
    '- Goal: The row says why it is slow.',
    '- Change: (1) measure it. (2) write the result in the row.',
    '- Files: TECH_DEBT.md',
    '- Acceptance: the row names the build and the time.',
    '- Test: device a cold start on the Galaxy A10s',
    '- Size: S',
    '- Risk: low',
    '- Platform: android',
  ].join('\n');

describe('parseRows', () => {
  it('reads both id shapes and the status cell', () => {
    const rows = parseRows(MD);
    assert.deepEqual(
      rows.map(r => r.id),
      [10, 11, 12, 13, 14, 15, 16, 17],
    );
    assert.equal(rows[0].status, 'OPEN');
    assert.match(rows[1].status, /^RESOLVED \(pending/);
  });
});

describe('classify', () => {
  const byId = Object.fromEntries(parseRows(MD).map(r => [r.id, classify(r)]));
  it('gives class 1 to a row where nothing waits', () => {
    assert.deepEqual(byId[10], {cls: 1, reason: 'no plan', plan: false});
    assert.deepEqual(byId[15], {cls: 1, reason: 'has a plan', plan: true});
  });
  it('gives class 2 to a row that waits for a device check only', () => {
    assert.equal(byId[11].cls, 2);
  });
  it('gives class 3 and the reason to a row that waits', () => {
    assert.deepEqual([byId[12].cls, byId[12].reason], [3, 'upstream']);
    assert.deepEqual([byId[13].cls, byId[13].reason], [3, 'date']);
  });
  it('marks a resolved row with no open check', () => {
    assert.equal(byId[14].cls, 'resolved');
  });
});

describe('tdIdsIn and scopedIndex', () => {
  it('reads one id, a list and the TD short form', () => {
    assert.deepEqual(tdIdsIn('Source: TECH_DEBT #305, issue #612'), [305]);
    assert.deepEqual(tdIdsIn('TECH_DEBT #414 and #415'), [414, 415]);
    assert.deepEqual(tdIdsIn('TD #7, TECH_DEBT row 9'), [7, 9]);
    assert.deepEqual(tdIdsIn('issue #612 only'), []);
  });
  it('maps each id to the issues that name it', () => {
    const idx = scopedIndex([
      {number: 900, body: 'Source: TECH_DEBT #10'},
      {number: 901, body: 'Source: TECH_DEBT #10, #11'},
    ]);
    assert.deepEqual(idx.get(10), [900, 901]);
    assert.deepEqual(idx.get(11), [901]);
  });
});

describe('report', () => {
  const issues = [{number: 900, body: 'Source: TECH_DEBT #10', labels: []}];
  it('leaves out a row with a scoped issue, unless all', () => {
    assert.ok(!report(MD, issues).some(r => r.id === 10));
    assert.deepEqual(report(MD, issues, {all: true})[0].scoped, [900]);
  });
  it('names a protected area', () => {
    const r = report(MD, []).find(x => x.id === 17);
    assert.match(r.protected[0], /QF sign-in/);
  });
});

describe('nextOrder and filedThisWeek', () => {
  it('gives one after the highest order label', () => {
    assert.equal(
      nextOrder([
        {labels: [{name: 'order:34'}, {name: 'scoped'}]},
        {labels: ['order:9']},
      ]),
      35,
    );
    assert.equal(nextOrder([]), 1);
  });
  it('counts only the issues of this lane in the last 7 days', () => {
    const now = new Date('2026-11-30T12:00:00Z');
    const issues = [
      {body: `x ${MARKER}`, createdAt: '2026-11-29T00:00:00Z'},
      {body: `x ${MARKER}`, createdAt: '2026-11-01T00:00:00Z'},
      {body: 'x', createdAt: '2026-11-29T00:00:00Z'},
    ];
    assert.equal(filedThisWeek(issues, now), 1);
  });
});

describe('fileProblems', () => {
  const now = new Date('2026-11-30T12:00:00Z');
  it('lets a valid block for a free row go', () => {
    assert.deepEqual(
      fileProblems({td: 10, check: checkScope(scopeBody()), issues: [], now}),
      [],
    );
  });
  it('refuses a block whose Source names another row', () => {
    const p = fileProblems({
      td: 11,
      check: checkScope(scopeBody()),
      issues: [],
      now,
    });
    assert.match(p.join(), /does not name TECH_DEBT #11/);
  });
  it('refuses a row that already has a scoped issue', () => {
    const p = fileProblems({
      td: 10,
      check: checkScope(scopeBody()),
      issues: [{number: 900, body: 'Source: TECH_DEBT #10'}],
      now,
    });
    assert.match(p.join(), /already has the scoped issue #900/);
  });
  it('refuses an invalid block', () => {
    const p = fileProblems({
      td: 10,
      check: checkScope(scopeBody().replace('Size: S', 'Size: L')),
      issues: [],
      now,
    });
    assert.match(p.join(), /not valid/);
  });
  it(`refuses at the cap of ${MAX_PER_WEEK} in 7 days`, () => {
    const issues = Array.from({length: MAX_PER_WEEK}, (_, i) => ({
      number: i + 1,
      body: `Source: issue #1 ${MARKER}`,
      createdAt: '2026-11-29T00:00:00Z',
    }));
    const p = fileProblems({
      td: 10,
      check: checkScope(scopeBody()),
      issues,
      now,
    });
    assert.match(p.join(), /cap 10/);
  });
});

describe('the real TECH_DEBT.md', () => {
  it('parses, and each row gets a class', () => {
    const md = readFileSync(join(ROOT, 'TECH_DEBT.md'), 'utf8');
    const rows = report(md, [], {all: true});
    assert.ok(rows.length > 20, `only ${rows.length} rows`);
    for (const r of rows) assert.ok([1, 2, 3, 'resolved'].includes(r.cls));
  });
});
