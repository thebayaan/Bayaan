#!/usr/bin/env node
// @ai
//
// scripts/__tests__/posthog-triage-lab.test.mjs
// ---------------------------------------------
// node:test suite for the lab exclusion of the PostHog triage bot
// (scripts/posthog-triage.mjs + scripts/lib/lab-exclusion.mjs).
// GitHub #854: posthog-triage filed "playback_started / app_opened dropped 62%
// on 3.2.5". 35 of the 49 openers were our own test devices, and the Galaxy
// A10s (`SM-A107F`) was not in the lab list.
//
// The suite runs the real posthog-triage.mjs in a child process with --dry-run.
// It gets a stub `fetch` (a --import preload) and a stub `gh` program, so the
// test calls neither PostHog nor GitHub. The stub holds rows for each device.
// It drops the lab rows only when the query carries `labExclusionSQL()`.
//
// Run:  node --test scripts/__tests__/posthog-triage-lab.test.mjs

import {describe, it, before, after} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {chmodSync, mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {delimiter, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {LAB_EXACT, isLabDevice} from '../lib/lab-exclusion.mjs';

const SCRIPT = fileURLToPath(new URL('../posthog-triage.mjs', import.meta.url));
const LAB_LIB = pathToFileURL(
  fileURLToPath(new URL('../lib/lab-exclusion.mjs', import.meta.url)),
).href;

// [device, version, app_opened users, playback_started users]
const BASELINE = ['SM-S918B', '3.2.1', 2407, 1492];
const LAB_ROWS = [
  ['Pixel 3', '3.2.5', 20, 6],
  ['SM-A107F', '3.2.5', 30, 0],
  ['OnePlus8Pro', '3.2.5', 7, 0],
];
// Lab runs only: 14 real openers, too few to judge.
const LAB_ONLY_DROP = [BASELINE, ...LAB_ROWS, ['iPhone16,1', '3.2.5', 14, 5]];
// A real drop: 60 real openers, 6 of them played.
const REAL_DROP = [BASELINE, ...LAB_ROWS, ['iPhone16,1', '3.2.5', 60, 6]];

describe('the lab list', () => {
  it('names the Galaxy A10s test phone', () => {
    assert.ok(LAB_EXACT.includes('SM-A107F'));
    assert.equal(isLabDevice('SM-A107F'), true);
  });
  it('matches the exact model only', () => {
    assert.equal(isLabDevice('SM-A107M'), false);
    assert.equal(isLabDevice('SM-A105F'), false);
  });
});

describe('posthog-triage.mjs --dry-run with lab devices in the data', () => {
  let dir;
  const run = data => {
    const env = {
      ...process.env,
      PATH: `${dir}${delimiter}${process.env.PATH}`,
      POSTHOG_PERSONAL_API_TOKEN: 'stub',
      POSTHOG_PROJECT_ID: '1',
      POSTHOG_HOST: 'https://posthog.test',
      GH_REPO: 'example/repo',
      STUB_ROWS: JSON.stringify(data),
    };
    delete env.GITHUB_OUTPUT;
    delete env.NODE_OPTIONS;
    const r = spawnSync(
      process.execPath,
      ['--import', join(dir, 'fetch-stub.mjs'), SCRIPT, '--dry-run'],
      {encoding: 'utf8', env},
    );
    assert.equal(r.status, 0, r.stderr + r.stdout);
    return r.stdout;
  };

  before(() => {
    dir = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'ph-lab-test-'));
    writeFileSync(
      join(dir, 'fetch-stub.mjs'),
      `import {isLabDevice, labExclusionSQL} from ${JSON.stringify(LAB_LIB)};
const data = JSON.parse(process.env.STUB_ROWS);
const ok = body => ({ok: true, status: 200, json: async () => body, text: async () => JSON.stringify(body)});
globalThis.fetch = async (url, init = {}) => {
  const p = new URL(String(url)).pathname;
  if (p.includes('/feature_flags/')) return ok({key: 'diagnostics_mode', active: true, filters: {groups: [{rollout_percentage: 20}]}});
  if (!p.endsWith('/query/')) return {ok: false, status: 404, json: async () => ({}), text: async () => 'stub 404'};
  const q = JSON.parse(init.body).query.query;
  // The fault-event queries: no fault in this data.
  if (!q.includes('GROUP BY ver, event')) return ok({results: []});
  const people = q.includes(labExclusionSQL());
  const by = {};
  for (const [device, ver, opened, played] of data) {
    if (people && isLabDevice(device)) continue;
    const v = (by[ver] ||= {app_opened: 0, playback_started: 0});
    v.app_opened += opened;
    v.playback_started += played;
  }
  const results = [];
  for (const [ver, v] of Object.entries(by))
    for (const [event, users] of Object.entries(v)) results.push([ver, event, users]);
  return ok({results});
};
`,
    );
    writeFileSync(
      join(dir, 'gh'),
      "#!/usr/bin/env node\nprocess.stdout.write('[]');\n",
    );
    chmodSync(join(dir, 'gh'), 0o755);
  });
  after(() => rmSync(dir, {recursive: true, force: true}));

  it('files no issue for a drop that only lab devices make', () => {
    const out = run(LAB_ONLY_DROP);
    assert.match(out, /candidate=3\.2\.5 \(app_opened users=14\)/);
    assert.doesNotMatch(out, /WOULD FILE/);
    assert.match(out, /would file 0/);
  });

  it('still files a drop that real users make', () => {
    const out = run(REAL_DROP);
    assert.match(out, /candidate=3\.2\.5 \(app_opened users=60\)/);
    assert.match(
      out,
      /WOULD FILE: \[PostHog\].*playback_started \/ app_opened/,
    );
  });
});
