// @ai-generated
import type {TakeRecord} from '@/services/recitation/take';
import {countsAsRevision, pageStates, pagesOfTake} from '../pageProgress';
import {fakeIndex} from '../__fixtures__/fakeIndex';

const index = fakeIndex([10]);

function take(overrides: Partial<TakeRecord>): TakeRecord {
  return {
    id: 't',
    purpose: 'follow',
    startedAt: new Date(2026, 0, 5, 12).getTime(),
    endedAt: 1,
    hidden: true,
    expected: null,
    stopReason: 'completed',
    ayat: [],
    flags: [],
    peeks: [],
    stalls: [],
    ...overrides,
  };
}

const ayat = (...n: number[]) =>
  n.map(ayah => ({surah: 1, ayah, confidence: 0.9}));

describe('page progress', () => {
  it('reading with the text shown is not revision', () => {
    expect(countsAsRevision(take({hidden: false}))).toBe(false);
    expect(countsAsRevision(take({hidden: true}))).toBe(true);
    expect(countsAsRevision(take({purpose: 'practice', hidden: false}))).toBe(
      true,
    );
  });

  it('a peek makes only its own page unclean', () => {
    const pages = pagesOfTake(
      take({
        ayat: ayat(4, 5, 6),
        peeks: [{surah: 1, ayah: 6, kind: 'word', at: 0}],
      }),
      index,
      new Set(),
    );
    expect([...pages]).toEqual([
      [1, true],
      [2, false],
    ]);
  });

  it('a dismissed flag keeps the page clean', () => {
    const flagged = take({
      ayat: ayat(2, 3),
      flags: [
        {kind: 'possible_omission', surah: 1, ayah: 3, word: 2, source: 'word'},
      ],
    });
    expect(pagesOfTake(flagged, index, new Set()).get(1)).toBe(false);
    expect(
      pagesOfTake(flagged, index, new Set(['skippedWord:1:3:2'])).get(1),
    ).toBe(true);
  });

  it('builds a state for each page recited from memory', () => {
    const states = pageStates(
      [take({ayat: ayat(1, 2)}), take({hidden: false, ayat: ayat(7)})],
      index,
      new Set(),
      new Date(2026, 0, 5, 18).getTime(),
    );
    expect([...states.keys()]).toEqual([1]);
    expect(states.get(1)?.level).toBe('fair');
  });
});
