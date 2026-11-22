// @ai
//
// scripts/__tests__/sentry-signal.test.mjs
// ----------------------------------------
// Tests for scripts/lib/sentry-signal.mjs: the fold token, the current-build
// check, and the NOT_PLANNED reopen rule.
//
// Run:  node --test scripts/__tests__/sentry-signal.test.mjs
// Or:   npm run test:scripts

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {
  currentReleases,
  firingOnCurrent,
  normalizeHead,
  shouldReopenNotPlanned,
  signalToken,
  stillFiringMarker,
} from '../lib/sentry-signal.mjs';

const NAMED = ['splash-hide-timeout', 'playback-killed-in-background'];
const hay = i =>
  [i.title, i.culprit, i.metadata?.value, i.metadata?.type]
    .filter(Boolean)
    .join(' ')
    .toLowerCase();
const tok = i => signalToken(i, NAMED, hay(i));

describe('signalToken', () => {
  it('folds a named signal on its name, whatever the culprit', () => {
    const a = {title: 'splash-hide-timeout', culprit: 'setTimeout$argument_0'};
    const b = {title: 'splash-hide-timeout', culprit: 'useEffect$argument_0'};
    assert.equal(tok(a), 'splash-hide-timeout');
    assert.equal(tok(a), tok(b));
  });

  it('does NOT fold two different JS Errors (the type:Error bug)', () => {
    const a = {
      metadata: {type: 'Error', value: 'Maximum update depth exceeded.'},
      culprit: 'getRootForUpdatedFiber(react-native/Libraries)',
    };
    const b = {
      metadata: {type: 'Error', value: 'Unable to open URL: https://x'},
      culprit: '',
    };
    assert.notEqual(tok(a), tok(b));
  });

  it('folds the same error that differs only in per-event parts', () => {
    const a = {
      metadata: {type: 'Error', value: 'QF /feed?ref=56:15 failed: 503'},
      culprit: 'listByAyah(services/qf)',
    };
    const b = {
      metadata: {type: 'Error', value: 'QF /feed?ref=2:194 failed: 503'},
      culprit: 'listByAyah(services/qf)',
    };
    assert.equal(tok(a), tok(b));
  });

  it('folds ANRs that Sentry split by stack into one signal', () => {
    const a = {
      metadata: {type: 'ApplicationNotResponding', value: 'ANR'},
      culprit: 'syscall',
    };
    const b = {
      metadata: {type: 'ApplicationNotResponding', value: 'ANR'},
      culprit: 'art::DumpNativeStack',
    };
    const c = {
      metadata: {type: 'ApplicationNotResponding', value: 'Background ANR'},
      culprit: 'syscall',
    };
    assert.equal(tok(a), tok(b));
    assert.notEqual(tok(a), tok(c));
  });

  it('normalizes hashes, addresses and long numbers', () => {
    assert.equal(
      normalizeHead(
        'save “e1f8a4870ae10db09f0305aad494a402” at 0x108f13630 code 12345',
      ),
      'save “_” at 0x_ code _',
    );
  });
});

const NOW = Date.parse('2026-11-22T12:00:00Z');
const day = n => new Date(NOW - n * 864e5).toISOString();

describe('currentReleases', () => {
  const releases = [
    {version: 'com.qariah.app@3.2.5+4920', dateCreated: day(1)},
    {version: 'com.qariah.app@3.2.4+3774', dateCreated: day(14.5)},
    {version: 'com.qariah.app@3.2.3+3763', dateCreated: day(20)},
    {version: 'com.qariah.app@3.2.1+1718', dateCreated: day(90)},
  ];
  it('keeps the production builds and the recent releases', () => {
    const c = currentReleases({
      releases,
      productionBuilds: [3774, 3763],
      nowMs: NOW,
    });
    assert.deepEqual([...c].sort(), [
      'com.qariah.app@3.2.3+3763',
      'com.qariah.app@3.2.4+3774',
      'com.qariah.app@3.2.5+4920',
    ]);
  });
});

describe('firingOnCurrent', () => {
  const current = new Set([
    'com.qariah.app@3.2.4+3774',
    'com.qariah.app@3.2.5+4920',
  ]);
  it('sums the recent events on current builds, newest build first', () => {
    const f = firingOnCurrent(
      [
        {value: 'com.qariah.app@3.2.4+3774', count: 288, lastSeen: day(0.5)},
        {value: 'com.qariah.app@3.2.5+4920', count: 4, lastSeen: day(1)},
        {value: 'com.qariah.app@3.2.1+1718', count: 900, lastSeen: day(0.1)},
      ],
      current,
      {nowMs: NOW},
    );
    assert.equal(f.count, 292);
    assert.equal(f.newest, 'com.qariah.app@3.2.5+4920');
  });
  it('ignores a current build that went quiet', () => {
    const f = firingOnCurrent(
      [{value: 'com.qariah.app@3.2.4+3774', count: 5, lastSeen: day(20)}],
      current,
      {nowMs: NOW},
    );
    assert.equal(f.count, 0);
    assert.equal(f.newest, null);
  });
  it('makes one marker for each group and build', () => {
    assert.equal(
      stillFiringMarker('QARIAHV2-6Q', 'com.qariah.app@3.2.5+4920'),
      'sentry-still-firing:QARIAHV2-6Q@com.qariah.app@3.2.5+4920',
    );
  });
});

describe('shouldReopenNotPlanned', () => {
  const closedAtMs = Date.parse('2026-07-12T20:00:00Z');
  it('reopens when a build first seen after the close sends it', () => {
    const r = shouldReopenNotPlanned({
      closedAtMs,
      lastSeenMs: NOW,
      tagValues: [
        {value: 'com.qariah.app@3.2.0+1717', firstSeen: '2026-07-01T00:00:00Z'},
        {value: 'com.qariah.app@3.2.4+3774', firstSeen: '2026-11-08T00:00:00Z'},
      ],
    });
    assert.equal(r.reopen, true);
    assert.deepEqual(r.releases, ['com.qariah.app@3.2.4+3774']);
  });
  it('stays closed when only the builds of the close send it', () => {
    const r = shouldReopenNotPlanned({
      closedAtMs,
      lastSeenMs: NOW,
      tagValues: [
        {value: 'com.qariah.app@3.2.0+1717', firstSeen: '2026-07-01T00:00:00Z'},
      ],
    });
    assert.deepEqual(r, {reopen: false, reason: 'old-builds-only'});
  });
  it('stays closed when nothing came after the close', () => {
    const r = shouldReopenNotPlanned({
      closedAtMs,
      lastSeenMs: closedAtMs + 1000,
    });
    assert.equal(r.reason, 'not-recurred');
  });
});
