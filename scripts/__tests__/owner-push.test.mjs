#!/usr/bin/env node
// @ai
//
// scripts/__tests__/owner-push.test.mjs
// -------------------------------------
// Pure-function tests for scripts/lib/owner-push.mjs, the list, get and
// delete of scripts/signals/lib/sigv4.mjs, and the usage exits of
// scripts/owner-push.mjs (no GitHub call, no push).
//
// Run:  node --test scripts/__tests__/owner-push.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {
  NOT_DELIVERED_PREFIX,
  PUSHED_PREFIX,
  PUSH_URL,
  badgeCount,
  classifySend,
  isPushEndpoint,
  isPushedComment,
  itemPayload,
  parseArgs,
  replyLine,
  resultLine,
  sendError,
  subscriptionOf,
  testPayload,
} from '../lib/owner-push.mjs';
import {parseQueueIssue} from '../lib/owner-queue.mjs';
import {
  canonicalQuery,
  deleteSignalsKey,
  getSignalsJson,
  listSignalsKeys,
  signV4,
} from '../signals/lib/sigv4.mjs';

const SCRIPT = fileURLToPath(new URL('../owner-push.mjs', import.meta.url));
const AT = '2026-11-17T21:00:00Z';
const ENDPOINT = 'https://web.push.apple.com/QGuQyavXutnMH8sW4Bp0Dq-abc';
const KEYS = {
  p256dh:
    'BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM',
  auth: 'tBHItJI5svbpez7KI4CCXg',
};

const issue = (over = {}) => ({
  number: 981,
  title: 'Approve the public beta of build 4644',
  state: 'open',
  body: [
    '<!-- owner-queue:approve-4644 -->',
    '',
    '- kind: decision',
    '- priority: P1',
    '',
    'The Auditor marked 4644 READY.',
    '',
    '## Reply',
    '',
    '`owner-reply: go 4644` | `owner-reply: hold 4644` (with a reason)',
    '',
    '_Filed by `scripts/owner-queue.mjs`._',
  ].join('\n'),
  labels: [
    {name: 'owner-queue'},
    {name: 'decision'},
    {name: 'priority:P1'},
    {name: 'escalated'},
  ],
  assignees: [{login: 'omar-zarka'}],
  ...over,
});

describe('the payload', () => {
  it('has the number, the priority and the title, the exact reply texts, the Needs you link and the count', () => {
    const p = itemPayload(parseQueueIssue(issue()), {count: 3});
    assert.deepEqual(p, {
      title: '#981 P1: Approve the public beta of build 4644',
      body: 'Reply: owner-reply: go 4644 | owner-reply: hold 4644',
      url: '/pipeline#needs-you',
      count: 3,
      tag: 'owner-queue-981',
    });
    assert.equal(PUSH_URL, '/pipeline#needs-you');
  });

  it('keeps one line and cuts a long title', () => {
    const p = itemPayload(parseQueueIssue(issue({title: 'x'.repeat(300)})), {
      count: 1,
    });
    assert.ok(p.title.length <= 120);
    assert.ok(p.title.endsWith('…'));
    const noReply = parseQueueIssue(issue({body: 'no reply section'}));
    assert.equal(replyLine(noReply), '');
    assert.equal(
      itemPayload(noReply, {count: 0}).body,
      'Open the issue to answer.',
    );
  });

  it('has a test payload that says nothing needs the owner', () => {
    const p = testPayload({count: 2, at: AT});
    assert.equal(p.url, PUSH_URL);
    assert.equal(p.count, 2);
    assert.match(p.body, /Nothing needs you/);
  });
});

describe('the badge count', () => {
  it('counts the open items assigned to the owner, without case', () => {
    const items = [
      issue(),
      issue({number: 2, assignees: [{login: 'Omar-Zarka'}]}),
      issue({number: 3, assignees: []}),
      issue({number: 4, assignees: [{login: 'someone'}]}),
    ].map(parseQueueIssue);
    assert.equal(badgeCount(items, 'omar-zarka'), 2);
    assert.equal(badgeCount(items, ''), 0);
  });
});

