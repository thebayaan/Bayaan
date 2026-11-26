#!/usr/bin/env node
// @ai
//
// scripts/lessons.mjs — read and change the lessons ledger (Graph v2, W5).
// ---------------------------------------------------------------------------
// The ledger is docs/operations/lessons.ndjson (contract: docs/operations/
// graph-v2.md, "The lessons ledger"). The rules are in scripts/lib/lessons.mjs.
//
// Usage:
//   node scripts/lessons.mjs list [--json] [--status=<s>]
//   node scripts/lessons.mjs summary                       (JSON: counts, needsGuard, escalated)
//   node scripts/lessons.mjs validate
//   node scripts/lessons.mjs add --title=<t> --evidence=<e> --metric=<cmd> [--match=<regex>]
//                                [--date=YYYY-MM-DD] [--metric-host=any|mac]
//   node scripts/lessons.mjs occur <id> --evidence=<e> [--date=YYYY-MM-DD]
//   node scripts/lessons.mjs check [--id=<id>] [--host=any|mac] [--dry-run] [--json]
//   node scripts/lessons.mjs guard <id> --guard="<path and its test>" [--since=YYYY-MM-DD]
//   node scripts/lessons.mjs order <id> --issue=<n>        (the guard work order is filed)
//   node scripts/lessons.mjs retire <id> --why=<text>
//
// `check` runs each lesson's metric with SINCE = the time of its last check,
// reads the count from the last line of the output, and applies the rules:
// a count > 0 is an occurrence (an ESCALATE when the guard had merged); four
// quiet weeks make a lesson `proven`. A metric with "metricHost":"mac" runs
// only on the Mac (`--host=mac`, the default on macOS outside Claude Cloud).
// Each line of output that starts with `EVENT ` is one rule event.
//
// Env: LESSONS_FILE (default docs/operations/lessons.ndjson), TODAY (tests).
// Exit 0 = done. Exit 1 = bad input or an invalid ledger.

import {execSync} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  addOccurrence,
  applyCheck,
  formatLedger,
  lastSeen,
  needsGuard,
  nextId,
  parseLedger,
  stateSummary,
  validateLedger,
} from './lib/lessons.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const FILE =
  process.env.LESSONS_FILE || join(ROOT, 'docs/operations/lessons.ndjson');
const [cmd, ...rest] = process.argv.slice(2);
const pos = rest.filter(a => !a.startsWith('--'));
const args = Object.fromEntries(
  rest
    .filter(a => a.startsWith('--'))
    .map(a => {
      const m = a.match(/^--([^=]+)(?:=(.*))?$/);
      return [m[1], m[2] ?? true];
    }),
);
const today = () => process.env.TODAY || new Date().toISOString().slice(0, 10);

const load = () => parseLedger(readFileSync(FILE, 'utf8'));
function save(lessons) {
  const p = validateLedger(lessons);
  if (p.length) throw new Error(`the ledger would be invalid:\n  ${p.join('\n  ')}`);
  if (args['dry-run']) return;
  writeFileSync(FILE, formatLedger(lessons));
}
const find = (lessons, id) => {
  const l = lessons.find(x => x.id === id);
  if (!l) throw new Error(`no lesson ${id}`);
  return l;
};
const replace = (lessons, l) => lessons.map(x => (x.id === l.id ? l : x));
const printEvents = events =>
  events.forEach(e => console.log(`EVENT ${e.kind} ${e.id} — ${e.why}`));

function defaultHost() {
  return process.platform === 'darwin' && process.env.CLAUDE_CODE_REMOTE !== 'true'
    ? 'mac'
    : 'any';
}

function runMetric(l, sinceIso) {
  try {
    const out = execSync(l.metric, {
      cwd: ROOT,
      encoding: 'utf8',
      env: {...process.env, SINCE: sinceIso},
      timeout: 180000,
      maxBuffer: 32 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'pipe'],
      shell: '/bin/bash',
    });
    const last = out.trim().split('\n').pop().trim();
    if (!/^\d+$/.test(last)) return {count: null, error: `last line "${last.slice(0, 60)}"`};
    return {count: Number(last), detail: out.trim().split('\n').slice(0, -1)};
  } catch (e) {
    return {count: null, error: String(e.message || e).split('\n')[0].slice(0, 160)};
  }
}

