#!/usr/bin/env node
// @ai
//
// scripts/records-pr-merge.mjs — merge a green records PR of the daily digest (Graph v2, D2 A).
// ---------------------------------------------------------------------------
// WHY (2026-11-27): the digest routine opened its records PRs #1206, #1207 and #1209 and
// ended after about 1 minute, before the GitHub checks finished. Nothing merged them, and
// they waited with green checks. The contract (docs/operations/graph-v2.md, D2 A) says that
// the session merges its own records PR when every check on the head commit passes.
//
// Usage:
//   node scripts/records-pr-merge.mjs --pr=<n> [--pr=<n> ...] --lessons --run=digest
//        [--wait-minutes=<m>] [--dry-run] [--json]
//        The digest routine, step 6: wait for the checks of its PRs, then merge each green one.
//   node scripts/records-pr-merge.mjs --open [--dry-run] [--json]
//        The Steward, section 1d: merge each open green `digest/<date>` PR whose files are all
//        under planning/digests/. It does not wait.
//
// A PR merges only when ALL of these are true (judgeRecordsPr):
//   - it is open and not a draft, from a branch `digest/<YYYY-MM-DD>` of this repository,
//     into qariah-main, and its body has the line `Work order: records` (Gate 2);
//   - it has no label `needs-decision` (then the owner decides it);
//   - each file of the PR is under planning/digests/ (with --lessons, also
//     docs/operations/lessons.ndjson). A removed file, a rename from another path, or a file
//     list that is not complete refuses the PR. No other path is ever merged by this script;
//   - GitHub can merge it (no conflict);
//   - every check of the head commit passed: the rules of scripts/local-pr-checks.mjs
//     (judgePr: each workflow of adopt.requiredWorkflows ran, no check failed, no check
//     still runs), and each required workflow has a SUCCESS run (a skipped check is not a pass).
// The merge is a merge commit at the head commit that was checked: REST
// `PUT pulls/<n>/merge` with `sha`, the same as `gh pr merge --merge --match-head-commit <sha>`.
//
// The wait: a read every 30 s, for --wait-minutes (at most 9, so that one call ends inside the
// 10-minute limit of a Bash tool call). With --run=<task>, the wait also ends 5 minutes before
// the wall clock of that scheduled run (runLimits.<task>.maxWallMinutes, from its run-state
// file), so the run has time for run-end.sh and the report.
// REST only: the Claude Cloud GitHub proxy refuses GraphQL (`gh pr checks`, `gh pr view`).
//
// Exit: 0 = each PR merged (with --dry-run: each would merge); with --open, the list was read.
//       3 = a PR is refused: these steps never merge it (the line says why).
//       4 = a check still runs, or GitHub has not computed "mergeable", at the end of the wait.
//       1 = a GitHub call failed. 2 = usage.

