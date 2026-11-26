#!/usr/bin/env node
// @ai
//
// scripts/digest-week.mjs — the weekly numbers of Graph v2 (W5), for the weekly retro.
// ---------------------------------------------------------------------------
// Contract docs/operations/graph-v2.md, "The weekly numbers": PRs by lane and by gate,
// owner messages per day, owner-queue time to answer, disk low-water events,
// device-presence misses, `rate_limit` stops, and the state of each lesson.
// The rules are in scripts/lib/digest.mjs (weekNumbers); the reads in
// scripts/lib/digest-io.mjs. Owner messages come from the newest dream record
// (planning/dreams/<date>.md), because only the Mac can read the session logs.
//
// Usage:
//   node scripts/digest-week.mjs --since=YYYY-MM-DD [--until=YYYY-MM-DD] [--json]
// It prints a Markdown table (one row for each number). A number it could not read is
// `not read`, never 0. Exit 0 = printed. Exit 1 = bad input.

import {readdirSync, readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {collect, parseDreamMarker, weekNumbers, weekRows} from './lib/digest.mjs';
import {diskFloors, maxWall, readInputs} from './lib/digest-io.mjs';
import {parseLedger} from './lib/lessons.mjs';
import {addDays, ownerDate} from './lib/run-health.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const args = Object.fromEntries(
  process.argv.slice(2).map(a => {
    const m = a.match(/^--([^=]+)(?:=(.*))?$/);
    return m ? [m[1], m[2] ?? true] : [a, true];
  }),
);

function newestDream() {
  try {
    const dir = join(ROOT, 'planning/dreams');
    const f = readdirSync(dir).filter(n => /^\d{4}-\d{2}-\d{2}\.md$/.test(n)).sort().pop();
    return f ? parseDreamMarker(readFileSync(join(dir, f), 'utf8')) : null;
  } catch {
    return null;
  }
}

function main() {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(args.since || '')) throw new Error('--since=YYYY-MM-DD is required');
  const now = Date.now();
  const until = args.until || ownerDate(now);
  const inputs = readInputs(`${addDays(args.since, -1)}T00:00:00Z`);
  const lessons = parseLedger(readFileSync(join(ROOT, 'docs/operations/lessons.ndjson'), 'utf8'));
  const days = [];
  for (let d = args.since; d < until; d = addDays(d, 1))
    days.push(collect({date: d, now, lessons, floors: diskFloors(ROOT), maxWallMinutes: maxWall(ROOT), ...inputs}));
  const w = weekNumbers(days, {lessons, dream: newestDream()});
  if (args.json) return console.log(JSON.stringify(w, null, 2));
  console.log(`Weekly numbers ${args.since} .. ${until} (scripts/digest-week.mjs)\n`);
  console.log('| Metric | This week |\n|---|---|');
  for (const [k, v] of weekRows(w)) console.log(`| ${k} | ${v} |`);
}

try {
  main();
} catch (e) {
  console.error(`digest-week: ${e.message}`);
  process.exit(1);
}
