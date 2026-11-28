// @ai
// The intake must not file a new issue for a signal of a known incident.
// It adds the signal to the incident's main issue (scripts/lib/incident-fold.mjs).
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  FOLD_START,
  parseFoldRows,
  planFold,
  planRecurrence,
  upsertFoldBlock,
} from '../lib/incident-fold.mjs';
import {fileSignal} from '../lib/triage-common.mjs';
import {parseMarker} from '../lib/incident-knowledge.mjs';
import {umbrellaBody} from '../incident-correlate.mjs';

const NOW = Date.parse('2026-11-28T12:00:00Z');

const mainIssue = (over = {}) => ({
  number: 187,
  title: '[incident] cold-start-hang — 67 signals across 3 lanes',
  state: 'open',
  closedAt: null,
  labels: [{name: 'incident'}, {name: 'incident:cold-start-hang'}],
  body: '## Incident: `cold-start-hang`\n\n<!-- incident-umbrella:cold-start-hang -->',
  ...over,
});

const sentrySignal = (id = 'QARIAHV2-Z9') => ({
  title: `[Sentry ${id}] slow-cold-start: boot took 31s`,
  body: `Sentry body\n\n<!-- sentry-triage-id:${id} -->`,
  labels: ['sentry', 'bug', 'severity:high'],
});

test('a signal of an incident with a main issue folds into it, no new issue', () => {
  const plan = planFold(sentrySignal(), [mainIssue()], {nowMs: NOW});
  assert.equal(plan.action, 'fold');
  assert.equal(plan.main.number, 187);
  assert.equal(plan.reopen, false);
  const rows = parseFoldRows(plan.body);
  assert.equal(rows.length, 1);
  assert.deepEqual(
    {lane: rows[0].lane, id: rows[0].id, first: rows[0].first},
    {lane: 'sentry', id: 'QARIAHV2-Z9', first: '2026-11-28'},
  );
  assert.match(plan.body, /Sentry ×1/);
  // The umbrella marker stays last, and the main issue never reads as a lane issue.
  assert.ok(
    plan.body.trimEnd().endsWith('<!-- incident-umbrella:cold-start-hang -->'),
  );
  assert.equal(parseMarker(plan.body), null);
});

test('fileSignal folds and does not file (dry run, no network)', () => {
  const r = fileSignal(sentrySignal(), {
    dryRun: true,
    umbrellas: [mainIssue()],
  });
  assert.equal(r.action, 'folded');
  assert.equal(r.main, 187);
});

test('the same signal is not folded twice', () => {
  const first = planFold(sentrySignal(), [mainIssue()], {nowMs: NOW});
  const again = planFold(sentrySignal(), [mainIssue({body: first.body})], {
    nowMs: NOW + 86400000,
  });
  assert.equal(again.action, 'skip');
  const other = planFold(
    sentrySignal('QARIAHV2-ZA'),
    [mainIssue({body: first.body})],
    {nowMs: NOW},
  );
  assert.equal(other.action, 'fold');
  assert.equal(parseFoldRows(other.body).length, 2);
});

test('a signal with no incident, or an incident with no main issue, is filed', () => {
  const plain = {
    title: '[Sentry QARIAHV2-Q1] TypeError: x is undefined',
    body: '<!-- sentry-triage-id:QARIAHV2-Q1 -->',
    labels: ['sentry'],
  };
  assert.equal(planFold(plain, [mainIssue()]).action, 'file');
  assert.equal(planFold(sentrySignal(), []).action, 'file');
});

test('a PostHog fault and a Play ANR fold into the same main issue', () => {
  const ph = {
    title: 'PostHog: discrete fault — boot not completed on 3.2.5',
    body: 'x\n\n<!-- posthog-triage-id:fault:boot_not_completed:3.2.5 -->',
    labels: ['posthog'],
  };
  const play = {
    title: '[Play ANR] nativePollOnce @ Input dispatching timed out',
    body: 'y\n<!-- play-vitals-id:abc123 -->',
    labels: ['play-store'],
  };
  const a = planFold(ph, [mainIssue()], {nowMs: NOW});
  const b = planFold(play, [mainIssue({body: a.body})], {nowMs: NOW});
  assert.equal(b.action, 'fold');
  const rows = parseFoldRows(b.body);
  assert.deepEqual(
    rows.map(r => `${r.prefix}=${r.id}`),
    [
      'posthog-triage-id=fault:boot_not_completed:3.2.5',
      'play-vitals-id=abc123',
    ],
  );
  assert.match(b.body, /Play vitals ×1 · PostHog ×1/);
});

test('a new signal reopens a closed main issue (reopen-on-recurrence)', () => {
  const closed = mainIssue({state: 'CLOSED', closedAt: '2026-11-20T00:00:00Z'});
  const plan = planFold(sentrySignal(), [closed], {nowMs: NOW});
  assert.equal(plan.action, 'fold');
  assert.equal(plan.reopen, true);
  assert.match(plan.comment, /Reopened/);
  // An open main issue wins over an older closed one.
  const open = mainIssue({number: 900});
  assert.equal(planFold(sentrySignal(), [closed, open]).main.number, 900);
});

test('a recurrence of a closed copy reopens the main issue, not the copy', () => {
  const copy = {
    number: 300,
    title: '[Sentry QARIAHV2-Z9] slow-cold-start',
    body: '<!-- sentry-triage-id:QARIAHV2-Z9 -->',
    labels: ['sentry', 'incident:cold-start-hang'],
  };
  const closed = mainIssue({state: 'CLOSED', closedAt: '2026-11-20T00:00:00Z'});
  const r = planRecurrence(copy, [closed], {lastSeenMs: NOW, nowMs: NOW});
  assert.equal(r.action, 'reopen-main');
  assert.equal(r.main.number, 187);
  assert.equal(parseFoldRows(r.body)[0].id, 'QARIAHV2-Z9');
  // Seen before the main issue closed: no reopen.
  const early = planRecurrence(copy, [closed], {
    lastSeenMs: Date.parse('2026-11-19T00:00:00Z'),
  });
  assert.equal(early.action, 'none');
  // Main issue open: record the copy once, then nothing.
  const rec = planRecurrence(copy, [mainIssue()], {
    lastSeenMs: NOW,
    nowMs: NOW,
  });
  assert.equal(rec.action, 'record');
  const again = planRecurrence(copy, [mainIssue({body: rec.body})], {
    lastSeenMs: NOW,
  });
  assert.equal(again.action, 'none');
  // No main issue: the copy reopens as before.
  assert.equal(
    planRecurrence(copy, [], {lastSeenMs: NOW}).action,
    'reopen-self',
  );
});

test('incident-correlate keeps the folded-signal table when it rewrites the body', () => {
  const withRows = upsertFoldBlock(mainIssue().body, [
    {
      lane: 'sentry',
      title: 't',
      prefix: 'sentry-triage-id',
      id: 'A',
      first: '2026-11-28',
      last: '2026-11-28',
    },
  ]);
  const block = withRows.slice(
    withRows.indexOf(FOLD_START),
    withRows.indexOf('<!-- incident-folds:end -->') + 27,
  );
  const body = umbrellaBody(
    'cold-start-hang',
    [{number: 1, title: 'x', marker: {source: 'sentry'}}],
    block,
  );
  assert.equal(parseFoldRows(body).length, 1);
  assert.ok(
    body.trimEnd().endsWith('<!-- incident-umbrella:cold-start-hang -->'),
  );
});
