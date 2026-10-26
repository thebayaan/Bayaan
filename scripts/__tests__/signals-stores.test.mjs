// Tests for the signals snapshot sections `stores`, `v1Backend` and `platforms`
// (planning/signals-phase1-design.md) and their helpers
// scripts/signals/lib/asc-reports.mjs and scripts/signals/lib/v1-db.mjs.
// Fixtures: scripts/__tests__/fixtures/signals/stores/.
// The repo's eslint config declares no Node globals; these are Node builtins.
/* global Buffer, structuredClone */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readdirSync, readFileSync, statSync} from 'node:fs';
import {dirname, join, relative} from 'node:path';
import {fileURLToPath} from 'node:url';
import {gzipSync} from 'node:zlib';
import {composeSchema, validateSnapshot} from '../signals/schema.mjs';
import {RULES} from '../signals/snapshot.mjs';
import {findSmallCells, SMALL} from '../signals/lib/rules.mjs';
import * as asc from '../signals/lib/asc-reports.mjs';
import * as v1db from '../signals/lib/v1-db.mjs';
import * as stores from '../signals/sections/stores.mjs';
import * as v1Backend from '../signals/sections/v1-backend.mjs';
import * as platforms from '../signals/sections/platforms.mjs';

const FIX = join(
  dirname(fileURLToPath(import.meta.url)),
  'fixtures/signals/stores',
);
const TO = '2026-10-19'; // dataThrough of the fixture runs

const envelope = sections => ({
  schemaVersion: 1,
  generatedAt: '2026-10-20T19:30:00.000Z',
  date: '2026-10-20',
  dataThrough: TO,
  asOf: '2026-10-20T18:00:00.000Z',
  tz: 'America/Los_Angeles',
  git: {sha: 'abc'},
  rules: RULES,
  sections,
});
const validate = (section, result) => {
  const schema = composeSchema([{name: section.name, schema: section.schema}]);
  const body = {
    status: result.status,
    source: result.source || 'test',
    ms: 1,
    data: result.data ?? null,
  };
  if (result.notes?.length) body.notes = result.notes;
  if (result.error) body.error = result.error;
  return validateSnapshot(envelope({[section.name]: body}), schema).errors;
};
const idx = (days, d) => days.indexOf(d);

// ---------------------------------------------------------------------------
// The fake signals bucket: every fixture .tsv under asc/ becomes a gzip
// object at <path>.csv.gz, as Phase 0 stores it.
// ---------------------------------------------------------------------------

