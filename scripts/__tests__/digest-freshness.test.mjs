// @ai
// Unit tests for scripts/lib/digest-freshness.mjs (Steward section 1c): the lost-run
// cases. A missed digest is fired again; a fire that did not help escalates; a missed
// Mac task becomes an owner-queue item; a proposal that waits 48 hours escalates.
import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {freshness, isoWeekMonday, newestKey, parseFires, proposalRot, RECORDS} from '../lib/digest-freshness.mjs';

const H = 3600000;
const byName = vs => Object.fromEntries(vs.map(v => [v.name, v]));
const paths = ['planning/digests/2026-12-01.md', 'planning/digests/2026-11-30.md', 'planning/retro-week-2026-W48.md', 'planning/dreams/2026-11-29.md', 'planning/retro-sprint-52.md'];

describe('the dates', () => {
  it('isoWeekMonday', () => {
    assert.equal(isoWeekMonday(2026, 48), '2026-11-23');
    assert.equal(isoWeekMonday(2026, 1), '2025-12-29');
  });
  it('newestKey reads only the files of the record', () => {
    assert.equal(newestKey(RECORDS[0], paths), '2026-12-01');
    assert.equal(newestKey(RECORDS[1], paths), '2026-W48');
    assert.equal(newestKey(RECORDS[2], paths), '2026-11-29');
  });
  it('the retro of W48 makes the next one due on Saturday 2026-12-05 08:00 PST', () => {
    assert.equal(new Date(RECORDS[1].due('2026-W48')).toISOString(), '2026-12-05T16:00:00.000Z');
  });
});

describe('freshness: the lost-run cases', () => {
  // The page of 12-01 makes the page of 12-02 due on 12-03 07:00 PST = 15:00Z; late at 19:00Z.
  it('on time: nothing to do', () => {
    const v = byName(freshness({paths, now: Date.parse('2026-12-03T18:00:00Z')}));
    assert.equal(v.digest.action, 'none');
    assert.equal(v.retro.action, 'none');
    assert.equal(v.dream.action, 'none');
  });
  it('a missed digest is fired again', () => {
    const v = byName(freshness({paths, now: Date.parse('2026-12-03T19:30:00Z')}));
    assert.equal(v.digest.late, true);
    assert.equal(v.digest.action, 'fire');
    assert.equal(v.digest.routine, 'qariah-daily-digest');
  });
  it('a missed digest that was fired in the last 24 h escalates; it is not fired again', () => {
    const now = Date.parse('2026-12-03T23:30:00Z');
    const v = byName(freshness({paths, now, fires: {digest: now - 4 * H}}));
    assert.equal(v.digest.action, 'escalate');
  });
  it('an old fire (more than 24 h) is fired again', () => {
    const now = Date.parse('2026-12-04T23:30:00Z');
    assert.equal(byName(freshness({paths, now, fires: {digest: now - 30 * H}})).digest.action, 'fire');
  });
  it('a missed Mac dream pass becomes an owner-queue item, never a fire', () => {
    // The dream of 11-29 makes the next due 12-06 09:00 PST = 17:00Z, late 24 h later.
    const v = byName(freshness({paths, now: Date.parse('2026-12-07T18:00:00Z')}));
    assert.equal(v.dream.action, 'owner-item');
    assert.equal(v.dream.task, 'claude-dream-pass');
  });
  it('a record that never ran is late from its bootstrap time', () => {
    const v = byName(
      freshness({paths: [], now: Date.parse('2026-11-28T20:00:00Z'), bootstrap: {digest: '2026-11-28T15:00:00Z'}}),
    );
    assert.equal(v.digest.action, 'fire');
    assert.equal(v.retro.action, 'none');
  });
  it('parseFires keeps the newest fire of each record', () => {
    const f = parseFires([
      {body: 'catch-up fired record=digest at=2026-12-03T19:00:00Z trigger=t'},
      {body: 'catch-up fired record=digest at=2026-12-03T23:00:00Z trigger=t'},
      {body: 'run-health task=triage'},
    ]);
    assert.equal(f.digest, Date.parse('2026-12-03T23:00:00Z'));
  });
});

describe('proposalRot: a proposal never rots', () => {
  const now = Date.parse('2026-12-03T12:00:00Z');
  const item = o => ({number: 1, title: 'x', run: 'triage', escalated: false, createdAt: '2026-11-30T00:00:00Z', ...o});
  it('escalates a retro item that waits 48 hours', () => {
    const r = proposalRot({items: [item({run: 'retro'})], prs: [], now});
    assert.deepEqual(r.escalate.map(e => e.number), [1]);
  });
  it('escalates an item that names a PR; not an escalated or a young item, not a plain finding', () => {
    const r = proposalRot({
      items: [
        item({number: 2, title: 'Review and merge PR #929'}),
        item({number: 3, run: 'retro', escalated: true}),
        item({number: 4, run: 'retro', createdAt: '2026-12-02T12:00:00Z'}),
        item({number: 5, title: 'Auditor 5020: 11 GB free'}),
      ],
      prs: [],
      now,
    });
    assert.deepEqual(r.escalate.map(e => e.number), [2]);
  });
  it('files an item for an old retro PR that no item names', () => {
    const prs = [
      {number: 929, state: 'open', title: 'retro', head: {ref: 'retro/week-2026-W46'}, created_at: '2026-11-14T00:00:00Z'},
      {number: 930, state: 'open', title: 'retro', head: {ref: 'retro/week-2026-W47'}, created_at: '2026-11-14T00:00:00Z'},
      {number: 931, state: 'open', title: 'feature', head: {ref: 'qariah/x'}, created_at: '2026-11-14T00:00:00Z'},
    ];
    const r = proposalRot({items: [item({title: 'Review and merge the pipeline retro PR #930'})], prs, now});
    assert.deepEqual(r.file.map(f => f.number), [929]);
  });
});
