// Tests for the signals snapshot core (planning/signals-phase1-design.md):
// scripts/signals/lib/rules.mjs, schema.mjs, snapshot.mjs (runSections, judge),
// lib/context.mjs (scrub) and the `active` section.
// The repo's eslint config declares no Node globals; these are Node builtins.
/* global structuredClone */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {
  addDays,
  cell,
  dayRange,
  daysBetween,
  eventCell,
  findSmallCells,
  laDate,
  rate,
  SMALL,
  weekStart,
} from '../signals/lib/rules.mjs';
import {
  composeSchema,
  SCHEMA_PATH,
  validateSnapshot,
} from '../signals/schema.mjs';
import {
  injectSmall,
  judge,
  parseArgs,
  runSections,
  RULES,
} from '../signals/snapshot.mjs';
import {asOfFor, asOfSQL} from '../signals/lib/rules.mjs';
import {scrub} from '../signals/lib/context.mjs';
import {SECTIONS} from '../signals/sections/index.mjs';
import * as active from '../signals/sections/active.mjs';

test('cell suppresses 1 to 4 and keeps 0 and 5+', () => {
  assert.deepEqual([0, 1, 4, 5, 120].map(cell), [0, SMALL, SMALL, 5, 120]);
  assert.equal(cell(null), null);
  assert.equal(cell('<5'), SMALL);
  assert.equal(cell('7'), 7);
  assert.throws(() => cell(-1));
  assert.throws(() => cell('abc'));
});

test('eventCell follows the installs behind it', () => {
  assert.equal(eventCell(300, 3), SMALL);
  assert.equal(eventCell(300, 5), 300);
  assert.equal(eventCell(2, 50), SMALL); // 1 to 4 events always come from 1 to 4 installs
  assert.equal(eventCell(5, 50), 5);
  assert.equal(eventCell(0, 0), 0);
});

test('rate keeps n, flags low n and hides a small side', () => {
  assert.deepEqual(rate(10, 40), {num: 10, den: 40, value: 0.25, lowN: false});
  assert.deepEqual(rate(10, 20), {num: 10, den: 20, value: 0.5, lowN: true});
  assert.deepEqual(rate(3, 500), {
    num: SMALL,
    den: 500,
    value: null,
    lowN: false,
  });
  assert.deepEqual(rate(0, 3), {num: 0, den: SMALL, value: null, lowN: false});
  assert.deepEqual(rate(0, 0), {num: 0, den: 0, value: null, lowN: false});
  assert.deepEqual(rate(0, 50), {num: 0, den: 50, value: 0, lowN: false});
});

test('LA calendar helpers', () => {
  assert.equal(addDays('2026-10-31', 1), '2026-11-01');
  assert.equal(addDays('2026-03-08', 1), '2026-03-09'); // a DST change does not move a date
  assert.equal(daysBetween('2026-10-01', '2026-10-19'), 18);
  assert.deepEqual(dayRange('2026-10-30', '2026-11-02'), [
    '2026-10-30',
    '2026-10-31',
    '2026-11-01',
    '2026-11-02',
  ]);
  assert.equal(weekStart('2026-10-18'), '2026-10-12'); // Sunday → the Monday before
  assert.equal(weekStart('2026-10-19'), '2026-10-19'); // Monday
  // 03:00 UTC on 19 Oct is still 18 Oct in Los Angeles.
  assert.equal(laDate(new Date('2026-10-19T03:00:00Z')), '2026-10-18');
  assert.equal(laDate(new Date('2026-10-19T08:00:00Z')), '2026-10-19');
});

test('findSmallCells finds people counts of 1 to 4 only', () => {
  const found = findSmallCells({
    a: {installs: 3, events: 3, dau: [10, 2, 0], rate: {num: '<5', den: 9}},
    rows: [{label: 'x', users: 1, listens: 1}],
    n: 4,
  });
  assert.deepEqual(
    found.sort(),
    ['$.a.dau[1]', '$.a.installs', '$.rows[0].users'].sort(),
  );
});

test('the schema rejects an event count of 1 to 4', () => {
  const schema = composeSchema([
    {
      name: 'x',
      schema: {
        type: 'object',
        properties: {events: {$ref: '#/$defs/eventCell'}},
      },
    },
  ]);
  const env = events =>
    envelope({x: {status: 'ok', source: 'f', ms: 1, data: {events}}});
  assert.equal(validateSnapshot(env(2), schema).valid, false);
  assert.equal(validateSnapshot(env(0), schema).valid, true);
  assert.equal(validateSnapshot(env(5), schema).valid, true);
  assert.equal(validateSnapshot(env('<5'), schema).valid, true);
});

