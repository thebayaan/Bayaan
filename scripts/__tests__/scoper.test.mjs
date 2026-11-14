// @ai
//
// scripts/__tests__/scoper.test.mjs
// ---------------------------------
// Pure-function tests for scripts/lib/scoper.mjs (the Scoper's rules), and
// for the feature reply phrases in docs/operations/owner-actions.json.
//
// Run:  node --test scripts/__tests__/scoper.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {matchPhrase} from '../lib/owner-replies.mjs';
import {
  keyOf,
  labelsFor,
  renderBody,
  validateAsk,
} from '../lib/owner-queue.mjs';
import {
  APPROVED_LABEL,
  LATER_LABEL,
  MAX_BRIEFS_PER_WEEK,
  MET_LABEL,
  NOT_MET_LABEL,
  appliedReplies,
  briefDecided,
  briefLines,
  briefMarker,
  briefOfQueueKey,
  briefProblems,
  briefQueueItem,
  briefQueueKey,
  briefState,
  briefsLeftThisWeek,
  candidateLines,
  cardNumbers,
  dueReadings,
  feedbackThemes,
  metTarget,
  openRfcs,
  parseBrief,
  parseBriefMarker,
  parseFeatureReply,
  parseMetric,
  queueItemReplies,
  rankCandidates,
  readPath,
  readingComment,
  readingsDone,
  replyEffect,
  shippedAt,
  techDebtRows,
  themesOf,
} from '../lib/scoper.mjs';

const ACTIONS = JSON.parse(
  readFileSync(
    new URL('../../docs/operations/owner-actions.json', import.meta.url),
    'utf8',
  ),
);

const issue = (
  number,
  labels,
  createdAt = '2026-10-01T00:00:00Z',
  extra = {},
) => ({
  number,
  title: `Issue ${number}`,
  labels: labels.map(name => ({name})),
  createdAt,
  state: 'open',
  body: '',
  ...extra,
});

const BRIEF = `# Memorize with me: a reciter tag and two Listen rows

## Problem
Testers ask to mark the reciters they memorize with (#531, 2026-10-04; #723).

## Users
People who memorize with one reciter.

## Success metric
- path: sections.use.data.last30d.events.meaningful_listen.events
- baseline: 69249 (snapshot 2026-11-04)
- target: >= 75000

## Smallest scope
One catalog field, one badge, one row.

## Non-goals
No new reciters.

## Flag plan
PostHog flag memorize_with_me, off by default.

## Upstream check
RFC to Bayaan: a tag field on the reciter is multi-tenant.

## Risk
A catalog schema change.

## Cost
3 sprint days.
`;

