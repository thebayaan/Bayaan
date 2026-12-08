// @ai-generated
import type {TakeRecord} from '@/services/recitation/take';
import {summaryOfTake} from '../history';

const take: TakeRecord = {
  id: 't1',
  purpose: 'follow',
  startedAt: 10,
  endedAt: 20,
  hidden: true,
  expected: null,
  stopReason: 'completed',
  ayat: [{surah: 67, ayah: 1, confidence: 0.9}],
  flags: [
    {kind: 'possible_omission', surah: 67, ayah: 1, word: 3, source: 'word'},
  ],
  peeks: [],
  stalls: [],
  words: [
    {
      surah: 67,
      ayah: 1,
      word: 2,
      result: 'mistake',
      kind: 'missed',
      hidden: true,
      at: 1,
    },
    {
      surah: 67,
      ayah: 1,
      word: 4,
      result: 'correct',
      kind: null,
      hidden: true,
      at: 1,
    },
    {
      surah: 67,
      ayah: 1,
      word: 5,
      result: 'corrected',
      kind: 'wrong',
      hidden: true,
      at: 1,
    },
  ],
};

describe('summaryOfTake', () => {
  it('rebuilds the after-take summary from the log', () => {
    const summary = summaryOfTake(take, new Set());
    expect(summary.ayat).toEqual([{surah: 67, ayah: 1}]);
    expect(summary.flags.map(f => f.key)).toEqual(['skippedWord:67:1:3']);
    expect(summary.marks).toEqual([
      {surah: 67, ayah: 1, word: 2, kind: 'missed', status: 'mistake'},
      {surah: 67, ayah: 1, word: 5, kind: 'wrong', status: 'corrected'},
    ]);
  });

  it('leaves out dismissed flags', () => {
    expect(summaryOfTake(take, new Set(['skippedWord:67:1:3'])).flags).toEqual(
      [],
    );
  });
});
