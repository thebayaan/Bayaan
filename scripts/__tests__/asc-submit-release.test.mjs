#!/usr/bin/env node
// @ai
//
// scripts/__tests__/asc-submit-release.test.mjs
// ---------------------------------------------
// The plan of `asc-submit-release.mjs` (Graph v2 W4, D5). The tests give the
// library a fake App Store Connect that keeps state, so a write changes the
// next read. No test uses the network.
//
// Run:  node --test scripts/__tests__/asc-submit-release.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {
  EXIT,
  compareVersions,
  parseCli,
  planRelease,
  readSnapshot,
  runSubmit,
  summary,
  whatsNewError,
} from '../lib/asc-submit-release.mjs';

const SCRIPT = fileURLToPath(
  new URL('../asc-submit-release.mjs', import.meta.url),
);
const BUNDLE = 'com.qariah.app';
const APP = '1594917787';
const PASS = async () => ({exitCode: 0, lines: ['OK: phased release']});

/** A fake App Store Connect. `get` and `send` act on `db`. */
function fakeAsc({
  builds = [
    {
      id: 'b4644',
      version: '4644',
      state: 'VALID',
      expired: false,
      train: '3.2.5',
    },
  ],
  versions = [
    {
      id: 'v324',
      versionString: '3.2.4',
      state: 'READY_FOR_SALE',
      releaseType: 'AFTER_APPROVAL',
    },
  ],
  submissions = [],
  locales = ['en-US', 'ar-SA'],
  failOn = null,
} = {}) {
  const db = {
    builds,
    versions: versions.map(v => ({
      buildId: null,
      phased: null,
      locs: [],
      ...v,
    })),
    submissions,
    calls: [],
    seq: 0,
    failOn,
  };
  const err = (status, msg) => Object.assign(new Error(msg), {status});
  const ver = id => db.versions.find(v => v.id === id);
  const get = async path => {
    db.calls.push(`GET ${path}`);
    const [p, q = ''] = path.split('?');
    let m;
    if (p === '/v1/apps') {
      return {
        data: [
          {id: `${APP}9`, attributes: {bundleId: `${BUNDLE}.beta`}},
          {id: APP, attributes: {bundleId: BUNDLE}},
        ],
      };
    }
    if (p === '/v1/builds') {
      const n = new URLSearchParams(q).get('filter[version]');
      const hits = db.builds.filter(b => b.version === n);
      return {
        data: hits.map(b => ({
          id: b.id,
          type: 'builds',
          attributes: {
            version: b.version,
            processingState: b.state,
            expired: b.expired,
          },
          relationships: {
            preReleaseVersion: {
              data: {type: 'preReleaseVersions', id: `pre-${b.train}`},
            },
          },
        })),
        included: [...new Set(hits.map(b => b.train))].map(t => ({
          type: 'preReleaseVersions',
          id: `pre-${t}`,
          attributes: {version: t, platform: 'IOS'},
        })),
      };
    }
    if ((m = p.match(/^\/v1\/apps\/(\w+)\/appStoreVersions$/))) {
      return {
        data: [...db.versions].reverse().map(v => ({
          id: v.id,
          attributes: {
            versionString: v.versionString,
            appStoreState: v.state,
            releaseType: v.releaseType,
          },
        })),
        links: {},
      };
    }
    if ((m = p.match(/^\/v1\/appStoreVersions\/([^/]+)\/build$/))) {
      const v = ver(m[1]);
      return {data: v.buildId ? {type: 'builds', id: v.buildId} : null};
    }
    if (
      (m = p.match(
        /^\/v1\/appStoreVersions\/([^/]+)\/appStoreVersionPhasedRelease$/,
      ))
    ) {
      const v = ver(m[1]);
      if (!v.phased) throw err(404, 'ASC 404');
      return {
        data: {
          id: v.phased.id,
          attributes: {phasedReleaseState: v.phased.state},
        },
      };
    }
    if (
      (m = p.match(
        /^\/v1\/appStoreVersions\/([^/]+)\/appStoreVersionLocalizations$/,
      ))
    ) {
      return {
        data: ver(m[1]).locs.map(l => ({
          id: l.id,
          attributes: {locale: l.locale, whatsNew: l.whatsNew},
        })),
      };
    }
    if (p === '/v1/reviewSubmissions') {
      return {
        data: db.submissions.map(s => ({
          id: s.id,
          attributes: {state: s.state},
        })),
      };
    }
    if ((m = p.match(/^\/v1\/reviewSubmissions\/([^/]+)\/items$/))) {
      const s = db.submissions.find(x => x.id === m[1]);
      return {
        data: s.items.map(i => ({
          id: i.id,
          attributes: {state: i.state},
          relationships: {
            appStoreVersion: {
              data: i.versionId
                ? {type: 'appStoreVersions', id: i.versionId}
                : null,
            },
          },
        })),
      };
    }
    throw err(404, `fake has no GET ${path}`);
  };
  const send = async (method, path, body) => {
    db.calls.push(`${method} ${path}`);
    if (db.failOn && path.startsWith(db.failOn))
      throw err(409, `ASC 409 on ${path}`);
    const id = () => `id${++db.seq}`;
    let m;
    if (method === 'POST' && path === '/v1/appStoreVersions') {
      const a = body.data.attributes;
      const v = {
        id: id(),
        versionString: a.versionString,
        state: 'PREPARE_FOR_SUBMISSION',
        releaseType: a.releaseType,
        buildId: body.data.relationships.build.data.id,
        phased: null,
        locs: locales.map((locale, i) => ({
          id: `loc${i}-${db.seq}`,
          locale,
          whatsNew: 'old text',
        })),
      };
      db.versions.push(v);
      return {data: {id: v.id}};
    }
    if (
      method === 'PATCH' &&
      (m = path.match(
        /^\/v1\/appStoreVersions\/([^/]+)\/relationships\/build$/,
      ))
    ) {
      ver(m[1]).buildId = body.data.id;
      return {};
    }
    if (
      method === 'PATCH' &&
      (m = path.match(/^\/v1\/appStoreVersions\/([^/]+)$/))
    ) {
      Object.assign(ver(m[1]), body.data.attributes);
      return {};
    }
    if (
      method === 'PATCH' &&
      (m = path.match(/^\/v1\/appStoreVersionLocalizations\/([^/]+)$/))
    ) {
      for (const v of db.versions)
        for (const l of v.locs)
          if (l.id === m[1]) l.whatsNew = body.data.attributes.whatsNew;
      return {};
    }
    if (method === 'POST' && path === '/v1/appStoreVersionPhasedReleases') {
      ver(body.data.relationships.appStoreVersion.data.id).phased = {
        id: id(),
        state: 'INACTIVE',
      };
      return {};
    }
    if (method === 'POST' && path === '/v1/reviewSubmissions') {
      db.submissions.push({id: id(), state: 'READY_FOR_REVIEW', items: []});
      return {};
    }
    if (method === 'POST' && path === '/v1/reviewSubmissionItems') {
      const r = body.data.relationships;
      db.submissions
        .find(s => s.id === r.reviewSubmission.data.id)
        .items.push({
          id: id(),
          state: 'READY_FOR_REVIEW',
          versionId: r.appStoreVersion.data.id,
        });
      return {};
    }
    if (
      method === 'PATCH' &&
      (m = path.match(/^\/v1\/reviewSubmissions\/([^/]+)$/))
    ) {
      const s = db.submissions.find(x => x.id === m[1]);
      s.state = 'WAITING_FOR_REVIEW';
      for (const i of s.items) ver(i.versionId).state = 'WAITING_FOR_REVIEW';
      return {};
    }
    throw err(400, `fake has no ${method} ${path}`);
  };
  return {db, get, send};
}

