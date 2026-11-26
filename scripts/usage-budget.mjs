#!/usr/bin/env node
// @ai
//
// scripts/usage-budget.mjs — the Usage Budget gate (Graph v2, D6 A).
//
//   node scripts/usage-budget.mjs <task> [--now=<ISO time>] [--json]
//
// It reads `usageBudget` from docs/operations/auto-sprint-policy.json on
// origin/qariah-main (like the run-limits hook), else from this checkout
// (QARIAH_POLICY_FILE overrides both), and prints one line:
//
//   usage-budget: verdict=<run|priority|wait|cheaper> task=<t> window=<name|none> nextWindowMin=<n|none> — <reason>
//
// Exit 0 = run (run, priority). Exit 5 = wait: the run ends SKIPPED with
// `--stop=budget_window`. Exit 6 = cheaper: the run goes on, and every step goes to
// the qariah-runner agent (Sonnet). Exit 1 = the block is missing or invalid; the
// caller does not stop the run on it (a broken budget must not stop the daily work).
// scripts/run-start.sh calls it. The rules are in scripts/lib/usage-budget.mjs.

import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {decide, validate} from './lib/usage-budget.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const tree = join(here, '..');
const rel = 'docs/operations/auto-sprint-policy.json';

function loadPolicy() {
  if (process.env.QARIAH_POLICY_FILE)
    return {
      source: process.env.QARIAH_POLICY_FILE,
      policy: JSON.parse(readFileSync(process.env.QARIAH_POLICY_FILE, 'utf8')),
    };
  try {
    const text = execFileSync(
      'git',
      ['-C', tree, 'show', `origin/qariah-main:${rel}`],
      {encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore']},
    );
    const policy = JSON.parse(text);
    if (policy.usageBudget) return {source: `origin/qariah-main:${rel}`, policy};
  } catch {
    // fall through to the checkout
  }
  return {
    source: join(tree, rel),
    policy: JSON.parse(readFileSync(join(tree, rel), 'utf8')),
  };
}

const args = process.argv.slice(2);
const task = args.find(a => !a.startsWith('--'));
const json = args.includes('--json');
const nowArg = (args.find(a => a.startsWith('--now=')) || '').slice(6);
if (!task) {
  console.error('usage: node scripts/usage-budget.mjs <task> [--now=<ISO>] [--json]');
  process.exit(2);
}
const now = nowArg ? new Date(nowArg) : new Date();
if (Number.isNaN(now.getTime())) {
  console.error(`usage-budget: --now is not a time: ${nowArg}`);
  process.exit(2);
}

let loaded;
try {
  loaded = loadPolicy();
} catch (e) {
  console.log(`usage-budget: verdict=run task=${task} window=none nextWindowMin=none — WARN cannot read the policy (${e.message})`);
  process.exit(1);
}
const budget = loaded.policy.usageBudget;
const problems = validate(budget);
if (problems.length) {
  console.log(`usage-budget: verdict=run task=${task} window=none nextWindowMin=none — WARN usageBudget is not valid: ${problems.join('; ')}`);
  process.exit(1);
}
const r = decide(budget, task, now);
if (json) {
  console.log(JSON.stringify({task, now: now.toISOString(), source: loaded.source, cheaperModel: budget.cheaperModel || null, ...r}));
} else {
  console.log(
    `usage-budget: verdict=${r.verdict} task=${task} window=${r.window || 'none'} nextWindowMin=${r.minutesToNextWindow ?? 'none'} — ${r.reason}`,
  );
}
process.exit(r.verdict === 'wait' ? 5 : r.verdict === 'cheaper' ? 6 : 0);
