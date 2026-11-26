#!/usr/bin/env node
// @ai
//
// scripts/work-start.mjs — Gate 1 of Graph v2: open or adopt a work order.
// -------------------------------------------------------------------------
// Every unit of work that changes the repository has a work order, except a records
// change (docs/operations/graph-v2.md → "Gate 1 — the work order"). A work order is a
// GitHub issue with the label `work-order` and a `### Work order` block. The open
// work-order issues are the live registry of the work in flight.
//
// Run it in the worktree of the work, in the first turn of real work:
//
//   # a new issue
//   node scripts/work-start.mjs --size=S --title="Fix the X label" \
//     --scope="one line of scope" --files="components/x.tsx" \
//     --upstream="qariah-only — none" [--devices=pixel3,iphone]
//
//   # adopt an existing issue (a scoped issue, a triage issue, a brief)
//   node scripts/work-start.mjs --adopt=1234 --size=M --upstream="not-applicable — none"
//
//   # link this worktree to an open work order (a second worktree, a new session)
//   node scripts/work-start.mjs --order=1234 [--rebind]
//
//   node scripts/work-start.mjs --size=records    # prints the records rule; no issue
//   node scripts/work-start.mjs --list            # the open work orders (the registry)
//
// Options: --holder=<local_… | task name> (default: $CLAUDE_CODE_HOST_SESSION_ID),
//   --branch (default: the current branch), --worktree (default: the top of this
//   checkout, or "cloud"), --proposal=<artifact URL> (size L),
//   --external="<R2 catalog, TestFlight upload, …>" (the external-state writes of the work,
//   hard rule #14: it adds an `### External state` section, and --list shows it), --dry-run.
//
// The size rules:
//   S        one line of scope.
//   M        --scope=#<n> names an issue with a valid `### Scope` block
//            (scripts/lib/scope-block.mjs); an adopted issue may hold the block itself.
//   L        a Scope block, --proposal=<artifact URL>, and an owner comment `go` on the
//            issue. With no `go` yet, the script files the issue and stops (exit 3).
//
// On success it writes the issue number to <worktree>/.claude/.work-order (git ignores
// .claude/*). The edit hook .claude/hooks/qariah-work-order.mjs reads that file.
//
// Exit: 0 done, 1 a rule failed or GitHub failed, 2 usage error, 3 an L waits for `go`.

