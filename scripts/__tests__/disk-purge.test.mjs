#!/usr/bin/env node
// @ai
//
// scripts/__tests__/disk-purge.test.mjs
// -------------------------------------
// scripts/disk-purge.mjs deletes regenerable build output when the disk is below the build
// floor. The daily auto-sprint held at that floor on 2026-11-10, 11-11, 11-13 and 11-14.
// These tests check the selection rules: what it deletes, what it keeps, and that it
// never deletes a store build.
//
// Run:  node --test scripts/__tests__/disk-purge.test.mjs
//
// Each test makes a fake home in a new temporary folder (mkdtemp under os.tmpdir(), which
// is $TMPDIR, else /tmp: the Node form of `mktemp -d`). The fake home holds a git origin,
// a main checkout, worktrees, a scratch folder, a releases folder and a DerivedData
// folder. No test reads or changes a real checkout or the real home.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {
  existsSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  realpathSync,
  rmSync,
  utimesSync,
  writeFileSync,
} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  apply,
  defaultPaths,
  describe as describePlan,
  duBytes,
  isRegenerable,
  isStoreBuild,
  parseWorktreeList,
  plan,
  readSessions,
  recentChange,
  savedBuildPath,
  sessionActivity,
} from '../disk-purge.mjs';

const SCRIPT = fileURLToPath(new URL('../disk-purge.mjs', import.meta.url));
const NOW = Date.parse('2026-11-15T20:00:00Z');
const TODAY = '2026-11-15';
const OLD = NOW - 10 * 24 * 36e5;

function put(path, text = 'x\n') {
  mkdirSync(dirname(path), {recursive: true});
  writeFileSync(path, text);
}

/** Set the mtime of each entry under `dir` (children first) to `ms`. */
function ageAll(dir, ms) {
  const s = lstatSync(dir);
  if (s.isDirectory()) {
    for (const name of readdirSync(dir)) ageAll(join(dir, name), ms);
  }
  if (!s.isSymbolicLink()) utimesSync(dir, ms / 1000, ms / 1000);
}

function touch(path, ms = NOW) {
  utimesSync(path, ms / 1000, ms / 1000);
}

test('isRegenerable: only the five folders, at any depth', () => {
  for (const p of [
    'node_modules',
    'a/node_modules',
    'ios/Pods',
    'x/ios/Pods',
    'android/app/build',
    'android/build',
    'ios/build',
  ])
    assert.equal(isRegenerable(p.split('/')), true, p);
  for (const p of ['build', 'Pods', 'src/build', 'app/build', 'android', 'ios'])
    assert.equal(isRegenerable(p.split('/')), false, p);
});

test('isStoreBuild: an aab, an ipa, a release apk; not a debug apk', () => {
  assert.equal(isStoreBuild('bundle/release/app-release.aab'), true);
  assert.equal(isStoreBuild('export/Qariah.ipa'), true);
  assert.equal(isStoreBuild('apk/release/app-release.apk'), true);
  assert.equal(isStoreBuild('apk/debug/app-debug.apk'), false);
  assert.equal(isStoreBuild('apk/release/output-metadata.json'), false);
});

test('recentChange: sees a source edit, not a deep file in node_modules or .git', () => {
  const root = mkdtempSync(join(tmpdir(), 'disk-purge-'));
  try {
    put(join(root, 'src', 'a.ts'));
    put(join(root, 'node_modules', 'pkg', 'lib', 'deep', 'b.js'));
    put(join(root, '.git', 'index'));
    ageAll(root, OLD);
    const since = NOW - 3 * 24 * 36e5;
    assert.equal(recentChange(root, since), null);
    touch(join(root, 'node_modules', 'pkg', 'lib', 'deep', 'b.js'));
    touch(join(root, '.git', 'index'));
    assert.equal(recentChange(root, since), null, 'deep install file and .git');
    touch(join(root, 'node_modules', 'pkg'));
    assert.match(recentChange(root, since).path, /node_modules\/pkg$/);
    touch(join(root, 'node_modules', 'pkg'), OLD);
    touch(join(root, 'src', 'a.ts'));
    assert.match(recentChange(root, since).path, /src\/a\.ts$/);
  } finally {
    rmSync(root, {recursive: true, force: true});
  }
});

