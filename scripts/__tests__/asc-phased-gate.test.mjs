#!/usr/bin/env node
// @ai
//
// scripts/__tests__/asc-phased-gate.test.mjs
// ------------------------------------------
// `asc-phased-release.mjs status --require` refuses an App Store version that
// has no phased release (TECH_DEBT #188). The rules are pure, so they run here
// with no network. A last group runs the real script for the argument and
// environment errors, which exit before any request.
//
// Run:  node --test scripts/__tests__/asc-phased-gate.test.mjs

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {
  evaluateRequire,
  isReleasedState,
  parseArgs,
} from '../lib/asc-phased-gate.mjs';

const SCRIPT = fileURLToPath(
  new URL('../asc-phased-release.mjs', import.meta.url),
);

const live = (versionString, state = 'READY_FOR_SALE') => ({
  versionString,
  state,
  phased: {attributes: {phasedReleaseState: 'COMPLETE'}},
});
const waiting = (versionString, state, phased = null) => ({
  versionString,
  state,
  phased,
});

describe('isReleasedState', () => {
  it('knows the states of a version that is out', () => {
    for (const s of [
      'READY_FOR_SALE',
      'READY_FOR_DISTRIBUTION',
      'REPLACED_WITH_NEW_VERSION',
    ]) {
      assert.equal(isReleasedState(s), true, s);
    }
  });

  it('counts every other state, and an unknown state, as not released', () => {
    for (const s of [
      'PREPARE_FOR_SUBMISSION',
      'WAITING_FOR_REVIEW',
      'IN_REVIEW',
      'PENDING_DEVELOPER_RELEASE',
      'REJECTED',
      'SOMETHING_NEW_FROM_APPLE',
      undefined,
    ]) {
      assert.equal(isReleasedState(s), false, String(s));
    }
  });
});

