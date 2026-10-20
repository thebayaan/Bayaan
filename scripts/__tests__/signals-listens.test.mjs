// @ai
// Tests for the signals snapshot section `listens`
// (planning/signals-anr-listens-design.md, section 3): the queries (cut-off,
// lab exclusion, date bounds, no IP), the top-12 rule, suppression, the
// v1-before block, the guard of the v1 database, the schema and the size.
// The data is synthetic: fake HogQL rows and a fake MongoDB driver.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {Buffer} from 'node:buffer';
import {composeSchema, validateSnapshot} from '../signals/schema.mjs';
import {findSmallCells, SMALL, dayRange} from '../signals/lib/rules.mjs';
import * as v1db from '../signals/lib/v1-db.mjs';
import * as listens from '../signals/sections/listens.mjs';

const TO = '2026-10-18';
const ASOF = "created_at <= toDateTime('2026-10-19 18:00:00')";
const DAYS = dayRange(listens.START, TO);

/** Validate the section data as the snapshot would; return the errors. */
function errorsOf(data, status = 'ok') {
  const schema = composeSchema([
    {name: listens.name, schema: listens.schema},
  ]);
  const v = validateSnapshot(
    {
      schemaVersion: 1,
      generatedAt: '2026-10-19T19:30:00.000Z',
      date: '2026-10-19',
      dataThrough: TO,
      asOf: '2026-10-19T18:00:00.000Z',
      tz: 'America/Los_Angeles',
      git: {sha: 'test'},
      rules: {},
      sections: {listens: {status, source: 't', ms: 1, data}},
    },
    schema,
  );
  assert.deepEqual(findSmallCells(data), [], 'no people count of 1 to 4');
  return v.errors;
}

// ---------------------------------------------------------------------------
// Queries
// ---------------------------------------------------------------------------

test('listens: the v2 queries have the cut-off, the lab exclusion and the LA days of their chunk', () => {
  const kept = {
    platform: ['iOS', 'Android'],
    maker: ['apple'],
    model: [],
    os: ['iOS 26'],
    version: ['3.2.1'],
    country: ["Côte d'Ivoire", 'bad\\key'],
  };
  for (const q of [
    listens.rankQuery('2026-10-03', TO, ASOF),
    listens.dailyQuery('2026-10-03', TO, ASOF, kept),
  ]) {
    assert.ok(q.includes(ASOF), 'the ingestion cut-off');
    assert.match(q, /\$device_name NOT ILIKE '%simulator%'/); // lab exclusion
    assert.match(q, /event = 'playback_started'/);
    assert.match(q, /toDate\('2026-10-03'\)/);
    assert.match(q, /toDate\('2026-10-18'\)/);
    assert.match(q, /America\/Los_Angeles/);
    assert.match(q, /\$geoip_country_name/);
    assert.doesNotMatch(q, /\$ip\b|clientIp/);
    // The events are grouped per install and day first (v2Inner).
    assert.match(q, /GROUP BY day, person_id, os, osv, maker, model, ver, geo/);
  }
  const d = listens.dailyQuery('2026-10-03', TO, ASOF, kept);
  assert.match(d, /sum\(n\) AS plays, uniq\(person_id\) AS installs/);
  // A quote is escaped; a key with a backslash is never sent (it is "other").
  assert.ok(d.includes("'Côte d''Ivoire'"));
  assert.ok(!d.includes('bad\\key'));
  // A split with no kept key maps every value to other.
  assert.match(d, /dim = 'model', 'other'/);
});

test('listens: the chunks cover each v2 day once, 16 days at most, from 2026-05-01', () => {
  assert.equal(listens.V2_FROM, '2026-05-01');
  const cs = listens.chunks(listens.V2_FROM, TO);
  assert.equal(cs[0].from, '2026-05-01');
  assert.equal(cs.at(-1).to, TO);
  const covered = cs.flatMap(c => dayRange(c.from, c.to));
  assert.deepEqual(covered, dayRange('2026-05-01', TO));
  assert.ok(cs.every(c => dayRange(c.from, c.to).length <= listens.CHUNK_DAYS));
  assert.deepEqual(listens.chunks('2026-10-18', '2026-10-18'), [
    {from: '2026-10-18', to: '2026-10-18'},
  ]);
});

