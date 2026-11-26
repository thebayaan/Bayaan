// @ai
// Weekly production (Graph v2, D5 A): scripts/lib/promotion-approval.mjs → evaluateWeekly.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {
  evaluate,
  evaluateWeekly,
  nextApproved,
  parseEvents,
  verifyFile,
  weeklyCandidate,
  weeklyRule,
} from '../lib/promotion-approval.mjs';

const SHA = 'b'.repeat(40);
let id = 0;
const c = (at, body, extra = {}) => ({
  id: ++id,
  user: {login: 'omar-zarka'},
  created_at: at,
  updated_at: at,
  html_url: `u/${id}`,
  body,
  ...extra,
});
const ev = list => parseEvents(list, {owner: 'omar-zarka'});
const RULE = weeklyRule({
  enabled: true,
  cleanDays: 7,
  noticeHours: 12,
  minDaysBetweenStarts: 7,
});
const READY = c(
  '2026-11-01T01:00:00Z',
  `release-audit: READY public-beta 4644 commit=${SHA}`,
);
const GO_PB = c('2026-11-01T02:00:00Z', 'owner-reply: go public-beta 4644');
const DONE_PB = c(
  '2026-11-01T10:00:00Z',
  'promotion: DONE public-beta 4644 TestFlight review',
);
const PLANNED = c(
  '2026-11-08T12:00:00Z',
  `promotion: PLANNED prod 4644 commit=${SHA}`,
);
const base = [READY, GO_PB, DONE_PB];
const at = iso => Date.parse(iso);
const st = (list, now, build = 4644) =>
  evaluateWeekly(ev(list), {build, rule: RULE, now: at(now)}).state;

test('the policy block is valid, and the rule never goes below the floors', () => {
  const p = JSON.parse(
    readFileSync(
      new URL('../../docs/operations/auto-sprint-policy.json', import.meta.url),
      'utf8',
    ),
  );
  assert.ok(weeklyRule(p.weeklyProduction), 'weeklyProduction.enabled is true');
  assert.deepEqual(
    weeklyRule({
      enabled: true,
      cleanDays: 1,
      noticeHours: 0,
      minDaysBetweenStarts: 2,
    }),
    {
      cleanDays: 7,
      noticeHours: 12,
      minDaysBetweenStarts: 7,
    },
  );
  assert.equal(weeklyRule({enabled: false}), null);
  assert.equal(weeklyRule(null), null);
});

test('a public beta soaks for seven days, then needs a notice, then waits the notice hours', () => {
  assert.equal(st(base, '2026-11-05T00:00:00Z'), 'soaking');
  assert.equal(st(base, '2026-11-08T11:00:00Z'), 'notice-due');
  assert.equal(st([...base, PLANNED], '2026-11-08T20:00:00Z'), 'notice');
  assert.equal(st([...base, PLANNED], '2026-11-09T01:00:00Z'), 'approved');
});

test('no READY, a NOT READY, or no public-beta DONE line stops it', () => {
  assert.equal(st([GO_PB, DONE_PB], '2026-11-10T00:00:00Z'), 'no-ready');
  assert.equal(st([READY, GO_PB], '2026-11-10T00:00:00Z'), 'no-public-beta');
  const nr = c(
    '2026-11-02T00:00:00Z',
    'release-audit: NOT READY public-beta 4644',
  );
  assert.equal(st([...base, nr], '2026-11-10T00:00:00Z'), 'voided');
});

test('hold prod holds every weekly start until an owner go prod comes after it', () => {
  const hold = c('2026-11-05T00:00:00Z', 'owner-reply: hold prod');
  assert.equal(st([...base, hold, PLANNED], '2026-11-10T00:00:00Z'), 'held');
  const after = c(
    '2026-11-09T00:00:00Z',
    'owner-reply: hold prod please, a bug',
  );
  assert.equal(st([...base, PLANNED, after], '2026-11-10T00:00:00Z'), 'held');
  const go = c('2026-11-06T00:00:00Z', 'owner-reply: go prod 4644');
  assert.equal(
    st([...base, hold, go, PLANNED], '2026-11-10T00:00:00Z'),
    'approved',
  );
});

test('a cancel that names the build stops it; a public-beta cancel of another build does not', () => {
  const cancel = c('2026-11-09T00:00:00Z', 'owner-reply: cancel 4644');
  assert.equal(
    st([...base, PLANNED, cancel], '2026-11-10T00:00:00Z'),
    'cancelled',
  );
  const other = c(
    '2026-11-09T00:00:00Z',
    'owner-reply: cancel public-beta 4700',
  );
  assert.equal(
    st([...base, PLANNED, other], '2026-11-10T00:00:00Z'),
    'approved',
  );
});