import {execFileSync} from 'node:child_process';
import {readFileSync, readdirSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {judgePr} from './local-pr-checks.mjs';
import {readPolicy} from './lib/auto-sprint-policy.mjs';
import {GH_REPO, collectPages, ghApi} from './lib/triage-common.mjs';
/* global SharedArrayBuffer, Atomics -- Node globals; the shared ESLint env is the RN app's */

export const DIGEST_DIR = 'planning/digests/';
export const LESSONS_FILE = 'docs/operations/lessons.ndjson';
export const DIGEST_BRANCH = /^digest\/\d{4}-\d{2}-\d{2}$/;
export const HOLD_LABEL = 'needs-decision';
export const MAX_WAIT_MINUTES = 9;
export const END_MARGIN_MINUTES = 5;
export const POLL_SECONDS = 30;

/** Is `p` a path that these steps may merge? planning/digests/…, and with `lessons` the ledger. */
export function recordsPath(p, {lessons = false} = {}) {
  const s = String(p || '');
  if (s.split('/').some(x => x === '..' || x === '.' || x === '')) return false;
  if (s.startsWith(DIGEST_DIR) && s.length > DIGEST_DIR.length) return true;
  return lessons && s === LESSONS_FILE;
}

/** The reasons why the files of a PR are not records only. [] = records only. */
export function fileReasons(files, {lessons = false, changedFiles} = {}) {
  const list = files || [];
  const allowed = lessons ? `${DIGEST_DIR} and ${LESSONS_FILE}` : DIGEST_DIR;
  const out = [];
  if (!list.length) out.push('the PR has no file');
  if (Number.isInteger(changedFiles) && changedFiles !== list.length)
    out.push(
      `the file list is not complete (${list.length} of ${changedFiles} files)`,
    );
  for (const f of list) {
    if (!recordsPath(f.filename, {lessons}))
      out.push(`${f.filename} is outside ${allowed}`);
    if (f.previous_filename && !recordsPath(f.previous_filename, {lessons}))
      out.push(`${f.filename} is a rename of ${f.previous_filename}`);
    if (f.status === 'removed')
      out.push(`${f.filename} is removed (the digest never removes a record)`);
  }
  return out;
}

/**
 * The check rollup of a commit from REST, in the shape of GraphQL `statusCheckRollup`:
 * for each workflow job, the check run of the newest workflow run (with its workflow name),
 * then the commit statuses. A check run that did not complete reads PENDING.
 */
export function rollupFromRest({checkRuns, workflowRuns, statuses}) {
  const runOfSuite = new Map(
    (workflowRuns || []).map(w => [w.check_suite_id, w]),
  );
  // The newest WORKFLOW RUN wins, then the newest check run. The check-run id alone is not
  // enough: on PR #1215 (2026-11-27) the skipped job of the draft run got a higher id than
  // the passed job of the run that `gh pr ready` started.
  const newest = new Map();
  for (const c of checkRuns || []) {
    const run = runOfSuite.get(c.check_suite && c.check_suite.id) || {};
    const rank = [Number(run.id) || 0, Number(c.id) || 0];
    const key = `${run.name || ''}\u0000${c.name}`;
    const had = newest.get(key);
    if (
      !had ||
      rank[0] > had.rank[0] ||
      (rank[0] === had.rank[0] && rank[1] > had.rank[1])
    )
      newest.set(key, {...c, wf: run.name, rank});
  }
  return [
    ...[...newest.values()].map(c => ({
      name: c.name,
      workflowName: c.wf,
      conclusion:
        c.status === 'completed'
          ? String(c.conclusion || 'NONE').toUpperCase()
          : 'PENDING',
    })),
    ...(statuses || []).map(s => ({
      name: s.context,
      state: String(s.state || 'PENDING').toUpperCase(),
    })),
  ];
}

/**
 * The verdict for one PR: {verdict: 'green'|'waiting'|'refused', refuse: [...], wait: [...]}.
 * `pr` is the REST pull request, `files` the REST files of the PR, `rollup` from rollupFromRest.
 */
export function judgeRecordsPr(
  {pr, files, rollup},
  {policy, lessons = false} = {},
) {
  const refuse = [];
  const wait = [];
  const head = pr.head || {};
  const base = pr.base || {};
  if (pr.merged) refuse.push('the PR is merged');
  else if (pr.state !== 'open') refuse.push(`the PR is ${pr.state}`);
  if (pr.draft) refuse.push('the PR is a draft');
  if (base.ref !== 'qariah-main')
    refuse.push(`the base is ${base.ref}, not qariah-main`);
  if (!head.repo || head.repo.full_name !== GH_REPO)
    refuse.push('the branch is not in this repository');
  if (!DIGEST_BRANCH.test(head.ref || ''))
    refuse.push(`the branch ${head.ref} is not digest/<YYYY-MM-DD>`);
  if (
    !/^Work order:\s*records\s*$/im.test(
      String(pr.body || '').replace(/\r/g, ''),
    )
  )
    refuse.push('the body has no line "Work order: records"');
  if ((pr.labels || []).some(l => l.name === HOLD_LABEL))
    refuse.push(`the label ${HOLD_LABEL}: the owner decides this PR`);
  refuse.push(...fileReasons(files, {lessons, changedFiles: pr.changed_files}));
  if (pr.mergeable === false)
    refuse.push('GitHub cannot merge it (a conflict with qariah-main)');
  else if (pr.mergeable !== true)
    wait.push('GitHub has not computed "mergeable" yet');
  const checks = judgePr(
    {
      number: pr.number,
      headRefOid: head.sha,
      headRefName: head.ref,
      baseRefName: base.ref,
      mergeable: 'MERGEABLE', // judged above, from REST
      statusCheckRollup: rollup,
    },
    policy,
  );
  for (const r of checks.reasons)
    (/still running|did not start/.test(r) ? wait : refuse).push(r);
  // A skipped check is not a pass (CLAUDE.md, "Open every PR as a draft"). Just after
  // `gh pr ready`, the newest run of a gate can still be the skipped run of the draft.
  for (const wf of policy?.adopt?.requiredWorkflows || []) {
    const runs = (rollup || []).filter(c => c.workflowName === wf);
    if (
      runs.length &&
      runs.every(c => c.conclusion === 'SKIPPED' || c.conclusion === 'NEUTRAL')
    )
      wait.push(`${wf}: skipped on the head commit (the gate must run)`);
  }
  const verdict = refuse.length ? 'refused' : wait.length ? 'waiting' : 'green';
  return {verdict, refuse, wait};
}

/** The time (ms) at which the wait ends. `run` = {startedAt, maxWallMinutes} or null. */
export function waitDeadline({now, waitMinutes, run}) {
  const m = Math.max(0, Math.min(Number(waitMinutes) || 0, MAX_WAIT_MINUTES));
  let end = now + m * 60000;
  if (run && run.startedAt > 0 && run.maxWallMinutes > 0)
    end = Math.min(
      end,
      run.startedAt + (run.maxWallMinutes - END_MARGIN_MINUTES) * 60000,
    );
  return end;
}

/**
 * The newest run-state file of a scheduled run of `task` → {startedAt, maxWallMinutes}, or
 * null (no run: an interactive session). The files are the ones of
 * .claude/hooks/qariah-run-limits.cjs: <main checkout>/.claude/.run-state/<session>.json.
 */
export function readRun(task, dir) {
  let names;
  try {
    names = readdirSync(dir).filter(
      n => n.endsWith('.json') && !n.endsWith('.last.json'),
    );
  } catch {
    return null;
  }
  let best = null;
  for (const n of names) {
    try {
      const st = JSON.parse(readFileSync(join(dir, n), 'utf8'));
      if (st.task !== task || !(st.startedAt > 0)) continue;
      if (!best || st.startedAt > best.startedAt)
        best = {
          startedAt: st.startedAt,
          maxWallMinutes: st.limits && st.limits.maxWallMinutes,
        };
    } catch {
      /* a state file that does not parse: the hook stops that run */
    }
  }
  return best;
}

function runStateDir() {
  if (process.env.QARIAH_RUN_STATE_DIR) return process.env.QARIAH_RUN_STATE_DIR;
  const common = execFileSync(
    'git',
    ['rev-parse', '--path-format=absolute', '--git-common-dir'],
    {encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore']},
  ).trim();
  return join(dirname(common), '.claude', '.run-state');
}

function sleepMs(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, Math.max(0, ms));
}

/** The REST calls this script makes. The tests replace them. */
export const restDeps = {
  api: ghApi,
  now: () => Date.now(),
  sleep: sleepMs,
  ghPrMerge: (n, sha) =>
    execFileSync(
      'gh',
      [
        'pr',
        'merge',
        String(n),
        '-R',
        GH_REPO,
        '--merge',
        '--match-head-commit',
        sha,
      ],
      {encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe']},
    ),
};

function pagesOf(api, path, key, query = {}) {
  return collectPages(
    page => (api(path, {query: {...query, per_page: 100, page}}) || {})[key],
    {what: path},
  );
}

/**
 * Read one PR and the checks of its head commit. The files are read between two reads of
 * the PR, and the two heads must be the same, so the files belong to the head that is judged.
 */
export function readPr(n, deps = restDeps) {
  const path = `repos/${GH_REPO}/pulls/${n}`;
  for (let i = 0; i < 3; i++) {
    const pr = deps.api(path);
    const files = deps.api(`${path}/files`, {paginate: true});
    const again = deps.api(path);
    if (!pr || !again || pr.head.sha !== again.head.sha) continue;
    const sha = again.head.sha;
    const c = `repos/${GH_REPO}/commits/${sha}`;
    const rollup = rollupFromRest({
      checkRuns: pagesOf(deps.api, `${c}/check-runs`, 'check_runs'),
      workflowRuns: pagesOf(
        deps.api,
        `repos/${GH_REPO}/actions/runs`,
        'workflow_runs',
        {head_sha: sha},
      ),
      statuses: (deps.api(`${c}/status`, {query: {per_page: 100}}) || {})
        .statuses,
    });
    return {pr: again, files, rollup};
  }
  throw new Error(`PR #${n}: its head moved during each of 3 reads`);
}

/** Merge `n` with a merge commit at `sha`. → the merge commit. */
export function mergeAt(n, sha, deps = restDeps) {
  try {
    const r = deps.api(`repos/${GH_REPO}/pulls/${n}/merge`, {
      method: 'PUT',
      body: {merge_method: 'merge', sha},
    });
    if (!r || !r.merged)
      throw new Error(`the merge of #${n} did not report merged`);
    return r.sha;
  } catch (e) {
    // The cloud proxy allows `gh pr merge` (its pull-request set). Use it only when the
    // REST merge is forbidden; --match-head-commit holds the same head.
    if (!/HTTP 403/.test(String(e.message))) throw e;
    deps.ghPrMerge(n, sha);
    const pr = deps.api(`repos/${GH_REPO}/pulls/${n}`);
    if (!pr || !pr.merged) throw new Error(`gh pr merge ${n} did not merge it`);
    return pr.merge_commit_sha;
  }
}

/**
 * Wait for the checks of each PR, then merge each green one.
 * → [{pr, branch, head, verdict: 'merged'|'would-merge'|'refused'|'waiting'|'error', reasons, mergeCommit}]
 */
export function mergeRecordsPrs(
  numbers,
  {lessons = false, waitMinutes = 0, run = null, dry = false, policy},
  deps = restDeps,
) {
  const deadline = waitDeadline({now: deps.now(), waitMinutes, run});
  const out = new Map();
  let todo = [...numbers];
  for (;;) {
    const next = [];
    for (const n of todo) {
      let seen;
      try {
        seen = readPr(n, deps);
      } catch (e) {
        out.set(n, {pr: n, verdict: 'error', reasons: [e.message]});
        continue;
      }
      const j = judgeRecordsPr(seen, {policy, lessons});
      const row = {
        pr: n,
        branch: seen.pr.head.ref,
        head: seen.pr.head.sha,
        verdict: j.verdict,
        reasons: j.verdict === 'refused' ? j.refuse : j.wait,
      };
      out.set(n, row);
      if (j.verdict === 'waiting') next.push(n);
      if (j.verdict !== 'green') continue;
      if (dry) {
        row.verdict = 'would-merge';
        continue;
      }
      try {
        row.mergeCommit = mergeAt(n, row.head, deps);
        row.verdict = 'merged';
      } catch (e) {
        row.verdict = 'error';
        row.reasons = [e.message];
      }
    }
    todo = next;
    const left = deadline - deps.now();
    if (!todo.length || left <= 0) break;
    deps.sleep(Math.min(POLL_SECONDS * 1000, left));
  }
  return numbers.map(n => out.get(n));
}

/** The open PRs from a `digest/<date>` branch into qariah-main. */
export function openDigestPrs(deps = restDeps) {
  return deps
    .api(`repos/${GH_REPO}/pulls`, {
      query: {state: 'open', base: 'qariah-main'},
      paginate: true,
    })
    .filter(p => DIGEST_BRANCH.test((p.head && p.head.ref) || ''))
    .map(p => p.number);
}

export function exitCode(rows) {
  const v = new Set(rows.map(r => r.verdict));
  if (v.has('error')) return 1;
  if (v.has('refused')) return 3;
  if (v.has('waiting')) return 4;
  return 0;
}

const WORD = {
  merged: 'MERGED',
  'would-merge': 'WOULD MERGE',
  refused: 'REFUSED',
  waiting: 'WAITING',
  error: 'ERROR',
};

export function line(r) {
  const at = r.head ? ` ${r.branch} at ${r.head.slice(0, 9)}` : '';
  const tail =
    r.verdict === 'merged'
      ? `: merge commit ${r.mergeCommit}`
      : r.reasons && r.reasons.length
      ? `: ${r.reasons.join('; ')}`
      : '';
  return `records-pr-merge: ${WORD[r.verdict]} #${r.pr}${at}${tail}`;
}

function main() {
  const argv = process.argv.slice(2);
  const prs = argv
    .filter(a => a.startsWith('--pr='))
    .flatMap(a => a.slice(5).split(','))
    .filter(Boolean);
  const open = argv.includes('--open');
  const waitArg = argv.find(a => a.startsWith('--wait-minutes='));
  const runArg = argv.find(a => a.startsWith('--run='));
  const known = a =>
    a.startsWith('--pr=') ||
    a === waitArg ||
    a === runArg ||
    ['--open', '--lessons', '--dry-run', '--json'].includes(a);
  const bad = argv.filter(a => !known(a));
  if (
    bad.length ||
    open === Boolean(prs.length) ||
    prs.some(n => !/^\d+$/.test(n)) ||
    (open && (waitArg || argv.includes('--lessons')))
  ) {
    console.error(
      'usage: node scripts/records-pr-merge.mjs --pr=<n> [--pr=<n> ...] [--lessons] [--run=<task>] [--wait-minutes=<m>] [--dry-run] [--json]\n' +
        '       node scripts/records-pr-merge.mjs --open [--dry-run] [--json]',
    );
    process.exit(2);
  }
  let rows;
  try {
    const policy = readPolicy();
    const run = runArg ? readRun(runArg.slice(6), runStateDir()) : null;
    const numbers = open ? openDigestPrs() : prs.map(Number);
    if (open && !numbers.length)
      console.log('records-pr-merge: no open digest PR');
    rows = mergeRecordsPrs(numbers, {
      lessons: argv.includes('--lessons'),
      waitMinutes: waitArg ? Number(waitArg.split('=')[1]) : 0,
      run,
      dry: argv.includes('--dry-run'),
      policy,
    });
  } catch (e) {
    console.error(`records-pr-merge: ERROR ${e.message}`);
    process.exit(1);
  }
  if (argv.includes('--json')) console.log(JSON.stringify(rows, null, 2));
  else for (const r of rows) console.log(line(r));
  const code = exitCode(rows);
  process.exit(open && code !== 1 ? 0 : code);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  main();