describe('themes and the candidate list', () => {
  it('themesOf leaves out source, severity and state labels', () => {
    assert.deepEqual(
      themesOf(
        issue(1, [
          'testflight',
          'ios',
          'audio',
          'severity:high',
          'feedback',
          'fixed-in:3813',
        ]),
      ),
      ['audio'],
    );
  });

  it('feedbackThemes counts user-voice issues of the window by theme', () => {
    const t = feedbackThemes(
      [
        issue(1, ['testflight', 'audio'], '2026-11-02T00:00:00Z'),
        issue(2, ['app-store', 'audio', 'loading'], '2026-11-03T00:00:00Z'),
        issue(3, ['testflight', 'audio'], '2026-10-20T00:00:00Z'), // before the window
        issue(4, ['sentry', 'audio'], '2026-11-03T00:00:00Z'), // not user voice
        issue(5, ['feedback'], '2026-11-04T00:00:00Z'), // no theme
        issue(6, ['play-store', 'anr', 'investigate'], '2026-11-04T00:00:00Z'), // the Play ANR lane
      ],
      {since: '2026-10-30'},
    );
    assert.deepEqual(t, [
      {theme: 'audio', count: 2, issues: [1, 2]},
      {theme: '(no theme)', count: 1, issues: [5]},
      {theme: 'loading', count: 1, issues: [2]},
    ]);
  });

  it('techDebtRows keeps open rows that name a user-facing thing', () => {
    const md = [
      '| # | Item | Source | Cost | Status | Notes |',
      '|---|---|---|---|---|---|',
      '| 36 | Empty Mushaf Player Settings reciter dropdown | S8 | high | **PARTIAL** | x |',
      '| 35 | `react/no-unused-prop-types` ESLint findings | S8 | low | OPEN | x |',
      '| 99 | **Widget shows Pause after a force-quit** | S51 | low | RESOLVED | x |',
      '| #385 | iPad uses a narrow column | S51 | low | OPEN | x |',
    ].join('\n');
    const rows = techDebtRows(md);
    assert.deepEqual(
      rows.map(r => r.id),
      [385, 36],
    );
    assert.equal(rows[1].status, 'PARTIAL');
  });

  it('openRfcs keeps the owner RFC pull requests only', () => {
    const r = openRfcs(
      [
        {
          number: 481,
          title: 'docs(rfcs): RFC-023 a cheaper Mushaf start-up',
          user: {login: 'omar-zarka'},
          created_at: '2026-10-31T00:00:00Z',
          draft: false,
        },
        {
          number: 500,
          title: 'chore(config): drop the microphone permission',
          user: {login: 'omar-zarka'},
          created_at: '2026-11-05T00:00:00Z',
        },
        {
          number: 1,
          title: 'RFC-001 by someone else',
          user: {login: 'other'},
          created_at: '2026-01-01T00:00:00Z',
        },
      ],
      {owner: 'omar-zarka'},
    );
    assert.deepEqual(r, [
      {
        number: 481,
        title: 'docs(rfcs): RFC-023 a cheaper Mushaf start-up',
        createdAt: '2026-10-31',
        draft: false,
      },
    ]);
  });

  it('rankCandidates scores by source, age and a theme of the week', () => {
    const ranked = rankCandidates({
      issues: [
        issue(
          531,
          ['feature-request', 'testflight', 'ux-regression'],
          '2026-10-04T00:00:00Z',
        ),
        issue(
          723,
          ['needs-decision', 'audio', 'testflight'],
          '2026-11-01T00:00:00Z',
        ),
        issue(415, ['enhancement', 'app-store'], '2026-09-13T00:00:00Z'),
        issue(9, ['bug'], '2026-11-01T00:00:00Z'),
      ],
      themes: [{theme: 'audio', count: 2, issues: [723, 724]}],
      debt: [{id: 36, item: 'Empty reciter dropdown', status: 'PARTIAL'}],
      rfcs: [
        {number: 481, title: 'RFC-023', createdAt: '2026-10-31', draft: false},
      ],
      today: '2026-11-05',
    });
    assert.deepEqual(
      ranked.map(c => [c.ref, c.score]),
      [
        ['#531', 5], // feature-request 3 + 14 days + 28 days
        ['#415', 4], // enhancement 2 + 14 + 28
        ['#723', 3], // needs-decision 2 + theme
        ['audio', 2],
        ['thebayaan/Bayaan#481', 1], // the older of the two ties
        ['TECH_DEBT #36', 1],
      ],
    );
    assert.match(ranked[2].why, /theme of the week: audio/);
  });

  it('rankCandidates does not rank the (no theme) group', () => {
    const ranked = rankCandidates({
      issues: [],
      themes: [{theme: '(no theme)', count: 5, issues: [1, 2, 3, 4, 5]}],
      debt: [],
      rfcs: [],
      today: '2026-11-05',
    });
    assert.deepEqual(ranked, []);
  });

  it('rankCandidates leaves out an issue that an open brief covers', () => {
    const ranked = rankCandidates({
      issues: [issue(531, ['feature-request'])],
      themes: [],
      debt: [],
      rfcs: [],
      today: '2026-11-05',
      covered: new Set([531]),
    });
    assert.deepEqual(ranked, []);
    assert.deepEqual(candidateLines(ranked), ['none']);
  });

  it('cardNumbers reads the JOURNEY, ACTIVE and USE blocks of a card', () => {
    const body = [
      '<!-- daily-card date=2026-11-04 sections=triage host=cloud -->',
      '**Daily card**',
      '',
      'JOURNEY                7 days  30 days',
      'Opened                   1749     7753',
      '',
      'ACTIVE           DAU    WAU    MAU',
      'Today            747   1801   7875',
      '',
      'USE              day   week  month',
      'Recitations     2713   9953  85507',
      '',
      '⚠️ FAILURES',
    ].join('\n');
    const c = cardNumbers(body);
    assert.equal(c.date, '2026-11-04');
    assert.deepEqual(Object.keys(c.blocks), ['JOURNEY', 'ACTIVE', 'USE']);
    assert.equal(c.blocks.USE[1], 'Recitations     2713   9953  85507');
    assert.equal(cardNumbers('run-health task=triage'), null);
  });
});