const run = (asc, extra = {}) =>
  runSubmit({
    get: asc.get,
    send: asc.send,
    gate: PASS,
    bundleId: BUNDLE,
    build: '4644',
    ...extra,
  });
const writes = db => db.calls.filter(c => !c.startsWith('GET '));
const plan = async (asc, opts = {}) =>
  planRelease(
    await readSnapshot(asc.get, {bundleId: BUNDLE, build: '4644', ...opts}),
    {build: '4644', ...opts},
  );

describe('parseCli', () => {
  it('reads the flags', () => {
    const c = parseCli([
      '--build=4644',
      '--version=3.2.5',
      '--whats-new-file=n.txt',
      '--apply',
      '--json',
    ]);
    assert.equal(c.error, null);
    assert.deepEqual(
      [c.build, c.version, c.whatsNewFile, c.apply, c.json],
      ['4644', '3.2.5', 'n.txt', true, true],
    );
  });
  it('refuses a missing or bad build, a bad version, an unknown flag', () => {
    for (const argv of [
      [],
      ['--build=abc'],
      ['--build=1', '--version=v3'],
      ['--build=1', '--prod'],
      ['4644'],
    ]) {
      assert.match(parseCli(argv).error, /usage/, argv.join(' '));
    }
  });
  it('needs --whats-new-file with --apply', () => {
    assert.match(parseCli(['--build=1', '--apply']).error, /whats-new-file/);
  });
});

