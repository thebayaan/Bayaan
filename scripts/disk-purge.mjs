#!/usr/bin/env node
// @ai
//
// scripts/disk-purge.mjs — delete the build output that an install or a build makes again.
// ---------------------------------------------------------------------------
// WHY (2026-11-15): the daily auto-sprint held at its 28 GB disk floor on 11-10, 11-11,
// 11-13 and 11-14 (PR #943: 21 GB free after the purge), so 0 of the 26 scoped backlog
// issues closed. disk-floor.sh purged only DerivedData/Qariah-* (about 2 GB). The space was
// regenerable output: node_modules (8-9.5 GB a tree), ios/Pods and android/app/build of
// idle worktrees, lab APKs, and agent installs in the scratch folders. A manual clean-up on
// 11-15 took the disk from 19 GB to 49 GB free.
//
// It deletes ONLY these paths, and only when each rule holds:
//   REGENERABLE (node_modules, ios/Pods, android/app/build, android/build, ios/build) of
//     - an auto-sprint tree `qariah-v2-auto-<date>` from an earlier day: HEAD equals its
//       upstream, `git status` shows no change outside the version files that the build
//       scripts patch, and no process runs in it;
//     - any other worktree of the repository: it is not locked, no process runs in it,
//       and no file and no desktop-app session changed in WORKTREE_IDLE_DAYS (when the
//       session records cannot be read, it keeps each of these trees);
//     - a checkout in a folder of the scratch directory (~/claude/.scratch/<task>/): no file
//       in <task>/ changed in SCRATCH_IDLE_HOURS, and no process runs in it. In a folder
//       that is not a git checkout, only node_modules (with a package.json beside it);
//   `*-lab.apk` in ~/qariah-releases older than LAB_APK_DAYS;
//   DerivedData/Bayaan-* and DerivedData/WebDriverAgent-* with no change in
//   DERIVED_DATA_DAYS, when no xcodebuild runs. It keeps the newest WebDriverAgent-*:
//   scripts/iphone-device-test.sh uses it.
// It never deletes the output of the main checkout, of the task tree ($QARIAH_TASKS_TREE)
// or of the tree that runs it; a folder whose real path is not <tree>/<folder> (a symlink
// in the path); a folder that a symlink of another tree points to; a tracked or a
// not-ignored file; a branch; a commit; a simulator; anything in ~/qariah-releases but an
// old lab APK. Before it deletes a build folder, it moves each file that a build cannot
// make again the same (an .aab, an .ipa, a release .apk, the R8 mapping, the native debug
// symbols) with no copy in ~/qariah-releases to ~/qariah-releases/saved-builds/<tree>/. A
// move on one volume uses no new space. Just before each delete it checks again that no
// process has a file open in the path.
//
//   node scripts/disk-purge.mjs --dry-run      list each path, its size and the reason
//   node scripts/disk-purge.mjs                delete (scripts/disk-floor.sh build runs it)
//   node scripts/disk-purge.mjs --own-build-output=<tree> [--dry-run]
//       scripts/run-end.sh autoSprint: delete android/app/build and ios/build of the run's
//       own tree, held or not. No age rule; the other rules apply.
//
// The size is the `du` size. An APFS clone shares its blocks with its source, so the space
// that a delete frees can be smaller. disk-floor.sh measures the real gain with df.
// Exit 0 always (a path that it cannot judge is kept); exit 2 on a usage error.
import {Buffer} from 'node:buffer';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {
  closeSync,
  existsSync,
  lstatSync,
  mkdirSync,
  openSync,
  readFileSync,
  readSync,
  readdirSync,
  realpathSync,
  renameSync,
  rmSync,
} from 'node:fs';
import {homedir} from 'node:os';
import {
  basename,
  dirname,
  isAbsolute,
  join,
  relative,
  resolve,
} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {laDate, unsafeStatusLines} from './prune-held-trees.mjs';

