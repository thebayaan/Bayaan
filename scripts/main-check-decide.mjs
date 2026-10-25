#!/usr/bin/env node
// @ai
//
// scripts/main-check-decide.mjs
// -----------------------------
// The first job of .github/workflows/main-check.yml. It decides whether the
// scheduled run checks the qariah-main head again.
//
//   - A manual run (workflow_dispatch) always checks.
//   - A scheduled run checks when qariah-main has a commit that no earlier run
//     checked: the newest earlier run that passed or failed has another head.
//   - When the head did not change, the run gives the earlier result: it passes
//     after a pass, and it fails after a failure. So the newest run of the
//     workflow always shows the state of the qariah-main head, and
//     scripts/check-ci-health.mjs reads that state from one run.
//
// The job writes `run=true` or `run=false` to $GITHUB_OUTPUT and exits 1 to
// repeat a failure. Env: GITHUB_REPOSITORY, GITHUB_SHA, GITHUB_EVENT_NAME,
// GITHUB_RUN_ID, GITHUB_OUTPUT, GH_TOKEN (the `gh` CLI reads it).

import {execFileSync} from 'node:child_process';
import {appendFileSync} from 'node:fs';

const WORKFLOW_FILE = 'main-check.yml';
const COUNTED = new Set(['success', 'failure']);

/**
 * Pure: {event, sha, runId, runs} → {run, fail, note}. `runs` are the runs of
 * this workflow on qariah-main, newest first, as the Actions API gives them.
 */
export function decide({event, sha, runId, runs}) {
  if (event !== 'schedule')
    return {run: true, fail: false, note: `${event}: check the head`};
  const prev = (runs || []).find(
    r =>
      String(r.id) !== String(runId) &&
      r.status === 'completed' &&
      COUNTED.has(r.conclusion),
  );
  if (!prev)
    return {run: true, fail: false, note: 'no earlier run: check the head'};
  if (prev.head_sha !== sha)
    return {
      run: true,
      fail: false,
      note: `new commits since ${prev.head_sha.slice(0, 8)}: check the head`,
    };
  if (prev.conclusion === 'failure')
    return {
      run: false,
      fail: true,
      note: `no new commit since the failed run ${prev.html_url}`,
    };
  return {
    run: false,
    fail: false,
    note: `no new commit since the passed run ${prev.html_url}`,
  };
}

function main() {
  const env = process.env;
  const runs = JSON.parse(
    execFileSync('gh', [
      'api',
      `repos/${env.GITHUB_REPOSITORY}/actions/workflows/${WORKFLOW_FILE}/runs?branch=qariah-main&status=completed&per_page=20`,
    ]).toString(),
  ).workflow_runs;
  const d = decide({
    event: env.GITHUB_EVENT_NAME,
    sha: env.GITHUB_SHA,
    runId: env.GITHUB_RUN_ID,
    runs,
  });
  console.log(d.note);
  if (env.GITHUB_OUTPUT) appendFileSync(env.GITHUB_OUTPUT, `run=${d.run}\n`);
  if (d.fail) process.exit(1);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