test('listens: the v1 aggregations read the day and the country only, never clientIp', () => {
  const start = v1db.laMidnightUtc(listens.START);
  assert.equal(start.toISOString(), '2026-03-01T08:00:00.000Z');
  const daily = listens.v1DailyPipeline(start);
  const text = JSON.stringify(daily);
  assert.doesNotMatch(text, /clientIp|_id"?:\s*"\$_id/);
  assert.deepEqual(daily[0], {$match: {created_at: {$gte: start}}});
  assert.deepEqual(Object.keys(daily[1].$group._id), ['day', 'country']);
  assert.equal(
    daily[1].$group._id.day.$dateToString.timezone,
    'America/Los_Angeles',
  );
  assert.doesNotMatch(JSON.stringify(listens.v1LifetimePipeline()), /clientIp/);
  // Both pass the write guard of the read-only door.
  assert.doesNotThrow(() => v1db.assertReadPipeline(daily));
  assert.doesNotThrow(() =>
    v1db.assertReadPipeline(listens.v1LifetimePipeline()),
  );
});

// ---------------------------------------------------------------------------
// The top-12 rule and the shape
// ---------------------------------------------------------------------------

test('listens: topKeys keeps the top 12 by total plays, ties by key; country adds v1', () => {
  const rank = [];
  for (let i = 0; i < 20; i++) rank.push(['model', `m${String(i).padStart(2, '0')}`, 100 - i]);
  rank.push(['model', 'tie-b', 89], ['model', 'tie-a', 89]);
  rank.push(['country', 'France', 50], ['country', 'Canada', 40]);
  rank.push(['platform', 'other', 999]); // a literal "other" is never a key
  const v1 = {byDay: new Map([['2026-10-01', new Map([['Canada', 30]])]])};
  const k = listens.topKeys(rank, v1);
  assert.equal(k.model.length, 12);
  assert.deepEqual(k.model.slice(0, 3), ['m00', 'm01', 'm02']);
  // m11, tie-a and tie-b tie at 89 plays; the 12th place goes to m11 (by key).
  assert.deepEqual(k.model.slice(10), ['m10', 'm11']);
  assert.deepEqual(k.country, ['Canada', 'France']); // 70 > 50 with v1
  assert.deepEqual(k.platform, []);
});

/** Synthetic daily rows: [dim, k, day, plays, installs]. */
function dailyRows() {
  const rows = [];
  const last = DAYS.at(-1);
  const prev = DAYS.at(-2);
  rows.push(['total', 'total', last, 120, 60], ['total', 'total', prev, 7, 3]);
  rows.push(['platform', 'iOS', last, 70, 35], ['platform', 'Android', last, 50, 25]);
  rows.push(['platform', 'iOS', prev, 7, 3]); // 7 plays from 3 installs → "<5"
  rows.push(['maker', 'apple', last, 70, 35], ['maker', 'samsung', last, 3, 3]);
  rows.push(['maker', 'other', last, 47, 22]);
  rows.push(['model', 'iPhone 15 Pro', last, 9, 6], ['model', 'other', last, 111, 55]);
  rows.push(['os', 'iOS 26', last, 70, 35], ['os', 'unknown', last, 50, 25]);
  rows.push(['version', '3.2.1', last, 120, 60]);
  rows.push(['country', 'United States', last, 60, 30], ['country', 'other', last, 60, 30]);
  rows.push(['country', 'United States', '2026-02-27', 99, 50]); // outside the days
  return rows;
}
const KEPT = {
  platform: ['iOS', 'Android'],
  maker: ['apple', 'samsung'],
  model: ['iPhone 15 Pro'],
  os: ['iOS 26', 'unknown'],
  version: ['3.2.1'],
  country: ['United States', 'Canada'],
};
function fakeV1() {
  const byDay = new Map([
    ['2026-03-01', new Map([['Canada', 400], ['Nigeria', 2]])],
    [DAYS.at(-1), new Map([['United States', 3], ['unknown', 10]])],
  ]);
  return {lifetime: 7846833, dated: 415, after: 25, before: 7846393, byDay};
}