function walk(dir) {
  return readdirSync(dir).flatMap(n => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
}
function fakeBucket(only = () => true) {
  const objects = new Map();
  for (const f of walk(join(FIX, 'asc'))) {
    const key = relative(FIX, f).replace(/\.tsv$/, '.csv.gz');
    if (only(key)) objects.set(key, gzipSync(readFileSync(f)));
  }
  const reads = [];
  return {
    reads,
    list: async prefix =>
      [...objects.keys()].filter(k => k.startsWith(prefix)).sort(),
    getBuffer: async key => {
      reads.push(key);
      return objects.get(key) ?? null;
    },
  };
}

// ---------------------------------------------------------------------------
// asc-reports.mjs
// ---------------------------------------------------------------------------

test('asc: parseKey reads the Phase 0 object key', () => {
  assert.deepEqual(
    asc.parseKey(
      'asc/app-sessions-standard/daily/2026-10-19/inst-1/seg-2.csv.gz',
    ),
    {
      slug: 'app-sessions-standard',
      granularity: 'daily',
      processingDate: '2026-10-19',
      instanceId: 'inst-1',
      segmentId: 'seg-2',
    },
  );
  assert.equal(asc.parseKey('snapshots/latest.json'), null);
});

test('asc: parseReport detects tab or comma, strips a BOM, and matches headers in any case', () => {
  const tsv = asc.parseReport(
    '﻿Date\tAPP VERSION\tSessions\tUnique  Devices\n2026-10-18\t3.2.1\t7\t5\n\n',
  );
  assert.deepEqual(tsv.headers, [
    'date',
    'app version',
    'sessions',
    'unique devices',
  ]);
  assert.deepEqual(tsv.rows, [
    {
      date: '2026-10-18',
      'app version': '3.2.1',
      sessions: '7',
      'unique devices': '5',
    },
  ]);
  const csv = asc.parseReport(
    'Date,App Name,Sessions\r\n2026-10-18,"Qariah, the app",9\r\n',
  );
  assert.deepEqual(csv.rows[0], {
    date: '2026-10-18',
    'app name': 'Qariah, the app',
    sessions: '9',
  });
  assert.equal(asc.detectDelimiter('a\tb,c\td'), '\t');
  assert.equal(asc.detectDelimiter('a,b,c'), ',');
  assert.deepEqual(asc.splitLine('a,"b ""q"" c",d', ','), [
    'a',
    'b "q" c',
    'd',
  ]);
  assert.deepEqual(asc.parseReport(''), {headers: [], rows: []});
});

test('asc: normDate, num, versionLine', () => {
  assert.equal(asc.normDate('2026-10-18'), '2026-10-18');
  assert.equal(asc.normDate('2026/10/18'), '2026-10-18');
  assert.equal(asc.normDate('10/8/2026'), '2026-10-08');
  assert.equal(asc.normDate('soon'), null);
  assert.equal(asc.num(''), 0);
  assert.equal(asc.num('1,234'), 1234);
  assert.throws(() => asc.num('n/a'));
  assert.equal(asc.versionLine('3.0.1'), 'v1');
  assert.equal(asc.versionLine('2.0'), 'v1');
  assert.equal(asc.versionLine('3.1.0'), 'v2');
  assert.equal(asc.versionLine('3.2.2'), 'v2');
  assert.equal(asc.versionLine(''), null);
  assert.equal(asc.versionLine('beta'), null);
});

test('asc: rowsByDate takes one instance per Date (newest processing date, then more rows, then id)', () => {
  const r = (date, v) => ({date, v});
  const byDate = asc.rowsByDate([
    {
      instanceId: 'b',
      processingDate: '2026-10-18',
      rows: [r('2026-10-16', 'old'), r('2026-10-17', 'old')],
    },
    {
      instanceId: 'a',
      processingDate: '2026-10-19',
      rows: [r('2026-10-17', 'a'), r('2026-10-17', 'a'), r('2026-10-18', 'a')],
    },
    {
      instanceId: 'c',
      processingDate: '2026-10-19',
      rows: [r('2026-10-17', 'c'), r('2026-10-18', 'c'), r('bad', 'c')],
    },
  ]);
  assert.deepEqual(
    byDate.get('2026-10-16').map(x => x.v),
    ['old'],
  ); // only one instance holds it
  assert.deepEqual(
    byDate.get('2026-10-17').map(x => x.v),
    ['a', 'a'],
  ); // same date: more rows wins
  assert.deepEqual(
    byDate.get('2026-10-18').map(x => x.v),
    ['c'],
  ); // tie on rows: the larger id
  assert.equal(byDate.size, 3);
});

test('asc: loadReport reads every segment of the instances in the window only', async () => {
  const b = fakeBucket();
  const got = await asc.loadReport(b, asc.SESSIONS_SLUG, {
    from: '2026-09-20',
    to: TO,
  });
  assert.equal(got.keys, 5);
  assert.equal(got.newestProcessingDate, '2026-10-19');
  assert.deepEqual(
    got.instances.map(i => i.instanceId),
    ['ongoing1018', 'ongoing1019', 'snapshot1019'],
  );
  assert.ok(
    !b.reads.some(k => k.includes('old0910')),
    'an instance older than the window is not downloaded',
  );
  assert.equal(got.instances[1].rows.length, 5); // two segments
  assert.ok(got.instances[2].rows.every(r => r.date >= '2026-09-20')); // 2026-09-01 dropped while parsing
  assert.ok(got.headers.includes('unique devices'));
});

// ---------------------------------------------------------------------------
// stores — iOS
// ---------------------------------------------------------------------------

const iosCtx = bucket => ({
  dataThrough: TO,
  env: {},
  bucket: async () => bucket,
});

test('stores iOS: fixture reports → devices and sessions per day, de-duplicated', async () => {
  const part = await stores.iosPart(iosCtx(fakeBucket()));
  assert.equal(part.status, 'ok');
  assert.equal(part.days.length, 30);
  assert.equal(part.days[29], TO);
  assert.equal(part.dataThrough, '2026-10-18');
  const at = d => idx(part.days, d);
  // 2026-10-15: snapshot only
  assert.deepEqual(
    [part.v2Devices[at('2026-10-15')], part.v1Devices[at('2026-10-15')]],
    [22, 9],
  );
  assert.deepEqual(
    [part.v2Sessions[at('2026-10-15')], part.v1Sessions[at('2026-10-15')]],
    [60, 15],
  );
  // 2026-10-16: the snapshot (processed 10-19) replaces ongoing1018 (processed 10-18)
  assert.deepEqual(
    [part.v2Devices[at('2026-10-16')], part.v1Devices[at('2026-10-16')]],
    [21, 0],
  );
  // 2026-10-17: ongoing1019 (3 rows over 2 segments) wins over the snapshot (2 rows)
  assert.equal(part.v2Devices[at('2026-10-17')], 36);
  assert.equal(part.v2Sessions[at('2026-10-17')], 90);
  assert.equal(part.v1Devices[at('2026-10-17')], SMALL); // 3 devices
  assert.equal(part.v1Sessions[at('2026-10-17')], SMALL); // sessions of 3 devices
  assert.deepEqual(part.topVersions[at('2026-10-17')], [
    {version: '3.2.1', devices: 30, sessions: 80},
    {version: '3.2.2', devices: 6, sessions: 10},
    {version: '3.0.1', devices: SMALL, sessions: SMALL},
  ]);
  // 2026-10-18: two instances with the same rows → counted once, not twice
  assert.deepEqual(
    [part.v2Devices[at('2026-10-18')], part.v1Devices[at('2026-10-18')]],
    [25, 7],
  );
  // no data → null, never 0
  assert.equal(part.v2Devices[at(TO)], null);
  assert.equal(part.v1Sessions[at('2026-09-25')], null);
  assert.deepEqual(part.topVersions[at(TO)], []);
  // installs
  assert.equal(part.installsStatus, 'ok');
  assert.deepEqual(
    ['installs', 'firstTimeInstalls', 'manualUpdates', 'deletions'].map(
      k => part[k][at('2026-10-18')],
    ),
    [17, 12, 40, SMALL],
  );
  assert.deepEqual(
    ['installs', 'firstTimeInstalls', 'manualUpdates', 'deletions'].map(
      k => part[k][at('2026-10-17')],
    ),
    [8, 8, 0, 6], // event and download type match in any case
  );
  assert.equal(part.installs[at(TO)], null);
});

test('stores iOS: not_configured without a bucket, pending without reports, error when the copy stopped', async () => {
  const nc = await stores.iosPart({
    dataThrough: TO,
    env: {SIGNALS_R2_BUCKET: 'x'},
    bucket: async () => null,
  });
  assert.equal(nc.status, 'not_configured');
  assert.match(nc.note, /SIGNALS_R2_ACCOUNT_ID/);
  assert.doesNotMatch(nc.note, /SIGNALS_R2_BUCKET/);
  const empty = {list: async () => [], getBuffer: async () => null};
  assert.equal((await stores.iosPart(iosCtx(empty))).status, 'pending');
  const stale = await stores.iosPart(
    iosCtx(fakeBucket(k => k.includes('old0910'))),
  );
  assert.equal(stale.status, 'error');
  assert.match(stale.note, /newest: 2026-09-10/);
  const noInstalls = await stores.iosPart(
    iosCtx(fakeBucket(k => k.includes('sessions'))),
  );
  assert.equal(noInstalls.status, 'ok');
  assert.equal(noInstalls.installsStatus, 'pending');
  assert.equal(noInstalls.installs, undefined);
});

test('stores iOS: a missing column is an error that names it', async () => {
  const bad = gzipSync('Date\tApp Version\tSessions\n2026-10-18\t3.2.1\t9\n');
  const b = {
    list: async p =>
      p.includes('sessions')
        ? ['asc/app-sessions-standard/daily/2026-10-19/i1/s1.csv.gz']
        : [],
    getBuffer: async () => bad,
  };
  await assert.rejects(stores.iosPart(iosCtx(b)), /unique devices/);
  const r = await stores.collect({
    ...iosCtx(b),
    playToken: async () => {
      throw Object.assign(new Error('no sa'), {code: 'no-service-account'});
    },
  });
  assert.equal(r.status, 'error');
  assert.match(r.error, /iOS: error .*unique devices/);
});

// ---------------------------------------------------------------------------
// stores — Android
// ---------------------------------------------------------------------------

const PLAY = JSON.parse(readFileSync(join(FIX, 'play-pages.json'), 'utf8'));

function fakeFetch({
  meta = PLAY.meta,
  pages = PLAY.pages,
  failFirstWith = null,
} = {}) {
  const calls = [];
  let failed = false;
  const fetchImpl = async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    calls.push({url, method: opts.method || 'GET', body});
    const json = async () => {
      if (!body) return meta;
      if (failFirstWith && !failed) {
        failed = true;
        return {
          error: {
            code: 400,
            message: failFirstWith,
            status: 'INVALID_ARGUMENT',
          },
        };
      }
      return body.pageToken === 'page-2' ? pages[1] : pages[0];
    };
    return {json};
  };
  return {calls, fetchImpl};
}

