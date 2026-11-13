#!/usr/bin/env node
// @ai
//
// scripts/__tests__/pump-experiment.test.mjs
// ------------------------------------------
// Pure-function tests for scripts/lib/pump-experiment.mjs.
//
// Run:  node --test scripts/__tests__/pump-experiment.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {
  compareArms,
  compareProportions,
  compareRates,
  FIRST_PUMP_BUILD,
  normalCdf,
  PUMP_FLAG_KEY,
  renderReport,
  rowsToSplits,
  splitQuery,
} from '../lib/pump-experiment.mjs';

const LAB = '(1 = 1)';

describe('splitQuery', () => {
  it('splits by the flag value, on Android builds with the pump only', () => {
    const q = splitQuery({labSQL: LAB});
    assert.match(q, new RegExp(`\\$feature/${PUMP_FLAG_KEY}`));
    assert.match(q, /properties\.\$os_name = 'Android'/);
    assert.match(
      q,
      new RegExp(`toInt\\(properties\\.\\$app_build\\) >= ${FIRST_PUMP_BUILD}`),
    );
    assert.match(q, /prev_exit_reason = 'anr'/);
    assert.match(q, /event = 'app_return_slow'/);
    assert.match(q, /toDateTime\('2026-11-13 00:00:00'\)/);
    assert.ok(q.includes(LAB));
  });

  it('splits by the pump state on request', () => {
    const q = splitQuery({by: 'state', since: '2026-11-20', labSQL: LAB});
    assert.match(q, /properties\.mount_pump/);
    assert.doesNotMatch(q, /\$feature\//);
    assert.match(q, /2026-11-20 00:00:00/);
  });

  it('refuses a malformed date and a missing lab filter', () => {
    assert.throws(
      () => splitQuery({since: "2026-11-13'; DROP", labSQL: LAB}),
      /YYYY-MM-DD/,
    );
    assert.throws(() => splitQuery({}), /labSQL/);
  });

  it('is the first build of the PR #867 merge', () => {
    assert.equal(FIRST_PUMP_BUILD, 4552);
  });
});

describe('rowsToSplits', () => {
  it('names the columns and keeps a missing quantile as null', () => {
    const [s] = rowsToSplits([['treatment', '3', 4, 10, 1, 2, null, 1900]]);
    assert.deepEqual(s, {
      split: 'treatment',
      persons: 3,
      person_days: 4,
      cold_starts: 10,
      anr_exits: 1,
      slow_returns: 2,
      slow_p50_ms: null,
      slow_p90_ms: 1900,
    });
  });
});

describe('the statistics', () => {
  it('normalCdf matches the table', () => {
    assert.ok(Math.abs(normalCdf(0) - 0.5) < 1e-7);
    assert.ok(Math.abs(normalCdf(1.96) - 0.975) < 1e-4);
    assert.ok(Math.abs(normalCdf(-1.96) - 0.025) < 1e-4);
  });

  it('compareProportions gives the known z test', () => {
    // 10/1000 against 30/1000: pooled p 0.02, z = -3.194, p = 0.0014.
    const r = compareProportions(10, 1000, 30, 1000);
    assert.ok(Math.abs(r.diff + 0.02) < 1e-12);
    assert.ok(Math.abs(r.p - 0.0014) < 2e-4);
    assert.ok(r.high < 0);
    assert.equal(compareProportions(1, 0, 1, 10), null);
  });

  it('compareRates gives the ratio and a log interval', () => {
    const r = compareRates(20, 100, 40, 100);
    assert.ok(Math.abs(r.ratio - 0.5) < 1e-12);
    assert.ok(r.low < 0.5 && r.high > 0.5 && r.high < 1);
    assert.equal(compareRates(0, 100, 4, 100), null);
  });
});

const arm = (split, cold, anr, days, slow) => ({
  split,
  persons: days,
  person_days: days,
  cold_starts: cold,
  anr_exits: anr,
  slow_returns: slow,
  slow_p50_ms: 1800,
  slow_p90_ms: 2600,
});

describe('compareArms', () => {
  it('waits for both arms', () => {
    assert.equal(
      compareArms([arm('control', 900, 20, 400, 30)]).verdict,
      'not enough data',
    );
  });

  it('waits for enough cold starts and ANR exits', () => {
    const r = compareArms([
      arm('treatment', 100, 1, 50, 3),
      arm('control', 100, 2, 50, 6),
    ]);
    assert.equal(r.verdict, 'not enough data');
    assert.match(r.reason, /now 100 and 100; 3/);
  });

  it('says lower when the whole interval is below control', () => {
    const r = compareArms([
      arm('treatment', 5000, 10, 2000, 40),
      arm('control', 5000, 60, 2000, 160),
    ]);
    assert.equal(r.verdict, 'measured');
    assert.equal(r.anrDirection, 'lower');
    assert.equal(r.slowDirection, 'lower');
  });

  it('says no clear difference when the interval holds zero', () => {
    const r = compareArms([
      arm('treatment', 1000, 15, 500, 50),
      arm('control', 1000, 16, 500, 52),
    ]);
    assert.equal(r.anrDirection, 'no clear difference');
    assert.equal(r.slowDirection, 'no clear difference');
  });
});

describe('renderReport', () => {
  it('says when the kill switch is engaged', () => {
    const lines = renderReport({
      since: '2026-11-13',
      arms: [],
      states: [],
      comparison: {
        verdict: 'not enough data',
        reason: 'an arm has no events yet',
      },
      flag: {active: false, variants: []},
    });
    assert.ok(lines.some(l => /kill switch engaged/.test(l)));
    assert.ok(lines.some(l => l === '(no events yet)'));
  });

  it('prints the two arms and the comparison', () => {
    const arms = [
      arm('control', 5000, 60, 2000, 160),
      arm('treatment', 5000, 10, 2000, 40),
    ];
    const lines = renderReport({
      since: '2026-11-13',
      arms,
      states: arms,
      comparison: compareArms(arms),
      flag: {
        active: true,
        variants: [
          {key: 'control', rollout_percentage: 50},
          {key: 'treatment', rollout_percentage: 50},
        ],
      },
    });
    assert.ok(lines.some(l => /control 50%, treatment 50%/.test(l)));
    assert.ok(lines.some(l => /^treatment\s+2000/.test(l)));
    assert.ok(
      lines.some(l =>
        /ANR exits per cold start: 0\.20% against 1\.20%/.test(l),
      ),
    );
    assert.ok(lines.some(l => /ratio 0\.25/.test(l)));
  });
});