export const REGENERABLE = [
  'node_modules',
  'ios/Pods',
  'android/app/build',
  'android/build',
  'ios/build',
];
export const OWN_BUILD_OUTPUT = ['android/app/build', 'ios/build'];
export const WORKTREE_IDLE_DAYS = 3;
export const SCRATCH_IDLE_HOURS = 24;
export const LAB_APK_DAYS = 2;
export const DERIVED_DATA_DAYS = 2;
export const DERIVED_DATA_PREFIXES = ['Bayaan-', 'WebDriverAgent-'];
const WDA_PREFIX = 'WebDriverAgent-';
const HOUR = 36e5;
const DAY = 24 * HOUR;
/** In a regenerable folder, look only this deep for a recent change. */
const INSIDE_DEPTH = 2;
/** The file that must exist for an install or a build to make the folder again. */
const SOURCE_OF = {node_modules: 'package.json', 'ios/Pods': 'ios/Podfile'};

/** The paths that this script uses, from the environment and $HOME. */
export function defaultPaths(env = process.env, home = homedir()) {
  return {
    home,
    releasesDir: env.QARIAH_RELEASES_DIR || join(home, 'qariah-releases'),
    scratchDir: env.QARIAH_SCRATCH_DIR || join(home, 'claude', '.scratch'),
    tasksTree: env.QARIAH_TASKS_TREE || join(home, 'claude', '.qariah-tasks'),
    derivedData: join(home, 'Library', 'Developer', 'Xcode', 'DerivedData'),
    sessionsDir: join(
      home,
      'Library',
      'Application Support',
      'Claude',
      'claude-code-sessions',
    ),
  };
}

/** The real path, or the resolved path when it does not exist. */
export function realOr(p) {
  try {
    return realpathSync(p);
  } catch {
    return resolve(p);
  }
}

/** Is `segs` (a path split on "/") a folder in REGENERABLE, at any depth? */
export function isRegenerable(segs) {
  const n = segs.length;
  const last = segs[n - 1];
  if (last === 'node_modules') return true;
  if (last === 'Pods') return segs[n - 2] === 'ios';
  if (last === 'build') {
    return (
      segs[n - 2] === 'ios' ||
      segs[n - 2] === 'android' ||
      (segs[n - 2] === 'app' && segs[n - 3] === 'android')
    );
  }
  return false;
}

const safeLstat = p => {
  try {
    return lstatSync(p);
  } catch {
    return null;
  }
};

/**
 * The first entry under `top` (or `top` itself) with an mtime after `sinceMs`, as
 * {path, ms}; null when there is none. It does not follow a symlink, skips `.git`, and
 * looks only INSIDE_DEPTH levels into a regenerable folder (an install or a build writes
 * near its top). `maxDepth` limits the whole walk.
 */
export function recentChange(top, sinceMs, {maxDepth = Infinity} = {}) {
  const st = safeLstat(top);
  if (!st) return null;
  if (st.mtimeMs > sinceMs) return {path: top, ms: st.mtimeMs};
  if (!st.isDirectory()) return null;
  const stack = [{dir: top, segs: [], depth: 0, inside: null}];
  while (stack.length) {
    const {dir, segs, depth, inside} = stack.pop();
    let names;
    try {
      names = readdirSync(dir);
    } catch {
      continue;
    }
    for (const name of names) {
      if (name === '.git') continue;
      const path = join(dir, name);
      const s = safeLstat(path);
      if (!s) continue;
      if (s.mtimeMs > sinceMs) return {path, ms: s.mtimeMs};
      if (!s.isDirectory()) continue;
      const next = [...segs, name];
      const nextInside =
        inside !== null ? inside + 1 : isRegenerable(next) ? 0 : null;
      if (nextInside !== null && nextInside >= INSIDE_DEPTH) continue;
      if (depth + 1 >= maxDepth) continue;
      stack.push({dir: path, segs: next, depth: depth + 1, inside: nextInside});
    }
  }
  return null;
}

/** The newest mtime of `top` and of its entries down to `maxDepth`; 0 when it is gone. */
export function newestMtime(top, {maxDepth = 3} = {}) {
  const st = safeLstat(top);
  if (!st) return 0;
  let newest = st.mtimeMs;
  if (!st.isDirectory()) return newest;
  const stack = [{dir: top, depth: 0}];
  while (stack.length) {
    const {dir, depth} = stack.pop();
    let names;
    try {
      names = readdirSync(dir);
    } catch {
      continue;
    }
    for (const name of names) {
      const s = safeLstat(join(dir, name));
      if (!s) continue;
      newest = Math.max(newest, s.mtimeMs);
      if (s.isDirectory() && depth + 1 < maxDepth)
        stack.push({dir: join(dir, name), depth: depth + 1});
    }
  }
  return newest;
}

