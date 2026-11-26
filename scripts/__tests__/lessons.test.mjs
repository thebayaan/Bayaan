// @ai
// Unit tests for scripts/lib/lessons.mjs and scripts/lib/lessons-metric.mjs, and a
// check that the committed ledger docs/operations/lessons.ndjson is valid.
import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {copyFileSync, mkdtempSync, readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  addOccurrence,
  applyCheck,
  formatLedger,
  guardOrderBody,
  matchLesson,
  needsGuard,
  nextId,
  parseLedger,
  stateSummary,
  validateLedger,
} from '../lib/lessons.mjs';
import {
  countIssues,
  countMergedPrs,
  countOldOpenPrs,
  ownerMessages,
  sessionCommands,
} from '../lib/lessons-metric.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const LEDGER = join(ROOT, 'docs/operations/lessons.ndjson');

const lesson = (o = {}) => ({
  id: 'L-001',
  title: 'The disk floor stops a run',
  firstSeen: '2026-11-02',
  occurrences: [{date: '2026-11-02', evidence: 'W45'}],
  status: 'sentence',
  guard: '',
  metric: 'echo 0',
  match: 'disk floor|GB free',
  ...o,
});

describe('the committed ledger', () => {
  it('is valid and has a metric for each lesson', () => {
    const ls = parseLedger(readFileSync(LEDGER, 'utf8'));
    assert.deepEqual(validateLedger(ls), []);
    assert.ok(ls.length >= 8, 'the ledger holds the seed lessons');
    for (const l of ls) assert.ok(l.metric || l.status === 'retired', `${l.id} has a metric`);
  });
  it('round-trips through formatLedger', () => {
    const text = readFileSync(LEDGER, 'utf8');
    assert.equal(formatLedger(parseLedger(text)), text);
  });
});

describe('validateLedger', () => {
  it('finds a bad status, a missing metric and a duplicate id', () => {
    const p = validateLedger([lesson({status: 'maybe'}), lesson({metric: ''})]);
    assert.ok(p.some(x => /bad status/.test(x)));
    assert.ok(p.some(x => /no metric/.test(x)));
    assert.ok(p.some(x => /duplicate id/.test(x)));
  });
  it('wants a guard and a guardSince on a guarded lesson', () => {
    const p = validateLedger([lesson({status: 'guarded'})]);
    assert.ok(p.some(x => /no guard/.test(x)));
    assert.ok(p.some(x => /no guardSince/.test(x)));
  });
  it('gives the next id', () => {
    assert.equal(nextId([lesson(), lesson({id: 'L-009'})]), 'L-010');
  });
});

