#!/usr/bin/env node
// @ai
//
// scripts/disk-janitor.mjs — the Disk Janitor of Graph v2: it keeps free space on the Mac.
// ---------------------------------------------------------------------------
// WHY (2026-11-26): the auto-sprint stopped at its 28 GB disk floor on 11-13, 11-14, 11-16,
// 11-17 and probably 11-25. On 11-26 the disk had 19 GB free. `disk-purge.mjs --dry-run`
// freed only 0.2 GB, because it keeps each tree where "a process runs in the tree", and
// most of those processes were idle desktop sessions (`claude`, `disclaimer`, `zsh`,
// `sleep`), not builds. The contract is docs/operations/graph-v2.md, "Disk Janitor"; the
// notes are docs/operations/graph-v2/disk.md.
//
// It does three things, in this order:
//   1a. THE WORKTREE REAPER. It removes a worktree with `git worktree remove` (never
//       --force) when all of these are true: the PRs of its branch are MERGED or CLOSED
//       (`gh pr list --head <branch> --state all`), git shows no tracked change, each file
//       that git does not track is regenerable output, session state or a copy of a local
//       file of the main checkout, every commit is on origin (or HEAD is the head of one of
//       the PRs, which GitHub keeps as refs/pull/<n>/head), the tree is not locked, no
//       process has its cwd or an open file in it, no other worktree is inside it, no file,
//       commit or desktop-app session changed or used it in janitor.reapQuietHours, and it
//       is not the main checkout, the task tree or the tree that runs this script. A live
//       `claude` process keeps the tree: its session can resume. The quiet rule keeps the
//       tree of a session whose process has its cwd in another folder (an agent of a
//       session that started in ~/claude has no process in its tree). Before the removal it
//       saves the store builds and the native debug symbols (as disk-purge.mjs does), and
//       it removes each symlink at a regenerable path, so git never follows one.
//   1b. THE BUILD-OUTPUT PURGE. In each worktree but the main checkout, the task tree and
//       this tree, it deletes BUILD_OUTPUT (android/app/build, android/app/.cxx,
//       android/build, ios/build, modules/*/android/{build,.cxx}) when no BUILD process has
//       its cwd or an open file in the tree. An idle process (`claude`, a shell, `sleep`)
//       or another process does not keep the tree. Any process with its cwd or an open file
//       in the folder itself keeps the folder, and so does a change in the last
//       janitor.quietMinutes. It saves the store builds and the native debug symbols first.
//       It also deletes the DerivedData of the app workspace (Qariah.xcworkspace,
//       Bayaan.xcworkspace) of such a tree, or of a tree that is gone, when no xcodebuild
//       runs. It looks for DerivedData in Xcode's folder and in the user temp folder
//       (`getconf DARWIN_USER_TEMP_DIR`), where a -derivedDataPath build can put it.
//   1c. THE REPORT. It never deletes a simulator device, a runtime, the simulator caches,
//       a cache of a tool or a system folder. It lists each candidate with its size and
//       the command, and files at most one owner-queue `decision` item in
//       janitor.askEveryDays, only when free space is still below janitor.lowWaterGB after
//       1a and 1b (`node scripts/owner-queue.mjs ask --kind=decision ...`).
//
// THE FREE-SPACE NUMBER (the same as scripts/disk-floor.sh, run-start.sh and run-end.sh):
// the Available column of `df -k "$HOME"`, in GiB, rounded down. $HOME is on the data
// volume (/System/Volumes/Data). On APFS this is the free space of the container (diskutil
// "Container Free Space"), because the volumes of a container share its free space. It
// does not count purgeable space (Finder adds it) and diskutil prints decimal GB, so
// Finder and diskutil show a bigger number. scripts/__tests__/disk-janitor.test.mjs
// checks that each shell reader uses the same command.
//
// THE LOCK: a folder (mkdir is atomic) in the state folder. A second run exits 0 while the
// first one runs. A lock of a process that is gone, or older than LOCK_STALE_HOURS, is
// taken over.
//
//   node scripts/disk-janitor.mjs --dry-run         list each action, each keep and why
//   node scripts/disk-janitor.mjs                   do 1a and 1b, report 1c, ask (weekly)
//   node scripts/disk-janitor.mjs --if-below[=<GB>] act only when free space is below
//                                                   <GB> (no value: janitor.lowWaterGB)
//   --json      print one JSON object on stdout (the lines go to stderr)
//   --no-ask    do not file the owner-queue item
// The LaunchAgent org.qariah.disk-janitor (scripts/install-disk-janitor.sh) runs it from
// the task tree ($QARIAH_TASKS_TREE), never from the main checkout. It uses node built-ins
// only: the task tree has no node_modules.
// Exit 0 always (a path that it cannot judge is kept); exit 2 on a usage error.
import {execFileSync, spawnSync} from 'node:child_process';
import {
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  unlinkSync,
  writeFileSync,
} from 'node:fs';
import {homedir, tmpdir} from 'node:os';
import {basename, dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {
  REGENERABLE,
  apply,
  buildNumberOfOutput,
  copyInReleases,
  defaultPaths,
  duBytes,
  filesToSave,
  gb,
  newestMtime,
  readSessions,
  realOr,
  recentChange,
  savedBuildPath,
  sessionActivity,
} from './disk-purge.mjs';

export const POLICY_REL = 'docs/operations/auto-sprint-policy.json';
export const JANITOR_DEFAULTS = Object.freeze({
  lowWaterGB: 40,
  intervalMinutes: 30,
  quietMinutes: 60,
  reapQuietHours: 24,
  trainReapHours: 20,
  askEveryDays: 7,
  askMinGB: 1,
  reportMinGB: 0.5,
  runtimeIdleDays: 30,
});
export const FREE_COMMAND = 'df -k "$HOME"';

// A release-train tree (Graph v2, Gate 3): the branch train/<YYYY-MM-DD>, with no pull request
// when the train adopted no change set. The reaper takes it when its HEAD has landed (it is
// on origin/qariah-main, or a tag train-green/* points at it), no commit is missing from
// origin, and nothing changed in it for janitor.trainReapHours (20 h: the next train starts
// about 24 h after the last one). The version stamps that an archive writes are its only
// allowed tracked changes (2026-11-27: the first train left a 12 GB tree, and the next train
// failed the build-ios floor, #1197).
export const TRAIN_BRANCH = /^train\/\d{4}-\d{2}-\d{2}(-\d+)?$/;
// A scoped worker's tree (Gate 3, `workers.branch` = worker/<bundle>-<YYYY-MM-DD>): the worker
// removes it at its teardown, and a run that stopped leaves it (#1217). The PR rules below
// reap it when its PR is merged or closed, as for any tree. A worker can build a release
// APK for its device cases, so its version stamps do not keep the tree either.
export const WORKER_BRANCH =
  /^worker\/[a-z0-9]+(?:-[a-z0-9]+)*-\d{4}-\d{2}-\d{2}$/;
export const TRAIN_STAMP_FILES = [
  'android/app/build.gradle',
  'ios/Qariah.xcodeproj/project.pbxproj',
  'ios/Qariah/Info.plist',
  // `pod install` in a train tree rewrites the SPEC CHECKSUMS line of a local pod
  // (ExpoModulesCore, 2026-11-27): the checksum differs in each tree. That line alone
  // kept two train trees (20.7 GB), and iOS did not ship (#1230, work order #1246).
  'ios/Podfile.lock',
];
// A SPEC CHECKSUMS line of Podfile.lock: two spaces, the pod name, a 40-hex checksum.
// A real dependency change also changes a `  - Pod (x.y.z)` line, so it still keeps the tree.
const POD_CHECKSUM_LINE = /^[-+] {2}[A-Za-z0-9_+.\/-]+: [0-9a-f]{40}$/;
const STAMP_LINE =
  /^[-+]\s*(versionCode\s+\d+|versionName\s+"[^"]*"|CURRENT_PROJECT_VERSION\s*=\s*[\d.]+;|MARKETING_VERSION\s*=\s*[\d.]+;|<string>[\d.]+<\/string>)\s*$/;

/** True when a `git diff -U0` text changes only version-stamp lines. */
export function onlyVersionStamps(diff) {
  const lines = String(diff || '')
    .split('\n')
    .filter(l => /^[-+]/.test(l) && !/^(---|\+\+\+) /.test(l));
  return (
    lines.length > 0 &&
    lines.every(l => STAMP_LINE.test(l) || POD_CHECKSUM_LINE.test(l))
  );
}
export const LOCK_STALE_HOURS = 6;
export const QUEUE_KEY = 'disk-janitor-owner-deletes';
const MINUTE = 6e4;
const DAY = 864e5;
const GIB = 1024 ** 3;

/** The build output that a build makes again by itself (1b). */
export const BUILD_OUTPUT = [
  'android/app/build',
  'android/app/.cxx',
  'android/build',
  'ios/build',
];
/** The build output of a local native module: modules/<name>/android/{build,.cxx}. */
export const MODULE_OUTPUT = /^modules\/[^/]+\/android\/(build|\.cxx)$/;
/** The paths that the reaper accepts in a tree: an install or a build makes them again. */
export const REAP_REGENERABLE = [
  ...REGENERABLE,
  'android/app/.cxx',
  'android/.gradle',
  'android/.kotlin',
  '.expo',
  // scripts/sync-widget-fonts.js copies these fonts (.gitignore).
  'modules/bayaan-widgets/android/src/main/assets/fonts',
];
/** Local files that a setup copies from the main checkout. The reaper accepts a copy. */
export const LOCAL_COPIES = [
  '.env.local',
  '.env.db',
  'android/local.properties',
  'android/sentry.properties',
  'ios/.xcode.env.local',
  'ios/ExportOptions.plist',
  'ios/ExportOptions.beta.plist',
  '.claude/settings.local.json',
];
/** The run state of the sessions in a tree. */
export const SESSION_STATE = ['.claude/.run-state'];

// --- the policy ----------------------------------------------------------------------

/**
 * The janitor block and the disk floors from the text of the policy file. A missing or a
 * bad value gets its default, and a line in `problems`.
 */
export function janitorPolicy(text) {
  const problems = [];
  let p = null;
  try {
    p = JSON.parse(text);
  } catch (e) {
    problems.push(
      `${POLICY_REL} does not parse (${String(e.message).slice(0, 80)})`,
    );
  }
  const block = (p && p.janitor) || {};
  if (p && !p.janitor) problems.push(`${POLICY_REL} has no janitor block`);
  const janitor = {};
  for (const [k, d] of Object.entries(JANITOR_DEFAULTS)) {
    const v = block[k];
    if (v === undefined) {
      janitor[k] = d;
      if (p && p.janitor)
        problems.push(`janitor.${k} is not set; it uses ${d}`);
    } else if (typeof v === 'number' && Number.isFinite(v) && v > 0) {
      janitor[k] = v;
    } else {
      janitor[k] = d;
      problems.push(`janitor.${k} is not a positive number; it uses ${d}`);
    }
  }
  const floors = (p && p.runLimits && p.runLimits.diskFloorGB) || {};
  return {janitor, floors, problems};
}

// --- the free-space number -----------------------------------------------------------

/** The Available column (KB) of `df -k` output; null when it cannot be read. */
export function parseDfAvailKb(out) {
  const lines = String(out || '')
    .trim()
    .split('\n');
  if (lines.length < 2) return null;
  const kb = Number(lines[1].trim().split(/\s+/)[3]);
  return Number.isFinite(kb) ? kb : null;
}

/**
 * Free space on the volume of `home`, the number of scripts/disk-floor.sh:
 * {kb, gb} with gb = int(kb / 1024 / 1024). null when df fails.
 */
export function freeSpace(home = homedir(), df = h => run('df', ['-k', h])) {
  let kb = null;
  try {
    kb = parseDfAvailKb(df(home));
  } catch {
    kb = null;
  }
  return kb === null ? null : {kb, gb: Math.floor(kb / 1024 / 1024)};
}

// --- the processes -------------------------------------------------------------------

/** These processes do not keep build output: an idle desktop session, a shell, a sleep. */
export const IDLE_COMMANDS = [
  'claude',
  'disclaimer',
  'zsh',
  '-zsh',
  'bash',
  '-bash',
  'sh',
  'dash',
  'fish',
  'sleep',
  'login',
  'tmux',
  'screen',
  'caffeinate',
];
/** A process with one of these names is a build process. */
export const BUILD_COMMANDS =
  /^(java|gradle|gradlew|kotlin|kotlinc|clang|clang\+\+|clang-\d+|cc|c\+\+|ld|ld64|lld|ld64\.lld|ninja|cmake|make|gmake|aapt|aapt2|d8|r8|zipalign|apksigner|bundletool|hermes|hermesc|xcodebuild|xcrun|swift|swiftc|swift-frontend|swift-build|ibtool|actool|codesign|pod|ruby|fastlane|altool)$/;
const NODE_LIKE = /^(node|npm|npx|bun|yarn|pnpm|deno)$/;
/** A node process with one of these words in its arguments is a build (Metro, Expo). */
const NODE_BUILD_ARGS = /(metro|expo|react-native|eas-cli|gradle|xcodebuild)/i;
const NODE_IDLE_ARGS = /(claude-code|@anthropic-ai\/claude)/i;

/** 'idle' | 'build' | 'other' for a process name (or path) and its arguments. */
export function classifyProcess(comm, args = '') {
  const name = basename(String(comm || '').trim());
  if (IDLE_COMMANDS.includes(name)) return 'idle';
  if (BUILD_COMMANDS.test(name)) return 'build';
  if (NODE_LIKE.test(name)) {
    if (NODE_IDLE_ARGS.test(args)) return 'idle';
    if (NODE_BUILD_ARGS.test(args)) return 'build';
  }
  return 'other';
}

/** `lsof -Fpcn` output → Map pid → {pid, comm, names: [absolute paths]}. */
export function parseLsof(out) {
  const procs = new Map();
  let cur = null;
  for (const line of String(out || '').split('\n')) {
    if (!line) continue;
    const t = line[0];
    const v = line.slice(1);
    if (t === 'p') {
      cur = {pid: Number(v), comm: '', names: []};
      procs.set(cur.pid, cur);
    } else if (!cur) continue;
    else if (t === 'c') cur.comm = v;
    else if (t === 'n' && v.startsWith('/')) cur.names.push(v);
  }
  return procs;
}

/** `ps -axo pid=,args=` → Map pid → args. */
export function parsePsArgs(out) {
  const m = new Map();
  for (const line of String(out || '').split('\n')) {
    const x = /^\s*(\d+)\s+(.*)$/.exec(line);
    if (x) m.set(Number(x[1]), x[2]);
  }
  return m;
}

/**
 * The process index. `in(path)` → the processes with their cwd or an open file in `path`:
 * [{pid, comm, cls}]. When the listing is not complete, each path holds one unknown
 * build process (fail closed).
 */
export function processIndex({
  listing = '',
  complete = true,
  args = new Map(),
  skipPids = [],
} = {}) {
  const procs = [...parseLsof(listing).values()].filter(
    p => !skipPids.includes(p.pid),
  );
  for (const p of procs) {
    p.args = args.get(p.pid) || '';
    p.cls = classifyProcess(p.comm, p.args);
  }
  return {
    complete,
    in(path) {
      if (!complete)
        return [
          {
            pid: 0,
            comm: 'unknown (the process list is not complete)',
            cls: 'build',
          },
        ];
      const forms = [path];
      try {
        const r = realpathSync(path);
        if (r !== path) forms.push(r);
      } catch {
        /* the path is gone */
      }
      return procs.filter(p =>
        p.names.some(n => forms.some(f => n === f || n.startsWith(`${f}/`))),
      );
    },
  };
}

/** "claude (pid 12), zsh ×2 (pid 13, 14)" */
export function describeProcs(list) {
  const by = new Map();
  for (const p of list) {
    const name = basename(p.comm || '?');
    if (!by.has(name)) by.set(name, []);
    by.get(name).push(p.pid);
  }
  return [...by]
    .map(([name, pids]) =>
      pids.length === 1
        ? `${name} (pid ${pids[0]})`
        : `${name} ×${pids.length} (pid ${pids.slice(0, 3).join(', ')}${
            pids.length > 3 ? ', …' : ''
          })`,
    )
    .join(', ');
}

// --- git -------------------------------------------------------------------------------

/** `git worktree list --porcelain` → [{path, head, branch, detached, locked, prunable}]. */
export function parseWorktreeEntries(porcelain) {
  const out = [];
  for (const block of String(porcelain || '').split(/\n\s*\n/)) {
    const lines = block.split('\n').filter(Boolean);
    const top = lines.find(l => l.startsWith('worktree '));
    if (!top) continue;
    const br = lines.find(l => l.startsWith('branch '));
    out.push({
      path: resolve(top.slice('worktree '.length)),
      head: (lines.find(l => l.startsWith('HEAD ')) || '').slice(5) || null,
      branch: br ? br.slice(7).replace(/^refs\/heads\//, '') : null,
      detached: lines.includes('detached'),
      locked: lines.some(l => l === 'locked' || l.startsWith('locked ')),
      prunable: lines.some(l => l === 'prunable' || l.startsWith('prunable ')),
    });
  }
  return out;
}

/**
 * `git status --porcelain=v1 -z --ignored=matching` → {changed, untracked, ignored} paths.
 * `matching` names each ignored path that an ignore pattern matches, so git does not fold
 * an ignored android/app/build/ into an untracked android/.
 */
export function parseStatusZ(out) {
  const res = {changed: [], untracked: [], ignored: []};
  const parts = String(out || '').split('\0');
  for (let i = 0; i < parts.length; i++) {
    const e = parts[i];
    if (!e || e.length < 4) continue;
    const xy = e.slice(0, 2);
    const path = e.slice(3);
    if (xy === '??') res.untracked.push(path);
    else if (xy === '!!') res.ignored.push(path);
    else {
      res.changed.push(path);
      if (/[RC]/.test(xy)) i++; // the next entry is the old path
    }
  }
  return res;
}

/**
 * Why the reaper may delete a file that git does not track, or null. `mainHas(rel)`: the
 * main checkout has a file at rel. `isEmpty(rel)`: the folder holds no file.
 */
export function leftoverKind(
  rel,
  {mainHas = () => false, isEmpty = () => false} = {},
) {
  const r = String(rel).replace(/\/+$/, '');
  if (basename(r) === '.DS_Store') return 'a Finder file';
  const under = list => list.some(p => r === p || r.startsWith(`${p}/`));
  if (under(REAP_REGENERABLE)) return 'regenerable output';
  if (/^modules\/[^/]+\/android\/(build|\.cxx|\.gradle)(\/|$)/.test(r))
    return 'regenerable output';
  if (under(SESSION_STATE)) return 'the session state of the tree';
  if (LOCAL_COPIES.includes(r) && mainHas(r))
    return 'a copy of a local file of the main checkout';
  if (r === '.claude/worktrees' && isEmpty(r)) return 'an empty folder';
  return null;
}

/** owner/name from a GitHub remote URL; null for another host. */
export function repoSlug(url) {
  const m = /github\.com[:/]([^/\s]+\/[^/\s]+?)(?:\.git)?\/?$/.exec(
    String(url || '').trim(),
  );
  return m ? m[1] : null;
}

// --- helpers -------------------------------------------------------------------------

const run = (cmd, args, opts = {}) =>
  execFileSync(cmd, args, {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    maxBuffer: 256 * 1024 * 1024,
    ...opts,
  });

const safeLstat = p => {
  try {
    return lstatSync(p);
  } catch {
    return null;
  }
};

const inside = (child, parent) =>
  child === parent || child.startsWith(`${parent}/`);
const minutesAgo = (now, ms) => Math.max(0, Math.round((now - ms) / MINUTE));
const hoursAgo = (now, ms) => Math.max(0, Math.round((now - ms) / 36e5));

/** Does the folder hold no file (to `depth` levels)? A symlink counts as a file. */
export function holdsNoFile(dir, depth = 6) {
  const st = safeLstat(dir);
  if (!st) return true;
  if (!st.isDirectory()) return false;
  if (depth <= 0) return false;
  let names = [];
  try {
    names = readdirSync(dir);
  } catch {
    return false;
  }
  return names.every(n => holdsNoFile(join(dir, n), depth - 1));
}

/** The moves that save the store builds and the symbols of <root>/<rel> (disk-purge.mjs). */
export function savesFor(root, rel, releasesDir) {
  const files = filesToSave(root, rel);
  if (!files.length) return [];
  const build = buildNumberOfOutput(root, rel);
  const saves = [];
  for (const file of files) {
    if (copyInReleases(file, releasesDir)) continue;
    saves.push({
      from: file,
      to: savedBuildPath(
        releasesDir,
        basename(root),
        relative(root, file),
        build,
      ),
    });
  }
  return saves;
}

/** A path for a command or a line: $HOME for the home folder (no user name). */
export function shellPath(p, home) {
  if (home && inside(p, home)) return `"$HOME${p.slice(home.length)}"`;
  return `"${p}"`;
}
export function tildePath(p, home) {
  return home && inside(p, home) ? `~${p.slice(home.length)}` : p;
}

/** The build-output folders that exist in a tree: BUILD_OUTPUT and the module outputs. */
export function outputFolders(root) {
  const rels = BUILD_OUTPUT.filter(rel => safeLstat(join(root, rel)));
  let mods = [];
  try {
    mods = readdirSync(join(root, 'modules'));
  } catch {
    /* no modules folder */
  }
  for (const m of mods.sort())
    for (const o of ['build', '.cxx']) {
      const rel = `modules/${m}/android/${o}`;
      if (MODULE_OUTPUT.test(rel) && safeLstat(join(root, rel))) rels.push(rel);
    }
  return rels;
}

// --- the plan ------------------------------------------------------------------------

/**
 * The plan: {reap: [...], purge: [...], keep: [...], notes: [...]}.
 *   reap item:  {path, branch, bytes, reason, outputs: [purge items], symlinks: [paths],
 *               untracked: [paths]}
 *   purge item: {path, root, bytes, reason, saves: [{from, to}]} (the shape of apply())
 *   keep item:  {path, rule: '1a'|'1b', reason}
 * `ctx`: {now, home, main, tasksTree, self, releasesDir, derivedDataRoots, worktrees,
 *   policy: {quietMinutes}, deps: {procs, git, prs, du, xcodebuildRuns, workspacePath}}.
 * Pure apart from reads of the file system and the calls in deps.
 */
export function plan(ctx) {
  const {now, deps} = ctx;
  const quietMs = ctx.policy.quietMinutes * MINUTE;
  const main = realOr(ctx.main);
  const tasksTree = realOr(ctx.tasksTree);
  const self = realOr(ctx.self);
  const trees = ctx.worktrees.map(w => ({...w, path: realOr(w.path)}));
  const out = {reap: [], purge: [], keep: [], notes: []};
  const keep = (path, rule, reason) => out.keep.push({path, rule, reason});
  const git = (root, args) => deps.git(root, args);
  const special = p =>
    p === main
      ? 'the main checkout: the janitor never changes it'
      : p === tasksTree
      ? 'the task tree of the scheduled tasks'
      : p === self
      ? 'the tree that runs this script'
      : null;

  // --- 1a: the worktree reaper (the deepest tree first) ------------------------------
  const removed = new Set();
  const byDepth = [...trees].sort(
    (a, b) => b.path.split('/').length - a.path.split('/').length,
  );
  for (const wt of byDepth) {
    const verdict = reapVerdict(wt, {...ctx, main, trees, removed, git});
    if (verdict.action === 'remove') {
      removed.add(wt.path);
      out.reap.push(verdict.item);
    } else if (verdict.reason) keep(wt.path, '1a', verdict.reason);
  }

  // --- 1b: the build output of each tree that stays ----------------------------------
  // The real targets of each symlink at an output path, in all trees.
  const linkTargets = new Map();
  for (const wt of trees) {
    for (const rel of [...BUILD_OUTPUT, ...REGENERABLE]) {
      const p = join(wt.path, rel);
      if (safeLstat(p)?.isSymbolicLink()) linkTargets.set(realOr(p), p);
    }
  }
  const linkedFrom = path => {
    const rp = realOr(path);
    for (const [t, from] of linkTargets)
      if (inside(t, rp) || inside(rp, t)) return from;
    return null;
  };
  const treeVerdict = new Map();
  const purgeTree = wt => {
    if (treeVerdict.has(wt.path)) return treeVerdict.get(wt.path);
    let v = special(wt.path);
    if (!v && wt.locked) v = 'the worktree is locked (git worktree lock)';
    if (!v && !existsSync(wt.path)) v = 'the folder is gone';
    if (!v) {
      const builds = deps.procs.in(wt.path).filter(p => p.cls === 'build');
      if (builds.length)
        v = `a build process has its cwd or an open file in it: ${describeProcs(
          builds,
        )}`;
    }
    treeVerdict.set(wt.path, v);
    return v;
  };
  const folderProblem = (root, rel) => {
    const path = join(root, rel);
    const st = safeLstat(path);
    if (!st) return 'it is gone';
    if (st.isSymbolicLink()) return 'it is a symlink';
    if (!st.isDirectory()) return 'it is not a folder';
    if (realOr(path) !== join(realOr(root), rel))
      return `a part of its path is a symlink (it is ${realOr(path)})`;
    const from = linkedFrom(path);
    if (from) return `the symlink ${from} points into it`;
    const procs = deps.procs.in(path);
    if (procs.length)
      return `a process has its cwd or an open file in it: ${describeProcs(
        procs,
      )}`;
    try {
      if (git(root, ['ls-files', '--', rel]).trim())
        return 'git tracks a file in it';
      const extra = git(root, [
        'status',
        '--porcelain',
        '--untracked-files=all',
        '--',
        rel,
      ]).trim();
      if (extra)
        return `git shows a file in it that is not ignored (${
          extra.split('\n')[0]
        })`;
    } catch (e) {
      return `git cannot read it (${String(e.message).slice(0, 80)})`;
    }
    const newest = newestMtime(path, {maxDepth: 3});
    if (now - newest < quietMs)
      return `it changed ${minutesAgo(now, newest)} min ago; the rule waits ${
        ctx.policy.quietMinutes
      } min`;
    return null;
  };
  for (const wt of [...trees].sort((a, b) => a.path.localeCompare(b.path))) {
    if (removed.has(wt.path)) continue;
    const rels = existsSync(wt.path) ? outputFolders(wt.path) : [];
    if (!rels.length) continue;
    const v = purgeTree(wt);
    if (v) {
      for (const rel of rels) keep(join(wt.path, rel), '1b', v);
      continue;
    }
    const idle = deps.procs.in(wt.path);
    const why = idle.length
      ? `no build process is in the tree (only ${describeProcs(idle)})`
      : 'no process is in the tree';
    for (const rel of rels) {
      const problem = folderProblem(wt.path, rel);
      if (problem) {
        keep(join(wt.path, rel), '1b', problem);
        continue;
      }
      out.purge.push({
        path: join(wt.path, rel),
        root: wt.path,
        action: 'delete',
        bytes: deps.du(join(wt.path, rel)),
        reason: `build output; ${why}`,
        saves: savesFor(wt.path, rel, ctx.releasesDir),
      });
    }
  }

  // --- 1b: DerivedData of the app workspace ------------------------------------------
  const xcode = deps.xcodebuildRuns();
  for (const dd of derivedDataFolders(
    ctx.derivedDataRoots,
    deps.workspacePath,
  )) {
    if (xcode) {
      keep(dd.path, '1b', 'an xcodebuild runs');
      continue;
    }
    const wp = realOr(dd.workspace);
    const owner = [...trees]
      .filter(t => inside(wp, t.path))
      .sort((a, b) => b.path.length - a.path.length)[0];
    let reason;
    if (owner && !removed.has(owner.path)) {
      const v = purgeTree(owner);
      if (v) {
        keep(dd.path, '1b', `DerivedData of ${owner.path}: ${v}`);
        continue;
      }
      reason = `DerivedData of ${owner.path}, where no build process runs`;
    } else if (owner) {
      reason = `DerivedData of ${owner.path}, which this run removes`;
    } else if (existsSync(dd.workspace)) {
      keep(dd.path, '1b', `its workspace ${dd.workspace} is not in a worktree`);
      continue;
    } else {
      reason = `DerivedData of ${dd.workspace}, which is gone`;
    }
    const procs = deps.procs.in(dd.path);
    if (procs.length) {
      keep(
        dd.path,
        '1b',
        `a process has its cwd or an open file in it: ${describeProcs(procs)}`,
      );
      continue;
    }
    const newest = newestMtime(dd.path, {maxDepth: 2});
    if (now - newest < quietMs) {
      keep(
        dd.path,
        '1b',
        `it changed ${minutesAgo(now, newest)} min ago; the rule waits ${
          ctx.policy.quietMinutes
        } min`,
      );
      continue;
    }
    out.purge.push({
      path: dd.path,
      root: owner ? owner.path : null,
      action: 'delete',
      bytes: deps.du(dd.path),
      reason,
      saves: [],
    });
  }
  return out;
}

/**
 * The reaper's verdict on one worktree: {action: 'remove', item} or {action: 'keep',
 * reason}. ctx: the plan ctx plus {main, trees, removed, git}.
 */
export function reapVerdict(wt, ctx) {
  const {deps, git, main} = ctx;
  const keepIt = reason => ({action: 'keep', reason});
  if (wt.path === main)
    return keepIt('the main checkout: the janitor never removes it');
  if (wt.path === realOr(ctx.tasksTree))
    return keepIt('the task tree of the scheduled tasks');
  if (wt.path === realOr(ctx.self))
    return keepIt('the tree that runs this script');
  if (!existsSync(wt.path))
    return keepIt(
      'the folder is gone (`git worktree prune` clears the record)',
    );
  if (wt.locked) return keepIt('the worktree is locked (git worktree lock)');
  const procs = deps.procs.in(wt.path);
  if (procs.length) {
    const live = procs.some(p => basename(p.comm) === 'claude');
    return keepIt(
      `a process has its cwd or an open file in it: ${describeProcs(procs)}${
        live ? '; a live claude session can resume' : ''
      }`,
    );
  }
  const nested = ctx.trees.find(
    t =>
      t.path !== wt.path && inside(t.path, wt.path) && !ctx.removed.has(t.path),
  );
  if (nested) return keepIt(`the worktree ${nested.path} is inside it`);
  if (!wt.branch)
    return keepIt('a detached HEAD: no branch, so no pull request');

  // A session can work in a tree while its process has its cwd in another folder (an
  // agent of a session that started in ~/claude). A recent change or a recent desktop-app
  // session keeps the tree.
  const isTrain = TRAIN_BRANCH.test(wt.branch);
  const quietH = isTrain
    ? ctx.policy.trainReapHours ?? JANITOR_DEFAULTS.trainReapHours
    : ctx.policy.reapQuietHours;
  const since = ctx.now - quietH * 36e5;
  let ch = recentChange(wt.path, since);
  if (!ch) {
    try {
      const gitdir = resolve(
        wt.path,
        git(wt.path, ['rev-parse', '--git-dir']).trim(),
      );
      for (const f of ['HEAD', join('logs', 'HEAD')]) {
        const s = safeLstat(join(gitdir, f));
        if (s && s.mtimeMs > since) ch = {path: join(gitdir, f), ms: s.mtimeMs};
      }
    } catch {
      /* no git folder: the file check above is the rule */
    }
  }
  if (ch)
    return keepIt(
      `a file changed ${hoursAgo(ctx.now, ch.ms)} h ago (${
        relative(wt.path, ch.path) || '.'
      }); the reaper waits ${quietH} h`,
    );
  const sessions = deps.sessions();
  if (sessions === null)
    return keepIt('the desktop-app session records cannot be read');
  const used = sessionActivity(wt.path, sessions);
  if (used > since)
    return keepIt(
      `a desktop-app session used it ${hoursAgo(
        ctx.now,
        used,
      )} h ago; the reaper waits ${quietH} h`,
    );

  let status;
  try {
    status = parseStatusZ(
      git(wt.path, [
        'status',
        '--porcelain=v1',
        '-z',
        '--ignored=matching',
        '--untracked-files=normal',
      ]),
    );
  } catch (e) {
    return keepIt(
      `git cannot read the tree (${String(e.message).slice(0, 80)})`,
    );
  }
  let changed = status.changed;
  if ((isTrain || WORKER_BRANCH.test(wt.branch)) && changed.length) {
    // The archive's version stamps do not keep a train or worker tree, when they are all
    // it changed.
    changed = changed.filter(rel => {
      if (!TRAIN_STAMP_FILES.includes(rel)) return true;
      try {
        return !onlyVersionStamps(git(wt.path, ['diff', '-U0', '--', rel]));
      } catch {
        return true;
      }
    });
  }
  if (changed.length)
    return keepIt(
      `git shows ${changed.length} tracked change(s) (${changed[0]})`,
    );
  const kinds = {
    mainHas: rel => existsSync(join(main, rel)),
    isEmpty: rel => holdsNoFile(join(wt.path, rel)),
  };
  for (const rel of [...status.untracked, ...status.ignored]) {
    if (!leftoverKind(rel, kinds))
      return keepIt(
        `a file that git does not track is not regenerable: ${rel.replace(
          /\/+$/,
          '',
        )}`,
      );
  }

  if (isTrain) {
    const landed = trainLanded(wt, git);
    if (landed.ok)
      return {
        action: 'remove',
        item: removeItem(
          wt,
          ctx,
          status,
          kinds,
          `a release-train tree; ${landed.why}; the tree is clean apart from the version stamps; no change for ${quietH} h; no process is in it`,
        ),
      };
    // Not landed: the PR rules below decide (a train PR, or "no pull request" keeps it).
  }

  let prs;
  try {
    prs = deps.prs(wt.branch);
  } catch (e) {
    return keepIt(
      `gh cannot read the pull requests (${String(e.message).slice(0, 80)})`,
    );
  }
  if (!prs.length)
    return keepIt(`no pull request has the head branch ${wt.branch}`);
  const open = prs.find(p => p.state === 'OPEN');
  if (open) return keepIt(`PR #${open.number} is open`);
  const pr = prs.find(p => p.state === 'MERGED') || prs[0];

  let head;
  let unpushed;
  try {
    head = git(wt.path, ['rev-parse', 'HEAD']).trim();
    unpushed = Number(
      git(wt.path, [
        'rev-list',
        '--count',
        'HEAD',
        '--not',
        '--remotes=origin',
      ]).trim(),
    );
  } catch (e) {
    return keepIt(
      `git cannot read the commits (${String(e.message).slice(0, 80)})`,
    );
  }
  let where;
  if (unpushed === 0) where = 'every commit is on origin';
  else {
    const same = prs.find(p => p.headRefOid && p.headRefOid === head);
    if (!same)
      return keepIt(
        `${unpushed} commit(s) are not on origin, and HEAD is not the head of a PR`,
      );
    where = `HEAD is the head of PR #${same.number} (origin keeps refs/pull/${same.number}/head)`;
  }

  return {
    action: 'remove',
    item: removeItem(
      wt,
      ctx,
      status,
      kinds,
      `PR #${pr.number} is ${pr.state}; the tree is clean; ${where}; no process is in it`,
    ),
  };
}

/** HEAD of a train tree has landed: on origin, and on origin/qariah-main or green-tagged. */
export function trainLanded(wt, git) {
  try {
    const unpushed = Number(
      git(wt.path, [
        'rev-list',
        '--count',
        'HEAD',
        '--not',
        '--remotes=origin',
      ]).trim(),
    );
    if (unpushed !== 0)
      return {ok: false, why: `${unpushed} commit(s) are not on origin`};
    const tags = git(wt.path, [
      'tag',
      '--points-at',
      'HEAD',
      '--list',
      'train-green/*',
    ])
      .split('\n')
      .filter(Boolean);
    if (tags.length) return {ok: true, why: `HEAD is tagged ${tags[0]}`};
    try {
      git(wt.path, [
        'merge-base',
        '--is-ancestor',
        'HEAD',
        'origin/qariah-main',
      ]);
      return {ok: true, why: 'HEAD is on origin/qariah-main'};
    } catch {
      return {
        ok: false,
        why: 'HEAD is not on origin/qariah-main and has no train-green tag',
      };
    }
  } catch (e) {
    return {
      ok: false,
      why: `git cannot read the commits (${String(e.message).slice(0, 80)})`,
    };
  }
}

/** The remove item of a reaped tree: its build output (saves first) and its symlinks. */
function removeItem(wt, ctx, status, kinds, reason) {
  const {deps} = ctx;
  const outputs = [];
  for (const rel of ['android/app/build', 'ios/build']) {
    const p = join(wt.path, rel);
    if (!safeLstat(p)?.isDirectory()) continue;
    outputs.push({
      path: p,
      root: wt.path,
      action: 'delete',
      bytes: 0,
      reason: 'the build output of a worktree that the reaper removes',
      saves: savesFor(wt.path, rel, ctx.releasesDir),
    });
  }
  const symlinks = REGENERABLE.map(rel => join(wt.path, rel)).filter(p =>
    safeLstat(p)?.isSymbolicLink(),
  );
  return {
    path: wt.path,
    branch: wt.branch,
    bytes: deps.du(wt.path),
    reason,
    outputs,
    symlinks,
    untracked: status.untracked.filter(
      rel => leftoverKind(rel, kinds) === 'regenerable output',
    ),
  };
}

/**
 * The DerivedData folders of the app workspaces in `roots`: [{path, workspace}]. A folder
 * counts when its info.plist names a WorkspacePath that ends in Qariah.xcworkspace or
 * Bayaan.xcworkspace (or .xcodeproj). `workspacePath(plist)` reads the value.
 */
export function derivedDataFolders(roots, workspacePath) {
  const out = [];
  for (const root of roots) {
    let names = [];
    try {
      names = readdirSync(root).sort();
    } catch {
      continue;
    }
    for (const name of names) {
      if (name.endsWith('.noindex')) continue;
      const path = join(root, name);
      const st = safeLstat(path);
      if (!st?.isDirectory()) continue;
      const plist = join(path, 'info.plist');
      if (!existsSync(plist)) continue;
      let wp = null;
      try {
        wp = String(workspacePath(plist) || '').trim();
      } catch {
        wp = null;
      }
      if (!wp || !/\/(Qariah|Bayaan)\.(xcworkspace|xcodeproj)$/.test(wp))
        continue;
      out.push({path, workspace: wp});
    }
  }
  return out;
}

// --- 1c: the report --------------------------------------------------------------------

/**
 * The candidates that the janitor never deletes: [{label, path, bytes, command, why}].
 * ctx: {now, home, userTemp, policy, deps: {simctl, du, swBuild, xcodebuildRuns}}.
 * A probe that fails adds a note and no candidate.
 */
export function reportCandidates(ctx) {
  const {home, deps, policy} = ctx;
  const items = [];
  const notes = [];
  const minBytes = policy.reportMinGB * GIB;
  const sh = p => shellPath(p, home);
  const add = c => {
    if (c.bytes >= minBytes) items.push(c);
  };
  const probe = (name, fn) => {
    try {
      fn();
    } catch (e) {
      notes.push(
        `the ${name} probe failed (${String(e.message).slice(0, 100)})`,
      );
    }
  };
  const simDir = join(home, 'Library', 'Developer', 'CoreSimulator');
  const dyldRoot = join(
    '/Library',
    'Developer',
    'CoreSimulator',
    'Caches',
    'dyld',
  );
  const assetsRoot = join(
    '/System',
    'Library',
    'AssetsV2',
    'com_apple_MobileAsset_iOSSimulatorRuntime',
  );

  probe('simulator runtime', () => {
    const runtimes = (
      deps.simctl(['list', 'runtimes', '-j']).runtimes || []
    ).filter(r => r.identifier);
    const devices = deps.simctl(['list', 'devices', '-j']).devices || {};
    const images = Object.values(deps.simctl(['runtime', 'list', '-j']) || {});
    const host = deps.swBuild();
    const assetOf = build => {
      let names = [];
      try {
        names = readdirSync(assetsRoot);
      } catch {
        return null;
      }
      for (const n of names) {
        if (!n.endsWith('.asset')) continue;
        try {
          if (
            readFileSync(join(assetsRoot, n, 'Info.plist'), 'utf8').includes(
              `<string>${build}</string>`,
            )
          )
            return join(assetsRoot, n);
        } catch {
          /* unreadable */
        }
      }
      return null;
    };
    for (const r of runtimes) {
      const used = (devices[r.identifier] || []).length;
      const img = images.find(i => i.runtimeIdentifier === r.identifier);
      const last = img && img.lastUsedAt ? Date.parse(img.lastUsedAt) : null;
      if (used) continue;
      if (last && ctx.now - last < policy.runtimeIdleDays * DAY) continue;
      const asset = img
        ? [img.path, img.parentImagePath]
            .filter(Boolean)
            .map(p => (/(.*\.asset)\//.exec(p) || [])[1])
            .find(Boolean) || null
        : assetOf(r.buildversion);
      const dyld = join(dyldRoot, host, `${r.identifier}.${r.buildversion}`);
      const assetBytes = asset ? deps.du(asset) : img ? img.sizeBytes || 0 : 0;
      const dyldBytes = existsSync(dyld) ? deps.du(dyld) : 0;
      add({
        label: `the ${r.name || r.identifier} simulator runtime`,
        path: asset || (img && img.path) || r.bundlePath,
        bytes: assetBytes + dyldBytes,
        command: img
          ? `xcrun simctl runtime delete ${img.identifier}`
          : `none on the command line: Xcode > Settings > Components > ${
              r.name || r.identifier
            } > Delete (not checked)`,
        why: `no simulator device uses it; last used ${
          last ? new Date(last).toISOString().slice(0, 10) : 'never'
        }; the size has its asset${dyldBytes ? ' and its dyld cache' : ''}`,
      });
    }
    // The dyld caches of a runtime that is not installed, or of another macOS build.
    let builds = [];
    try {
      builds = readdirSync(dyldRoot);
    } catch {
      builds = [];
    }
    const ids = new Set(runtimes.map(r => `${r.identifier}.${r.buildversion}`));
    for (const b of builds) {
      const dir = join(dyldRoot, b);
      if (!safeLstat(dir)?.isDirectory()) continue;
      if (b !== host) {
        add({
          label: `the simulator dyld caches of macOS build ${b}`,
          path: dir,
          bytes: deps.du(dir),
          command: `sudo rm -rf ${sh(dir)}`,
          why: `this Mac runs macOS build ${host}`,
        });
        continue;
      }
      for (const n of readdirSync(dir)) {
        if (n === 'inc' || ids.has(n)) continue;
        const p = join(dir, n);
        add({
          label: `the dyld cache of ${n}`,
          path: p,
          bytes: deps.du(p),
          command: `sudo rm -rf ${sh(p)}`,
          why: 'no installed runtime uses it',
        });
      }
    }
    // Devices: the unavailable ones, and each big shut-down device.
    const all = Object.entries(devices).flatMap(([rid, list]) =>
      list.map(d => ({...d, rid})),
    );
    const gone = all.filter(d => d.isAvailable === false);
    if (gone.length)
      add({
        label: `${gone.length} unavailable simulator device(s)`,
        path: join(simDir, 'Devices'),
        bytes: gone.reduce((s, d) => s + deps.du(d.dataPath || ''), 0),
        command: 'xcrun simctl delete unavailable',
        why: 'their runtime is not installed',
      });
    for (const d of all) {
      if (d.isAvailable === false || d.state !== 'Shutdown') continue;
      const dir = join(simDir, 'Devices', d.udid);
      if (!existsSync(dir)) continue;
      add({
        label: `the data of the simulator "${d.name}"`,
        path: dir,
        bytes: deps.du(dir),
        command: `xcrun simctl erase ${d.udid}`,
        why: 'it is shut down; erase keeps the device and deletes its apps and data',
      });
    }
  });

  probe('cache', () => {
    const fixed = [
      {
        label: "Xcode's shared module cache",
        path: join(
          home,
          'Library',
          'Developer',
          'Xcode',
          'DerivedData',
          'ModuleCache.noindex',
        ),
        why: 'the next Xcode build makes it again; delete it only when no xcodebuild runs',
      },
      {
        label: 'the Jest cache',
        path: join(ctx.userTemp, 'jest_dx'),
        command: 'rm -rf "$(getconf DARWIN_USER_TEMP_DIR)jest_dx"',
        why: 'the next test run makes it again (slower)',
      },
      {
        label: 'the Xcode archives',
        path: join(home, 'Library', 'Developer', 'Xcode', 'Archives'),
        command:
          'none on the command line: Xcode > Window > Organizer > Archives',
        why: 'App Store Connect and Sentry have the dSYMs (scripts/disk-purge.mjs); keep the archive of each build in users hands',
      },
      {
        label: 'the VM images of the Claude desktop app',
        path: join(
          home,
          'Library',
          'Application Support',
          'Claude',
          'vm_bundles',
        ),
        command: 'none: the Claude desktop app owns this folder',
        why: 'the owner decides in the app',
      },
    ];
    for (const f of fixed) {
      if (!existsSync(f.path)) continue;
      add({
        ...f,
        bytes: deps.du(f.path),
        command: f.command || `rm -rf ${sh(f.path)}`,
      });
    }
    // The OrbStack disk image is in a Group Container that du cannot read (macOS privacy
    // rules), but stat of the known path works: the allocated blocks are its real size.
    const orb = join(
      home,
      'Library',
      'Group Containers',
      'HUAQ24HBR6.dev.orbstack',
      'data',
      'data.img',
    );
    let st = null;
    try {
      st = statSync(orb);
    } catch {
      st = null;
    }
    if (st && st.blocks)
      add({
        label: 'the disk image of OrbStack (Docker and Linux machines)',
        path: orb,
        bytes: st.blocks * 512,
        command:
          'none on the command line: delete the data in the OrbStack app, or remove OrbStack (not checked)',
        why: `it changed last on ${new Date(st.mtimeMs)
          .toISOString()
          .slice(
            0,
            10,
          )}; the size is its allocated blocks, not its 8 TB sparse size`,
      });
    // Gradle: the caches of each Gradle version but the newest.
    const caches = join(home, '.gradle', 'caches');
    let vers = [];
    try {
      vers = readdirSync(caches).filter(n => /^\d+\.\d+(\.\d+)?$/.test(n));
    } catch {
      vers = [];
    }
    const num = v => v.split('.').map(Number);
    vers.sort((a, b) => {
      const x = num(a);
      const y = num(b);
      for (let i = 0; i < 3; i++)
        if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0);
      return 0;
    });
    for (const v of vers.slice(0, -1)) {
      const p = join(caches, v);
      add({
        label: `the Gradle ${v} cache`,
        path: p,
        bytes: deps.du(p),
        command: `rm -rf ${sh(p)}`,
        why: `the newest Gradle cache is ${
          vers[vers.length - 1]
        }; delete it only when no Gradle daemon runs`,
      });
    }
    // The transforms of the newest Gradle version (the item above holds the older ones).
    const transforms = vers
      .slice(-1)
      .map(v => join(caches, v, 'transforms'))
      .filter(p => safeLstat(p)?.isDirectory());
    if (transforms.length)
      add({
        label: 'the Gradle transforms',
        path: join(caches, '*', 'transforms'),
        bytes: transforms.reduce((s, p) => s + deps.du(p), 0),
        command: `rm -rf ${sh(caches)}/*/transforms`,
        why: 'the next build makes them again; disk-floor.sh deletes them below the build floor; delete them only when no Gradle daemon runs',
      });
  });
  items.sort((a, b) => b.bytes - a.bytes);
  return {items, notes};
}

/** Does the janitor file the owner-queue item now? {ask, why}. */
export function askDecision({items, free, policy, state, now, dryRun, noAsk}) {
  const total = items.reduce((s, c) => s + c.bytes, 0);
  if (dryRun) return {ask: false, why: 'a dry run files nothing'};
  if (noAsk) return {ask: false, why: '--no-ask'};
  if (!free) return {ask: false, why: 'df cannot read the free space'};
  if (free.gb >= policy.lowWaterGB)
    return {
      ask: false,
      why: `${free.gb} GB free is not below the ${policy.lowWaterGB} GB low-water mark`,
    };
  if (total < policy.askMinGB * GIB)
    return {ask: false, why: `the candidates hold only ${gb(total)} GB`};
  const last = state && Date.parse(state.askedAt);
  if (last && now - last < policy.askEveryDays * DAY)
    return {
      ask: false,
      why: `it asked on ${state.askedAt.slice(0, 10)}${
        state.issue ? ` (${state.issue})` : ''
      }; it asks at most once in ${policy.askEveryDays} d`,
    };
  return {ask: true, why: `${free.gb} GB free, below ${policy.lowWaterGB} GB`};
}

/** The body of the owner-queue decision item (Markdown; no user name in it). */
export function decisionBody({items, free, policy, floors, home, at}) {
  const total = items.reduce((s, c) => s + c.bytes, 0);
  const cell = s => String(s).replace(/\|/g, '\\|').replace(/\n/g, ' ');
  const L = [
    `The Disk Janitor cannot free enough space by itself. Free space is ${
      free ? `${free.gb} GB` : 'unknown'
    }. The low-water mark is ${policy.lowWaterGB} GB, and a build needs ${
      floors.build ?? '?'
    } GB (\`runLimits.diskFloorGB.build\`).`,
    '',
    'The janitor deleted only what its rules allow: merged worktrees and idle build output. Each item below is outside its rules, so it deletes none of them.',
    '',
    '| # | Item | Size | Command | Why |',
    '|---|---|---|---|---|',
  ];
  items.forEach((c, i) =>
    L.push(
      `| ${i + 1} | ${cell(c.label)} (\`${cell(
        tildePath(c.path, home),
      )}\`) | ${gb(c.bytes)} GB | \`${cell(c.command)}\` | ${cell(c.why)} |`,
    ),
  );
  L.push(
    '',
    `Together: ${gb(
      total,
    )} GB (\`du -x\` sizes; a delete can free less when APFS clones share blocks).`,
    '',
    'Reply with the item numbers to delete. An agent session runs the command of each item that you name. A command with `sudo` or with no command line is yours to do.',
    '',
    `Measured by \`node scripts/disk-janitor.mjs\` at ${at}. The janitor files this item at most once in ${policy.askEveryDays} days. Its log is \`~/Library/Logs/qariah-disk-janitor.log\`.`,
  );
  return L.join('\n');
}

// --- the lock ----------------------------------------------------------------------------

const pidAlive = pid => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return e?.code === 'EPERM';
  }
};

/**
 * Take the lock folder `dir`: {ok: true, release()} or {ok: false, holder}. A lock of a
 * process that is gone, or older than LOCK_STALE_HOURS, is taken over once.
 */
export function takeLock(
  dir,
  {pid = process.pid, alive = pidAlive, now = Date.now()} = {},
) {
  mkdirSync(dirname(dir), {recursive: true});
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      mkdirSync(dir);
      writeFileSync(join(dir, 'pid'), `${pid}\n`);
      return {
        ok: true,
        release: () => rmSync(dir, {recursive: true, force: true}),
      };
    } catch (e) {
      if (e?.code !== 'EEXIST') throw e;
      let holder = null;
      try {
        holder = Number(readFileSync(join(dir, 'pid'), 'utf8').trim()) || null;
      } catch {
        holder = null;
      }
      let age = 0;
      try {
        age = now - statSync(dir).mtimeMs;
      } catch {
        age = 0;
      }
      const stale =
        age > LOCK_STALE_HOURS * 36e5 || (holder !== null && !alive(holder));
      if (!stale || attempt === 1) return {ok: false, holder};
      rmSync(dir, {recursive: true, force: true});
    }
  }
  return {ok: false, holder: null};
}

