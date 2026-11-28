#!/usr/bin/env node
// @ai
//
// scripts/train-plan.mjs — what today's release train does (Graph v2, Gate 3).
//
//   node scripts/train-plan.mjs [--date=YYYY-MM-DD] [--since=<ref>] [--no-checks] [--json] [--out=<file>]
//
// Read-only. It fetches origin, then:
//   1. finds the last train: the newest tag train-green/<date> on origin, else the commit of
//      the newest internal TestFlight upload (build/testflight-uploads.ndjson of the main
//      checkout) when that commit is on qariah-main, else its merge base with qariah-main;
//   2. lists the first-parent merges of origin/qariah-main since then, and the changed
//      paths (with `native: true` when ios/, android/, package.json, package-lock.json or
//      Podfile.lock changed);
//   3. asks scripts/pr-contract.mjs for the required device cases of that range, when the
//      script has the `cases` command (Gate 2, stream W3); else it says "Stage 1 + the
//      areas in the plan file" (the fallback);
//   4. lists the open PRs the train may adopt (an upstream sync, a Lane: train PR, a loop
//      draft), checks each with scripts/local-pr-checks.mjs (skip with --no-checks), and
//      picks the change sets in the policy order (scripts/lib/train.mjs): up to
//      train.maxChangeSetsPerRun, the first train.changeSetsPerRun "planned" and the rest
//      "if time allows" (each change set carries `tier`);
//   5. prints the action: run, or skip (nothing new).
// Exit 0 = run, 3 = skip, 1 = an error. --out writes the JSON to a file too.

import {execFileSync, spawnSync} from 'node:child_process';
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  changeSetLimits,
  classifyPr,
  newestGreenTag,
  parseMergeLog,
  pickChangeSets,
  runNames,
  touchesNative,
  trainAction,
} from './lib/train.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const tree = join(here, '..');
const REPO = 'omar-zarka/qariah-v2';
const MAIN = 'origin/qariah-main';

const args = process.argv.slice(2);
const opt = k => {
  const a = args.find(x => x.startsWith(`--${k}=`));
  return a ? a.slice(k.length + 3) : null;
};
const flag = k => args.includes(`--${k}`);
const date = opt('date') || new Date().toISOString().slice(0, 10);

const git = (...a) =>
  execFileSync('git', ['-C', tree, ...a], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  }).trim();
const tryGit = (...a) => {
  try {
    return git(...a);
  } catch {
    return null;
  }
};
const policy = JSON.parse(
  readFileSync(join(tree, 'docs/operations/auto-sprint-policy.json'), 'utf8'),
);
const trainPolicy = policy.train || {};
const adopt = policy.adopt || {};

function mainCheckout() {
  const common = tryGit(
    'rev-parse',
    '--path-format=absolute',
    '--git-common-dir',
  );
  return common ? dirname(common) : tree;
}

function lastTrain() {
  const since = opt('since');
  if (since) return {ref: git('rev-parse', since), how: `--since=${since}`};
  const prefix = trainPolicy.lastTrainTagPrefix || 'train-green/';
  const tags = tryGit(
    'ls-remote',
    '--tags',
    '--refs',
    'origin',
    `refs/tags/${prefix}*`,
  );
  if (tags) {
    const rows = tags
      .split('\n')
      .map(l => l.split('\t'))
      .filter(r => r[1])
      .map(([sha, ref]) => ({sha, tag: ref.replace('refs/tags/', '')}));
    // `<date>-2` is newer than `<date>` (a second train on one day).
    const top = newestGreenTag(rows);
    if (top) {
      tryGit(
        'fetch',
        '-q',
        'origin',
        `refs/tags/${top.tag}:refs/tags/${top.tag}`,
      );
      return {ref: top.sha, how: `tag ${top.tag}`};
    }
  }
  const file = join(mainCheckout(), 'build/testflight-uploads.ndjson');
  if (existsSync(file)) {
    const rows = readFileSync(file, 'utf8')
      .split('\n')
      .filter(Boolean)
      .map(l => {
        try {
          return JSON.parse(l);
        } catch {
          return null;
        }
      })
      .filter(r => r && r.variant === 'beta' && r.sha);
    const last = rows[rows.length - 1];
    if (last && tryGit('cat-file', '-e', `${last.sha}^{commit}`) !== null) {
      const onMain =
        spawnSync('git', [
          '-C',
          tree,
          'merge-base',
          '--is-ancestor',
          last.sha,
          MAIN,
        ]).status === 0;
      const ref = onMain ? last.sha : tryGit('merge-base', last.sha, MAIN);
      if (ref)
        return {
          ref,
          how: `internal upload ${last.build} (${last.short_sha}${
            onMain ? '' : ', its merge base with qariah-main'
          })`,
        };
    }
  }
  return {
    ref: git('rev-parse', `${MAIN}~1`),
    how: 'no train and no upload record: the commit before the head',
  };
}