test('hold prod does not cancel a public-beta approval, and cancel public-beta does not hold prod', () => {
  const r1 = c(
    '2026-11-09T01:00:00Z',
    `release-audit: READY public-beta 4700 commit=${SHA}`,
  );
  const go = c('2026-11-09T02:00:00Z', 'owner-reply: go public-beta 4700');
  const hold = c('2026-11-09T03:00:00Z', 'owner-reply: hold prod');
  assert.equal(
    evaluate(ev([r1, go, hold]), {
      action: 'public-beta',
      build: 4700,
      now: at('2026-11-09T04:00:00Z'),
    }).state,
    'approved',
  );
  const cpb = c('2026-11-09T05:00:00Z', 'owner-reply: cancel public-beta');
  assert.equal(st([...base, PLANNED, cpb], '2026-11-10T00:00:00Z'), 'approved');
  // A bare cancel still stops every action.
  const bare = c('2026-11-09T06:00:00Z', 'owner-reply: stop');
  assert.equal(st([...base, PLANNED, bare], '2026-11-10T00:00:00Z'), 'held');
});

test('one weekly start a week; a production DONE line ends it', () => {
  const other = c(
    '2026-11-05T00:00:00Z',
    'promotion: STARTED prod 4600 commit=' + SHA,
  );
  assert.equal(
    st([...base, other, PLANNED], '2026-11-10T00:00:00Z'),
    'spacing',
  );
  assert.equal(
    st([...base, other, PLANNED], '2026-11-13T00:00:00Z'),
    'approved',
  );
  const done = c('2026-11-09T05:00:00Z', 'promotion: DONE prod 4644');
  assert.equal(st([...base, PLANNED, done], '2026-11-10T00:00:00Z'), 'done');
  const newer = c('2026-11-09T05:00:00Z', 'promotion: DONE prod 4700');
  assert.equal(
    st([...base, PLANNED, newer], '2026-11-10T00:00:00Z'),
    'superseded',
  );
});

test('a STARTED line is in progress, then stale; a FAILED line needs the owner', () => {
  const start = c(
    '2026-11-09T02:00:00Z',
    'promotion: STARTED prod 4644 commit=' + SHA,
  );
  assert.equal(
    st([...base, PLANNED, start], '2026-11-09T03:00:00Z'),
    'in-progress',
  );
  assert.equal(st([...base, PLANNED, start], '2026-11-09T12:00:00Z'), 'stale');
  const fail = c('2026-11-09T04:00:00Z', 'promotion: FAILED prod 4644 asc');
  assert.equal(
    st([...base, PLANNED, start, fail], '2026-11-09T05:00:00Z'),
    'failed',
  );
});

test('weeklyCandidate takes the newest public beta that is seven days old, and no older one', () => {
  const r2 = c(
    '2026-11-03T01:00:00Z',
    `release-audit: READY public-beta 4700 commit=${SHA}`,
  );
  const d2 = c('2026-11-03T10:00:00Z', 'promotion: DONE public-beta 4700');
  const r3 = c(
    '2026-11-09T01:00:00Z',
    `release-audit: READY public-beta 4800 commit=${SHA}`,
  );
  const d3 = c('2026-11-09T10:00:00Z', 'promotion: DONE public-beta 4800');
  const w = weeklyCandidate(ev([...base, r2, d2, r3, d3]), {
    rule: RULE,
    now: at('2026-11-11T00:00:00Z'),
  });
  assert.equal(w.build, '4700');
  assert.equal(w.state, 'notice-due');
  const hold = c('2026-11-10T00:00:00Z', 'owner-reply: hold prod 4700');
  const w2 = weeklyCandidate(ev([...base, r2, d2, r3, d3, hold]), {
    rule: RULE,
    now: at('2026-11-11T00:00:00Z'),
  });
  assert.equal(w2.build, '4700');
  assert.equal(
    w2.state,
    'cancelled',
    'a hold of the newest clean build does not fall back to 4644',
  );
});

test('nextApproved(prod) prefers an owner go prod reply, else the weekly candidate', () => {
  const now = at('2026-11-09T01:00:00Z');
  const w = nextApproved(ev([...base, PLANNED]), {
    action: 'prod',
    now,
    weekly: RULE,
  });
  assert.equal(w.mode, 'weekly');
  assert.equal(w.build, '4644');
  assert.equal(
    nextApproved(ev([...base, PLANNED]), {action: 'prod', now}),
    null,
    'no rule, no weekly path',
  );
});