test('listens: shape follows the design, suppresses 1 to 4 and validates', () => {
  const d = listens.shape({days: DAYS, kept: KEPT, dailyRows: dailyRows(), v1: fakeV1()});
  assert.deepEqual(errorsOf(d), []);
  assert.deepEqual(Object.keys(d), ['definitions', 'v1Before', 'days', 'total', 'splits']);
  assert.deepEqual(d.v1Before, {plays: 7846393, through: '2026-02-28'});
  assert.equal(d.days.length, 232);
  assert.equal(d.days[0], '2026-03-01');
  assert.equal(d.days.at(-1), TO);
  for (const s of [d.total.v1, d.total.v2]) assert.equal(s.length, d.days.length);
  // v2: plays with their installs; 7 plays from 3 installs → "<5".
  assert.equal(d.total.v2.at(-1), 120);
  assert.equal(d.total.v2.at(-2), SMALL);
  assert.equal(d.total.v2[0], 0); // before v2's first event
  // v1: 402 on 2026-03-01 (Canada 400 + Nigeria 2); the last day 13.
  assert.equal(d.total.v1[0], 402);
  assert.equal(d.total.v1.at(-1), 13);
  // Splits: the kept keys in rank order, then other when it has plays.
  assert.deepEqual(Object.keys(d.splits), listens.DIMS);
  assert.deepEqual(d.splits.platform.keys, ['iOS', 'Android']);
  assert.equal(d.splits.platform.v2.iOS.at(-2), SMALL);
  assert.deepEqual(d.splits.maker.keys, ['Apple', 'Samsung', 'other']);
  assert.equal(d.splits.maker.v2.Samsung.at(-1), SMALL); // 3 plays
  assert.deepEqual(d.splits.model.keys, ['iPhone 15 Pro', 'other']);
  assert.deepEqual(d.splits.os.keys, ['iOS 26', 'unknown']); // no other: none left
  assert.deepEqual(Object.keys(d.splits.version), ['keys', 'v2']);
  // Country: v1 and v2 under one key list; v1 Nigeria (2) goes to other.
  const c = d.splits.country;
  assert.deepEqual(Object.keys(c), ['keys', 'v1', 'v2']);
  assert.deepEqual(c.keys, ['United States', 'Canada', 'other']);
  assert.equal(c.v1.Canada[0], 400);
  assert.equal(c.v1.other[0], SMALL); // 2 → "<5"
  assert.equal(c.v1.other.at(-1), 10); // unknown is not kept → other
  assert.equal(c.v1['United States'].at(-1), SMALL); // 3 → "<5"
  assert.equal(c.v2['United States'].at(-1), 60);
  assert.equal(c.v2.Canada.at(-1), 0);
  // Every split series has one value per day.
  for (const s of Object.values(d.splits))
    for (const part of [s.v2, s.v1].filter(Boolean))
      for (const arr of Object.values(part)) assert.equal(arr.length, d.days.length);
});

test('listens: without v1 the v1 parts are null and the data still validates', () => {
  const d = listens.shape({days: DAYS, kept: KEPT, dailyRows: dailyRows(), v1: null});
  assert.deepEqual(errorsOf(d, 'partial'), []);
  assert.equal(d.v1Before.plays, null);
  assert.equal(d.total.v1, null);
  assert.equal(d.splits.country.v1, null);
  // A negative v1-before (counter below the dated plays) is null, not < 0.
  const neg = listens.shape({
    days: DAYS,
    kept: KEPT,
    dailyRows: [],
    v1: {...fakeV1(), before: -5},
  });
  assert.equal(neg.v1Before.plays, null);
  assert.deepEqual(errorsOf(neg, 'partial'), []);
});

