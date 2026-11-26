#!/usr/bin/env node
// @ai
//
// scripts/work-close.mjs — write the close note of a work order (Graph v2, D7 A).
// ------------------------------------------------------------------------------
// Each session that holds a work order writes a close note before it ends
// (docs/operations/graph-v2.md → "The close note"). The note is one comment on the
// work-order issue. The daily digest (W5) and the Dispatcher (W2) read it, so the
// format is fixed: scripts/work-lib.mjs → renderCloseNote() / parseCloseNote().
//
//   node scripts/work-close.mjs --order=<n> --outcome=DONE|PARTIAL|BLOCKED|FAILED \
//     [--prs=1201,1202]            default: the PRs whose head is the work order's branch
//     [--went-wrong="line 1|line 2|line 3"]   at most three lines, "|" splits them
//     [--interventions=<count>] [--why="why 1|why 2"]   one why for each intervention
//     [--lesson="one line"]
//     [--keep-open]                do not close the issue (default: close on DONE or FAILED)
//     [--dry-run]                  print the note; write nothing
//
// A PARTIAL or BLOCKED work order stays open, so the registry still shows it.
// On close it removes <worktree>/.claude/.work-order when that file names this order.
//
// Exit: 0 done, 1 GitHub or a rule failed, 2 usage error.

import {execFileSync} from 'node:child_process';
import {rmSync} from 'node:fs';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {
  GH_REPO,
  closeIssue,
  commentOnIssue,
  getIssue,
  ghApi,
} from './lib/triage-common.mjs';
import {
  OUTCOMES,
  WORK_ORDER_FILE,
  parseWorkOrderBlock,
  readWorkOrderFile,
  renderCloseNote,
} from './work-lib.mjs';

function parseFlags(argv) {
  const f = {};
  for (const a of argv) {
    const m = /^--([^=]+)(?:=(.*))?$/s.exec(a);
    if (m) f[m[1]] = m[2] ?? true;
  }
  return f;
}

const lines = s =>
  s && s !== true
    ? String(s)
        .split('|')
        .map(x => x.trim())
        .filter(Boolean)
    : [];

function die(msg, code = 1) {
  console.error(`work-close: ${msg}`);
  process.exit(code);
}

function prsOfBranch(branch) {
  if (!branch) return [];
  const owner = GH_REPO.split('/')[0];
  const rows = ghApi(`repos/${GH_REPO}/pulls`, {
    query: {state: 'all', head: `${owner}:${branch}`},
    paginate: true,
  });
  return rows.map(p => p.number).sort((a, b) => a - b);
}

export function main(argv = process.argv.slice(2)) {
  const f = parseFlags(argv);
  const n = Number(String(f.order || '').replace(/^#/, ''));
  if (!n) die('--order=<n> is required', 2);
  if (!OUTCOMES.includes(f.outcome))
    die(`--outcome must be one of ${OUTCOMES.join(' | ')}`, 2);

  const issue = getIssue(n);
  const w = parseWorkOrderBlock(issue.body) || {};
  const prs = f.prs
    ? String(f.prs)
        .split(',')
        .map(x => x.trim().replace(/^#/, ''))
        .filter(Boolean)
    : prsOfBranch(w.branch);
  const why = lines(f.why);
  const count = f.interventions ? Number(f.interventions) : why.length;
  if (!Number.isInteger(count) || count < 0)
    die('--interventions must be a whole number', 2);
  if (why.length && why.length !== count)
    die(
      `--interventions=${count} needs ${count} --why lines (got ${why.length})`,
      2,
    );

  const note = renderCloseNote({
    outcome: f.outcome,
    prs,
    wentWrong: lines(f['went-wrong']),
    interventions: {count, why},
    lesson: f.lesson && f.lesson !== true ? String(f.lesson) : 'none',
  });

  if (f['dry-run']) {
    process.stdout.write(note);
    console.log('work-close: (dry run) nothing written.');
    return 0;
  }

  const close =
    !f['keep-open'] && (f.outcome === 'DONE' || f.outcome === 'FAILED');
  if (close && issue.state === 'open') {
    closeIssue(n, {
      reason: f.outcome === 'DONE' ? 'completed' : 'not planned',
      comment: note,
    });
    console.log(`work-close: wrote the close note on #${n} and closed it.`);
  } else {
    const url = commentOnIssue(n, note);
    console.log(`work-close: wrote the close note on #${n}: ${url}`);
  }

  if (close) {
    let top = '';
    try {
      top = execFileSync('git', ['rev-parse', '--show-toplevel'], {
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      }).trim();
    } catch {
      /* not in a checkout */
    }
    for (const t of new Set(
      [top, w.worktree].filter(x => x && x !== 'cloud'),
    )) {
      try {
        if (readWorkOrderFile(t) === n) {
          rmSync(join(t, WORK_ORDER_FILE), {force: true});
          console.log(`work-close: removed ${join(t, WORK_ORDER_FILE)}`);
        }
      } catch {
        /* the worktree is gone */
      }
    }
  }
  return 0;
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  try {
    process.exit(main());
  } catch (e) {
    die(e.message);
  }
}
