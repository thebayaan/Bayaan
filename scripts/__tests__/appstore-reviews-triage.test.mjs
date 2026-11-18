// @ai
//
// Tests for the App Store Connect outage path of the Diagnostics Watch
// (2026-11-18): scripts/lib/asc-client.mjs ascGetRetry + isAscOutage, and the
// fetchReviews / reportNotRead helpers of scripts/appstore-reviews-triage.mjs.
// Apple answered HTTP 500 on customerReviews on 11-13, 11-14 and 11-17, and each
// run went red. Now a 5xx or a network error gets three more tries (5 s, 15 s,
// 45 s), then a warning and exit 0. A 4xx still fails.
//
// Run:  node --test scripts/__tests__/appstore-reviews-triage.test.mjs
//
// The fetch is a stub that answers from a list, and `sleep` only records the wait:
// no test calls Apple or waits.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  ASC_RETRY_DELAYS_MS,
  ascGetRetry,
  isAscOutage,
} from '../lib/asc-client.mjs';
import {
  fetchReviews,
  notReadReason,
  reportNotRead,
} from '../appstore-reviews-triage.mjs';
import {notReadLines, renderBody} from '../triage-digest.mjs';
import {BUCKETS} from '../lib/triage-taxonomy.mjs';

const APP = '1594917787';
const PATH = `/v1/apps/${APP}/customerReviews`;

/** A fetch stub: each call takes the next answer. A number is an HTTP status. */
function stubFetch(answers) {
  const calls = [];
  const fetchImpl = async url => {
    calls.push(url);
    const a = answers[Math.min(calls.length - 1, answers.length - 1)];
    if (a instanceof Error) throw a;
    const status = typeof a === 'number' ? a : 200;
    const body =
      status === 200
        ? a
        : {
            errors: [
              {
                detail:
                  status >= 500
                    ? 'An unexpected error occurred on the server side'
                    : 'not allowed',
              },
            ],
          };
    return {ok: status >= 200 && status < 300, status, json: async () => body};
  };
  return {fetchImpl, calls};
}

function recorder() {
  const waits = [];
  return {waits, sleep: async ms => void waits.push(ms)};
}

test('the waits are 5 s, 15 s and 45 s', () => {
  assert.deepEqual([...ASC_RETRY_DELAYS_MS], [5000, 15000, 45000]);
});

test('isAscOutage: a 5xx and a network error are an outage; a 4xx is not', () => {
  assert.equal(isAscOutage({status: 500}), true);
  assert.equal(isAscOutage({status: 503}), true);
  assert.equal(isAscOutage({network: true}), true);
  assert.equal(isAscOutage({status: 401}), false);
  assert.equal(isAscOutage({status: 403}), false);
  assert.equal(isAscOutage(new Error('x')), false);
});

test('ascGetRetry: two 500s, then an answer; it waits 5 s and 15 s', async () => {
  const {fetchImpl, calls} = stubFetch([500, 500, {data: [{id: 'r1'}]}]);
  const {waits, sleep} = recorder();
  const body = await ascGetRetry(PATH, 'jwt', {fetchImpl, sleep});
  assert.deepEqual(body, {data: [{id: 'r1'}]});
  assert.equal(calls.length, 3);
  assert.deepEqual(waits, [5000, 15000]);
});

test('ascGetRetry: a network error is tried again', async () => {
  const {fetchImpl, calls} = stubFetch([
    new TypeError('fetch failed'),
    {data: []},
  ]);
  const {waits, sleep} = recorder();
  assert.deepEqual(await ascGetRetry(PATH, 'jwt', {fetchImpl, sleep}), {
    data: [],
  });
  assert.equal(calls.length, 2);
  assert.deepEqual(waits, [5000]);
});

test('ascGetRetry: four 500s throw the last error, with the status, the path and tries=4', async () => {
  const {fetchImpl, calls} = stubFetch([500]);
  const {waits, sleep} = recorder();
  await assert.rejects(
    ascGetRetry(`${PATH}?limit=100`, 'jwt', {fetchImpl, sleep}),
    e => {
      assert.equal(e.status, 500);
      assert.equal(e.path, PATH);
      assert.equal(e.tries, 4);
      assert.match(
        e.message,
        /^ASC 500 on \/v1\/apps\/1594917787\/customerReviews: An unexpected error/,
      );
      return true;
    },
  );
  assert.equal(calls.length, 4);
  assert.deepEqual(waits, [5000, 15000, 45000]);
});

