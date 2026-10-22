#!/usr/bin/env node
// @ai
//
// scripts/__tests__/check-url-leaks.test.mjs
// -------------------------------------------
// Node built-in test runner (node:test + node:assert) for
// scripts/check-url-leaks.sh, for the gate in scripts/publish-to-public.sh, and
// for the workflow that runs the check on every pull request and every push to
// qariah-main.
//   TECH_DEBT #189: the check runs in CI on non-sprint commits.
//   TECH_DEBT #181: the gate also rejects a secret shape and a storage-provider
//   host that is not a placeholder, so it does not depend on a fixed token list.
//
// Run:  node --test scripts/__tests__/check-url-leaks.test.mjs
//       npm run test:scripts   (all the script tests)
//
// The tests run the scripts inside a throw-away git repository, so they never
// read the real tree. They never run publish-to-public.sh, because that script
// pushes to a public repository. They copy its gate definitions out of the file
// and run the copy. This file contains a literal storage token on purpose.
// That token makes publish-to-public.sh strip this file from the public
// mirror, together with the scripts that it tests.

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
const PUBLISH = join(REPO, 'scripts', 'publish-to-public.sh');
const WORKFLOW = join(REPO, '.github', 'workflows', 'url-leak-guard.yml');

// A real-looking storage host. The guard must reject it.
const LEAK = 'https://pub-0123456789abcdef.r2.dev/audio/001.mp3';

// Secret-shaped test values. They are built from parts, so that no scanner
// reads this file as a real secret. None of them is real.
const PEM_HEADER = ['-----BEGIN ', 'PRIVATE KEY-----'].join('');
const PEM_BODY = 'MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQC7';
const POSTHOG_KEY = ['phc_', 'Ab1'.repeat(14)].join('');
const SENTRY_DSN = [
  'https://',
  '0123456789abcdef0123456789abcdef',
  '@o123456.ingest.de.sentry.io/789',
].join('');
const AWS_KEY = ['AKIA', 'IOSFODNN7EXAMPLE'].join('');

let sandbox;
let seq = 0;

before(() => {
  sandbox = mkdtempSync(join(tmpdir(), 'check-url-leaks-'));
});
after(() => {
  rmSync(sandbox, {recursive: true, force: true});
});

// Make a fresh git repository that holds the given files (path → text).
// `track: false` leaves the files untracked. `commit: true` makes one commit.
function makeRepo(files, {track = true, commit = false} = {}) {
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
  if (commit) {
    const c = git([
      '-c',
      'user.name=test',
      '-c',
      'user.email=test@example.com',
      'commit',
      '-q',
      '-m',
      'fixture',
    ]);
    assert.equal(c.status, 0, c.stderr);
  }
  return dir;
}

// Run scripts/check-url-leaks.sh inside a fresh repository.
function runGuard(files, opts) {
  const dir = makeRepo(files, opts);
  const res = spawnSync('bash', [SCRIPT], {cwd: dir, encoding: 'utf8'});
  return {status: res.status, out: res.stdout, err: res.stderr};
}