test('stores Android: Play pages → v1/v2 users per day, top versionCodes, null for no row', async () => {
  const f = fakeFetch();
  const got = await stores.fetchPlayDaily({
    token: 't',
    from: '2026-09-20',
    to: TO,
    pkg: 'com.example',
    fetchImpl: f.fetchImpl,
  });
  // clamped to Play's freshness (end 2026-10-18, exclusive), and both pages read
  const posts = f.calls.filter(c => c.method === 'POST');
  assert.equal(posts.length, 2);
  assert.deepEqual(posts[0].body.timelineSpec.endTime, {
    year: 2026,
    month: 10,
    day: 18,
  });
  assert.deepEqual(posts[0].body.dimensions, ['versionCode']);
  assert.equal(posts[1].body.pageToken, 'page-2');
  assert.equal(got.publishedThrough, '2026-10-17');
  assert.equal(got.timeZone, 'America/Los_Angeles');

  const part = stores.shapeAndroid(got, TO);
  const at = d => idx(part.days, d);
  assert.equal(part.days[0], '2026-09-20');
  assert.equal(part.dataThrough, '2026-10-17');
  assert.deepEqual([part.v1Users[0], part.v2Users[0]], [300, 200]);
  assert.deepEqual(
    [part.v1Users[at('2026-10-01')], part.v2Users[at('2026-10-01')]],
    [50, 203],
  );
  assert.deepEqual(part.topVersionCodes[at('2026-10-01')], [
    {versionCode: 1717, users: 200},
    {versionCode: 35, users: 50},
    {versionCode: 2027, users: SMALL},
  ]);
  assert.deepEqual(
    [part.v1Users[at('2026-10-17')], part.v2Users[at('2026-10-17')]],
    [null, 184],
  );
  assert.deepEqual(
    [part.v1Users[at('2026-09-21')], part.v2Users[at('2026-09-21')]],
    [null, null],
  ); // a gap
  assert.deepEqual([part.v1Users[at(TO)], part.v2Users[at(TO)]], [null, null]); // not published yet
  assert.equal(part.v1Users.includes(900), false); // a row before the window is dropped
});