describe('helpers', () => {
  it('compares versions by number', () => {
    assert.ok(compareVersions('3.2.10', '3.2.9') > 0);
    assert.equal(compareVersions('3.2', '3.2.0'), 0);
    assert.ok(compareVersions('3.2.4', '3.2.5') < 0);
  });
  it("checks the What's New text", () => {
    assert.match(whatsNewError('  '), /empty/);
    assert.match(whatsNewError('x'.repeat(4001)), /4000/);
    assert.equal(whatsNewError('Fixes.'), null);
  });
});

describe('planRelease: refusals', () => {
  const rule = async (asc, opts) => (await plan(asc, opts)).refusal?.rule;

  it('refuses a build that is not there', async () => {
    assert.equal(await rule(fakeAsc({builds: []})), 'build-not-found');
  });
  it('refuses a build that is not VALID, or has expired', async () => {
    assert.equal(
      await rule(
        fakeAsc({
          builds: [
            {id: 'b', version: '4644', state: 'PROCESSING', train: '3.2.5'},
          ],
        }),
      ),
      'build-not-valid',
    );
    assert.equal(
      await rule(
        fakeAsc({
          builds: [
            {
              id: 'b',
              version: '4644',
              state: 'VALID',
              expired: true,
              train: '3.2.5',
            },
          ],
        }),
      ),
      'build-expired',
    );
  });
  it('refuses a --version that does not match the build', async () => {
    assert.equal(await rule(fakeAsc(), {version: '3.3.0'}), 'version-mismatch');
  });
  it('refuses when another version waits for review or release', async () => {
    for (const state of [
      'WAITING_FOR_REVIEW',
      'IN_REVIEW',
      'PENDING_DEVELOPER_RELEASE',
    ]) {
      const asc = fakeAsc({
        versions: [
          {id: 'v324', versionString: '3.2.4', state: 'READY_FOR_SALE'},
          {id: 'v330', versionString: '3.3.0', state},
        ],
      });
      assert.equal(await rule(asc), 'other-version-in-review', state);
    }
  });
  it('refuses a version that is not higher than the live version', async () => {
    const asc = fakeAsc({
      versions: [{id: 'v325', versionString: '3.2.5', state: 'READY_FOR_SALE'}],
    });
    assert.equal(await rule(asc), 'not-higher-than-live');
    const asc2 = fakeAsc({
      versions: [{id: 'v326', versionString: '3.2.6', state: 'READY_FOR_SALE'}],
    });
    assert.equal(await rule(asc2), 'not-higher-than-live');
  });
  it('refuses when another version is open', async () => {
    const asc = fakeAsc({
      versions: [
        {id: 'v324', versionString: '3.2.4', state: 'READY_FOR_SALE'},
        {id: 'v330', versionString: '3.3.0', state: 'PREPARE_FOR_SUBMISSION'},
      ],
    });
    assert.equal(await rule(asc), 'other-version-open');
  });
  it('refuses a draft review submission that holds other items', async () => {
    const asc = fakeAsc({
      submissions: [
        {
          id: 's1',
          state: 'READY_FOR_REVIEW',
          items: [{id: 'i1', state: 'READY_FOR_REVIEW', versionId: null}],
        },
      ],
    });
    assert.equal(await rule(asc), 'draft-has-other-items');
  });
  it('refuses a rejected version', async () => {
    const asc = fakeAsc({
      versions: [
        {id: 'v324', versionString: '3.2.4', state: 'READY_FOR_SALE'},
        {
          id: 'v325',
          versionString: '3.2.5',
          state: 'REJECTED',
          buildId: 'b4644',
        },
      ],
    });
    assert.equal(await rule(asc), 'version-state');
  });
});