/** `git worktree list --porcelain` → [{path, locked}]. */
export function parseWorktrees(porcelain) {
  const out = [];
  for (const block of String(porcelain || '').split(/\n\s*\n/)) {
    const lines = block.split('\n');
    const head = lines.find(l => l.startsWith('worktree '));
    if (!head) continue;
    out.push({
      path: resolve(head.slice('worktree '.length)),
      locked: lines.some(l => l === 'locked' || l.startsWith('locked ')),
    });
  }
  return out;
}

/** `git worktree list --porcelain` → the paths. */
export function parseWorktreeList(porcelain) {
  return parseWorktrees(porcelain).map(w => w.path);
}

/**
 * The desktop-app session records: [{paths, lastActivityAt, isArchived}]. null = unknown
 * (the folder is missing or unreadable, or no record names a path): then each tree that
 * the session rule judges is kept.
 */
export function readSessions(sessionsDir) {
  if (!existsSync(sessionsDir)) return null;
  const out = [];
  try {
    for (const a of readdirSync(sessionsDir)) {
      const da = join(sessionsDir, a);
      if (!safeLstat(da)?.isDirectory()) continue;
      for (const b of readdirSync(da)) {
        const db = join(da, b);
        if (!safeLstat(db)?.isDirectory()) continue;
        for (const f of readdirSync(db)) {
          if (!/^local_.*\.json$/.test(f)) continue;
          const d = JSON.parse(readFileSync(join(db, f), 'utf8'));
          const paths = [d.worktreePath, d.cwd].filter(
            p => typeof p === 'string' && p,
          );
          if (!paths.length) continue;
          out.push({
            paths,
            lastActivityAt: Number(d.lastActivityAt || d.createdAt || 0),
            isArchived: Boolean(d.isArchived),
          });
        }
      }
    }
  } catch {
    return null;
  }
  return out.length ? out : null;
}

/** The newest activity of a session that is not archived and works in `root`; 0 for none. */
export function sessionActivity(root, sessions) {
  const r = realOr(root);
  let ms = 0;
  for (const s of sessions) {
    if (s.isArchived) continue;
    if (
      s.paths.map(realOr).some(p => p === r || p.startsWith(`${r}/`)) &&
      s.lastActivityAt > ms
    )
      ms = s.lastActivityAt;
  }
  return ms;
}

const ago = (now, ms) => {
  const h = (now - ms) / HOUR;
  return h < 48
    ? `${Math.max(0, Math.round(h))} h ago`
    : `${Math.round(h / 24)} d ago`;
};

const run = (cmd, args, opts = {}) =>
  execFileSync(cmd, args, {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    maxBuffer: 256 * 1024 * 1024,
    ...opts,
  });

const openNames = out =>
  String(out)
    .split('\n')
    .filter(l => l.startsWith('n/'))
    .map(l => l.slice(1));

/**
 * A function path → "a process has its cwd or an open file in it". When the listing is
 * not complete (lsof is missing, the output is too big, a signal), it is always true.
 * lsof exits 1 when it cannot read one process; that output is complete for this user.
 */
export function lsofBusy(list = () => run('lsof', ['-n', '-P', '-Fn'])) {
  let names;
  try {
    names = openNames(list());
  } catch (e) {
    const out = e && typeof e.stdout === 'string' ? e.stdout : '';
    if (e?.code === 'ENOBUFS' || e?.status !== 1 || !out) return () => true;
    names = openNames(out);
  }
  return path => {
    const forms = new Set([path]);
    try {
      forms.add(realpathSync(path));
    } catch {
      /* the path is gone: nothing is open in it */
    }
    for (const n of names)
      for (const p of forms) if (n === p || n.startsWith(`${p}/`)) return true;
    return false;
  };
}

/** `du -sk` in bytes; 0 when du fails. */
export function duBytes(path) {
  try {
    const kb = Number(run('du', ['-sk', path]).split(/\s+/)[0]);
    return Number.isFinite(kb) ? kb * 1024 : 0;
  } catch (e) {
    const kb = Number(String(e?.stdout || '').split(/\s+/)[0]);
    return Number.isFinite(kb) ? kb * 1024 : 0;
  }
}

export const gb = bytes => (bytes / 1024 ** 3).toFixed(1);

