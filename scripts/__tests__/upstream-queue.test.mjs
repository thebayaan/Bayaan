#!/usr/bin/env node
// @ai
//
// scripts/__tests__/upstream-queue.test.mjs — node:test suite for
// scripts/lib/upstream-queue.mjs (the open Qariah PRs on thebayaan/Bayaan).
// Run:  node --test scripts/__tests__/upstream-queue.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {
  PING_DAYS,
  inboxItem,
  ownerFromRemote,
  QUEUE_LIMIT,
  queueItem,
  renderInbox,
  renderTable,
  roundUpText,
  summarize,
} from '../lib/upstream-queue.mjs';

const NOW = '2026-11-06T12:00:00Z';
const ctx = {now: NOW, us: 'omar-zarka'};
const pr = (number, created, extra = {}) => ({
  number,
  title: `PR ${number}`,
  created_at: created,
  updated_at: created,
  draft: false,
  head: {ref: `b/${number}`},
  ...extra,
});

describe('queueItem', () => {
  it('a PR with no activity waits on the maintainer', () => {
    const i = queueItem(pr(317, '2026-07-23T05:18:33Z'), {}, ctx);
    assert.equal(i.ageDays, 106);
    assert.equal(i.idleDays, 106);
    assert.equal(i.waitsOn, 'maintainer (no review yet)');
    assert.equal(i.lastBy, null);
  });
  it('the last event decides who waits', () => {
    const ours = queueItem(
      pr(1, '2026-11-01T00:00:00Z'),
      {lastComment: {user: 'omar-zarka', at: '2026-11-03T00:00:00Z'}},
      ctx,
    );
    assert.equal(ours.waitsOn, 'maintainer');
    assert.equal(ours.idleDays, 3);
    const theirs = queueItem(
      pr(2, '2026-11-01T00:00:00Z'),
      {
        lastReview: {
          user: 'osman',
          state: 'CHANGES_REQUESTED',
          at: '2026-11-05T00:00:00Z',
        },
      },
      ctx,
    );
    assert.equal(theirs.waitsOn, 'us');
    const approved = queueItem(
      pr(3, '2026-11-01T00:00:00Z'),
      {
        lastReview: {
          user: 'osman',
          state: 'APPROVED',
          at: '2026-11-02T00:00:00Z',
        },
        lastComment: {user: 'osman', at: '2026-11-01T12:00:00Z'},
      },
      ctx,
    );
    assert.equal(approved.waitsOn, 'maintainer (approved, not merged)');
    assert.equal(approved.lastAt, '2026-11-02T00:00:00Z');
  });
  it('a draft waits on us', () => {
    assert.equal(
      queueItem(pr(4, '2026-11-01T00:00:00Z', {draft: true}), {}, ctx).waitsOn,
      'us (draft)',
    );
  });
});

