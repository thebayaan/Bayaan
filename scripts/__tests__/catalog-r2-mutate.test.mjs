// @ai-generated
// Tests for scripts/catalog-r2-mutate.mjs. Run with node --test.
//   - The field guard (Sprint 47 Task 8): the live-catalog write refuses a
//     transform that changes more than its allowed fields.
//   - The audit-log append (Sprint 48 Task 4, TECH_DEBT #302): a conditional
//     write that reads again and retries on HTTP 412. A fake fetch stands in
//     for the Cloudflare REST API; no test uses the network.
// scripts/publish-to-public.sh strips this file with the script
// (STRIP_SCRIPTS_STATIC).
/* global Response -- the Node 18+ global; the fake fetch builds its answers with it */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  appendAuditEntry,
  fieldChanges,
  fieldProblems,
} from '../catalog-r2-mutate.mjs';

test('fieldProblems refuses any change outside the allowed fields', () => {
  const before = [{id: 'a', name: 'A', bio_en: 'x'}];
  assert.deepEqual(
    fieldProblems(
      before,
      [{id: 'a', name: 'A', bio_en: 'x', bio_ar: 'س'}],
      ['bio_ar'],
    ),
    [],
  );
  assert.deepEqual(
    fieldProblems(before, [{id: 'a', name: 'B', bio_en: 'x'}], ['bio_ar']),
    ['a: field "name" changed'],
  );
  assert.deepEqual(fieldProblems(before, [{id: 'a', name: 'A'}], ['bio_ar']), [
    'a: field "bio_en" changed',
  ]);
  assert.deepEqual(fieldProblems(before, [], []), ['reciter count 1 → 0']);
  assert.deepEqual(fieldProblems(before, [{id: 'b', name: 'A'}], []), [
    'row 0: id a → b',
  ]);
  assert.deepEqual(
    fieldChanges(
      before,
      [{id: 'a', name: 'A', bio_en: 'x', bio_ar: 'س'}],
      ['bio_ar', 'name_arabic'],
    ),
    {bio_ar: 1, name_arabic: 0},
  );
});

const URL_ = 'https://api.example.test/audit/audit-log.ndjson';

/**
 * A fake of the REST object API with one object. It honours If-Match and
 * If-None-Match on PUT like the S3 API of R2 does, and it records each call.
 * `beforePut(n)` runs before the n-th PUT: use it to play another writer.
 */
function fakeAuditStore({body = null, beforePut} = {}) {
  const store = {body, version: body === null ? 0 : 1, calls: []};
  const etag = () => `"etag-${store.version}"`;
  store.write = text => {
    store.body = text;
    store.version += 1;
  };
  store.fetch = async (url, init = {}) => {
    const method = init.method ?? 'GET';
    store.calls.push({
      method,
      url,
      headers: init.headers ?? {},
      body: init.body,
    });
    if (method === 'GET') {
      if (store.body === null) return new Response('', {status: 404});
      return new Response(store.body, {status: 200, headers: {etag: etag()}});
    }
    const puts = store.calls.filter(c => c.method === 'PUT').length;
    if (beforePut) beforePut(puts, store);
    const ifMatch = init.headers['If-Match'];
    const ifNoneMatch = init.headers['If-None-Match'];
    if (ifNoneMatch === '*' && store.body !== null) {
      return new Response('', {status: 412});
    }
    if (ifMatch !== undefined && (store.body === null || ifMatch !== etag())) {
      return new Response('', {status: 412});
    }
    store.write(init.body);
    return new Response('{"success":true}', {status: 200});
  };
  return store;
}

const LINE_A = '{"actor":"a","detail":"first"}\n';
const LINE_B = '{"actor":"b","detail":"other writer"}\n';
const LINE_C = '{"actor":"c","detail":"ours"}\n';

function sleeper() {
  const waits = [];
  const sleep = async ms => {
    waits.push(ms);
  };
  return {sleep, waits};
}

test('appendAuditEntry: the first write to a missing log uses If-None-Match: *', async () => {
  const store = fakeAuditStore();
  const {sleep, waits} = sleeper();
  const result = await appendAuditEntry({
    fetchImpl: store.fetch,
    url: URL_,
    token: 'tok',
    entryLine: LINE_A,
    sleep,
  });
  assert.equal(result.attempts, 1);
  const put = store.calls.find(c => c.method === 'PUT');
  assert.equal(put.headers['If-None-Match'], '*');
  assert.equal(put.headers['If-Match'], undefined);
  assert.equal(put.headers.Authorization, 'Bearer tok');
  assert.equal(store.body, LINE_A);
  assert.deepEqual(waits, []);
});

test('appendAuditEntry: a normal append sends If-Match with the ETag of the GET', async () => {
  const store = fakeAuditStore({body: LINE_A});
  const {sleep} = sleeper();
  await appendAuditEntry({
    fetchImpl: store.fetch,
    url: URL_,
    token: 'tok',
    entryLine: LINE_C,
    sleep,
  });
  assert.deepEqual(
    store.calls.map(c => c.method),
    ['GET', 'PUT'],
  );
  const put = store.calls[1];
  assert.equal(put.headers['If-Match'], '"etag-1"');
  assert.equal(put.headers['If-None-Match'], undefined);
  assert.equal(put.body, LINE_A + LINE_C);
  assert.equal(store.body, LINE_A + LINE_C);
});