test('stores Android: clamps to the freshness in an error, and maps a missing service account', async () => {
  const f = fakeFetch({
    meta: {},
    failFirstWith:
      "'timeline_spec.end_date' field should be at most the current freshness 2026-10-16 00:00",
  });
  const got = await stores.fetchPlayDaily({
    token: 't',
    from: '2026-09-20',
    to: TO,
    fetchImpl: f.fetchImpl,
  });
  const posts = f.calls.filter(c => c.method === 'POST');
  assert.deepEqual(posts[0].body.timelineSpec.endTime, {
    year: 2026,
    month: 10,
    day: 20,
  });
  assert.deepEqual(posts[1].body.timelineSpec.endTime, {
    year: 2026,
    month: 10,
    day: 16,
  });
  assert.equal(got.publishedThrough, '2026-10-15');

  const bad = fakeFetch({
    meta: {},
    failFirstWith: 'The caller does not have permission',
  });
  await assert.rejects(
    stores.fetchPlayDaily({
      token: 't',
      from: '2026-09-20',
      to: TO,
      fetchImpl: bad.fetchImpl,
    }),
    /permission/,
  );

  const noSa = await stores.androidPart({
    dataThrough: TO,
    env: {},
    playToken: async () => {
      throw Object.assign(new Error('x'), {code: 'no-service-account'});
    },
  });
  assert.equal(noSa.status, 'not_configured');
  assert.match(noSa.note, /GOOGLE_PLAY_SA_JSON/);
  const empty = await stores.androidPart(
    {dataThrough: TO, env: {}, playToken: async () => 't'},
    {fetchImpl: fakeFetch({pages: [{rows: []}, {rows: []}]}).fetchImpl},
  );
  assert.equal(empty.status, 'pending');
});

// ---------------------------------------------------------------------------
// stores — status and schema
// ---------------------------------------------------------------------------

test('stores: status ok / partial / pending / not_configured / error from the parts', () => {
  const ok = {status: 'ok'};
  assert.equal(stores.combine(ok, ok).status, 'ok');
  const p = stores.combine(ok, {status: 'pending', note: 'no report'});
  assert.equal(p.status, 'partial');
  assert.deepEqual(p.notes, ['iOS: pending (no report)']);
  assert.equal(
    stores.combine({status: 'not_configured'}, {status: 'pending'}).status,
    'pending',
  );
  assert.equal(
    stores.combine({status: 'not_configured'}, {status: 'not_configured'})
      .status,
    'not_configured',
  );
  const e = stores.combine(
    {status: 'error', note: 'boom'},
    {status: 'pending'},
  );
  assert.equal(e.status, 'error');
  assert.match(e.error, /Android: error \(boom\)/);
  assert.match(
    stores.combine(ok, {
      status: 'ok',
      installsStatus: 'pending',
      installsNote: 'later',
    }).notes[0],
    /iOS installs: pending/,
  );
});

test('stores: a full fixture run validates against the schema and holds no small cell', async () => {
  const f = fakeFetch();
  const ctx = {
    dataThrough: TO,
    env: {},
    bucket: async () => fakeBucket(),
    playToken: async () => 't',
  };
  const android = await stores.androidPart(ctx, {fetchImpl: f.fetchImpl});
  const ios = await stores.iosPart(ctx);
  const r = {source: 'test', ...stores.combine(android, ios)};
  assert.equal(r.status, 'ok');
  assert.deepEqual(validate(stores, r), []);
  assert.deepEqual(findSmallCells(r.data), []);
  assert.ok(Buffer.byteLength(JSON.stringify(r.data)) < 150_000);
  // partial and not_configured shapes validate too
  const partial = stores.combine(android, {
    status: 'not_configured',
    note: 'set SIGNALS_R2_ACCOUNT_ID',
  });
  assert.deepEqual(validate(stores, {source: 't', ...partial}), []);
  const none = stores.combine(
    {status: 'not_configured', note: 'x'},
    {status: 'pending', note: 'y'},
  );
  assert.deepEqual(validate(stores, {source: 't', ...none}), []);
  // a small cell cannot pass the schema
  const bad = structuredClone(r);
  bad.data.android.v2Users[0] = 3;
  assert.notDeepEqual(validate(stores, bad), []);
});

// ---------------------------------------------------------------------------
// v1-db.mjs — the guard
// ---------------------------------------------------------------------------

const READ_ROLE = [
  {
    resource: {db: 'qariah-prod', collection: ''},
    actions: [
      'changeStream',
      'collStats',
      'dbHash',
      'dbStats',
      'find',
      'killCursors',
      'listCollections',
      'listIndexes',
      'listSearchIndexes',
      'planCacheRead',
    ],
  },
  {resource: {cluster: true}, actions: ['listDatabases']},
];
const WRITE_ROLE = [
  ...READ_ROLE,
  {
    resource: {db: 'qariah-prod', collection: ''},
    actions: [
      'find',
      'insert',
      'update',
      'remove',
      'dropCollection',
      'createIndex',
      'killop',
      'changePassword',
    ],
  },
];
const status = (privileges, users = [{user: 'u', db: 'admin'}]) => ({
  ok: 1,
  authInfo: {
    authenticatedUsers: users,
    authenticatedUserPrivileges: privileges,
  },
});

