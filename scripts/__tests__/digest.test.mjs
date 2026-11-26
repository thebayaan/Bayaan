// @ai
// Unit tests for scripts/lib/digest.mjs (the daily digest), and the lost-run test:
// a run that dies after the skeleton leaves a page that the next run resumes.
import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtempSync, readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  MAX_FINDINGS,
  collect,
  findings,
  isSkeleton,
  parseCloseNote,
  parseDigestMarker,
  prLane,
  render,
  skeleton,
} from '../lib/digest.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const DATE = '2026-11-25';
// 2026-11-26 15:00 UTC = 07:00 PST, the digest time.
const NOW = Date.parse('2026-11-26T15:00:00Z');

const lessons = [
  {id: 'L-002', title: 'The disk floor stops a run', firstSeen: '2026-11-02', occurrences: [{date: '2026-11-02', evidence: 'W45'}], status: 'sentence', guard: '', metric: 'x', match: 'disk floor'},
  {id: 'L-006', title: 'The usage limit stops a run', firstSeen: '2026-11-05', occurrences: [{date: '2026-11-05', evidence: 'W45'}], status: 'guarded', guard: 'g', guardSince: '2026-11-20', metric: 'x', match: 'usage limit'},
];
const rh = (task, status, freeGB = 40, at = '2026-11-25T23:00:00Z') => ({
  body: `run-health task=${task} date=${DATE} status=${status} build=none toolCalls=1 minutes=1 freeGB=${freeGB}`,
  created_at: at,
});

describe('parsers', () => {
  it('parseCloseNote reads the five fields', () => {
    const n = parseCloseNote(
      '<!-- close-note v1 -->\noutcome: PARTIAL\nprs: #1, #2\nwent-wrong: the iOS build failed\nowner-interventions: 2 — asked for a mock; freed disk\nlesson: none',
    );
    assert.equal(n.outcome, 'PARTIAL');
    assert.deepEqual(n.prs, ['#1', '#2']);
    assert.equal(n.ownerInterventions, 2);
    assert.equal(n.interventionsWhy, 'asked for a mock; freed disk');
    assert.equal(n.lesson, '');
  });
  it('parseCloseNote ignores a comment without the marker', () => {
    assert.equal(parseCloseNote('outcome: DONE'), null);
  });
  it('prLane: the contract first, then the branch', () => {
    assert.equal(prLane({body: 'Lane: train', head: {ref: 'qariah/x'}}), 'train');
    assert.equal(prLane({body: 'Work order: records', head: {ref: 'qariah/x'}}), 'records');
    assert.equal(prLane({body: '', head: {ref: 'retro/week-2026-W48'}}), 'records');
    assert.equal(prLane({body: '', head: {ref: 'chore/upstream-sync-2026-11-24'}}), 'train');
    assert.equal(prLane({body: '', head: {ref: 'qariah/feature'}}), 'session');
  });
  it('the skeleton is in-progress; a full page is done', () => {
    const s = skeleton(DATE);
    assert.equal(isSkeleton(s), true);
    assert.deepEqual(parseDigestMarker(s), {date: DATE, status: 'in-progress'});
    const c = collect({date: DATE, now: NOW, cardComments: [], workOrderComments: [], queueIssues: [], mergedPrs: [], lessons});
    assert.equal(isSkeleton(render(c, findings(c))), false);
  });
});