// --- doing the plan ----------------------------------------------------------------------

/** Move the saves of an item; false when one fails (then nothing is deleted). */
function doSaves(saves, log) {
  for (const s of saves) {
    try {
      mkdirSync(dirname(s.to), {recursive: true});
      let to = s.to;
      for (let i = 2; existsSync(to); i++) to = `${s.to}.${i}`;
      renameSync(s.from, to);
      log(`disk-janitor:   saved ${s.from} to ${to}`);
    } catch (e) {
      log(
        `disk-janitor:   could not save ${s.from} (${String(e.message).slice(
          0,
          80,
        )})`,
      );
      return false;
    }
  }
  return true;
}

/** Remove one worktree of the plan. Returns true when git removed it. */
export function reapOne(item, {log, procs, worktrees, removeWorktree}) {
  log(
    `disk-janitor: removing the worktree ${item.path} (${gb(
      item.bytes,
    )} GB) — why: ${item.reason}`,
  );
  const now = procs().in(item.path);
  if (now.length) {
    log(
      `disk-janitor:   kept it: a process is in it now: ${describeProcs(now)}`,
    );
    return false;
  }
  const nested = worktrees().find(
    t => t.path !== item.path && inside(realOr(t.path), item.path),
  );
  if (nested) {
    log(`disk-janitor:   kept it: the worktree ${nested.path} is inside it`);
    return false;
  }
  for (const o of item.outputs) {
    if (!doSaves(o.saves, log)) {
      log(
        'disk-janitor:   kept it: a store build or a symbol file could not be saved',
      );
      return false;
    }
  }
  for (const p of item.symlinks) {
    try {
      unlinkSync(p);
      log(`disk-janitor:   removed the symlink ${p} (its target stays)`);
    } catch (e) {
      log(
        `disk-janitor:   kept it: could not remove the symlink ${p} (${
          e.code || e.message
        })`,
      );
      return false;
    }
  }
  for (const rel of item.untracked) {
    const p = join(item.path, rel.replace(/\/+$/, ''));
    if (safeLstat(p)?.isSymbolicLink()) unlinkSync(p);
    else rmSync(p, {recursive: true, force: true});
    log(
      `disk-janitor:   deleted the regenerable ${rel} (git does not track it)`,
    );
  }
  try {
    removeWorktree(item.path);
  } catch (e) {
    const msg = String(e.stderr || e.message || e)
      .trim()
      .split('\n')[0];
    log(
      `disk-janitor:   kept it: git worktree remove refused (${msg.slice(
        0,
        160,
      )})`,
    );
    return false;
  }
  log(`disk-janitor:   removed ${item.path}; the branch ${item.branch} stays`);
  return true;
}