test('v1-db: checkLogin passes the read role and refuses any write action', () => {
  assert.deepEqual(v1db.checkLogin(status(READ_ROLE)), {
    ok: true,
    writeActions: [],
  });
  const w = v1db.checkLogin(status(WRITE_ROLE));
  assert.equal(w.ok, false);
  assert.equal(w.reason, 'refused: the login can write (7 write actions)');
  // core writes are named first
  assert.deepEqual(w.writeActions, [
    'insert',
    'remove',
    'update',
    'createIndex',
    'dropCollection',
    'killop',
    'changePassword',
  ]);
  assert.equal(
    v1db.checkLogin(
      status([{resource: {anyResource: true}, actions: ['anyAction']}]),
    ).ok,
    false,
  );
  assert.equal(
    v1db.checkLogin(
      status([{resource: {db: 'x'}, actions: ['someFutureAction']}]),
    ).ok,
    false,
  ); // allow-list: unknown = write
  assert.match(
    v1db.checkLogin(status(READ_ROLE, [])).reason,
    /not authenticated/,
  );
  assert.match(
    v1db.checkLogin({ok: 1, authInfo: {authenticatedUsers: [{user: 'u'}]}})
      .reason,
    /privileges/,
  );
  assert.equal(v1db.checkLogin(undefined).ok, false);
});

test('v1-db: the local-dev override works only outside CI', () => {
  assert.equal(
    v1db.allowWriteLogin({V1_DB_ALLOW_WRITE_LOGIN: 'local-dev'}),
    true,
  );
  assert.equal(
    v1db.allowWriteLogin({
      V1_DB_ALLOW_WRITE_LOGIN: 'local-dev',
      GITHUB_ACTIONS: 'true',
    }),
    false,
  );
  assert.equal(
    v1db.allowWriteLogin({V1_DB_ALLOW_WRITE_LOGIN: 'local-dev', CI: 'true'}),
    false,
  );
  assert.equal(v1db.allowWriteLogin({V1_DB_ALLOW_WRITE_LOGIN: 'yes'}), false);
  assert.equal(v1db.allowWriteLogin({}), false);
});

test('v1-db: LA midnight, windows, db name, scrub and the pipeline guard', () => {
  assert.equal(
    v1db.laMidnightUtc('2026-10-17').toISOString(),
    '2026-10-17T07:00:00.000Z',
  ); // PDT
  assert.equal(
    v1db.laMidnightUtc('2026-12-01').toISOString(),
    '2026-12-01T08:00:00.000Z',
  ); // PST
  assert.equal(
    v1db.laMidnightUtc('2026-03-08').toISOString(),
    '2026-03-08T08:00:00.000Z',
  ); // DST starts at 02:00
  assert.equal(
    v1db.laMidnightUtc('2026-11-01').toISOString(),
    '2026-11-01T07:00:00.000Z',
  ); // DST ends at 02:00
  const w = v1db.laWindow('2026-10-17', 7);
  assert.deepEqual(
    [w.from, w.to, w.start.toISOString(), w.end.toISOString()],
    [
      '2026-10-11',
      '2026-10-17',
      '2026-10-11T07:00:00.000Z',
      '2026-10-18T07:00:00.000Z',
    ],
  );
  assert.equal(
    v1db.dbName('mongodb+srv://u:p@h.example.net/other-db?tls=true'),
    'other-db',
  );
  assert.equal(
    v1db.dbName('mongodb+srv://u:p@h.example.net/?tls=true', {}),
    'qariah-prod',
  );
  const url =
    'mongodb+srv://reader:s3cr%40t@db-one.abc123.mongo.example.com/qariah-prod?tls=true';
  const msg = v1db.scrubDb(
    'auth failed for reader with s3cr@t at db-one-node-2.abc123.mongo.example.com (10.1.2.3) url mongodb+srv://reader:s3cr%40t@db-one.abc123.mongo.example.com/x',
    url,
  );
  assert.doesNotMatch(msg, /reader|s3cr|abc123|10\.1\.2\.3/);
  assert.throws(
    () => v1db.assertReadPipeline([{$match: {}}, {$out: 'x'}]),
    /\$out/,
  );
  assert.throws(
    () => v1db.assertReadPipeline([{$merge: {into: 'x'}}]),
    /\$merge/,
  );
  assert.equal(v1db.playPipeline(w)[0].$match.created_at.$gte, w.start);
  assert.deepEqual(Object.keys(v1db.accountsFilter(w).$or[0]), ['updatedAt']);
  assert.deepEqual(Object.keys(v1db.accountsFilter(w).$or[1]), ['updated_at']);
  assert.equal(
    v1db.newestLaDate([
      null,
      '2026-09-30T11:27:24.696Z',
      new Date('2026-09-01'),
    ]),
    '2026-09-30',
  );
  assert.equal(v1db.newestLaDate([null, null]), null);
});

// ---------------------------------------------------------------------------
// v1Backend — collect with a fake driver
// ---------------------------------------------------------------------------