describe('the brief form', () => {
  it('parseBrief reads the title, the sources, the metric and the cost', () => {
    const p = parseBrief(BRIEF);
    assert.equal(
      p.title,
      'Memorize with me: a reciter tag and two Listen rows',
    );
    assert.deepEqual(p.sources, [531, 723]);
    assert.deepEqual(p.metric, {
      path: 'sections.use.data.last30d.events.meaningful_listen.events',
      baseline: 69249,
      baselineDate: '2026-11-04',
      target: {op: '>=', value: 75000},
    });
    assert.equal(p.costDays, 3);
    assert.deepEqual(briefProblems(p), []);
  });

  it('briefProblems names each missing part', () => {
    const p = briefProblems(
      parseBrief('# T\n\n## Problem\nno number here\n\n## Cost\nsome days\n'),
    );
    assert.ok(p.some(x => x.includes('"## Users"')));
    assert.ok(p.some(x => x.includes('names no issue number')));
    assert.ok(p.some(x => x.includes('`path:`')));
    assert.ok(p.some(x => x.includes('`target:`')));
    assert.ok(p.some(x => x.includes('sprint days')));
    assert.ok(p.some(x => x.includes('Upstream check')));
  });

  it('parseMetric accepts a bare baseline and a bulleted path', () => {
    assert.deepEqual(
      parseMetric('* path: `a.b.c`\n* baseline: 10\n* target: < 5'),
      {
        path: 'a.b.c',
        baseline: 10,
        baselineDate: null,
        target: {op: '<', value: 5},
      },
    );
    assert.equal(parseMetric('path: x\ntarget: = 5').target, null);
  });

  it('the marker round-trips the sources', () => {
    assert.equal(
      briefMarker([723, 531, 531]),
      '<!-- brief v1 sources=531,723 -->',
    );
    assert.deepEqual(
      parseBriefMarker('x\n<!-- brief v1 sources=531,723 -->\ny'),
      [531, 723],
    );
    assert.deepEqual(parseBriefMarker('no marker'), []);
  });

  it('briefsLeftThisWeek counts the briefs of the last 7 days', () => {
    const b = d => ({createdAt: `${d}T10:00:00Z`});
    assert.equal(
      briefsLeftThisWeek([], {today: '2026-11-09'}),
      MAX_BRIEFS_PER_WEEK,
    );
    assert.equal(
      briefsLeftThisWeek([b('2026-11-03')], {today: '2026-11-09'}),
      1,
    );
    assert.equal(
      briefsLeftThisWeek([b('2026-11-02')], {today: '2026-11-09'}),
      2,
    ); // 8 days ago
    assert.equal(
      briefsLeftThisWeek([b('2026-11-09'), b('2026-11-09'), b('2026-11-08')], {
        today: '2026-11-09',
      }),
      0,
    );
  });
});