/** Is `relPath` a store build? An .aab, an .ipa, or an .apk in a `release/` folder. */
export function isStoreBuild(relPath) {
  if (/\.(aab|ipa)$/.test(relPath)) return true;
  return /\.apk$/.test(relPath) && /(^|\/)release\//.test(relPath);
}

/**
 * Is `relPath` (relative to android/app/build/outputs/) a symbol file? The R8 mapping and
 * the native debug symbols turn a crash report back into names; the next build makes
 * different ones.
 */
export function isSymbolFile(relPath) {
  return /^(mapping|native-debug-symbols)\//.test(relPath);
}

/**
 * The files in a build folder that a build cannot make again the same, as absolute
 * paths: the .aab, the release .apk, the mapping and the native debug symbols under
 * android/app/build/outputs/, and each .ipa under ios/build/. Gradle's intermediates are
 * not in the list.
 */
export function filesToSave(root, rel) {
  const BASE = {
    'android/app/build': join(root, rel, 'outputs'),
    'ios/build': join(root, rel),
  };
  const base = BASE[rel];
  if (!base || !safeLstat(base)?.isDirectory()) return [];
  const found = [];
  const stack = [base];
  while (stack.length) {
    const d = stack.pop();
    let names;
    try {
      names = readdirSync(d);
    } catch {
      continue;
    }
    for (const name of names) {
      const p = join(d, name);
      const s = safeLstat(p);
      if (!s) continue;
      if (s.isDirectory()) {
        // An app bundle or a framework holds no store build.
        if (!/\.(app|framework|dSYM|xcframework|bundle)$/.test(name))
          stack.push(p);
        continue;
      }
      if (!s.isFile()) continue;
      const r = relative(base, p);
      if (isStoreBuild(r) || (rel === 'android/app/build' && isSymbolFile(r)))
        found.push(p);
    }
  }
  return found;
}

function sha256(path) {
  const h = createHash('sha256');
  const fd = openSync(path, 'r');
  const buf = Buffer.alloc(4 * 1024 * 1024);
  try {
    for (;;) {
      const n = readSync(fd, buf, 0, buf.length, null);
      if (!n) break;
      h.update(buf.subarray(0, n));
    }
  } finally {
    closeSync(fd);
  }
  return h.digest('hex');
}

/** A file in the releases folder (3 levels deep) with the same size and bytes; or null. */
export function copyInReleases(file, releasesDir) {
  const size = safeLstat(file)?.size;
  if (size == null || !existsSync(releasesDir)) return null;
  let hash = null;
  const stack = [{d: releasesDir, depth: 0}];
  while (stack.length) {
    const {d, depth} = stack.pop();
    let names;
    try {
      names = readdirSync(d);
    } catch {
      continue;
    }
    for (const name of names) {
      const p = join(d, name);
      const s = safeLstat(p);
      if (!s) continue;
      if (s.isDirectory()) {
        if (depth < 3) stack.push({d: p, depth: depth + 1});
      } else if (s.isFile() && s.size === size) {
        hash ??= sha256(file);
        if (sha256(p) === hash) return p;
      }
    }
  }
  return null;
}

/** Where a saved file goes: <releases>/saved-builds/<tree>/<path with dashes>. */
export function savedBuildPath(releasesDir, treeName, relPath) {
  return join(
    releasesDir,
    'saved-builds',
    treeName,
    relPath.split('/').join('-'),
  );
}

/**
 * The plan: [{path, action: 'delete'|'keep'|'note', bytes, reason, saves: [{from, to}]}].
 * `ctx`: {now, today, paths, main, self, worktrees, locked?, own?, deps: {busy, git,
 * sessions, xcodebuildRuns, du}}. Pure apart from reads of the file system and the calls
 * in deps.
 */
