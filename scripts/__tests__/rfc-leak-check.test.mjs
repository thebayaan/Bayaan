#!/usr/bin/env node
// @ai
//
// scripts/__tests__/rfc-leak-check.test.mjs
// Run:  node --test scripts/__tests__/rfc-leak-check.test.mjs
//
// scripts/rfc-leak-check.sh must find fork-internal text in every place that
// an upstream RFC branch publishes: the changed lines, untracked files and the
// commit messages. Each test builds a throwaway git repo under the OS temp
// directory, with a `base` branch for upstream/develop.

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
const check = () => {
  const r = spawnSync('bash', [SCRIPT, repo, 'base'], {encoding: 'utf8'});
  return {status: r.status, out: `${r.stdout}${r.stderr}`};
};

beforeEach(() => {
  repo = mkdtempSync(path.join(os.tmpdir(), 'rfc-leak-'));
  git('init', '-q', '-b', 'base');
  write('README.md', 'upstream\n');
  git('add', '.');
  git('commit', '-q', '-m', 'base');
  git('switch', '-q', '-c', 'rfc/021-sample');
});

afterEach(() => {
  rmSync(repo, {recursive: true, force: true});
});

describe('rfc-leak-check.sh', () => {
  it('passes a clean RFC', () => {
    write('docs/rfcs/021-sample.md', '# RFC-021\nA config seam.\n');
    git('add', '.');
    git('commit', '-q', '-m', 'docs(rfc): RFC-021 sample');
    const {status, out} = check();
    assert.equal(status, 0, out);
    assert.match(out, /CLEAN/);
  });

  it('finds a sprint label in a committed line', () => {
    write('docs/rfcs/021-sample.md', '# RFC-021\nShipped in Sprint-23.\n');
    git('add', '.');
    git('commit', '-q', '-m', 'docs(rfc): RFC-021 sample');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the changed lines/);
  });

  it('finds a fork path in an uncommitted change', () => {
    write('docs/rfcs/021-sample.md', '# RFC-021\n');
    git('add', '.');
    git('commit', '-q', '-m', 'docs(rfc): RFC-021 sample');
    write('docs/rfcs/021-sample.md', '# RFC-021\nSee planning/x.md\n');
    const {status, out} = check();
    assert.equal(status, 1, out);
  });

  it('finds a storage token in an untracked file', () => {
    write('docs/rfcs/assets/021-states.svg', `<svg><!-- ${TOKEN} --></svg>\n`);
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(
      out,
      /LEAK in the untracked file docs\/rfcs\/assets\/021-states\.svg/,
    );
  });

  it('finds a TECH_DEBT id in a commit message', () => {
    write('docs/rfcs/021-sample.md', '# RFC-021\n');
    git('add', '.');
    git('commit', '-q', '-m', 'docs(rfc): RFC-021 (TECH_DEBT #190)');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the commit messages/);
  });

  it('exits 2 when the worktree does not exist', () => {
    const r = spawnSync(
      'bash',
      [SCRIPT, path.join(repo, 'no-such-dir'), 'base'],
      {encoding: 'utf8'},
    );
    assert.equal(r.status, 2);
  });

  it('exits 2 when the base ref does not exist', () => {
    const r = spawnSync('bash', [SCRIPT, repo, 'no-such-ref'], {
      encoding: 'utf8',
    });
    assert.equal(r.status, 2);
  });
});
