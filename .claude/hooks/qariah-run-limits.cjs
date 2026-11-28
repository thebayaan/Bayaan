#!/usr/bin/env node
// qariah-run-limits — the logic of the PreToolUse hook .claude/hooks/qariah-run-limits.sh.
// The .sh file is the entry point. It exits early for interactive sessions, then runs this.
//
// WHAT IT DOES
//   It puts hard limits on a SCHEDULED run (planning/claude-cloud-migration-plan.md §9).
//   It does nothing in a session that did not run scripts/run-start.sh.
//
// THE HANDSHAKE (one state file for each session, so the 1pm loop and the 3pm sprint can
// overlap in the same project directory)
//   1. The run calls `bash scripts/run-start.sh <task>` (task = triage | drafts | autoSprint | worker | auditor | promoter | steward | upstreamSteward | retro | digest | dream).
//      This hook sees that Bash call BEFORE it runs. It reads runLimits.<task> and writes
//      <root>/.claude/.run-state/<session_id>.json = {task, startedAt, calls, limits, ...}.
//      If it cannot read the limits, it denies run-start.sh (fail closed), so the run stops.
//   2. For each later tool call in that session, the hook adds one to the count and checks:
//        - the tool-call cap and the wall clock (deny all but run-end.sh at a cap),
//        - the repeat stop (the same tool + the same input N times in a row),
//        - a long command (runLimits.boundedCommands) that scripts/bounded.sh does not wrap.
//        - a command that removes a worktree this run did not make (`git worktree remove`,
//          and an `rm -r` whose target is a worktree, the main checkout or a path in one).
//   3. The run calls `bash scripts/run-end.sh <task> <status> [build]`. The hook sees that
//      call first. It writes the final counts to <session_id>.last.json and deletes
//      <session_id>.json. run-end.sh cannot know the session_id, so it reads the newest
//      <*.last.json> for its task and posts the run-health line.
//   <root> is the MAIN checkout (the parent of the git common dir). A run that works in
//   a worktree and a hook that starts in the project directory then find the same files.
//
// FAIL OPEN OR FAIL CLOSED
//   - No state file for this session (an interactive session): allow. Also allow on an
//     input that does not parse, because the hook cannot then know the session.
//   - A state file exists but cannot be read: DENY every call except run-end.sh. An
//     unattended run with unknown limits is the failure that this hook exists to stop
//     (a 7-hour hang on 2026-09-22). run-end.sh stays allowed, so the run can always end.
//
// SUBAGENTS
//   The cap counts main-thread calls only (hook input with no agent_id); the calibration
//   in the plan counts main-thread calls. Subagent calls are recorded as subCalls. The
//   wall clock, the repeat stop and the bounded-command rule apply to every call.
//
// CLI (for scripts/run-start.sh and the tests):
//   node qariah-run-limits.cjs --limits <task>   print {source, limits} as JSON, exit 1 if absent
//   node qariah-run-limits.cjs --state-dir       print the state directory
//
// Test overrides (the hook's own environment only; a Bash command cannot set them):
//   QARIAH_POLICY_FILE      read runLimits from this file instead of origin/qariah-main
//   QARIAH_RUN_STATE_DIR    keep the state files here instead of <root>/.claude/.run-state
'use strict';
/* global Atomics, SharedArrayBuffer */

const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const {execFileSync} = require('child_process');

const TASKS = ['triage', 'drafts', 'autoSprint', 'worker', 'auditor', 'promoter', 'steward', 'upstreamSteward', 'retro', 'digest', 'dream'];
const POLICY_REL = 'docs/operations/auto-sprint-policy.json';
const ARCHIVE_SCRIPTS =
  /^(ios-archive\.sh|android-archive\.sh|android-upload-play\.sh)$/;
const BUILD_CLASS =
  /^(xcodebuild|gradlew|maestro|pod install|expo export)(\s|$)/;
// Words that run the rest of the line as a command. The bounded-command check looks past them.
const WRAPPERS = new Set([
  'npx',
  'bash',
  'sh',
  'zsh',
  'time',
  'env',
  'exec',
  'nice',
  'caffeinate',
  'command',
  'with-device-lock.sh',
  'qariah-run',
]);

function git(dir, args) {
  return execFileSync('git', ['-C', dir, ...args], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'ignore'],
    timeout: 5000,
  }).trim();
}

// The main checkout: the parent of the git common dir. Same answer from every worktree.
function mainRoot(startDir) {
  try {
    const common = git(startDir, [
      'rev-parse',
      '--path-format=absolute',
      '--git-common-dir',
    ]);
    return path.dirname(common);
  } catch {
    return null;
  }
}

function stateDir(root) {
  return (
    process.env.QARIAH_RUN_STATE_DIR ||
    (root && path.join(root, '.claude', '.run-state'))
  );
}