const ASOF = '2026-10-17';
// Daily rows as the pipeline returns them: unsorted, a gap on 10-14, a small
// day, and a row after dataThrough (today so far).
const DAILY_ROWS = [
  {_id: '2026-10-16', events: 260, ips: 51},
  {_id: '2026-10-12', events: 300, ips: 60},
  {_id: '2026-10-13', events: 3, ips: 2},
  {_id: '2026-10-15', events: 41, ips: 9},
  {_id: '2026-10-17', events: 199, ips: 40},
  {_id: '2026-10-18', events: 90, ips: 20},
];
function fakeMongo({privileges = READ_ROLE, users, daily = DAILY_ROWS} = {}) {
  const calls = [];
  const w7 = v1db.laWindow(ASOF, 7);
  const is7 = filterOrMatch =>
    JSON.stringify(filterOrMatch).includes(w7.start.toISOString());
  const app = {
    collection: name => ({
      countDocuments: async (filter, o) => {
        calls.push(['countDocuments', name, o?.maxTimeMS]);
        return is7(filter) ? 23 : 93;
      },
      aggregate: (pipeline, o) => {
        calls.push(['aggregate', name, o?.maxTimeMS]);
        const d7 = is7(pipeline[0]);
        const isDaily = !!pipeline[1]?.$group?._id?.day;
        const out = isDaily
          ? daily
          : name === 'recitationstatistics'
            ? [{_id: null, events: d7 ? 1797 : 8549, ips: d7 ? 390 : 1677}]
            : d7
              ? []
              : [{_id: null, added: 18, users: 3}];
        return {toArray: async () => out};
      },
      find: (filter, o) => {
        const field = Object.keys(filter)[0];
        calls.push(['find', name, o?.maxTimeMS, JSON.stringify(o.projection)]);
        const v = {
          created_at: new Date('2026-09-30T11:27:24Z'),
          createdAt: new Date('2026-10-07T20:12:27Z'),
        }[field];
        return {
          toArray: async () =>
            name === 'users' && field === 'createdAt' ? [] : [{[field]: v}],
        };
      },
    }),
  };
  const client = {
    db: n =>
      n === 'admin'
        ? {
            command: async c => {
              calls.push(['command', Object.keys(c).join(',')]);
              return status(privileges, users);
            },
          }
        : (calls.push(['db', n]), app),
    close: async () => calls.push(['close']),
  };
  return {calls, connect: async () => client};
}
const v1Ctx = env => ({dataThrough: ASOF, env});
const URL_ = 'mongodb+srv://reader:pw123456@db.example.net/qariah-prod';

test('v1Backend: not_configured without V1_DB_RO_URL', async () => {
  const r = await v1Backend.collect(v1Ctx({}));
  assert.equal(r.status, 'not_configured');
  assert.match(r.notes[0], /V1_DB_RO_URL/);
});

test('v1Backend: a login that can write is refused, and no query runs', async () => {
  const m = fakeMongo({privileges: WRITE_ROLE});
  const r = await v1Backend.collect(v1Ctx({V1_DB_RO_URL: URL_}), {
    connect: m.connect,
  });
  assert.equal(r.status, 'error');
  assert.equal(r.error, 'refused: the login can write (7 write actions)');
  assert.equal(r.data, null);
  assert.deepEqual(
    m.calls.map(c => c[0]),
    ['command', 'close'],
  );
  assert.equal(m.calls[0][1], 'connectionStatus,showPrivileges');
  assert.deepEqual(validate(v1Backend, r), []);
});

test('v1Backend: CI ignores the local-dev override; a laptop honours it', async () => {
  const ci = fakeMongo({privileges: WRITE_ROLE});
  const r = await v1Backend.collect(
    v1Ctx({
      V1_DB_RO_URL: URL_,
      V1_DB_ALLOW_WRITE_LOGIN: 'local-dev',
      GITHUB_ACTIONS: 'true',
    }),
    {connect: ci.connect},
  );
  assert.equal(r.status, 'error');
  assert.deepEqual(
    ci.calls.map(c => c[0]),
    ['command', 'close'],
  );

  const dev = fakeMongo({privileges: WRITE_ROLE});
  const d = await v1Backend.collect(
    v1Ctx({V1_DB_RO_URL: URL_, V1_DB_ALLOW_WRITE_LOGIN: 'local-dev'}),
    {connect: dev.connect},
  );
  assert.equal(d.status, 'ok');
  assert.match(d.notes[0], /local-dev override/);
  const ops = new Set(dev.calls.map(c => c[0]));
  assert.deepEqual([...ops].sort(), [
    'aggregate',
    'close',
    'command',
    'countDocuments',
    'db',
    'find',
  ]);
  assert.ok(
    dev.calls
      .filter(c => ['aggregate', 'countDocuments', 'find'].includes(c[0]))
      .every(c => c[2] === v1Backend.MAX_TIME_MS),
  );
});

