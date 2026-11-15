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
// stub limits hook. Every floor in a stub is 0 GB, so no test can reach the purge: the
// script never deletes anything here.
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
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
