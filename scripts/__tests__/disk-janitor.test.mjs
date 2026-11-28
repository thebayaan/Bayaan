#!/usr/bin/env node
// @ai
//
// scripts/__tests__/disk-janitor.test.mjs
// ---------------------------------------
// scripts/disk-janitor.mjs is the Disk Janitor of Graph v2. On 2026-11-26 the disk had
// 19 GB free and disk-purge.mjs freed 0.2 GB, because idle desktop sessions (`claude`,
// `zsh`, `sleep`) kept each tree. These tests check:
//   - the idle-process rule: an idle process does not keep build output; a build process
//     does; any process with a file open in the folder keeps the folder;
//   - the reaper: merged or closed + clean + on origin = remove; open, no PR, dirty,
//     unpushed, locked, a live session, a recent change, a nested tree = keep;
//   - the dry run deletes nothing, and the real run prints each removal and its reason
//     before it acts;
//   - the free-space number is the one of scripts/disk-floor.sh;
//   - the lock, the weekly owner-queue rule, the install script and the launcher.
//
// Run:  node --test scripts/__tests__/disk-janitor.test.mjs
//
// Each test makes a fake home in a new temporary folder (mkdtemp under os.tmpdir(), which
// is $TMPDIR, else /tmp: the Node form of `mktemp -d`). No test reads or changes a real
// checkout, a real LaunchAgent or the real home, and no test calls gh or launchctl.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {
  chmodSync,
  existsSync,
  lstatSync,
  lutimesSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  realpathSync,
  rmSync,
  symlinkSync,
  utimesSync,
  writeFileSync,
} from 'node:fs';
import {homedir, tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  FREE_COMMAND,
  JANITOR_DEFAULTS,
  askDecision,
  classifyProcess,
  decisionBody,
  derivedDataFolders,
  describeProcs,
  freeSpace,
  janitorPolicy,
  janitorRun,
  leftoverKind,
  parseDfAvailKb,
  parseStatusZ,
  parseWorktreeEntries,
  plan,
  onlyVersionStamps,
  processIndex,
  repoSlug,
  takeLock,
  WORKER_BRANCH,
} from '../disk-janitor.mjs';

const SCRIPTS = join(dirname(fileURLToPath(import.meta.url)), '..');
const REPO = join(SCRIPTS, '..');
const SCRIPT = join(SCRIPTS, 'disk-janitor.mjs');
const NOW = Date.now();
const OLD = NOW - 10 * 24 * 36e5;
const tmp = () => realpathSync(mkdtempSync(join(tmpdir(), 'disk-janitor-')));

function put(path, text = 'x\n') {
  mkdirSync(dirname(path), {recursive: true});
  writeFileSync(path, text);
}

/** Set the mtime of each entry under `dir` (children first) to `ms`. */
function ageAll(dir, ms) {
  const s = lstatSync(dir);
  if (s.isDirectory())
    for (const name of readdirSync(dir)) ageAll(join(dir, name), ms);
  if (s.isSymbolicLink()) lutimesSync(dir, ms / 1000, ms / 1000);
  else utimesSync(dir, ms / 1000, ms / 1000);
}

// --- the pure parts --------------------------------------------------------------------

test('classifyProcess: an idle session, a shell or sleep is idle; a build tool is a build', () => {
  for (const c of [
    'claude',
    'disclaimer',
    'zsh',
    '-zsh',
    'bash',
    'sleep',
    '/bin/sleep',
  ])
    assert.equal(classifyProcess(c), 'idle', c);
  assert.equal(
    classifyProcess('node', 'node /x/@anthropic-ai/claude-code/cli.js'),
    'idle',
    'the Claude CLI on node',
  );
  for (const c of [
    'java',
    'clang-18',
    'clang',
    'ninja',
    'aapt2',
    'xcodebuild',
    'cmake',
    'swift-frontend',
    '/usr/bin/xcrun',
  ])
    assert.equal(classifyProcess(c), 'build', c);
  assert.equal(
    classifyProcess('node', 'node node_modules/.bin/expo start'),
    'build',
  );
  assert.equal(classifyProcess('node', 'node /x/metro/src/cli.js'), 'build');
  assert.equal(
    classifyProcess('node', 'node scripts/owner-queue.mjs'),
    'other',
  );
  for (const c of ['adb', 'python3.12', 'uv', 'git'])
    assert.equal(classifyProcess(c), 'other', c);
});

test('processIndex: cwd and open files count; a list that is not complete fails closed', () => {
  const listing = [
    'p10',
    'cclaude',
    'fcwd',
    'n/t/a',
    'p11',
    'cjava',
    'ftxt',
    'n/t/b/android/.gradle/x.lock',
    'n*:8081',
    'p12',
    'cadb',
    'n/t/c/android/app/build/outputs/apk/x.apk',
  ].join('\n');
  const idx = processIndex({listing, args: new Map([[11, 'java -cp gradle']])});
  assert.deepEqual(
    idx.in('/t/a').map(p => [p.pid, p.cls]),
    [[10, 'idle']],
  );
  assert.deepEqual(
    idx.in('/t/b').map(p => p.cls),
    ['build'],
  );
  assert.deepEqual(
    idx.in('/t/c/android/app/build').map(p => p.comm),
    ['adb'],
  );
  assert.deepEqual(idx.in('/t/ab'), [], 'a prefix of a name is not a match');
  assert.deepEqual(idx.in('/t/zzz'), []);
  assert.equal(processIndex({listing, skipPids: [10]}).in('/t/a').length, 0);
  const closed = processIndex({listing: '', complete: false});
  assert.equal(closed.in('/anything')[0].cls, 'build', 'fail closed');
  assert.equal(
    describeProcs([
      {pid: 1, comm: 'zsh'},
      {pid: 2, comm: 'zsh'},
      {pid: 3, comm: 'claude'},
    ]),
    'zsh ×2 (pid 1, 2), claude (pid 3)',
  );
});