describe('check-url-leaks.sh', () => {
  it('passes on a tree with no storage token', () => {
    const r = runGuard({'src/a.ts': 'export const a = 1;\n'});
    assert.equal(r.status, 0, r.err);
    assert.match(r.out, /no storage-origin token/);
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

// ---------------------------------------------------------------------------
// TECH_DEBT #181 — secret shapes and storage-provider hosts.
// ---------------------------------------------------------------------------
describe('check-url-leaks.sh — secret shapes (#181)', () => {
  const secrets = {
    'a private key on its own line': `${PEM_HEADER}\n${PEM_BODY}\n`,
    'a private key with a Windows line end': `${PEM_HEADER}\r\n${PEM_BODY}\r\n`,
    'a private key in a JSON string': `{"private_key": "${PEM_HEADER}\\n${PEM_BODY}"}\n`,
    'a PostHog project key': `const k = '${POSTHOG_KEY}';\n`,
    'a Sentry DSN': `Sentry.init({dsn: '${SENTRY_DSN}'});\n`,
    'an AWS access key id': `const id = '${AWS_KEY}';\n`,
  };
  for (const [name, text] of Object.entries(secrets)) {
    it(`fails on ${name}, names the file, and withholds the value`, () => {
      const r = runGuard({'src/secret.ts': text});
      assert.equal(r.status, 1);
      assert.match(r.err, /src\/secret\.ts/);
      for (const value of [POSTHOG_KEY, SENTRY_DSN, AWS_KEY, PEM_BODY]) {
        assert.ok(!r.err.includes(value), 'the output must not print a secret');
      }
    });
  }

  it('passes on text that only looks like a secret', () => {
    const r = runGuard({
      // The key header inside a longer line and inside a regex literal.
      'src/a.ts': `const e = 'x ${PEM_HEADER}MIIEv'; const re = /${PEM_HEADER}/;\n`,
      // The disabled placeholder, a short phc_ token, and a sentry.io page URL.
      'src/b.ts':
        "const k = 'phc_disabled_placeholder'; const d = 'phc_short';\n" +
        "const u = 'https://sentry.io/organizations/qariah/issues/';\n",
    });
    assert.equal(r.status, 0, r.err);
  });
});

describe('check-url-leaks.sh — storage-provider hosts (#181)', () => {
  const leaks = [
    'https://qariah-prod.s3.amazonaws.com/a.mp3',
    'https://0123456789abcdef.r2.cloudflarestorage.com/bucket',
    'https://qariah-media.blob.core.windows.net/audio',
    'https://qariah-media.s3.us-west-000.backblazeb2.com/a.mp3',
    'https://qariah-media.nyc3.digitaloceanspaces.com/a.mp3',
    'https://qariah-media.s3.wasabisys.com/a.mp3',
  ];
  for (const url of leaks) {
    it(`fails on ${url}`, () => {
      const r = runGuard({'src/host.ts': `export const u = '${url}';\n`});
      assert.equal(r.status, 1);
      assert.match(r.err, /src\/host\.ts/);
      assert.match(r.err, /storage-provider host/);
    });
  }

  const allowed = [
    // The provider's own generic endpoint: the same for every customer.
    'https://s3.wasabisys.com/x',
    'https://s3.us-east-1.amazonaws.com/x',
    'https://s3.dualstack.us-east-1.amazonaws.com/x',
    // An explicit placeholder name.
    'https://your-bucket.s3.amazonaws.com/x',
    'https://YOUR_ACCOUNT_ID.r2.cloudflarestorage.com/x',
    'https://example-bucket.wasabisys.com/x',
    'https://my-bucket.s3.amazonaws.com/x',
  ];
  for (const url of allowed) {
    it(`passes on ${url}`, () => {
      const r = runGuard({'src/host.ts': `export const u = '${url}';\n`});
      assert.equal(r.status, 0, r.err);
    });
  }

  it('does not accept a real bucket name that only starts like a placeholder', () => {
    const r = runGuard({
      'src/host.ts':
        "export const u = 'https://myapp-prod.s3.amazonaws.com/x';\n",
    });
    assert.equal(r.status, 1);
  });
});

// ---------------------------------------------------------------------------
// The gate definitions are copied into two scripts on purpose, so that each
// script stays runnable alone. These tests keep the two copies equal and run
// the publish copy against a repository with one commit.
// ---------------------------------------------------------------------------
const read = file => readFileSync(file, 'utf8');
const assignment = (text, name) => {
  const m = text.match(new RegExp(`^${name}='.*'$`, 'm'));
  assert.ok(m, `${name} is missing`);
  return m[0];
};
const fn = (text, name) => {
  const m = text.match(
    new RegExp(`^${name}\\(\\) \\{\\n[\\s\\S]*?\\n\\}$`, 'm'),
  );
  assert.ok(m, `function ${name} is missing`);
  return m[0];
};

describe('publish-to-public.sh gate is the mirror of the check (#181)', () => {
  const check = read(SCRIPT);
  const publish = read(PUBLISH);

  for (const name of [
    'GATE_TOKENS',
    'SCRIPT_OPS_TOKENS',
    'GATE_SECRET_PATTERNS',
    'GATE_STORAGE_HOST_RE',
    'GATE_STORAGE_HOST_ALLOW',
  ]) {
    it(`${name} is equal in both scripts`, () => {
      assert.equal(assignment(publish, name), assignment(check, name));
    });
  }

  it('storage_host_leaks is equal in both scripts', () => {
    assert.equal(
      fn(publish, 'storage_host_leaks'),
      fn(check, 'storage_host_leaks'),
    );
  });

  it('Gate 4 scans for secret shapes and storage hosts', () => {
    // `-e` matters: the pattern starts with `-----BEGIN`, and without `-e`
    // git grep reads it as an option and prints nothing.
    assert.match(publish, /git grep -lIE -e "\$\{GATE_SECRET_PATTERNS\}"/);
    assert.match(publish, /HOST_LEAKS="\$\(storage_host_leaks /);
    assert.match(publish, /-n "\$\{LEAKS\}\$\{SECRET_FILES\}\$\{HOST_LEAKS\}"/);
  });

  // Run the definitions and the two Gate 4 scan lines, copied from the publish
  // script, in a repository that has one commit (like the published tree).
  function runPublishGate(files) {
    const dir = makeRepo(files, {commit: true});
    const gateLines = ['SECRET_FILES=', 'HOST_LEAKS='].map(prefix => {
      const m = publish.match(new RegExp(`^${prefix}.*$`, 'm'));
      assert.ok(m, `${prefix} line is missing from Gate 4`);
      return m[0];
    });
    const snippet = [
      'set -euo pipefail',
      assignment(publish, 'GATE_SECRET_PATTERNS'),
      assignment(publish, 'GATE_STORAGE_HOST_RE'),
      assignment(publish, 'GATE_STORAGE_HOST_ALLOW'),
      fn(publish, 'storage_host_leaks'),
      ...gateLines,
      'printf "SECRET<%s>\\nHOST<%s>\\n" "${SECRET_FILES}" "${HOST_LEAKS}"',
    ].join('\n');
    const res = spawnSync('bash', ['-c', snippet], {
      cwd: dir,
      encoding: 'utf8',
    });
    assert.equal(res.status, 0, res.stderr);
    return res.stdout;
  }

  it('the publish copy finds a secret file and a storage host', () => {
    const out = runPublishGate({
      'src/secret.ts': `const k = '${POSTHOG_KEY}';\n`,
      'src/host.ts':
        "export const u = 'https://qariah-prod.s3.amazonaws.com/x';\n",
    });
    assert.match(out, /SECRET<[^>]*src\/secret\.ts[^>]*>/);
    assert.ok(!out.includes(POSTHOG_KEY), 'the output must not print a secret');
    assert.match(
      out,
      /HOST<[^>]*src\/host\.ts:1:https:\/\/qariah-prod\.s3\.amazonaws\.com>/,
    );
  });

  it('the publish copy finds nothing in a clean tree with allowed hosts', () => {
    const out = runPublishGate({
      'src/a.ts': "export const u = 'https://s3.wasabisys.com/x';\n",
      'src/b.ts':
        "export const u = 'https://your-bucket.s3.amazonaws.com/x';\n",
    });
    assert.match(out, /^SECRET<>\nHOST<>\n$/);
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