describe('planRelease: the plan', () => {
  it('plans each step for a new version, in order', async () => {
    const p = await plan(fakeAsc());
    assert.equal(p.refusal, null);
    assert.equal(p.target.versionString, '3.2.5');
    assert.deepEqual(
      p.steps.filter(s => s.status === 'todo').map(s => s.id),
      [
        'create-version',
        'whats-new',
        'phased-release',
        'phased-gate',
        'create-review-submission',
        'add-review-item',
        'submit',
      ],
    );
    const create = p.steps[0];
    assert.equal(create.body.data.attributes.releaseType, 'AFTER_APPROVAL');
    assert.equal(create.body.data.attributes.platform, 'IOS');
    assert.equal(create.body.data.relationships.build.data.id, 'b4644');
    assert.equal(create.body.data.relationships.app.data.id, APP);
  });
  it('reuses an empty draft review submission', async () => {
    const p = await plan(
      fakeAsc({
        submissions: [{id: 's9', state: 'READY_FOR_REVIEW', items: []}],
      }),
    );
    const st = Object.fromEntries(p.steps.map(s => [s.id, s.status]));
    assert.equal(st['create-review-submission'], 'done');
    assert.equal(
      p.steps.find(s => s.id === 'submit').path,
      '/v1/reviewSubmissions/s9',
    );
  });
  it('attaches the build and sets the release type on an existing version', async () => {
    const asc = fakeAsc({
      versions: [
        {id: 'v324', versionString: '3.2.4', state: 'READY_FOR_SALE'},
        {
          id: 'v325',
          versionString: '3.2.5',
          state: 'PREPARE_FOR_SUBMISSION',
          releaseType: 'MANUAL',
          buildId: 'old',
        },
      ],
    });
    asc.db.versions[1].locs = [{id: 'L1', locale: 'en-US', whatsNew: null}];
    const p = await plan(asc);
    const todo = p.steps.filter(s => s.status === 'todo').map(s => s.id);
    assert.deepEqual(todo.slice(0, 4), [
      'release-type',
      'attach-build',
      'whats-new:en-US',
      'phased-release',
    ]);
    assert.deepEqual(p.steps.find(s => s.id === 'attach-build').body, {
      data: {type: 'builds', id: 'b4644'},
    });
  });
});