export function plan(ctx) {
  const {now, today, deps} = ctx;
  // Compare real paths: git prints them (on macOS /var is a symlink to /private/var).
  const real = realOr;
  const paths = {...ctx.paths, tasksTree: real(ctx.paths.tasksTree)};
  const mainRoot = real(ctx.main);
  const self = real(ctx.self);
  const worktrees = ctx.worktrees.map(real);
  const locked = new Set((ctx.locked || []).map(real));
  const items = [];
  const keep = (path, reason) => items.push({path, action: 'keep', reason});
  const note = text => items.push({path: null, action: 'note', reason: text});
  const git = (root, args) => deps.git(root, args);
  const inGitTree = root => {
    try {
      git(root, ['rev-parse', '--show-toplevel']);
      return true;
    } catch {
      return false;
    }
  };
  const isCheckoutTop = root => {
    try {
      return real(git(root, ['rev-parse', '--show-toplevel']).trim()) === root;
    } catch {
      return false;
    }
  };

  // --- the trees: worktrees and scratch checkouts ------------------------------------
  const scratch = real(paths.scratchDir);
  const scratchTop = root => {
    const r = relative(scratch, root);
    if (!r || r.startsWith('..') || isAbsolute(r)) return null;
    return join(scratch, r.split('/')[0]);
  };
  const roots = new Map(); // root → {kind}
  for (const wt of worktrees) {
    if (!existsSync(wt)) continue;
    roots.set(wt, {kind: 'worktree'});
  }
  if (existsSync(scratch)) {
    let tops = [];
    try {
      tops = readdirSync(scratch);
    } catch {
      /* unreadable: no scratch candidates */
    }
    const looksLikeCheckout = d =>
      ['package.json', '.git', 'ios', 'android'].some(n =>
        existsSync(join(d, n)),
      );
    for (const name of tops) {
      const top = join(scratch, name);
      if (!safeLstat(top)?.isDirectory()) continue;
      const found = [];
      if (looksLikeCheckout(top)) found.push(top);
      let subs = [];
      try {
        subs = readdirSync(top);
      } catch {
        /* unreadable */
      }
      for (const sub of subs) {
        const d = join(top, sub);
        if (safeLstat(d)?.isDirectory() && looksLikeCheckout(d)) found.push(d);
      }
      for (const d of found) if (!roots.has(d)) roots.set(d, {kind: 'scratch'});
    }
  }

  // The real targets of each regenerable folder whose path has a symlink in it, in all
  // trees. Tree A can link to tree B's node_modules: B's is then not idle output.
  const linkTargets = new Map(); // target → the link path
  for (const root of [...roots.keys(), mainRoot, self]) {
    for (const rel of REGENERABLE) {
      const p = join(root, rel);
      if (!safeLstat(p)) continue;
      const rp = real(p);
      if (rp !== join(root, rel)) linkTargets.set(rp, p);
    }
  }
  const linkedFrom = path => {
    const rp = real(path);
    for (const [t, from] of linkTargets) {
      if (t === rp || t.startsWith(`${rp}/`) || rp.startsWith(`${t}/`))
        return from;
    }
    return null;
  };

  // The checks of one folder before it is deleted. Returns a keep reason or null.
  const folderProblem = (root, rel, path) => {
    const st = safeLstat(path);
    if (!st) return 'it is gone';
    if (st.isSymbolicLink()) return 'it is a symlink';
    if (!st.isDirectory()) return 'it is not a folder';
    if (real(path) !== join(real(root), rel))
      return `a part of its path is a symlink (it is ${real(path)})`;
    const from = linkedFrom(path);
    if (from) return `the symlink ${from} points into it`;
    const source = SOURCE_OF[rel];
    if (source && !existsSync(join(root, source)))
      return `no ${source} to make it again`;
    if (deps.busy(path)) return 'a process has a file open in it';
    if (inGitTree(root)) {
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
    }
    return null;
  };

  // A folder to delete: plan the moves of the files that a build cannot make again.
  const addDelete = (root, rel, reason) => {
    const path = join(root, rel);
    const problem = folderProblem(root, rel, path);
    if (problem) return keep(path, problem);
    const saves = [];
    for (const file of filesToSave(root, rel)) {
      if (copyInReleases(file, paths.releasesDir)) continue;
      saves.push({
        from: file,
        to: savedBuildPath(
          paths.releasesDir,
          basename(root),
          relative(root, file),
        ),
      });
    }
    items.push({path, action: 'delete', bytes: deps.du(path), reason, saves});
  };

  // --- the auto-sprint's own build output (run-end.sh) -------------------------------
  if (ctx.own) {
    const root = real(ctx.own);
    if (root === mainRoot || root === paths.tasksTree) {
      keep(root, 'the main checkout or the task tree: never its build output');
      return items;
    }
    if (!worktrees.includes(root)) {
      keep(root, 'not a worktree of this repository');
      return items;
    }
    if (locked.has(root)) {
      keep(root, 'the worktree is locked (git worktree lock)');
      return items;
    }
    for (const rel of OWN_BUILD_OUTPUT) {
      if (safeLstat(join(root, rel)))
        addDelete(root, rel, 'the build output of this run');
    }
    return items;
  }

  // --- worktrees and scratch checkouts -----------------------------------------------
  const sessions = deps.sessions();
  const topVerdict = new Map();
  const judgeTop = top => {
    if (topVerdict.has(top)) return topVerdict.get(top);
    let v = null;
    if (deps.busy(top)) v = `a process runs in ${top}`;
    else {
      const ch = recentChange(top, now - SCRATCH_IDLE_HOURS * HOUR);
      if (ch)
        v = `a file in ${top} changed ${ago(now, ch.ms)} (${
          relative(top, ch.path) || '.'
        }); the scratch rule waits ${SCRATCH_IDLE_HOURS} h`;
    }
    topVerdict.set(top, v);
    return v;
  };

  for (const [root, {kind}] of [...roots].sort((a, b) =>
    a[0].localeCompare(b[0]),
  )) {
    let present = REGENERABLE.filter(rel => safeLstat(join(root, rel)));
    if (!present.length) continue;
    const keepAll = reason =>
      present.forEach(rel => keep(join(root, rel), reason));
    if (root === mainRoot) {
      keepAll('the main checkout: the scheduled runs use it');
      continue;
    }
    if (root === paths.tasksTree) {
      keepAll('the task tree of the scheduled tasks');
      continue;
    }
    if (root === self) {
      keepAll('the tree that runs this script');
      continue;
    }
    if (locked.has(root)) {
      keepAll('the worktree is locked (git worktree lock)');
      continue;
    }
    if (deps.busy(root)) {
      keepAll('a process runs in the tree');
      continue;
    }
    const top = scratchTop(root);
    if (top) {
      const v = judgeTop(top);
      if (v) {
        keepAll(v);
        continue;
      }
    }
    if (kind === 'scratch' && !isCheckoutTop(root)) {
      // Not a git checkout: nothing shows what in ios/ or android/ is source.
      for (const rel of present.filter(r => r !== 'node_modules'))
        keep(
          join(root, rel),
          'not a git checkout: only node_modules is deleted here',
        );
      present = present.filter(r => r === 'node_modules');
      if (!present.length) continue;
    }
    const auto = /^qariah-v2-auto-(\d{4}-\d{2}-\d{2})$/.exec(basename(root));
    let reason;
    if (kind === 'worktree' && auto) {
      if (auto[1] >= today) {
        keepAll("today's auto-sprint tree");
        continue;
      }
      let head;
      let upstream = null;
      let status;
      let off = 0;
      try {
        head = git(root, ['rev-parse', 'HEAD']).trim();
        try {
          upstream = git(root, ['rev-parse', '@{u}']).trim();
        } catch {
          upstream = null;
        }
        if (upstream === null) {
          off = Number(
            git(root, [
              'rev-list',
              '--count',
              'HEAD',
              '--not',
              '--remotes',
            ]).trim(),
          );
        }
        status = git(root, ['status', '--porcelain']);
      } catch (e) {
        keepAll(`git cannot read the tree (${String(e.message).slice(0, 80)})`);
        continue;
      }
      if (upstream !== null && upstream !== head) {
        keepAll('HEAD is not equal to its upstream');
        continue;
      }
      if (upstream === null && !(off === 0)) {
        keepAll(`no upstream, and ${off} commit(s) are on no remote`);
        continue;
      }
      const lost = unsafeStatusLines(status);
      if (lost.length) {
        keepAll(
          `git status shows ${
            lost.length
          } change(s) outside the version files (${lost[0].trim()})`,
        );
        continue;
      }
      reason = `an auto-sprint tree from ${auto[1]}: pushed, clean, no process in it`;
    } else if (kind === 'worktree') {
      const since = now - WORKTREE_IDLE_DAYS * DAY;
      let ch = recentChange(root, since);
      if (!ch) {
        // A commit or a checkout writes HEAD and logs/HEAD in the worktree's git folder.
        try {
          const gitdir = resolve(
            root,
            git(root, ['rev-parse', '--git-dir']).trim(),
          );
          for (const f of ['HEAD', join('logs', 'HEAD')]) {
            const s = safeLstat(join(gitdir, f));
            if (s && s.mtimeMs > since)
              ch = {path: join(gitdir, f), ms: s.mtimeMs};
          }
        } catch {
          /* no git folder: the file check above is the rule */
        }
      }
      if (ch) {
        keepAll(
          `a file changed ${ago(now, ch.ms)} (${
            relative(root, ch.path) || '.'
          }); the worktree rule waits ${WORKTREE_IDLE_DAYS} d`,
        );
        continue;
      }
      if (sessions === null) {
        keepAll('the desktop-app session records cannot be read');
        continue;
      }
      const used = sessionActivity(root, sessions);
      if (used > since) {
        keepAll(`a desktop-app session used it ${ago(now, used)}`);
        continue;
      }
      reason = `a worktree with no change in ${WORKTREE_IDLE_DAYS} d and no process in it`;
    } else {
      reason = `a scratch checkout with no change in ${SCRATCH_IDLE_HOURS} h and no process in it`;
    }
    for (const rel of present) addDelete(root, rel, reason);
  }

  // --- lab APKs ------------------------------------------------------------------------
  if (existsSync(paths.releasesDir)) {
    let names = [];
    try {
      names = readdirSync(paths.releasesDir);
    } catch {
      /* unreadable */
    }
    const labs = names.filter(n => n.endsWith('-lab.apk')).sort();
    if (!labs.length) note(`no lab APK in ${paths.releasesDir}`);
    for (const name of labs) {
      const path = join(paths.releasesDir, name);
      const st = safeLstat(path);
      if (!st?.isFile()) continue;
      if (now - st.mtimeMs < LAB_APK_DAYS * DAY) {
        keep(
          path,
          `a lab APK from ${ago(
            now,
            st.mtimeMs,
          )}; the rule waits ${LAB_APK_DAYS} d`,
        );
        continue;
      }
      items.push({
        path,
        action: 'delete',
        bytes: st.size,
        reason: `a lab APK from ${ago(now, st.mtimeMs)}`,
        saves: [],
      });
    }
  }

  // --- DerivedData of Bayaan and WebDriverAgent -------------------------------------------
  if (existsSync(paths.derivedData)) {
    let names = [];
    try {
      names = readdirSync(paths.derivedData);
    } catch {
      /* unreadable */
    }
    const dd = names
      .filter(n => DERIVED_DATA_PREFIXES.some(p => n.startsWith(p)))
      .filter(n => safeLstat(join(paths.derivedData, n))?.isDirectory())
      .sort();
    const xcode = dd.length ? deps.xcodebuildRuns() : false;
    // The newest WebDriverAgent build stays: scripts/iphone-device-test.sh uses it.
    let newestWda = null;
    let newestWdaMs = -1;
    for (const name of dd.filter(n => n.startsWith(WDA_PREFIX))) {
      const ms = newestMtime(join(paths.derivedData, name));
      if (ms > newestWdaMs) {
        newestWdaMs = ms;
        newestWda = name;
      }
    }
    for (const name of dd) {
      const path = join(paths.derivedData, name);
      if (xcode) {
        keep(path, 'an xcodebuild runs');
        continue;
      }
      if (name === newestWda) {
        keep(
          path,
          'the newest WebDriverAgent build: scripts/iphone-device-test.sh uses it',
        );
        continue;
      }
      const ch = recentChange(path, now - DERIVED_DATA_DAYS * DAY, {
        maxDepth: 3,
      });
      if (ch) {
        keep(
          path,
          `it changed ${ago(
            now,
            ch.ms,
          )}; the rule waits ${DERIVED_DATA_DAYS} d`,
        );
        continue;
      }
      if (deps.busy(path)) {
        keep(path, 'a process has a file open in it');
        continue;
      }
      items.push({
        path,
        action: 'delete',
        bytes: deps.du(path),
        reason: `DerivedData with no change in ${DERIVED_DATA_DAYS} d`,
        saves: [],
      });
    }
  }
  return items;
}

