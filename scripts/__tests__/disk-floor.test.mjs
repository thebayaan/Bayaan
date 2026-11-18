#!/usr/bin/env node
// @ai
//
// scripts/__tests__/disk-floor.test.mjs
// -------------------------------------
// scripts/disk-floor.sh checks free disk against runLimits.diskFloorGB.<kind>. The
// auto-sprint held before its iOS build on 2026-11-10, 11-11 and 11-14, because the
// check after the Android half used the full both-platform floor (issue #944). The
// `build-ios` mode reads its own, smaller floor (diskFloorGB.buildIos).
//
// Run:  node --test scripts/__tests__/disk-floor.test.mjs
//
// Each test copies disk-floor.sh into a fake repository in a new temporary folder, with a
// stub limits hook. A floor of 0 GB never reaches the purge. The two purge tests stub the
// purge scripts and point HOME and TMPDIR into the temporary folder, so the script never
// deletes a real file.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const SCRIPTS = join(dirname(fileURLToPath(import.meta.url)), '..');
const REPO = join(SCRIPTS, '..');

function fakeRepo(diskFloorGB) {
  const base = mkdtempSync(join(tmpdir(), 'disk-floor-'));
  mkdirSync(join(base, 'scripts'), {recursive: true});
  mkdirSync(join(base, '.claude', 'hooks'), {recursive: true});
  copyFileSync(join(SCRIPTS, 'disk-floor.sh'), join(base, 'scripts', 'disk-floor.sh'));
  writeFileSync(
    join(base, '.claude', 'hooks', 'qariah-run-limits.cjs'),
    `console.log(JSON.stringify({source: 'stub', limits: {diskFloorGB: ${JSON.stringify(diskFloorGB)}}}));\n`,
  );
  return base;
}

function run(base, kind) {
  return spawnSync('bash', [join(base, 'scripts', 'disk-floor.sh'), kind], {
    encoding: 'utf8',
    env: {...process.env, QARIAH_RUN_STATE_DIR: join(base, 'state')},
  });
}

test('build-ios reads diskFloorGB.buildIos, not the build floor', () => {
  const base = fakeRepo({build: 0, buildIos: 0, other: 0});
  try {
    const r = run(base, 'build-ios');
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /disk-floor: OK \(\d+ GB free, build-ios floor 0 GB\)/);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

test('build-ios fails when buildIos is not set, and names the key', () => {
  const base = fakeRepo({build: 0, other: 0});
  try {
    const r = run(base, 'build-ios');
    assert.equal(r.status, 1);
    assert.match(r.stderr, /runLimits\.diskFloorGB\.buildIos is not set/);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

test('build and other keep their keys; an unknown mode is a usage error', () => {
  const base = fakeRepo({build: 0, buildIos: 0, other: 0});
  try {
    assert.match(run(base, 'build').stdout, /build floor 0 GB/);
    assert.match(run(base, 'other').stdout, /other floor 0 GB/);
    const bad = run(base, 'ios');
    assert.equal(bad.status, 2);
    assert.match(bad.stderr, /<build\|build-ios\|other>/);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

// Below its floor, `build-ios` runs the same purge as `build`, and `other` never purges.
// The purge scripts are stubs that only write a marker, and HOME and TMPDIR point into
// the temporary folder, so the cache purge (rm -rf under $HOME) cannot reach a real file.
function purgeRepo(diskFloorGB) {
  const base = fakeRepo(diskFloorGB);
  mkdirSync(join(base, 'home'), {recursive: true});
  mkdirSync(join(base, 'tmp'), {recursive: true});
  for (const name of ['prune-held-trees.mjs', 'disk-purge.mjs']) {
    writeFileSync(
      join(base, 'scripts', name),
      `import {writeFileSync} from 'node:fs';\nwriteFileSync(${JSON.stringify(join(base, `${name}.ran`))}, process.argv.slice(2).join(' '));\n`,
    );
  }
  return base;
}

function runIn(base, kind) {
  return spawnSync('bash', [join(base, 'scripts', 'disk-floor.sh'), kind], {
    encoding: 'utf8',
    env: {
      ...process.env,
      HOME: join(base, 'home'),
      TMPDIR: join(base, 'tmp'),
      QARIAH_RUN_STATE_DIR: join(base, 'state'),
    },
  });
}

test('build-ios below its floor purges like build, then fails with its own floor', () => {
  const huge = 999999;
  const base = purgeRepo({build: 0, buildIos: huge, other: 0});
  try {
    const r = runIn(base, 'build-ios');
    assert.equal(r.status, 1, r.stdout + r.stderr);
    assert.match(r.stdout, new RegExp(`below the ${huge} GB build-ios floor`));
    assert.ok(existsSync(join(base, 'prune-held-trees.mjs.ran')));
    assert.equal(readFileSync(join(base, 'disk-purge.mjs.ran'), 'utf8'), '--releases');
    assert.match(r.stderr, new RegExp(`A build-ios step needs ${huge} GB`));
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

test('other below its floor fails and never purges', () => {
  const base = purgeRepo({build: 0, buildIos: 0, other: 999999});
  try {
    const r = runIn(base, 'other');
    assert.equal(r.status, 1);
    assert.equal(existsSync(join(base, 'prune-held-trees.mjs.ran')), false);
    assert.equal(existsSync(join(base, 'disk-purge.mjs.ran')), false);
  } finally {
    rmSync(base, {recursive: true, force: true});
  }
});

test('the policy sets an iOS floor below the both-platform floor', () => {
  const policy = JSON.parse(
    readFileSync(join(REPO, 'docs', 'operations', 'auto-sprint-policy.json'), 'utf8'),
  );
  const f = policy.runLimits.diskFloorGB;
  assert.ok(f.buildIos > 0 && f.buildIos < f.build, JSON.stringify(f));
});

test('the auto-sprint task checks build-ios before the iOS build', () => {
  const task = readFileSync(
    join(REPO, '.claude', 'scheduled-tasks', 'qariah-daily-auto-sprint', 'SKILL.md'),
    'utf8',
  );
  assert.match(task, /disk-floor\.sh build-ios/);
  assert.doesNotMatch(task, /Run it again before the iOS archive/);
});
