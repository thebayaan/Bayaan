#!/usr/bin/env node
// @ai
//
// scripts/__tests__/debug-id-lookup.test.mjs
// Run:  node --test scripts/__tests__/debug-id-lookup.test.mjs
//
// The PostHog query matches the Debug ID as distinct_id OR as the debug_id
// property (a build that registers debug_id as a super property sends events
// under PostHog's own distinct_id: the old query found 0 of 400+ events). The
// build check uses this device's own events, never an issue's latest release.

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {dirname, join} from 'node:path';
import {
  buildMismatch,
  buildNumber,
  deviceBuild,
  posthogEventsQuery,
} from '../debug-id-lookup.mjs';

const ID = 'f29d69c3-2f33-4314-a1b1-2e15964f19e7';
const SCRIPT = join(
  dirname(fileURLToPath(import.meta.url)),
  '..',
  'debug-id-lookup.mjs',
);

describe('posthogEventsQuery', () => {
  it('matches distinct_id OR properties.debug_id', () => {
    const q = posthogEventsQuery(ID, 'timestamp > now() - interval 7 day');
    assert.match(
      q,
      new RegExp(
        `\\(distinct_id = '${ID}' OR properties\\.debug_id = '${ID}'\\)`,
      ),
    );
    assert.match(q, /AND timestamp > now\(\) - interval 7 day/);
  });

  it('reads the newest events first, so the last build and faults are current', () => {
    assert.match(posthogEventsQuery(ID, 'true'), /ORDER BY timestamp DESC/);
  });

  it('keeps no quote or other SQL text from the id', () => {
    const q = posthogEventsQuery(`${ID}' OR 1=1 --`, 'true');
    assert.ok(!q.includes('1=1'));
    assert.ok(!q.includes("' OR 1"));
  });
});

describe('buildNumber', () => {
  it('reads the build of a release string', () => {
    assert.equal(buildNumber('com.qariah.app@3.2.4+3774'), '3774');
    assert.equal(buildNumber('3774'), '3774');
    assert.equal(buildNumber(4552), '4552');
    assert.equal(buildNumber(null), null);
    assert.equal(buildNumber('3.2.4'), null);
  });
});

describe('deviceBuild', () => {
  it('takes the newest PostHog event of this device', () => {
    const events = [
      {ts: '2026-11-21T10:00:00Z', build: '3772'},
      {ts: '2026-11-22T07:38:00Z', build: '3774'},
      {ts: '2026-11-20T10:00:00Z', build: '3700'},
    ];
    assert.equal(deviceBuild(events, []), '3774');
  });

  it("falls back to this device's newest Sentry event, not an issue's latest release", () => {
    const sentry = [
      {ts: '2026-11-10T00:00:00Z', release: 'com.qariah.app@3.2.3+3772'},
      {ts: '2026-11-21T00:00:00Z', release: 'com.qariah.app@3.2.4+3774'},
    ];
    assert.equal(deviceBuild([], sentry), '3774');
    assert.equal(deviceBuild([{ts: 'x', build: null}], []), null);
  });
});

describe('buildMismatch', () => {
  it('flags only a real difference', () => {
    assert.deepEqual(buildMismatch('3772', '3774'), {
      reported: '3772',
      telemetry: '3774',
    });
    assert.equal(buildMismatch('3774', '3774'), null);
    assert.equal(buildMismatch(undefined, '3774'), null);
    assert.equal(buildMismatch('3774', null), null);
  });
});

describe('CLI', () => {
  it('an import runs no lookup; a bad id exits 2', () => {
    const r = spawnSync(process.execPath, [SCRIPT, 'not-a-uuid'], {
      encoding: 'utf8',
      env: {PATH: process.env.PATH},
    });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /usage: debug-id-lookup\.mjs/);
  });

  it('no credentials exits 2 before any network call', () => {
    const r = spawnSync(process.execPath, [SCRIPT, ID], {
      encoding: 'utf8',
      env: {PATH: process.env.PATH},
    });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /Need SENTRY_READ_TOKEN/);
  });
});