describe('evaluateRequire', () => {
  it('refuses a waiting version that has no phased release', () => {
    const r = evaluateRequire([
      waiting('3.2.2', 'PREPARE_FOR_SUBMISSION'),
      live('3.2.1'),
    ]);
    assert.equal(r.exitCode, 1);
    const text = r.lines.join('\n');
    assert.match(
      text,
      /REFUSED: iOS 3\.2\.2 \(state=PREPARE_FOR_SUBMISSION\) has NO phased release/,
    );
    assert.match(text, /--allow-no-phased-release/);
    assert.match(text, /#188/);
  });

  it('passes a waiting version that has a phased release, whatever its state', () => {
    for (const phasedReleaseState of [
      'INACTIVE',
      'ACTIVE',
      'PAUSED',
      'COMPLETE',
    ]) {
      const r = evaluateRequire([
        waiting('3.2.2', 'WAITING_FOR_REVIEW', {
          attributes: {phasedReleaseState},
        }),
        live('3.2.1'),
      ]);
      assert.equal(r.exitCode, 0, phasedReleaseState);
      assert.match(
        r.lines.join('\n'),
        new RegExp(`phased release \\(${phasedReleaseState}\\)`),
      );
    }
  });

  it('ignores a released version that has no phased release (history)', () => {
    const r = evaluateRequire([
      waiting('3.2.2', 'IN_REVIEW', {
        attributes: {phasedReleaseState: 'INACTIVE'},
      }),
      {versionString: '3.0.1', state: 'READY_FOR_SALE', phased: null},
    ]);
    assert.equal(r.exitCode, 0);
    assert.doesNotMatch(r.lines.join('\n'), /3\.0\.1/);
  });

  it('refuses when ANY waiting version has no phased release', () => {
    const r = evaluateRequire([
      waiting('3.2.3', 'PREPARE_FOR_SUBMISSION'),
      waiting('3.2.2', 'REJECTED', {
        attributes: {phasedReleaseState: 'INACTIVE'},
      }),
    ]);
    assert.equal(r.exitCode, 1);
    assert.match(r.lines.join('\n'), /REFUSED: iOS 3\.2\.3/);
  });

  it('refuses an unknown state without a phased release (fails closed)', () => {
    const r = evaluateRequire([waiting('3.2.2', 'SOMETHING_NEW_FROM_APPLE')]);
    assert.equal(r.exitCode, 1);
  });

  it('passes with a warning when --allow-no-phased-release is set', () => {
    const r = evaluateRequire(
      [waiting('3.2.2', 'PREPARE_FOR_SUBMISSION'), live('3.2.1')],
      {allowNone: true},
    );
    assert.equal(r.exitCode, 0);
    const text = r.lines.join('\n');
    assert.match(text, /WARNING: iOS 3\.2\.2/);
    assert.match(text, /100%/);
    assert.doesNotMatch(text, /REFUSED/);
  });

  it('refuses when no version is waiting, and says why, even with the allow flag', () => {
    for (const allowNone of [false, true]) {
      const r = evaluateRequire([live('3.2.1')], {allowNone});
      assert.equal(r.exitCode, 1);
      assert.match(
        r.lines.join('\n'),
        /no App Store version is waiting for release \(newest: 3\.2\.1, state=READY_FOR_SALE\)/,
      );
    }
  });

  it('refuses an empty version list', () => {
    const r = evaluateRequire([]);
    assert.equal(r.exitCode, 1);
    assert.match(
      r.lines.join('\n'),
      /no App Store version is waiting for release\./,
    );
  });
});

describe('parseArgs', () => {
  it('defaults to status', () => {
    assert.deepEqual(parseArgs([]), {
      cmd: 'status',
      require: false,
      allowNone: false,
      error: null,
    });
  });

  it('reads status --require and the allow flag, in any order', () => {
    for (const argv of [
      ['status', '--require'],
      ['--require', 'status'],
      ['--require'],
    ]) {
      const a = parseArgs(argv);
      assert.equal(a.error, null, argv.join(' '));
      assert.equal(a.cmd, 'status');
      assert.equal(a.require, true);
    }
    const b = parseArgs(['status', '--require', '--allow-no-phased-release']);
    assert.equal(b.error, null);
    assert.equal(b.allowNone, true);
  });

  it('keeps pause, resume and complete as they were', () => {
    for (const cmd of ['pause', 'resume', 'complete']) {
      assert.equal(parseArgs([cmd]).error, null, cmd);
    }
  });

  it('rejects an unknown command, an unknown flag and an extra word', () => {
    assert.match(parseArgs(['launch']).error, /usage/);
    assert.match(
      parseArgs(['status', '--bogus']).error,
      /unknown option: --bogus/,
    );
    assert.match(
      parseArgs(['status', 'pause']).error,
      /unexpected argument: pause/,
    );
  });

  it('rejects the require flags on a command that changes state', () => {
    for (const cmd of ['pause', 'resume', 'complete']) {
      assert.match(
        parseArgs([cmd, '--require']).error,
        /belong to "status"/,
        cmd,
      );
    }
  });

  it('rejects the allow flag without --require', () => {
    assert.match(
      parseArgs(['status', '--allow-no-phased-release']).error,
      /only works together with --require/,
    );
  });
});

describe('the script', () => {
  // These runs exit before any network request.
  const run = (args, env = {}) =>
    spawnSync(process.execPath, [SCRIPT, ...args], {
      encoding: 'utf8',
      env: {
        PATH: process.env.PATH,
        HOME: process.env.HOME,
        ...env,
      },
    });

  it('exits 2 with a usage message on a bad option', () => {
    const r = run(['status', '--bogus']);
    assert.equal(r.status, 2);
    assert.match(r.stderr, /unknown option: --bogus/);
  });

  it('exits 2 when --require has no App Store Connect key set', () => {
    const r = run(['status', '--require']);
    assert.equal(r.status, 2);
    assert.match(r.stderr, /APP_STORE_CONNECT_API_KEY_ID/);
  });
});
