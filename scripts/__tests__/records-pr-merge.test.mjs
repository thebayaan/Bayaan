#!/usr/bin/env node
// @ai
//
// scripts/__tests__/records-pr-merge.test.mjs
// -------------------------------------------
// scripts/records-pr-merge.mjs merges a green records PR of the daily digest (D2 A). On
// 2026-11-27 the digest ended before its checks finished, and #1206, #1207 and #1209 waited
// with green checks. The path check is the guard: a PR with any file outside
// planning/digests/ (and, for the digest run, docs/operations/lessons.ndjson) never merges.
//
// Run:  node --test scripts/__tests__/records-pr-merge.test.mjs
// No test calls GitHub: the REST calls go to a fake.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {
  END_MARGIN_MINUTES,
  MAX_WAIT_MINUTES,
  exitCode,
  fileReasons,
  judgeRecordsPr,
  mergeRecordsPrs,
  readRun,
  recordsPath,
  rollupFromRest,
  waitDeadline,
} from '../records-pr-merge.mjs';

const policy = {
  adopt: {
    requiredWorkflows: [
      'Lint & Typecheck',
      'Test',
      'Qariah checks',
      'PR contract',
    ],
    advisoryWorkflows: ['Claude Code Review'],
  },
};
const REPO = 'omar-zarka/qariah-v2';
const HEAD = 'f080db65d582fba9ef97e1d3d5237140e60aea64';

function prOf(over = {}) {
  return {
    number: 1206,
    state: 'open',
    merged: false,
    draft: false,
    mergeable: true,
    changed_files: 2,
    body: '### Verification\nWork order: records\nSize: records\nLane: session\n',
    labels: [],
    base: {ref: 'qariah-main'},
    head: {ref: 'digest/2026-11-24', sha: HEAD, repo: {full_name: REPO}},
    ...over,
  };
}
const FILES = [
  {filename: 'planning/digests/2026-11-24.md', status: 'added'},
  {filename: 'docs/operations/lessons.ndjson', status: 'modified'},
];
const GREEN = [
  ['Lint & Typecheck', 'TypeScript'],
  ['Test', 'Jest'],
  ['Qariah checks', 'Qariah checks (script tests)'],
  ['PR contract', 'pr-contract'],
].map(([workflowName, name]) => ({workflowName, name, conclusion: 'SUCCESS'}));

test('recordsPath: planning/digests/ always; the lessons ledger only with lessons', () => {
  assert.ok(recordsPath('planning/digests/2026-11-24.md'));
  assert.ok(!recordsPath('docs/operations/lessons.ndjson'));
  assert.ok(recordsPath('docs/operations/lessons.ndjson', {lessons: true}));
  for (const p of [
    'planning/digests/',
    'planning/digests/../../scripts/x.mjs',
    'planning/digests//x.md',
    'planning/digests/./x.md',
    'planning/digest/2026-11-24.md',
    'planning/retro-week-47.md',
    'scripts/digest.mjs',
    '.claude/routines/qariah-daily-digest.md',
    'docs/operations/lessons.ndjson.bak',
    'docs/operations/graph-v2.md',
  ])
    assert.ok(!recordsPath(p, {lessons: true}), p);
});

test('fileReasons: the Steward set is planning/digests/ only; the digest set adds the ledger', () => {
  assert.deepEqual(fileReasons(FILES, {lessons: true, changedFiles: 2}), []);
  assert.deepEqual(fileReasons(FILES, {changedFiles: 2}), [
    'docs/operations/lessons.ndjson is outside planning/digests/',
  ]);
  assert.deepEqual(fileReasons([FILES[0]], {changedFiles: 1}), []);
  const withCode = [
    ...FILES,
    {filename: 'scripts/digest.mjs', status: 'modified'},
  ];
  assert.match(
    fileReasons(withCode, {lessons: true}).join(),
    /scripts\/digest\.mjs is outside/,
  );
  // A rename from a code path into planning/digests/ deletes the code file: refuse it.
  const rename = [
    {
      filename: 'planning/digests/x.md',
      previous_filename: 'scripts/x.mjs',
      status: 'renamed',
    },
  ];
  assert.match(fileReasons(rename).join(), /is a rename of scripts\/x\.mjs/);
  assert.match(
    fileReasons([
      {filename: 'planning/digests/2026-11-20.md', status: 'removed'},
    ]).join(),
    /is removed/,
  );
  assert.match(
    fileReasons(FILES, {lessons: true, changedFiles: 3}).join(),
    /not complete/,
  );
  assert.match(fileReasons([]).join(), /no file/);
});

