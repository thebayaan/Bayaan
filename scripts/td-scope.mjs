#!/usr/bin/env node
// @ai
//
// scripts/td-scope.mjs
// --------------------
// The TECH_DEBT scoping lane (owner, 2026-11-28). It reads TECH_DEBT.md and the open issues
// with the label `scoped`, prints the first-pass class of each open row, and files one scoped
// issue for a row. The rules are in scripts/lib/td-scope.mjs. The daily triage routine runs it
// on Mondays (.claude/routines/qariah-daily-triage.md, "TECH_DEBT scoping").
//
//   node scripts/td-scope.mjs list [--all] [--json] [--issues-file=<json>]
//       One line for each open row with no open scoped issue (--all: every row):
//       `#<id> class=<1|2|3|resolved> reason=<…> plan=<yes|no> scoped=<#n|none> [protected: …]`.
//       --issues-file reads the issues from a JSON file (a test, or no network).
//   node scripts/td-scope.mjs file --td=<id> --title=<text> --bundle=<name> --body-file=<path> [--dry-run]
//       Validates the `### Scope` block (scripts/lib/scope-block.mjs), checks that its Source
//       names the row and that no open scoped issue names it, keeps to 10 issues in 7 days,
//       and files the issue with the labels `scoped`, `bundle:<name>` and the next `order:<n>`.
//
// Every write goes through scripts/lib/triage-common.mjs, so shadow mode refuses it.
// Exit 0 = done, 1 = refused, 2 = usage error.

import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {
  GH_REPO,
  createIssue,
  ghApi,
  isShadowRun,
  listIssues,
  upsertLabel,
} from './lib/triage-common.mjs';
import {checkScope} from './lib/scope-block.mjs';
import {MARKER, fileProblems, nextOrder, report} from './lib/td-scope.mjs';
import {ROOT} from './lib/owner-actions-facts.mjs';

const argv = process.argv.slice(2);
const flags = Object.fromEntries(
  argv
    .filter(a => a.startsWith('--'))
    .map(a => {
      const m = a.match(/^--([^=]+)(?:=(.*))?$/);
      return [m[1], m[2] ?? true];
    }),
);
const [cmd] = argv.filter(a => !a.startsWith('--'));

function usage(msg) {
  if (msg) console.error(`❌ ${msg}`);
  console.error(
    'usage: td-scope.mjs list [--all] [--json] [--issues-file=<json>] | file --td=<id> --title=<text> --bundle=<name> --body-file=<path> [--dry-run]',
  );
  process.exit(2);
}

function scopedIssues() {
  if (typeof flags['issues-file'] === 'string')
    return JSON.parse(readFileSync(flags['issues-file'], 'utf8'));
  return listIssues({labels: 'scoped', state: 'open'});
}

function cmdList() {
  const md = readFileSync(join(ROOT, 'TECH_DEBT.md'), 'utf8');
  const rows = report(md, scopedIssues(), {all: !!flags.all});
  if (flags.json) {
    console.log(JSON.stringify(rows, null, 2));
    return;
  }
  for (const r of rows) {
    const p = r.protected.length ? ` protected: ${r.protected.join('; ')}` : '';
    console.log(
      `#${r.id} class=${r.cls} reason=${r.reason} plan=${
        r.plan ? 'yes' : 'no'
      } scoped=${
        r.scoped.length ? r.scoped.map(n => `#${n}`).join(',') : 'none'
      }${p} — ${r.item}`,
    );
  }
  const count = k => rows.filter(r => String(r.cls) === k).length;
  console.log(
    `TD SCOPE: ${rows.length} rows — class 1: ${count('1')}, class 2: ${count(
      '2',
    )}, class 3: ${count('3')}, resolved: ${count('resolved')}`,
  );
}

function cmdFile() {
  const td = Number(flags.td);
  const {title, bundle} = flags;
  const bodyFile = flags['body-file'];
  if (!td || typeof title !== 'string' || typeof bundle !== 'string')
    usage('file needs --td, --title and --bundle');
  if (typeof bodyFile !== 'string') usage('file needs --body-file');
  if (!/^[a-z0-9-]+$/.test(bundle)) usage(`bad bundle name: ${bundle}`);
  const text = readFileSync(bodyFile, 'utf8');
  const issues = scopedIssues();
  const problems = fileProblems({td, check: checkScope(text), issues});
  if (problems.length) {
    for (const p of problems) console.log(`REFUSED: ${p}`);
    process.exit(1);
  }
  // The issue list can lag a create by a few seconds, so read the order labels too:
  // on 2026-11-28 three issues filed in one minute got the same order.
  const repoLabels =
    typeof flags['issues-file'] === 'string'
      ? []
      : ghApi(`repos/${GH_REPO}/labels`, {
          query: {per_page: 100},
          paginate: true,
        });
  const order = nextOrder([...issues, {labels: repoLabels}]);
  const labels = ['scoped', `bundle:${bundle}`, `order:${order}`];
  const body = `${text.trim()}\n\n${MARKER}\n`;
  if (flags['dry-run']) {
    console.log(`DRY RUN: would file "${title}" with ${labels.join(', ')}`);
    return;
  }
  upsertLabel(`order:${order}`, 'dcd9cc', 'Pickup order of the scoped worker');
  const made = createIssue({title, body, labels});
  console.log(
    `✓ #${made.number} ${made.url} (TECH_DEBT #${td}, ${labels.join(', ')})`,
  );
}

try {
  if (cmd === 'list') cmdList();
  else if (cmd === 'file') cmdFile();
  else usage(cmd ? `unknown command: ${cmd}` : '');
} catch (e) {
  console.error(
    `❌ ${e.message}${
      isShadowRun() ? ' (shadow mode is on: .claude/.shadow-run)' : ''
    }`,
  );
  process.exit(1);
}