test('listens: the schema refuses a daily count of 1 to 4', () => {
  const d = listens.shape({days: DAYS, kept: KEPT, dailyRows: dailyRows(), v1: fakeV1()});
  const bad = structuredClone(d);
  bad.total.v1[0] = 3;
  const schema = composeSchema([{name: listens.name, schema: listens.schema}]);
  const v = validateSnapshot(
    {
      schemaVersion: 1,
      generatedAt: '2026-10-19T19:30:00.000Z',
      date: '2026-10-19',
      dataThrough: TO,
      asOf: 'x',
      tz: 'America/Los_Angeles',
      git: {sha: 't'},
      rules: {},
      sections: {listens: {status: 'ok', source: 't', ms: 1, data: bad}},
    },
    schema,
  );
  assert.equal(v.valid, false);
});

test('listens: the full-size section stays under 150 KB', () => {
  // 13 keys in every split, a count on every day: the worst case.
  const rows = [];
  for (const day of DAYS) {
    rows.push(['total', 'total', day, 98765, 4321]);
    for (const dim of listens.DIMS)
      for (let i = 0; i < 13; i++)
        rows.push([dim, i === 12 ? 'other' : `${dim}-key-${i}`, day, 12345, 999]);
  }
  const kept = Object.fromEntries(
    listens.DIMS.map(d => [d, Array.from({length: 12}, (_, i) => `${d}-key-${i}`)]),
  );
  const byDay = new Map(
    DAYS.map(d => [d, new Map(kept.country.map(k => [k, 1234]).concat([['zz', 999]]))]),
  );
  const d = listens.shape({
    days: DAYS,
    kept,
    dailyRows: rows,
    v1: {lifetime: 9e6, dated: 1, after: 0, before: 8e6, byDay},
  });
  assert.deepEqual(errorsOf(d), []);
  const bytes = Buffer.byteLength(JSON.stringify(d));
  assert.ok(bytes < 150_000, `${bytes} bytes`);
});

// ---------------------------------------------------------------------------
// collect: the v1 guard and the measure
// ---------------------------------------------------------------------------

const READ_ROLE = [
  {resource: {db: 'qariah-prod', collection: ''}, actions: ['find', 'listCollections', 'killCursors']},
];
const WRITE_ROLE = [
  ...READ_ROLE,
  {resource: {db: 'qariah-prod', collection: ''}, actions: ['insert', 'update', 'remove']},
];
function fakeMongo(privileges = READ_ROLE) {
  const calls = [];
  const app = {
    collection: name => ({
      aggregate: (pipeline, o) => {
        calls.push(['aggregate', name, o?.maxTimeMS, JSON.stringify(pipeline)]);
        const out =
          name === 'recitations'
            ? [{_id: null, plays: 7846833}]
            : [
                {_id: {day: '2026-03-01', country: 'Canada'}, plays: 400},
                {_id: {day: '2026-03-01', country: ''}, plays: 6},
                {_id: {day: TO, country: 'France'}, plays: 9},
                {_id: {day: '2026-10-19', country: 'France'}, plays: 25}, // after dataThrough
              ];
        return {toArray: async () => out};
      },
      countDocuments: async () => assert.fail('listens counts no documents'),
      find: () => assert.fail('listens reads no document'),
    }),
  };
  const client = {
    db: n =>
      n === 'admin'
        ? {
            command: async c => {
              calls.push(['command', Object.keys(c).join(',')]);
              return {
                ok: 1,
                authInfo: {
                  authenticatedUsers: [{user: 'u', db: 'admin'}],
                  authenticatedUserPrivileges: privileges,
                },
              };
            },
          }
        : (calls.push(['db', n]), app),
    close: async () => calls.push(['close']),
  };
  return {calls, connect: async () => client};
}
const URL_ = 'mongodb+srv://reader:pw123456@db.example.net/qariah-prod';
function ctxWith(env, queries = []) {
  return {
    dataThrough: TO,
    asOfSQL: ASOF,
    env,
    hogql: async (q, o) => {
      queries.push([q, o]);
      // Only the last chunk (it ends on TO) holds plays.
      if (!q.includes(`toDate('${TO}')`)) return [];
      if (!/installs/.test(q))
        return [
          ['country', 'France', 30],
          ['platform', 'iOS', 20],
        ];
      return [['total', 'total', TO, 20, 9]];
    },
  };
}