/** Delete one build-output folder of the plan. Returns the du bytes it freed. */
export function purgeOne(item, {log, procs}) {
  log(
    `disk-janitor: deleting ${item.path} (${gb(item.bytes)} GB) — why: ${
      item.reason
    }`,
  );
  for (const s of item.saves)
    log(`disk-janitor:   first, saving ${s.from} to ${s.to}`);
  return apply([item], {
    busy: p => procs().in(p).length > 0,
    log: l => log(l.replace(/^disk-purge: /, 'disk-janitor:   ')),
  });
}

/**
 * One run: plan, act (unless dryRun), report, ask. Returns the result object.
 * opts: {dryRun, ifBelow, noAsk, now, at, paths, policy, floors, deps, log}.
 * deps: free(), worktrees(), procs() (a new process index), git, prs, du, xcodebuildRuns,
 *   workspacePath, simctl, swBuild, removeWorktree, readState, writeState, ask(body, title).
 */
export function janitorRun(opts) {
  const {paths, policy, deps, log} = opts;
  const now = opts.now ?? Date.now();
  const at = opts.at ?? new Date(now).toISOString();
  const result = {
    at,
    dryRun: Boolean(opts.dryRun),
    lowWaterGB: policy.lowWaterGB,
    free: {before: null, after: null},
    reap: [],
    purge: [],
    keep: [],
    report: [],
    notes: [],
    ask: null,
    freedBytes: 0,
  };
  const before = deps.free();
  result.free.before = before;
  log(
    `disk-janitor: ${at} — ${
      before ? `${before.gb} GB free` : 'free space unknown'
    } (\`${FREE_COMMAND}\`, Available, GiB); low-water mark ${
      policy.lowWaterGB
    } GB${
      opts.dryRun ? '; DRY RUN: it deletes nothing and files nothing' : ''
    }`,
  );
  if (opts.ifBelow != null && before && before.gb >= opts.ifBelow) {
    log(
      `disk-janitor: ${before.gb} GB free is not below ${opts.ifBelow} GB: nothing to do`,
    );
    result.skipped = true;
    return result;
  }
  const worktrees = deps.worktrees();
  const p = plan({
    now,
    home: paths.home,
    main: paths.main,
    tasksTree: paths.tasksTree,
    self: paths.self,
    releasesDir: paths.releasesDir,
    derivedDataRoots: paths.derivedDataRoots,
    worktrees,
    policy,
    deps: {...deps, procs: deps.procs()},
  });
  result.keep = p.keep;
  for (const k of p.keep)
    log(`disk-janitor: kept ${k.path} (rule ${k.rule}): ${k.reason}`);
  if (opts.dryRun) {
    for (const r of p.reap) {
      log(
        `disk-janitor: would remove the worktree ${r.path} (${gb(
          r.bytes,
        )} GB) — why: ${r.reason}`,
      );
      for (const o of r.outputs)
        for (const s of o.saves)
          log(`disk-janitor:   first, would save ${s.from} to ${s.to}`);
      for (const l of r.symlinks)
        log(
          `disk-janitor:   first, would remove the symlink ${l} (its target stays)`,
        );
    }
    for (const it of p.purge) {
      log(
        `disk-janitor: would delete ${it.path} (${gb(it.bytes)} GB) — why: ${
          it.reason
        }`,
      );
      for (const s of it.saves)
        log(`disk-janitor:   first, would save ${s.from} to ${s.to}`);
    }
    result.reap = p.reap;
    result.purge = p.purge;
  } else {
    for (const r of p.reap) {
      if (
        reapOne(r, {
          log,
          procs: deps.procs,
          worktrees: deps.worktrees,
          removeWorktree: deps.removeWorktree,
        })
      ) {
        result.reap.push(r);
        result.freedBytes += r.bytes;
      }
    }
    for (const it of p.purge) {
      const freed = purgeOne(it, {log, procs: deps.procs});
      if (freed > 0 || !existsSync(it.path)) {
        result.purge.push(it);
        result.freedBytes += freed;
      }
    }
  }
  const planned = [...p.reap, ...p.purge].reduce((s, x) => s + x.bytes, 0);
  log(
    `disk-janitor: rules 1a and 1b: ${p.reap.length} worktree(s) and ${
      p.purge.length
    } build-output folder(s), ${gb(
      opts.dryRun ? planned : result.freedBytes,
    )} GB (du)${opts.dryRun ? ' would be freed' : ' freed'}`,
  );

  const rep = reportCandidates({
    now,
    home: paths.home,
    userTemp: paths.userTemp,
    policy,
    deps,
  });
  result.report = rep.items;
  result.notes.push(...rep.notes);
  for (const n of rep.notes) log(`disk-janitor: note: ${n}`);
  for (const c of rep.items)
    log(
      `disk-janitor: report (rule 1c, never deleted): ${c.label}, ${tildePath(
        c.path,
        paths.home,
      )}: ${gb(c.bytes)} GB; command: ${c.command}; ${c.why}`,
    );

  const after = opts.dryRun ? before : deps.free();
  result.free.after = after;
  const state = deps.readState();
  const d = askDecision({
    items: rep.items,
    free: after,
    policy,
    state,
    now,
    dryRun: opts.dryRun,
    noAsk: opts.noAsk,
  });
  result.ask = {filed: false, why: d.why};
  const body = decisionBody({
    items: rep.items,
    free: after,
    policy,
    floors: opts.floors || {},
    home: paths.home,
    at,
  });
  const total = rep.items.reduce((s, c) => s + c.bytes, 0);
  const title = `Disk: ${
    rep.items.length
  } deletes for the owner to choose (${gb(total)} GB)`;
  if (d.ask) {
    const r = deps.ask({title, body});
    result.ask = {
      filed: r.ok,
      why: d.why,
      issue: r.issue || null,
      output: r.output,
    };
    if (r.ok) deps.writeState({askedAt: at, issue: r.issue || null});
    log(
      r.ok
        ? `disk-janitor: filed the owner-queue decision item ${
            r.issue || ''
          } (${d.why})`
        : `disk-janitor: could not file the owner-queue item: ${String(
            r.output,
          ).slice(0, 200)}`,
    );
  } else {
    log(`disk-janitor: no owner-queue item: ${d.why}`);
    if (opts.dryRun && rep.items.length) {
      log(
        `disk-janitor: the item that a real run below the low-water mark files: "${title}"`,
      );
      for (const l of body.split('\n')) log(`disk-janitor: | ${l}`);
    }
  }
  log(
    `disk-janitor: free before ${before ? before.gb : '?'} GB, after ${
      after ? after.gb : '?'
    } GB (\`${FREE_COMMAND}\`, Available, GiB)`,
  );
  return result;
}

