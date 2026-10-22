#!/usr/bin/env node
// @ai
//
// scripts/lint-qariah-owned.mjs
// -----------------------------
// Run ESLint on the files that Qariah owns, and nothing else (TECH_DEBT #236).
//
// A file is Qariah-owned when it is tracked in this checkout and does NOT exist
// on upstream/develop (the Bayaan tree). The ownership test reads only the file
// names of the upstream tree, so it needs no history and no file contents. A
// file that exists on upstream is never linted here, even when Qariah changed
// it. Fork economics: a lint fix in an upstream file is a merge conflict at
// every upstream sync (planning/simplify-analysis-2026-07-18.md).
//
// The full `npm run lint` step in .github/workflows/lint.yml stays advisory.
// This script is the blocking part of the lint gate.
//
// Usage:
//   node scripts/lint-qariah-owned.mjs            lint, print the errors only
//   node scripts/lint-qariah-owned.mjs --fix      lint and fix what ESLint can fix
//   node scripts/lint-qariah-owned.mjs --list     print the owned files, lint nothing
//
// The upstream ref is `upstream/develop`. Set QARIAH_UPSTREAM_REF to use another
// ref. Locally, run `git fetch upstream develop` first. CI fetches the tree
// names only (no file contents) in the step before this one.
//
// Exit codes: 0 = clean, 1 = ESLint found an error, 2 = the script could not run
// (no upstream ref, no ESLint, ESLint crashed).
//
// A file that upstream renamed or deleted looks Qariah-owned until the next
// upstream sync brings that change in. If such a file has lint errors, add its
// path to scripts/lint-qariah-owned.exclude. Do not edit the upstream file.

import {execFileSync, spawnSync} from 'node:child_process';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

/** The extensions that `eslint .` lints in this repository (checked 2026-10-21). */
export const LINT_EXTENSIONS = ['.js', '.ts', '.tsx'];

/** A path segment that ESLint never lints: a dot-folder, or a folder in .eslintignore. */
const SKIPPED_SEGMENT = /^(\..*|node_modules|android|ios)$/;

/** True when `eslint .` would lint this repository path. */
export function isLintable(path) {
  if (!LINT_EXTENSIONS.some(ext => path.endsWith(ext))) return false;
  return !path.split('/').some(segment => SKIPPED_SEGMENT.test(segment));
}

/** Read an exclude file: one path for each line, `#` starts a comment. */
export function parseExcludeList(text) {
  return text
    .split('\n')
    .map(line => line.replace(/#.*/, '').trim())
    .filter(Boolean);
}

/**
 * The Qariah-owned files that ESLint must lint, sorted.
 * @param {string[]} tracked   paths of the files in this checkout
 * @param {Iterable<string>} upstreamFiles  paths of the files on upstream
 * @param {string[]} [excluded]  paths to leave out (see the header)
 */
export function qariahOwned(tracked, upstreamFiles, excluded = []) {
  const upstream = new Set(upstreamFiles);
  const skip = new Set(excluded);
  return tracked
    .filter(path => isLintable(path) && !upstream.has(path) && !skip.has(path))
    .sort();
}

/** Split a list into groups so that no command line is too long. */
export function chunkByLength(items, maxChars = 100000) {
  const chunks = [];
  let current = [];
  let size = 0;
  for (const item of items) {
    if (current.length && size + item.length + 1 > maxChars) {
      chunks.push(current);
      current = [];
      size = 0;
    }
    current.push(item);
    size += item.length + 1;
  }
  if (current.length) chunks.push(current);
  return chunks;
}

function git(root, args) {
  return execFileSync('git', args, {
    cwd: root,
    encoding: 'utf8',
    maxBuffer: 256 * 1024 * 1024,
  });
}

function splitNul(text) {
  return text.split('\0').filter(Boolean);
}

function main(argv) {
  const list = argv.includes('--list');
  const fix = argv.includes('--fix');
  const scriptDir = dirname(fileURLToPath(import.meta.url));
  const root = git(scriptDir, ['rev-parse', '--show-toplevel']).trim();
  const ref = process.env.QARIAH_UPSTREAM_REF || 'upstream/develop';

  try {
    git(root, ['rev-parse', '--verify', '--quiet', `${ref}^{commit}`]);
  } catch {
    console.error(
      `lint-qariah-owned: cannot find the upstream ref "${ref}".\n` +
        'The script needs the file names of the upstream tree to find the Qariah-owned files.\n' +
        'Locally, run: git fetch upstream develop\n' +
        'In CI, the step "Fetch the upstream file names" must run before this step.',
    );
    return 2;
  }

  const tracked = splitNul(git(root, ['ls-files', '-z'])).filter(path =>
    existsSync(resolve(root, path)),
  );
  const upstreamFiles = splitNul(
    git(root, ['ls-tree', '-r', '-z', '--name-only', ref]),
  );
  const excludeFile = resolve(root, 'scripts/lint-qariah-owned.exclude');
  const excluded = existsSync(excludeFile)
    ? parseExcludeList(readFileSync(excludeFile, 'utf8'))
    : [];
  const owned = qariahOwned(tracked, upstreamFiles, excluded);

  if (list) {
    console.log(owned.join('\n'));
    return 0;
  }
  if (owned.length === 0) {
    console.error('lint-qariah-owned: no Qariah-owned file to lint.');
    return 0;
  }

  let eslintBin;
  try {
    const eslintPackage = createRequire(resolve(root, 'package.json')).resolve(
      'eslint/package.json',
    );
    eslintBin = resolve(dirname(eslintPackage), 'bin/eslint.js');
  } catch {
    console.error('lint-qariah-owned: ESLint is not installed. Run npm ci.');
    return 2;
  }

  console.error(
    `lint-qariah-owned: ${owned.length} Qariah-owned ${owned.length === 1 ? 'file' : 'files'} (not on ${ref}).`,
  );
  let status = 0;
  for (const chunk of chunkByLength(owned)) {
    const args = [eslintBin, '--quiet', ...(fix ? ['--fix'] : []), ...chunk];
    const result = spawnSync(process.execPath, args, {
      cwd: root,
      stdio: 'inherit',
    });
    status = Math.max(status, result.status ?? 2);
  }
  if (status === 1) {
    console.error(
      '\nlint-qariah-owned: ESLint found errors in Qariah-owned files.\n' +
        'Fix them in these files. If a listed file comes from upstream (upstream renamed or\n' +
        'deleted it, and the next sync has not brought that in), add its path to\n' +
        'scripts/lint-qariah-owned.exclude. Do not edit an upstream file for lint.',
    );
  }
  return status;
}

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  process.exit(main(process.argv.slice(2)));
}