describe('runSubmit', () => {
  it('a dry run writes nothing', async () => {
    const asc = fakeAsc();
    const r = await run(asc);
    assert.equal(r.exitCode, EXIT.OK);
    assert.deepEqual(writes(asc.db), []);
  });

  it('--apply runs the whole plan in order, and the version waits for review', async () => {
    const asc = fakeAsc();
    const r = await run(asc, {apply: true, whatsNew: 'Fixes.'});
    assert.equal(r.exitCode, EXIT.OK);
    assert.deepEqual(
      writes(asc.db).map(c => c.replace(/\/[^/]*\d[^/]*$/, '/:id')),
      [
        'POST /v1/appStoreVersions',
        'PATCH /v1/appStoreVersionLocalizations/:id',
        'PATCH /v1/appStoreVersionLocalizations/:id',
        'POST /v1/appStoreVersionPhasedReleases',
        'POST /v1/reviewSubmissions',
        'POST /v1/reviewSubmissionItems',
        'PATCH /v1/reviewSubmissions/:id',
      ],
    );
    const v = asc.db.versions.find(x => x.versionString === '3.2.5');
    assert.equal(v.state, 'WAITING_FOR_REVIEW');
    assert.ok(v.phased);
    assert.ok(v.locs.every(l => l.whatsNew === 'Fixes.'));
  });

  it('a second run after a partial run skips the done steps', async () => {
    const asc = fakeAsc({failOn: '/v1/reviewSubmissionItems'});
    await assert.rejects(run(asc, {apply: true, whatsNew: 'Fixes.'}), e => {
      assert.match(e.message, /409/);
      assert.ok(e.partial.done.includes('phased-release'));
      return true;
    });
    asc.db.failOn = null;
    asc.db.calls.length = 0;
    const r = await run(asc, {apply: true, whatsNew: 'Fixes.'});
    assert.equal(r.exitCode, EXIT.OK);
    assert.deepEqual(r.done, ['add-review-item', 'submit']);
  });

  it('a run after a full run writes nothing', async () => {
    const asc = fakeAsc();
    await run(asc, {apply: true, whatsNew: 'Fixes.'});
    asc.db.calls.length = 0;
    const r = await run(asc, {apply: true, whatsNew: 'Fixes.'});
    assert.equal(r.exitCode, EXIT.OK);
    assert.deepEqual(writes(asc.db), []);
    assert.ok(r.plan.steps.every(s => s.status === 'done'));
  });

  it('refuses the submit when the phased-release check refuses (exit 3)', async () => {
    const asc = fakeAsc();
    const r = await run(asc, {
      apply: true,
      whatsNew: 'Fixes.',
      gate: async () => ({exitCode: 1, lines: ['REFUSED: no phased release']}),
    });
    assert.equal(r.exitCode, EXIT.REFUSED);
    assert.equal(r.refusal.rule, 'phased-release-required');
    assert.ok(!writes(asc.db).some(c => c.includes('reviewSubmission')));
  });

  it('a check that did not run is an API error (exit 1), never a pass', async () => {
    const asc = fakeAsc();
    const r = await run(asc, {
      apply: true,
      whatsNew: 'Fixes.',
      gate: async () => ({
        exitCode: 2,
        lines: ['the check did not run: HTTP 500'],
      }),
    });
    assert.equal(r.exitCode, EXIT.API);
    assert.ok(!writes(asc.db).some(c => c.includes('reviewSubmission')));
  });

  it('a refusal is exit 3 and writes nothing', async () => {
    const asc = fakeAsc({builds: []});
    const r = await run(asc, {apply: true, whatsNew: 'x'});
    assert.equal(r.exitCode, EXIT.REFUSED);
    assert.deepEqual(writes(asc.db), []);
  });

  it('the summary is one line of JSON', async () => {
    const r = await run(fakeAsc());
    const line = summary(r, {build: '4644', apply: false});
    assert.ok(!line.includes('\n'));
    const j = JSON.parse(line);
    assert.equal(j.mode, 'dry-run');
    assert.equal(j.version, '3.2.5');
    assert.equal(j.exit, 0);
  });
});

describe('the script', () => {
  it('exits 2 on a usage error, before any request', () => {
    const r = spawnSync(process.execPath, [SCRIPT, '--build=abc'], {
      encoding: 'utf8',
    });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /usage/);
  });
  it('exits 2 when --apply has no --whats-new-file', () => {
    const r = spawnSync(process.execPath, [SCRIPT, '--build=4644', '--apply'], {
      encoding: 'utf8',
    });
    assert.equal(r.status, 2);
  });
});