// Read runLimits from trunk, not from whatever branch a checkout sits on. The main
// checkout is sometimes parked on a release branch that has no runLimits block.
// Order: QARIAH_POLICY_FILE (tests) → origin/qariah-main → the main checkout's file.
// The first source with a valid block for the task wins. None → null (the caller fails closed).
function parseLimits(text, task) {
  let rl;
  try {
    rl = JSON.parse(text).runLimits;
  } catch {
    return null;
  }
  const t = rl && rl[task];
  if (
    !t ||
    !(t.maxToolCalls > 0) ||
    !(t.maxWallMinutes > 0) ||
    !rl.commandMinutes ||
    !rl.boundedCommands
  ) {
    return null;
  }
  return {
    maxToolCalls: t.maxToolCalls,
    maxWallMinutes: t.maxWallMinutes,
    commandMinutes: rl.commandMinutes,
    boundedCommands: rl.boundedCommands,
    sameCallInARow: (rl.repeatStop && rl.repeatStop.sameCallInARow) || 3,
    diskFloorGB: rl.diskFloorGB || null,
    staleMarkerHours: rl.staleMarkerHours || 8,
  };
}

function loadLimits(root, task) {
  const sources = [];
  if (process.env.QARIAH_POLICY_FILE) {
    sources.push([
      process.env.QARIAH_POLICY_FILE,
      () => fs.readFileSync(process.env.QARIAH_POLICY_FILE, 'utf8'),
    ]);
  } else if (root) {
    sources.push([
      `origin/qariah-main:${POLICY_REL}`,
      () => git(root, ['show', `origin/qariah-main:${POLICY_REL}`]),
    ]);
    sources.push([
      path.join(root, POLICY_REL),
      () => fs.readFileSync(path.join(root, POLICY_REL), 'utf8'),
    ]);
  }
  for (const [source, read] of sources) {
    let text;
    try {
      text = read();
    } catch {
      continue;
    }
    const limits = parseLimits(text, task);
    if (limits) return {source, limits};
  }
  return {source: sources.map(x => x[0]).join(' or ') || null, limits: null};
}

// ---- command text analysis ------------------------------------------------------------