test('runScriptJson throws a fixed text, never the command line or stderr', async () => {
  const {runScriptJson} = await import('../signals/lib/context.mjs');
  const fail = async () => {
    const e = new Error(
      'Command failed: /Users/someone/.nvm/node x\nSentry 401 on /api/0/...',
    );
    e.code = 1;
    throw e;
  };
  await assert.rejects(
    runScriptJson(['scripts/release-health.mjs', '--json'], {run: fail}),
    {message: 'release-health.mjs exited with code 1'},
  );
  const slow = async () => {
    const e = new Error('killed');
    e.killed = true;
    throw e;
  };
  await assert.rejects(
    runScriptJson(['scripts/x.mjs'], {run: slow, timeoutMs: 5000}),
    {message: 'x.mjs was stopped after 5 s'},
  );
  await assert.rejects(
    runScriptJson(['scripts/x.mjs'], {run: async () => ({stdout: 'not json'})}),
    {message: 'x.mjs printed no valid JSON'},
  );
  assert.deepEqual(
    await runScriptJson(['scripts/x.mjs'], {
      run: async () => ({stdout: '{"a":1}'}),
    }),
    {a: 1},
  );
});

test('scrub removes secret values and connection passwords', () => {
  const env = {POSTHOG_PERSONAL_API_TOKEN: 'phx_secretvalue123'};
  assert.equal(
    scrub('bad token phx_secretvalue123 here', env),
    'bad token *** here',
  );
  assert.equal(
    scrub('mongodb+srv://user:pa55@host/db', {}),
    'mongodb+srv://***@host/db',
  );
  assert.equal(scrub('x'.repeat(400), {}).length, 300);
});

test('the schema file is current', () => {
  const file = readFileSync(SCHEMA_PATH, 'utf8');
  assert.equal(
    file,
    `${JSON.stringify(composeSchema(), null, 2)}\n`,
    'run: node scripts/signals/schema.mjs --write',
  );
});

const fakeSections = [
  {
    name: 'a',
    required: true,
    schema: {type: 'object', properties: {installs: {$ref: '#/$defs/cell'}}},
    collect: async () => ({status: 'ok', source: 'fake', data: {installs: 12}}),
  },
  {
    name: 'b',
    required: false,
    schema: {type: 'null'},
    collect: async () => {
      throw new Error('boom token=phx_secretvalue123');
    },
  },
  {
    name: 'c',
    required: false,
    after: ['a'],
    schema: {type: 'object'},
    collect: async ctx => ({
      status: 'ok',
      source: 'derived',
      data: {seen: ctx.sections.a.data.installs},
    }),
  },
];
const envelope = sections => ({
  schemaVersion: 1,
  generatedAt: '2026-10-19T19:30:00.000Z',
  date: '2026-10-19',
  dataThrough: '2026-10-18',
  asOf: '2026-10-19T18:00:00.000Z',
  tz: 'America/Los_Angeles',
  git: {sha: 'abc'},
  rules: RULES,
  sections,
});

test('runSections isolates a failing section, scrubs it, and feeds derived sections', async () => {
  const ctx = {env: {POSTHOG_PERSONAL_API_TOKEN: 'phx_secretvalue123'}};
  const r = await runSections(fakeSections, ctx);
  assert.deepEqual(Object.keys(r), ['a', 'b', 'c']);
  assert.equal(r.a.status, 'ok');
  assert.equal(r.b.status, 'error');
  assert.match(r.b.error, /boom token=\*\*\*/);
  assert.deepEqual(r.c.data, {seen: 12});
  const s = await runSections(fakeSections, ctx, {only: ['a']});
  assert.equal(s.b.status, 'pending');
});

test('validate: a small cell, a missing field or ok-without-data fails', () => {
  const schema = composeSchema(fakeSections);
  const good = {
    a: {status: 'ok', source: 'f', ms: 1, data: {installs: 12}},
    b: {status: 'error', source: 'f', ms: 1, data: null, error: 'x'},
    c: {status: 'ok', source: 'f', ms: 1, data: {}},
  };
  assert.equal(validateSnapshot(envelope(good), schema).valid, true);
  const small = structuredClone(good);
  small.a.data.installs = 3;
  assert.equal(validateSnapshot(envelope(small), schema).valid, false);
  const noData = structuredClone(good);
  noData.c.data = null;
  assert.equal(validateSnapshot(envelope(noData), schema).valid, false);
  const extra = structuredClone(good);
  extra.z = good.a;
  assert.equal(validateSnapshot(envelope(extra), schema).valid, false);
});