test('appendAuditEntry: a missing newline on the entry is added', async () => {
  const store = fakeAuditStore({body: LINE_A});
  await appendAuditEntry({
    fetchImpl: store.fetch,
    url: URL_,
    token: 'tok',
    entryLine: LINE_C.trimEnd(),
    sleep: sleeper().sleep,
  });
  assert.equal(store.body, LINE_A + LINE_C);
});

test('appendAuditEntry: a 412 causes a new GET and keeps the other writer line', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    // The other writer appends after our first GET and before our first PUT.
    beforePut: (n, s) => {
      if (n === 1) s.write(LINE_A + LINE_B);
    },
  });
  const {sleep, waits} = sleeper();
  const result = await appendAuditEntry({
    fetchImpl: store.fetch,
    url: URL_,
    token: 'tok',
    entryLine: LINE_C,
    sleep,
  });
  assert.equal(result.attempts, 2);
  assert.deepEqual(
    store.calls.map(c => c.method),
    ['GET', 'PUT', 'GET', 'PUT'],
  );
  // The second PUT used the ETag of the second GET (the other writer's object).
  assert.equal(store.calls[1].headers['If-Match'], '"etag-1"');
  assert.equal(store.calls[3].headers['If-Match'], '"etag-2"');
  assert.equal(store.body, LINE_A + LINE_B + LINE_C);
  assert.equal(waits.length, 1);
  assert.ok(waits[0] >= 200 && waits[0] <= 800, `wait ${waits[0]} ms`);
});

test('appendAuditEntry: a 412 on the first write to a new log reads the new log again', async () => {
  const store = fakeAuditStore({
    // Another writer creates the log after our first GET returned 404.
    beforePut: (n, s) => {
      if (n === 1) s.write(LINE_B);
    },
  });
  const result = await appendAuditEntry({
    fetchImpl: store.fetch,
    url: URL_,
    token: 'tok',
    entryLine: LINE_C,
    sleep: sleeper().sleep,
  });
  assert.equal(result.attempts, 2);
  assert.equal(store.calls[1].headers['If-None-Match'], '*');
  assert.equal(store.calls[3].headers['If-Match'], '"etag-1"');
  assert.equal(store.body, LINE_B + LINE_C);
});

test('appendAuditEntry: three 412 answers throw an error that names #302', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    // A busy writer changes the log before every PUT of ours.
    beforePut: (n, s) => s.write(s.body + `{"busy":${n}}\n`),
  });
  const {sleep, waits} = sleeper();
  await assert.rejects(
    appendAuditEntry({
      fetchImpl: store.fetch,
      url: URL_,
      token: 'tok',
      entryLine: LINE_C,
      sleep,
    }),
    /#302/,
  );
  assert.equal(store.calls.filter(c => c.method === 'PUT').length, 3);
  assert.equal(store.calls.filter(c => c.method === 'GET').length, 3);
  // Our line never reached the log, and the other writer's lines are intact.
  assert.ok(!store.body.includes('"ours"'));
  // It waits between the tries, not after the last one.
  assert.equal(waits.length, 2);
  for (const ms of waits) assert.ok(ms >= 200 && ms <= 800, `wait ${ms} ms`);
});

test('appendAuditEntry: maxTries sets the number of tries', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    beforePut: (n, s) => s.write(s.body + LINE_B),
  });
  await assert.rejects(
    appendAuditEntry({
      fetchImpl: store.fetch,
      url: URL_,
      token: 'tok',
      entryLine: LINE_C,
      maxTries: 1,
      sleep: sleeper().sleep,
    }),
    /#302/,
  );
  assert.equal(store.calls.filter(c => c.method === 'PUT').length, 1);
});

test('appendAuditEntry: an error other than 412 stops at once, with no retry', async () => {
  const calls = [];
  const fetchImpl = async (url, init = {}) => {
    calls.push(init.method ?? 'GET');
    if (init.method === 'PUT') return new Response('', {status: 403});
    return new Response(LINE_A, {status: 200, headers: {etag: '"e"'}});
  };
  await assert.rejects(
    appendAuditEntry({
      fetchImpl,
      url: URL_,
      token: 'tok',
      entryLine: LINE_C,
      sleep: sleeper().sleep,
    }),
    /HTTP 403/,
  );
  assert.deepEqual(calls, ['GET', 'PUT']);
});

test('appendAuditEntry: a read error and a missing ETag throw before any write', async () => {
  const puts = [];
  const make =
    getRes =>
    async (url, init = {}) => {
      if (init.method === 'PUT') {
        puts.push(init);
        return new Response('', {status: 200});
      }
      return getRes();
    };
  await assert.rejects(
    appendAuditEntry({
      fetchImpl: make(() => new Response('', {status: 500})),
      url: URL_,
      token: 'tok',
      entryLine: LINE_C,
      sleep: sleeper().sleep,
    }),
    /read failed: HTTP 500/,
  );
  await assert.rejects(
    appendAuditEntry({
      fetchImpl: make(() => new Response(LINE_A, {status: 200})),
      url: URL_,
      token: 'tok',
      entryLine: LINE_C,
      sleep: sleeper().sleep,
    }),
    /no ETag/,
  );
  assert.equal(puts.length, 0);
});
