// @ai-generated
// scripts/lint-qariah-owned.mjs (TECH_DEBT #236): the rule that decides which
// files the blocking ESLint step lints. Run: node --test scripts/__tests__/lint-qariah-owned.test.mjs
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';

import {
  chunkByLength,
  isLintable,
  parseExcludeList,
  qariahOwned,
} from '../lint-qariah-owned.mjs';

const SCRIPT = resolve(
  dirname(fileURLToPath(import.meta.url)),
  '../lint-qariah-owned.mjs',
);

test('isLintable: lints js, ts and tsx, as `eslint .` does', () => {
  assert.equal(isLintable('services/auth/pkce.ts'), true);
  assert.equal(isLintable('components/QariahRootEffects.tsx'), true);
  assert.equal(isLintable('scripts/generate-version.js'), true);
  assert.equal(
    isLintable('app/(tabs)/(c.collection)/collection/notes.tsx'),
    true,
  );
});

test('isLintable: skips other file types', () => {
  assert.equal(isLintable('docs/operations/system-map.html'), false);
  assert.equal(isLintable('scripts/daily-card.mjs'), false);
  assert.equal(isLintable('config/branding.cjs'), false);
  assert.equal(isLintable('assets/data/catalog.json'), false);
  assert.equal(
    isLintable('modules/qariah-memory/ios/QariahMemory.swift'),
    false,
  );
});

test('isLintable: skips the folders that ESLint ignores', () => {
  assert.equal(isLintable('.claude/hooks/qariah-publish-guard.js'), false);
  assert.equal(isLintable('.maestro/helpers/pick.js'), false);
  assert.equal(isLintable('.eslintrc.js'), false);
  assert.equal(isLintable('node_modules/x/index.js'), false);
  assert.equal(isLintable('android/app/build.js'), false);
  assert.equal(isLintable('modules/qariah-memory/android/gen.ts'), false);
  assert.equal(isLintable('ios/Pods/x.js'), false);
});

test('qariahOwned: keeps a file that is not on upstream', () => {
  const owned = qariahOwned(
    ['services/auth/pkce.ts', 'services/userState/syncQueue.ts'],
    ['store/playerStore.ts'],
  );
  assert.deepEqual(owned, [
    'services/auth/pkce.ts',
    'services/userState/syncQueue.ts',
  ]);
});

test('qariahOwned: drops a file that exists on upstream, also when Qariah changed it', () => {
  const owned = qariahOwned(
    ['app/_layout.tsx', 'config/featureFlags.ts', 'services/qariahBoot.ts'],
    ['app/_layout.tsx', 'config/featureFlags.ts'],
  );
  assert.deepEqual(owned, ['services/qariahBoot.ts']);
});

test('qariahOwned: drops a file that is not lintable', () => {
  const owned = qariahOwned(
    ['docs/a.md', 'scripts/x.mjs', '.claude/hooks/x.js', 'services/x.ts'],
    [],
  );
  assert.deepEqual(owned, ['services/x.ts']);
});

test('qariahOwned: drops a file in the exclude list', () => {
  const owned = qariahOwned(
    ['components/Moved.tsx', 'services/x.ts'],
    [],
    ['components/Moved.tsx'],
  );
  assert.deepEqual(owned, ['services/x.ts']);
});

test('qariahOwned: returns a sorted list and does not change its input', () => {
  const tracked = ['b/two.ts', 'a/one.ts'];
  assert.deepEqual(qariahOwned(tracked, []), ['a/one.ts', 'b/two.ts']);
  assert.deepEqual(tracked, ['b/two.ts', 'a/one.ts']);
});

test('parseExcludeList: reads one path for each line and ignores comments', () => {
  const text = [
    '# a header comment',
    '',
    'components/Moved.tsx   # moved upstream',
    '   services/old.ts',
    '# components/Off.tsx',
  ].join('\n');
  assert.deepEqual(parseExcludeList(text), [
    'components/Moved.tsx',
    'services/old.ts',
  ]);
});

test('chunkByLength: keeps every command line under the limit and loses no item', () => {
  const items = Array.from({length: 50}, (_, i) => `path/to/file-${i}.ts`);
  const chunks = chunkByLength(items, 100);
  assert.ok(chunks.length > 1);
  for (const chunk of chunks) {
    assert.ok(chunk.join(' ').length <= 100);
  }
  assert.deepEqual(chunks.flat(), items);
});

test('chunkByLength: gives an empty list for no item', () => {
  assert.deepEqual(chunkByLength([]), []);
});

test('the script exits 2 with a clear message when the upstream ref is missing', () => {
  const run = spawnSync(process.execPath, [SCRIPT, '--list'], {
    encoding: 'utf8',
    env: {
      ...process.env,
      QARIAH_UPSTREAM_REF: 'refs/remotes/no-such-remote/no-such-branch',
    },
  });
  assert.equal(run.status, 2);
  assert.match(run.stderr, /cannot find the upstream ref/);
  assert.match(run.stderr, /git fetch upstream develop/);
});
