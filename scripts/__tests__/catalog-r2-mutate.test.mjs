// @ai-generated
// Tests for the field guard of scripts/catalog-r2-mutate.mjs (Sprint 47
// Task 8): the live-catalog write refuses a transform that changes more than
// its allowed fields. Run with node --test. scripts/publish-to-public.sh
// strips this file with the script (STRIP_SCRIPTS_STATIC).
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {fieldChanges, fieldProblems} from '../catalog-r2-mutate.mjs';

test('fieldProblems refuses any change outside the allowed fields', () => {
  const before = [{id: 'a', name: 'A', bio_en: 'x'}];
  assert.deepEqual(
    fieldProblems(
      before,
      [{id: 'a', name: 'A', bio_en: 'x', bio_ar: 'س'}],
      ['bio_ar'],
    ),
    [],
  );
  assert.deepEqual(
    fieldProblems(before, [{id: 'a', name: 'B', bio_en: 'x'}], ['bio_ar']),
    ['a: field "name" changed'],
  );
  assert.deepEqual(fieldProblems(before, [{id: 'a', name: 'A'}], ['bio_ar']), [
    'a: field "bio_en" changed',
  ]);
  assert.deepEqual(fieldProblems(before, [], []), ['reciter count 1 → 0']);
  assert.deepEqual(fieldProblems(before, [{id: 'b', name: 'A'}], []), [
    'row 0: id a → b',
  ]);
  assert.deepEqual(
    fieldChanges(
      before,
      [{id: 'a', name: 'A', bio_en: 'x', bio_ar: 'س'}],
      ['bio_ar', 'name_arabic'],
    ),
    {bio_ar: 1, name_arabic: 0},
  );
});