/**
 * Do the plan. `busy` is checked again just before each delete, so a process that started
 * after the plan keeps its folder. Returns the du bytes of what it deleted.
 */
export function apply(items, {log = console.log, busy = () => false} = {}) {
  let freed = 0;
  for (const it of items) {
    if (it.action !== 'delete') continue;
    if (busy(it.path)) {
      log(`disk-purge: kept ${it.path}: a process has a file open in it now`);
      continue;
    }
    let saved = true;
    for (const s of it.saves) {
      try {
        mkdirSync(dirname(s.to), {recursive: true});
        let to = s.to;
        for (let i = 2; existsSync(to); i++) to = `${s.to}.${i}`;
        renameSync(s.from, to);
        log(`disk-purge: saved ${s.from} to ${to}`);
      } catch (e) {
        saved = false;
        log(
          `disk-purge: kept ${it.path}: could not save ${s.from} (${String(
            e.message,
          ).slice(0, 80)})`,
        );
        break;
      }
    }
    if (!saved) continue;
    try {
      rmSync(it.path, {recursive: true, force: true});
      freed += it.bytes;
      log(`disk-purge: deleted ${it.path} (${gb(it.bytes)} GB): ${it.reason}`);
    } catch (e) {
      log(
        `disk-purge: could not delete ${it.path}: ${String(e.message).slice(
          0,
          120,
        )}`,
      );
    }
  }
  return freed;
}