describe('the devices', () => {
  it('takes only https endpoints of a push service', () => {
    assert.equal(isPushEndpoint(ENDPOINT), true);
    assert.equal(isPushEndpoint('https://fcm.googleapis.com/fcm/send/x'), true);
    for (const bad of [
      'http://web.push.apple.com/x',
      'https://evil.example/x',
      'https://web.push.apple.com.evil.example/x',
      'https://web.push.apple.com:444/x',
      'nope',
    ])
      assert.equal(isPushEndpoint(bad), false, bad);
  });

  it('reads a stored record, and refuses a broken one', () => {
    const rec = {
      subscription: {endpoint: ENDPOINT, expirationTime: null, keys: KEYS},
      email: 'a@b',
      createdAt: AT,
    };
    assert.deepEqual(subscriptionOf(rec), {endpoint: ENDPOINT, keys: KEYS});
    assert.equal(subscriptionOf(null), null);
    assert.equal(
      subscriptionOf({
        subscription: {endpoint: 'https://evil.example/x', keys: KEYS},
      }),
      null,
    );
    assert.equal(
      subscriptionOf({subscription: {endpoint: ENDPOINT, keys: {p256dh: 1}}}),
      null,
    );
  });
});

describe('the result line', () => {
  it('reads "Pushed to" when at least one device got it', () => {
    assert.equal(
      resultLine({devices: 1, sent: 1, gone: 0, failed: []}, AT),
      `Pushed to 1 device(s) ${AT}`,
    );
    assert.equal(
      resultLine({devices: 3, sent: 1, gone: 1, failed: ['HTTP 500']}, AT),
      `Pushed to 1 device(s) ${AT} (1 expired device(s) removed; 1 failed: HTTP 500)`,
    );
    assert.equal(
      isPushedComment(
        resultLine({devices: 1, sent: 1, gone: 0, failed: []}, AT),
      ),
      true,
    );
  });

  it('reads "Push not delivered" with the reason otherwise', () => {
    assert.equal(
      resultLine({devices: 0, sent: 0, gone: 0, failed: []}, AT),
      `Push not delivered: no device ${AT}`,
    );
    assert.equal(
      resultLine({devices: 2, sent: 0, gone: 1, failed: ['HTTP 403']}, AT),
      `Push not delivered: 1 expired device(s), removed; failed: HTTP 403 ${AT}`,
    );
    assert.equal(
      resultLine(
        {
          devices: 0,
          sent: 0,
          gone: 0,
          failed: [],
          error: 'a VAPID key is missing (VAPID_PRIVATE_KEY)',
        },
        AT,
      ),
      `Push not delivered: a VAPID key is missing (VAPID_PRIVATE_KEY) ${AT}`,
    );
    assert.equal(
      isPushedComment(`${NOT_DELIVERED_PREFIX}no device ${AT}`),
      false,
    );
    assert.ok(PUSHED_PREFIX.startsWith('Pushed to'));
  });

  it('maps the push service answers: 2xx sent, 404 and 410 gone, else failed', () => {
    assert.equal(classifySend(201), 'sent');
    assert.equal(classifySend(404), 'gone');
    assert.equal(classifySend(410), 'gone');
    assert.equal(classifySend(403), 'failed');
    assert.equal(classifySend(0), 'failed');
  });

  it('never puts an endpoint in a reason', () => {
    assert.equal(sendError({statusCode: 413}), 'HTTP 413');
    assert.equal(
      sendError(new Error(`connect ETIMEDOUT ${ENDPOINT}`)),
      'connect ETIMEDOUT <url>',
    );
  });
});

describe('the arguments', () => {
  it('takes an issue or --test, and --dry-run', () => {
    assert.deepEqual(parseArgs(['--issue=981']), {
      issue: 981,
      test: false,
      dryRun: false,
      subscriptionFile: null,
    });
    assert.deepEqual(parseArgs(['#981', '--dry-run']), {
      issue: 981,
      test: false,
      dryRun: true,
      subscriptionFile: null,
    });
    assert.deepEqual(parseArgs(['--test', '--subscription-file=s.json']), {
      issue: null,
      test: true,
      dryRun: false,
      subscriptionFile: 's.json',
    });
    assert.throws(() => parseArgs([]), /--test/);
    assert.throws(() => parseArgs(['--test', '--issue=1']), /not both/);
    assert.throws(() => parseArgs(['--issue=0']), /positive/);
    assert.throws(() => parseArgs(['--bogus']), /unknown argument/);
  });

  it('exits 2 on a usage error, before any call', () => {
    const r = spawnSync(process.execPath, [SCRIPT], {
      encoding: 'utf8',
      env: {...process.env, GH_TOKEN: 'x'},
    });
    assert.equal(r.status, 2);
    assert.match(r.stderr, /usage:/);
  });
});