test('v1Backend: a read-only login → counts for 7 and 30 days, small cells, schema', async () => {
  const m = fakeMongo();
  const r = await v1Backend.collect(v1Ctx({V1_DB_RO_URL: URL_}), {
    connect: m.connect,
  });
  assert.equal(r.status, 'ok');
  assert.deepEqual(r.notes, []);
  assert.deepEqual(r.data.d7, {
    days: 7,
    from: '2026-10-11',
    to: ASOF,
    playEvents: 1797,
    estDevices: 390,
    accountsUpdated: 23,
    favouritesAdded: 0,
    favouriteUsers: 0,
  });
  assert.deepEqual(r.data.d30, {
    days: 30,
    from: '2026-09-18',
    to: ASOF,
    playEvents: 8549,
    estDevices: 1677,
    accountsUpdated: 93,
    favouritesAdded: SMALL,
    favouriteUsers: SMALL,
  });
  assert.equal(r.data.newestSignup, '2026-09-30');
  assert.equal(r.data.newestFavourite, '2026-10-07');
  assert.deepEqual(r.data.daily, {
    from: '2026-10-12',
    to: ASOF,
    days: [
      '2026-10-12',
      '2026-10-13',
      '2026-10-14',
      '2026-10-15',
      '2026-10-16',
      '2026-10-17',
    ],
    playEvents: [300, SMALL, 0, 41, 260, 199],
    estDevices: [60, SMALL, 0, 9, 51, 40],
  });
  assert.ok(m.calls.some(c => c[0] === 'db' && c[1] === 'qariah-prod'));
  // a find reads one date field only, never a document
  for (const c of m.calls.filter(x => x[0] === 'find'))
    assert.match(c[3], /^\{"_id":0,"(created_at|createdAt)":1\}$/);
  assert.deepEqual(validate(v1Backend, r), []);
  assert.deepEqual(findSmallCells(r.data), []);
});

test('v1Backend: no daily rows → no daily series, and the file still validates', async () => {
  const m = fakeMongo({daily: []});
  const r = await v1Backend.collect(v1Ctx({V1_DB_RO_URL: URL_}), {
    connect: m.connect,
  });
  assert.equal(r.status, 'ok');
  assert.equal('daily' in r.data, false);
  assert.deepEqual(validate(v1Backend, r), []);
});

test('v1Backend: shapeDaily fills the gaps, keeps the small-cell rule, stops at dataThrough', () => {
  assert.equal(v1Backend.shapeDaily([], ASOF), null);
  assert.equal(
    v1Backend.shapeDaily([{_id: '2026-10-18', events: 5, ips: 5}], ASOF),
    null,
  );
  const d = v1Backend.shapeDaily(
    [
      {_id: '2026-10-15', events: 8, ips: 4},
      {_id: null, events: 99, ips: 9},
      {_id: '2026-10-17', events: 12, ips: 7},
    ],
    ASOF,
  );
  assert.deepEqual(d, {
    from: '2026-10-15',
    to: ASOF,
    days: ['2026-10-15', '2026-10-16', '2026-10-17'],
    // 8 reports from 4 IPs: the reports are small too
    playEvents: [SMALL, 0, 12],
    estDevices: [SMALL, 0, 7],
  });
  // the days cross the daylight-saving change and month ends without a gap
  const long = v1Backend.shapeDaily(
    [
      {_id: '2026-10-30', events: 10, ips: 6},
      {_id: '2026-11-03', events: 10, ips: 6},
    ],
    '2026-11-03',
  );
  assert.deepEqual(long.days, [
    '2026-10-30',
    '2026-10-31',
    '2026-11-01',
    '2026-11-02',
    '2026-11-03',
  ]);
});

