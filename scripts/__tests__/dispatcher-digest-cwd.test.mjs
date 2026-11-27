// @ai
//
// scripts/__tests__/dispatcher-digest-cwd.test.mjs — work order #1227.
// The Dispatcher task runs from ~/claude, which is not a git checkout. The
// owner-address lookup must find <main checkout>/.env.local from the folder of
// the script, not from the process cwd. Before #1227 it ran git in the cwd,
// found no checkout, and the digest was never due.

import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync, execFileSync} from 'node:child_process';
import {cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const SCRIPTS = fileURLToPath(new URL('..', import.meta.url));

describe('dispatcher-digest owner-address from a cwd outside git', () => {
  it('reads .env.local of the checkout that holds the script', () => {
    const base = mkdtempSync(join(tmpdir(), 'qariah-digest-cwd-'));
    try {
      // A fake main checkout with its own .env.local and a copy of the script.
      const repo = join(base, 'repo');
      mkdirSync(join(repo, 'scripts'), {recursive: true});
      execFileSync('git', ['init', '-q', repo]);
      cpSync(join(SCRIPTS, 'lib'), join(repo, 'scripts', 'lib'), {
        recursive: true,
      });
      cpSync(
        join(SCRIPTS, 'dispatcher-digest.mjs'),
        join(repo, 'scripts', 'dispatcher-digest.mjs'),
      );
      writeFileSync(
        join(repo, '.env.local'),
        'QARIAH_OWNER_EMAIL=owner@example.test\n',
      );
      // The process cwd: a folder that is not in any git checkout.
      const outside = join(base, 'outside');
      mkdirSync(outside);
      const env = {...process.env, GIT_CEILING_DIRECTORIES: base};
      delete env.QARIAH_OWNER_EMAIL;
      const r = spawnSync(
        process.execPath,
        [
          join(repo, 'scripts', 'dispatcher-digest.mjs'),
          'owner-address',
          '--print',
        ],
        {cwd: outside, env, encoding: 'utf8'},
      );
      assert.equal(r.status, 0, r.stderr);
      assert.equal(r.stdout.trim(), 'owner@example.test');
    } finally {
      rmSync(base, {recursive: true, force: true});
    }
  });
});