test('ascGetRetry: a 401 throws at once, with no wait', async () => {
  const {fetchImpl, calls} = stubFetch([401, {data: []}]);
  const {waits, sleep} = recorder();
  await assert.rejects(
    ascGetRetry(PATH, 'jwt', {fetchImpl, sleep}),
    e => e.status === 401 && e.tries === 1,
  );
  assert.equal(calls.length, 1);
  assert.deepEqual(waits, []);
});

test('fetchReviews: an answer gives the reviews', async () => {
  const {fetchImpl} = stubFetch([{data: [{id: 'a'}, {id: 'b'}]}]);
  const got = await fetchReviews({
    jwt: 'j',
    appId: APP,
    fetchImpl,
    sleep: async () => {},
  });
  assert.deepEqual(got, {reviews: [{id: 'a'}, {id: 'b'}]});
});

test('fetchReviews: a 500 after every try is "not read", not an error', async () => {
  const {fetchImpl, calls} = stubFetch([500]);
  const {sleep} = recorder();
  const got = await fetchReviews({jwt: 'j', appId: APP, fetchImpl, sleep});
  assert.equal(calls.length, 4);
  assert.equal(got.reviews, undefined);
  assert.deepEqual(
    {...got.notRead, message: undefined},
    {
      status: '500',
      path: PATH,
      tries: 4,
      message: undefined,
    },
  );
});

test('fetchReviews: no answer at all is "not read" with the status "network error"', async () => {
  const {fetchImpl} = stubFetch([new TypeError('fetch failed')]);
  const got = await fetchReviews({
    jwt: 'j',
    appId: APP,
    fetchImpl,
    sleep: async () => {},
  });
  assert.equal(got.notRead.status, 'network error');
  assert.equal(got.notRead.path, PATH);
});

test('fetchReviews: a 403 still throws, so the step fails', async () => {
  const {fetchImpl} = stubFetch([403]);
  await assert.rejects(
    fetchReviews({jwt: 'j', appId: APP, fetchImpl, sleep: async () => {}}),
    e => e.status === 403,
  );
});

test('reportNotRead: a ::warning:: with the status and the path, one output line, one summary line', () => {
  const lines = [];
  const files = {};
  const reason = reportNotRead(
    {
      status: '500',
      path: PATH,
      tries: 4,
      message: 'ASC 500 on x:\nsecond line',
    },
    {
      env: {GITHUB_OUTPUT: 'out', GITHUB_STEP_SUMMARY: 'sum'},
      write: (f, t) => (files[f] = (files[f] || '') + t),
      out: l => lines.push(l),
      date: '2026-11-17',
    },
  );
  assert.equal(
    reason,
    `App Store reviews were not read on 2026-11-17: ASC 500 on ${PATH} after 4 tries (an Apple outage; the next run tries again)`,
  );
  assert.equal(lines.length, 1);
  assert.match(lines[0], /^::warning title=App Store reviews not read::/);
  assert.match(lines[0], /ASC 500 on \/v1\/apps\/1594917787\/customerReviews/);
  assert.equal(files.out, `not_read=${reason}\n`);
  assert.equal(files.out.split('\n').length, 2, 'one line in $GITHUB_OUTPUT');
  assert.equal(files.sum, `- ⚠️ ${reason}\n`);
});

test('reportNotRead: no GitHub files outside Actions', () => {
  const writes = [];
  reportNotRead(
    {status: '502', path: PATH, tries: 4, message: 'm'},
    {
      env: {},
      write: f => writes.push(f),
      out: () => {},
    },
  );
  assert.deepEqual(writes, []);
});

test('notReadReason never holds a newline', () => {
  assert.doesNotMatch(
    notReadReason({status: '500', path: 'a\nb', tries: 2}, 'd'),
    /\n/,
  );
});

test('the digest shows each source that was not read today at the top', () => {
  assert.deepEqual(notReadLines(''), []);
  assert.deepEqual(notReadLines(undefined), []);
  assert.deepEqual(notReadLines('one\n\n two \n'), ['one', 'two']);
  const buckets = Object.fromEntries(Object.keys(BUCKETS).map(k => [k, []]));
  const counts = {memberCounts: new Map(), waitingCounts: new Map()};
  const plain = renderBody(buckets, [], counts, '2026-11-17 08:20 UTC');
  assert.doesNotMatch(plain, /Not read today/);
  const reason = notReadReason(
    {status: '500', path: PATH, tries: 4},
    '2026-11-17',
  );
  const body = renderBody(buckets, [], counts, '2026-11-17 08:20 UTC', [
    reason,
  ]);
  assert.match(
    body,
    /> ⚠️ \*\*Not read today:\*\* App Store reviews were not read on 2026-11-17: ASC 500/,
  );
  assert.ok(body.indexOf('Not read today') < body.indexOf('What needs fixing'));
});