test('judge fails a required error and passes an optional one', () => {
  const sections = Object.fromEntries(
    SECTIONS.map(s => [
      s.name,
      {status: 'pending', source: 'x', ms: 0, data: null},
    ]),
  );
  assert.equal(judge(envelope(sections), SECTIONS, {full: false}).ok, true); // --only run
  assert.match(
    judge(envelope(sections)).problems.join('\n'),
    /required section card is pending/,
  ); // full run
  for (const n of ['card', 'active', 'use'])
    sections[n] = {status: 'partial', source: 'x', ms: 0, data: {}};
  const req = judge(envelope(sections)).problems.filter(p =>
    p.startsWith('required section'),
  );
  assert.deepEqual(req, []); // partial passes a full run
  sections.v1Backend = {
    status: 'error',
    source: 'x',
    ms: 0,
    data: null,
    error: 'down',
  };
  assert.deepEqual(
    judge(envelope(sections)).problems.filter(p =>
      p.startsWith('required section'),
    ),
    [],
  ); // optional error passes
  sections.card = {
    status: 'error',
    source: 'x',
    ms: 0,
    data: null,
    error: 'down',
  };
  const j = judge(envelope(sections), SECTIONS, {full: false});
  assert.equal(j.ok, false);
  assert.match(j.problems.join('\n'), /required section card failed/);
});

test('the ingestion cut-off: 11:00 LA on the run date, or the run time when earlier', () => {
  assert.equal(
    asOfFor('2026-10-19', new Date('2026-10-19T20:00:00Z')),
    '2026-10-19T18:00:00.000Z',
  ); // PDT
  assert.equal(
    asOfFor('2026-12-01', new Date('2026-12-01T20:00:00Z')),
    '2026-12-01T19:00:00.000Z',
  ); // PST
  assert.equal(
    asOfFor('2026-10-19', new Date('2026-10-19T10:00:00Z')),
    '2026-10-19T10:00:00.000Z',
  ); // early run
  assert.equal(
    asOfFor('2026-10-01', new Date('2026-10-19T20:00:00Z')),
    '2026-10-01T18:00:00.000Z',
  ); // a past date is fixed
  assert.equal(
    asOfSQL('2026-10-19T18:00:00.000Z'),
    "created_at <= toDateTime('2026-10-19 18:00:00')",
  );
});

test('test hooks: SIGNALS_FAIL fails a section; injectSmall plants a 3 that judge catches', async () => {
  const r = await runSections(fakeSections, {env: {SIGNALS_FAIL: 'a'}});
  assert.equal(r.a.status, 'error');
  assert.match(r.a.error, /injected failure/);
  const sec = {status: 'ok', data: {total: {dau: [10, 20]}}};
  assert.equal(injectSmall(sec), true);
  assert.deepEqual(sec.data.total.dau, [3, 20]);
});

test('parseArgs', () => {
  assert.deepEqual(
    parseArgs(['--only=active,use', '--date=2026-10-19', '--upload'], {
      today: '2026-10-19',
    }),
    {
      only: ['active', 'use'],
      date: '2026-10-19',
      upload: true,
      out: 'build/signals',
    },
  );
  assert.throws(() => parseArgs(['--date=19-10-2026']));
  assert.throws(
    () => parseArgs(['--date=2026-11-03'], {today: '2026-10-19'}),
    /after today/,
  );
  assert.equal(
    parseArgs(['--date=2026-10-19'], {today: '2026-10-19'}).date,
    '2026-10-19',
  );
  assert.throws(() => parseArgs(['--nope']));
});

test('active: query covers 120 days plus the 30-day lookback; shape fills gaps', () => {
  const q = active.activeQuery(
    '2026-10-18',
    "created_at <= toDateTime('2026-10-18 18:00:00')",
  );
  assert.match(q, /created_at <= toDateTime\('2026-10-18 18:00:00'\)/);
  assert.match(q, /range\(120\)/);
  assert.match(q, /toDate\('2026-10-18'\)/);
  assert.match(q, /2026-05-22 00:00:00/); // 2026-06-21 − 29 days − 1 day margin
  const data = active.shape(
    [
      ['2026-10-18', 'total', 700, 3100, 8000],
      ['2026-10-18', 'iOS', 400, 1800, 4500],
      ['2026-10-18', 'Android', 3, 1200, 3500],
      ['2026-10-18', 'unknown', 1, 1, 1],
    ],
    '2026-10-18',
  );
  assert.equal(data.days.length, 120);
  assert.equal(data.days[119], '2026-10-18');
  assert.equal(data.total.dau[119], 700);
  assert.equal(data.Android.dau[119], SMALL);
  assert.equal(data.iOS.mau[0], 0);
  const schema = composeSchema([{name: 'active', schema: active.schema}]);
  const v = validateSnapshot(
    envelope({active: {status: 'ok', source: 'f', ms: 1, data}}),
    schema,
  );
  assert.deepEqual(v.errors, []);
});