test('verifyFile admits a weekly file only for an in-progress weekly start of the same lines', () => {
  const start = c(
    '2026-11-09T02:00:00Z',
    'promotion: STARTED prod 4644 commit=' + SHA,
  );
  const list = ev([...base, PLANNED, start]);
  const now = at('2026-11-09T03:00:00Z');
  const file = {
    mode: 'weekly',
    action: 'prod',
    build: '4644',
    sha: SHA,
    approvalId: PLANNED.id,
    startedId: start.id,
  };
  assert.equal(verifyFile(file, list, {now, weekly: RULE}).ok, true);
  assert.equal(verifyFile(file, list, {now}).ok, false, 'no rule: refused');
  assert.equal(
    verifyFile({...file, action: 'public-beta'}, list, {now, weekly: RULE}).ok,
    false,
  );
  assert.equal(
    verifyFile({...file, sha: 'c'.repeat(40)}, list, {now, weekly: RULE}).ok,
    false,
  );
  assert.equal(
    verifyFile({...file, approvalId: 999}, list, {now, weekly: RULE}).ok,
    false,
  );
  const hold = c('2026-11-09T02:30:00Z', 'owner-reply: hold prod');
  assert.equal(
    verifyFile(file, ev([...base, PLANNED, start, hold]), {now, weekly: RULE})
      .ok,
    false,
    'a hold during the publish stops the next command',
  );
});

// Review of D5 (2026-11-26).
test('a numbered cancel between READY and the public-beta DONE line still stops the weekly start', () => {
  const early = c('2026-11-01T05:00:00Z', 'owner-reply: hold prod 4644');
  assert.equal(
    st([READY, GO_PB, early, DONE_PB, PLANNED], '2026-11-10T00:00:00Z'),
    'cancelled',
  );
});

test('only the word right after the verb scopes a cancel', () => {
  const r1 = c(
    '2026-11-09T01:00:00Z',
    `release-audit: READY public-beta 4700 commit=${SHA}`,
  );
  const go = c('2026-11-09T02:00:00Z', 'owner-reply: go public-beta 4700');
  const vague = c(
    '2026-11-09T03:00:00Z',
    'owner-reply: stop: production build 4700 has a bad icon',
  );
  assert.equal(
    evaluate(ev([r1, go, vague]), {
      action: 'public-beta',
      build: 4700,
      now: at('2026-11-09T04:00:00Z'),
    }).state,
    'cancelled',
    'a cancel with the action word later in the text stops every action',
  );
  const scoped = c('2026-11-09T03:00:00Z', 'owner-reply: hold production 4700');
  assert.equal(
    evaluate(ev([r1, go, scoped]), {
      action: 'public-beta',
      build: 4700,
      now: at('2026-11-09T04:00:00Z'),
    }).state,
    'approved',
  );
});