test('parseWorktreeEntries, parseStatusZ, leftoverKind and repoSlug', () => {
  const porcelain =
    'worktree /a/main\nHEAD 111\nbranch refs/heads/qariah-main\n\n' +
    'worktree /a/wt\nHEAD 222\ndetached\nlocked\n\n' +
    'worktree /a/wt2\nHEAD 333\nbranch refs/heads/qariah/x\nlocked agent at work\nprunable gitdir file points to non-existent location\n';
  assert.deepEqual(parseWorktreeEntries(porcelain), [
    {
      path: '/a/main',
      head: '111',
      branch: 'qariah-main',
      detached: false,
      locked: false,
      prunable: false,
    },
    {
      path: '/a/wt',
      head: '222',
      branch: null,
      detached: true,
      locked: true,
      prunable: false,
    },
    {
      path: '/a/wt2',
      head: '333',
      branch: 'qariah/x',
      detached: false,
      locked: true,
      prunable: true,
    },
  ]);
  const st = parseStatusZ(
    [
      ' M src/a.ts',
      'R  new.ts',
      'old.ts',
      '?? notes.txt',
      '!! node_modules',
      '!! ios/Pods/',
      '',
    ].join('\0'),
  );
  assert.deepEqual(st, {
    changed: ['src/a.ts', 'new.ts'],
    untracked: ['notes.txt'],
    ignored: ['node_modules', 'ios/Pods/'],
  });
  const has = rel => rel === '.env.local';
  for (const rel of [
    'node_modules',
    'ios/Pods/',
    'android/app/build/',
    'android/app/.cxx/',
    'android/.gradle/',
    '.expo/',
    'modules/bayaan-car/android/build/',
    'modules/bayaan-widgets/android/src/main/assets/fonts/',
    '.claude/.run-state/',
    '.DS_Store',
    'src/.DS_Store',
  ])
    assert.ok(leftoverKind(rel, {mainHas: has}), rel);
  assert.equal(
    leftoverKind('.env.local', {mainHas: has}),
    'a copy of a local file of the main checkout',
  );
  assert.equal(
    leftoverKind('ios/.xcode.env.local', {mainHas: has}),
    null,
    'the main checkout has no such file',
  );
  assert.equal(
    leftoverKind('build/', {mainHas: has}),
    null,
    'build/ at the top holds records',
  );
  assert.equal(leftoverKind('notes.txt', {mainHas: has}), null);
  assert.equal(
    leftoverKind('.claude/worktrees/', {isEmpty: () => false}),
    null,
  );
  assert.equal(
    leftoverKind('.claude/worktrees/', {isEmpty: () => true}),
    'an empty folder',
  );
  assert.equal(
    repoSlug('git@github.com:omar-zarka/qariah-v2.git'),
    'omar-zarka/qariah-v2',
  );
  assert.equal(
    repoSlug('https://github.com/omar-zarka/qariah-v2'),
    'omar-zarka/qariah-v2',
  );
  assert.equal(repoSlug('https://example.com/x/y.git'), null);
});

test('janitorPolicy: the policy file has a valid janitor block above the build floor', () => {
  const text = readFileSync(
    join(REPO, 'docs', 'operations', 'auto-sprint-policy.json'),
    'utf8',
  );
  const {janitor, floors, problems} = janitorPolicy(text);
  assert.deepEqual(problems, []);
  assert.ok(
    janitor.lowWaterGB > floors.build,
    `${janitor.lowWaterGB} > ${floors.build}`,
  );
  for (const k of Object.keys(JANITOR_DEFAULTS)) assert.ok(janitor[k] > 0, k);
  const bad = janitorPolicy(
    JSON.stringify({janitor: {lowWaterGB: 'x'}, runLimits: {}}),
  );
  assert.equal(bad.janitor.lowWaterGB, JANITOR_DEFAULTS.lowWaterGB);
  assert.ok(
    bad.problems.some(p => /lowWaterGB is not a positive number/.test(p)),
  );
  assert.ok(janitorPolicy('{nope').problems[0].includes('does not parse'));
});

// --- the free-space number --------------------------------------------------------------

test('the free-space number: one command for the janitor and every shell reader', () => {
  const df =
    'Filesystem   1024-blocks      Used Available Capacity iused ifree %iused  Mounted on\n' +
    '/dev/disk3s5   482797652 423096556  21478604    96% 4059893 214786040    2%   /System/Volumes/Data\n';
  assert.equal(parseDfAvailKb(df), 21478604);
  assert.deepEqual(
    freeSpace('/h', () => df),
    {kb: 21478604, gb: 20},
  );
  assert.equal(
    freeSpace('/h', () => 'garbage'),
    null,
  );
  // Each shell reader uses the same command: df -k "$HOME", the 4th column, int GiB.
  for (const s of ['disk-floor.sh', 'run-start.sh', 'run-end.sh']) {
    const text = readFileSync(join(SCRIPTS, s), 'utf8');
    assert.ok(
      text.includes(
        `${FREE_COMMAND} 2>/dev/null | awk 'NR==2 {print int($4 / 1024 / 1024)}'`,
      ),
      `${s} measures free space with ${FREE_COMMAND}`,
    );
  }
  // On this machine the janitor and the shell command give the same number.
  const sh = spawnSync(
    'bash',
    [
      '-c',
      `${FREE_COMMAND} 2>/dev/null | awk 'NR==2 {print int($4 / 1024 / 1024)}'`,
    ],
    {encoding: 'utf8'},
  );
  const mine = freeSpace(homedir());
  assert.ok(mine, 'df works');
  assert.ok(
    Math.abs(Number(sh.stdout.trim()) - mine.gb) <= 1,
    `${sh.stdout} vs ${mine.gb}`,
  );
});

// --- the lock ---------------------------------------------------------------------------

