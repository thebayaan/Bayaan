#!/usr/bin/env node
// @ai
//
// scripts/workflow-red.mjs — the Steward's "red workflows" input (2026-11-18).
// ---------------------------------------------------------------------------
// Reads the failed scheduled workflow runs of the last 24 hours, and for each
// workflow that is red by the rules of scripts/lib/workflow-red.mjs (the last
// two runs failed, or 3 of the last 8), prints the owner-queue item to file:
// its key `workflow-red-<workflow file>`, the lane (`a` for a third-party
// outage that has not failed 3 days in a row), the failing step, the error
// line, and whether an item already names the newest failed run.
//
//   node scripts/workflow-red.mjs            one line for each red workflow
//   node scripts/workflow-red.mjs --json     the full result as JSON
//   --hours=<n>                              the window of failed runs (default 24)
//
// It reads with REST `gh api` and `gh run view --log-failed` only (the Claude
// Cloud proxy refuses GraphQL). It writes nothing. The Steward files the items
// (`.claude/routines/qariah-steward.md`, step 1b).
//
// The `gh api .../actions/runs?status=failure&created=>=<date>` call below is the
// REST form of
//   gh run list -R <repo> --status failure --created ">=<yesterday>" \
//     --json name,databaseId,conclusion,event,createdAt
//
// Env: GH_REPO (else omar-zarka/qariah-v2), GH_TOKEN in CI.
// Exit 0 = done (red or not). 1 = a read failed. 2 = a usage error.

import {execFileSync} from 'node:child_process';
import {pathToFileURL} from 'node:url';
import {
  EVENTS,
  FAILED,
  errorLine,
  failedStepsLine,
  failedDaysInARow,
  redItem,
  redKey,
  redVerdict,
  runMarker,
} from './lib/workflow-red.mjs';

const HOUR = 36e5;

export function parseArgs(argv) {
  const a = {json: false, hours: 24};
  for (const x of argv) {
    if (x === '--json') a.json = true;
    else if (/^--hours=\d+$/.test(x)) a.hours = Number(x.slice(8));
    else throw new Error(`unknown argument: ${x}`);
  }
  return a;
}

function run(cmd, args) {
  return execFileSync(cmd, args, {
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    stdio: ['ignore', 'pipe', 'pipe'],
  });
}

const ghJson = path => JSON.parse(run('gh', ['api', path]));

/** Read GitHub and compute the red workflows. */
export function readRed({repo, hours = 24, now = Date.now()}) {
  const since = new Date(now - hours * HOUR).toISOString().slice(0, 19) + 'Z';
  const failed = ghJson(
    `repos/${repo}/actions/runs?status=failure&created=${encodeURIComponent(
      `>=${since}`,
    )}&per_page=100`,
  ).workflow_runs.filter(r => EVENTS.has(r.event));
  const byWorkflow = new Map();
  for (const r of failed)
    if (!byWorkflow.has(r.workflow_id)) byWorkflow.set(r.workflow_id, r);

  // The owner-queue items of the last 14 days, open or closed, to skip a run that
  // an item already names.
  const items = ghJson(
    `repos/${repo}/issues?labels=owner-queue&state=all&since=${new Date(
      now - 14 * 24 * HOUR,
    ).toISOString()}&per_page=100`,
  );

  const workflows = [];
  for (const [id, sample] of byWorkflow) {
    const runs = ghJson(
      `repos/${repo}/actions/workflows/${id}/runs?status=completed&per_page=30`,
    ).workflow_runs.filter(r => EVENTS.has(r.event));
    const verdict = redVerdict(runs);
    const entry = {path: sample.path, name: sample.name, verdict};
    if (verdict.red) {
      const newest = runs
        .filter(r => FAILED.has(r.conclusion))
        .sort((a, b) => (a.created_at < b.created_at ? 1 : -1))[0];
      let step = null;
      let error = null;
      try {
        const jobs = ghJson(
          `repos/${repo}/actions/runs/${newest.id}/jobs?per_page=100`,
        ).jobs;
        step =
          jobs
            .flatMap(j =>
              (j.steps || [])
                .filter(s => FAILED.has(s.conclusion))
                .map(s => `${j.name} › ${s.name}`),
            )
            .join('; ') || null;
      } catch {
        /* the step stays "not read" */
      }
      try {
        const log = run('gh', [
          'run',
          'view',
          String(newest.id),
          '-R',
          repo,
          '--log-failed',
        ]);
        error = errorLine(log);
        const which = failedStepsLine(log);
        if (which && step) step = `${step} (${which})`;
      } catch {
        /* the error line stays "not read" */
      }
      const daysInARow = failedDaysInARow(runs);
      const item = redItem({
        path: sample.path,
        name: sample.name,
        verdict,
        run: newest,
        step,
        error,
        daysInARow,
      });
      const marker = `<!-- owner-queue:${redKey(sample.path)} -->`;
      const filed = items.find(
        i =>
          (i.body || '').includes(marker) &&
          (i.body || '').includes(runMarker(newest.id)),
      );
      Object.assign(entry, {
        run: {
          id: newest.id,
          url: newest.html_url,
          created_at: newest.created_at,
        },
        step,
        error,
        daysInARow,
        ...item,
        alreadyFiled: filed ? filed.number : null,
      });
    }
    workflows.push(entry);
  }
  return {
    checkedAt: new Date(now).toISOString(),
    since,
    failedRuns: failed.length,
    red: workflows.filter(w => w.verdict.red),
    notRed: workflows
      .filter(w => !w.verdict.red)
      .map(w => ({path: w.path, ...w.verdict})),
  };
}

function main() {
  let args;
  try {
    args = parseArgs(process.argv.slice(2));
  } catch (e) {
    console.error(`workflow-red: ${e.message}`);
    process.exit(2);
  }
  const repo = process.env.GH_REPO || 'omar-zarka/qariah-v2';
  let out;
  try {
    out = readRed({repo, hours: args.hours});
  } catch (e) {
    console.error(
      `workflow-red: FAIL ${String(e.message || e).split('\n')[0]}`,
    );
    process.exit(1);
  }
  if (args.json) {
    console.log(JSON.stringify(out, null, 2));
    return;
  }
  console.log(
    `workflow-red: ${out.failedRuns} failed scheduled run(s) since ${out.since}; ${out.red.length} red workflow(s).`,
  );
  for (const w of out.red)
    console.log(
      `- ${w.key}: ${w.verdict.why}; lane ${w.lane || '?'}; ${
        w.alreadyFiled ? `already filed #${w.alreadyFiled}` : 'to file'
      }; ${w.error || 'error line not read'}`,
    );
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  main();