test('listens: a read-only login → v1Before = lifetime − dated − after, two aggregations with maxTimeMS', async () => {
  const m = fakeMongo();
  const queries = [];
  const r = await listens.collect(ctxWith({V1_DB_RO_URL: URL_}, queries), {connect: m.connect});
  assert.equal(r.status, 'ok', JSON.stringify(r.notes));
  assert.deepEqual(errorsOf(r.data), []);
  // 7846833 − (400 + 6 + 9) − 25 = 7846393
  assert.equal(r.data.v1Before.plays, 7846393);
  assert.equal(r.data.total.v1[0], 406);
  assert.equal(r.data.total.v1.at(-1), 9);
  assert.equal(r.data.total.v2.at(-1), 20);
  // The empty country is "unknown"; the kept countries come from v1 + v2.
  assert.deepEqual(r.data.splits.country.keys, ['Canada', 'France', 'unknown']);
  const aggs = m.calls.filter(c => c[0] === 'aggregate');
  assert.deepEqual(aggs.map(c => c[1]), ['recitations', 'recitationstatistics']);
  assert.ok(aggs.every(c => c[2] === listens.MAX_TIME_MS));
  assert.ok(aggs.every(c => !c[3].includes('clientIp')));
  assert.equal(m.calls.at(-1)[0], 'close');
  // Two HogQL queries for each chunk, each with a row limit: all the rank
  // queries first, then the daily queries that map the kept keys.
  const n = listens.chunks(listens.V2_FROM, TO).length;
  assert.equal(queries.length, 2 * n);
  assert.deepEqual(
    queries.map(q => q[1].limit),
    [...Array(n).fill(listens.RANK_LIMIT), ...Array(n).fill(listens.DAILY_LIMIT)],
  );
  for (const [q] of queries.slice(n))
    assert.match(q, /if\(key IN \('Canada', 'France', 'unknown'\), key, 'other'\)/);
});

test('listens: a login that can write is refused: no v1 query runs, the v2 part still comes', async () => {
  const m = fakeMongo(WRITE_ROLE);
  const r = await listens.collect(ctxWith({V1_DB_RO_URL: URL_}), {connect: m.connect});
  assert.deepEqual(m.calls.map(c => c[0]), ['command', 'close']);
  assert.equal(r.status, 'partial');
  assert.match(r.notes.join('\n'), /refused: the login can write \(3 write actions\)/);
  assert.equal(r.data.total.v1, null);
  assert.equal(r.data.v1Before.plays, null);
  assert.equal(r.data.total.v2.at(-1), 20);
  assert.deepEqual(errorsOf(r.data, 'partial'), []);
  // CI ignores the local-dev override; a laptop honours it.
  const ci = fakeMongo(WRITE_ROLE);
  const rc = await listens.collect(
    ctxWith({V1_DB_RO_URL: URL_, V1_DB_ALLOW_WRITE_LOGIN: 'local-dev', CI: 'true'}),
    {connect: ci.connect},
  );
  assert.deepEqual(ci.calls.map(c => c[0]), ['command', 'close']);
  assert.equal(rc.status, 'partial');
  const dev = fakeMongo(WRITE_ROLE);
  const rd = await listens.collect(
    ctxWith({V1_DB_RO_URL: URL_, V1_DB_ALLOW_WRITE_LOGIN: 'local-dev'}),
    {connect: dev.connect},
  );
  assert.equal(rd.status, 'ok');
  assert.match(rd.notes.join('\n'), /local-dev override/);
});

test('listens: no V1_DB_RO_URL, or a driver error: partial, scrubbed, v2 kept', async () => {
  const none = await listens.collect(ctxWith({}));
  assert.equal(none.status, 'partial');
  assert.match(none.notes[0], /V1_DB_RO_URL/);
  assert.equal(none.data.splits.country.v1, null);
  const err = await listens.collect(ctxWith({V1_DB_RO_URL: URL_}), {
    connect: async () => {
      throw new Error(`bad auth reader:pw123456 at shard-00.db.example.net ${URL_}`);
    },
  });
  assert.equal(err.status, 'partial');
  assert.doesNotMatch(JSON.stringify(err), /reader|pw123456|db\.example\.net/);
  assert.deepEqual(errorsOf(err.data, 'partial'), []);
});