test('takeLock: a second run waits; the lock of a process that is gone is taken over', () => {
  const base = tmp();
  try {
    const dir = join(base, 'state', 'run.lock');
    const a = takeLock(dir, {pid: 111, alive: () => true});
    assert.equal(a.ok, true);
    const b = takeLock(dir, {pid: 222, alive: () => true});
    assert.deepEqual(b, {ok: false, holder: 111});
    const c = takeLock(dir, {pid: 333, alive: pid => pid !== 111});
    assert.equal(c.ok, true, 'pid 111 is gone');
    assert.equal(readFileSync(join(dir, 'pid'), 'utf8').trim(), '333');
    const d = takeLock(dir, {pid: 444, alive: () => true, now: NOW + 7 * 36e5});
    assert.equal(d.ok, true, 'a lock older than 6 h is stale');
    d.release();
    assert.equal(existsSync(dir), false);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

// --- the fake home ----------------------------------------------------------------------

/** A fake home with an origin, a main checkout, worktrees, releases and DerivedData. */
function fixture() {
  const base = tmp();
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
    'node_modules\nios/Pods/\nandroid/app/build/\nandroid/app/.cxx/\nandroid/build/\nios/build/\n.claude/worktrees/\n.env.local\nbuild/\n',
  );
  put(join(main, 'package.json'), '{}\n');
  put(join(main, 'src', 'a.ts'), 'export {};\n');
  put(join(main, 'android', 'app', 'build.gradle'), 'versionCode 1\n');
  g(main, 'add', '.');
  g(main, 'commit', '-q', '-m', 'init');
  g(main, 'push', '-q', 'origin', 'HEAD:main');
  put(join(main, '.env.local'), 'A=1\n');
  put(join(main, 'android', 'app', 'build', 'x.o')); // the main checkout's own output
  const shared = join(base, 'shared-node_modules');
  put(join(shared, 'pkg', 'index.js'));

  const t = {};
  const add = (name, branch, {push = true, dir = null} = {}) => {
    const path = dir || join(main, '.claude', 'worktrees', name);
    g(main, 'worktree', 'add', '-q', '-b', branch, path);
    g(path, 'config', 'user.email', 't@example.com');
    g(path, 'config', 'user.name', 'T');
    if (push) g(path, 'push', '-q', '-u', 'origin', `${branch}:${branch}`);
    t[name] = path;
    return path;
  };
  const commit = (path, msg) => {
    put(join(path, 'src', `${msg}.ts`), `// ${msg}\n`);
    g(path, 'add', '.');
    g(path, 'commit', '-q', '-m', msg);
  };
  const sym = join(
    'android',
    'app',
    'build',
    'outputs',
    'native-debug-symbols',
    'release',
  );

  // 1a candidates.
  add('merged', 'w/merged');
  symlinkSync(shared, join(t.merged, 'node_modules')); // must survive the removal
  put(
    join(
      t.merged,
      'android',
      'app',
      'build',
      'outputs',
      'apk',
      'debug',
      'a.apk',
    ),
  );
  put(join(t.merged, sym, 'native-debug-symbols.zip'), 'sym-merged\n');
  put(join(t.merged, '.env.local'), 'A=1\n'); // a copy of the main checkout's file
  add('closed', 'w/closed');
  add('open', 'w/open');
  add('nopr', 'w/nopr');
  add('dirty', 'w/dirty');
  put(join(t.dirty, 'src', 'a.ts'), 'export const changed = 1;\n');
  add('untracked', 'w/untracked');
  put(join(t.untracked, 'notes.txt'), 'my notes\n');
  add('records', 'w/records');
  put(join(t.records, 'build', 'last-beta-build.json'), '{}\n'); // ignored, not regenerable
  add('unpushed', 'w/unpushed');
  commit(t.unpushed, 'local-only');
  add('prhead', 'w/prhead');
  commit(t.prhead, 'pr-head');
  t.prheadOid = g(t.prhead, 'rev-parse', 'HEAD').trim();
  add('locked', 'w/locked');
  g(main, 'worktree', 'lock', '--reason', 'an agent works here', t.locked);
  add('live', 'w/live');
  add('recent', 'w/recent');
  add('session', 'w/session');
  add('parent', 'w/parent');
  add('child', 'w/child', {
    push: false,
    dir: join(t.parent, '.claude', 'worktrees', 'child'),
  });
  add('ghfails', 'w/ghfails');
  add('detached', 'w/detached-src');
  g(t.detached, 'checkout', '-q', '--detach');

  // 1b candidates.
  add('idle', 'w/idle'); // only an idle claude: its output goes
  put(join(t.idle, sym, 'native-debug-symbols.zip'), 'sym-idle\n');
  put(join(t.idle, 'android', 'app', '.cxx', 'x.o'));
  put(join(t.idle, 'modules', 'bayaan-car', 'android', 'build', 'y.o'));
  add('building', 'w/building'); // a java process holds a lock file: it stays
  put(join(t.building, 'android', 'app', 'build', 'z.o'));
  put(join(t.building, 'android', '.gradle', 'x.lock'));
  add('openfile', 'w/openfile'); // adb has a file of the output open: that folder stays
  put(join(t.openfile, 'android', 'app', 'build', 'outputs', 'apk', 'x.apk'));
  put(join(t.openfile, 'ios', 'build', 'b.o'));
  add('fresh', 'w/fresh'); // the output changed 10 minutes ago: it stays
  put(join(t.fresh, 'android', 'app', 'build', 'f.o'));

  // DerivedData: of a gone tree, of the main checkout, of the idle tree, of another app.
  const dd = join(home, 'Library', 'Developer', 'Xcode', 'DerivedData');
  const ddPut = (name, ws) => {
    put(
      join(dd, name, 'info.plist'),
      `<plist><dict><key>WorkspacePath</key><string>${ws}</string></dict></plist>\n`,
    );
    put(join(dd, name, 'Build', 'x.o'));
  };
  ddPut(
    'Qariah-gone',
    join(
      home,
      'claude',
      'qariah-v2-auto-2026-11-24',
      'ios',
      'Qariah.xcworkspace',
    ),
  );
  ddPut('Qariah-main', join(main, 'ios', 'Qariah.xcworkspace'));
  ddPut('Qariah-idle', join(t.idle, 'ios', 'Qariah.xcworkspace'));
  ddPut('Other-app', join(base, 'other', 'Other.xcworkspace'));
  put(join(dd, 'ModuleCache.noindex', 'm.pcm'));

  // Everything is 10 days old, but the two recent cases.
  for (const p of [main, join(main, '.git', 'worktrees'), dd, shared])
    ageAll(p, OLD);
  for (const name of Object.keys(t))
    if (typeof t[name] === 'string' && existsSync(t[name]))
      ageAll(t[name], OLD);
  utimesSync(
    join(t.recent, 'src', 'a.ts'),
    (NOW - 36e5) / 1000,
    (NOW - 36e5) / 1000,
  );
  utimesSync(
    join(t.fresh, 'android', 'app', 'build', 'f.o'),
    (NOW - 6e5) / 1000,
    (NOW - 6e5) / 1000,
  );

  const listing = [
    'p100',
    'cclaude',
    'fcwd',
    `n${t.live}`,
    'p101',
    'cclaude',
    'fcwd',
    `n${t.idle}`,
    'p102',
    'czsh',
    'fcwd',
    `n${t.idle}`,
    'p200',
    'cjava',
    `n${join(t.building, 'android', '.gradle', 'x.lock')}`,
    'p300',
    'cadb',
    'fcwd',
    `n${t.openfile}`,
    `n${join(
      t.openfile,
      'android',
      'app',
      'build',
      'outputs',
      'apk',
      'x.apk',
    )}`,
  ].join('\n');
  const prs = {
    'w/merged': [{number: 11, state: 'MERGED', headRefOid: 'aaa'}],
    'w/closed': [{number: 12, state: 'CLOSED', headRefOid: 'bbb'}],
    'w/open': [{number: 13, state: 'OPEN', headRefOid: 'ccc'}],
    'w/dirty': [{number: 14, state: 'MERGED'}],
    'w/untracked': [{number: 15, state: 'MERGED'}],
    'w/records': [{number: 16, state: 'MERGED'}],
    'w/unpushed': [{number: 17, state: 'MERGED', headRefOid: 'not-the-head'}],
    'w/prhead': [{number: 18, state: 'MERGED', headRefOid: t.prheadOid}],
    'w/locked': [{number: 19, state: 'MERGED'}],
    'w/live': [{number: 20, state: 'MERGED'}],
    'w/recent': [{number: 21, state: 'MERGED'}],
    'w/session': [{number: 22, state: 'MERGED'}],
    'w/parent': [{number: 23, state: 'MERGED'}],
    'w/idle': [{number: 24, state: 'OPEN'}],
    'w/building': [{number: 25, state: 'OPEN'}],
    'w/openfile': [{number: 26, state: 'OPEN'}],
    'w/fresh': [{number: 27, state: 'OPEN'}],
  };
  const releasesDir = join(home, 'qariah-releases');
  const state = {asked: null, filed: []};
  const deps = {
    free: () => ({kb: 20 * 1024 * 1024, gb: 20}),
    worktrees: () =>
      parseWorktreeEntries(g(main, 'worktree', 'list', '--porcelain')),
    procs: () => processIndex({listing}),
    git: (root, args) => g(root, '--no-optional-locks', ...args),
    sessions: () => [
      {paths: [t.session], lastActivityAt: NOW - 2 * 36e5, isArchived: false},
      {paths: [t.closed], lastActivityAt: NOW - 1 * 36e5, isArchived: true},
    ],
    prs: b => {
      if (b === 'w/ghfails') throw new Error('gh: not authenticated');
      return prs[b] || [];
    },
    du: () => 1024 ** 3,
    xcodebuildRuns: () => false,
    workspacePath: file =>
      (/<key>WorkspacePath<\/key><string>([^<]*)</.exec(
        readFileSync(file, 'utf8'),
      ) || [])[1],
    simctl: () => {
      throw new Error('no simctl in the test');
    },
    swBuild: () => '00A000',
    removeWorktree: p => g(main, 'worktree', 'remove', p),
    readState: () => state.asked,
    writeState: s => {
      state.asked = s;
    },
    ask: f => {
      state.filed.push(f);
      return {ok: true, issue: '#999'};
    },
  };
  const paths = {
    home,
    main,
    tasksTree: join(home, 'claude', '.qariah-tasks'),
    self: join(base, 'runner'),
    releasesDir,
    derivedDataRoots: [dd],
    userTemp: join(base, 'T'),
  };
  return {
    base,
    home,
    main,
    origin,
    t,
    g,
    dd,
    deps,
    paths,
    state,
    releasesDir,
    shared,
  };
}

const planOf = f =>
  plan({
    now: NOW,
    ...f.paths,
    worktrees: f.deps.worktrees(),
    policy: JANITOR_DEFAULTS,
    deps: {...f.deps, procs: f.deps.procs()},
  });

const keepReason = (p, path) =>
  (p.keep.find(k => k.path === path) || {}).reason || '';

test('the reaper: merged or closed + clean + on origin = remove; every other case stays', () => {
  const f = fixture();
  try {
    const p = planOf(f);
    const reaped = p.reap.map(r => r.path).sort();
    assert.deepEqual(reaped, [f.t.closed, f.t.merged, f.t.prhead].sort());
    const m = p.reap.find(r => r.path === f.t.merged);
    assert.match(
      m.reason,
      /PR #11 is MERGED; the tree is clean; every commit is on origin/,
    );
    assert.deepEqual(m.symlinks, [join(f.t.merged, 'node_modules')]);
    assert.equal(
      m.outputs[0].saves.length,
      1,
      'the native debug symbols are saved first',
    );
    assert.match(
      p.reap.find(r => r.path === f.t.prhead).reason,
      /HEAD is the head of PR #18 \(origin keeps refs\/pull\/18\/head\)/,
    );
    const r = path => keepReason(p, path);
    assert.match(r(f.t.open), /PR #13 is open/);
    assert.match(r(f.t.nopr), /no pull request has the head branch w\/nopr/);
    assert.match(
      r(f.t.dirty),
      /git shows 1 tracked change\(s\) \(src\/a\.ts\)/,
    );
    assert.match(r(f.t.untracked), /not regenerable: notes\.txt/);
    assert.match(r(f.t.records), /not regenerable: build/);
    assert.match(r(f.t.unpushed), /1 commit\(s\) are not on origin/);
    assert.match(r(f.t.locked), /locked/);
    assert.match(
      r(f.t.live),
      /claude \(pid 100\); a live claude session can resume/,
    );
    assert.match(
      r(f.t.recent),
      /a file changed 1 h ago \(src\/a\.ts\); the reaper waits 24 h/,
    );
    assert.match(r(f.t.session), /a desktop-app session used it 2 h ago/);
    assert.match(r(f.t.parent), /the worktree .*child is inside it/);
    assert.match(
      r(f.t.ghfails),
      /gh cannot read the pull requests \(gh: not authenticated\)/,
    );
    assert.match(r(f.t.detached), /a detached HEAD/);
    assert.match(r(f.main), /the main checkout/);
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

test('the purge: an idle session does not keep build output; a build process does', () => {
  const f = fixture();
  try {
    const p = planOf(f);
    const del = p.purge.map(x => x.path);
    // The idle tree (an idle claude and a zsh): each output folder goes, symbols saved.
    for (const rel of [
      'android/app/build',
      'android/app/.cxx',
      'modules/bayaan-car/android/build',
    ])
      assert.ok(del.includes(join(f.t.idle, rel)), rel);
    const idleBuild = p.purge.find(
      x => x.path === join(f.t.idle, 'android/app/build'),
    );
    assert.match(
      idleBuild.reason,
      /no build process is in the tree \(only claude \(pid 101\), zsh \(pid 102\)\)/,
    );
    assert.equal(idleBuild.saves.length, 1);
    assert.match(
      idleBuild.saves[0].to,
      /qariah-releases\/saved-builds\/idle\/.*native-debug-symbols\.zip$/,
    );
    // A java process with an open file in the tree keeps all its output.
    assert.match(
      keepReason(p, join(f.t.building, 'android/app/build')),
      /a build process has its cwd or an open file in it: java \(pid 200\)/,
    );
    // adb (not a build) has its cwd in the tree: the tree is open to the purge, but the
    // folder where adb holds a file stays.
    assert.match(
      keepReason(p, join(f.t.openfile, 'android/app/build')),
      /a process has its cwd or an open file in it: adb \(pid 300\)/,
    );
    assert.ok(del.includes(join(f.t.openfile, 'ios/build')));
    assert.match(
      keepReason(p, join(f.t.fresh, 'android/app/build')),
      /changed 10 min ago; the rule waits 60 min/,
    );
    assert.match(
      keepReason(p, join(f.main, 'android/app/build')),
      /the main checkout/,
    );
    // DerivedData: a gone tree and the idle tree go; the main checkout's stays; another
    // app's folder is not a candidate.
    assert.ok(del.includes(join(f.dd, 'Qariah-gone')));
    assert.ok(del.includes(join(f.dd, 'Qariah-idle')));
    assert.match(keepReason(p, join(f.dd, 'Qariah-main')), /the main checkout/);
    assert.equal(
      p.purge.some(x => x.path.includes('Other-app')),
      false,
    );
    assert.equal(
      p.purge.some(x => x.path.includes('ModuleCache')),
      false,
    );
    // A tree that the reaper removes is not purged twice.
    assert.equal(
      del.some(x => x.startsWith(`${f.t.merged}/`)),
      false,
    );
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

test('the purge keeps all DerivedData while an xcodebuild runs', () => {
  const f = fixture();
  try {
    f.deps.xcodebuildRuns = () => true;
    const p = planOf(f);
    assert.equal(
      p.purge.some(x => x.path.startsWith(f.dd)),
      false,
    );
    assert.match(
      keepReason(p, join(f.dd, 'Qariah-gone')),
      /an xcodebuild runs/,
    );
    assert.deepEqual(
      derivedDataFolders([f.dd], f.deps.workspacePath).map(d =>
        d.path.split('/').pop(),
      ),
      ['Qariah-gone', 'Qariah-idle', 'Qariah-main'],
    );
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

test('the dry run deletes nothing and files nothing', () => {
  const f = fixture();
  try {
    const lines = [];
    const r = janitorRun({
      dryRun: true,
      paths: f.paths,
      policy: JANITOR_DEFAULTS,
      floors: {build: 28},
      deps: f.deps,
      log: l => lines.push(l),
      now: NOW,
    });
    for (const name of ['merged', 'closed', 'prhead', 'idle'])
      assert.ok(existsSync(f.t[name]), `${name} is still there`);
    assert.ok(existsSync(join(f.t.idle, 'android', 'app', 'build')));
    assert.ok(existsSync(join(f.dd, 'Qariah-gone')));
    assert.equal(f.state.filed.length, 0);
    const text = lines.join('\n');
    assert.match(text, /DRY RUN: it deletes nothing and files nothing/);
    assert.match(
      text,
      new RegExp(
        `would remove the worktree ${f.t.merged} .* — why: PR #11 is MERGED`,
      ),
    );
    assert.match(
      text,
      /first, would remove the symlink .*merged\/node_modules \(its target stays\)/,
    );
    assert.match(
      text,
      new RegExp(
        `would delete ${f.t.idle}/android/app/build .* — why: build output`,
      ),
    );
    assert.match(text, /no owner-queue item: a dry run files nothing/);
    assert.equal(r.reap.length, 3);
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

test('the real run: it prints each removal and why first, then removes; the rest stays', () => {
  const f = fixture();
  try {
    const lines = [];
    const r = janitorRun({
      dryRun: false,
      noAsk: true,
      paths: f.paths,
      policy: JANITOR_DEFAULTS,
      floors: {build: 28},
      deps: f.deps,
      log: l => lines.push(l),
      now: NOW,
    });
    const listed = f.deps.worktrees().map(w => w.path);
    for (const name of ['merged', 'closed', 'prhead']) {
      assert.equal(existsSync(f.t[name]), false, `${name} is removed`);
      assert.equal(listed.includes(f.t[name]), false);
    }
    for (const name of [
      'open',
      'dirty',
      'untracked',
      'unpushed',
      'locked',
      'live',
      'recent',
      'session',
      'parent',
      'child',
    ])
      assert.ok(existsSync(f.t[name]), `${name} stays`);
    // The branch stays, the symlink target stays, the symbols are saved.
    assert.match(f.g(f.main, 'branch', '--list', 'w/merged'), /w\/merged/);
    assert.ok(
      existsSync(join(f.shared, 'pkg', 'index.js')),
      'git did not follow the symlink',
    );
    const saved = join(f.releasesDir, 'saved-builds', 'merged');
    assert.ok(existsSync(saved), 'the symbols of the reaped tree are saved');
    // The purge.
    assert.equal(existsSync(join(f.t.idle, 'android', 'app', 'build')), false);
    assert.ok(existsSync(join(f.t.idle, 'src', 'a.ts')), 'the source stays');
    assert.ok(existsSync(join(f.t.building, 'android', 'app', 'build')));
    assert.ok(existsSync(join(f.t.openfile, 'android', 'app', 'build')));
    assert.equal(existsSync(join(f.t.openfile, 'ios', 'build')), false);
    assert.equal(existsSync(join(f.dd, 'Qariah-gone')), false);
    assert.ok(existsSync(join(f.dd, 'Qariah-main')));
    // Each removal line comes before the line that says it is done.
    const i = lines.findIndex(l =>
      l.includes(`removing the worktree ${f.t.merged}`),
    );
    const j = lines.findIndex(l => l.includes(`removed ${f.t.merged}`));
    assert.ok(i >= 0 && j > i, 'the "removing … why" line comes first');
    assert.match(lines[i], /— why: PR #11 is MERGED/);
    const k = lines.findIndex(l =>
      l.includes(`deleting ${f.t.idle}/android/app/build`),
    );
    assert.ok(k >= 0 && /— why: build output/.test(lines[k]));
    assert.equal(r.reap.length, 3);
    assert.equal(r.ask.why, '--no-ask');
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

test('the real run keeps a tree when a process starts in it after the plan', () => {
  const f = fixture();
  try {
    let calls = 0;
    const late = processIndex({listing: `p500\ncclaude\nfcwd\nn${f.t.merged}`});
    const first = f.deps.procs;
    f.deps.procs = () => (calls++ === 0 ? first() : late);
    const lines = [];
    janitorRun({
      dryRun: false,
      noAsk: true,
      paths: f.paths,
      policy: JANITOR_DEFAULTS,
      deps: f.deps,
      log: l => lines.push(l),
      now: NOW,
    });
    assert.ok(existsSync(f.t.merged));
    assert.ok(
      lines.some(l =>
        /kept it: a process is in it now: claude \(pid 500\)/.test(l),
      ),
    );
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

// --- the report and the owner-queue item -----------------------------------------------

test('askDecision: at most once a week, only below the low-water mark, never in a dry run', () => {
  const items = [
    {label: 'x', path: '/p', bytes: 5 * 1024 ** 3, command: 'c', why: 'w'},
  ];
  const pol = JANITOR_DEFAULTS;
  const low = {gb: 20};
  assert.equal(
    askDecision({items, free: low, policy: pol, state: null, now: NOW}).ask,
    true,
  );
  assert.equal(
    askDecision({
      items,
      free: low,
      policy: pol,
      state: null,
      now: NOW,
      dryRun: true,
    }).ask,
    false,
  );
  assert.equal(
    askDecision({
      items,
      free: low,
      policy: pol,
      state: null,
      now: NOW,
      noAsk: true,
    }).ask,
    false,
  );
  assert.equal(
    askDecision({items, free: {gb: 45}, policy: pol, state: null, now: NOW})
      .ask,
    false,
  );
  const recent = {
    askedAt: new Date(NOW - 2 * 864e5).toISOString(),
    issue: '#5',
  };
  const d = askDecision({
    items,
    free: low,
    policy: pol,
    state: recent,
    now: NOW,
  });
  assert.equal(d.ask, false);
  assert.match(d.why, /\(#5\); it asks at most once in 7 d/);
  const old = {askedAt: new Date(NOW - 8 * 864e5).toISOString()};
  assert.equal(
    askDecision({items, free: low, policy: pol, state: old, now: NOW}).ask,
    true,
  );
  const small = [{...items[0], bytes: 1024}];
  assert.equal(
    askDecision({items: small, free: low, policy: pol, state: null, now: NOW})
      .ask,
    false,
  );
});

test('decisionBody: each candidate with its size and command, and no home folder in it', () => {
  const home = '/h/someone';
  const body = decisionBody({
    items: [
      {
        label: 'the iOS 18.6 simulator runtime',
        path: '/System/Library/AssetsV2/x.asset',
        bytes: 12 * 1024 ** 3,
        command: 'xcrun simctl runtime delete ABC',
        why: 'no device uses it',
      },
      {
        label: 'the Jest cache',
        path: `${home}/Library/Caches/jest | x`,
        bytes: 3 * 1024 ** 3,
        command: 'rm -rf "$HOME/Library/Caches/jest"',
        why: 'a cache',
      },
    ],
    free: {gb: 20},
    policy: JANITOR_DEFAULTS,
    floors: {build: 28},
    home,
    at: '2026-11-26T16:00:00Z',
  });
  assert.match(
    body,
    /\| 1 \| the iOS 18\.6 simulator runtime .* \| 12\.0 GB \| `xcrun simctl runtime delete ABC` \|/,
  );
  assert.match(
    body,
    /\| 2 \| the Jest cache \(`~\/Library\/Caches\/jest \\\| x`\)/,
  );
  assert.match(body, /Together: 15\.0 GB/);
  assert.match(body, /a build needs 28 GB/);
  assert.equal(body.includes(home), false);
});

test('a real run below the low-water mark files one item, then waits a week', () => {
  const f = fixture();
  try {
    // One candidate that the fake home holds: Xcode's module cache (du is 1 GB here).
    const run = () =>
      janitorRun({
        dryRun: false,
        paths: f.paths,
        policy: JANITOR_DEFAULTS,
        floors: {build: 28},
        deps: f.deps,
        log: () => undefined,
        now: NOW,
      });
    const r1 = run();
    assert.equal(r1.ask.filed, true, JSON.stringify(r1.ask));
    assert.equal(f.state.filed.length, 1);
    assert.match(
      f.state.filed[0].title,
      /^Disk: 1 deletes for the owner to choose/,
    );
    assert.match(f.state.filed[0].body, /ModuleCache\.noindex/);
    const r2 = run();
    assert.equal(r2.ask.filed, false);
    assert.match(r2.ask.why, /at most once in 7 d/);
    assert.equal(f.state.filed.length, 1);
    assert.ok(r1.notes.some(n => /simulator runtime probe failed/.test(n)));
    assert.ok(
      existsSync(join(f.dd, 'ModuleCache.noindex')),
      'a report item is never deleted',
    );
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

// --- the command line -------------------------------------------------------------------

test('the command line: a usage error exits 2; --if-below=0 does nothing', () => {
  const base = tmp();
  try {
    const env = {...process.env, QARIAH_JANITOR_STATE_DIR: join(base, 'state')};
    const bad = spawnSync(process.execPath, [SCRIPT, '--force'], {
      encoding: 'utf8',
      env,
    });
    assert.equal(bad.status, 2);
    assert.match(bad.stderr, /usage: node scripts\/disk-janitor\.mjs/);
    const bad2 = spawnSync(process.execPath, [SCRIPT, '--if-below=x'], {
      encoding: 'utf8',
      env,
    });
    assert.equal(bad2.status, 2);
    const ok = spawnSync(
      process.execPath,
      [SCRIPT, '--if-below=0', '--dry-run'],
      {encoding: 'utf8', env},
    );
    assert.equal(ok.status, 0, ok.stderr);
    assert.match(ok.stdout, /GB free is not below 0 GB: nothing to do/);
    assert.equal(
      existsSync(join(base, 'state', 'run.lock')),
      false,
      'the lock is released',
    );
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

// --- the LaunchAgent --------------------------------------------------------------------

function installEnv(base, tasks) {
  return {
    ...process.env,
    HOME: join(base, 'home'),
    QARIAH_LAUNCH_AGENTS_DIR: join(base, 'agents'),
    QARIAH_JANITOR_STATE_DIR: join(base, 'state'),
    QARIAH_JANITOR_LOG: join(base, 'logs', 'janitor.log'),
    QARIAH_TASKS_TREE: tasks,
  };
}

test('install-disk-janitor.sh: a valid plist from the task tree, idempotent, --uninstall', () => {
  const base = tmp();
  try {
    const tasks = join(base, 'tasks');
    mkdirSync(tasks, {recursive: true});
    const env = installEnv(base, tasks);
    const sh = join(SCRIPTS, 'install-disk-janitor.sh');
    for (let i = 0; i < 2; i++) {
      const r = spawnSync('bash', [sh, '--no-load'], {encoding: 'utf8', env});
      assert.equal(r.status, 0, r.stdout + r.stderr);
    }
    const plist = join(base, 'agents', 'org.qariah.disk-janitor.plist');
    // plutil exists only on macOS; the Linux CI runner checks the text below only.
    if (process.platform === 'darwin')
      assert.equal(spawnSync('plutil', ['-lint', plist]).status, 0);
    const text = readFileSync(plist, 'utf8');
    assert.match(text, /<key>StartInterval<\/key>\s*<integer>1800<\/integer>/);
    assert.match(
      text,
      new RegExp(`<string>${join(base, 'state', 'launch.sh')}</string>`),
    );
    assert.match(
      text,
      new RegExp(`<key>QARIAH_TASKS_TREE</key>\\s*<string>${tasks}</string>`),
    );
    assert.match(text, /<key>RunAtLoad<\/key>\s*<false\/>/);
    assert.equal(/@[A-Z_]+@/.test(text), false, 'each field is filled');
    assert.ok(existsSync(join(base, 'state', 'launch.sh')));
    const u = spawnSync('bash', [sh, '--uninstall', '--no-load'], {
      encoding: 'utf8',
      env,
    });
    assert.equal(u.status, 0, u.stderr);
    assert.equal(existsSync(plist), false);
    assert.equal(existsSync(join(base, 'state', 'launch.sh')), false);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

test('install-disk-janitor.sh refuses a task tree in the main checkout', () => {
  const base = tmp();
  try {
    const common = execFileSync(
      'git',
      ['-C', REPO, 'rev-parse', '--path-format=absolute', '--git-common-dir'],
      {
        encoding: 'utf8',
      },
    ).trim();
    const env = installEnv(base, join(dirname(common), 'scripts'));
    const r = spawnSync(
      'bash',
      [join(SCRIPTS, 'install-disk-janitor.sh'), '--no-load'],
      {encoding: 'utf8', env},
    );
    assert.equal(r.status, 1);
    assert.match(
      r.stderr,
      /REFUSED: the task tree .* is the main checkout or inside it/,
    );
    assert.equal(
      existsSync(join(base, 'agents', 'org.qariah.disk-janitor.plist')),
      false,
    );
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

test('the launcher: one line when the task tree has no janitor; else it runs it with --if-below', () => {
  const base = tmp();
  try {
    const tasks = join(base, 'tasks');
    mkdirSync(tasks, {recursive: true});
    const env = {
      ...installEnv(base, tasks),
      QARIAH_JANITOR_NODE: process.execPath,
    };
    const launcher = join(SCRIPTS, 'disk-janitor-launch.sh');
    const log = join(base, 'logs', 'janitor.log');
    let r = spawnSync('bash', [launcher], {encoding: 'utf8', env});
    assert.equal(r.status, 0);
    assert.match(
      readFileSync(log, 'utf8'),
      /has no scripts\/disk-janitor\.mjs yet; nothing to do/,
    );
    put(
      join(tasks, 'scripts', 'disk-janitor.mjs'),
      "console.log('fake janitor ' + process.argv.slice(2).join(' ') + ' in ' + process.cwd());\nprocess.exit(3);\n",
    );
    r = spawnSync('bash', [launcher], {encoding: 'utf8', env});
    assert.equal(r.status, 0, 'the launcher exits 0 when the janitor fails');
    const text = readFileSync(log, 'utf8');
    assert.match(
      text,
      new RegExp(`fake janitor --if-below in ${realpathSync(tasks)}`),
    );
    assert.match(text, /the janitor exited 3/);
    // A log bigger than 5 MB moves to <log>.1 first.
    writeFileSync(log, 'x'.repeat(5 * 1024 * 1024 + 10));
    chmodSync(log, 0o644);
    spawnSync('bash', [launcher], {encoding: 'utf8', env});
    assert.ok(existsSync(`${log}.1`));
    assert.ok(readFileSync(log, 'utf8').length < 1000);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

// The release-train trees (2026-11-27, #1197): a train tree has no pull request when the
// train adopted no change set, and its archive leaves version stamps in it.
test('the reaper takes a landed train tree after 20 h; every other train tree stays', () => {
  const f = fixture();
  try {
    const {g, main} = f;
    const tree = (branch, {commit = false, stamp = true} = {}) => {
      const path = join(
        f.base,
        'home',
        'claude',
        `qariah-v2-${branch.replace('/', '-')}`,
      );
      g(main, 'worktree', 'add', '-q', '-b', branch, path);
      g(path, 'config', 'user.email', 't@example.com');
      g(path, 'config', 'user.name', 'T');
      if (commit) {
        put(join(path, 'src', `${branch.replace('/', '-')}.ts`), '// c\n');
        g(path, 'add', '.');
        g(path, 'commit', '-q', '-m', branch);
      }
      g(path, 'push', '-q', '-u', 'origin', `${branch}:${branch}`);
      if (stamp)
        put(join(path, 'android', 'app', 'build.gradle'), 'versionCode 5140\n');
      return path;
    };
    // qariah-main on origin = the main checkout's head.
    g(main, 'push', '-q', 'origin', 'HEAD:qariah-main');
    g(main, 'fetch', '-q', 'origin');
    const onMain = tree('train/2026-11-25');
    const green = tree('train/2026-11-24', {commit: true});
    g(green, 'tag', 'train-green/2026-11-24');
    const notLanded = tree('train/2026-11-23', {commit: true});
    const dirty = tree('train/2026-11-22');
    put(join(dirty, 'src', 'a.ts'), 'export const changed = 1;\n');
    const moreThanStamp = tree('train/2026-11-21', {stamp: false});
    put(
      join(moreThanStamp, 'android', 'app', 'build.gradle'),
      'versionCode 5140\napply plugin: "x"\n',
    );
    const recent = tree('train/2026-11-20');
    const age = (p, ms) => {
      ageAll(p, ms);
      ageAll(join(main, '.git', 'worktrees', p.split('/').pop()), ms);
    };
    for (const p of [onMain, green, notLanded, dirty, moreThanStamp])
      age(p, NOW - 21 * 36e5);
    age(recent, NOW - 10 * 36e5);
    const p = planOf(f);
    const reaped = p.reap.map(r => r.path);
    assert.ok(
      reaped.includes(onMain),
      'a train tree on origin/qariah-main goes',
    );
    assert.ok(reaped.includes(green), 'a train-green tree goes');
    assert.match(
      p.reap.find(r => r.path === onMain).reason,
      /a release-train tree; HEAD is on origin\/qariah-main/,
    );
    assert.match(
      p.reap.find(r => r.path === green).reason,
      /HEAD is tagged train-green\/2026-11-24/,
    );
    const r = path => keepReason(p, path);
    assert.match(
      r(notLanded),
      /no pull request has the head branch train\/2026-11-23/,
    );
    assert.match(r(dirty), /tracked change\(s\) \(src\/a\.ts\)/);
    assert.match(
      r(moreThanStamp),
      /tracked change\(s\) \(android\/app\/build\.gradle\)/,
    );
    assert.match(r(recent), /the reaper waits 20 h/);
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

// The scoped workers' trees (2026-11-27, #1217): ../qariah-v2-worker-<bundle> on the branch
// worker/<bundle>-<date>. A worker removes its tree at its teardown; the reaper takes the
// tree of a run that stopped when its PR is merged or closed. A release APK for the device
// cases leaves version stamps, and they do not keep the tree.
test('the reaper takes a landed worker tree; an open or changed worker tree stays', () => {
  const f = fixture();
  try {
    const {g, main} = f;
    const tree = (bundle, {stamp = true} = {}) => {
      const branch = `worker/${bundle}-2026-11-26`;
      const path = join(f.base, 'home', 'claude', `qariah-v2-worker-${bundle}`);
      g(main, 'worktree', 'add', '-q', '-b', branch, path);
      g(path, 'push', '-q', '-u', 'origin', `${branch}:${branch}`);
      if (stamp)
        put(join(path, 'android', 'app', 'build.gradle'), 'versionCode 5140\n');
      ageAll(path, OLD);
      ageAll(join(main, '.git', 'worktrees', path.split('/').pop()), OLD);
      return path;
    };
    const merged = tree('storage');
    const closed = tree('metrics', {stamp: false});
    const open = tree('playback');
    const changed = tree('ui-a11y-build');
    put(join(changed, 'src', 'a.ts'), 'export const changed = 1;\n');
    ageAll(changed, OLD);
    const prs = {
      'worker/storage-2026-11-26': [{number: 1210, state: 'MERGED'}],
      'worker/metrics-2026-11-26': [{number: 1211, state: 'CLOSED'}],
      'worker/playback-2026-11-26': [{number: 1212, state: 'OPEN'}],
      'worker/ui-a11y-build-2026-11-26': [{number: 1213, state: 'MERGED'}],
    };
    const prsOf = f.deps.prs;
    f.deps.prs = b => prs[b] || prsOf(b);
    const p = planOf(f);
    const reaped = p.reap.map(r => r.path);
    assert.ok(reaped.includes(merged), 'a merged worker tree with stamps goes');
    assert.ok(reaped.includes(closed), 'a closed worker tree goes');
    assert.match(
      p.reap.find(r => r.path === merged).reason,
      /PR #1210 is MERGED; the tree is clean; every commit is on origin/,
    );
    const r = path => keepReason(p, path);
    assert.match(r(open), /PR #1212 is open/);
    assert.match(r(changed), /tracked change\(s\) \(src\/a\.ts\)/);
    assert.ok(WORKER_BRANCH.test('worker/storage-2026-11-27'));
    assert.ok(WORKER_BRANCH.test('worker/ui-a11y-build-2026-11-27'));
    assert.ok(!WORKER_BRANCH.test('worker/storage'));
    assert.ok(!WORKER_BRANCH.test('qariah/worker-storage-2026-11-27'));
  } finally {
    rmSync(f.base, {recursive: true, force: true});
  }
});

test('onlyVersionStamps: the archive stamps pass; any other line fails', () => {
  assert.equal(
    onlyVersionStamps(
      '--- a/x\n+++ b/x\n-        versionCode 3367\n+        versionCode 5140\n-        versionName "3.2.2"\n+        versionName "3.2.5"\n',
    ),
    true,
  );
  assert.equal(
    onlyVersionStamps(
      '-\t\t\t\tCURRENT_PROJECT_VERSION = 3367;\n+\t\t\t\tCURRENT_PROJECT_VERSION = 5140;\n-\t\t\t\tMARKETING_VERSION = 3.2.2;\n+\t\t\t\tMARKETING_VERSION = 3.2.5;\n',
    ),
    true,
  );
  assert.equal(
    onlyVersionStamps('-\t<string>3367</string>\n+\t<string>5140</string>\n'),
    true,
  );
  // #1230: the checksum line that pod install rewrites in a train tree.
  assert.equal(
    onlyVersionStamps(
      '-  ExpoModulesCore: a5f2b11074564f6a98fb3b3bd115ec2101a43f57\n+  ExpoModulesCore: 8cc4c369db158f9a8ab6a0baee44c74abf084901\n',
    ),
    true,
  );
  // A real pod change (a version line) still keeps the tree.
  assert.equal(
    onlyVersionStamps(
      '-  - ExpoModulesCore (3.0.1)\n+  - ExpoModulesCore (3.0.2)\n-  ExpoModulesCore: a5f2b11074564f6a98fb3b3bd115ec2101a43f57\n+  ExpoModulesCore: 8cc4c369db158f9a8ab6a0baee44c74abf084901\n',
    ),
    false,
  );
  assert.equal(onlyVersionStamps('+apply plugin: "x"\n'), false);
  assert.equal(onlyVersionStamps(''), false);
});