test('parseWorktreeList, readSessions and sessionActivity', () => {
  assert.deepEqual(
    parseWorktreeList(
      'worktree /a/main\nHEAD 1\nbranch refs/heads/x\n\nworktree /a/wt\nHEAD 2\ndetached\n',
    ),
    ['/a/main', '/a/wt'],
  );
  const root = mkdtempSync(join(tmpdir(), 'disk-purge-'));
  try {
    assert.deepEqual(readSessions(join(root, 'missing')), []);
    const dir = join(root, 'sessions');
    put(
      join(dir, 'acct', 'env', 'local_1.json'),
      JSON.stringify({worktreePath: '/w/a', cwd: '/w/a', lastActivityAt: 5}),
    );
    put(
      join(dir, 'acct', 'env', 'local_2.json'),
      JSON.stringify({cwd: '/w/b/sub', lastActivityAt: 9, isArchived: true}),
    );
    const s = readSessions(dir);
    assert.equal(s.length, 2);
    assert.equal(sessionActivity('/w/a', s), 5);
    assert.equal(sessionActivity('/w/b', s), 0, 'an archived session');
    assert.equal(sessionActivity('/w', s), 5, 'a session inside the tree');
    put(join(dir, 'acct', 'env', 'local_3.json'), '{not json');
    assert.equal(readSessions(dir), null, 'unreadable → unknown');
  } finally {
    rmSync(root, {recursive: true, force: true});
  }
});

test('defaultPaths: the env vars first, then $HOME', () => {
  const p = defaultPaths(
    {QARIAH_RELEASES_DIR: '/r', QARIAH_SCRATCH_DIR: '/s'},
    '/h',
  );
  assert.equal(p.releasesDir, '/r');
  assert.equal(p.scratchDir, '/s');
  assert.equal(p.tasksTree, join('/h', 'claude', '.qariah-tasks'));
  assert.equal(
    p.derivedData,
    join('/h', 'Library', 'Developer', 'Xcode', 'DerivedData'),
  );
});

