#!/usr/bin/env node
// @ai
//
// scripts/train-tree.mjs — the release train removes its own worktree (Graph v2, Gate 3).
//
//   node scripts/train-tree.mjs end --tree=<path> [--dry-run]
//   node scripts/train-tree.mjs stale [--keep=<YYYY-MM-DD>] [--dry-run]
//   (a tree of today's date is handled as any other: it goes when its run has ended and
//   nothing waits in it; a process in it keeps it, and the train then stops SKIPPED)
//
// `end`: the last step of a train (green or red): remove the train's own tree when nothing
// waits in it. `stale`: the first step of the next train: for each older tree
// `../qariah-v2-train-<date>` (and `../qariah-v2-bisect-<date>`), print what it holds, then
// remove it under the same rule. An upload that waits in an old tree (#1197) does not keep
// it: the new train builds and ships again, and the store builds are saved first.
//
// A tree goes only when all of these hold:
//   - it is a worktree of this repository, and not the main checkout;
//   - its name is a train or bisect name (TRAIN_TREE_NAME in scripts/lib/train.mjs), and it
//     is a sibling of the main checkout (the rule of the run-limits hook, #1211);
//   - no process has its cwd or an open file in it (lsof);
//   - no commit of its HEAD is missing from origin (`git rev-list HEAD --not --remotes=origin`);
//   - its tracked changes are only the version stamps that an archive writes
//     (scripts/disk-janitor.mjs, TRAIN_STAMP_FILES and onlyVersionStamps).
// Before the remove, `scripts/disk-purge.mjs --own-build-output=<tree>` moves each store
// build, R8 mapping and native-symbol file that has no copy in ~/qariah-releases to
// ~/qariah-releases/saved-builds/. The branch stays on origin; only the folder goes.
// The janitor reaps the trees that this script misses, after 20 h (janitor.trainReapHours).
//
// Exit 0 = removed, or nothing to do; 3 = kept (the line says why); 1 = an error; 2 = usage.

import {execFileSync, spawnSync} from 'node:child_process';
import {existsSync, readdirSync, realpathSync} from 'node:fs';
import {basename, dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {TRAIN_STAMP_FILES, onlyVersionStamps} from './disk-janitor.mjs';
import {TRAIN_TREE_NAME} from './lib/train.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const argv = process.argv.slice(2);
const [cmd] = argv.filter(a => !a.startsWith('--'));
const opt = k => {
  const a = argv.find(x => x.startsWith(`--${k}=`));
  return a ? a.slice(k.length + 3) : null;
};
const dry = argv.includes('--dry-run');
const git = (cwd, ...a) =>
  execFileSync('git', ['-C', cwd, ...a], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
const say = m => console.log(`train-tree: ${m}`);

// --repo is for the tests: a repository other than the one that holds this script.
const repoDir = opt('repo') ? resolve(opt('repo')) : here;
const common = resolve(
  git(
    repoDir,
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  ).trim(),
);
const mainCheckout = dirname(common);

/** Why `tree` must stay, or null when it may go. Prints what it holds. */
export function keepReason(tree) {
  if (!existsSync(tree)) return 'the folder is not there';
  const real = realpathSync(tree);
  if (real === realpathSync(mainCheckout)) return 'it is the main checkout';
  // The same rule as the run-limits hook (#1211): only a train or bisect tree beside the
  // main checkout. The hook cannot see the `git worktree remove` of this script, so the
  // script keeps every other tree itself (a session worktree, a tree in another folder).
  if (
    !TRAIN_TREE_NAME.test(basename(real)) ||
    dirname(real) !== dirname(realpathSync(mainCheckout))
  )
    return 'it is not a train or bisect tree beside the main checkout';
  let tcommon;
  try {
    tcommon = resolve(
      git(
        real,
        'rev-parse',
        '--path-format=absolute',
        '--git-common-dir',
      ).trim(),
    );
  } catch {
    return 'git cannot read it';
  }
  if (tcommon !== common) return 'it is not a worktree of this repository';
  const lsof = spawnSync('lsof', ['+D', real], {encoding: 'utf8'});
  const procs = (lsof.stdout || '').split('\n').slice(1).filter(Boolean);
  if (procs.length)
    return `a process is in it: ${procs[0].split(/\s+/).slice(0, 2).join(' ')}`;
  const branch = git(real, 'rev-parse', '--abbrev-ref', 'HEAD').trim();
  const head = git(real, 'rev-parse', '--short=9', 'HEAD').trim();
  const unpushed = Number(
    git(
      real,
      'rev-list',
      '--count',
      'HEAD',
      '--not',
      '--remotes=origin',
    ).trim(),
  );
  const changed = git(real, 'status', '--porcelain', '--untracked-files=no')
    .split('\n')
    .filter(Boolean)
    .map(l => l.slice(3));
  const other = changed.filter(
    rel =>
      !TRAIN_STAMP_FILES.includes(rel) ||
      !onlyVersionStamps(git(real, 'diff', '-U0', '--', rel)),
  );
  say(
    `${real}: branch ${branch} at ${head}; ${unpushed} commit(s) not on origin; ${changed.length} tracked change(s) (${changed.length - other.length} version stamp(s))`,
  );
  if (unpushed) return `${unpushed} commit(s) are not on origin`;
  if (other.length)
    return `a tracked change that is not a version stamp: ${other[0]}`;
  return null;
}

function removeTree(tree) {
  const why = keepReason(tree);
  if (why) {
    say(`KEEP ${tree}: ${why}`);
    return false;
  }
  if (dry) {
    say(`[dry-run] would save the store builds and remove ${tree}`);
    return true;
  }
  const purge = spawnSync(
    'node',
    [join(here, 'disk-purge.mjs'), `--own-build-output=${tree}`],
    {
      encoding: 'utf8',
    },
  );
  process.stdout.write((purge.stdout || '').replace(/^/gm, 'train-tree: '));
  if (purge.status !== 0) {
    say(
      `KEEP ${tree}: disk-purge.mjs could not save the builds (exit ${purge.status})`,
    );
    return false;
  }
  git(mainCheckout, 'worktree', 'remove', '--force', realpathSync(tree));
  say(`removed ${tree} (the branch stays on origin)`);
  return true;
}

try {
  if (cmd === 'end') {
    const tree = opt('tree');
    if (!tree)
      throw Object.assign(new Error('end needs --tree=<path>'), {usage: true});
    process.exit(removeTree(resolve(tree)) ? 0 : 3);
  } else if (cmd === 'stale') {
    const keep = opt('keep');
    const parent = dirname(realpathSync(mainCheckout));
    const olds = readdirSync(parent)
      .filter(n => TRAIN_TREE_NAME.test(n))
      .filter(n => !keep || !n.endsWith(keep))
      .map(n => join(parent, n));
    if (!olds.length) say('no older train tree');
    let kept = 0;
    for (const t of olds) if (!removeTree(t)) kept++;
    process.exit(kept ? 3 : 0);
  } else {
    throw Object.assign(
      new Error(cmd ? `unknown command "${cmd}"` : 'no command'),
      {usage: true},
    );
  }
} catch (e) {
  console.error(`train-tree: ${e.usage ? '' : 'FAIL '}${e.message}`);
  if (e.usage)
    console.error(
      'usage: node scripts/train-tree.mjs end --tree=<path> [--dry-run] | stale [--keep=<YYYY-MM-DD>] [--dry-run]',
    );
  process.exit(e.usage ? 2 : 1);
}