describe('the page (owner format of 2026-11-26)', () => {
  it('a day with no finding is one line', () => {
    const c = collect({date: DATE, now: NOW, cardComments: [rh('triage', 'DONE'), rh('autoSprint', 'DONE'), rh('auditor', 'DONE')], workOrderComments: [], queueIssues: [], mergedPrs: [], lessons});
    const page = render(c, findings(c));
    assert.match(page, /^No finding\.$/m);
    assert.match(page, /An agent record, not an owner report/);
    assert.doesNotMatch(page, /\|/, 'no table');
  });
  it('each finding is one line: what happened, the lesson id, what the run did', () => {
    const c = collect({date: DATE, now: NOW, cardComments: [rh('triage', 'DONE'), rh('autoSprint', 'FAILED', 11), rh('auditor', 'DONE')], workOrderComments: [], queueIssues: [], mergedPrs: [], lessons, floors: {autoSprint: 15}});
    const fs = findings(c);
    fs[0].did = 'one more occurrence (2 in all); guard work order #1200 (size S)';
    const line = render(c, fs).split('\n').find(l => l.startsWith('- '));
    assert.match(line, /^- autoSprint FAILED \(.*\) — L-002 — one more occurrence \(2 in all\); guard work order #1200 \(size S\)\.$/);
  });
});

describe('collect and findings', () => {
  const base = {date: DATE, now: NOW, workOrderComments: [], queueIssues: [], mergedPrs: [], lessons, floors: {autoSprint: 15, auditor: 28, other: 5}};
  it('a failed run under the disk floor matches the disk lesson', () => {
    const c = collect({...base, cardComments: [rh('triage', 'DONE'), rh('autoSprint', 'FAILED', 11), rh('auditor', 'DONE')]});
    const f = findings(c);
    assert.equal(f[0].lesson, 'L-002');
    assert.match(f[0].evidence, /under the disk floor of 15 GB/);
  });
  it('a failed run with enough disk does not match the disk lesson', () => {
    const c = collect({...base, cardComments: [rh('triage', 'DONE'), rh('autoSprint', 'FAILED', 40), rh('auditor', 'DONE')]});
    assert.equal(findings(c)[0].lesson, null);
  });
  it('a guarded lesson that recurs is an escalation and ranks first', () => {
    const c = collect({...base, cardComments: [rh('triage', 'STOPPED-LIMIT'), rh('autoSprint', 'FAILED', 11), rh('auditor', 'DONE')]});
    const f = findings(c);
    assert.equal(f[0].lesson, 'L-006');
    assert.equal(f[0].escalate, true);
  });
  it('a missing run counts only when it is due', () => {
    const early = collect({...base, date: '2026-11-26', now: Date.parse('2026-11-26T20:00:00Z'), cardComments: []});
    assert.deepEqual(early.missing, []);
    const late = collect({...base, cardComments: [rh('triage', 'DONE')]});
    assert.deepEqual(late.missing, ['autoSprint', 'auditor']);
  });
  it('names at most three findings', () => {
    const cardComments = ['triage', 'autoSprint', 'auditor', 'promoter', 'steward'].map(t => rh(t, 'FAILED', 40));
    const workOrderComments = [1, 2, 3].map(i => ({
      issue: 100 + i,
      created_at: '2026-11-25T20:00:00Z',
      body: `<!-- close-note v1 -->\noutcome: FAILED\nwent-wrong: reason ${i}\nowner-interventions: 0\nlesson: none`,
    }));
    const f = findings(collect({...base, cardComments, workOrderComments}));
    assert.equal(f.length, MAX_FINDINGS);
  });
  it('an input that could not be read is "not read", not zero', () => {
    const c = collect({...base, cardComments: null, mergedPrs: null});
    assert.deepEqual(c.notRead, ['run-health lines', 'merged PRs']);
    assert.match(render(c, findings(c)), /^Not read: run-health lines, merged PRs\.$/m);
  });
  it('waiting owner-queue items: 48 hours, not escalated', () => {
    const queueIssues = [
      {number: 1, state: 'open', title: 'a', created_at: '2026-11-23T00:00:00Z', labels: []},
      {number: 2, state: 'open', title: 'b', created_at: '2026-11-23T00:00:00Z', labels: [{name: 'escalated'}]},
      {number: 3, state: 'open', title: 'c', created_at: '2026-11-26T00:00:00Z', labels: []},
    ];
    const c = collect({...base, cardComments: [], queueIssues});
    assert.deepEqual(c.queue.waiting.map(i => i.number), [1]);
  });
});

describe('the lost-run test (scripts/digest.mjs, offline)', () => {
  const dir = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'digest-'));
  const run = (...a) =>
    execFileSync('node', [join(ROOT, 'scripts/digest.mjs'), `--date=${DATE}`, ...a], {
      encoding: 'utf8',
      env: {...process.env, DIGEST_DIR: dir},
    });
  it('step 1 writes the skeleton when no page exists', () => {
    assert.match(run('--skeleton', '--write'), /STATE absent/);
    assert.equal(isSkeleton(readFileSync(join(dir, `${DATE}.md`), 'utf8')), true);
  });
  it('a run that died after step 1 leaves the page in-progress; the next run sees it and resumes', () => {
    assert.match(run('--skeleton', '--write'), /STATE in-progress/);
    // The skeleton is not written twice, and it is still a skeleton.
    assert.equal(isSkeleton(readFileSync(join(dir, `${DATE}.md`), 'utf8')), true);
  });
});
