#!/usr/bin/env node
// @ai
//
// qariah-work-order — the logic of the PreToolUse hook .claude/hooks/qariah-work-order.sh
// (matcher "Edit|Write|MultiEdit|NotebookEdit"). Graph v2, Gate 1 (docs/operations/graph-v2.md).
//
// WHAT IT DOES
//   In an INTERACTIVE session, it denies a file edit in a Qariah worktree that has no
//   work order (no <worktree>/.claude/.work-order). The deny message tells the agent to
//   run `node scripts/work-start.mjs`. It allows:
//     - a records path (scripts/work-lib.mjs → isRecordsPath(), the same rule as the
//       `records` check of scripts/pr-contract.mjs),
//     - a path that git ignores (it does not change the repository),
//     - a path outside a git checkout, or in a checkout that is not Qariah
//       (the origin URL does not name qariah-v2),
//     - every edit in a SCHEDULED run: a session that ran scripts/run-start.sh (its
//       run-state file <main>/.claude/.run-state/<session_id>.json or .last.json exists),
//       a session with the .claude/.autonomous-run marker, or a session that Claude Code
//       marks unattended (CLAUDE_CODE_SESSION_ATTENDED=0).
//
// MODE. 'warn' (now): the edit goes through, and the session gets the message once (as
// additionalContext for the model and a systemMessage for the user). 'deny': exit 2.
// The coordinating session asked for 'warn' until the streams W2–W5 of Graph v2 have
// merged (2026-11-26), so that no session is stopped before it has a work order.
// A separate PR sets MODE to 'deny'.
//
// FAIL OPEN. An input that does not parse, or a git error, allows the edit. This hook is
// a reminder of Gate 1, not a security control; pr-contract is the check that blocks.
//
// Exit 2 = deny (stderr goes to the model). Exit 0 = allow.
//
// Test overrides (the hook's own environment only; a Bash command cannot set them):
//   QARIAH_RUN_STATE_DIR    the run-state directory (the same variable as qariah-run-limits)
//   QARIAH_WORK_ORDER_MODE  warn | deny, in place of MODE
//   QARIAH_WORK_ORDER_WARN_DIR  where the warn-once markers go (default: $TMPDIR)

import {execFileSync} from 'node:child_process';
import {
  existsSync,
  mkdirSync,
  readFileSync,
  realpathSync,
  writeFileSync,
} from 'node:fs';
import {createHash} from 'node:crypto';
import {tmpdir} from 'node:os';
import {dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
export const MODE = 'warn';
const QARIAH_REMOTE =
  /[/:]omar-zarka\/qariah-v2(\.git)?\/?$|[/:]qariah-v2(\.git)?\/?$/;

function git(dir, args) {
  try {
    return execFileSync('git', ['-C', dir, ...args], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
      timeout: 5000,
    }).trim();
  } catch {
    return null;
  }
}

function nearestDir(p) {
  let d = dirname(p);
  while (d && !existsSync(d)) {
    const up = dirname(d);
    if (up === d) return null;
    d = up;
  }
  return d;
}

function scheduled(input, mainRoot) {
  if (process.env.CLAUDE_CODE_SESSION_ATTENDED === '0') return true;
  const sid = String(input.session_id || '');
  const stateDir =
    process.env.QARIAH_RUN_STATE_DIR ||
    (mainRoot ? join(mainRoot, '.claude', '.run-state') : '');
  if (
    sid &&
    stateDir &&
    (existsSync(join(stateDir, `${sid}.json`)) ||
      existsSync(join(stateDir, `${sid}.last.json`)))
  )
    return true;
  for (const root of [process.env.CLAUDE_PROJECT_DIR, mainRoot]) {
    if (root && existsSync(join(root, '.claude', '.autonomous-run')))
      return true;
  }
  return false;
}