test('rollupFromRest: the newest run of each job, with its workflow name', () => {
  const rollup = rollupFromRest({
    workflowRuns: [
      {check_suite_id: 1, name: 'Test'},
      {check_suite_id: 2, name: 'Test'},
      {check_suite_id: 3, name: 'PR contract'},
    ],
    checkRuns: [
      // The skipped run of the draft, then the run after `gh pr ready`.
      {
        id: 10,
        name: 'Jest',
        status: 'completed',
        conclusion: 'skipped',
        check_suite: {id: 1},
      },
      {
        id: 20,
        name: 'Jest',
        status: 'completed',
        conclusion: 'success',
        check_suite: {id: 2},
      },
      {
        id: 30,
        name: 'pr-contract',
        status: 'in_progress',
        conclusion: null,
        check_suite: {id: 3},
      },
    ],
    statuses: [{context: 'ext', state: 'success'}],
  });
  assert.deepEqual(rollup, [
    {name: 'Jest', workflowName: 'Test', conclusion: 'SUCCESS'},
    {name: 'pr-contract', workflowName: 'PR contract', conclusion: 'PENDING'},
    {name: 'ext', state: 'SUCCESS'},
  ]);
});

test('rollupFromRest: the job of the newest workflow run wins, not the highest check-run id', () => {
  // PR #1215, 2026-11-27: the draft run (older) got its skipped job AFTER the job of the run
  // that `gh pr ready` started, so the skipped job has the higher check-run id.
  const rollup = rollupFromRest({
    workflowRuns: [
      {id: 46035785310, check_suite_id: 124543395654, name: 'Qariah checks'},
      {id: 46035798418, check_suite_id: 124543431605, name: 'Qariah checks'},
    ],
    checkRuns: [
      {
        id: 140630792331,
        name: 'Qariah checks (script tests)',
        status: 'completed',
        conclusion: 'skipped',
        check_suite: {id: 124543395654},
      },
      {
        id: 140630758590,
        name: 'Qariah checks (script tests)',
        status: 'completed',
        conclusion: 'success',
        check_suite: {id: 124543431605},
      },
    ],
  });
  assert.deepEqual(rollup, [
    {
      name: 'Qariah checks (script tests)',
      workflowName: 'Qariah checks',
      conclusion: 'SUCCESS',
    },
  ]);
});

test('judgeRecordsPr: green only for a ready digest PR with records files and green checks', () => {
  const ok = judgeRecordsPr(
    {pr: prOf(), files: FILES, rollup: GREEN},
    {policy, lessons: true},
  );
  assert.equal(ok.verdict, 'green', JSON.stringify(ok));
  // The Steward set: the ledger refuses it.
  assert.equal(
    judgeRecordsPr({pr: prOf(), files: FILES, rollup: GREEN}, {policy}).verdict,
    'refused',
  );
  const refused = over =>
    judgeRecordsPr(
      {pr: prOf(over), files: FILES, rollup: GREEN},
      {policy, lessons: true},
    );
  assert.match(refused({draft: true}).refuse.join(), /draft/);
  assert.match(refused({state: 'closed'}).refuse.join(), /closed/);
  assert.match(
    refused({base: {ref: 'release/x'}}).refuse.join(),
    /not qariah-main/,
  );
  assert.match(
    refused({
      head: {ref: 'digest/2026-11-24', sha: HEAD, repo: {full_name: 'x/fork'}},
    }).refuse.join(),
    /not in this repository/,
  );
  assert.match(
    refused({
      head: {ref: 'qariah/x', sha: HEAD, repo: {full_name: REPO}},
    }).refuse.join(),
    /not digest/,
  );
  assert.match(
    refused({body: 'Work order: #1214'}).refuse.join(),
    /Work order: records/,
  );
  assert.match(
    refused({labels: [{name: 'needs-decision'}]}).refuse.join(),
    /owner decides/,
  );
  assert.match(refused({mergeable: false}).refuse.join(), /conflict/);
  assert.equal(refused({mergeable: null}).verdict, 'waiting');
  // Checks.
  const withChecks = rollup =>
    judgeRecordsPr({pr: prOf(), files: FILES, rollup}, {policy, lessons: true});
  const failed = GREEN.map((c, i) =>
    i === 1 ? {...c, conclusion: 'FAILURE'} : c,
  );
  assert.equal(withChecks(failed).verdict, 'refused');
  const running = GREEN.map((c, i) =>
    i === 1 ? {...c, conclusion: 'PENDING'} : c,
  );
  assert.equal(withChecks(running).verdict, 'waiting');
  assert.equal(
    withChecks(GREEN.slice(0, 3)).verdict,
    'waiting',
    'a gate that did not start',
  );
  const skipped = GREEN.map((c, i) =>
    i === 1 ? {...c, conclusion: 'SKIPPED'} : c,
  );
  const s = withChecks(skipped);
  assert.equal(s.verdict, 'waiting', 'a skipped gate is not a pass');
  assert.match(s.wait.join(), /Test: skipped/);
  const cancelled = GREEN.map((c, i) =>
    i === 3 ? {...c, conclusion: 'CANCELLED'} : c,
  );
  assert.equal(withChecks(cancelled).verdict, 'refused');
});