/** The lines of a dry run. */
export function describe(items) {
  const lines = [];
  let total = 0;
  for (const it of items) {
    if (it.action === 'note') {
      lines.push(`disk-purge: ${it.reason}`);
      continue;
    }
    if (it.action === 'keep') {
      lines.push(`disk-purge: kept ${it.path}: ${it.reason}`);
      continue;
    }
    total += it.bytes;
    lines.push(
      `disk-purge: would delete ${it.path} (${gb(it.bytes)} GB): ${it.reason}`,
    );
    for (const s of it.saves)
      lines.push(`disk-purge:   first, would save ${s.from} to ${s.to}`);
  }
  lines.push(
    `disk-purge: total ${gb(
      total,
    )} GB would be freed (du sizes; an APFS clone shares its blocks with its source, so the real gain can be smaller)`,
  );
  return lines;
}

function realDeps() {
  const busy = lsofBusy();
  return {
    busy,
    git: (root, args) =>
      run('git', ['-C', root, '--no-optional-locks', ...args]),
    sessions: () => readSessions(defaultPaths().sessionsDir),
    xcodebuildRuns: () => {
      try {
        run('pgrep', ['-x', 'xcodebuild']);
        return true;
      } catch (e) {
        return e?.status !== 1; // 1 = no match; anything else = cannot tell
      }
    },
    du: duBytes,
  };
}

