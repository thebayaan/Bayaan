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
  collectAbModel,
  eventFacts,
  isPostHogBusy,
  judgeFirstSeen,
  renderAbCard,
  retryBusy,
  stopVerdict,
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
      baseSha: null,
      buildSha: null,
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

// The 2027 diff (beb35bb3...b5b032f9), abridged.
const CHANGED = [
  'app/_layout.tsx',
  'modules/qariah-boot-splash/android/src/main/java/expo/modules/qariahbootsplash/QariahBootSplashModule.kt',
  'services/bootSplash/bootSplashExperiment.ts',
  'utils/bootSplash.ts',
];

describe('judgeFirstSeen (stop condition new-crash-class-on-2027)', () => {
  it('passes a crash in a file 2027 did not change (QARIAHV2-58)', () => {
    const v = judgeFirstSeen(
      {inAppFiles: ['/components/browse/BrowseReciters.tsx']},
      CHANGED,
    );
    assert.equal(v.fromBuild, false);
    assert.match(v.reason, /unchanged BrowseReciters\.tsx/);
  });
  it('passes a background ANR (QARIAHV2-52)', () => {
    const v = judgeFirstSeen({anr: true, background: true}, CHANGED);
    assert.equal(v.fromBuild, false);
  });
  it('fails a crash in a file 2027 changed, JS path or Kotlin file name', () => {
    assert.equal(
      judgeFirstSeen({inAppFiles: ['app:///utils/bootSplash.ts']}, CHANGED)
        .fromBuild,
      true,
    );
    assert.equal(
      judgeFirstSeen({inAppFiles: ['QariahBootSplashModule.kt']}, CHANGED)
        .fromBuild,
      true,
    );
  });
  it('fails an ANR the user saw, even in unchanged code', () => {
    const v = judgeFirstSeen(
      {anr: true, background: false, inAppFiles: ['/app/old.tsx']},
      CHANGED,
    );
    assert.equal(v.fromBuild, true);
  });
  it('a background ANR in changed code still fails', () => {
    const v = judgeFirstSeen(
      {anr: true, background: true, inAppFiles: ['/app/_layout.tsx']},
      CHANGED,
    );
    assert.equal(v.fromBuild, true);
  });
  it('unknown is never a pass: no app frame, or no diff', () => {
    assert.equal(judgeFirstSeen({inAppFiles: []}, CHANGED).fromBuild, null);
    assert.equal(
      judgeFirstSeen({inAppFiles: ['/components/x.tsx']}, null).fromBuild,
      null,
    );
    const v = stopVerdict([
      {verdict: {fromBuild: false}},
      {verdict: {fromBuild: null}},
    ]);
    assert.deepEqual(v, {pass: false, against: 1, total: 2});
  });
});

describe('eventFacts', () => {
  it('reads the ANR kind and the in-app frame files', () => {
    const f = eventFacts({
      entries: [
        {
          type: 'exception',
          data: {
            values: [
              {
                type: 'ApplicationNotResponding',
                value: 'Background ANR',
                stacktrace: {
                  frames: [
                    {inApp: false, filename: 'Looper.java'},
                    {inApp: true, filename: 'MainActivity.kt'},
                  ],
                },
              },
            ],
          },
        },
      ],
    });
    assert.deepEqual(f, {
      anr: true,
      background: true,
      inAppFiles: ['MainActivity.kt'],
    });
  });
});

describe('renderAbCard with verdicts', () => {
  const ab = abConfig(CFG);
  const base = {ab, ...buildAbModel(ROWS, PROC)};
  it('prints each verdict and PASS when none is from the build', () => {
    const t = renderAbCard({
      ...base,
      sentry: {
        onBuild: [],
        firstSeen: [
          {
            id: 'QARIAHV2-58',
            users: 1,
            verdict: {fromBuild: false, reason: 'unchanged BrowseReciters.tsx'},
          },
        ],
      },
    });
    for (const l of t) assert.ok(l.length <= 44, l);
    const text = t.join('\n');
    assert.match(text, /not 2027 · unchanged BrowseReciters\.tsx/);
    assert.match(text, /new crash class: PASS \(0 of 1 from 2027\)/);
  });
  it('prints FAIL when one is from the build or unknown', () => {
    const text = renderAbCard({
      ...base,
      sentry: {
        onBuild: [],
        firstSeen: [
          {id: 'A', users: 1, verdict: {fromBuild: true, reason: 'x'}},
          {id: 'B', users: 1, verdict: {fromBuild: null, reason: 'y'}},
        ],
      },
    }).join('\n');
    assert.match(text, /new crash class: FAIL \(2 of 2 from 2027\)/);
  });
});

describe('PostHog busy retry', () => {
  it('knows 503 and 504 as busy, and nothing else', () => {
    assert.ok(isPostHogBusy(new Error('PostHog 503: too busy')));
    assert.ok(isPostHogBusy(new Error('PostHog 504: max execution time')));
    assert.ok(!isPostHogBusy(new Error('PostHog 500')));
  });
  it('retries a busy query once, after the pause', async () => {
    let calls = 0;
    let slept = 0;
    const out = await retryBusy(
      async () => {
        calls++;
        if (calls === 1) throw new Error('PostHog 504: busy');
        return 'ok';
      },
      {waitMs: 5, sleep: async ms => (slept = ms)},
    );
    assert.equal(out, 'ok');
    assert.equal(calls, 2);
    assert.equal(slept, 5);
  });
  it('collectAbModel survives one busy answer and judges the issues', async () => {
    let n = 0;
    const m = await collectAbModel(abConfig({...CFG, sha: 'b5b032f9'}), {
      hogql: async () => {
        n++;
        if (n === 1) throw new Error('PostHog 504: busy');
        return [];
      },
      sentry: {},
      changedFiles: () => CHANGED,
      retry: {waitMs: 0, sleep: async () => {}},
    });
    assert.equal(m.error, undefined);
    assert.equal(m.users, 0);
  });
});