test('v1Backend: the daily pipeline reads created_at and clientIp only, by LA day, and never writes', () => {
  const start = v1db.laMidnightUtc(v1Backend.DAILY_START);
  const end = v1db.laMidnightUtc('2026-10-18');
  const p = v1db.dailyPlayPipeline(start, end);
  assert.deepEqual(p[0], {$match: {created_at: {$gte: start, $lt: end}}});
  assert.equal(
    p[1].$group._id.day.$dateToString.timezone,
    'America/Los_Angeles',
  );
  assert.equal(p[1].$group._id.ip, '$clientIp');
  // field paths are the "$…" string values (a "$…" key is an operator)
  const fields = JSON.stringify(p)
    .match(/(?<=[:,[])"\$[\w.]+"(?!:)/g)
    .map(f => f.slice(2, -1));
  assert.deepEqual([...new Set(fields)].sort(), [
    '_id.day',
    '_id.ip',
    'clientIp',
    'created_at',
    'n',
  ]);
  assert.equal(v1db.assertReadPipeline(p), p);
});

test('v1Backend: a driver error is scrubbed of the login and the host', async () => {
  const r = await v1Backend.collect(v1Ctx({V1_DB_RO_URL: URL_}), {
    connect: async () => {
      throw new Error(
        `bad auth reader:pw123456 at shard-00.db.example.net from ${URL_}`,
      );
    },
  });
  assert.equal(r.status, 'error');
  assert.doesNotMatch(r.error, /reader|pw123456|db\.example\.net/);
});

// ---------------------------------------------------------------------------
// platforms
// ---------------------------------------------------------------------------

test('platforms: the installs query resolves each install once, by its first OS, lab excluded', () => {
  const q = platforms.installsQuery('2026-10-19');
  assert.match(q, /argMin\(properties\.\$os_name, timestamp\)/);
  assert.match(q, /GROUP BY person_id/);
  assert.match(q, /'iPadOS'/);
  assert.match(q, /properties\.\$device_name/); // labExclusionSQL
  assert.match(q, /<= toDate\('2026-10-19'\)/);
});

test('platforms: trailingMean uses the days with a value only', () => {
  const days = ['2026-10-10', '2026-10-11', '2026-10-12', '2026-10-13'];
  assert.deepEqual(
    platforms.trailingMean(days, [100, null, 60, 999], '2026-10-12'),
    {value: 80, used: 2, small: 0},
  );
  assert.deepEqual(
    platforms.trailingMean(days, [null, null, null, null], '2026-10-13'),
    {value: null, used: 0, small: 0},
  );
  assert.deepEqual(
    platforms.trailingMean(days, [SMALL, null, SMALL, null], '2026-10-13'),
    {value: SMALL, used: 0, small: 2},
  );
  assert.deepEqual(
    platforms.trailingMean(days, [1, 2, null, null], '2026-10-13'),
    {value: SMALL, used: 2, small: 0},
  );
  assert.equal(platforms.trailingMean(days, [1], null).value, null);
});

function inputs() {
  const days = Array.from({length: 30}, (_, i) =>
    new Date(Date.UTC(2026, 8, 20 + i)).toISOString().slice(0, 10),
  );
  const series = v => Array(30).fill(v);
  const android = {
    status: 'ok',
    days,
    dataThrough: '2026-10-17',
    v1Users: series(null),
    v2Users: series(200),
  };
  android.v1Users[26] = 60; // 2026-10-16
  android.v1Users[27] = 50; // 2026-10-17
  android.v1Users[29] = 999; // after dataThrough: not used
  const ios = {
    status: 'ok',
    days,
    dataThrough: '2026-10-18',
    v1Devices: series(0),
    v2Devices: series(30),
  };
  ios.v1Devices[28] = 14; // 2026-10-18
  return {
    active: {
      status: 'ok',
      data: {iOS: {mau: [5, 4529]}, Android: {mau: [5, 3531]}},
    },
    stores: {status: 'ok', data: {android, ios}},
    v1Backend: {
      status: 'ok',
      data: {d7: {from: '2026-10-13', to: TO, estDevices: 390}},
    },
  };
}

test('platforms: derive from full inputs → ok, and the data validates', () => {
  const r = platforms.derive(
    inputs(),
    [
      ['Android', '5214'],
      ['iOS', '6739'],
      ['unknown', '3'],
    ],
    {dataThrough: TO},
  );
  assert.equal(r.status, 'ok');
  assert.deepEqual(r.notes, []);
  assert.deepEqual(r.data.iOS.v2, {installsAllTime: 6739, mau30: 4529});
  assert.deepEqual(r.data.Android.v2, {installsAllTime: 5214, mau30: 3531});
  assert.equal(r.data.Android.v1.playUsers7dAvg, 55); // mean of 60 and 50 (the days with a row)
  assert.equal(r.data.Android.v1.through, '2026-10-17');
  assert.equal(r.data.iOS.v1.ascDevices7dAvg, SMALL); // (0*6 + 14) / 7 = 2
  assert.equal(r.data.both.v1Backend.estDevices7d, 390);
  assert.deepEqual(validate(platforms, {source: 't', ...r}), []);
});

test('platforms: missing inputs are null with a note, never 0', () => {
  const r = platforms.derive(
    {
      active: {status: 'error', error: 'PostHog down', data: null},
      stores: {
        status: 'partial',
        data: {
          android: {status: 'error', note: 'Play 500'},
          ios: {status: 'not_configured', note: 'set SIGNALS_R2_ACCOUNT_ID'},
        },
      },
      v1Backend: {status: 'not_configured', data: null},
    },
    null,
    {dataThrough: TO, installsError: 'timeout'},
  );
  assert.equal(r.status, 'partial');
  assert.deepEqual(r.data.iOS.v2, {installsAllTime: null, mau30: null});
  assert.equal(r.data.Android.v1.playUsers7dAvg, null);
  assert.match(r.data.Android.v1.note, /error \(Play 500\)/);
  assert.equal(r.data.iOS.v1.ascDevices7dAvg, null);
  assert.match(r.data.iOS.v1.note, /SIGNALS_R2_ACCOUNT_ID/);
  assert.equal(r.data.both.v1Backend.estDevices7d, null);
  assert.equal(r.notes.length, 5);
  assert.deepEqual(validate(platforms, {source: 't', ...r}), []);

  // Play with no v1 row in the 7 days: null, and the note says why
  const i = inputs();
  i.stores.data.android.v1Users = Array(30).fill(null);
  const p = platforms.derive(
    i,
    [
      ['iOS', 10],
      ['Android', 10],
    ],
    {dataThrough: TO},
  );
  assert.equal(p.data.Android.v1.playUsers7dAvg, null);
  assert.match(p.data.Android.v1.note, /under its threshold/);
  assert.equal(p.status, 'ok');
});

test('platforms: collect runs one HogQL query and reads ctx.sections', async () => {
  const seen = [];
  const ctx = {
    dataThrough: TO,
    env: {},
    sections: inputs(),
    hogql: async (q, o) => {
      seen.push(o);
      return [
        ['Android', 7],
        ['iOS', 3],
      ];
    },
  };
  const r = await platforms.collect(ctx);
  assert.deepEqual(seen, [{limit: 10}]);
  assert.equal(r.data.Android.v2.installsAllTime, 7);
  assert.equal(r.data.iOS.v2.installsAllTime, SMALL);
  const failed = await platforms.collect({
    ...ctx,
    hogql: async () => {
      throw new Error('busy');
    },
  });
  assert.equal(failed.status, 'partial');
  assert.equal(failed.data.iOS.v2.installsAllTime, null);
  assert.match(failed.notes[0], /busy/);
});
