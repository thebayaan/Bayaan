// @ai
// Tests for scripts/signals/email-digest.mjs: the text from a snapshot, a
// missing section, the message format and the curl config. The data is synthetic.
/* global Buffer */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {
  curlConfig,
  digest,
  fmt,
  message,
  recipients,
} from '../signals/email-digest.mjs';

const days = Array.from(
  {length: 15},
  (_, i) => `2026-10-${String(i + 10).padStart(2, '0')}`,
);
const series = (a, b) => days.map((_, i) => (i === 14 ? b : a));
const ok = data => ({status: 'ok', source: 't', ms: 1, data});
const snap = () => ({
  dataThrough: '2026-10-24',
  sections: {
    active: ok({
      days,
      total: {
        dau: series(869, 768),
        wau: series(3290, 3144),
        mau: series(8275, 8420),
      },
    }),
    listens: ok({
      v1Before: {plays: 1000},
      days,
      total: {
        v1: days.map(() => 10),
        v2: days.map((_, i) => (i === 14 ? '<5' : 100)),
      },
      cumulative: {v1: [150], v2: [1400]},
    }),
    card: ok({
      liveBuilds: {
        minPeople: 50,
        rows: [
          {
            platform: 'iOS',
            version: '3.2.1',
            build: '1718',
            d7: 1621,
            d30: 4539,
          },
        ],
        other: {builds: 19, d7: '<5', d30: 44},
      },
      journeyWindows: [{key: 'opened', label: 'Opened', d7: 2932, d30: 8263}],
      usage: [
        {label: 'Recitations', key: 'plays', day: 1, week: 20680, month: 9},
      ],
    }),
    focus: ok({
      focus: {title: 'Android freezes under Google limit'},
      metric: {d7: 0.0198},
    }),
  },
});

test('digest: the numbers, the week before, and the subject', () => {
  const {subject, text} = digest(snap());
  assert.equal(subject, 'Qariah · 3,144 weekly · 670 listens in 7 days');
  assert.match(text, /^Data through 2026-10-24/);
  assert.match(
    text,
    /ACTIVE {4}DAU 768 \(869\) · WAU 3,144 \(3,290\) · MAU 8,420 \(8,275\)/,
  );
  // 1,000 + 150 + 1,400; a "<5" day adds nothing to the 7 days
  assert.match(text, /LISTENS {3}2,550 since launch · 670 in 7 days \(770\)/);
  assert.match(text, /iOS 1718 \(3\.2\.1\): 1,621 · 4,539/);
  assert.match(text, /19 other builds: <5 · 44/);
  assert.match(text, /Opened 2,932/);
  assert.match(text, /Recitations 20,680/);
  assert.match(text, /Google's score 1\.98% · limit 0\.47% · OVER/);
  assert.match(text, /qariah-ops-console\.pages\.dev\/engagement/);
  assert.doesNotMatch(text, /WARNING|Sections not ok/);
});

test('digest: a missing or failed section prints its status, never a number', () => {
  const s = snap();
  s.sections.active = {status: 'error', source: 't', ms: 1, data: null};
  delete s.sections.card;
  const {subject, text} = digest(s);
  assert.match(text, /ACTIVE {4}— \(error\)/);
  assert.match(text, /— \(not in this file\)/);
  assert.match(text, /Sections not ok: active \(error\)/);
  assert.equal(subject, 'Qariah · 670 listens in 7 days');
});

test('digest: DAU 0 warns about the PostHog limit', () => {
  const s = snap();
  s.sections.active.data.total.dau[14] = 0;
  assert.match(digest(s).text, /WARNING: DAU is 0/);
});

test('fmt keeps "<5" and never turns an unknown value into a number', () => {
  assert.equal(fmt(1234), '1,234');
  assert.equal(fmt(0), '0');
  assert.equal(fmt('<5'), '<5');
  assert.equal(fmt(null), '—');
  assert.equal(fmt(undefined), '—');
});

test('message: headers, an encoded subject and a base64 body', () => {
  const m = message({
    from: 'a@example.com',
    to: ['b@example.com', 'c@example.com'],
    subject: 'Qariah · 1',
    text: 'héllo',
    date: new Date('2026-11-01T00:00:00Z'),
  });
  assert.match(m, /^From: Qariah metrics <a@example\.com>\r\n/);
  assert.match(m, /\r\nTo: b@example\.com, c@example\.com\r\n/);
  assert.ok(
    m.includes(
      `Subject: =?UTF-8?B?${Buffer.from('Qariah · 1').toString('base64')}?=`,
    ),
  );
  assert.ok(m.includes(Buffer.from('héllo').toString('base64')));
});

test('curlConfig: every recipient, TLS required, the password escaped', () => {
  const c = curlConfig({
    from: 'a@x.org',
    password: 'p"w\\d',
    to: ['b@x.org', 'c@x.org'],
  });
  assert.ok(c.includes('user = "a@x.org:p\\"w\\\\d"'));
  assert.ok(c.includes('ssl-reqd'));
  assert.ok(c.includes('mail-rcpt = "b@x.org"'));
  assert.ok(c.includes('mail-rcpt = "c@x.org"'));
});

test('recipients splits a list and drops empties', () => {
  assert.deepEqual(recipients('a@x.org, b@x.org;c@x.org '), [
    'a@x.org',
    'b@x.org',
    'c@x.org',
  ]);
  assert.deepEqual(recipients(undefined), []);
});