describe('summarize and renderTable', () => {
  const items = [
    queueItem(pr(317, '2026-07-23T00:00:00Z'), {}, ctx),
    queueItem(
      pr(363, '2026-10-13T00:00:00Z'),
      {
        lastReview: {
          user: 'osman',
          state: 'APPROVED',
          at: '2026-10-17T00:00:00Z',
        },
      },
      ctx,
    ),
    queueItem(
      pr(493, '2026-11-03T00:00:00Z'),
      {
        lastReview: {
          user: 'osman',
          state: 'CHANGES_REQUESTED',
          at: '2026-11-04T00:00:00Z',
        },
      },
      ctx,
    ),
  ];
  it('counts, orders by age and applies the limit', () => {
    const s = summarize(items);
    assert.equal(s.limit, QUEUE_LIMIT);
    assert.equal(s.open, 3);
    assert.equal(s.canPropose, true);
    assert.equal(s.onMaintainer, 2);
    assert.equal(s.onUs, 1);
    assert.equal(s.oldestIdleDays, 106);
    assert.equal(s.roundUpDue, true);
    assert.deepEqual(
      s.items.map(i => i.number),
      [317, 363, 493],
    );
  });
  it('has no limit by default', () => {
    const many = Array.from({length: 40}, (_, i) =>
      queueItem(pr(i + 1, '2026-11-01T00:00:00Z'), {}, ctx),
    );
    const s = summarize(many);
    assert.equal(QUEUE_LIMIT, null);
    assert.equal(s.limit, null);
    assert.equal(s.overLimit, false);
    assert.equal(s.canPropose, true);
  });
  it('refuses over a limit that a run sets', () => {
    const many = Array.from({length: 7}, (_, i) =>
      queueItem(pr(i + 1, '2026-11-01T00:00:00Z'), {}, ctx),
    );
    const s = summarize(many, {limit: 6});
    assert.equal(s.overLimit, true);
    assert.equal(s.canPropose, false);
    assert.equal(summarize(many.slice(0, 6), {limit: 6}).canPropose, true);
    assert.match(renderTable(s), /\(limit 6, OVER\)/);
  });
  it('no round-up when every wait is short', () => {
    const s = summarize([queueItem(pr(1, '2026-11-04T00:00:00Z'), {}, ctx)]);
    assert.equal(s.roundUpDue, false);
    assert.equal(roundUpText(s), '');
  });
  it('renders the table', () => {
    const md = renderTable(summarize(items));
    assert.match(md, /^Open Qariah PRs on thebayaan\/Bayaan: 3 \(no limit\)/);
    assert.match(
      md,
      /\| \[#317\]\(https:\/\/github.com\/thebayaan\/Bayaan\/pull\/317\) \| PR 317 \| 106 \| 106 \| — \| maintainer \(no review yet\) \|/,
    );
  });
});

describe('roundUpText', () => {
  it('names the oldest waiting PR as the target and lists only the ones past the ping threshold', () => {
    const s = summarize([
      queueItem(pr(317, '2026-07-23T00:00:00Z'), {}, ctx),
      queueItem(
        pr(363, '2026-10-13T00:00:00Z'),
        {
          lastReview: {
            user: 'osman',
            state: 'APPROVED',
            at: '2026-10-17T00:00:00Z',
          },
        },
        ctx,
      ),
      queueItem(
        pr(481, '2026-10-31T00:00:00Z'),
        {
          lastReview: {
            user: 'osman',
            state: 'APPROVED',
            at: '2026-11-02T00:00:00Z',
          },
        },
        ctx,
      ),
    ]);
    const text = roundUpText(s, {maintainer: 'osman'});
    assert.match(text, /^<!-- round-up target: #317 -->/);
    assert.match(text, /Hi @osman/);
    assert.match(
      text,
      /- #317 PR 317 — open 106 days, no activity for 106 days. It waits for your review./,
    );
    assert.match(
      text,
      /- #363 PR 363 — open 24 days, no activity for 20 days. Approved; it waits for a merge./,
    );
    assert.ok(!text.includes('#481'), 'a 4-day wait is under the threshold');
    assert.equal(PING_DAYS, 7);
  });
});

describe('ownerFromRemote', () => {
  it('reads the owner from SSH, HTTPS and proxy URLs', () => {
    assert.equal(
      ownerFromRemote('git@github.com:omar-zarka/qariah-v2.git'),
      'omar-zarka',
    );
    assert.equal(
      ownerFromRemote('https://github.com/omar-zarka/qariah-v2.git\n'),
      'omar-zarka',
    );
    assert.equal(
      ownerFromRemote('https://github.com/omar-zarka/qariah-v2'),
      'omar-zarka',
    );
    assert.equal(
      ownerFromRemote(
        'http://local_proxy@127.0.0.1:12345/git/omar-zarka/qariah-v2',
      ),
      'omar-zarka',
    );
  });
  it('returns an empty string when there is no owner', () => {
    assert.equal(ownerFromRemote(''), '');
    assert.equal(ownerFromRemote(undefined), '');
  });
});

// @ai-start
describe('inboxItem', () => {
  const u = login => ({login});
  const us = {us: 'omar-zarka'};
  const P = {number: 550, title: 'RFC-024'};
  it('a maintainer comment after our last comment is open', () => {
    const i = inboxItem(
      P,
      {
        comments: [
          {
            user: u('omar-zarka'),
            created_at: '2026-11-21T10:00:00Z',
            body: 'posted',
          },
          {
            user: u('osmansaeday'),
            created_at: '2026-11-22T04:47:00Z',
            body: 'move it out',
          },
        ],
      },
      us,
    );
    assert.equal(i.open.length, 1);
    assert.equal(i.open[0].user, 'osmansaeday');
    assert.equal(i.url, 'https://github.com/thebayaan/Bayaan/pull/550');
  });
  it('our later reply closes the conversation comments', () => {
    const i = inboxItem(
      P,
      {
        comments: [
          {
            user: u('osmansaeday'),
            created_at: '2026-11-22T04:47:00Z',
            body: 'move it out',
          },
          {
            user: u('omar-zarka'),
            created_at: '2026-11-22T15:50:00Z',
            body: 'done',
          },
        ],
      },
      us,
    );
    assert.equal(i.open.length, 0);
  });
  it('an inline thread stays open until we post in that thread', () => {
    const i = inboxItem(
      P,
      {
        comments: [
          {
            user: u('omar-zarka'),
            created_at: '2026-11-15T00:00:00Z',
            body: 'all done',
          },
        ],
        reviewComments: [
          {
            id: 1,
            user: u('osmansaeday'),
            created_at: '2026-11-14T22:30:00Z',
            body: 'a',
            path: 'src/a.ts',
            line: 4,
          },
          {
            id: 2,
            user: u('osmansaeday'),
            created_at: '2026-11-14T22:31:00Z',
            body: 'b',
            path: 'src/b.ts',
            line: 9,
          },
          {
            id: 3,
            in_reply_to_id: 1,
            user: u('omar-zarka'),
            created_at: '2026-11-15T01:00:00Z',
            body: 'fixed',
          },
        ],
      },
      us,
    );
    assert.deepEqual(
      i.open.map(e => e.body),
      ['b'],
    );
    assert.equal(i.open[0].path, 'src/b.ts');
    assert.equal(i.open[0].line, 9);
  });
  it('a new comment in a thread we answered opens it again', () => {
    const i = inboxItem(
      P,
      {
        reviewComments: [
          {
            id: 1,
            user: u('osmansaeday'),
            created_at: '2026-11-14T22:30:00Z',
            body: 'a',
          },
          {
            id: 3,
            in_reply_to_id: 1,
            user: u('omar-zarka'),
            created_at: '2026-11-15T01:00:00Z',
            body: 'fixed',
          },
          {
            id: 4,
            in_reply_to_id: 1,
            user: u('osmansaeday'),
            created_at: '2026-11-15T02:00:00Z',
            body: 'not quite',
          },
        ],
      },
      us,
    );
    assert.deepEqual(
      i.open.map(e => e.body),
      ['not quite'],
    );
  });
  it('an empty COMMENTED review is left out; an empty APPROVED review is kept', () => {
    const i = inboxItem(
      P,
      {
        reviews: [
          {
            user: u('osmansaeday'),
            state: 'COMMENTED',
            submitted_at: '2026-11-14T22:30:00Z',
            body: '',
          },
          {
            user: u('osmansaeday'),
            state: 'APPROVED',
            submitted_at: '2026-11-14T22:40:00Z',
            body: '',
          },
        ],
      },
      us,
    );
    assert.deepEqual(
      i.open.map(e => e.kind),
      ['review APPROVED'],
    );
  });
  it('a bot is left out unless bots is true', () => {
    const raw = {
      comments: [
        {
          user: u('github-actions[bot]'),
          created_at: '2026-11-14T22:30:00Z',
          body: 'ci',
        },
      ],
    };
    assert.equal(inboxItem(P, raw, us).open.length, 0);
    assert.equal(inboxItem(P, raw, {...us, bots: true}).open.length, 1);
  });
  it('renderInbox lists only the PRs with open items', () => {
    const a = {number: 551, title: 'quiet', url: 'x', open: []};
    const b = {
      number: 550,
      title: 'RFC-024',
      url: 'https://github.com/thebayaan/Bayaan/pull/550',
      open: [
        {
          kind: 'inline',
          user: 'osmansaeday',
          at: '2026-11-14T22:30:00Z',
          body: 'b',
          path: 'src/b.ts',
          line: 9,
        },
      ],
    };
    const md = renderInbox([a, b], {fetchedAt: '2026-11-26T00:00:00Z'});
    assert.match(md, /1 open item\(s\) on 1 of 2 open/);
    assert.match(md, /## \[#550\]/);
    assert.match(md, /`src\/b\.ts:9`/);
    assert.doesNotMatch(md, /#551/);
  });
});
// @ai-end
