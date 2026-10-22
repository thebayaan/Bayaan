#!/usr/bin/env node
// @ai
//
// scripts/__tests__/check-url-leaks.test.mjs
// -------------------------------------------
// Node built-in test runner (node:test + node:assert) for
// scripts/check-url-leaks.sh and for the workflow that runs it on every pull
// request and every push to qariah-main (TECH_DEBT #189).
//
// Run:  node --test scripts/__tests__/check-url-leaks.test.mjs
//       npm run test:scripts   (all the script tests)
//
// The script tests run it inside a throw-away git repository, so they never
// read the real tree. This file contains a literal storage token on purpose.
// That token makes publish-to-public.sh strip this file from the public
// mirror, together with the script that it tests.

import {describe, it, before, after} from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const REPO = fileURLToPath(new URL('../..', import.meta.url));
const SCRIPT = join(REPO, 'scripts', 'check-url-leaks.sh');
const WORKFLOW = join(REPO, '.github', 'workflows', 'url-leak-guard.yml');

// A real-looking storage host. The guard must reject it.
const LEAK = 'https://pub-0123456789abcdef.r2.dev/audio/001.mp3';

let sandbox;
let seq = 0;

// Make a fresh git repository that holds the given files (path → text), run
// the script inside it, and return the result. `track: false` leaves the
// files untracked, to prove that the scan also reads a new, uncommitted file.
function runGuard(files, {track = true} = {}) {
  const dir = join(sandbox, `repo-${seq++}`);
  mkdirSync(dir, {recursive: true});
  const git = args => spawnSync('git', args, {cwd: dir, encoding: 'utf8'});
  assert.equal(git(['init', '-q']).status, 0, 'git init failed');
  for (const [path, text] of Object.entries(files)) {
    const full = join(dir, path);
    mkdirSync(dirname(full), {recursive: true});
    writeFileSync(full, text);
  }
  if (track) assert.equal(git(['add', '-A']).status, 0, 'git add failed');
  const res = spawnSync('bash', [SCRIPT], {cwd: dir, encoding: 'utf8'});
  return {status: res.status, out: res.stdout, err: res.stderr};
}

describe('check-url-leaks.sh', () => {
  before(() => {
    sandbox = mkdtempSync(join(tmpdir(), 'check-url-leaks-'));
  });
  after(() => {
    rmSync(sandbox, {recursive: true, force: true});
  });

  it('passes on a tree with no storage token', () => {
    const r = runGuard({'src/a.ts': 'export const a = 1;\n'});
    assert.equal(r.status, 0, r.err);
    assert.match(r.out, /no storage-origin tokens/);
  });

  it('fails on a storage host in app source', () => {
    const r = runGuard({'src/leak.ts': `export const u = '${LEAK}';\n`});
    assert.equal(r.status, 1);
    assert.match(r.err, /src\/leak\.ts/);
  });

  it('fails on a storage host in a docs file (the #189 case)', () => {
    const r = runGuard({
      'docs/operations/state.md': `The bucket is at ${LEAK}.\n`,
    });
    assert.equal(r.status, 1);
    assert.match(r.err, /docs\/operations\/state\.md/);
  });

  it('fails on a storage host in a JSON state file', () => {
    const r = runGuard({
      'docs/operations/active-rollout.json': `{"host": "${LEAK}"}\n`,
    });
    assert.equal(r.status, 1);
    assert.match(r.err, /active-rollout\.json/);
  });

  it('also reads a new file that is not tracked yet', () => {
    const r = runGuard(
      {'src/new.ts': `export const u = '${LEAK}';\n`},
      {track: false},
    );
    assert.equal(r.status, 1);
    assert.match(r.err, /src\/new\.ts/);
  });

  it('ignores a workspace-only path that publish strips (planning/)', () => {
    const r = runGuard({'planning/notes.md': `See ${LEAK}\n`});
    assert.equal(r.status, 0, r.err);
  });

  it('ignores an ops script that publish strips', () => {
    // A script that holds an infra token is stripped, so its tokens never ship.
    const r = runGuard({
      'scripts/ops-upload.mjs': `const u = '${LEAK}'; // uses PutObjectCommand\n`,
    });
    assert.equal(r.status, 0, r.err);
  });
});

describe('url-leak-guard workflow (TECH_DEBT #189)', () => {
  // Drop comment lines, so the explanation in the header cannot satisfy or
  // break a check.
  const text = readFileSync(WORKFLOW, 'utf8')
    .split('\n')
    .filter(line => !/^\s*#/.test(line))
    .join('\n');

  it('runs on every pull request', () => {
    assert.match(text, /^on:\n(?:[ ]{2}.*\n)*?[ ]{2}pull_request:/m);
  });

  it('runs on every push to qariah-main', () => {
    assert.match(text, /^[ ]{2}push:\n[ ]{4}branches: \[qariah-main\]/m);
  });

  it('has no paths-ignore: a docs-only change must still run it', () => {
    assert.doesNotMatch(text, /paths-ignore|^\s*paths:/m);
  });

  it('runs the script and needs no secret', () => {
    assert.match(text, /run: bash scripts\/check-url-leaks\.sh/);
    assert.doesNotMatch(text, /secrets\./);
  });
});
