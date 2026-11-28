// @ai
import assert from 'node:assert/strict';
import {execFileSync, spawn, spawnSync} from 'node:child_process';
import {
  existsSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {
  TRAIN_TREE_NAME,
  bisectNext,
  bisectStep,
  bisectSteps,
  changeSetLimits,
  classifyPr,
  isLaneTrain,
  mayAdoptNext,
  parseMergeLog,
  pickChangeSets,
  prFromSubject,
  touchesNative,
  trainAction,
} from '../lib/train.mjs';

const policy = JSON.parse(
  readFileSync(
    new URL('../../docs/operations/auto-sprint-policy.json', import.meta.url),
    'utf8',
  ),
);
const ctx = {adopt: policy.adopt, train: policy.train};

test('the policy has the train and workers blocks', () => {
  assert.ok(policy.train.branch.includes('{YYYY-MM-DD}'));
  assert.equal(policy.workers.task, 'worker');
  assert.equal(policy.workers.bundlesPerRun, 1);
  assert.ok(policy.runLimits.worker.maxToolCalls > 0);
});

test('prFromSubject and parseMergeLog read GitHub merge subjects, oldest first', () => {
  assert.equal(
    prFromSubject('Merge pull request #1155 from omar-zarka/x'),
    1155,
  );
  assert.equal(prFromSubject('Merge branch qariah-main into x'), null);
  const log =
    'bbb\t2026-11-26T10:00:00Z\tMerge pull request #2 from a/b\naaa\t2026-11-26T09:00:00Z\tMerge pull request #1 from a/c';
  assert.deepEqual(
    parseMergeLog(log).map(m => m.pr),
    [1, 2],
  );
});

test('isLaneTrain reads the Lane line of the Verification block', () => {
  assert.equal(isLaneTrain('### Verification\nLane: train\n'), true);
  assert.equal(isLaneTrain('### Verification\r\nLane: train\r\n'), true);
  assert.equal(isLaneTrain('Lane: session'), false);
  assert.equal(isLaneTrain('We talk about the Lane: train lane.'), false);
});

test('touchesNative flags the train paths', () => {
  assert.equal(touchesNative(['ios/Podfile.lock']), true);
  assert.equal(touchesNative(['package.json']), true);
  assert.equal(touchesNative(['app/index.tsx', 'docs/x.md']), false);
});

test('classifyPr: sync, lane train, loop draft, held and other', () => {
  const pr = o => ({
    number: 1,
    isDraft: true,
    headRefName: 'x',
    body: '',
    labels: [],
    ...o,
  });
  assert.equal(
    classifyPr(pr({headRefName: 'chore/upstream-sync-2026-11-24'}), ctx),
    'upstream-sync',
  );
  assert.equal(
    classifyPr(
      pr({
        headRefName: 'chore/upstream-sync-1',
        labels: [{name: 'needs-decision'}],
      }),
      ctx,
    ),
    null,
  );
  assert.equal(
    classifyPr(pr({isDraft: false, body: 'Lane: train'}), ctx),
    'lane-train',
  );
  assert.equal(
    classifyPr(pr({isDraft: true, body: 'Lane: train'}), ctx),
    null,
    'a draft Lane: train PR is not ready',
  );
  assert.equal(
    classifyPr(pr({headRefName: 'qariah/fix-12-x'}), ctx),
    'loop-draft',
  );
  assert.equal(classifyPr(pr({headRefName: 'qariah/repro-12'}), ctx), null);
  assert.equal(
    classifyPr(
      pr({headRefName: 'ops/other', labels: [{name: 'remediation-drafted'}]}),
      ctx,
    ),
    null,
  );
  assert.equal(
    classifyPr(
      pr({headRefName: 'qariah/fix-1', labels: [{name: 'blocked'}]}),
      ctx,
    ),
    null,
  );
  assert.equal(classifyPr(pr({headRefName: 'feat/x'}), ctx), null);
});

test('pickChangeSets: policy order, a cap, red and conflicting PRs wait', () => {
  const c = [
    {number: 30, kind: 'loop-draft', green: true, mergeable: true},
    {number: 20, kind: 'lane-train', green: true, mergeable: true},
    {number: 21, kind: 'lane-train', green: false, mergeable: true},
    {number: 31, kind: 'loop-draft', green: true, mergeable: false},
    {number: 32, kind: 'loop-draft', green: null, mergeable: null},
    {number: 33, kind: 'loop-draft', green: true, mergeable: true},
  ];
  const {take, wait} = pickChangeSets(c, {
    train: {...ctx.train, changeSetsPerRun: 3, maxChangeSetsPerRun: 3},
    adopt: ctx.adopt,
  });
  assert.deepEqual(
    take.map(x => x.number),
    [20, 30, 33],
  );
  assert.deepEqual(wait.map(x => x.number).sort(), [21, 31, 32]);
  const loose = pickChangeSets(c, {
    train: {...ctx.train, changeSetsPerRun: 3, maxChangeSetsPerRun: 3},
    adopt: ctx.adopt,
    unchecked: true,
  });
  assert.deepEqual(
    loose.take.map(x => x.number),
    [20, 30, 32],
  );
});

test('pickChangeSets: an upstream sync rides alone', () => {
  const c = [
    {number: 5, kind: 'loop-draft', green: true, mergeable: true},
    {number: 9, kind: 'upstream-sync', green: true, mergeable: true},
  ];
  const {take, wait} = pickChangeSets(c, ctx);
  assert.deepEqual(
    take.map(x => x.number),
    [9],
  );
  assert.equal(wait[0].why, 'an upstream sync rides alone');
});

// 2026-11-28: the owner asked the train to take more than 3 change sets when
// the disk and the time limit allow.
test('the policy plans 3 change sets, allows 6, and stops new ones at 300 min', () => {
  assert.deepEqual(changeSetLimits(policy.train), {planned: 3, max: 6});
  assert.equal(policy.train.stopNewChangeSetsAfterMinutes, 300);
  // The close-out after the last start must still fit in the wall limit.
  assert.ok(
    policy.runLimits.autoSprint.maxWallMinutes -
      policy.train.stopNewChangeSetsAfterMinutes >=
      180,
  );
});

test('changeSetLimits: no max, or a max below the plan, is the plan', () => {
  assert.deepEqual(changeSetLimits({changeSetsPerRun: 3}), {
    planned: 3,
    max: 3,
  });
  assert.deepEqual(
    changeSetLimits({changeSetsPerRun: 3, maxChangeSetsPerRun: 2}),
    {planned: 3, max: 3},
  );
  assert.deepEqual(changeSetLimits({}), {planned: 3, max: 3});
});

test('pickChangeSets: takes up to the max, the first ones planned, the rest if time allows', () => {
  const c = [1, 2, 3, 4, 5, 6, 7, 8].map(n => ({
    number: n,
    kind: 'lane-train',
    green: true,
    mergeable: true,
  }));
  const {take, wait} = pickChangeSets(c, {
    train: {...ctx.train, changeSetsPerRun: 3, maxChangeSetsPerRun: 6},
    adopt: ctx.adopt,
  });
  assert.deepEqual(
    take.map(x => [x.number, x.tier]),
    [
      [1, 'planned'],
      [2, 'planned'],
      [3, 'planned'],
      [4, 'if-time'],
      [5, 'if-time'],
      [6, 'if-time'],
    ],
  );
  assert.deepEqual(
    wait.map(x => x.number),
    [7, 8],
  );
  assert.equal(wait[0].why, 'the train takes at most 6 change sets a run');
});

test('mayAdoptNext: the next change set only while time and disk allow', () => {
  const train = {
    changeSetsPerRun: 3,
    maxChangeSetsPerRun: 6,
    stopNewChangeSetsAfterMinutes: 300,
  };
  assert.equal(
    mayAdoptNext({elapsedMinutes: 120, diskOk: true, index: 4, train}).adopt,
    true,
  );
  const late = mayAdoptNext({
    elapsedMinutes: 300,
    diskOk: true,
    index: 1,
    train,
  });
  assert.equal(late.adopt, false);
  assert.match(late.why, /no new change set after 300 min/);
  const full = mayAdoptNext({
    elapsedMinutes: 60,
    diskOk: false,
    index: 0,
    train,
  });
  assert.equal(full.adopt, false);
  assert.match(full.why, /disk-floor/);
  assert.equal(
    mayAdoptNext({elapsedMinutes: 10, diskOk: true, index: 6, train}).adopt,
    false,
  );
});

test('trainAction skips only when nothing is new', () => {
  assert.equal(trainAction({merges: [], take: []}).action, 'skip');
  assert.equal(trainAction({merges: [{}], take: []}).action, 'run');
  assert.equal(trainAction({merges: [], take: [{}]}).action, 'run');
});

test('the bisect finds each culprit in at most ceil(log2 n) tests', () => {
  for (let n = 1; n <= 9; n++) {
    for (let culprit = 0; culprit < n; culprit++) {
      let state = {lo: 0, hi: n - 1};
      let tests = 0;
      for (;;) {
        const s = bisectStep(state);
        if (s.done) {
          assert.equal(s.culprit, culprit, `n=${n}`);
          break;
        }
        tests++;
        state = bisectNext(state, s.test, s.test < culprit);
      }
      assert.ok(
        tests <= bisectSteps(n),
        `n=${n} culprit=${culprit} tests=${tests}`,
      );
    }
  }
});

// An end-to-end bisect over a scratch repository with five merges; the third breaks it.
test('train-bisect.mjs names the merge that broke the test', () => {
  const dir = mkdtempSync(join(tmpdir(), 'train-bisect-'));
  try {
    const g = (...a) =>
      execFileSync('git', ['-C', dir, ...a], {encoding: 'utf8'}).trim();
    g('init', '-q', '-b', 'main');
    g('config', 'user.email', 't@example.invalid');
    g('config', 'user.name', 'T');
    writeFileSync(join(dir, 'ok.txt'), 'ok\n');
    g('add', '.');
    g('commit', '-q', '-m', 'base');
    const good = g('rev-parse', 'HEAD');
    for (let i = 1; i <= 5; i++) {
      g('checkout', '-q', '-b', `f${i}`);
      writeFileSync(join(dir, `f${i}.txt`), `${i}\n`);
      if (i === 3) writeFileSync(join(dir, 'ok.txt'), 'broken\n');
      g('add', '.');
      g('commit', '-q', '-m', `f${i}`);
      g('checkout', '-q', 'main');
      g(
        'merge',
        '-q',
        '--no-ff',
        '-m',
        `Merge pull request #${100 + i} from x/f${i}`,
        `f${i}`,
      );
    }
    const bad = g('rev-parse', 'HEAD');
    const wt = join(dir, '..', `${dir.split('/').pop()}-wt`);
    g('worktree', 'add', '-q', '--detach', wt, good);
    const script = fileURLToPath(
      new URL('../train-bisect.mjs', import.meta.url),
    );
    const r = spawnSync(
      'node',
      [
        script,
        `--repo=${dir}`,
        `--good=${good}`,
        `--bad=${bad}`,
        `--tree=${wt}`,
        '--verify-good',
        '--json',
        '--',
        'grep',
        '-q',
        '^ok$',
        'ok.txt',
      ],
      {encoding: 'utf8'},
    );
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout.trim().split('\n').pop());
    assert.equal(out.verdict, 'culprit');
    assert.equal(out.culprit.pr, 103);
    assert.ok(out.steps.length <= 4);
    rmSync(wt, {recursive: true, force: true});
  } finally {
    rmSync(dir, {recursive: true, force: true});
  }
});

