// @ai
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {
  bisectNext,
  bisectStep,
  bisectSteps,
  classifyPr,
  isLaneTrain,
  parseMergeLog,
  pickChangeSets,
  prFromSubject,
  touchesNative,
  trainAction,
} from '../lib/train.mjs';

const policy = JSON.parse(
  readFileSync(new URL('../../docs/operations/auto-sprint-policy.json', import.meta.url), 'utf8'),
);
const ctx = {adopt: policy.adopt, train: policy.train};

test('the policy has the train and workers blocks', () => {
  assert.ok(policy.train.branch.includes('{YYYY-MM-DD}'));
  assert.equal(policy.workers.task, 'worker');
  assert.equal(policy.workers.bundlesPerRun, 1);
  assert.ok(policy.runLimits.worker.maxToolCalls > 0);
});

test('prFromSubject and parseMergeLog read GitHub merge subjects, oldest first', () => {
  assert.equal(prFromSubject('Merge pull request #1155 from omar-zarka/x'), 1155);
  assert.equal(prFromSubject('Merge branch qariah-main into x'), null);
  const log = 'bbb\t2026-11-26T10:00:00Z\tMerge pull request #2 from a/b\naaa\t2026-11-26T09:00:00Z\tMerge pull request #1 from a/c';
  assert.deepEqual(parseMergeLog(log).map(m => m.pr), [1, 2]);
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
  const pr = o => ({number: 1, isDraft: true, headRefName: 'x', body: '', labels: [], ...o});
  assert.equal(classifyPr(pr({headRefName: 'chore/upstream-sync-2026-11-24'}), ctx), 'upstream-sync');
  assert.equal(classifyPr(pr({headRefName: 'chore/upstream-sync-1', labels: [{name: 'needs-decision'}]}), ctx), null);
  assert.equal(classifyPr(pr({isDraft: false, body: 'Lane: train'}), ctx), 'lane-train');
  assert.equal(classifyPr(pr({isDraft: true, body: 'Lane: train'}), ctx), null, 'a draft Lane: train PR is not ready');
  assert.equal(classifyPr(pr({headRefName: 'qariah/fix-12-x'}), ctx), 'loop-draft');
  assert.equal(classifyPr(pr({headRefName: 'qariah/repro-12'}), ctx), null);
  assert.equal(classifyPr(pr({headRefName: 'ops/other', labels: [{name: 'remediation-drafted'}]}), ctx), null);
  assert.equal(classifyPr(pr({headRefName: 'qariah/fix-1', labels: [{name: 'blocked'}]}), ctx), null);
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
  const {take, wait} = pickChangeSets(c, {train: {...ctx.train, changeSetsPerRun: 3}, adopt: ctx.adopt});
  assert.deepEqual(take.map(x => x.number), [20, 30, 33]);
  assert.deepEqual(wait.map(x => x.number).sort(), [21, 31, 32]);
  const loose = pickChangeSets(c, {train: {...ctx.train, changeSetsPerRun: 3}, adopt: ctx.adopt, unchecked: true});
  assert.deepEqual(loose.take.map(x => x.number), [20, 30, 32]);
});

test('pickChangeSets: an upstream sync rides alone', () => {
  const c = [
    {number: 5, kind: 'loop-draft', green: true, mergeable: true},
    {number: 9, kind: 'upstream-sync', green: true, mergeable: true},
  ];
  const {take, wait} = pickChangeSets(c, ctx);
  assert.deepEqual(take.map(x => x.number), [9]);
  assert.equal(wait[0].why, 'an upstream sync rides alone');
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
      assert.ok(tests <= bisectSteps(n), `n=${n} culprit=${culprit} tests=${tests}`);
    }
  }
});

// An end-to-end bisect over a scratch repository with five merges; the third breaks it.
test('train-bisect.mjs names the merge that broke the test', () => {
  const dir = mkdtempSync(join(tmpdir(), 'train-bisect-'));
  try {
    const g = (...a) => execFileSync('git', ['-C', dir, ...a], {encoding: 'utf8'}).trim();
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
      g('merge', '-q', '--no-ff', '-m', `Merge pull request #${100 + i} from x/f${i}`, `f${i}`);
    }
    const bad = g('rev-parse', 'HEAD');
    const wt = join(dir, '..', `${dir.split('/').pop()}-wt`);
    g('worktree', 'add', '-q', '--detach', wt, good);
    const script = fileURLToPath(new URL('../train-bisect.mjs', import.meta.url));
    const r = spawnSync(
      'node',
      [script, `--repo=${dir}`, `--good=${good}`, `--bad=${bad}`, `--tree=${wt}`, '--verify-good', '--json', '--', 'grep', '-q', '^ok$', 'ok.txt'],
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