describe('the owner replies', () => {
  it('parseFeatureReply reads go, later and drop with or without #', () => {
    assert.deepEqual(parseFeatureReply('go feature 740'), {
      verb: 'go',
      issue: 740,
    });
    assert.deepEqual(parseFeatureReply('Later feature #741\nmore words'), {
      verb: 'later',
      issue: 741,
    });
    assert.deepEqual(parseFeatureReply('drop feature 742 (not now)'), {
      verb: 'drop',
      issue: 742,
    });
    assert.equal(parseFeatureReply('go public-beta 3900'), null);
    assert.equal(parseFeatureReply('go feature'), null);
  });

  it('owner-actions.json lists the three feature phrases', () => {
    for (const phrase of ['go feature', 'later feature', 'drop feature']) {
      const r = matchPhrase(`${phrase} 740`, ACTIONS.replies);
      assert.ok(r, `${phrase} is a reply phrase`);
      assert.equal(r.phrase, phrase);
      assert.equal(
        r.effect,
        undefined,
        'the Scoper applies it, not owner-actions',
      );
    }
    assert.equal(matchPhrase('go featured 740', ACTIONS.replies), null);
  });

  it('replyEffect maps each verb to labels, a close and a marked comment', () => {
    const go = replyEffect({
      verb: 'go',
      at: '2026-11-09T10:00:00Z',
      date: '2026-11-09',
    });
    assert.deepEqual(go.add, [APPROVED_LABEL]);
    assert.deepEqual(go.remove, [LATER_LABEL]);
    assert.equal(go.close, false);
    assert.match(
      go.comment,
      /^<!-- scoper-reply go at=2026-11-09T10:00:00Z -->/,
    );
    const later = replyEffect({verb: 'later', at: 'x', date: 'd'});
    assert.deepEqual(
      [later.add, later.remove, later.close],
      [[LATER_LABEL], [APPROVED_LABEL], false],
    );
    const drop = replyEffect({verb: 'drop', at: 'x', date: 'd'});
    assert.deepEqual(
      [drop.add, drop.remove, drop.close],
      [[], [APPROVED_LABEL, LATER_LABEL], true],
    );
  });

  it('appliedReplies reads the markers, so a reply applies once', () => {
    assert.deepEqual(
      [
        ...appliedReplies([
          {body: 'hi'},
          {body: '<!-- scoper-reply go at=2026-11-09T10:00:00Z -->\nx'},
        ]),
      ],
      ['2026-11-09T10:00:00Z'],
    );
  });
});

