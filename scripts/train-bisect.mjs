#!/usr/bin/env node
// @ai
//
// scripts/train-bisect.mjs — find the merge that turned the train red (Graph v2, Gate 3).
//
//   node scripts/train-bisect.mjs --good=<ref> --bad=<ref> --tree=<worktree>
//        [--verify-good] [--max-steps=6] [--step-minutes=60] [--dry-run] [--json] -- <test command...>
//
// It bisects the FIRST-PARENT merges of qariah-main between --good (the last green train)
// and --bad (the red head): a binary search over the day's merges, not over every commit,
// so the answer is one PR. For each step it checks out the merge commit, DETACHED, in
// --tree (a worktree of this repository that the train made for this; never the train's
// own tree and never the main checkout), runs `npm ci` when package-lock.json changed
// since the last step, then runs the test command there. Exit 0 of the test = good.
//
// --verify-good tests --good first. When --good fails too, the cause is not a merge (an
// Xcode update, a device, the disk): the verdict is `environment`, and the train reverts
// nothing. --dry-run prints the merges and the number of steps, and runs nothing.
// It does not use `git bisect run`: the publish guard reads that as a command that runs
// a script. The test command must build or test; it must never upload.
//
// Exit 0 = a culprit (or a clean dry run), 4 = the verdict is `environment`,
// 5 = inconclusive (a step could not run, or --max-steps ran out), 1 = an error, 2 = usage.
// The last line is JSON with --json.

import {execFileSync, spawnSync} from 'node:child_process';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {bisectNext, bisectStep, bisectSteps, parseMergeLog} from './lib/train.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const argv = process.argv.slice(2);
const sep = argv.indexOf('--');
const args = sep < 0 ? argv : argv.slice(0, sep);
const testCmd = sep < 0 ? [] : argv.slice(sep + 1);
const opt = k => {
  const a = args.find(x => x.startsWith(`--${k}=`));
  return a ? a.slice(k.length + 3) : null;
};
const flag = k => args.includes(`--${k}`);
// --repo is for the tests: a repository other than the one that holds this script.
const repo = resolve(opt('repo') || join(here, '..'));
const usage = m => {
  console.error(`train-bisect: ${m}`);
  console.error('usage: node scripts/train-bisect.mjs --good=<ref> --bad=<ref> --tree=<worktree> [--verify-good] [--max-steps=6] [--step-minutes=60] [--dry-run] [--json] -- <test command...>');
  process.exit(2);
};

const good = opt('good');
const bad = opt('bad');
const treeArg = opt('tree');
const dry = flag('dry-run');
const json = flag('json');
if (!good || !bad) usage('--good and --bad are required');
if (!dry && (!treeArg || testCmd.length === 0)) usage('--tree and a test command after -- are required');
const maxSteps = Number(opt('max-steps') || 6);
const stepMinutes = Number(opt('step-minutes') || 60);

const git = (cwd, ...a) =>
  execFileSync('git', ['-C', cwd, ...a], {encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe']}).trim();
const log = m => console.error(`train-bisect: ${m}`);
const finish = (out, code) => {
  if (json) console.log(JSON.stringify(out));
  else console.log(`train-bisect: verdict=${out.verdict}${out.culprit ? ` culprit=${out.culprit.pr ? `#${out.culprit.pr}` : out.culprit.sha.slice(0, 9)} (${out.culprit.sha.slice(0, 9)}) ${out.culprit.subject}` : ''}${out.why ? ` — ${out.why}` : ''}`);
  process.exit(code);
};

let goodSha;
let badSha;
let merges;
try {
  goodSha = git(repo, 'rev-parse', `${good}^{commit}`);
  badSha = git(repo, 'rev-parse', `${bad}^{commit}`);
  merges = parseMergeLog(
    git(repo, 'log', '--first-parent', '--merges', '--format=%H%x09%cI%x09%s', `${goodSha}..${badSha}`),
  );
} catch (e) {
  console.error(`train-bisect: FAIL ${e.message}`);
  process.exit(1);
}
const base = {good: goodSha, bad: badSha, merges: merges.map(m => ({sha: m.sha, pr: m.pr, subject: m.subject}))};
if (merges.length === 0) finish({...base, verdict: 'inconclusive', why: 'no first-parent merge between --good and --bad'}, 5);
if (merges[merges.length - 1].sha !== badSha)
  log(`note: --bad is not a merge commit; the bisect treats the newest merge (${merges[merges.length - 1].sha.slice(0, 9)}) as bad`);
const need = bisectSteps(merges.length) + (flag('verify-good') ? 1 : 0);
if (dry) finish({...base, verdict: 'dry-run', steps: need, why: `${merges.length} merge(s), at most ${need} test run(s)`}, 0);
if (need > maxSteps) finish({...base, verdict: 'inconclusive', why: `${need} steps needed, --max-steps=${maxSteps}`}, 5);

const tree = resolve(treeArg);
let topTree;
try {
  topTree = git(tree, 'rev-parse', '--show-toplevel');
  const common = a => resolve(git(a, 'rev-parse', '--path-format=absolute', '--git-common-dir'));
  if (common(tree) !== common(repo)) usage('--tree is not a worktree of this repository');
  if (resolve(topTree) === resolve(dirname(common(repo)))) usage('--tree is the main checkout; make a separate worktree');
  if (git(tree, 'status', '--porcelain')) usage('--tree has changes; use a clean worktree');
} catch (e) {
  usage(`--tree cannot be read: ${e.message}`);
}

let lastLock = null;
function runAt(sha) {
  git(tree, 'checkout', '-q', '--detach', sha);
  let lock = null;
  try {
    lock = git(tree, 'rev-parse', `${sha}:package-lock.json`);
  } catch {
    lock = null; // no lock file at this commit: nothing to install
  }
  if (lock && lock !== lastLock) {
    log(`npm ci at ${sha.slice(0, 9)} (package-lock.json changed)`);
    const ci = spawnSync('npm', ['ci', '--no-audit', '--no-fund'], {cwd: tree, stdio: 'inherit', timeout: 30 * 60000});
    if (ci.status !== 0) return null;
    lastLock = lock;
  }
  log(`test at ${sha.slice(0, 9)}: ${testCmd.join(' ')}`);
  const r = spawnSync(testCmd[0], testCmd.slice(1), {cwd: tree, stdio: 'inherit', timeout: stepMinutes * 60000});
  if (r.error || r.signal) return null;
  return r.status === 0;
}

const steps = [];
if (flag('verify-good')) {
  const ok = runAt(goodSha);
  steps.push({sha: goodSha, pr: null, good: ok});
  if (ok === null) finish({...base, steps, verdict: 'inconclusive', why: 'the test could not run at --good'}, 5);
  if (ok === false) finish({...base, steps, verdict: 'environment', why: 'the last green train fails too, so the cause is not a merge'}, 4);
}
let state = {lo: 0, hi: merges.length - 1};
for (;;) {
  const s = bisectStep(state);
  if (s.done) {
    const c = merges[s.culprit];
    finish({...base, steps, verdict: 'culprit', culprit: {sha: c.sha, pr: c.pr, subject: c.subject}}, 0);
  }
  if (steps.length >= maxSteps) finish({...base, steps, verdict: 'inconclusive', why: `--max-steps=${maxSteps} ran out`}, 5);
  const m = merges[s.test];
  const ok = runAt(m.sha);
  steps.push({sha: m.sha, pr: m.pr, good: ok});
  if (ok === null) finish({...base, steps, verdict: 'inconclusive', why: `the test could not run at ${m.sha.slice(0, 9)}`}, 5);
  state = bisectNext(state, s.test, ok);
}
