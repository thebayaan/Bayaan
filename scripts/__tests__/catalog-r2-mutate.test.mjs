// @ai-generated
// Tests for scripts/catalog-r2-mutate.mjs. Run with node --test.
//   - The field guard (Sprint 47 Task 8): the live-catalog write refuses a
//     transform that changes more than its allowed fields.
//   - The nested field guard (Sprint 50, TECH_DEBT #326): a transform may
//     declare `allowedRewayahFields`, and any other changed field inside a
//     rewayah is a problem.
//   - The audit-log append (Sprint 48 Task 4, TECH_DEBT #302): a re-check of
//     the ETag before the PUT, a conditional PUT, a new try when another
//     writer changed the log, time limits and errors that the caller can tell
//     apart. A fake fetch stands in for the Cloudflare REST API; no test uses
//     the network.
// scripts/publish-to-public.sh strips this file with the script
// (STRIP_SCRIPTS_STATIC).
/* global Response, AbortSignal -- the Node 18+ globals; the fake fetch builds its answers with them */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  AuditAppendError,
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

// ---------------------------------------------------------------------------
// The nested field guard (TECH_DEBT #326)

const rewayah = (id, extra = {}) => ({
  id,
  name: `Rewayah ${id}`,
  server: `https://cdn.example/${id}`,
  surah_list: [1, 2],
  surah_metadata: [{surah: 1, is_full: true}],
  ...extra,
});
const reciterRow = (id, rewayat, extra = {}) => ({
  id,
  name: `Reciter ${id}`,
  rewayat,
  ...extra,
});
const clone = value => JSON.parse(JSON.stringify(value));

test('without allowedRewayahFields, any change inside rewayat is allowed (as before)', () => {
  const before = [reciterRow('a', [rewayah('w1')])];
  const after = clone(before);
  after[0].rewayat[0].surah_list = [1];
  after[0].rewayat.push(rewayah('w2'));
  assert.deepEqual(fieldProblems(before, after, ['rewayat']), []);
  assert.deepEqual(fieldProblems(before, after, ['rewayat'], undefined), []);
});

test('with allowedRewayahFields, a change in an allowed rewayah field passes', () => {
  const before = [reciterRow('a', [rewayah('w1'), rewayah('w2')])];
  const after = clone(before);
  after[0].rewayat[0].surah_metadata[0].added_at = '2026-10-20';
  after[0].rewayat[1].surah_metadata.push({surah: 2, is_full: true});
  assert.deepEqual(
    fieldProblems(before, after, ['rewayat'], ['surah_metadata']),
    [],
  );
  // The guard also accepts a catalog that did not change at all.
  assert.deepEqual(
    fieldProblems(before, clone(before), ['rewayat'], ['surah_metadata']),
    [],
  );
});

test('with allowedRewayahFields, a changed surah_list is a problem (the #326 case)', () => {
  const before = [reciterRow('a', [rewayah('w1'), rewayah('w2')])];
  const after = clone(before);
  after[0].rewayat[1].surah_list = [1, 2, 3];
  after[0].rewayat[1].surah_metadata[0].added_at = '2026-10-20';
  assert.deepEqual(
    fieldProblems(before, after, ['rewayat'], ['surah_metadata']),
    ['a: rewayah w2: field "surah_list" changed'],
  );
});

test('with allowedRewayahFields, an added or removed rewayah field is a problem', () => {
  const before = [reciterRow('a', [rewayah('w1')])];
  const added = clone(before);
  added[0].rewayat[0].created_at = '2026-10-20';
  assert.deepEqual(
    fieldProblems(before, added, ['rewayat'], ['surah_metadata']),
    ['a: rewayah w1: field "created_at" changed'],
  );
  const removed = clone(before);
  delete removed[0].rewayat[0].server;
  assert.deepEqual(
    fieldProblems(before, removed, ['rewayat'], ['surah_metadata']),
    ['a: rewayah w1: field "server" changed'],
  );
});

test('with allowedRewayahFields, the rewayah count, order and ids must not change', () => {
  const before = [reciterRow('a', [rewayah('w1'), rewayah('w2')])];
  const dropped = clone(before);
  dropped[0].rewayat.pop();
  assert.deepEqual(
    fieldProblems(before, dropped, ['rewayat'], ['surah_metadata']),
    ['a: rewayat count 2 → 1'],
  );
  const swapped = clone(before);
  swapped[0].rewayat.reverse();
  assert.deepEqual(
    fieldProblems(before, swapped, ['rewayat'], ['surah_metadata']),
    ['a: rewayah 0: id w1 → w2', 'a: rewayah 1: id w2 → w1'],
  );
});