// A second train on one day (2026-11-27: a test train in the morning, the evening train).
test('runNames: the first train of a day, then -2, -3; newestGreenTag reads the suffix', async () => {
  const {runNames, newestGreenTag, trainNameOrder} = await import(
    '../lib/train.mjs'
  );
  const pol = {
    branch: 'train/{YYYY-MM-DD}',
    worktree: '../qariah-v2-train-{YYYY-MM-DD}',
    lastTrainTagPrefix: 'train-green/',
  };
  assert.deepEqual(runNames('2026-11-27', ['train/2026-11-26'], pol), {
    suffix: '',
    branch: 'train/2026-11-27',
    worktree: '../qariah-v2-train-2026-11-27',
    tag: 'train-green/2026-11-27',
  });
  const second = runNames('2026-11-27', ['train/2026-11-27'], pol);
  assert.equal(second.branch, 'train/2026-11-27-2');
  assert.equal(second.worktree, '../qariah-v2-train-2026-11-27-2');
  assert.equal(second.tag, 'train-green/2026-11-27-2');
  assert.equal(
    runNames('2026-11-27', ['train/2026-11-27', 'train/2026-11-27-2'], pol)
      .branch,
    'train/2026-11-27-3',
  );
  const rows = [
    {tag: 'train-green/2026-11-27', sha: 'a'},
    {tag: 'train-green/2026-11-27-10', sha: 'c'},
    {tag: 'train-green/2026-11-27-2', sha: 'b'},
    {tag: 'train-green/2026-11-26', sha: 'z'},
  ];
  assert.equal(
    newestGreenTag(rows).sha,
    'c',
    'the second train of the day plans from the newest green tag',
  );
  assert.equal(newestGreenTag(rows.slice(0, 1).concat(rows[3])).sha, 'a');
  assert.equal(newestGreenTag([]), null);
  assert.ok(trainNameOrder('2026-11-27-2', '2026-11-28') < 0);
});

