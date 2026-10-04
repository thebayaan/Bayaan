#!/usr/bin/env node
// @ai
//
// scripts/__tests__/rfc-leak-check.test.mjs
// Run:  node --test scripts/__tests__/rfc-leak-check.test.mjs
//
// scripts/rfc-leak-check.sh must find fork-internal text in every place that a
// push of an upstream branch publishes: each commit's added lines and file
// names, each commit message, uncommitted and untracked files, and extra files
// such as the PR body. Each test builds a throwaway git repo under the OS temp
// directory. Its `base` branch stands for upstream/develop.

import {describe, it, beforeEach, afterEach} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {
  mkdtempSync,
  mkdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SCRIPT = path.join(HERE, '..', 'rfc-leak-check.sh');

// The first storage token, read from check-url-leaks.sh so this file holds no
// copy of it.
const TOKEN = readFileSync(
  path.join(HERE, '..', 'check-url-leaks.sh'),
  'utf8',
).match(/^GATE_TOKENS='([^'|]+)/m)[1];

let repo;
const git = (...args) =>
  execFileSync(
    'git',
    ['-c', 'user.name=t', '-c', 'user.email=t@example.com', ...args],
    {cwd: repo, encoding: 'utf8'},
  );
const write = (rel, text) => {
  mkdirSync(path.dirname(path.join(repo, rel)), {recursive: true});
  writeFileSync(path.join(repo, rel), text);
};
const commit = (rel, text, msg) => {
  write(rel, text);
  git('add', '-A');
  git('commit', '-q', '-m', msg);
};
const check = (extra = [], env = {}) => {
  const r = spawnSync('bash', [SCRIPT, repo, 'base', ...extra], {
    encoding: 'utf8',
    env: {...process.env, ...env},
  });
  return {status: r.status, out: `${r.stdout}${r.stderr}`};
};

beforeEach(() => {
  repo = mkdtempSync(path.join(os.tmpdir(), 'rfc-leak-'));
  git('init', '-q', '-b', 'base');
  commit('README.md', 'upstream\n', 'base');
  git('switch', '-q', '-c', 'rfc/021-sample');
});

afterEach(() => {
  rmSync(repo, {recursive: true, force: true});
});

describe('rfc-leak-check.sh', () => {
  it('passes a clean RFC', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\nA config seam.\n', 'RFC-021');
    const {status, out} = check();
    assert.equal(status, 0, out);
    assert.match(out, /CLEAN/);
  });

  it('finds a leak that a later commit removed (the push sends both)', () => {
    commit(
      'docs/rfcs/021-sample.md',
      '# RFC-021\nShipped in Sprint-23.\n',
      'a',
    );
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'b');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the lines that commit/);
  });

  it('finds a TECH_DEBT id in a commit message', () => {
    commit(
      'docs/rfcs/021-sample.md',
      '# RFC-021\n',
      'RFC-021 (TECH_DEBT #190)',
    );
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the message of commit/);
  });

  it('finds a fork path in an uncommitted change', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'RFC-021');
    write('docs/rfcs/021-sample.md', '# RFC-021\nSee planning/x.md\n');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the uncommitted changes/);
  });

  it('finds a storage token in an untracked file', () => {
    write('docs/rfcs/assets/021-states.svg', `<svg><!-- ${TOKEN} --></svg>\n`);
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the untracked file docs\/rfcs\/assets/);
  });

  it('finds a sprint label in an untracked file name', () => {
    write('docs/rfcs/assets/021-sprint43-mock.svg', '<svg/>\n');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the untracked file names/);
  });

  it('finds a leak in an extra file (the PR body)', () => {
    const body = path.join(repo, '..', `${path.basename(repo)}.pr.md`);
    writeFileSync(body, 'RFC-021. Context: S41 work.\n');
    try {
      const {status, out} = check([body]);
      assert.equal(status, 1, out);
    } finally {
      rmSync(body, {force: true});
    }
  });

  it('ignores upstream changes after the branch point (stale base)', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'RFC-021');
    git('switch', '-q', 'base');
    commit('lib/s3.md', 'Uses the S3-compatible API. Sprint-9 notes.\n', 'up');
    git('switch', '-q', 'rfc/021-sample');
    git('merge', '-q', '--no-edit', 'base');
    const {status, out} = check();
    assert.equal(status, 0, out);
  });

  it('does not flag SVG path data or S3', () => {
    commit(
      'docs/rfcs/assets/021-a.svg',
      '<svg><path d="M0,0 C10,10 S50,50 60,60"/></svg>\nS3 bucket\n',
      'RFC-021 mock',
    );
    const {status, out} = check();
    assert.equal(status, 0, out);
  });

  it('still works when git forces colour output', () => {
    git('config', 'color.ui', 'always');
    commit('docs/rfcs/021-sample.md', 'See planning/x.md\n', 'RFC-021');
    const {status, out} = check();
    assert.equal(status, 1, out);
  });

  it('skips a commit on the allow list', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'RFC-021 (Sprint 44)');
    const sha = git('rev-parse', 'HEAD').trim();
    const {status, out} = check([], {RFC_LEAK_ALLOW_COMMITS: sha.slice(0, 10)});
    assert.equal(status, 0, out);
  });

  it('exits 2 when the worktree or the base ref does not exist', () => {
    const r1 = spawnSync('bash', [SCRIPT, path.join(repo, 'nope'), 'base'], {
      encoding: 'utf8',
    });
    assert.equal(r1.status, 2);
    const r2 = spawnSync('bash', [SCRIPT, repo, 'no-such-ref'], {
      encoding: 'utf8',
    });
    assert.equal(r2.status, 2);
  });
});