function main() {
  switch (cmd) {
    case 'list': {
      let ls = load();
      if (args.status) ls = ls.filter(l => l.status === args.status);
      if (args.json) return console.log(JSON.stringify(ls, null, 2));
      for (const l of ls)
        console.log(
          `${l.id} ${l.status.padEnd(8)} ${String(l.occurrences.length).padStart(2)}x last ${lastSeen(l)}${needsGuard(l) ? ' NEEDS-GUARD' : ''}${l.escalated ? ` ESCALATED ${l.escalated}` : ''} — ${l.title}`,
        );
      return;
    }
    case 'summary':
      return console.log(JSON.stringify(stateSummary(load()), null, 2));
    case 'validate': {
      const p = validateLedger(load());
      if (p.length) {
        console.error(p.join('\n'));
        process.exit(1);
      }
      return console.log(`lessons: ${load().length} valid`);
    }
    case 'add': {
      for (const k of ['title', 'evidence', 'metric'])
        if (!args[k]) throw new Error(`add needs --${k}`);
      const ls = load();
      const date = args.date || today();
      const l = {
        id: nextId(ls),
        title: args.title,
        firstSeen: date,
        occurrences: [{date, evidence: args.evidence}],
        status: 'sentence',
        guard: '',
        metric: args.metric,
        ...(args['metric-host'] ? {metricHost: args['metric-host']} : {}),
        ...(args.match ? {match: args.match} : {}),
      };
      save([...ls, l]);
      return console.log(l.id);
    }
    case 'occur': {
      const id = pos[0];
      if (!id || !args.evidence) throw new Error('occur needs <id> --evidence=<e>');
      const ls = load();
      const {lesson, events} = addOccurrence(find(ls, id), {
        date: args.date || today(),
        evidence: args.evidence,
      });
      save(replace(ls, lesson));
      console.log(`${id}: ${lesson.occurrences.length} occurrences, ${lesson.status}`);
      return printEvents(events);
    }
    case 'guard': {
      const id = pos[0];
      if (!id || !args.guard) throw new Error('guard needs <id> --guard=<path>');
      const ls = load();
      const l = {
        ...find(ls, id),
        status: 'guarded',
        guard: args.guard,
        guardSince: args.since || today(),
      };
      delete l.escalated;
      save(replace(ls, l));
      return console.log(`${id}: guarded by ${l.guard} since ${l.guardSince}`);
    }
    case 'order': {
      const id = pos[0];
      if (!id || !args.issue) throw new Error('order needs <id> --issue=<n>');
      const ls = load();
      save(replace(ls, {...find(ls, id), guardOrder: `#${String(args.issue).replace('#', '')}`}));
      return console.log(`${id}: guard work order #${args.issue}`);
    }
    case 'retire': {
      const id = pos[0];
      if (!id || !args.why) throw new Error('retire needs <id> --why=<text>');
      const ls = load();
      save(replace(ls, {...find(ls, id), status: 'retired', retiredWhy: args.why, retiredOn: today()}));
      return console.log(`${id}: retired`);
    }
    case 'check': {
      const host = args.host || defaultHost();
      let ls = load();
      const results = [];
      for (const l0 of ls) {
        if (args.id && l0.id !== args.id) continue;
        if (l0.status === 'retired') continue;
        if ((l0.metricHost || 'any') === 'mac' && host !== 'mac') {
          results.push({id: l0.id, skipped: 'mac metric'});
          continue;
        }
        const sinceIso = l0.lastCheck?.at || `${lastSeen(l0)}T00:00:00Z`;
        const at = new Date().toISOString();
        const r = runMetric(l0, sinceIso);
        const {lesson, events} = applyCheck(l0, {
          date: today(),
          count: r.count,
          error: r.error,
          since: sinceIso.slice(0, 10),
        });
        lesson.lastCheck = {...lesson.lastCheck, at};
        ls = replace(ls, lesson);
        results.push({id: l0.id, since: sinceIso, count: r.count, error: r.error, detail: r.detail, events});
        console.log(
          `${l0.id} since ${sinceIso.slice(0, 16)}: ${r.count ?? `not counted (${r.error})`}`,
        );
        printEvents(events);
      }
      save(ls);
      if (args.json) console.log(JSON.stringify(results, null, 2));
      return;
    }
    default:
      throw new Error(
        'usage: lessons.mjs list|summary|validate|add|occur|check|guard|order|retire (see the file header)',
      );
  }
}

try {
  main();
} catch (e) {
  console.error(`lessons: ${e.message}`);
  process.exit(1);
}