// --- the real dependencies -------------------------------------------------------------

/** The user temp folder of macOS (not $TMPDIR, which a sandbox can change). */
export function userTempDir(env = process.env) {
  try {
    const d = run('getconf', ['DARWIN_USER_TEMP_DIR']).trim();
    if (d) return d.replace(/\/+$/, '');
  } catch {
    /* not macOS */
  }
  return (env.TMPDIR || tmpdir()).replace(/\/+$/, '');
}

/** The paths of a run, from the environment, $HOME and the tree of this script. */
export function janitorPaths(env = process.env, home = homedir()) {
  const base = defaultPaths(env, home);
  const self = resolve(dirname(fileURLToPath(import.meta.url)), '..');
  const common = run('git', [
    '-C',
    self,
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  ]).trim();
  const userTemp = userTempDir(env);
  return {
    ...base,
    self,
    main: dirname(common),
    userTemp,
    stateDir:
      env.QARIAH_JANITOR_STATE_DIR ||
      join(home, 'Library', 'Application Support', 'qariah-disk-janitor'),
    derivedDataRoots: [base.derivedData, userTemp],
  };
}

function realDeps(paths) {
  const listing = () => {
    try {
      return {
        listing: run('lsof', ['-n', '-P', '+c', '0', '-Fpcn']),
        complete: true,
      };
    } catch (e) {
      const out = typeof e?.stdout === 'string' ? e.stdout : '';
      if (e?.code === 'ENOBUFS' || e?.status !== 1 || !out)
        return {listing: '', complete: false};
      return {listing: out, complete: true};
    }
  };
  const psArgs = () => {
    try {
      return parsePsArgs(run('ps', ['-axo', 'pid=,args=']));
    } catch {
      return new Map();
    }
  };
  let slug;
  const gh = branch => {
    if (slug === undefined) {
      slug = repoSlug(
        run('git', ['-C', paths.main, 'remote', 'get-url', 'origin']),
      );
    }
    if (!slug) throw new Error('origin is not a GitHub repository');
    return JSON.parse(
      run(
        'gh',
        [
          'pr',
          'list',
          '-R',
          slug,
          '--head',
          branch,
          '--state',
          'all',
          '--limit',
          '50',
          '--json',
          'number,state,headRefOid,url',
        ],
        {timeout: 60e3},
      ),
    );
  };
  const statePath = join(paths.stateDir, 'owner-ask.json');
  return {
    free: () => freeSpace(paths.home),
    worktrees: () =>
      parseWorktreeEntries(
        run('git', ['-C', paths.main, 'worktree', 'list', '--porcelain']),
      ),
    procs: () => {
      const l = listing();
      return processIndex({...l, args: psArgs(), skipPids: [process.pid]});
    },
    git: (root, args) =>
      run('git', ['-C', root, '--no-optional-locks', ...args]),
    // No records folder (no desktop app) = no session; an unreadable folder = unknown.
    sessions: () =>
      existsSync(paths.sessionsDir) ? readSessions(paths.sessionsDir) : [],
    prs: gh,
    du: p => (p ? duBytes(p) : 0),
    xcodebuildRuns: () => {
      try {
        run('pgrep', ['-x', 'xcodebuild']);
        return true;
      } catch (e) {
        return e?.status !== 1;
      }
    },
    workspacePath: plist =>
      run('plutil', ['-extract', 'WorkspacePath', 'raw', '-o', '-', plist]),
    simctl: args =>
      JSON.parse(run('xcrun', ['simctl', ...args], {timeout: 60e3})),
    swBuild: () => run('sw_vers', ['-buildVersion']).trim(),
    removeWorktree: p =>
      run('git', ['-C', paths.main, 'worktree', 'remove', p]),
    readState: () => {
      try {
        return JSON.parse(readFileSync(statePath, 'utf8'));
      } catch {
        return null;
      }
    },
    writeState: s => {
      mkdirSync(paths.stateDir, {recursive: true});
      writeFileSync(statePath, `${JSON.stringify(s)}\n`);
    },
    ask: ({title, body}) => {
      const dir = mkdtempSync(join(tmpdir(), 'disk-janitor-'));
      const file = join(dir, 'body.md');
      writeFileSync(file, `${body}\n`);
      const r = spawnSync(
        process.execPath,
        [
          join(paths.self, 'scripts', 'owner-queue.mjs'),
          'ask',
          '--kind=decision',
          `--title=${title}`,
          `--body-file=${file}`,
          `--key=${QUEUE_KEY}`,
          '--priority=P2',
          '--reply=disk-janitor: yes <the item numbers>, or disk-janitor: no',
          '--do=Choose the disk items to delete',
        ],
        {cwd: paths.self, encoding: 'utf8', timeout: 120e3},
      );
      rmSync(dir, {recursive: true, force: true});
      const output = `${r.stdout || ''}${r.stderr || ''}`.trim();
      const issue = (/^#(\d+)$/m.exec(r.stdout || '') || [])[0] || null;
      return {ok: r.status === 0, issue, output};
    },
  };
}

function cli() {
  const args = process.argv.slice(2);
  const dryRun = args.includes('--dry-run');
  const json = args.includes('--json');
  const noAsk = args.includes('--no-ask');
  const below = args.find(
    a => a === '--if-below' || a.startsWith('--if-below='),
  );
  const unknown = args.filter(
    a => !['--dry-run', '--json', '--no-ask'].includes(a) && a !== below,
  );
  let ifBelowArg = null;
  if (below && below.includes('=')) {
    ifBelowArg = Number(below.split('=')[1]);
    if (!Number.isFinite(ifBelowArg) || ifBelowArg < 0) unknown.push(below);
  }
  if (unknown.length) {
    console.error(
      'usage: node scripts/disk-janitor.mjs [--dry-run] [--if-below[=<GB>]] [--json] [--no-ask]',
    );
    process.exit(2);
  }
  const lines = [];
  const log = l => {
    lines.push(l);
    if (json) process.stderr.write(`${l}\n`);
    else console.log(l);
  };
  let paths;
  try {
    paths = janitorPaths();
  } catch (e) {
    log(
      `disk-janitor: cannot find the repository (${String(e.message).slice(
        0,
        120,
      )}); did nothing`,
    );
    return;
  }
  let text = '';
  try {
    text = readFileSync(join(paths.self, POLICY_REL), 'utf8');
  } catch {
    text = '';
  }
  const {janitor, floors, problems} = janitorPolicy(text);
  for (const pr of problems) log(`disk-janitor: policy: ${pr}`);
  const lock = takeLock(join(paths.stateDir, 'run.lock'));
  if (!lock.ok) {
    log(
      `disk-janitor: another run holds the lock ${join(
        paths.stateDir,
        'run.lock',
      )} (pid ${lock.holder ?? '?'}); this run does nothing`,
    );
    return;
  }
  try {
    const result = janitorRun({
      dryRun,
      noAsk,
      ifBelow: below ? ifBelowArg ?? janitor.lowWaterGB : null,
      paths,
      policy: janitor,
      floors,
      deps: realDeps(paths),
      log,
    });
    if (json) console.log(JSON.stringify(result, null, 2));
  } finally {
    lock.release();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  cli();