function casesFor(base, head) {
  const script = join(tree, 'scripts/pr-contract.mjs');
  if (!existsSync(script))
    return {
      source: 'fallback',
      why: 'scripts/pr-contract.mjs is not on this tree yet',
    };
  const r = spawnSync(
    'node',
    [script, 'cases', `--base=${base}`, `--head=${head}`, '--json'],
    {
      cwd: tree,
      encoding: 'utf8',
      timeout: 120000,
    },
  );
  if (r.status !== 0)
    return {
      source: 'fallback',
      why: `pr-contract.mjs cases exited ${r.status}`,
    };
  try {
    return {source: 'pr-contract', ...JSON.parse(r.stdout)};
  } catch {
    return {source: 'fallback', why: 'pr-contract.mjs cases printed no JSON'};
  }
}

// The cases of one change set: the paths of the PR against its merge base with the head.
// The range cases above cover only the merges of qariah-main. On 2026-11-27 the train
// 2026-11-27-2 adopted #1143 (services/userState) and ran only Stage 1, because its
// plan mapped no area: the AUTH P0 cases of the PR never ran (work order #1234).
function changeSetCases(n, head) {
  const ref = `refs/remotes/origin/train-pr/${n}`;
  if (tryGit('fetch', '-q', 'origin', `+pull/${n}/head:${ref}`) === null)
    return {source: 'fallback', why: `cannot fetch pull/${n}/head`};
  const base = tryGit('merge-base', head, ref);
  if (!base) return {source: 'fallback', why: `no merge base for #${n}`};
  return casesFor(base, ref);
}

function openPrs() {
  const out = execFileSync(
    'gh',
    [
      'pr',
      'list',
      '--repo',
      REPO,
      '--base',
      'qariah-main',
      '--state',
      'open',
      '--limit',
      '100',
      '--json',
      'number,title,isDraft,headRefName,body,labels,mergeable,url',
    ],
    {encoding: 'utf8'},
  );
  return JSON.parse(out);
}

function green(n) {
  const r = spawnSync(
    'node',
    [join(tree, 'scripts/local-pr-checks.mjs'), `--pr=${n}`],
    {
      cwd: tree,
      encoding: 'utf8',
      timeout: 120000,
    },
  );
  return r.status === 0 ? true : r.status === 1 ? false : null;
}