test('with allowedRewayahFields, a rewayat that is not a list is a problem', () => {
  const before = [reciterRow('a', [rewayah('w1')])];
  const after = clone(before);
  after[0].rewayat = {w1: rewayah('w1')};
  assert.deepEqual(
    fieldProblems(before, after, ['rewayat'], ['surah_metadata']),
    ['a: field "rewayat" changed'],
  );
});

test('allowedRewayahFields does not open other reciter fields, or rewayat when it is not allowed', () => {
  const before = [reciterRow('a', [rewayah('w1')], {bio_en: 'x'})];
  const after = clone(before);
  after[0].bio_en = 'y';
  after[0].rewayat[0].surah_metadata[0].added_at = '2026-10-20';
  assert.deepEqual(
    fieldProblems(before, after, ['rewayat'], ['surah_metadata']),
    ['a: field "bio_en" changed'],
  );
  // `rewayat` is not in the allowed list: the nested list does not matter.
  assert.deepEqual(
    fieldProblems(before, after, ['bio_en'], ['surah_metadata']),
    ['a: field "rewayat" changed'],
  );
});

test('allowedRewayahFields must be a list of field names', () => {
  const before = [reciterRow('a', [rewayah('w1')])];
  for (const bad of ['surah_metadata', [1], null, {}]) {
    assert.deepEqual(fieldProblems(before, clone(before), ['rewayat'], bad), [
      'allowedRewayahFields is not a list of field names',
    ]);
  }
  // An empty list is valid: no rewayah field may change.
  const after = clone(before);
  after[0].rewayat[0].surah_metadata[0].added_at = '2026-10-20';
  assert.deepEqual(fieldProblems(before, after, ['rewayat'], []), [
    'a: rewayah w1: field "surah_metadata" changed',
  ]);
});

// A fixture transform with the shape of the Sprint 48 added_at backfill (a
// transform that may change only `rewayat`, and inside a rewayah only
// `surah_metadata`). The backfill itself ran on catalog v93 and was deleted in
// divergence batch C7 (TL-S14); the ops console now stamps added_at.
const ADDED_AT_FIELDS = ['rewayat'];
const ADDED_AT_REWAYAH_FIELDS = ['surah_metadata'];
const addSurahMetadata = (reciters, today) =>
  reciters.map(reciter => ({
    ...reciter,
    rewayat: reciter.rewayat.map(w => ({
      ...w,
      surah_metadata: w.surah_list.map(surah => ({
        surah,
        is_full: true,
        added_at: today,
      })),
    })),
  }));

test('the added_at transform output passes its own guard, and the guard sees a wrong change', () => {
  // A rewayah with no surah_metadata yet: the transform adds the rows.
  const w1 = rewayah('w1', {created_at: '2020-01-02T03:04:05.000Z'});
  delete w1.surah_metadata;
  const live = [reciterRow('a', [w1])];
  const reciters = addSurahMetadata(clone(live), '2026-10-20');
  assert.ok(
    reciters[0].rewayat[0].surah_metadata.length > 0,
    'the fixture produces rows',
  );
  assert.deepEqual(ADDED_AT_REWAYAH_FIELDS, ['surah_metadata']);
  assert.deepEqual(
    fieldProblems(live, reciters, ADDED_AT_FIELDS, ADDED_AT_REWAYAH_FIELDS),
    [],
  );

  // A transform bug inside a rewayah: the old guard cannot see it.
  const wrong = clone(reciters);
  wrong[0].rewayat[0].surah_list = [1];
  assert.deepEqual(fieldProblems(live, wrong, ADDED_AT_FIELDS), []);
  assert.deepEqual(
    fieldProblems(live, wrong, ADDED_AT_FIELDS, ADDED_AT_REWAYAH_FIELDS),
    ['a: rewayah w1: field "surah_list" changed'],
  );
});

const URL_ = 'https://api.example.test/audit/audit-log.ndjson';

