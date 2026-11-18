// @ai
//
// Tests for scripts/lib/workflow-red.mjs: the Steward's "red workflows" input
// (2026-11-18). A scheduled workflow that failed two runs in a row, or 3 of its
// last 8, gets one `info` owner-queue item; a third-party outage is lane a unless
// it failed 3 days in a row.
//
// Run:  node --test scripts/__tests__/workflow-red.test.mjs
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  errorLine,
  failedDaysInARow,
  failedStepsLine,
  isThirdPartyOutage,
  redItem,
  redKey,
  redVerdict,
  runMarker,
} from '../lib/workflow-red.mjs';
import {parseArgs} from '../workflow-red.mjs';

// Runs of one daily workflow, newest first: `pattern` is one letter for each day
// back from 2026-11-17 (F = failure, S = success, C = cancelled).
function daily(pattern, event = 'schedule') {
  const code = {F: 'failure', S: 'success', C: 'cancelled', T: 'timed_out'};
  return [...pattern].map((c, i) => ({
    id: 100 - i,
    event,
    status: 'completed',
    conclusion: code[c],
    created_at: new Date(Date.UTC(2026, 10, 17 - i, 16, 13)).toISOString(),
    html_url: `https://example.test/run/${100 - i}`,
  }));
}

test('red: the last two runs failed', () => {
  const v = redVerdict(daily('FFSSSSSS'));
  assert.equal(v.red, true);
  assert.equal(v.inARow, 2);
  assert.equal(v.why, 'the last 2 runs failed');
});

test('red: 3 of the last 8 failed, not in a row (the Diagnostics Watch, 11-10 to 11-17)', () => {
  // 11-17 F, 11-16 S, 11-15 S, 11-14 F, 11-13 F, 11-12 S, 11-11 S, 11-10 F
  const v = redVerdict(daily('FSSFFSSF'));
  assert.equal(v.red, true);
  assert.equal(v.inARow, 1);
  assert.equal(v.failedOfLast, 4);
  assert.equal(v.why, '4 of the last 8 runs failed');
});

test('not red: one failure, or 2 of the last 8; a ninth run does not count', () => {
  assert.equal(redVerdict(daily('FSSSSSSS')).red, false);
  assert.equal(redVerdict(daily('FSSFSSSS')).red, false);
  assert.equal(redVerdict(daily('FSSFSSSSF')).red, false);
});

test('a cancelled run is neither a pass nor a failure; timed_out is a failure', () => {
  assert.equal(redVerdict(daily('FCF')).inARow, 2);
  assert.equal(redVerdict(daily('TF')).red, true);
});

test('only schedule and workflow_run runs count', () => {
  const runs = [
    ...daily('S'),
    ...daily('FF', 'push').map(r => ({...r, id: r.id + 1000})),
  ];
  assert.equal(redVerdict(runs).red, false);
  assert.equal(redVerdict(daily('FF', 'workflow_run')).red, true);
});

test('failedDaysInARow counts back from the newest day, and a gap ends it', () => {
  assert.equal(failedDaysInARow(daily('FFFS')), 3);
  assert.equal(failedDaysInARow(daily('FSFF')), 1);
  assert.equal(failedDaysInARow(daily('SFF')), 0);
  const gap = daily('FF');
  gap[1].created_at = '2026-11-14T16:13:00.000Z';
  assert.equal(failedDaysInARow(gap), 1);
});

test('isThirdPartyOutage: a 5xx from Apple, Google, Sentry or PostHog', () => {
  assert.equal(
    isThirdPartyOutage(
      '✖ ASC 500 on /v1/apps/1594917787/customerReviews: An unexpected error occurred on the server side',
    ),
    true,
  );
  assert.equal(
    isThirdPartyOutage('Play Reporting API HTTP 503: Service Unavailable'),
    true,
  );
  assert.equal(isThirdPartyOutage('Sentry 502 Bad Gateway'), true);
  assert.equal(
    isThirdPartyOutage('✖ ASC 401 on /v1/apps: not authorized'),
    false,
  );
  assert.equal(isThirdPartyOutage('TypeError: x is undefined'), false);
  assert.equal(isThirdPartyOutage(null), false);
});

