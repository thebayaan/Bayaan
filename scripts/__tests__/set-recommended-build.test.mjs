// @ai-generated
// scripts/set-recommended-build.mjs: the pure parts (Sprint 55).
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {
  buildNumber,
  currentNumbers,
  nextDocument,
  wantsFromRollout,
} from '../set-recommended-build.mjs';

const NOW = new Date('2026-11-21T12:00:00Z');

test('buildNumber accepts positive integers only', () => {
  assert.equal(buildNumber(4924), 4924);
  assert.equal(buildNumber('3774'), 3774);
  assert.equal(buildNumber(0), null);
  assert.equal(buildNumber('3.2.5'), null);
  assert.equal(buildNumber(undefined), null);
});

test('wantsFromRollout reads the production builds of both stores', () => {
  assert.deepEqual(
    wantsFromRollout({
      productionBuilds: {
        ios: {version: '3.2.4', build: 3774},
        android: {version: '3.2.3', versionCode: 3763},
      },
    }),
    {ios: 3774, android: 3763},
  );
  assert.deepEqual(wantsFromRollout({}), {});
});

test('nextDocument writes a first file', () => {
  const {doc, changes} = nextDocument(null, {ios: 3774, android: 3763}, NOW);
  assert.deepEqual(doc, {
    update: {ios: {recommended: 3774}, android: {recommended: 3763}},
    updated_at: NOW.toISOString(),
  });
  assert.equal(changes.length, 2);
});

test('nextDocument only goes up, and keeps other fields', () => {
  const current = {
    update: {ios: {recommended: 3774}, android: {recommended: 3763}},
    updated_at: 'old',
  };
  const {doc, changes, skipped} = nextDocument(
    current,
    {ios: 3772, android: 4924},
    NOW,
  );
  assert.deepEqual(changes, [{platform: 'android', from: 3763, to: 4924}]);
  assert.deepEqual(skipped, [{platform: 'ios', want: 3772, have: 3774}]);
  assert.equal(doc.update.ios.recommended, 3774);
  assert.equal(doc.update.android.recommended, 4924);
  assert.equal(doc.updated_at, NOW.toISOString());
  assert.deepEqual(currentNumbers(doc), {ios: 3774, android: 4924});
});

test('nextDocument changes nothing for an equal number', () => {
  const current = {update: {android: {recommended: 4924}}, updated_at: 'old'};
  const {doc, changes} = nextDocument(current, {android: 4924}, NOW);
  assert.equal(changes.length, 0);
  assert.equal(doc.updated_at, 'old');
});