function main() {
  const args = process.argv.slice(2);
  const dry = args.includes('--dry-run');
  const ownArg = args.find(a => a.startsWith('--own-build-output='));
  const unknown = args.filter(a => a !== '--dry-run' && a !== ownArg);
  if (unknown.length || (ownArg && !ownArg.split('=')[1])) {
    console.error(
      'usage: node scripts/disk-purge.mjs [--dry-run] [--own-build-output=<tree>]',
    );
    process.exit(2);
  }
  const here = dirname(fileURLToPath(import.meta.url));
  const self = resolve(here, '..');
  let mainTree;
  let trees;
  try {
    const common = run('git', [
      '-C',
      self,
      'rev-parse',
      '--path-format=absolute',
      '--git-common-dir',
    ]).trim();
    mainTree = dirname(common);
    trees = parseWorktrees(
      run('git', ['-C', mainTree, 'worktree', 'list', '--porcelain']),
    );
  } catch (e) {
    console.log(
      `disk-purge: cannot list the worktrees (${String(e.message).slice(
        0,
        120,
      )}); deleted nothing`,
    );
    return;
  }
  const items = plan({
    now: Date.now(),
    today: laDate(),
    paths: defaultPaths(),
    main: mainTree,
    self,
    worktrees: trees.map(w => w.path),
    locked: trees.filter(w => w.locked).map(w => w.path),
    own: ownArg ? ownArg.split('=').slice(1).join('=') : null,
    deps: realDeps(),
  });
  if (dry) {
    for (const l of describe(items)) console.log(l);
    return;
  }
  for (const it of items) {
    if (it.action === 'keep')
      console.log(`disk-purge: kept ${it.path}: ${it.reason}`);
    if (it.action === 'note') console.log(`disk-purge: ${it.reason}`);
  }
  // A new lsof listing for each delete: a process can start after the plan.
  const freed = apply(items, {busy: p => lsofBusy()(p)});
  console.log(
    `disk-purge: total ${gb(
      freed,
    )} GB deleted (du sizes; df shows the real gain)`,
  );
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href)
  main();