const LOG = [
  'Collect, correlate, digest\tUNKNOWN STEP\t2026-11-17T17:37:05.0373628Z ▶ sentry-triage  org=qariah',
  'Collect, correlate, digest\tUNKNOWN STEP\t2026-11-17T17:37:50.9050136Z ✖ ASC 500 on /v1/apps/1594917787/customerReviews: An unexpected error occurred on the server side.',
  'Collect, correlate, digest\tUNKNOWN STEP\t2026-11-17T17:37:50.9109552Z ##[error]Process completed with exit code 1.',
  "Collect, correlate, digest\tUNKNOWN STEP\t2026-11-17T17:38:56.8041893Z \u001b[36;1m  echo \"::error::Failed steps: $(echo $failed | tr '\\n' ' ')\"\u001b[0m",
  'Collect, correlate, digest\tUNKNOWN STEP\t2026-11-17T17:38:56.9000000Z ##[error]Failed steps: appstore-reviews=failure',
].join('\n');

test('errorLine: the first line that says what failed, with no prefix', () => {
  assert.equal(
    errorLine(LOG),
    '✖ ASC 500 on /v1/apps/1594917787/customerReviews: An unexpected error occurred on the server side.',
  );
  assert.equal(errorLine('all good\nnothing here'), null);
  assert.equal(
    errorLine(
      'x\tSTEP\t2026-11-17T00:00:00Z ##[error]Process completed with exit code 1.',
    ),
    null,
  );
});

test('failedStepsLine: the steps that the workflow names; a line of the script source does not count', () => {
  assert.equal(failedStepsLine(LOG), 'appstore-reviews=failure');
  assert.equal(failedStepsLine(LOG.split('\n').slice(0, 4).join('\n')), null);
});

const red = (extra = {}) => ({
  path: '.github/workflows/diagnostics-watch.yml',
  name: 'Diagnostics Watch',
  verdict: redVerdict(daily('FSSFFSSF')),
  run: {
    id: 44138867722,
    created_at: '2026-11-17T17:36:34Z',
    html_url: 'https://example.test/run/1',
  },
  step: 'Collect, correlate, digest › Fail when a step failed (appstore-reviews=failure)',
  error: errorLine(LOG),
  daysInARow: 1,
  ...extra,
});

test('redItem: an outage is lane a, with the date, and the key names the workflow file', () => {
  const it = redItem(red());
  assert.equal(it.key, 'workflow-red-diagnostics-watch.yml');
  assert.equal(redKey('.github/workflows/diagnostics-watch.yml'), it.key);
  assert.equal(it.lane, 'a');
  assert.equal(it.outage, true);
  assert.match(
    it.title,
    /^Workflow red: Diagnostics Watch \(diagnostics-watch\.yml\) — 4 of the last 8 runs failed$/,
  );
  assert.match(
    it.body,
    /Failing step: Collect, correlate, digest › Fail when a step failed \(appstore-reviews=failure\)/,
  );
  assert.match(
    it.body,
    /Error line: `✖ ASC 500 on \/v1\/apps\/1594917787\/customerReviews/,
  );
  assert.match(
    it.body,
    /Lane a: a third-party outage on 2026-11-17\. Nothing to do here/,
  );
  assert.ok(it.body.includes(`<!-- ${runMarker(44138867722)} -->`));
});

test('redItem: an outage that failed 3 days in a row is not lane a', () => {
  const it = redItem(red({daysInARow: 3}));
  assert.equal(it.outage, true);
  assert.equal(it.lane, null);
  assert.match(it.body, /repeats 3 days in a row/);
});

test('redItem: our own failure is not lane a; a missing log says how to read it', () => {
  const it = redItem(red({error: null, step: null}));
  assert.equal(it.lane, null);
  assert.match(it.body, /Failing step: not read/);
  assert.match(it.body, /gh run view 44138867722 -R <repo> --log-failed/);
});

test('parseArgs: --json and --hours; an unknown argument fails', () => {
  assert.deepEqual(parseArgs(['--json', '--hours=48']), {
    json: true,
    hours: 48,
  });
  assert.throws(() => parseArgs(['--days=2']), /unknown argument/);
});
