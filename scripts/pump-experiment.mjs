#!/usr/bin/env node
// @ai
//
// scripts/pump-experiment.mjs — the mount pump experiment, treatment against
// control. Read only: two HogQL queries and one flag read.
//
//   node scripts/pump-experiment.mjs                  # since the start (2026-11-13)
//   node scripts/pump-experiment.mjs --since=2026-11-20
//   node scripts/pump-experiment.mjs --json
//
// It prints, for each arm of the PostHog flag `background_mount_pump` and for
// each pump state: persons, person-days, cold starts, ANR exits (cold starts
// after `prev_exit_reason = anr`), slow returns (`app_return_slow`) and their
// frame times; then the ANR-exit difference and the slow-return rate ratio,
// with 95% intervals. scripts/lib/pump-experiment.mjs has the definitions.
//
// The kill switch is the flag itself: turn `background_mount_pump` off in
// PostHog (or set the variant `control` to 100%), and the pump stops at once.
//
// Settings: POSTHOG_PERSONAL_API_TOKEN and POSTHOG_PROJECT_ID from the
// environment (`set -a && . ./.env.local && set +a`).
//
// Exit 0 = printed, 1 = an API or settings error, 2 = usage error.

import {createPosthogClient, posthogConfig} from './lib/posthog-client.mjs';
import {labExclusionSQL} from './lib/lab-exclusion.mjs';
import {
  compareArms,
  EXPERIMENT_START,
  PUMP_FLAG_ID,
  renderReport,
  rowsToSplits,
  splitQuery,
} from './lib/pump-experiment.mjs';

function parseArgs(argv) {
  const o = {since: EXPERIMENT_START, json: false};
  for (const a of argv) {
    if (a === '--json') o.json = true;
    else if (a.startsWith('--since=')) o.since = a.slice('--since='.length);
    else {
      console.error(`unknown argument: ${a}`);
      process.exit(2);
    }
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(o.since)) {
    console.error(`--since must be YYYY-MM-DD, not ${o.since}`);
    process.exit(2);
  }
  return o;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const config = posthogConfig();
  if (!config.token || !config.project) {
    console.error(
      'POSTHOG_PERSONAL_API_TOKEN and POSTHOG_PROJECT_ID are not set (source .env.local).',
    );
    process.exit(1);
  }
  const ph = createPosthogClient({...config, timeoutMs: 60000});
  const labSQL = labExclusionSQL();
  const [armRows, stateRows, flagRaw] = await Promise.all([
    ph.hogql(splitQuery({by: 'arm', since: args.since, labSQL}), {cap: 20}),
    ph.hogql(splitQuery({by: 'state', since: args.since, labSQL}), {cap: 20}),
    ph.request(`/feature_flags/${PUMP_FLAG_ID}/`).catch(() => null),
  ]);
  const arms = rowsToSplits(armRows);
  const states = rowsToSplits(stateRows);
  const comparison = compareArms(arms);
  const flag = flagRaw
    ? {
        active: flagRaw.active && !flagRaw.deleted,
        variants: flagRaw.filters?.multivariate?.variants ?? [],
      }
    : null;
  if (args.json) {
    console.log(
      JSON.stringify(
        {since: args.since, flag, arms, states, comparison},
        null,
        2,
      ),
    );
    return;
  }
  for (const line of renderReport({
    since: args.since,
    arms,
    states,
    comparison,
    flag,
  })) {
    console.log(line);
  }
}

main().catch(e => {
  console.error(String(e?.message ?? e));
  process.exit(1);
});
