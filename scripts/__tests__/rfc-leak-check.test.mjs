#!/usr/bin/env node
// @ai
//
// scripts/__tests__/rfc-leak-check.test.mjs
// Run:  node --test scripts/__tests__/rfc-leak-check.test.mjs
//
// scripts/rfc-leak-check.sh must find fork-internal text in every place that a
// push of an upstream branch publishes. These places are: each commit's added
// lines, file names and message; uncommitted and untracked files; and extra
// files such as the PR body. Each test builds a throwaway git repo under the
// OS temp directory. Its `base` branch stands for upstream/develop.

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
// No global or system git config: a user's commit.gpgsign or merge.ff=only
// must not change these tests.
const GIT_ENV = {
  ...process.env,
  GIT_CONFIG_GLOBAL: '/dev/null',
  GIT_CONFIG_NOSYSTEM: '1',
};
const git = (...args) =>
  execFileSync(
    'git',
    ['-c', 'user.name=t', '-c', 'user.email=t@example.com', ...args],
    {cwd: repo, encoding: 'utf8', env: GIT_ENV},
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
    env: {...GIT_ENV, ...env},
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

  it('still works when git forces colour output (color.ui)', () => {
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

  it('allows a link to the public fork in the PR text', () => {
    const body = path.join(repo, '..', `${path.basename(repo)}.pr.md`);
    writeFileSync(
      body,
      'RFC-021: a seam\nFull text: https://github.com/omar-zarka/Bayaan/blob/rfc/021-a/docs/rfcs/021-a.md\n',
    );
    try {
      const {status, out} = check([body]);
      assert.equal(status, 0, out);
    } finally {
      rmSync(body, {force: true});
    }
  });

  it('finds a link to a private fork repo', () => {
    commit(
      'docs/rfcs/021-sample.md',
      'See omar-zarka/qariah-v2#12\n',
      'RFC-021',
    );
    const {status} = check();
    assert.equal(status, 1);
  });

  for (const line of [
    'Landed in S41.',
    'S41, then more',
    'S41: done',
    "S41's rule",
    'S41-era work',
    'tech debt #36',
    'see QARIAHV2-1Y',
  ]) {
    it(`finds ${JSON.stringify(line)}`, () => {
      commit('docs/rfcs/021-sample.md', `${line}\n`, 'RFC-021');
      const {status, out} = check();
      assert.equal(status, 1, out);
    });
  }

  it('does not flag SVG path data with spaces', () => {
    commit(
      'docs/rfcs/assets/021-b.svg',
      '<path d="M0 0 S50 50 60 60"/>\n',
      'm',
    );
    const {status, out} = check();
    assert.equal(status, 0, out);
  });

  it('finds a TECH_DEBT id in a merge commit message', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'RFC-021');
    git('switch', '-q', '-c', 'side', 'base');
    commit('docs/rfcs/021-side.md', 'side\n', 'side');
    git('switch', '-q', 'rfc/021-sample');
    git('merge', '-q', '--no-ff', '-m', 'Merge side (TECH_DEBT #190)', 'side');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the message of commit/);
  });

  it('finds a leak that a merged fork branch adds', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'RFC-021');
    git('switch', '-q', '-c', 'side', 'base');
    commit('notes/x.md', 'Sprint 23 notes\n', 'side');
    git('switch', '-q', 'rfc/021-sample');
    git('merge', '-q', '--no-ff', '-m', 'Merge side', 'side');
    const {status} = check();
    assert.equal(status, 1);
  });

  it('still works when git forces diff colour', () => {
    git('config', 'color.diff', 'always');
    commit('docs/rfcs/021-sample.md', 'See planning/x.md\n', 'RFC-021');
    const {status} = check();
    assert.equal(status, 1);
  });

  it('scans a file that .gitattributes marks -diff', () => {
    commit('.gitattributes', '*.svg -diff\n', 'attrs');
    commit('docs/rfcs/assets/021-c.svg', '<svg>Sprint-23</svg>\n', 'mock');
    const {status} = check();
    assert.equal(status, 1);
  });

  it('scans an added line whose text starts with "++ "', () => {
    commit('docs/rfcs/021-sample.md', '++ planning/x.md\n', 'RFC-021');
    const {status} = check();
    assert.equal(status, 1);
  });

  it('reads an untracked file whose name has a quote character', () => {
    write('docs/rfcs/assets/021-"q".svg', '<svg>Sprint-23</svg>\n');
    const {status, out} = check();
    assert.equal(status, 1, out);
  });

  it('finds a sprint label in the branch name', () => {
    git('switch', '-q', '-c', 'rfc/021-sprint-43-mock');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the branch name/);
  });

  it('refuses an allow-list entry shorter than 7 characters', () => {
    const {status} = check([], {RFC_LEAK_ALLOW_COMMITS: 'a'});
    assert.equal(status, 2);
  });

  it('scans text after a binary file under a UTF-8 locale', () => {
    const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0xff, 0xfe, 0x00, 0xc3]);
    mkdirSync(path.join(repo, 'assets'), {recursive: true});
    writeFileSync(path.join(repo, 'assets', 'x.png'), png);
    write('docs/rfcs/021-sample.md', 'Shipped in Sprint 23.\n');
    git('add', '-A');
    git('commit', '-q', '-m', 'RFC-021');
    const {status, out} = check([], {LANG: 'en_US.UTF-8', LC_ALL: ''});
    assert.equal(status, 1, out);
  });

  for (const line of [
    'Done in sprints 7, 10, 13.',
    'See the divergence-ledger row 61.',
    'Tracked in active-sprints.',
    "Qariah's qariah-main branch removes the swap.",
    'Walkthrough on a Galaxy A55, TF-1036',
    "Qariah's ledger rows record it.",
    'Link: ../../planning/x.md',
  ]) {
    it(`finds ${JSON.stringify(line)}`, () => {
      commit('docs/rfcs/021-sample.md', `${line}\n`, 'RFC-021');
      const {status, out} = check();
      assert.equal(status, 1, out);
    });
  }

  it('keeps the S-label rule on a line with an id attribute', () => {
    commit(
      'docs/rfcs/assets/021-d.svg',
      '<svg><path d="M0 0 S50 50"/><text id="t1">S41 mock</text></svg>\n',
      'mock',
    );
    const {status, out} = check();
    assert.equal(status, 1, out);
  });

  it('finds text written in a merge conflict resolution', () => {
    commit('docs/rfcs/021-sample.md', 'A\n', 'RFC-021');
    git('switch', '-q', '-c', 'side', 'base');
    commit('docs/rfcs/021-sample.md', 'B\n', 'side');
    git('switch', '-q', 'rfc/021-sample');
    try {
      git('merge', '-q', 'side');
    } catch {
      /* the conflict is expected */
    }
    write('docs/rfcs/021-sample.md', 'A and B, per Sprint 23\n');
    git('add', '-A');
    git('commit', '-q', '--no-edit');
    const {status, out} = check();
    assert.equal(status, 1, out);
    assert.match(out, /LEAK in the net change of the branch/);
  });

  it('exits 2 on a detached HEAD', () => {
    commit('docs/rfcs/021-sample.md', '# RFC-021\n', 'RFC-021');
    git('switch', '-q', '--detach');
    const {status, out} = check();
    assert.equal(status, 2, out);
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