import {execFileSync} from 'node:child_process';
import {mkdirSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {
  GH_REPO,
  addIssueLabels,
  createIssue,
  getIssue,
  listIssues,
  updateIssue,
  upsertLabel,
} from './lib/triage-common.mjs';
import {
  parseScopeBlock,
  validateScope,
  checkScope,
} from './lib/scope-block.mjs';
import {
  SIZES,
  WORK_ORDER_FILE,
  WORK_ORDER_LABEL,
  parseWorkOrderBlock,
  splitList,
  upsertWorkOrderBlock,
  validateWorkOrder,
} from './work-lib.mjs';

export const OWNER_LOGIN =
  process.env.QARIAH_OWNER_LOGIN || GH_REPO.split('/')[0];

/** True when one comment of the owner is the word `go` (any case, any text after a line break). */
export function hasOwnerGo(comments, owner = OWNER_LOGIN) {
  return (comments || []).some(
    c =>
      c.author &&
      c.author.login === owner &&
      /^\s*go\b/i.test(String(c.body || '')),
  );
}

/**
 * The size rules of Gate 1. `scopeIssue` is the issue that --scope=#n names (or the
 * adopted issue), with its body. Returns {ok, errors, waitForGo}.
 */
export function checkSizeRules({size, scope, scopeIssue, proposal, comments}) {
  const errors = [];
  let waitForGo = false;
  if (!SIZES.includes(size) || size === 'records') {
    errors.push(`size must be S, M or L here (got "${size}")`);
    return {ok: false, errors, waitForGo};
  }
  if (!scope) errors.push('the work order needs a scope (--scope)');
  if (size === 'M' || size === 'L') {
    if (!scopeIssue) {
      errors.push(
        `a size ${size} work order needs --scope=#<issue> with a valid ### Scope block, or --adopt of such an issue`,
      );
    } else {
      const v = validateScope(parseScopeBlock(scopeIssue.body));
      // The Scope block itself refuses Size L ("split it"). An L work order is the
      // owner's exception to that rule, so it ignores only that one error.
      const errs =
        size === 'L'
          ? v.errors.filter(e => !/^Size is not S or M/.test(e))
          : v.errors;
      if (v.missing.length || errs.length) {
        errors.push(
          `issue #${scopeIssue.number} has no valid ### Scope block: ` +
            [...v.missing.map(k => `missing ${k}`), ...errs].join('; '),
        );
      }
    }
  }
  if (size === 'L') {
    if (!proposal || !/^https:\/\/\S+$/.test(proposal))
      errors.push('a size L work order needs --proposal=<artifact URL>');
    if (!hasOwnerGo(comments)) waitForGo = true;
  }
  return {ok: errors.length === 0, errors, waitForGo};
}

// ---------------------------------------------------------------------------

function parseFlags(argv) {
  const f = {};
  for (const a of argv) {
    const m = /^--([^=]+)(?:=(.*))?$/s.exec(a);
    if (m) f[m[1]] = m[2] ?? true;
  }
  return f;
}

function git(args, cwd = process.cwd()) {
  try {
    return execFileSync('git', ['-C', cwd, ...args], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
  } catch {
    return '';
  }
}

function die(msg, code = 1) {
  console.error(`work-start: ${msg}`);
  process.exit(code);
}

function writeOrderFile(top, n, dry) {
  const f = join(top, WORK_ORDER_FILE);
  if (dry) {
    console.log(`work-start: (dry run) would write ${n} to ${f}`);
    return;
  }
  mkdirSync(dirname(f), {recursive: true});
  writeFileSync(f, `${n}\n`);
  console.log(`work-start: wrote ${f} (work order #${n})`);
}

export function hasLabel(issue, name) {
  return (issue.labels || []).some(l => (l && l.name ? l.name : l) === name);
}

function issueNumber(s) {
  const m = /^#?(\d+)$/.exec(String(s || '').trim());
  return m ? Number(m[1]) : null;
}

/** The `### External state` section of a body ('' when none). */
export function externalState(body) {
  const m =
    /^###\s+External state\s*\n([\s\S]*?)(?=^#{1,6}\s|(?![\s\S]))/m.exec(
      String(body || ''),
    );
  return m ? m[1].trim() : '';
}

function withExternal(body, ext) {
  if (!ext || ext === true || externalState(body)) return body;
  return `${String(body).trimEnd()}\n\n### External state\n\n${splitList(ext)
    .map(x => `- ${x}`)
    .join('\n')}\n`;
}

function listOrders() {
  const rows = listIssues({labels: [WORK_ORDER_LABEL]});
  if (!rows.length) {
    console.log('No open work orders.');
    return;
  }
  for (const i of rows) {
    const w = parseWorkOrderBlock(i.body) || {};
    console.log(
      `#${i.number}  ${w.size || '?'}  ${w.branch || '?'}  holder=${
        w.holder || '?'
      }\n` +
        `      ${i.title}\n      files: ${w.files || '?'}` +
        (externalState(i.body)
          ? `\n      external state: ${externalState(i.body).replace(
              /\n/g,
              ' ',
            )}`
          : ''),
    );
  }
}

export function main(argv = process.argv.slice(2)) {
  const f = parseFlags(argv);
  const dry = !!f['dry-run'];
  if (f.help || f.h) {
    console.log(
      'node scripts/work-start.mjs --size=S|M|L --title=… --scope=… --files=… --upstream=… | --adopt=<n> | --order=<n> | --list | --size=records',
    );
    return 0;
  }
  if (f.list) {
    listOrders();
    return 0;
  }
  if (f.size === 'records') {
    console.log(
      'work-start: a records change (docs, records and ledgers only) needs no work order.\n' +
        'Write `Work order: records` and `Size: records` in the ### Verification block of the PR.\n' +
        'The records paths are in scripts/work-lib.mjs → isRecordsPath().',
    );
    return 0;
  }

  const top = git(['rev-parse', '--show-toplevel']);
  if (!top && !f.worktree) die('run it inside the worktree of the work', 2);
  const branch = f.branch || git(['rev-parse', '--abbrev-ref', 'HEAD']);
  if (!branch || branch === 'HEAD')
    die('the checkout has no branch; pass --branch=<branch>', 2);
  if (branch === 'qariah-main' && !f.branch)
    die(
      'this checkout is on qariah-main. Make a worktree and a branch for the work first',
      2,
    );
  const holder = f.holder || process.env.CLAUDE_CODE_HOST_SESSION_ID || '';
  const worktree = f.worktree || top;

  // --- link to an open work order -----------------------------------------
  if (f.order) {
    const n = issueNumber(f.order);
    if (!n) die('--order takes an issue number', 2);
    const issue = getIssue(n, {comments: true});
    if (issue.state !== 'open') die(`#${n} is not open`);
    if (!hasLabel(issue, WORK_ORDER_LABEL))
      die(`#${n} has no label ${WORK_ORDER_LABEL}; use --adopt=${n}`);
    const w = parseWorkOrderBlock(issue.body);
    if (!w) die(`#${n} has no ### Work order block; use --adopt=${n}`);
    if (w.branch !== branch) {
      if (!f.rebind)
        die(
          `#${n} names branch ${w.branch}, this checkout is on ${branch}. ` +
            `pr-contract checks that the work order names the PR's branch. ` +
            `Pass --rebind to move the work order to this branch.`,
        );
      const next = {...w, branch, worktree, holder: holder || w.holder};
      if (!dry) updateIssue(n, {body: upsertWorkOrderBlock(issue.body, next)});
      console.log(`work-start: #${n} now names ${branch} (${worktree}).`);
    }
    if (w.size === 'L' && !hasOwnerGo(issue.comments)) {
      console.error(
        `work-start: #${n} is size L and has no owner comment "go" yet. Do not start.`,
      );
      return 3;
    }
    if (top) writeOrderFile(top, n, dry);
    return 0;
  }

  // --- create or adopt ----------------------------------------------------
  const size = f.size;
  if (!SIZES.includes(size))
    die(`--size must be one of ${SIZES.join(' | ')}`, 2);
  if (!holder)
    die(
      '--holder=<local_… or task name> is required ($CLAUDE_CODE_HOST_SESSION_ID is not set)',
      2,
    );
  if (!f.upstream)
    die(
      '--upstream="<upstream-first | qariah-only | not-applicable> — <ledger row, RFC, or none>" is required',
      2,
    );

  const adoptN = f.adopt ? issueNumber(f.adopt) : null;
  if (f.adopt && !adoptN) die('--adopt takes an issue number', 2);
  const adopted = adoptN ? getIssue(adoptN, {comments: true}) : null;
  if (adopted && adopted.state !== 'open') die(`#${adoptN} is not open`);

  // The issue that holds the Scope block: --scope=#n, else the adopted issue.
  let scope = f.scope && f.scope !== true ? String(f.scope) : '';
  const scopeRef = issueNumber(scope);
  let scopeIssue = null;
  if (scopeRef) scopeIssue = scopeRef === adoptN ? adopted : getIssue(scopeRef);
  else if (adopted && checkScope(adopted.body).fields.goal) {
    scopeIssue = adopted;
    if (!scope) scope = `#${adoptN}`;
  }
  const scopeFields = scopeIssue ? parseScopeBlock(scopeIssue.body) : {};
  const files = f.files || scopeFields.files || '';
  if (!files)
    die('--files="<globs>" is required (or a Scope block with Files)', 2);

  const fields = {
    size,
    holder,
    branch,
    worktree,
    files: splitList(files).join(', '),
    devices: f.devices ? splitList(f.devices).join(', ') : 'none',
    upstream: String(f.upstream),
    scope,
  };
  const v = validateWorkOrder(fields);
  const rules = checkSizeRules({
    size,
    scope,
    scopeIssue,
    proposal: f.proposal,
    comments: adopted ? adopted.comments : [],
  });
  const errors = [...v.errors, ...rules.errors];
  if (errors.length)
    die(`the work order is not valid:\n  - ${errors.join('\n  - ')}`);

  if (dry) {
    console.log(
      withExternal(
        upsertWorkOrderBlock(adopted ? adopted.body : '', fields),
        f.external,
      ).trim(),
    );
    console.log('work-start: (dry run) no issue written.');
    return 0;
  }

  upsertLabel(
    WORK_ORDER_LABEL,
    '0e8a16',
    'Graph v2 Gate 1: a unit of work in flight (scripts/work-start.mjs)',
  );
  let n;
  if (adopted) {
    n = adoptN;
    updateIssue(n, {
      body: withExternal(
        upsertWorkOrderBlock(adopted.body, fields),
        f.external,
      ),
    });
    addIssueLabels(n, [WORK_ORDER_LABEL]);
    console.log(`work-start: adopted #${n} as a work order.`);
  } else {
    if (!f.title || f.title === true)
      die('--title is required for a new issue', 2);
    const intro =
      size === 'L'
        ? `Proposal: ${f.proposal}\n\nAn owner comment \`go\` on this issue starts the work.`
        : 'Opened by `node scripts/work-start.mjs`. Close it with `node scripts/work-close.mjs`.';
    const created = createIssue({
      title: String(f.title),
      body: withExternal(upsertWorkOrderBlock(intro, fields), f.external),
      labels: [WORK_ORDER_LABEL],
    });
    n = created.number;
    console.log(`work-start: opened work order #${n}: ${created.url}`);
  }

  if (rules.waitForGo) {
    console.error(
      `work-start: #${n} is size L. Wait for the owner comment "go" on #${n}, then run\n` +
        `  node scripts/work-start.mjs --order=${n}\n` +
        'File an owner-queue item for it: node scripts/owner-queue.mjs ask --kind=decision …',
    );
    return 3;
  }
  if (top) writeOrderFile(top, n, false);
  return 0;
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  try {
    process.exit(main());
  } catch (e) {
    die(e.message);
  }
}