/**
 * A fake of the REST object API with one object. Each call is recorded.
 *   - `beforeGet(n, store)` and `beforePut(n, store)` run before the n-th GET
 *     and PUT (n starts at 1): use them to play another writer.
 *   - By default the fake honours If-Match and If-None-Match on PUT like the
 *     S3 API of R2 does (what Cloudflare may do later).
 *   - `ignoreConditions: true` models the real REST route, which ignores both
 *     headers (probe 2026-10-20): every PUT overwrites.
 */
function fakeAuditStore({
  body = null,
  beforeGet,
  beforePut,
  ignoreConditions = false,
} = {}) {
  const store = {body, version: body === null ? 0 : 1, calls: []};
  const etag = () => `"etag-${store.version}"`;
  store.write = text => {
    store.body = text;
    store.version += 1;
  };
  const count = method => store.calls.filter(c => c.method === method).length;
  store.count = count;
  store.fetch = async (url, init = {}) => {
    const method = init.method ?? 'GET';
    store.calls.push({
      method,
      url,
      headers: init.headers ?? {},
      body: init.body,
      signal: init.signal,
    });
    if (method === 'GET') {
      if (beforeGet) beforeGet(count('GET'), store);
      if (store.body === null) return new Response('', {status: 404});
      return new Response(store.body, {status: 200, headers: {etag: etag()}});
    }
    if (beforePut) beforePut(count('PUT'), store);
    if (!ignoreConditions) {
      const ifMatch = init.headers['If-Match'];
      const ifNoneMatch = init.headers['If-None-Match'];
      if (ifNoneMatch === '*' && store.body !== null) {
        return new Response('', {status: 412});
      }
      if (
        ifMatch !== undefined &&
        (store.body === null || ifMatch !== etag())
      ) {
        return new Response('', {status: 412});
      }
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

const methods = store => store.calls.map(c => c.method);

function append(store, extra = {}) {
  return appendAuditEntry({
    fetchImpl: store.fetch,
    url: URL_,
    token: 'tok',
    entryLine: LINE_C,
    sleep: sleeper().sleep,
    ...extra,
  });
}

function assertWaitInRange(ms) {
  assert.ok(ms >= 200 && ms <= 800, `wait ${ms} ms`);
}

test('appendAuditEntry: the first write to a missing log uses If-None-Match: *', async () => {
  const store = fakeAuditStore();
  const {sleep, waits} = sleeper();
  const result = await append(store, {entryLine: LINE_A, sleep});
  assert.equal(result.attempts, 1);
  assert.deepEqual(methods(store), ['GET', 'GET', 'PUT']);
  const put = store.calls[2];
  assert.equal(put.headers['If-None-Match'], '*');
  assert.equal(put.headers['If-Match'], undefined);
  assert.equal(put.headers.Authorization, 'Bearer tok');
  assert.equal(store.body, LINE_A);
  assert.deepEqual(waits, []);
});

test('appendAuditEntry: a normal append sends If-Match with the ETag of the GET', async () => {
  const store = fakeAuditStore({body: LINE_A});
  await append(store);
  assert.deepEqual(methods(store), ['GET', 'GET', 'PUT']);
  const put = store.calls[2];
  assert.equal(put.headers['If-Match'], '"etag-1"');
  assert.equal(put.headers['If-None-Match'], undefined);
  assert.equal(put.body, LINE_A + LINE_C);
  assert.equal(store.body, LINE_A + LINE_C);
});

test('appendAuditEntry: a missing newline on the entry is added', async () => {
  const store = fakeAuditStore({body: LINE_A});
  await append(store, {entryLine: LINE_C.trimEnd()});
  assert.equal(store.body, LINE_A + LINE_C);
});

test('appendAuditEntry: an old log without a final newline gets one before the new line', async () => {
  const store = fakeAuditStore({body: LINE_A.trimEnd()});
  await append(store);
  assert.equal(store.body, LINE_A + LINE_C);
  // An empty old body gets no extra newline, and a clean log gets only one.
  const empty = fakeAuditStore({body: ''});
  await append(empty);
  assert.equal(empty.body, LINE_C);
});

test('appendAuditEntry: a changed ETag at the re-check starts again, with no PUT of the old body', async () => {
  // The real REST route: it ignores the conditional headers. The re-check is
  // the only protection. The other writer appends between our two GETs.
  const store = fakeAuditStore({
    body: LINE_A,
    ignoreConditions: true,
    beforeGet: (n, s) => {
      if (n === 2) s.write(LINE_A + LINE_B);
    },
  });
  const {sleep, waits} = sleeper();
  const result = await append(store, {sleep});
  assert.equal(result.attempts, 2);
  assert.deepEqual(methods(store), ['GET', 'GET', 'GET', 'GET', 'PUT']);
  assert.equal(store.count('PUT'), 1);
  assert.equal(store.calls[4].headers['If-Match'], '"etag-2"');
  assert.equal(store.body, LINE_A + LINE_B + LINE_C);
  assert.equal(waits.length, 1);
  assertWaitInRange(waits[0]);
});

test('appendAuditEntry: a log that appears between the two GETs of a missing log starts again', async () => {
  const store = fakeAuditStore({
    ignoreConditions: true,
    beforeGet: (n, s) => {
      if (n === 2) s.write(LINE_B);
    },
  });
  const result = await append(store);
  assert.equal(result.attempts, 2);
  assert.equal(store.count('PUT'), 1);
  assert.equal(store.calls.at(-1).headers['If-Match'], '"etag-1"');
  assert.equal(store.body, LINE_B + LINE_C);
});

test('appendAuditEntry: a changed ETag at every re-check throws after maxTries and never writes', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    ignoreConditions: true,
    // A busy writer changes the log before every second GET.
    beforeGet: (n, s) => {
      if (n % 2 === 0) s.write(s.body + `{"busy":${n}}\n`);
    },
  });
  const {sleep, waits} = sleeper();
  await assert.rejects(append(store, {sleep}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.match(error.message, /#302/);
    assert.equal(error.maybeWritten, false);
    return true;
  });
  assert.equal(store.count('PUT'), 0);
  assert.equal(store.count('GET'), 6);
  assert.ok(!store.body.includes('"ours"'));
  assert.equal(waits.length, 2); // between the tries, not after the last one
  waits.forEach(assertWaitInRange);
});

test('appendAuditEntry: if Cloudflare honours the condition, a 412 starts again and keeps the other writer line', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    // The other writer appends after our re-check and before our first PUT.
    beforePut: (n, s) => {
      if (n === 1) s.write(LINE_A + LINE_B);
    },
  });
  const {sleep, waits} = sleeper();
  const result = await append(store, {sleep});
  assert.equal(result.attempts, 2);
  assert.deepEqual(methods(store), ['GET', 'GET', 'PUT', 'GET', 'GET', 'PUT']);
  assert.equal(store.calls[2].headers['If-Match'], '"etag-1"');
  assert.equal(store.calls[5].headers['If-Match'], '"etag-2"');
  assert.equal(store.body, LINE_A + LINE_B + LINE_C);
  assert.equal(waits.length, 1);
  assertWaitInRange(waits[0]);
});