try {
  tryGit('fetch', '-q', 'origin', 'qariah-main');
  const head = git('rev-parse', MAIN);
  const since = lastTrain();
  const merges = parseMergeLog(
    git(
      'log',
      '--first-parent',
      '--merges',
      '--format=%H%x09%cI%x09%s',
      `${since.ref}..${head}`,
    ),
  );
  const paths = (tryGit('diff', '--name-only', since.ref, head) || '')
    .split('\n')
    .filter(Boolean);
  const cases = casesFor(since.ref, head);

  const candidates = [];
  for (const pr of openPrs()) {
    const kind = classifyPr(pr, {adopt, train: trainPolicy});
    if (!kind) continue;
    const mergeable =
      pr.mergeable === 'MERGEABLE'
        ? true
        : pr.mergeable === 'CONFLICTING'
        ? false
        : null;
    candidates.push({
      number: pr.number,
      title: pr.title,
      url: pr.url,
      kind,
      mergeable,
      green: flag('no-checks') ? null : green(pr.number),
    });
  }
  const {take, wait} = pickChangeSets(candidates, {
    train: trainPolicy,
    adopt,
    unchecked: flag('no-checks'),
  });
  for (const c of take) c.cases = changeSetCases(c.number, head);
  const action = trainAction({merges, take});
  // A second train on one day takes the names `<date>-2` (lib/train.mjs runNames).
  const taken = [
    ...(
      tryGit(
        'for-each-ref',
        '--format=%(refname:short)',
        'refs/heads/train/',
      ) || ''
    ).split('\n'),
    ...(tryGit('ls-remote', '--heads', 'origin', 'refs/heads/train/*') || '')
      .split('\n')
      .map(l => (l.split('\t')[1] || '').replace('refs/heads/', '')),
  ].filter(Boolean);
  const names = runNames(date, taken, trainPolicy);
  const fill = s =>
    String(s || '').replace('{YYYY-MM-DD}', `${date}${names.suffix}`);
  const plan = {
    date,
    head,
    since: since.ref,
    sinceHow: since.how,
    merges,
    changedPaths: paths.length,
    native: touchesNative(paths),
    cases,
    changeSets: take,
    // Train mode step 5: adopt the `planned` ones, then up to `max`, each only
    // while the run is younger than `stopNewChangeSetsAfterMinutes` and
    // `bash scripts/disk-floor.sh build` passes (lib/train.mjs mayAdoptNext).
    changeSetLimits: {
      ...changeSetLimits(trainPolicy),
      stopNewChangeSetsAfterMinutes:
        trainPolicy.stopNewChangeSetsAfterMinutes ?? null,
    },
    waiting: wait,
    branch: names.branch,
    worktree: names.worktree,
    greenTag: names.tag,
    planFile: fill(trainPolicy.planFile),
    ...action,
  };
  const text = JSON.stringify(plan, null, 2);
  if (opt('out')) writeFileSync(opt('out'), text + '\n');
  if (flag('json')) {
    console.log(text);
  } else {
    console.log(
      `train ${date}: ${action.action.toUpperCase()} — ${action.why}`,
    );
    console.log(
      `  head ${head.slice(0, 9)}; last train ${since.ref.slice(0, 9)} (${
        since.how
      })`,
    );
    console.log(
      `  merges: ${
        merges.map(m => (m.pr ? `#${m.pr}` : m.sha.slice(0, 9))).join(', ') ||
        'none'
      }`,
    );
    console.log(
      `  changed paths: ${paths.length}${
        plan.native ? ' (native: both builds)' : ''
      }`,
    );
    console.log(
      `  cases: ${
        cases.source === 'pr-contract'
          ? (cases.cases || []).map(c => c.id || c).join(', ')
          : `Stage 1 + the plan file areas (${cases.why})`
      }`,
    );
    console.log(
      `  change sets: ${
        take
          .map(
            c =>
              `#${c.number} ${c.kind} (${
                c.tier === 'planned' ? 'planned' : 'if time allows'
              })`,
          )
          .join(', ') || 'none'
      }`,
    );
    console.log(
      `  limits: ${plan.changeSetLimits.planned} planned, at most ${
        plan.changeSetLimits.max
      }; each only while the run is younger than ${
        plan.changeSetLimits.stopNewChangeSetsAfterMinutes ?? '∞'
      } min and disk-floor.sh build passes`,
    );
    for (const c of take)
      console.log(
        `  #${c.number} cases: ${
          c.cases.source === 'pr-contract'
            ? `areas ${(c.cases.areas || []).join(', ') || 'none'}; ${
                (c.cases.cases || []).map(x => x.id).join(', ') ||
                'Stage 1 only'
              }`
            : `Stage 1 + the plan file areas (${c.cases.why})`
        }`,
      );
    for (const w of wait)
      console.log(`  waits: #${w.number} ${w.kind} — ${w.why}`);
  }
  process.exit(action.action === 'run' ? 0 : 3);
} catch (e) {
  console.error(`train-plan: FAIL ${e.message}`);
  process.exit(1);
}