test('waitDeadline: at most 9 minutes, and 5 minutes before the end of the run', () => {
  const now = Date.parse('2026-11-28T15:10:00Z');
  assert.equal(
    waitDeadline({now, waitMinutes: 30}),
    now + MAX_WAIT_MINUTES * 60000,
  );
  assert.equal(waitDeadline({now, waitMinutes: 0}), now);
  const run = {startedAt: now - 35 * 60000, maxWallMinutes: 45};
  assert.equal(
    waitDeadline({now, waitMinutes: 9, run}),
    run.startedAt + (45 - END_MARGIN_MINUTES) * 60000,
  );
  const late = {startedAt: now - 44 * 60000, maxWallMinutes: 45};
  assert.ok(
    waitDeadline({now, waitMinutes: 9, run: late}) < now,
    'no time left: no wait',
  );
});

test('readRun: the newest run-state file of the task; .last.json does not count', () => {
  const dir = mkdtempSync(join(tmpdir(), 'records-pr-merge-'));
  try {
    const w = (n, o) => writeFileSync(join(dir, n), JSON.stringify(o));
    w('a.json', {task: 'digest', startedAt: 100, limits: {maxWallMinutes: 45}});
    w('b.json', {task: 'digest', startedAt: 200, limits: {maxWallMinutes: 45}});
    w('c.json', {
      task: 'steward',
      startedAt: 300,
      limits: {maxWallMinutes: 60},
    });
    w('d.last.json', {task: 'digest', startedAt: 400});
    writeFileSync(join(dir, 'e.json'), 'not json');
    assert.deepEqual(readRun('digest', dir), {
      startedAt: 200,
      maxWallMinutes: 45,
    });
    assert.equal(readRun('retro', dir), null);
    assert.equal(readRun('digest', join(dir, 'missing')), null);
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
});

// A fake GitHub: the checks finish after `doneAfter` reads of the check runs.
function fakeGitHub({
  files = FILES,
  doneAfter = 0,
  mergeStatus = 200,
  pr = {},
} = {}) {
  const calls = [];
  let clock = Date.parse('2026-11-28T15:00:00Z');
  let checkReads = 0;
  const suites = [
    ['Lint & Typecheck', 'TypeScript'],
    ['Test', 'Jest'],
    ['Qariah checks', 'Qariah checks (script tests)'],
    ['PR contract', 'pr-contract'],
  ];
  const deps = {
    now: () => clock,
    sleep: ms => {
      clock += ms;
    },
    ghPrMerge: (n, sha) => calls.push(`gh pr merge ${n} ${sha}`),
    api: (path, o = {}) => {
      calls.push(`${o.method || 'GET'} ${path}`);
      if (/\/pulls\/\d+$/.test(path))
        return prOf({
          merged: calls.some(c => c.startsWith('gh pr merge')),
          merge_commit_sha: 'm2',
          ...pr,
        });
      if (path.endsWith('/files')) return files;
      if (path.endsWith('/check-runs')) {
        checkReads++;
        const done = checkReads > doneAfter;
        return {
          check_runs: suites.map(([, name], i) => ({
            id: i + 1,
            name,
            status: done ? 'completed' : 'in_progress',
            conclusion: done ? 'success' : null,
            check_suite: {id: i + 1},
          })),
        };
      }
      if (path.endsWith('/actions/runs'))
        return {
          workflow_runs: suites.map(([name], i) => ({
            check_suite_id: i + 1,
            name,
          })),
        };
      if (path.endsWith('/status')) return {statuses: []};
      if (path.endsWith('/merge')) {
        if (mergeStatus === 403)
          throw new Error('gh api PUT x failed: Forbidden (HTTP 403)');
        if (mergeStatus === 409)
          throw new Error(
            'gh api PUT x failed: Head branch was modified (HTTP 409)',
          );
        assert.deepEqual(o.body, {merge_method: 'merge', sha: HEAD});
        return {merged: true, sha: 'm1'};
      }
      throw new Error(`unexpected call ${path}`);
    },
  };
  return {deps, calls};
}

test('mergeRecordsPrs: waits for the checks, then merges at the head that it checked', () => {
  const {deps, calls} = fakeGitHub({doneAfter: 2});
  const [r] = mergeRecordsPrs(
    [1206],
    {lessons: true, waitMinutes: 9, policy},
    deps,
  );
  assert.equal(r.verdict, 'merged', JSON.stringify(r));
  assert.equal(r.mergeCommit, 'm1');
  assert.equal(calls.filter(c => c.endsWith('/merge')).length, 1);
  assert.equal(exitCode([r]), 0);
});

test('mergeRecordsPrs: the time limit ends first → waiting, exit 4, no merge', () => {
  const {deps, calls} = fakeGitHub({doneAfter: 1000});
  const [r] = mergeRecordsPrs(
    [1206],
    {lessons: true, waitMinutes: 2, policy},
    deps,
  );
  assert.equal(r.verdict, 'waiting');
  assert.match(r.reasons.join(), /still running/);
  assert.ok(!calls.some(c => c.endsWith('/merge')));
  assert.equal(exitCode([r]), 4);
});

test('mergeRecordsPrs: a file outside the records paths is never merged', () => {
  const files = [
    ...FILES,
    {filename: 'scripts/digest.mjs', status: 'modified'},
  ];
  const {deps, calls} = fakeGitHub({files: files, pr: {changed_files: 3}});
  const [r] = mergeRecordsPrs(
    [1206],
    {lessons: true, waitMinutes: 9, policy},
    deps,
  );
  assert.equal(r.verdict, 'refused');
  assert.ok(
    !calls.some(c => c.endsWith('/merge') || c.startsWith('gh pr merge')),
  );
  assert.equal(exitCode([r]), 3);
  // The Steward set: the lessons ledger alone refuses the PR too.
  const s = fakeGitHub();
  const [r2] = mergeRecordsPrs([1206], {policy}, s.deps);
  assert.equal(r2.verdict, 'refused');
  assert.ok(!s.calls.some(c => c.endsWith('/merge')));
});

test('mergeRecordsPrs: --dry-run never merges; a 403 uses gh pr merge; a 409 is an error', () => {
  const d = fakeGitHub();
  assert.equal(
    mergeRecordsPrs([1206], {lessons: true, dry: true, policy}, d.deps)[0]
      .verdict,
    'would-merge',
  );
  assert.ok(!d.calls.some(c => c.endsWith('/merge')));
  const f = fakeGitHub({mergeStatus: 403});
  const [r] = mergeRecordsPrs([1206], {lessons: true, policy}, f.deps);
  assert.equal(r.verdict, 'merged', JSON.stringify(r));
  assert.ok(f.calls.includes(`gh pr merge 1206 ${HEAD}`));
  const c = fakeGitHub({mergeStatus: 409});
  const [e] = mergeRecordsPrs([1206], {lessons: true, policy}, c.deps);
  assert.equal(e.verdict, 'error');
  assert.equal(exitCode([e]), 1);
});