test('cleanChecks fails closed: data days, a ramp, a low build, an incident, missing fields, a failed read', async () => {
  const {cleanChecks, cleanFailure, triageDays} = await import(
    '../lib/weekly-clean.mjs'
  );
  const block = {
    cleanIssueLabels: ['anomaly'],
    cleanIssueLabelPrefixes: ['incident:'],
  };
  const rollout = o =>
    JSON.stringify({
      active: false,
      build: 4924,
      productionBuilds: {ios: {build: 3774}, android: {versionCode: 4924}},
      ...o,
    });
  const issue = (n, labels, title, extra = {}) => ({
    number: n,
    labels: labels.map(name => ({name})),
    title,
    body: '',
    created_at: '2026-11-20T00:00:00Z',
    state: 'open',
    ...extra,
  });
  const seven = [
    '2026-11-18',
    '2026-11-19',
    '2026-11-20',
    '2026-11-21',
    '2026-11-22',
    '2026-11-23',
    '2026-11-24',
  ];
  const run = (o = {}) =>
    cleanChecks({
      build: o.build || 5000,
      version: o.version === undefined ? '3.2.6' : o.version,
      betaAt: '2026-11-18T00:00:00Z',
      block: o.block || block,
      cleanDays: 7,
      triage: o.triage || seven,
      readFile: () => o.rollout || rollout(),
      issuesSince: () => {
        if (o.throws) throw new Error('offline');
        return o.issues || [];
      },
    });
  assert.equal(cleanFailure(run()), '');
  assert.match(
    cleanFailure(run({triage: seven.slice(0, 6)})),
    /7 days of triage data/,
  );
  assert.match(
    cleanFailure(run({rollout: rollout({active: true})})),
    /no ramp in flight/,
  );
  assert.match(cleanFailure(run({build: 4900})), /above production/);
  assert.match(
    cleanFailure(run({rollout: JSON.stringify({active: false, build: 1})})),
    /no productionBuilds/,
  );
  assert.match(cleanFailure(run({block: {}})), /no cleanIssueLabels/);
  assert.match(
    cleanFailure(run({issues: [issue(9, ['incident:x'], 'ANR on 5000')]})),
    /names 5000/,
  );
  assert.match(
    cleanFailure(run({issues: [issue(9, ['incident:x'], 'ANR on 3.2.6')]})),
    /#9/,
    'the version string counts',
  );
  assert.match(
    cleanFailure(
      run({issues: [issue(9, ['anomaly'], 'drop on 5000', {state: 'closed'})]}),
    ),
    /#9 \(closed\)/,
    'a closed issue counts',
  );
  assert.equal(
    cleanFailure(
      run({issues: [issue(9, ['incident:x'], 'ANR on 3763 (3.2.3)')]}),
    ),
    '',
    'an older build does not count',
  );
  assert.equal(
    cleanFailure(run({issues: [issue(9, ['bug'], 'crash on 5000')]})),
    '',
    'no clean label, no block',
  );
  assert.match(cleanFailure(run({throws: true})), /cannot read the issues/);
  const comments = [
    {
      user: {login: 'omar-zarka'},
      created_at: '2026-11-19T20:00:00Z',
      body: 'run-health task=triage date=2026-11-19 status=DONE build=none',
    },
    {
      user: {login: 'omar-zarka'},
      created_at: '2026-11-20T20:00:00Z',
      body: 'run-health task=triage date=2026-11-20 status=FAILED',
    },
    {
      user: {login: 'omar-zarka'},
      created_at: '2026-11-16T20:00:00Z',
      body: 'run-health task=triage date=2026-11-16 status=DONE',
    },
    {
      user: {login: 'someone'},
      created_at: '2026-11-21T20:00:00Z',
      body: 'run-health task=triage date=2026-11-21 status=DONE',
    },
  ];
  assert.deepEqual(
    triageDays(comments, {owner: 'omar-zarka', since: '2026-11-18T00:00:00Z'}),
    ['2026-11-19'],
  );
});

test('a bare `hold prod` from the owner counts; a reply on the queue item counts', async () => {
  const bare = c('2026-11-09T00:00:00Z', 'hold prod');
  assert.equal(st([...base, PLANNED, bare], '2026-11-10T00:00:00Z'), 'held');
  const bareN = c('2026-11-09T00:00:00Z', 'hold prod 4644');
  assert.equal(
    st([...base, PLANNED, bareN], '2026-11-10T00:00:00Z'),
    'cancelled',
  );
  const other = {
    ...c('2026-11-09T00:00:00Z', 'hold prod'),
    user: {login: 'someone'},
  };
  assert.equal(
    st([...base, PLANNED, other], '2026-11-10T00:00:00Z'),
    'approved',
    'another login does not count',
  );
  const {queueCancels} = await import('../lib/weekly-clean.mjs');
  const got = queueCancels({
    owner: 'omar-zarka',
    since: '2026-11-01T00:00:00Z',
    issuesSince: () => [
      {
        number: 7,
        labels: [{name: 'owner-queue'}],
        body: 'x <!-- owner-queue:weekly-prod-4644 -->',
      },
      {number: 8, labels: [{name: 'owner-queue'}], body: 'another item'},
    ],
    commentsOf: n =>
      n === 7
        ? [c('2026-11-09T00:00:00Z', 'hold prod')]
        : [c('2026-11-09T00:00:00Z', 'hold prod')],
  });
  assert.equal(got.length, 1);
  assert.equal(got[0].kind, 'cancel');
});

test('a go prod for an older build does not end the hold of a newer one', () => {
  const hold = c('2026-11-05T00:00:00Z', 'owner-reply: hold prod');
  const goOld = c('2026-11-06T00:00:00Z', 'owner-reply: go prod 4600');
  assert.equal(
    st([...base, hold, goOld, PLANNED], '2026-11-10T00:00:00Z'),
    'held',
  );
  const goNew = c('2026-11-06T00:00:00Z', 'owner-reply: go prod 4644');
  assert.equal(
    st([...base, hold, goNew, PLANNED], '2026-11-10T00:00:00Z'),
    'approved',
  );
});

test('a notice older than seven days is planned again', () => {
  assert.equal(st([...base, PLANNED], '2026-11-16T13:00:00Z'), 'notice-due');
});