/** {allow:true} or {allow:false, reason}. */
export async function decide(input) {
  const tool = input.tool_name;
  if (!['Edit', 'Write', 'MultiEdit', 'NotebookEdit'].includes(tool))
    return {allow: true};
  const ti = input.tool_input || {};
  const raw = ti.file_path || ti.notebook_path;
  if (!raw) return {allow: true};
  const cwd = input.cwd || process.cwd();
  const abs = isAbsolute(raw) ? raw : resolve(cwd, raw);

  const dir = nearestDir(abs);
  if (!dir) return {allow: true};
  const top = git(dir, ['rev-parse', '--show-toplevel']);
  if (!top) return {allow: true};
  const remote = git(top, ['config', '--get', 'remote.origin.url']) || '';
  if (!QARIAH_REMOTE.test(remote)) return {allow: true};

  const common = git(top, [
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  ]);
  const mainRoot = common ? dirname(common) : top;
  if (scheduled(input, mainRoot)) return {allow: true};

  // The path relative to the top of its checkout. Resolve links in the existing part.
  let realTop = top;
  let realAbs = abs;
  try {
    realTop = realpathSync(top);
    const d = realpathSync(dir);
    realAbs = join(d, relative(dir, abs));
  } catch {
    /* keep the plain paths */
  }
  const rel = relative(realTop, realAbs).split(sep).join('/');
  if (!rel || rel.startsWith('../')) return {allow: true};

  // The records rule of this hook's own checkout (never code from the edited tree).
  const {isRecordsPath, readWorkOrderFile} = await import(
    pathToFileURL(join(HERE, '..', '..', 'scripts', 'work-lib.mjs')).href
  );

  if (isRecordsPath(rel)) return {allow: true};
  // An ignored path (build output, .claude/ state, node_modules) is not a repository change.
  if (git(top, ['check-ignore', '-q', '--', rel]) !== null)
    return {allow: true};
  if (readWorkOrderFile(top)) return {allow: true};

  const script = existsSync(join(top, 'scripts', 'work-start.mjs'))
    ? 'node scripts/work-start.mjs'
    : `node ${join(mainRoot, 'scripts', 'work-start.mjs')}`;
  return {
    allow: false,
    reason:
      `WORK ORDER (Graph v2, Gate 1): ${top} has no .claude/.work-order, so this edit of ${rel} is denied.\n` +
      `Open a work order first, in this worktree:\n` +
      `  ${script} --size=S --title="…" --scope="one line" --files="<globs>" --upstream="qariah-only — none"\n` +
      `  ${script} --adopt=<issue> --size=S|M --upstream="…"     (a scoped, triage or brief issue)\n` +
      `  ${script} --order=<n>                                  (an open work order of this branch)\n` +
      `A records change (docs/, planning/, TECH_DEBT.md, DIVERGENCE_LEDGER.md, HANDOFF.md) needs no work order.`,
  };
}

/** True the first time this session and tree reach the warning (a marker file). */
function firstWarning(input, reason) {
  const dir =
    process.env.QARIAH_WORK_ORDER_WARN_DIR ||
    join(tmpdir(), 'qariah-work-order');
  const key = createHash('sha1')
    .update(
      `${input.session_id || ''}\0${reason.split('\n')[0].split(', so')[0]}`,
    )
    .digest('hex')
    .slice(0, 16);
  const f = join(dir, key);
  if (existsSync(f)) return false;
  try {
    mkdirSync(dir, {recursive: true});
    writeFileSync(f, '');
  } catch {
    /* warn each time when the marker cannot be written */
  }
  return true;
}

async function main() {
  let input;
  try {
    input = JSON.parse(readFileSync(0, 'utf8'));
  } catch {
    process.exit(0);
  }
  try {
    const d = await decide(input);
    if (!d.allow) {
      const mode = process.env.QARIAH_WORK_ORDER_MODE || MODE;
      if (mode === 'deny') {
        process.stderr.write(d.reason + '\n');
        process.exit(2);
      }
      if (firstWarning(input, d.reason)) {
        const text = d.reason
          .replace(', so this edit of', ': the edit of')
          .replace(
            ' is denied.',
            ' goes through, but Gate 1 asks for a work order.',
          );
        process.stdout.write(
          JSON.stringify({
            systemMessage: text,
            hookSpecificOutput: {
              hookEventName: 'PreToolUse',
              additionalContext: text,
            },
          }),
        );
      }
    }
  } catch {
    /* fail open */
  }
  process.exit(0);
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) main();
