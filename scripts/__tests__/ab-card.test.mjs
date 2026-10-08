#!/usr/bin/env node
// @ai
//
// scripts/__tests__/ab-card.test.mjs
// ----------------------------------
// Pure-function tests for scripts/lib/ab-card.mjs.
//
// Run:  node --test scripts/__tests__/ab-card.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {
  AB_ROW_CAP,
  MIN_ENROLLED_TO_JUDGE,
  abConfig,
  abQueries,
  buildAbModel,
  renderAbCard,
} from '../lib/ab-card.mjs';

const CFG = {
  active: true,
  build: 2027,
  sentryRelease: 'com.qariah.app@3.2.1+2027',
  abTest: {flag: 'nonblocking_splash_v2', posthogFlagId: 914347},
};

// [distinct_id, enrolled, arm, anr, fallback, stalled, opened, past_splash]
const ROWS = [
  ['t1', 1, 'treatment', 0, 0, 1, 1, 1],
  ['t2', 1, 'treatment', 1, 1, 0, 1, 1],
  ['c1', 1, 'control', 1, 0, 1, 1, 1],
  ['e1', 1, '', 0, 0, 1, 1, 0],
  // Not enrolled, but `control` is every such device's default: it must NOT
  // count as control (the 2026-10-06 "56 control, 1 treatment" mistake).
  ['n1', 0, 'control', 1, 0, 0, 1, 1],
  ['n2', 0, 'control', 0, 0, 0, 1, 0],
  ['n3', 0, '', 0, 0, 0, 0, 0],
];
// [arm, anr_devices, ran_devices, exits]
const PROC = [
  ['control', 2, 3, 7],
  ['treatment', 0, 1, 4],
];

describe('abConfig', () => {
  it('reads the build and the flag from the rollout JSON', () => {
    assert.deepEqual(abConfig(CFG), {
      build: '2027',
      flag: 'nonblocking_splash_v2',
      flagId: 914347,
      sentryRelease: 'com.qariah.app@3.2.1+2027',
      minEnrolled: MIN_ENROLLED_TO_JUDGE,
    });
  });
  it('returns null when the rollout is not active', () => {
    assert.equal(abConfig({...CFG, active: false}), null);
    assert.equal(abConfig(null), null);
  });
  it('returns null when the flag or the build is missing', () => {
    assert.equal(abConfig({...CFG, abTest: undefined}), null);
    assert.equal(abConfig({...CFG, abTest: {}}), null);
    assert.equal(abConfig({...CFG, build: undefined}), null);
  });
  it('honours a configured minimum', () => {
    const c = {...CFG, abTest: {...CFG.abTest, minEnrolledToJudge: 5}};
    assert.equal(abConfig(c).minEnrolled, 5);
  });
});

