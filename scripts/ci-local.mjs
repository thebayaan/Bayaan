#!/usr/bin/env node
// @ai
//
// scripts/ci-local.mjs
// --------------------
// Run the blocking CI gates on this machine, with the commands of the
// workflow files themselves: url-leak-guard.yml, lint.yml, test.yml and
// qariah-checks.yml (Qariah's own steps, TECH_DEBT #359). Use it
// when GitHub Actions does not start jobs (a billing stop, see
// docs/operations/standing-rules/process-agents.md). The advisory steps (Prettier, the full ESLint)
// and the install steps do not run.
//
//   node scripts/ci-local.mjs          # as Main check: Jest with the *.alldbs suites
//   node scripts/ci-local.mjs --pr     # as a pull request run: Jest without them
//
// Run it on the PR head, in a checkout whose node_modules matches
// package-lock.json (`npm ci`). Exit 0 when every gate passes, 1 when one
// fails. scripts/__tests__/ci-local.test.mjs fails when a workflow gets a
// blocking step that this list does not hold, or loses one that it holds.

import {execFileSync, spawnSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import yaml from 'js-yaml';

const REPO = fileURLToPath(new URL('..', import.meta.url));

/** [workflow file, step name]: the blocking gate steps, in run order. */
export const STEPS = [
  ['url-leak-guard.yml', 'Scan for storage-origin tokens'],
  ['qariah-checks.yml', 'Duplicate object keys (JS)'],
  ['qariah-checks.yml', 'ESLint (Qariah-owned files)'],
  ['lint.yml', 'TypeScript'],
  ['qariah-checks.yml', 'Branding (no hardcoded Bayaan brand strings)'],
  ['test.yml', 'Jest'],
  ['qariah-checks.yml', 'Script tests (node --test)'],
  ['qariah-checks.yml', 'Guard hook tests'],
];

// Steps that CI needs and a local checkout does not (or does differently).
export const NOT_LOCAL = new Set([
  'Install dependencies', // node_modules is already installed
  'Fetch the upstream file names', // ensurePin() below
]);

// The Node version that CI resolved (test.yml `node-version: 24`) when this
// file last changed. Issue #833: Node 24.4.0 on the Mac crashed a Jest worker
// with a SIGSEGV in V8 garbage collection; CI had none in 300 runs.
export const NODE_PIN_FILE = '.nvmrc';

/** Pure: a WARN line when local and pinned major.minor differ, else null. */
export function nodeVersionWarning(local, pinned) {
  const mm = v =>
    String(v || '')
      .trim()
      .replace(/^v/, '')
      .split('.')
      .slice(0, 2)
      .join('.');
  if (!mm(pinned) || mm(local) === mm(pinned)) return null;
  return (
    `WARN  local Node ${local} differs from the CI-matched Node ` +
    `${String(pinned).trim()} in ${NODE_PIN_FILE}. A Jest worker crash ` +
    `(SIGSEGV in V8 garbage collection, issue #833) happened on Node ` +
    `24.4.0 only. Treat a worker crash here as a local Node defect first.`
  );
}

function readNodePin() {
  try {
    return readFileSync(join(REPO, NODE_PIN_FILE), 'utf8').trim();
  } catch {
    return '';
  }
}

/** Pure: the names of the blocking `run:` steps of a parsed workflow. */
export function blockingSteps(doc) {
  return Object.values(doc.jobs || {}).flatMap(job =>
    (job.steps || [])
      .filter(
        s => s.run && s['continue-on-error'] !== true && !NOT_LOCAL.has(s.name),
      )
      .map(s => s.name),
  );
}

const readWorkflow = file =>
  yaml.load(readFileSync(join(REPO, '.github', 'workflows', file), 'utf8'));

/** Pure: put the event name into a `${{ github.event_name }}` expression. */
export function expand(text, event) {
  const out = String(text).replace(
    /\$\{\{\s*github\.event_name\s*\}\}/g,
    event,
  );
  if (out.includes('${{'))
    throw new Error(`unsupported expression in: ${text}`);
  return out;
}

function findStep(file, name) {
  for (const job of Object.values(readWorkflow(file).jobs || {}))
    for (const s of job.steps || []) if (s.name === name) return s;
  throw new Error(`${file}: no step named "${name}"`);
}

// lint-qariah-owned.mjs needs the pinned upstream commit.
function ensurePin() {
  const pin = execFileSync(
    'node',
    ['scripts/lint-qariah-owned.mjs', '--print-pin'],
    {
      cwd: REPO,
    },
  )
    .toString()
    .trim();
  const have = spawnSync('git', ['cat-file', '-e', `${pin}^{commit}`], {
    cwd: REPO,
  });
  if (have.status !== 0)
    execFileSync('git', ['fetch', '--no-tags', 'upstream', 'develop'], {
      cwd: REPO,
      stdio: 'inherit',
    });
}

function main() {
  const event = process.argv.includes('--pr') ? 'pull_request' : 'schedule';
  const nodeWarn = nodeVersionWarning(process.versions.node, readNodePin());
  if (nodeWarn) console.log(nodeWarn);
  ensurePin();
  const results = [];
  for (const [file, name] of STEPS) {
    const step = findStep(file, name);
    const env = {...process.env};
    for (const [k, v] of Object.entries(step.env || {}))
      env[k] = expand(v, event);
    console.log(`\n== ${file} · ${name}`);
    const started = Date.now();
    // GitHub's default shell on Linux: bash -e {0}.
    const r = spawnSync('bash', ['-e', '-c', expand(step.run, event)], {
      cwd: REPO,
      env,
      stdio: 'inherit',
    });
    const seconds = Math.round((Date.now() - started) / 1000);
    results.push({name, ok: r.status === 0, seconds});
  }
  console.log(
    `\nci-local (${event}) at ${execFileSync('git', ['rev-parse', '--short', 'HEAD'], {cwd: REPO}).toString().trim()}:`,
  );
  for (const r of results)
    console.log(`  ${r.ok ? 'PASS' : 'FAIL'}  ${r.name} (${r.seconds} s)`);
  if (event === 'pull_request') console.log(`  ${fixHasTestAdvisory()}`);
  if (nodeWarn) console.log(`  ${nodeWarn}`);
  process.exit(results.every(r => r.ok) ? 0 : 1);
}

/**
 * The advisory line "every fix PR carries a test" (docs/operations/standing-rules/verification-testing.md,
 * 2026-11-06): scripts/check-fix-has-test.mjs on the PR of the
 * current branch. Advisory: it never changes the exit code. It becomes a
 * blocking step when a week of runs shows no false FAIL.
 */
function fixHasTestAdvisory() {
  const r = spawnSync('node', ['scripts/check-fix-has-test.mjs'], {
    cwd: REPO,
    encoding: 'utf8',
  });
  const line = `${r.stdout || ''}${r.stderr || ''}`.trim().split('\n')[0];
  return `ADVISORY  ${line || `fix-has-test: could not run (exit ${r.status})`}`;
}

if (import.meta.url === `file://${process.argv[1]}`) main();