// An existing tree of the train's own date: it goes when the earlier run ended and nothing
// waits in it; a process in it, or a commit missing from origin, keeps it.
test('train-tree.mjs stale: a tree of today goes when its run ended; a process or a local commit keeps it', () => {
  const base = mkdtempSync(join(tmpdir(), 'train-tree-'));
  const g = (cwd, ...a) =>
    execFileSync('git', ['-C', cwd, ...a], {encoding: 'utf8'}).trim();
  const script = fileURLToPath(new URL('../train-tree.mjs', import.meta.url));
  const run = (...a) => spawnSync('node', [script, ...a], {encoding: 'utf8'});
  try {
    const origin = join(base, 'origin.git');
    const main = join(base, 'qariah-v2');
    execFileSync('git', ['init', '--bare', '-q', origin]);
    execFileSync('git', ['clone', '-q', origin, main]);
    g(main, 'config', 'user.email', 't@example.invalid');
    g(main, 'config', 'user.name', 'T');
    writeFileSync(join(main, 'a.txt'), 'a\n');
    g(main, 'add', '.');
    g(main, 'commit', '-q', '-m', 'init');
    g(main, 'push', '-q', 'origin', 'HEAD:qariah-main');
    const today = join(base, 'qariah-v2-train-2026-11-27');
    g(main, 'worktree', 'add', '-q', '-b', 'train/2026-11-27', today);
    g(today, 'push', '-q', 'origin', 'train/2026-11-27');
    // A process in the tree keeps it (the earlier run still runs).
    // The script must read the test repository, never the real one: check with a dry run.
    const probe = run('stale', `--repo=${main}`, '--dry-run');
    assert.ok(!/claude\/qariah-v2-train/.test(probe.stdout), probe.stdout);
    const sleeper = spawn('sleep', ['30'], {cwd: today, stdio: 'ignore'});
    try {
      const r = run('stale', `--repo=${main}`, '--dry-run');
      assert.equal(r.status, 3, r.stdout + r.stderr);
      assert.match(
        r.stdout,
        /KEEP .*qariah-v2-train-2026-11-27: a process is in it/,
      );
    } finally {
      sleeper.kill();
    }
    // A local commit that origin lacks keeps it.
    writeFileSync(join(today, 'b.txt'), 'b\n');
    g(today, 'add', '.');
    g(today, 'commit', '-q', '-m', 'local');
    let r = run('stale', `--repo=${main}`, '--dry-run');
    assert.equal(r.status, 3);
    assert.match(r.stdout, /1 commit\(s\) are not on origin/);
    // Pushed, ended: it goes; the branch stays on origin.
    g(today, 'push', '-q', 'origin', 'train/2026-11-27');
    r = run('stale', `--repo=${main}`);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.match(r.stdout, /removed .*qariah-v2-train-2026-11-27/);
    assert.ok(!existsSync(today));
    assert.match(
      g(main, 'ls-remote', '--heads', 'origin', 'train/2026-11-27'),
      /refs\/heads\/train\/2026-11-27/,
    );
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

// #1211: the run-limits hook lets a scheduled run remove only a train or bisect tree beside
// the main checkout. train-tree.mjs removes its tree through node, where the hook cannot see
// it, so `end` applies the same rule: it keeps every other worktree.
test('TRAIN_TREE_NAME: the train, the later trains of a day and the bisect tree', () => {
  for (const n of [
    'qariah-v2-train-2026-11-27',
    'qariah-v2-train-2026-11-27-2',
    'qariah-v2-bisect-2026-11-27',
    'qariah-v2-bisect-2026-11-27-10',
  ])
    assert.ok(TRAIN_TREE_NAME.test(n), n);
  for (const n of [
    'qariah-v2-train-2026-11-27/',
    'qariah-v2-train-latest',
    'qariah-v2-auto-2026-11-27',
    'x-qariah-v2-train-2026-11-27',
    'qariah-v2-train-2026-11-27-',
  ])
    assert.ok(!TRAIN_TREE_NAME.test(n), n);
  // The policy names the train tree with the same pattern.
  const name = policy.train.worktree
    .replace(/^\.\.\//, '')
    .replace('{YYYY-MM-DD}', '2026-11-27');
  assert.ok(TRAIN_TREE_NAME.test(name), name);
});

test('train-tree.mjs end keeps a tree that is not a train tree beside the main checkout', () => {
  const base = mkdtempSync(join(tmpdir(), 'train-tree-end-'));
  const g = (cwd, ...a) =>
    execFileSync('git', ['-C', cwd, ...a], {encoding: 'utf8'}).trim();
  const script = fileURLToPath(new URL('../train-tree.mjs', import.meta.url));
  const run = (...a) =>
    spawnSync('node', [script, ...a], {
      encoding: 'utf8',
      env: {...process.env, QARIAH_RELEASES_DIR: join(base, 'releases')},
    });
  try {
    const origin = join(base, 'origin.git');
    const main = join(base, 'qariah-v2');
    execFileSync('git', ['init', '--bare', '-q', origin]);
    execFileSync('git', ['clone', '-q', origin, main]);
    g(main, 'config', 'user.email', 't@example.invalid');
    g(main, 'config', 'user.name', 'T');
    writeFileSync(join(main, 'a.txt'), 'a\n');
    g(main, 'add', '.');
    g(main, 'commit', '-q', '-m', 'init');
    g(main, 'push', '-q', 'origin', 'HEAD:qariah-main');
    const trees = {
      session: join(main, '.claude', 'worktrees', 'live-session'),
      sessionTrainName: join(
        main,
        '.claude',
        'worktrees',
        'qariah-v2-train-2026-11-27',
      ),
      qariahWt: join(base, 'qariah-wt', 'qariah-v2-train-2026-11-27'),
      sibling: join(base, 'qariah-v2-feature-x'),
    };
    let i = 0;
    for (const t of Object.values(trees)) {
      const b = `t${i++}`;
      g(main, 'worktree', 'add', '-q', '-b', b, t);
      g(t, 'push', '-q', 'origin', b);
    }
    for (const [what, t] of Object.entries(trees)) {
      const r = run('end', `--tree=${t}`, `--repo=${main}`);
      assert.equal(r.status, 3, `${what}: ${r.stdout}${r.stderr}`);
      assert.match(
        r.stdout,
        /not a train or bisect tree beside the main checkout/,
        what,
      );
      assert.ok(existsSync(t), what);
    }
    // The train tree beside the main checkout goes.
    const train = join(base, 'qariah-v2-train-2026-11-27');
    g(main, 'worktree', 'add', '-q', '-b', 'train/2026-11-27', train);
    g(train, 'push', '-q', 'origin', 'train/2026-11-27');
    const r = run('end', `--tree=${train}`, `--repo=${main}`);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.ok(!existsSync(train));
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});