/** A fake home with a repository, worktrees, scratch, releases and DerivedData. */
function fakeHome() {
  const base = realpathSync(mkdtempSync(join(tmpdir(), 'disk-purge-')));
  const home = join(base, 'home');
  const g = (cwd, ...args) =>
    execFileSync('git', ['-c', 'commit.gpgsign=false', ...args], {
      cwd,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  const origin = join(base, 'origin.git');
  mkdirSync(home, {recursive: true});
  g(base, 'init', '--bare', '-q', origin);
  const main = join(home, 'claude', 'qariah-v2');
  g(base, 'clone', '-q', origin, main);
  g(main, 'config', 'user.email', 't@example.com');
  g(main, 'config', 'user.name', 'T');
  put(
    join(main, '.gitignore'),
    'node_modules/\nios/Pods/\nandroid/app/build/\nandroid/build/\nios/build/\n.claude/worktrees/\n',
  );
  put(join(main, 'package.json'), '{}\n');
  put(join(main, 'ios', 'Podfile'), '# pods\n');
  put(join(main, 'android', 'app', 'build.gradle'), 'versionCode 1\n');
  put(join(main, 'src', 'a.ts'), 'export {};\n');
  g(main, 'add', '.');
  g(main, 'commit', '-q', '-m', 'init');
  g(main, 'push', '-q', 'origin', 'HEAD:main');
  put(join(main, 'node_modules', 'pkg', 'index.js'));

  const add = (path, branch, {push = true} = {}) => {
    g(main, 'worktree', 'add', '-q', '-b', branch, path);
    if (push) g(path, 'push', '-q', '-u', 'origin', `${branch}:${branch}`);
    put(join(path, 'node_modules', 'pkg', 'index.js'));
    return path;
  };
  const t = {};
  // An earlier auto-sprint tree: pushed, clean. Its build folder holds an AAB with no copy
  // and an APK with a copy in the releases folder.
  t.autoOld = add(
    join(home, 'claude', 'qariah-v2-auto-2026-11-10'),
    'auto/2026-11-10',
  );
  put(join(t.autoOld, 'ios', 'Pods', 'Manifest.lock'));
  put(
    join(
      t.autoOld,
      'android',
      'app',
      'build',
      'outputs',
      'bundle',
      'release',
      'app-release.aab',
    ),
    'aab-11-10\n',
  );
  put(
    join(
      t.autoOld,
      'android',
      'app',
      'build',
      'outputs',
      'apk',
      'release',
      'app-release.apk',
    ),
    'apk-11-10\n',
  );
  put(
    join(
      t.autoOld,
      'android',
      'app',
      'build',
      'intermediates',
      'x',
      'release',
      'y.apk',
    ),
  );
  put(join(t.autoOld, 'android', 'app', 'build.gradle'), 'versionCode 2\n'); // a version file
  // Today's auto-sprint tree.
  t.autoToday = add(
    join(home, 'claude', `qariah-v2-auto-${TODAY}`),
    `auto/${TODAY}`,
  );
  put(
    join(
      t.autoToday,
      'android',
      'app',
      'build',
      'outputs',
      'bundle',
      'release',
      'app-release.aab',
    ),
    'aab-today\n',
  );
  put(join(t.autoToday, 'ios', 'build', 'Build', 'Products', 'x.o'));
  // An earlier auto-sprint tree with a commit that is not pushed.
  t.autoUnpushed = add(
    join(home, 'claude', 'qariah-v2-auto-2026-11-09'),
    'auto/2026-11-09',
  );
  put(join(t.autoUnpushed, 'src', 'a.ts'), 'export const x = 1;\n');
  g(t.autoUnpushed, 'commit', '-q', '-am', 'local only');
  // Other worktrees.
  const wt = name => join(main, '.claude', 'worktrees', name);
  t.idle = add(wt('idle'), 'w/idle', {push: false});
  put(join(t.idle, 'src', 'notes.txt'), 'uncommitted work\n'); // kept: not in a deleted folder
  t.busy = add(wt('busy'), 'w/busy', {push: false});
  t.recent = add(wt('recent'), 'w/recent', {push: false});
  t.tracked = add(wt('tracked'), 'w/tracked', {push: false});
  g(t.tracked, 'add', '-f', 'node_modules/pkg/index.js');
  g(t.tracked, 'commit', '-q', '-m', 'a draft committed node_modules');
  t.session = add(wt('session'), 'w/session', {push: false});
  t.noPackage = add(wt('no-package'), 'w/no-package', {push: false});
  rmSync(join(t.noPackage, 'package.json'));
  // Scratch checkouts.
  const scratch = join(home, 'claude', '.scratch');
  t.scratchOld = join(scratch, 'old-task', 'repo');
  put(join(t.scratchOld, 'package.json'), '{}\n');
  put(join(t.scratchOld, 'node_modules', 'pkg', 'index.js'));
  t.scratchNew = join(scratch, 'new-task', 'repo');
  put(join(t.scratchNew, 'package.json'), '{}\n');
  put(join(t.scratchNew, 'node_modules', 'pkg', 'index.js'));
  // Releases.
  const rel = join(home, 'qariah-releases');
  t.labOld = join(rel, 'qariah-3.2.5-4500-aaaaaaa-lab.apk');
  t.labNew = join(rel, 'qariah-3.2.5-4600-bbbbbbb-lab.apk');
  put(t.labOld, 'lab-old\n');
  put(t.labNew, 'lab-new\n');
  t.storeApk = join(rel, 'qariah-3.2.5-4501-ccccccc.apk');
  put(t.storeApk, 'apk-11-10\n'); // the copy of autoOld's APK
  t.storeAab = join(rel, 'qariah-3.2.5-4501-ccccccc.aab');
  put(t.storeAab, 'store-aab\n');
  t.storeIpa = join(rel, 'qariah-3.2.5-4501-ccccccc.ipa');
  put(t.storeIpa, 'store-ipa\n');
  t.evidenceApk = join(rel, 'evidence', 'auto-2026-11-01', 'x-lab.apk');
  put(t.evidenceApk, 'evidence\n');
  // DerivedData.
  const dd = join(home, 'Library', 'Developer', 'Xcode', 'DerivedData');
  t.ddBayaanOld = join(dd, 'Bayaan-old');
  put(join(t.ddBayaanOld, 'info.plist'));
  t.ddWdaNew = join(dd, 'WebDriverAgent-new');
  put(join(t.ddWdaNew, 'info.plist'));
  t.ddQariah = join(dd, 'Qariah-abc');
  put(join(t.ddQariah, 'info.plist'));
  // Simulators.
  put(
    join(
      home,
      'Library',
      'Developer',
      'CoreSimulator',
      'Devices',
      'U1',
      'data',
      'f',
    ),
  );

  // Everything is old, then a few things are new.
  ageAll(base, OLD);
  put(join(t.recent, 'src', 'a.ts'), 'export const y = 2;\n');
  put(join(scratch, 'new-task', 'repo', 'log.txt'), 'running\n');
  touch(t.labNew);
  put(join(t.ddWdaNew, 'Logs', 'x.log'));

  const paths = {
    ...defaultPaths({}, home),
    releasesDir: rel,
    scratchDir: scratch,
  };
  const worktrees = parseWorktreeList(
    g(main, 'worktree', 'list', '--porcelain'),
  );
  const simctlCalls = [];
  const ctx = {
    now: NOW,
    today: TODAY,
    paths,
    main,
    self: join(base, 'not-a-tree'),
    worktrees,
    deps: {
      busy: p => p === t.busy || p.startsWith(`${t.busy}/`),
      git: (root, args) =>
        execFileSync('git', ['-C', root, '--no-optional-locks', ...args], {
          encoding: 'utf8',
          stdio: ['ignore', 'pipe', 'pipe'],
        }),
      sessions: () => [
        {paths: [t.session], lastActivityAt: NOW - 36e5, isArchived: false},
        {paths: [t.idle], lastActivityAt: NOW - 36e5, isArchived: true},
      ],
      xcodebuildRuns: () => false,
      simctlUnavailable: () => ['U1'],
      du: duBytes,
    },
  };
  return {
    base,
    home,
    main,
    t,
    ctx,
    simctlCalls,
    cleanup: () => rmSync(base, {recursive: true, force: true}),
  };
}

const byPath = items =>
  new Map(items.filter(i => i.path).map(i => [i.path, i]));

test('plan: deletes only regenerable output of idle trees, keeps the rest with a reason', () => {
  const f = fakeHome();
  try {
    const {t, main} = f;
    const items = plan(f.ctx);
    const m = byPath(items);
    const action = p => m.get(p)?.action;
    const reason = p => m.get(p)?.reason || '';

    // The earlier auto-sprint tree: node_modules, Pods and the build folder go.
    assert.equal(action(join(t.autoOld, 'node_modules')), 'delete');
    assert.equal(action(join(t.autoOld, 'ios', 'Pods')), 'delete');
    const build = m.get(join(t.autoOld, 'android', 'app', 'build'));
    assert.equal(build.action, 'delete');
    // The AAB has no copy: it moves first. The APK has a copy. The intermediates are not store builds.
    assert.deepEqual(
      build.saves.map(s => s.to),
      [
        savedBuildPath(
          f.ctx.paths.releasesDir,
          'qariah-v2-auto-2026-11-10',
          'android/app/build/outputs/bundle/release/app-release.aab',
        ),
      ],
    );
    // Today's tree, an unpushed tree, the main checkout: kept.
    assert.equal(action(join(t.autoToday, 'node_modules')), 'keep');
    assert.match(reason(join(t.autoToday, 'node_modules')), /today/);
    assert.equal(action(join(t.autoUnpushed, 'node_modules')), 'keep');
    assert.match(reason(join(t.autoUnpushed, 'node_modules')), /upstream/);
    assert.equal(action(join(main, 'node_modules')), 'keep');
    assert.match(reason(join(main, 'node_modules')), /main checkout/);

    // Other worktrees.
    assert.equal(
      action(join(t.idle, 'node_modules')),
      'delete',
      'idle 10 d, archived session',
    );
    assert.equal(action(join(t.busy, 'node_modules')), 'keep');
    assert.match(reason(join(t.busy, 'node_modules')), /process/);
    assert.equal(action(join(t.recent, 'node_modules')), 'keep');
    assert.match(reason(join(t.recent, 'node_modules')), /changed .*3 d/);
    assert.equal(action(join(t.tracked, 'node_modules')), 'keep');
    assert.match(reason(join(t.tracked, 'node_modules')), /tracks/);
    assert.equal(action(join(t.session, 'node_modules')), 'keep');
    assert.match(reason(join(t.session, 'node_modules')), /session/);
    assert.equal(action(join(t.noPackage, 'node_modules')), 'keep');
    assert.match(reason(join(t.noPackage, 'node_modules')), /package\.json/);

    // Scratch.
    assert.equal(action(join(t.scratchOld, 'node_modules')), 'delete');
    assert.equal(action(join(t.scratchNew, 'node_modules')), 'keep');
    assert.match(reason(join(t.scratchNew, 'node_modules')), /24 h/);

    // Releases: only the old lab APK. Never a store build, never evidence.
    assert.equal(action(t.labOld), 'delete');
    assert.equal(action(t.labNew), 'keep');
    for (const p of [t.storeApk, t.storeAab, t.storeIpa, t.evidenceApk])
      assert.equal(m.has(p), false, `${p} is never a candidate`);

    // DerivedData: old Bayaan goes, new WebDriverAgent stays, Qariah-* is not this script's.
    assert.equal(action(t.ddBayaanOld), 'delete');
    assert.equal(action(t.ddWdaNew), 'keep');
    assert.equal(m.has(t.ddQariah), false);

    // Simulators.
    assert.equal(action('xcrun simctl delete unavailable'), 'simctl');

    // Nothing outside the five folders, the lab APKs, DerivedData and simctl is a candidate.
    for (const it of items.filter(i => i.action === 'delete')) {
      const ok =
        /\/(node_modules|ios\/Pods|android\/app\/build|android\/build|ios\/build)$/.test(
          it.path,
        ) ||
        it.path.endsWith('-lab.apk') ||
        /\/DerivedData\/(Bayaan|WebDriverAgent)-/.test(it.path);
      assert.ok(ok, `unexpected delete ${it.path}`);
    }
    // A dry run names each path with its size, and a total.
    const lines = describePlan(items);
    assert.match(
      lines.join('\n'),
      /would delete .*qariah-v2-auto-2026-11-10\/node_modules \(\d+\.\d GB\)/,
    );
    assert.match(
      lines.join('\n'),
      /first, would save the store build .*app-release\.aab/,
    );
    assert.match(lines.at(-1), /^disk-purge: total \d+\.\d GB would be freed/);
  } finally {
    f.cleanup();
  }
});

test('plan: an unreadable session list keeps the other worktrees; an xcodebuild keeps DerivedData', () => {
  const f = fakeHome();
  try {
    f.ctx.deps.sessions = () => null;
    f.ctx.deps.xcodebuildRuns = () => true;
    const m = byPath(plan(f.ctx));
    assert.equal(m.get(join(f.t.idle, 'node_modules')).action, 'keep');
    assert.match(
      m.get(join(f.t.idle, 'node_modules')).reason,
      /session records/,
    );
    assert.equal(
      m.get(join(f.t.autoOld, 'node_modules')).action,
      'delete',
      'the auto rule needs no session',
    );
    assert.equal(m.get(f.t.ddBayaanOld).action, 'keep');
    assert.match(m.get(f.t.ddBayaanOld).reason, /xcodebuild/);
  } finally {
    f.cleanup();
  }
});

test('apply: deletes the plan, moves the AAB first, keeps every store build', () => {
  const f = fakeHome();
  try {
    const {t} = f;
    const items = plan(f.ctx);
    const log = [];
    let simctl = 0;
    const freed = apply(items, {log: l => log.push(l), simctl: () => simctl++});
    assert.ok(freed > 0);
    assert.equal(simctl, 1);
    assert.equal(existsSync(join(t.autoOld, 'node_modules')), false);
    assert.equal(existsSync(join(t.autoOld, 'android', 'app', 'build')), false);
    assert.equal(existsSync(join(t.idle, 'node_modules')), false);
    assert.equal(existsSync(join(t.scratchOld, 'node_modules')), false);
    assert.equal(existsSync(t.labOld), false);
    assert.equal(existsSync(t.ddBayaanOld), false);
    // The work stays: the version-file change, the uncommitted note, the branch.
    assert.match(
      readFileSync(join(t.autoOld, 'android', 'app', 'build.gradle'), 'utf8'),
      /versionCode 2/,
    );
    assert.equal(existsSync(join(t.idle, 'src', 'notes.txt')), true);
    assert.equal(existsSync(join(t.idle, 'package.json')), true);
    // The AAB moved to saved-builds; the store builds of the releases folder stay.
    const saved = savedBuildPath(
      f.ctx.paths.releasesDir,
      'qariah-v2-auto-2026-11-10',
      'android/app/build/outputs/bundle/release/app-release.aab',
    );
    assert.equal(readFileSync(saved, 'utf8'), 'aab-11-10\n');
    for (const p of [
      t.storeApk,
      t.storeAab,
      t.storeIpa,
      t.evidenceApk,
      t.labNew,
    ])
      assert.equal(existsSync(p), true, p);
    // Kept trees are whole.
    for (const p of [
      join(t.busy, 'node_modules'),
      join(t.recent, 'node_modules'),
      join(t.tracked, 'node_modules'),
      join(t.session, 'node_modules'),
      join(t.scratchNew, 'node_modules'),
      join(t.autoToday, 'node_modules'),
      join(f.main, 'node_modules'),
      f.t.ddWdaNew,
      f.t.ddQariah,
    ])
      assert.equal(existsSync(p), true, p);
    assert.ok(
      log.some(l => /saved the store build/.test(l)),
      log.join('\n'),
    );
  } finally {
    f.cleanup();
  }
});

test('own build output (run-end.sh): only android/app/build and ios/build of that tree', () => {
  const f = fakeHome();
  try {
    const {t} = f;
    const items = plan({...f.ctx, own: t.autoToday});
    assert.deepEqual(
      items.map(i => [i.path, i.action]),
      [
        [join(t.autoToday, 'android', 'app', 'build'), 'delete'],
        [join(t.autoToday, 'ios', 'build'), 'delete'],
      ],
    );
    assert.equal(items[0].saves.length, 1, 'the AAB moves first');
    apply(items, {log: () => undefined});
    assert.equal(
      existsSync(join(t.autoToday, 'android', 'app', 'build')),
      false,
    );
    assert.equal(
      existsSync(join(t.autoToday, 'node_modules')),
      true,
      'node_modules stays',
    );
    // Never the main checkout, never a path that is not a worktree.
    assert.equal(plan({...f.ctx, own: f.main})[0].action, 'keep');
    assert.equal(
      plan({...f.ctx, own: join(f.base, 'elsewhere')})[0].action,
      'keep',
    );
  } finally {
    f.cleanup();
  }
});

test('the command line refuses an unknown argument', () => {
  const r = spawnSync(process.execPath, [SCRIPT, '--purge-everything'], {
    encoding: 'utf8',
  });
  assert.equal(r.status, 2);
  assert.match(r.stderr, /usage/);
});