describe('abQueries', () => {
  const q = abQueries(abConfig(CFG));
  it('scopes both queries to the configured build and excludes the lab', () => {
    for (const sql of [q.perDevice, q.perProcessArm]) {
      assert.match(sql, /properties\.\$app_build = '2027'/);
      assert.match(sql, /\$device_name NOT IN/);
      assert.match(sql, new RegExp(`LIMIT ${AB_ROW_CAP}`));
    }
  });
  it('reads the raw flag value and the configured flag key', () => {
    assert.match(q.perDevice, /JSONExtractString\(properties, 'value'\)/);
    assert.match(q.perDevice, /\$feature_flag = 'nonblocking_splash_v2'/);
  });
  it('follows plan Q1/Q2: boot_risk, prev_process_known, uniq(uuid)', () => {
    assert.match(q.perProcessArm, /properties\.boot_risk = true/);
    assert.match(q.perProcessArm, /prev_process_known = true/);
    assert.match(q.perProcessArm, /uniqIf\(uuid/);
  });
  it('quotes a hostile flag key', () => {
    const sql = abQueries({build: '2027', flag: "x' OR 1=1 --"}).perDevice;
    assert.match(sql, /'x'' OR 1=1 --'/);
  });
});

describe('buildAbModel', () => {
  const m = buildAbModel(ROWS, PROC);
  it('counts arms over enrolled devices only', () => {
    assert.equal(m.users, 7);
    assert.equal(m.enrolled, 4);
    assert.equal(m.groups.treatment.devices, 2);
    assert.equal(m.groups.control.devices, 1);
    assert.equal(m.groups.noArm.devices, 1);
    assert.equal(m.groups.notEnrolled.devices, 3);
  });
  it('counts problems per group', () => {
    assert.deepEqual(m.groups.treatment, {
      devices: 2,
      anr: 1,
      fallback: 1,
      stalled: 1,
      noBoot: 0,
    });
    assert.equal(m.groups.notEnrolled.anr, 1);
    // Opened and never past splash; a device that never opened is not a stall.
    assert.equal(m.groups.notEnrolled.noBoot, 1);
    assert.equal(m.groups.noArm.noBoot, 1);
  });
  it('keeps the arm-of-the-dead-process rows', () => {
    assert.deepEqual(m.byProcessArm.control, {anr: 2, ran: 3, exits: 7});
    assert.deepEqual(m.byProcessArm.treatment, {anr: 0, ran: 1, exits: 4});
  });
  it('accepts PostHog boolean shapes', () => {
    const b = buildAbModel([['x', true, 'control', 'true', false, 0, 1, 1]]);
    assert.equal(b.groups.control.devices, 1);
    assert.equal(b.groups.control.anr, 1);
  });
});

describe('renderAbCard', () => {
  const ab = abConfig(CFG);
  const model = {
    ab,
    ...buildAbModel(ROWS, PROC),
    sentry: {
      onBuild: [
        {id: 'QARIAHV2-58', users: 1},
        {id: 'QARIAHV2-19', users: 6},
      ],
      firstSeen: [{id: 'QARIAHV2-58', users: 1}],
    },
  };
  const text = renderAbCard(model).join('\n');

  it('fits the phone width', () => {
    for (const l of text.split('\n')) assert.ok(l.length <= 44, l);
  });
  it('prints the split with not-enrolled on its own line', () => {
    assert.match(text, /Users on build\s+7/);
    assert.match(text, /^ {2}enrolled\s+4$/m);
    assert.match(text, /^ {4}treatment\s+2$/m);
    assert.match(text, /^ {4}control\s+1$/m);
    assert.match(text, /^ {2}not enrolled\s+3$/m);
  });
  it('marks a small sample as too few to judge', () => {
    assert.match(text, /TOO FEW to judge: 4 enrolled, need 30/);
    const big = renderAbCard({...model, enrolled: 30}).join('\n');
    assert.doesNotMatch(big, /TOO FEW/);
  });
  it('prints Q1 with its Q2 denominator, and 0 rather than nothing', () => {
    assert.match(text, /treatment\s+0 of 1\s+4/);
    assert.match(text, /control\s+2 of 3\s+7/);
    const none = renderAbCard({...model, byProcessArm: {}}).join('\n');
    assert.match(none, /treatment\s+0 of 0\s+0/);
  });
  it('never prints a percentage', () => {
    assert.doesNotMatch(text, /%/);
  });
  it('labels splash_stalled as measurement and Sentry as per build', () => {
    assert.match(text, /measurement/);
    assert.match(text, /cannot split them by arm/);
    assert.match(text, /QARIAHV2-58 · 1 user$/m);
  });
  it('prints none when no fatal is first seen on the build', () => {
    const t = renderAbCard({
      ...model,
      sentry: {onBuild: [], firstSeen: []},
    }).join('\n');
    assert.match(t, /issues on build\s+0/);
    assert.match(t, /^ {4}none$/m);
  });
  it('prints one unavailable line on an error', () => {
    const t = renderAbCard({ab, error: 'PostHog 500'});
    assert.deepEqual(t, [
      'A/B · nonblocking_splash_v2 · Android 2027',
      '  unavailable (PostHog 500)',
    ]);
  });
});