describe('shipped and the readings', () => {
  const PROD_CLOSE = {
    body: 'Fixed in build 3900. Live in production 3.2.5 (build 3920) since 2026-11-20. Closed by `scripts/prod-close.mjs`. If this returns on a newer build the lifecycle pass reopens it.',
  };

  it('shippedAt reads the prod-close comment only', () => {
    assert.equal(
      shippedAt([{body: 'Build 3900 contains a fix for this.'}, PROD_CLOSE]),
      '2026-11-20',
    );
    assert.equal(
      shippedAt([{body: 'since 2026-01-01 but not prod-close'}]),
      null,
    );
  });

  it('dueReadings gives the days that are due and not yet posted', () => {
    assert.deepEqual(
      dueReadings({shipped: null, today: '2026-12-31', done: new Set()}),
      [],
    );
    assert.deepEqual(
      dueReadings({
        shipped: '2026-11-20',
        today: '2026-11-26',
        done: new Set(),
      }),
      [],
    );
    assert.deepEqual(
      dueReadings({
        shipped: '2026-11-20',
        today: '2026-11-27',
        done: new Set(),
      }),
      [7],
    );
    assert.deepEqual(
      dueReadings({
        shipped: '2026-11-20',
        today: '2026-12-18',
        done: new Set([7]),
      }),
      [28],
    );
    assert.deepEqual(
      dueReadings({
        shipped: '2026-11-20',
        today: '2026-12-18',
        done: new Set(),
      }),
      [7, 28],
    );
    assert.deepEqual(
      readingsDone([{body: '<!-- scoper-reading day=7 -->'}]),
      new Set([7]),
    );
  });

  it('readPath and metTarget', () => {
    const snap = {
      sections: {
        use: {
          data: {
            last30d: {
              events: {meaningful_listen: {events: 70000, installs: '<5'}},
            },
          },
        },
      },
    };
    assert.equal(
      readPath(
        snap,
        'sections.use.data.last30d.events.meaningful_listen.events',
      ),
      70000,
    );
    assert.equal(
      readPath(
        snap,
        'sections.use.data.last30d.events.meaningful_listen.installs',
      ),
      '<5',
    );
    assert.equal(readPath(snap, 'sections.none.x'), undefined);
    assert.equal(readPath({a: [{b: 2}]}, 'a[0].b'), 2);
    assert.equal(metTarget(70000, {op: '>=', value: 75000}), false);
    assert.equal(metTarget(75000, {op: '>=', value: 75000}), true);
    assert.equal(metTarget(4, {op: '<', value: 5}), true);
    assert.equal(metTarget(null, {op: '<', value: 5}), null);
  });

  it('readingComment: no verdict at 7 days, a verdict at 28, unreadable → not met', () => {
    const base = {
      path: 'p',
      baseline: 100,
      target: {op: '>=', value: 120},
      snapshotDate: '2026-11-27',
      shipped: '2026-11-20',
    };
    const d7 = readingComment({...base, day: 7, value: 110});
    assert.equal(d7.verdict, null);
    assert.match(d7.body, /^<!-- scoper-reading day=7 -->/);
    assert.match(d7.body, /change: \+10 \(\+10\.0%\)/);
    assert.match(d7.body, /No verdict at 7 days/);
    assert.equal(readingComment({...base, day: 28, value: 125}).verdict, 'met');
    assert.equal(
      readingComment({...base, day: 28, value: 119}).verdict,
      'not-met',
    );
    assert.equal(
      readingComment({...base, day: 28, value: '<5'}).verdict,
      'unreadable',
    );
    assert.equal(
      readingComment({
        ...base,
        day: 28,
        value: {num: 5, den: 10, value: 0.5},
        target: {op: '>', value: 0.4},
      }).verdict,
      'met',
    );
  });
});

describe('the Daily card BRIEFS lines', () => {
  it('briefState follows the labels and the production date', () => {
    assert.equal(briefState(issue(1, ['brief'])), 'awaits your reply');
    assert.equal(briefState(issue(1, ['brief', APPROVED_LABEL])), 'approved');
    assert.equal(
      briefState(issue(1, ['brief', APPROVED_LABEL, 'fixed-in:3900'])),
      'built, waits for production',
    );
    assert.equal(briefState(issue(1, ['brief', LATER_LABEL])), 'later');
    assert.equal(
      briefState(issue(1, ['brief'], undefined, {state: 'closed'})),
      'closed',
    );
    assert.equal(
      briefState(issue(1, ['brief'], undefined, {state: 'closed'}), {
        shipped: '2026-11-20',
        done: new Set(),
      }),
      'in production, reading at 7 days',
    );
    assert.equal(
      briefState(issue(1, ['brief'], undefined, {state: 'closed'}), {
        shipped: '2026-11-20',
        done: new Set([7]),
      }),
      'in production, reading at 28 days',
    );
    assert.equal(
      briefState(issue(1, ['brief', MET_LABEL], undefined, {state: 'closed'}), {
        shipped: '2026-11-20',
        done: new Set([7, 28]),
      }),
      'met',
    );
    assert.equal(
      briefState(
        issue(1, ['brief', NOT_MET_LABEL], undefined, {state: 'closed'}),
      ),
      'not met',
    );
  });

  it('briefLines lists open briefs and shipped ones, with the reply form when one waits', () => {
    const lines = briefLines([
      {issue: issue(740, ['brief']), shipped: null, done: new Set()},
      {
        issue: issue(741, ['brief', LATER_LABEL]),
        shipped: null,
        done: new Set(),
      },
      {
        issue: issue(700, ['brief'], undefined, {state: 'closed'}),
        shipped: null,
        done: new Set(),
      }, // dropped: not shown
      {
        issue: issue(650, ['brief', MET_LABEL], undefined, {state: 'closed'}),
        shipped: '2026-10-01',
        done: new Set([7, 28]),
      },
    ]);
    assert.deepEqual(lines, [
      '#740 Issue 740 · awaits your reply',
      '#741 Issue 741 · later',
      '#650 Issue 650 · met',
      'to decide, comment here: owner-reply: go feature <n> | later feature <n> | drop feature <n>',
    ]);
    assert.deepEqual(briefLines([]), ['none']);
  });
});

