#!/usr/bin/env node
// @ai
//
// scripts/lessons-metric.mjs — count the recurrences of one lesson.
// ---------------------------------------------------------------------------
// The `metric` of a lesson in docs/operations/lessons.ndjson is usually one call
// of this script. It prints the matches, then the count alone on the LAST line
// (scripts/lessons.mjs check reads that line). GitHub calls are REST only
// (`gh api repos/...`, page by page), so the script runs in Claude Cloud too.
// The kinds `owner-msgs` and `session-cmds` read the session logs on the Mac
// (~/.claude/projects/*/*.jsonl); a lesson with such a metric has
// "metricHost":"mac", and only the dream pass runs it.
//
// Usage (the window is --since to now; --since is a date or an ISO time; SINCE in the env works too):
//   node scripts/lessons-metric.mjs issues   --re=<regex> [--label=<l>] [--since=YYYY-MM-DD]
//   node scripts/lessons-metric.mjs comments --issue=<n> --re=<regex>
//   node scripts/lessons-metric.mjs prs      [--re=<regex>] [--missing=<regex>]   (merged PRs)
//   node scripts/lessons-metric.mjs open-prs --head-re=<regex> --older-hours=<h>
//   node scripts/lessons-metric.mjs owner-msgs   --re=<regex>     (Mac only)
//   node scripts/lessons-metric.mjs session-cmds --re=<regex>     (Mac only)
//   node scripts/lessons-metric.mjs escaped                       (scripts/escaped-defects.mjs)
// Exit 0 = counted. Exit 1 = could not count (the last line is then not a number).

import {execFileSync} from 'node:child_process';
import {readdirSync, readFileSync, statSync} from 'node:fs';
import {homedir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {GH_REPO, ghApi} from './lib/triage-common.mjs';
import {
  countComments,
  countIssues,
  countMergedPrs,
  countOldOpenPrs,
  ownerMessages,
  sessionCommands,
} from './lib/lessons-metric.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const [kind, ...rest] = process.argv.slice(2);
const args = Object.fromEntries(
  rest.map(a => {
    const m = a.match(/^--([^=]+)(?:=(.*))?$/);
    return m ? [m[1], m[2] ?? true] : [a, true];
  }),
);
// --since (or SINCE) is a date (from 00:00 UTC) or a full ISO time.
const sinceArg =
  args.since ||
  process.env.SINCE ||
  new Date(Date.now() - 7 * 86400000).toISOString().slice(0, 10);
const since = sinceArg.includes('T') ? sinceArg : `${sinceArg}T00:00:00Z`;
const sinceDate = since.slice(0, 10);
const until = args.until ? `${args.until}T00:00:00Z` : undefined;

// Pages of a REST list, newest first, until an item is older than `since`.
function pagesUntil(path, query, stampOf, maxPages = 10) {
  const all = [];
  for (let page = 1; page <= maxPages; page++) {
    const rows =
      ghApi(path, {query: {...query, per_page: 100, page}}) || [];
    all.push(...rows);
    if (rows.length < 100) break;
    const last = rows[rows.length - 1];
    if ((stampOf(last) || '') < since) break;
  }
  return all;
}

// The names of the session logs changed since `since`. Read one file at a time:
// all the logs together do not fit in memory.
function sessionFiles() {
  const base = join(homedir(), '.claude', 'projects');
  const out = [];
  const cutoff = Date.parse(since);
  for (const dir of readdirSync(base)) {
    let names;
    try {
      names = readdirSync(join(base, dir));
    } catch {
      continue;
    }
    for (const n of names) {
      if (!n.endsWith('.jsonl')) continue;
      const f = join(base, dir, n);
      if (statSync(f).mtimeMs < cutoff) continue;
      out.push(f);
    }
  }
  return out;
}

function need(...keys) {
  for (const k of keys)
    if (!args[k]) throw new Error(`${kind} needs --${k}`);
}

function run() {
  switch (kind) {
    case 'issues': {
      need('re');
      const rows = pagesUntil(
        `repos/${GH_REPO}/issues`,
        {state: 'all', since, sort: 'created', direction: 'desc'},
        i => i.created_at,
      );
      return countIssues(rows, {since, until, re: args.re, label: args.label}).map(
        i => `#${i.number} ${i.created_at.slice(0, 10)} ${i.title}`,
      );
    }
    case 'comments': {
      need('issue', 're');
      const rows = [];
      for (let page = 1; page <= 20; page++) {
        const r =
          ghApi(`repos/${GH_REPO}/issues/${args.issue}/comments`, {
            query: {since, per_page: 100, page},
          }) || [];
        rows.push(...r);
        if (r.length < 100) break;
      }
      return countComments(rows, {since, until, re: args.re}).map(
        c => `${c.created_at} ${(c.body || '').split('\n')[0].slice(0, 120)}`,
      );
    }
    case 'prs': {
      const rows = pagesUntil(
        `repos/${GH_REPO}/pulls`,
        {state: 'closed', sort: 'updated', direction: 'desc'},
        p => p.updated_at,
      );
      return countMergedPrs(rows, {
        since,
        until,
        re: args.re,
        missing: args.missing,
      }).map(p => `#${p.number} ${p.merged_at.slice(0, 10)} ${p.title}`);
    }
    case 'open-prs': {
      need('head-re', 'older-hours');
      const rows = pagesUntil(
        `repos/${GH_REPO}/pulls`,
        {state: 'open'},
        () => '9999',
        5,
      );
      return countOldOpenPrs(rows, {
        headRe: args['head-re'],
        olderHours: Number(args['older-hours']),
        now: Date.now(),
      }).map(p => `#${p.number} ${p.created_at.slice(0, 10)} ${p.head.ref}`);
    }
    case 'owner-msgs': {
      need('re');
      const rows = sessionFiles().flatMap(f =>
        ownerMessages(readFileSync(f, 'utf8').split('\n'), {since, until, re: args.re}),
      );
      return rows.map(
        m => `${m.timestamp.slice(0, 16)} ${m.text.replace(/\s+/g, ' ').slice(0, 100)}`,
      );
    }
    case 'session-cmds': {
      need('re');
      return sessionFiles().flatMap(f =>
        sessionCommands([{name: f, lines: readFileSync(f, 'utf8').split('\n')}], {
          since,
          until,
          re: args.re,
        }),
      );
    }
    case 'escaped': {
      const out = execFileSync(
        'node',
        [join(ROOT, 'scripts/escaped-defects.mjs'), `--since=${sinceDate}`, '--json'],
        {encoding: 'utf8', maxBuffer: 64 * 1024 * 1024},
      );
      const j = JSON.parse(out);
      const rows = j.escaped || [];
      return rows.map(r => `#${r.number ?? r.issue} ${r.title || ''}`);
    }
    default:
      throw new Error(
        'usage: lessons-metric.mjs issues|comments|prs|open-prs|owner-msgs|session-cmds|escaped [--re=..] [--since=YYYY-MM-DD]',
      );
  }
}

try {
  const rows = run();
  for (const r of rows) console.log(`  ${r}`);
  console.log(String(rows.length));
} catch (e) {
  console.error(`lessons-metric: ${e.message}`);
  console.log('error');
  process.exit(1);
}