// ---------------------------------------------------------------------------
// The bucket calls (sigv4.mjs): list, get and delete with a fake fetch
// ---------------------------------------------------------------------------

const ENV = {
  SIGNALS_R2_ACCOUNT_ID: 'example',
  SIGNALS_R2_ACCESS_KEY_ID: 'id',
  SIGNALS_R2_SECRET_ACCESS_KEY: 'secret',
  SIGNALS_R2_BUCKET: 'bkt',
};

describe('sigv4: list, get and delete', () => {
  it('signs a query string: the AWS ListObjects example gives the documented signature', () => {
    const empty =
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
    const {signature} = signV4({
      method: 'GET',
      path: '/',
      query: canonicalQuery({prefix: 'J', 'max-keys': 2}),
      headers: {
        host: 'examplebucket.s3.amazonaws.com',
        'x-amz-content-sha256': empty,
        'x-amz-date': '20130524T000000Z',
      },
      payloadHash: empty,
      accessKeyId: 'AKIA' + 'IOSFODNN7EXAMPLE',
      secretAccessKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
      region: 'us-east-1',
    });
    assert.equal(
      signature,
      '34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7',
    );
    assert.equal(
      canonicalQuery({
        prefix: 'push/subscriptions/',
        'list-type': 2,
        x: undefined,
      }),
      'list-type=2&prefix=push%2Fsubscriptions%2F',
    );
  });

  it('lists every page of a prefix', async () => {
    const calls = [];
    const pages = [
      '<ListBucketResult><Contents><Key>push/subscriptions/a.json</Key></Contents><IsTruncated>true</IsTruncated><NextContinuationToken>t/1=</NextContinuationToken></ListBucketResult>',
      '<ListBucketResult><Contents><Key>push/subscriptions/b&amp;c.json</Key></Contents><IsTruncated>false</IsTruncated></ListBucketResult>',
    ];
    const fetchImpl = async (url, init) => {
      calls.push({url, init});
      return {ok: true, status: 200, text: async () => pages[calls.length - 1]};
    };
    const keys = await listSignalsKeys('push/subscriptions/', ENV, {fetchImpl});
    assert.deepEqual(keys, [
      'push/subscriptions/a.json',
      'push/subscriptions/b&c.json',
    ]);
    assert.equal(
      calls[0].url,
      'https://example.r2.cloudflarestorage.com/bkt?list-type=2&prefix=push%2Fsubscriptions%2F',
    );
    assert.equal(
      calls[1].url,
      'https://example.r2.cloudflarestorage.com/bkt?continuation-token=t%2F1%3D&list-type=2&prefix=push%2Fsubscriptions%2F',
    );
    assert.equal(calls[0].init.method, 'GET');
    assert.match(
      calls[0].init.headers.authorization,
      /SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/,
    );
  });

  it('gets JSON (null when absent) and deletes a key', async () => {
    const seen = [];
    const fetchImpl = async (url, init) => {
      seen.push(`${init.method} ${url}`);
      if (url.endsWith('/missing.json'))
        return {ok: false, status: 404, text: async () => ''};
      if (init.method === 'DELETE') return {ok: true, status: 204};
      return {ok: true, status: 200, text: async () => '{"a":1}'};
    };
    assert.deepEqual(
      await getSignalsJson('push/subscriptions/x.json', ENV, {fetchImpl}),
      {a: 1},
    );
    assert.equal(
      await getSignalsJson('push/subscriptions/missing.json', ENV, {fetchImpl}),
      null,
    );
    assert.deepEqual(
      await deleteSignalsKey('push/subscriptions/x.json', ENV, {fetchImpl}),
      {status: 204},
    );
    assert.deepEqual(seen, [
      'GET https://example.r2.cloudflarestorage.com/bkt/push/subscriptions/x.json',
      'GET https://example.r2.cloudflarestorage.com/bkt/push/subscriptions/missing.json',
      'DELETE https://example.r2.cloudflarestorage.com/bkt/push/subscriptions/x.json',
    ]);
    await assert.rejects(
      listSignalsKeys('p/', ENV, {
        fetchImpl: async () => ({ok: false, status: 403}),
      }),
      /answered 403 to a list/,
    );
    await assert.rejects(
      getSignalsJson('k', {}, {fetchImpl}),
      /SIGNALS_R2_\* key is missing/,
    );
  });
});