test('appendAuditEntry: if Cloudflare honours the condition, a 412 on a new log reads it again', async () => {
  const store = fakeAuditStore({
    beforePut: (n, s) => {
      if (n === 1) s.write(LINE_B);
    },
  });
  const result = await append(store);
  assert.equal(result.attempts, 2);
  assert.equal(store.calls[2].headers['If-None-Match'], '*');
  assert.equal(store.calls.at(-1).headers['If-Match'], '"etag-1"');
  assert.equal(store.body, LINE_B + LINE_C);
});

test('appendAuditEntry: three 412 answers throw an error that names #302', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    beforePut: (n, s) => s.write(s.body + `{"busy":${n}}\n`),
  });
  const {sleep, waits} = sleeper();
  await assert.rejects(append(store, {sleep}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.match(error.message, /#302/);
    assert.equal(error.maybeWritten, false);
    return true;
  });
  assert.equal(store.count('PUT'), 3);
  assert.equal(store.count('GET'), 6);
  assert.ok(!store.body.includes('"ours"'));
  assert.equal(waits.length, 2);
  waits.forEach(assertWaitInRange);
});

test('appendAuditEntry: maxTries sets the number of tries', async () => {
  const store = fakeAuditStore({
    body: LINE_A,
    beforePut: (n, s) => s.write(s.body + LINE_B),
  });
  await assert.rejects(append(store, {maxTries: 1}), /#302/);
  assert.equal(store.count('PUT'), 1);
});

test('appendAuditEntry: an HTTP error other than 412 stops at once, with the line not written', async () => {
  const calls = [];
  const fetchImpl = async (url, init = {}) => {
    calls.push(init.method ?? 'GET');
    if (init.method === 'PUT') return new Response('', {status: 403});
    return new Response(LINE_A, {status: 200, headers: {etag: '"e"'}});
  };
  await assert.rejects(append({}, {fetchImpl}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.match(error.message, /HTTP 403/);
    assert.equal(error.maybeWritten, false);
    return true;
  });
  assert.deepEqual(calls, ['GET', 'GET', 'PUT']);
});

test('appendAuditEntry: an HTTP 5xx on the PUT says that the line MAY be in the log, and does not retry', async () => {
  const calls = [];
  const fetchImpl = async (url, init = {}) => {
    calls.push(init.method ?? 'GET');
    if (init.method === 'PUT') return new Response('', {status: 503});
    return new Response(LINE_A, {status: 200, headers: {etag: '"e"'}});
  };
  await assert.rejects(append({}, {fetchImpl}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.equal(error.maybeWritten, true);
    assert.match(error.message, /HTTP 503.*MAY already be in the log/);
    return true;
  });
  assert.equal(calls.filter(c => c === 'PUT').length, 1);
});

test('appendAuditEntry: a PUT that throws says that the line MAY be in the log, and does not retry', async () => {
  const calls = [];
  const fetchImpl = async (url, init = {}) => {
    calls.push(init.method ?? 'GET');
    if (init.method === 'PUT') throw new TypeError('fetch failed');
    return new Response(LINE_A, {status: 200, headers: {etag: '"e"'}});
  };
  await assert.rejects(append({}, {fetchImpl}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.equal(error.maybeWritten, true);
    assert.match(error.message, /fetch failed.*MAY already be in the log/);
    assert.ok(error.cause instanceof TypeError);
    return true;
  });
  assert.deepEqual(calls, ['GET', 'GET', 'PUT']);
});

test('appendAuditEntry: a read error and a missing ETag throw before any write, with the line not written', async () => {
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
  const cases = [
    [() => new Response('', {status: 500}), /read failed: HTTP 500/],
    [() => new Response(LINE_A, {status: 200}), /no ETag/],
    [
      () => {
        throw new TypeError('fetch failed');
      },
      /read failed: fetch failed/,
    ],
  ];
  for (const [getRes, pattern] of cases) {
    await assert.rejects(append({}, {fetchImpl: make(getRes)}), error => {
      assert.ok(error instanceof AuditAppendError);
      assert.equal(error.maybeWritten, false);
      assert.match(error.message, pattern);
      return true;
    });
  }
  assert.equal(puts.length, 0);
});

test('appendAuditEntry: every fetch has a 30 s time limit', async () => {
  const store = fakeAuditStore({body: LINE_A});
  await append(store);
  assert.equal(store.calls.length, 3);
  for (const call of store.calls) {
    assert.ok(call.signal instanceof AbortSignal);
    assert.equal(call.signal.aborted, false);
  }
});

test('appendAuditEntry: a hanging GET times out with the line not written', async () => {
  const fetchImpl = (url, init) =>
    new Promise((resolve, reject) => {
      init.signal.addEventListener('abort', () => reject(init.signal.reason));
    });
  await assert.rejects(append({}, {fetchImpl, timeoutMs: 20}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.equal(error.maybeWritten, false);
    assert.match(error.message, /read failed: timed out after 20 ms/);
    return true;
  });
});

test('appendAuditEntry: a hanging PUT times out and says that the line MAY be in the log', async () => {
  const fetchImpl = (url, init = {}) => {
    if (init.method !== 'PUT') {
      return Promise.resolve(
        new Response(LINE_A, {status: 200, headers: {etag: '"e"'}}),
      );
    }
    return new Promise((resolve, reject) => {
      init.signal.addEventListener('abort', () => reject(init.signal.reason));
    });
  };
  await assert.rejects(append({}, {fetchImpl, timeoutMs: 20}), error => {
    assert.ok(error instanceof AuditAppendError);
    assert.equal(error.maybeWritten, true);
    assert.match(error.message, /timed out after 20 ms.*MAY already be in/);
    return true;
  });
});