// Remove the heredoc bodies, so the text of a `cat <<EOF` body cannot look like a command.
function dropHeredocs(cmd) {
  let out = '';
  const lines = cmd.replace(/\\\n/g, ' ').split('\n'); // join `\`-continued lines first
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    out += line + '\n';
    const m = line.match(/<<-?\s*(['"]?)([A-Za-z_][A-Za-z_0-9]*)\1/);
    if (m) {
      const end = m[2];
      i++;
      while (i < lines.length && lines[i].trim() !== end) i++;
    }
  }
  return out;
}

// Remove heredoc bodies and quoted strings, so the text of a commit message or a
// `cat <<EOF` body cannot look like a command.
function stripData(cmd) {
  return dropHeredocs(cmd)
    .replace(/'[^']*'/g, 'Q')
    .replace(/"(?:\\[\s\S]|[^"\\])*"/g, 'Q')
    .replace(/<<-?\s*Q/g, '<<Q');
}

function segments(cmd) {
  return stripData(cmd)
    .split(/&&|\|\||;|\||\n/)
    .map(s => s.trim())
    .filter(Boolean);
}

// The words of each segment of a command (split at ; & && || | ( ) ` and a new line), with
// the quotes read as the shell reads them. The tree rules use it, so that a quoted path is read,
// not hidden. Each word is {text, expand, glob, globAt, tilde}:
//   text    the word without its quotes;
//   expand  the shell can change the word: a $ (a variable, $(...)), a backtick, a brace or a
//           backslash. The rules do not read such a word;
//   glob    an unquoted * ? or [ is in the word, the first one at the index globAt of text;
//   tilde   an unquoted ~ starts the word.
// The file of a redirection (`> log`, `2>/dev/null`) and a comment are not words. A heredoc
// body is not a command (dropHeredocs).
function shellWords(cmd) {
  const src = dropHeredocs(cmd);
  const segs = [];
  let words = [];
  let w = null;
  let skip = false; // the next word is the file of a redirection
  const word = () =>
    (w = w || {text: '', expand: false, glob: false, globAt: -1, tilde: false});
  const endWord = () => {
    if (w && skip) skip = false;
    else if (w) words.push(w);
    w = null;
  };
  const endSeg = () => {
    endWord();
    skip = false;
    if (words.length) segs.push(words);
    words = [];
  };
  for (let i = 0; i < src.length; i++) {
    const c = src[i];
    if (c === "'") {
      const j = src.indexOf("'", i + 1);
      const end = j < 0 ? src.length : j;
      word().text += src.slice(i + 1, end);
      i = end;
    } else if (c === '"') {
      word();
      let j = i + 1;
      for (; j < src.length && src[j] !== '"'; j++) {
        if (src[j] === '\\' || src[j] === '$' || src[j] === '`')
          w.expand = true;
        if (src[j] === '\\' && j + 1 < src.length) j++;
        w.text += src[j];
      }
      i = j;
    } else if (c === '\\') {
      word().expand = true;
      if (i + 1 < src.length) w.text += src[++i];
    } else if ('\n;|()`'.includes(c)) {
      // A subshell, a group and a command substitution start a new command.
      if (c === '`') word().expand = true;
      endSeg();
    } else if (c === '&' && src[i + 1] !== '>') {
      endSeg();
      if (src[i + 1] === '&') i++;
    } else if (c === '<' || c === '>' || c === '&') {
      // [n]> [n]>> [n]>&m &> < <<< : drop a number before it; the next word is its file,
      // except after >&m or >&- (a copy of a file descriptor).
      if (w && /^\d+$/.test(w.text) && !w.expand) w = null;
      else endWord();
      while ('<>&|'.includes(src[i + 1] || '.')) i++;
      if (src[i] === '&' && /[\d-]/.test(src[i + 1] || '')) {
        while (/[\d-]/.test(src[i + 1] || '')) i++;
      } else skip = true;
    } else if (c === ' ' || c === '\t') {
      endWord();
    } else if (c === '#' && !w) {
      while (i + 1 < src.length && src[i + 1] !== '\n') i++;
    } else {
      const fresh = !w;
      word();
      if ('$`{}'.includes(c)) w.expand = true;
      if ('*?['.includes(c) && !w.glob) {
        w.glob = true;
        w.globAt = w.text.length;
      }
      if (c === '~' && fresh) w.tilde = true;
      w.text += c;
    }
  }
  endSeg();
  return segs;
}

// The script that a segment runs, when the segment runs one of ours directly:
// `[VAR=x] [bash|sh|zsh] <path>/run-start.sh <task>`. A segment that only reads the
// file (`cat scripts/run-start.sh`) does not count.
function scriptCall(cmd, name) {
  for (const seg of segments(cmd)) {
    const toks = seg.split(/\s+/);
    let i = 0;
    while (i < toks.length && /^[A-Za-z_][A-Za-z_0-9]*=/.test(toks[i])) i++;
    if (/^(bash|sh|zsh)$/.test(toks[i] || '')) i++;
    if (path.basename(toks[i] || '') === name) return {args: toks.slice(i + 1)};
  }
  return null;
}

// A scheduled run removes only a tree that it made itself. On 2026-11-02 the Auditor
// stopped at the disk floor, followed the SAFE lines of qariah-disk-report.sh, and removed
// the worktrees of two open sessions. Its task text forbade that, so the limit is here too.
// A `git worktree remove` target that this check cannot read (a variable, xargs) is denied.
const OWN_TREE =
  /(?:^|\/)(?:qariah-v2-(?:audit|auto|promote)-[\w.-]+|\.claude\/worktrees\/(?:agent-[\w.-]+|hygiene-audit))(?:\/|$)/;
// OWN_TREE at the end of a path: the path IS such a tree (not a folder in one).
const OWN_TREE_AT_END = new RegExp(`(?:${OWN_TREE.source})$`);

// The release train (Graph v2, Gate 3) builds in ../qariah-v2-train-<date>, a second train of
// the day in ../qariah-v2-train-<date>-2, and a red train bisects in ../qariah-v2-bisect-<date>.
// The name is the same as TRAIN_TREE_NAME in scripts/lib/train.mjs (the `stale` step of
// scripts/train-tree.mjs and scripts/prune-held-trees.mjs); test-guards.sh compares the two.
// A tree of this name is the run's own tree only when it is a direct child of the parent
// folder of the main checkout (#1211: the hook blocked the teardown of the train of
// 2026-11-27, and the tree kept about 3 GB). The same name under .claude/worktrees/, under
// qariah-wt/ or in any other folder is not the train's tree.
const TRAIN_TREE = /^qariah-v2-(?:train|bisect)-\d{4}-\d{2}-\d{2}(?:-\d+)?$/;

// A scoped worker (Graph v2, Gate 3) builds one bundle in ../qariah-v2-worker-<bundle>
// (`workers.worktree` of docs/operations/auto-sprint-policy.json) and removes it at its
// teardown. The name is the same as WORKER_TREE_NAME in scripts/lib/train.mjs
// (scripts/prune-held-trees.mjs); test-guards.sh compares the two. The rule of TRAIN_TREE
// applies: only a direct child of the parent folder of the main checkout. Until 2026-11-27
// the name was not on this list, so the hook blocked each worker teardown, and each worker
// run left its tree.
const WORKER_TREE = /^qariah-v2-worker-[a-z0-9]+(?:-[a-z0-9]+)*$/;
const SIBLING_TREES = [TRAIN_TREE, WORKER_TREE];

// The regenerable build output of a worktree: REGENERABLE in scripts/disk-purge.mjs, the
// folders that disk-purge.mjs deletes in a worktree that is not the main checkout.
// test-guards.sh checks that the two lists agree.
const REGENERABLE = [
  'node_modules',
  'ios/Pods',
  'android/app/build',
  'android/build',
  'ios/build',
];

// The real path of `p`: the real path of the deepest folder that exists, then the rest.
function realish(p) {
  const rest = [];
  let cur = p;
  for (;;) {
    try {
      return path.join(fs.realpathSync(cur), ...rest);
    } catch {
      const up = path.dirname(cur);
      if (up === cur) return p;
      rest.unshift(path.basename(cur));
      cur = up;
    }
  }
}

// `~` and `~/x` → the home folder. A `~user` form is not read (null).
function expandHome(t) {
  if (t === '~') return os.homedir();
  if (t.startsWith('~/')) return path.join(os.homedir(), t.slice(2));
  return t.startsWith('~') ? null : t;
}

// The real path of `p` from the folder `base`, one name at a time, as the kernel reads it:
// a symlink is followed before the `..` after it. (path.resolve drops a link and its `..`
// as text, so `link/..` would read as the folder of the link, not the parent of its target.)
function physical(base, p) {
  let cur = path.isAbsolute(p) ? '/' : realish(base);
  for (const name of p.split('/')) {
    if (!name || name === '.') continue;
    if (name === '..') {
      cur = path.dirname(cur);
      continue;
    }
    cur = path.join(cur, name);
    try {
      cur = fs.realpathSync(cur);
    } catch {
      /* not there: no link to follow */
    }
  }
  return cur;
}

// Is `token` a train, bisect or worker tree beside the main checkout, or a path in one?
// ctx.base = the folder that a relative path starts from (null: not known); ctx.root = the
// main checkout. A variable, a glob, `~user`, or a `..` after a folder name is refused.
function isSiblingTree(token, ctx) {
  if (!ctx || !ctx.root) return false;
  const raw = token.replace(/^['"]|['"]$/g, '');
  if (/[$*?`\\[\]{}()]/.test(raw)) return false;
  const t = expandHome(raw);
  if (t === null) return false;
  if (/(?:^|\/)\.\.(?:\/|$)/.test(t.replace(/^(?:\.\.\/)+/, ''))) return false;
  if (!path.isAbsolute(t) && !ctx.base) return false;
  const abs = physical(ctx.base || '/', t);
  const parent = realish(path.dirname(ctx.root));
  const rel = path.relative(parent, abs);
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) return false;
  const name = rel.split(path.sep)[0];
  return SIBLING_TREES.some(re => re.test(name));
}

function isOwnTree(token, ctx) {
  const t = token.replace(/^['"]|['"]$/g, '').replace(/^(?:\.\.\/)+/, '');
  if (!/\$|\*|(?:^|\/)\.\.(?:\/|$)/.test(t) && OWN_TREE.test(t)) return true;
  return isSiblingTree(token, ctx);
}

// A word that the tree rules can read as a path: no expansion and no glob.
const readable = w => !w.expand && !w.glob;

// The folder that a relative path of the segment `words` starts from: `dir`, then each
// `git -C <dir>` of the segment. null when a `-C` value cannot be read.
function gitBase(words, dir) {
  const texts = words.map(w => w.text);
  let base = dir;
  const g = texts.indexOf('git');
  const end = texts.indexOf('worktree');
  for (let i = g + 1; g >= 0 && i < end && base; i++) {
    if (texts[i] !== '-C') continue;
    const w = words[i + 1];
    const v = w && readable(w) ? (w.tilde ? expandHome(w.text) : w.text) : null;
    base = v ? path.resolve(base, v) : null;
    i++;
  }
  return base;
}

// The registered worktrees of the repository (`git worktree list --porcelain` of the main
// checkout), as real paths, the main checkout first. null when git cannot list them.
function worktreeList(root) {
  try {
    const list = git(root, ['worktree', 'list', '--porcelain'])
      .split('\n')
      .filter(l => l.startsWith('worktree '))
      .map(l => realish(l.slice('worktree '.length)));
    return [realish(root), ...list.filter(p => p !== realish(root))];
  } catch {
    return null;
  }
}

const isIn = (p, dir) =>
  p !== dir && p.startsWith(dir === '/' ? '/' : `${dir}/`);

// Why an `rm -r` of the real path `abs` (or of the folders in `abs` that a glob names) would
// remove a tree of another session, or null. → {why, tree}: `tree` = the registered worktree
// that holds `abs` (null: none). These pass: a path in an own tree (OWN_TREE; a train, bisect
// or worker tree beside the main checkout), and a REGENERABLE folder of a worktree that is
// not the main checkout (disk-purge.mjs never deletes the output of the main checkout).
function treeRefusal(abs, ctx) {
  const held = ctx.trees.find(t => isIn(t, abs));
  if (held) return {why: `it holds the worktree ${held}`, tree: null};
  const tree = ctx.trees
    .filter(t => t === abs || isIn(abs, t))
    .sort((a, b) => b.length - a.length)[0];
  if (!tree) return {why: null, tree: null};
  const own =
    OWN_TREE_AT_END.test(tree) ||
    (path.dirname(tree) === ctx.parent &&
      SIBLING_TREES.some(re => re.test(path.basename(tree))));
  if (own) return {why: null, tree};
  const rel = path.relative(tree, abs);
  if (
    tree !== ctx.trees[0] &&
    REGENERABLE.some(r => rel === r || rel.startsWith(`${r}/`))
  )
    return {why: null, tree};
  return {
    why:
      tree === ctx.trees[0]
        ? 'it is the main checkout or a path in it'
        : `it is the worktree ${tree} or a path in it`,
    tree,
  };
}

// Why the `rm` of the words `args` (the words after `rm`) is refused, or null. Only a
// recursive rm counts: -r, -R or --recursive, in any flag order (-rf, -fr, -Rf, -r -f).
// ctx = {root, trees, parent, namesWorktrees, base, fromList}.
function rmRefusal(args, ctx) {
  let flags = true;
  let recursive = false;
  const targets = [];
  for (const w of args) {
    if (flags && w.text === '--') flags = false;
    else if (flags && /^-./.test(w.text)) {
      if (
        /^-[a-zA-Z]*[rR]/.test(w.text) ||
        w.text === '--recursive' ||
        w.expand
      )
        recursive = true;
    } else targets.push(w);
  }
  if (!recursive) return null;
  if (!targets.length)
    return ctx.fromList
      ? 'xargs or find gives the targets, so this check cannot read them'
      : null;
  for (const w of targets) {
    if (w.expand)
      return `${w.text}: a variable, a command substitution, a brace or a backslash`;
    let t = w.text;
    let at = w.globAt;
    if (w.tilde) {
      const e = expandHome(t);
      if (e === null) return `${w.text}: a ~user path`;
      if (at >= 0) at += e.length - t.length;
      t = e;
    }
    if (!path.isAbsolute(t) && !ctx.base)
      return `${w.text}: a relative path after a cd that this check cannot follow`;
    let abs;
    if (w.glob) {
      // The glob names folders in the folder before it. A `..` after it, or a glob on a
      // dot name (bash 3.2 matches `.*` to `..`), can leave that folder: refused.
      const cut = t.lastIndexOf('/', at) + 1;
      const rest = t.slice(cut);
      if (
        /(?:^|\/)\.\.(?:\/|$)/.test(rest) ||
        /(?:^|\/)\.[^/]*[*?[]/.test(rest)
      )
        return `${w.text}: a glob that can leave its folder`;
      abs = physical(ctx.base || '/', t.slice(0, cut) || '.');
    } else abs = physical(ctx.base || '/', t);
    if (!ctx.trees) return 'git cannot list the worktrees of the repository';
    const r = treeRefusal(abs, ctx);
    if (r.why) return `${w.text}: ${r.why}`;
    // In no registered tree: the rule of 2026-11-02 stays. When the command names
    // `worktrees`, each target must be an own tree, named in full.
    if (
      !r.tree &&
      ctx.namesWorktrees &&
      !(readable(w) && isOwnTree(w.text, ctx))
    )
      return `${w.text}: the command names worktrees, and this is not an own tree`;
  }
  return null;
}

// Returns {segment, why} for the part of the command that removes another tree, or null.
// ctx = {cwd, root}: the session's folder and the main checkout.
//   - `git worktree remove`: each target must be an own tree (isOwnTree), named in full.
//   - `rm -r` (-r, -R, --recursive, any flag order): it reads each target as a real path
//     (a symlink is followed). It refuses a registered worktree of the repository, the main
//     checkout, a path in one of them, or a folder that holds one (#1217, 2026-11-27: the
//     rule read only a command that named "worktrees", so `rm -rf ~/claude/qariah-wt/<tree>`
//     passed). treeRefusal says what passes. A target that it cannot read (a variable, a
//     command substitution, a brace, a backslash, xargs) is refused; a glob is read as the
//     folder before it.
// Each plain `cd <dir>` segment moves the folder that a relative path starts from. A `cd`
// that this check cannot follow (`cd -`, a variable, pushd or popd, a subshell or a group)
// makes it unknown, and a relative path is then refused.
function removesAnotherTree(cmd, ctx = {}) {
  const namesWorktrees = /worktrees/.test(cmd);
  const plain = stripData(cmd);
  const lost =
    /\b(?:pushd|popd)\b/.test(plain) ||
    (/[({]/.test(plain) && /(?:^|[\s;&|({])cd(?:\s|$)/.test(plain));
  let dir = lost ? null : ctx.cwd || null;
  let trees; // read once, at the first rm
  for (const words of shellWords(cmd)) {
    const texts = words.map(w => w.text);
    const seg = () => texts.join(' ');
    if (texts[0] === 'cd') {
      const w =
        words.length === 1
          ? {text: '~', tilde: true}
          : words.length === 2
          ? words[1]
          : null;
      const d =
        w && w.text !== '-' && readable(w)
          ? w.tilde
            ? expandHome(w.text)
            : w.text
          : null;
      dir = lost
        ? null
        : d && dir
        ? path.resolve(dir, d)
        : d && path.isAbsolute(d)
        ? d
        : null;
      continue;
    }
    // A command in a string: `bash -c '<command>'`, `sh -lc ...`, `eval ...`.
    const sh = texts.findIndex(
      (t, i) =>
        /^(?:ba|z)?sh$/.test(path.basename(t)) &&
        /^-[a-z]*c[a-z]*$/.test(texts[i + 1] || ''),
    );
    const inner =
      sh >= 0 && words[sh + 2]
        ? words[sh + 2].text
        : texts[0] === 'eval'
        ? texts.slice(1).join(' ')
        : null;
    if (inner) {
      const r = removesAnotherTree(inner, {...ctx, cwd: dir});
      if (r) return r;
    }
    const remove = texts.indexOf('remove');
    if (
      remove > 0 &&
      texts[remove - 1] === 'worktree' &&
      texts.includes('git')
    ) {
      const own = {root: ctx.root, base: gitBase(words, dir)};
      const targets = words
        .slice(remove + 1)
        .filter(w => !w.text.startsWith('-'));
      if (
        !targets.length ||
        !targets.every(w => readable(w) && isOwnTree(w.text, own))
      )
        return {segment: seg(), why: 'not an own tree, named in full'};
    }
    const rm = rmIndex(texts);
    if (rm < 0) continue;
    if (trees === undefined) trees = ctx.root ? worktreeList(ctx.root) : null;
    const why = rmRefusal(words.slice(rm + 1), {
      root: ctx.root,
      trees,
      parent: ctx.root ? realish(path.dirname(ctx.root)) : null,
      namesWorktrees,
      base: dir,
      fromList: texts.slice(0, rm).some(t => t === 'xargs' || t === 'find'),
    });
    if (why) return {segment: seg(), why};
  }
  return null;
}

// The words that can stand before a command: `do rm` (a loop), `if rm`, `sudo rm`,
// `xargs -0 rm`, `find … -exec rm`.
const RM_BEFORE = new Set([
  'do',
  'then',
  'else',
  'elif',
  'if',
  'while',
  'until',
  '!',
  '{',
  'sudo',
  'doas',
  'command',
  'builtin',
  'exec',
  'env',
  'nice',
  'nohup',
  'time',
  'caffeinate',
  'xargs',
  '-exec',
  '-execdir',
  '-ok',
  '-okdir',
]);

// The index of the word `rm` (`rm`, `/bin/rm`, `\rm`) where it is the command of the
// segment, or -1. Before it there can be only VAR=x words, or one of RM_BEFORE with its
// flags and numbers. So `git rm -r` (git removes only tracked files, and a commit keeps
// them) and `grep rm -r .` do not count.
function rmIndex(texts) {
  for (let i = 0; i < texts.length; i++) {
    if (path.basename(texts[i]) !== 'rm') continue;
    let j = i - 1;
    while (
      j >= 0 &&
      ((/^-/.test(texts[j]) && !RM_BEFORE.has(texts[j])) ||
        /^\d+$/.test(texts[j]) ||
        /^[A-Za-z_][A-Za-z_0-9]*=/.test(texts[j]))
    )
      j--;
    if (j < 0 || RM_BEFORE.has(path.basename(texts[j]))) return i;
  }
  return -1;
}

// For each segment: find the command word past env assignments and wrapper words.
// Returns {needs: [segment...], minutes} for segments that must be bounded.
function unboundedLongCommands(cmd, limits) {
  const re = new RegExp(`^(?:${limits.boundedCommands})(?:\\s|$)`);
  const needs = [];
  let build = false;
  for (const seg of segments(cmd)) {
    const toks = seg.split(/\s+/);
    let i = 0;
    for (;;) {
      if (i >= toks.length) break;
      const tok = toks[i];
      if (/^[A-Za-z_][A-Za-z_0-9]*=/.test(tok)) {
        i++;
        continue;
      }
      const base = path.basename(tok);
      if (base === 'bounded.sh' || ARCHIVE_SCRIPTS.test(base)) {
        i = -1; // wrapped, or an archive script that the publish guard polices
        break;
      }
      if (WRAPPERS.has(base)) {
        i++;
        while (i < toks.length && /^-/.test(toks[i])) {
          if (toks[i] === '-C' || toks[i] === '-c') i++; // `qariah-run -C <dir>`
          i++;
        }
        continue;
      }
      break;
    }
    if (i < 0 || i >= toks.length) continue;
    const rest = [path.basename(toks[i]), ...toks.slice(i + 1)].join(' ');
    if (re.test(rest)) {
      needs.push(seg);
      if (BUILD_CLASS.test(rest)) build = true;
    }
  }
  const minutes = build
    ? limits.commandMinutes.build
    : limits.commandMinutes.default;
  return {needs, minutes};
}

// ---- state file I/O with a lock (parallel tool calls fire parallel hooks) --------------

function sleepMs(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

function withLock(file, fn) {
  const lock = file + '.lock';
  const deadline = Date.now() + 3000;
  for (;;) {
    try {
      fs.mkdirSync(lock);
      break;
    } catch {
      try {
        if (Date.now() - fs.statSync(lock).mtimeMs > 10000) fs.rmdirSync(lock);
      } catch {
        /* gone already */
      }
      if (Date.now() > deadline) break; // continue without the lock rather than hang a tool call
      sleepMs(20);
    }
  }
  try {
    return fn();
  } finally {
    try {
      fs.rmdirSync(lock);
    } catch {
      /* not ours */
    }
  }
}

function writeJson(file, obj) {
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 1));
  fs.renameSync(tmp, file);
}

// ---- RUN OVER ----------------------------------------------------------------------------
// After run-end.sh, the session of a scheduled run is over: it writes the report and ends.
// Follow-up work in that session is forbidden (CLAUDE.md "Always-on rules"): on
// 2026-11-03 the Auditor session stayed open 24 h and merged a pull request itself. The
// <sid>.last.json file that run-end.sh leaves marks the session for 24 h. In it, a write
// tool or a Bash command that changes the repository or GitHub is denied; a read, the
// report, and a queue filing (scripts/owner-queue.mjs) stay allowed, so the run can still
// say what it found. A short answer to the owner needs no write.
const RUN_OVER_HOURS = 24;
const FOLLOW_UP_TOOLS = new Set(['Edit', 'Write', 'MultiEdit', 'NotebookEdit']);
const FOLLOW_UP_CMD =
  /(^|[;&|]\s*)(git\s+(push|merge|commit|rebase|cherry-pick|checkout\s+-b|switch\s+-c|worktree\s+add)|gh\s+pr\s+(merge|create|ready|edit|close)|gh\s+api\b[^;&|]*(-X|--method)[= ]\s*(POST|PATCH|PUT|DELETE)|npm\s+(install|ci)\b|node\s+\S*(stamp-fixed-in|prod-close|catalog-r2-mutate|asc-phased-release)\.mjs\b[^;&|]*--apply)/;
const QUEUE_CMD = /^\s*node\s+\S*owner-queue\.mjs\s+(ask|answer)\b/;

function runOver(lastFile, tool, cmd) {
  let last;
  try {
    last = JSON.parse(fs.readFileSync(lastFile, 'utf8'));
  } catch {
    return null;
  }
  if (!last || !(Date.now() - last.endedAt < RUN_OVER_HOURS * 3600000)) return null;
  const hit =
    FOLLOW_UP_TOOLS.has(tool) ||
    (cmd && !QUEUE_CMD.test(cmd) && FOLLOW_UP_CMD.test(cmd));
  if (!hit) return null;
  return `RUN OVER: this scheduled run (${last.task}) ended with run-end.sh. No follow-up work in this session (CLAUDE.md "Always-on rules"). File it: node scripts/owner-queue.mjs ask --kind=info --title=... --body-file=... --run=${last.task}. A new session does the work.`;
}

// ---- decisions ---------------------------------------------------------------------------

function deny(reason) {
  process.stderr.write(`BLOCKED by qariah-run-limits: ${reason}\n`);
  process.exit(2);
}

function allow() {
  process.exit(0);
}

function hookMain(raw) {
  let input;
  try {
    input = JSON.parse(raw);
  } catch {
    allow(); // cannot know the session; see FAIL OPEN OR FAIL CLOSED above
  }
  const sid = String(input.session_id || '');
  if (!/^[A-Za-z0-9._-]{1,128}$/.test(sid)) allow();
  const cwd = input.cwd || process.env.CLAUDE_PROJECT_DIR || process.cwd();
  const root = mainRoot(process.env.CLAUDE_PROJECT_DIR || cwd) || mainRoot(cwd);
  const dir = stateDir(root);
  if (!dir) allow();
  const file = path.join(dir, `${sid}.json`);
  const tool = String(input.tool_name || '');
  const ti = input.tool_input || {};
  const cmd = tool === 'Bash' ? String(ti.command || '') : '';
  const startCall = cmd ? scriptCall(cmd, 'run-start.sh') : null;
  const isEnd = Boolean(cmd && scriptCall(cmd, 'run-end.sh'));

  if (startCall && !fs.existsSync(file)) {
    const task = startCall.args[0] || '';
    if (!TASKS.includes(task)) {
      deny(`run-start.sh needs a task: ${TASKS.join(' | ')}. Got "${task}".`);
    }
    const {source, limits} = loadLimits(root, task);
    if (!limits) {
      deny(
        `RUN LIMIT: cannot read runLimits.${task} from ${source || 'the policy'}. The run cannot start without limits. Stop and report this.`,
      );
    }
    fs.mkdirSync(dir, {recursive: true});
    writeJson(file, {
      task,
      sessionId: sid,
      startedAt: Date.now(),
      calls: 0,
      subCalls: 0,
      limitsSource: source,
      limits,
      last: {},
    });
    allow();
  }

  if (!fs.existsSync(file)) {
    const over = runOver(path.join(dir, `${sid}.last.json`), tool, cmd);
    if (over) deny(over);
    allow();
  }

  const d = withLock(file, () =>
    decideLocked(input, file, dir, sid, tool, ti, cmd, isEnd, {cwd, root}),
  );
  if (d.deny) deny(d.deny);
  allow();
}

function decideLocked(input, file, dir, sid, tool, ti, cmd, isEnd, where) {
  let st;
  try {
    st = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (!st || !st.limits || !st.task) throw new Error('bad state');
  } catch {
    if (isEnd) {
      try {
        fs.unlinkSync(file);
      } catch {
        /* gone */
      }
      return {};
    }
    return {
      deny: `RUN STATE unreadable (${file}). The limits of this run are unknown. Run scripts/run-end.sh <task> FAILED, then write the report.`,
    };
  }
  const L = st.limits;
  const minutes = Math.floor((Date.now() - st.startedAt) / 60000);

  if (isEnd) {
    writeJson(path.join(dir, `${sid}.last.json`), {
      task: st.task,
      sessionId: sid,
      startedAt: st.startedAt,
      endedAt: Date.now(),
      toolCalls: st.calls,
      subagentCalls: st.subCalls,
      minutes,
    });
    fs.unlinkSync(file);
    return {};
  }

  const agent = input.agent_id ? String(input.agent_id) : 'main';
  if (agent === 'main') st.calls++;
  else st.subCalls++;
  const key = crypto
    .createHash('sha1')
    .update(tool + '\0' + JSON.stringify(ti))
    .digest('hex');
  const hist = (st.last[agent] || []).concat(key).slice(-L.sameCallInARow);
  st.last[agent] = hist;
  writeJson(file, st);

  // A published build with no end line would look in progress for days. Let the Promoter
  // write that line at a cap. Then run-end.sh ends the run.
  if (cmd && /^\s*node\s+\S*owner-reply\.mjs\s+promotion\s+end\b[^;&|]*$/.test(cmd))
    return {};
  const stop = which => ({
    deny: `RUN LIMIT: ${which} reached. Run scripts/run-end.sh ${st.task} STOPPED-LIMIT, then write the report.`,
  });
  if (st.calls > L.maxToolCalls)
    return stop(`the tool-call cap (${L.maxToolCalls})`);
  if (minutes >= L.maxWallMinutes)
    return stop(`the wall clock (${L.maxWallMinutes} min)`);

  if (hist.length >= L.sameCallInARow && hist.every(h => h === hist[0])) {
    return {
      deny: `REPEAT STOP: the same call ran ${L.sameCallInARow} times in a row. Change the approach or end the run.`,
    };
  }

  if (cmd) {
    const other = removesAnotherTree(cmd, where);
    if (other) {
      return {
        deny: `WORKTREE: a scheduled run removes only its own tree (qariah-v2-audit-*, qariah-v2-auto-*, qariah-v2-promote-*, .claude/worktrees/agent-*; qariah-v2-train-<date>[-n], qariah-v2-bisect-<date>[-n] and qariah-v2-worker-<bundle> only beside the main checkout), named in full: no variable, glob or command substitution. rm -r of another worktree or of the main checkout is refused; the build output (node_modules, ios/Pods, android/app/build, android/build, ios/build) of a worktree that is not the main checkout is allowed. Refused: "${other.segment.slice(0, 120)}" (${other.why.slice(0, 160)}). If the disk is the problem, end the run and report it.`,
      };
    }
  }

  if (cmd) {
    const {needs, minutes: m} = unboundedLongCommands(cmd, L);
    if (needs.length) {
      // One segment: show the real command. Several: show the segment (quotes shown as Q).
      const one = segments(cmd).length === 1 ? cmd.trim() : needs[0];
      const eg = one.length > 160 ? one.slice(0, 160) + ' ...' : one;
      return {
        deny: `a long command in a scheduled run needs a wall clock. Wrap it: bash scripts/bounded.sh ${m} -- ${eg}   (run it from the repository root, or give the path to scripts/bounded.sh; wrap each long command in the line).`,
      };
    }
  }
  return {};
}

// ---- entry ---------------------------------------------------------------------------

const argv = process.argv.slice(2);
if (argv[0] === '--limits') {
  const root = mainRoot(process.cwd());
  const r = loadLimits(root, argv[1]);
  process.stdout.write(JSON.stringify(r) + '\n');
  process.exit(r.limits ? 0 : 1);
} else if (argv[0] === '--state-dir') {
  const d = stateDir(mainRoot(process.cwd()));
  if (!d) process.exit(1);
  process.stdout.write(d + '\n');
} else if (argv[0] === '--check-command') {
  // Test helper: print the segments that need scripts/bounded.sh.
  const L = {
    boundedCommands: argv[2],
    commandMinutes: {default: 15, build: 45},
  };
  process.stdout.write(
    JSON.stringify(unboundedLongCommands(argv[1], L)) + '\n',
  );
} else {
  let raw = '';
  try {
    raw = fs.readFileSync(0, 'utf8');
  } catch {
    allow();
  }
  hookMain(raw);
}