describe('the owner-queue item of a brief', () => {
  it('briefQueueItem is a valid P1 decision with the three reply phrases', () => {
    const item = briefQueueItem({
      number: 950,
      title: '[brief] Memorize with me',
      url: 'https://github.com/omar-zarka/qariah-v2/issues/950',
    });
    const v = validateAsk(item);
    assert.ok(v.ok, v.errors.join('; '));
    assert.equal(v.fields.key, 'brief-950');
    assert.equal(v.fields.title, 'Feature brief #950: Memorize with me');
    assert.deepEqual(labelsFor(v.fields), [
      'owner-queue',
      'decision',
      'priority:P1',
    ]);
    assert.equal(
      v.fields.reply,
      'go feature 950 | later feature 950 | drop feature 950',
    );
    const body = renderBody({...v.fields, asked: '2026-11-16T21:00:00Z'});
    assert.equal(briefOfQueueKey(keyOf(body)), 950);
    for (const phrase of ['go feature', 'later feature', 'drop feature']) {
      const r = matchPhrase(`${phrase} 950`, ACTIONS.replies);
      assert.ok(r, `${phrase} 950 is a reply phrase of owner-actions.json`);
    }
  });

  it('briefOfQueueKey reads only a brief key', () => {
    assert.equal(briefQueueKey(12), 'brief-12');
    assert.equal(briefOfQueueKey('brief-12'), 12);
    assert.equal(briefOfQueueKey('brief-x'), null);
    assert.equal(briefOfQueueKey('pump-experiment-harm'), null);
    assert.equal(briefOfQueueKey(null), null);
  });

  it('queueItemReplies takes the owner reply for this brief only', () => {
    const comments = [
      {
        user: {login: 'omar-zarka'},
        body: 'go feature 950',
        created_at: '2026-11-17T08:00:00Z',
      },
      {
        author: {login: 'omar-zarka'},
        body: 'owner-reply: later feature #950\nnot this month',
        createdAt: '2026-11-17T09:00:00Z',
      },
      {
        user: {login: 'omar-zarka'},
        body: 'go feature 951',
        created_at: '2026-11-17T10:00:00Z',
      },
      {
        user: {login: 'someone-else'},
        body: 'drop feature 950',
        created_at: '2026-11-17T11:00:00Z',
      },
      {
        user: {login: 'omar-zarka'},
        body: 'Escalated: assigned, email sent',
        created_at: '2026-11-17T12:00:00Z',
      },
    ];
    const got = queueItemReplies(comments, {owner: 'omar-zarka', brief: 950});
    assert.deepEqual(
      got.map(r => [r.date, r.text]),
      [
        ['2026-11-17', 'go feature 950'],
        ['2026-11-17', 'later feature #950'],
      ],
    );
    assert.deepEqual(parseFeatureReply(got[1].text), {
      verb: 'later',
      issue: 950,
    });
  });

  it('briefDecided is true after an applied reply or a close', () => {
    assert.equal(briefDecided(null), false);
    assert.equal(briefDecided({state: 'open', comments: [{body: 'x'}]}), false);
    assert.equal(
      briefDecided({
        state: 'open',
        comments: [
          {body: '<!-- scoper-reply go at=2026-11-17T08:00:00Z -->\nok'},
        ],
      }),
      true,
    );
    assert.equal(briefDecided({state: 'closed', comments: []}), true);
  });
});