describe('the rule: the second occurrence becomes a guard', () => {
  it('a first occurrence needs no guard', () => {
    assert.equal(needsGuard(lesson()), false);
  });
  it('a second occurrence needs a guard, until a work order exists', () => {
    const {lesson: l, events} = addOccurrence(lesson(), {date: '2026-11-13', evidence: '#844'});
    assert.equal(needsGuard(l), true);
    assert.deepEqual(events.map(e => e.kind), ['needs-guard']);
    assert.equal(needsGuard({...l, guardOrder: '#1200'}), false);
  });
  it('a recurrence after the guard merged is an escalation', () => {
    const g = lesson({status: 'guarded', guard: 'scripts/disk-janitor.mjs', guardSince: '2026-12-01'});
    const {lesson: l, events} = addOccurrence(g, {date: '2026-12-03', evidence: '#1300'});
    assert.equal(l.escalated, '2026-12-03');
    assert.deepEqual(events.map(e => e.kind), ['escalate']);
  });
  it('an occurrence before the guard merged is no escalation', () => {
    const g = lesson({status: 'guarded', guard: 'x', guardSince: '2026-12-01'});
    const {events} = addOccurrence(g, {date: '2026-11-30', evidence: 'late record'});
    assert.equal(events.length, 0);
  });
  it('the work order body has a Work order block of size S', () => {
    const body = guardOrderBody(addOccurrence(lesson(), {date: '2026-11-13', evidence: '#844'}).lesson);
    assert.match(body, /<!-- lesson-guard L-001 -->/);
    assert.match(body, /### Work order\n\nsize: S\n/);
  });
});

describe('applyCheck (the dream pass)', () => {
  it('four quiet weeks make a guarded lesson proven', () => {
    const g = lesson({status: 'guarded', guard: 'x', guardSince: '2026-11-01', firstSeen: '2026-10-30', occurrences: [{date: '2026-10-30', evidence: 'a'}]});
    const {lesson: l, events} = applyCheck(g, {date: '2026-11-29', count: 0});
    assert.equal(l.status, 'proven');
    assert.equal(events[0].kind, 'proven');
  });
  it('three quiet weeks are not enough', () => {
    const g = lesson({status: 'guarded', guard: 'x', guardSince: '2026-11-08'});
    assert.equal(applyCheck(g, {date: '2026-11-29', count: 0}).lesson.status, 'guarded');
  });
  it('a count is an occurrence; a proven lesson that recurs escalates', () => {
    const p = lesson({status: 'proven', guard: 'x', guardSince: '2026-10-01'});
    const {lesson: l, events} = applyCheck(p, {date: '2026-11-29', count: 2, since: '2026-11-22'});
    assert.equal(l.status, 'guarded');
    assert.equal(l.occurrences.length, 2);
    assert.equal(events[0].kind, 'escalate');
  });
  it('a metric that did not run changes nothing but lastCheck', () => {
    const {lesson: l, events} = applyCheck(lesson(), {date: '2026-11-29', count: null, error: 'timeout'});
    assert.equal(l.occurrences.length, 1);
    assert.deepEqual(l.lastCheck, {date: '2026-11-29', count: null, error: 'timeout'});
    assert.equal(events.length, 0);
  });
});

describe('matchLesson and stateSummary', () => {
  it('matches by the regex, never a retired lesson', () => {
    const ls = [lesson({id: 'L-001', status: 'retired'}), lesson({id: 'L-002'})];
    assert.equal(matchLesson(ls, 'autoSprint FAILED disk floor')?.id, 'L-002');
    assert.equal(matchLesson(ls, 'nothing here'), null);
  });
  it('counts the states', () => {
    const s = stateSummary([lesson(), lesson({id: 'L-002', status: 'proven'})]);
    assert.equal(s.sentence, 1);
    assert.equal(s.proven, 1);
  });
});

describe('the metric filters', () => {
  const since = '2026-11-20T00:00:00Z';
  it('countIssues skips PRs and old issues', () => {
    const rows = [
      {number: 1, title: 'Audit: 11 GB free', created_at: '2026-11-21T00:00:00Z'},
      {number: 2, title: '11 GB free', created_at: '2026-11-10T00:00:00Z'},
      {number: 3, title: '11 GB free', created_at: '2026-11-21T00:00:00Z', pull_request: {}},
    ];
    assert.deepEqual(countIssues(rows, {since, re: 'GB free'}).map(i => i.number), [1]);
  });
  it('countMergedPrs with --missing', () => {
    const rows = [
      {number: 1, merged_at: '2026-11-21T00:00:00Z', body: '### Verification\nWork order: #5'},
      {number: 2, merged_at: '2026-11-21T00:00:00Z', body: 'no block'},
      {number: 3, merged_at: null, body: ''},
    ];
    assert.deepEqual(countMergedPrs(rows, {since, missing: '### Verification'}).map(p => p.number), [2]);
  });
  it('countOldOpenPrs', () => {
    const now = Date.parse('2026-11-26T00:00:00Z');
    const rows = [
      {number: 1, state: 'open', head: {ref: 'retro/week-2026-W47'}, created_at: '2026-11-21T00:00:00Z'},
      {number: 2, state: 'open', head: {ref: 'retro/week-2026-W48'}, created_at: '2026-11-25T12:00:00Z'},
      {number: 3, state: 'open', head: {ref: 'qariah/x'}, created_at: '2026-11-01T00:00:00Z'},
    ];
    assert.deepEqual(countOldOpenPrs(rows, {headRe: '^retro/', olderHours: 48, now}).map(p => p.number), [1]);
  });
  it('ownerMessages counts typed text only', () => {
    const lines = [
      JSON.stringify({type: 'user', timestamp: '2026-11-21T01:00:00Z', message: {content: "How's this coming"}}),
      JSON.stringify({type: 'user', timestamp: '2026-11-21T01:00:00Z', message: {content: '<scheduled-task name="x">how is this coming'}}),
      JSON.stringify({type: 'user', timestamp: '2026-11-21T01:00:00Z', isCompactSummary: true, message: {content: 'coming'}}),
      JSON.stringify({type: 'user', timestamp: '2026-11-21T01:00:00Z', message: {content: [{type: 'tool_result', content: 'coming'}]}}),
      JSON.stringify({type: 'user', timestamp: '2026-11-01T01:00:00Z', message: {content: 'coming'}}),
      'not json',
    ];
    assert.equal(ownerMessages(lines, {since, re: 'coming'}).length, 1);
  });
  it('sessionCommands counts each session once', () => {
    const line = JSON.stringify({
      timestamp: '2026-11-21T01:00:00Z',
      message: {content: [{type: 'tool_use', name: 'Bash', input: {command: 'gh api repos/thebayaan/Bayaan/issues/1/comments'}}]},
    });
    const hits = sessionCommands([{name: 'a', lines: [line, line]}, {name: 'b', lines: []}], {since, re: 'thebayaan/Bayaan/issues'});
    assert.deepEqual(hits, ['a']);
  });
});

describe('scripts/lessons.mjs (CLI, on a copy of the ledger)', () => {
  const copy = () => {
    const d = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'lessons-'));
    const f = join(d, 'lessons.ndjson');
    copyFileSync(LEDGER, f);
    return f;
  };
  const run = (f, ...a) =>
    execFileSync('node', [join(ROOT, 'scripts/lessons.mjs'), ...a], {
      encoding: 'utf8',
      env: {...process.env, LESSONS_FILE: f, TODAY: '2026-11-27'},
    });
  it('add, occur and check work, and the ledger stays valid', () => {
    const f = copy();
    const id = run(f, 'add', '--title=Test lesson', '--evidence=#1', '--metric=echo 3', '--match=test lesson').trim();
    assert.match(id, /^L-\d{3}$/);
    assert.match(run(f, 'occur', id, '--evidence=#2'), /EVENT needs-guard/);
    run(f, 'order', id, '--issue=1234');
    run(f, 'guard', id, '--guard=scripts/x.mjs + scripts/__tests__/x.test.mjs', '--since=2026-11-27');
    assert.match(run(f, 'check', `--id=${id}`), /EVENT escalate/);
    assert.match(run(f, 'validate'), /valid/);
  });
});
