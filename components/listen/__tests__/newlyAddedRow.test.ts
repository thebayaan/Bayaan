// @ai-generated
// Qariah (Sprint 48): the row builder of the "Newly Added" Listen row.
import {
  NEWLY_ADDED_PER_RECITER,
  NEWLY_ADDED_ROW_LIMIT,
  newlyAddedRecitationKey,
  selectNewlyAddedRow,
} from '../newlyAddedRow';
import type {NewlyAddedRecitation} from '@/data/reciterCollections';
import type {Reciter, Rewayat} from '@/data/reciterData';

function item(reciterId: string, surah: number, day: number) {
  const rewayah = {id: `${reciterId}-rw`} as Rewayat;
  const reciter = {id: reciterId, name: reciterId, rewayat: [rewayah]};
  return {
    reciter: reciter as unknown as Reciter,
    rewayah,
    surah,
    addedAt: `2026-10-${String(day).padStart(2, '0')}`,
  } satisfies NewlyAddedRecitation;
}

const keys = (list: NewlyAddedRecitation[]) =>
  list.map(newlyAddedRecitationKey);

describe('selectNewlyAddedRow', () => {
  it('uses a cap of 20 cards and 3 cards for each reciter', () => {
    expect(NEWLY_ADDED_ROW_LIMIT).toBe(20);
    expect(NEWLY_ADDED_PER_RECITER).toBe(3);
  });

  it('stops at 20 cards', () => {
    // 30 reciters with one recitation each.
    const input = Array.from({length: 30}, (_, i) =>
      item(`r${i}`, 1, 30 - (i % 30)),
    );
    const row = selectNewlyAddedRow(input);
    expect(row).toHaveLength(20);
    expect(keys(row)).toEqual(keys(input.slice(0, 20)));
  });

  it('keeps at most 3 cards for one reciter, also across rewayat', () => {
    const otherRewayah = {id: 'a-rw2'} as Rewayat;
    const input = [
      item('a', 1, 20),
      item('a', 2, 20),
      {...item('a', 3, 19), rewayah: otherRewayah},
      item('a', 4, 19), // the fourth card of "a": skipped
      item('b', 1, 18),
      item('a', 5, 17), // skipped
      item('b', 2, 16),
    ];
    const row = selectNewlyAddedRow(input);
    expect(keys(row)).toEqual([
      'a|a-rw|1',
      'a|a-rw|2',
      'a|a-rw2|3',
      'b|b-rw|1',
      'b|b-rw|2',
    ]);
  });

  it('keeps the date order of the input', () => {
    // One new reciter with many surahs at the top, then older reciters.
    const input = [
      ...Array.from({length: 10}, (_, i) => item('new', i + 1, 20)),
      item('x', 1, 15),
      item('y', 1, 12),
      item('new', 50, 11),
      item('z', 1, 10),
    ];
    const row = selectNewlyAddedRow(input);
    expect(keys(row)).toEqual([
      'new|new-rw|1',
      'new|new-rw|2',
      'new|new-rw|3',
      'x|x-rw|1',
      'y|y-rw|1',
      'z|z-rw|1',
    ]);
    const dates = row.map(r => r.addedAt);
    expect(dates).toEqual([...dates].sort().reverse());
  });

  it('fills 20 cards from mixed reciters when there are enough', () => {
    // 10 reciters with 5 recitations each, newest first: 3 of each → 30
    // candidates, the first 20 in order.
    const input: NewlyAddedRecitation[] = [];
    for (let s = 1; s <= 5; s++) {
      for (let r = 0; r < 10; r++) input.push(item(`r${r}`, s, 30 - s));
    }
    const row = selectNewlyAddedRow(input);
    expect(row).toHaveLength(20);
    const perReciter = new Map<string, number>();
    for (const r of row) {
      perReciter.set(r.reciter.id, (perReciter.get(r.reciter.id) ?? 0) + 1);
    }
    expect(Math.max(...perReciter.values())).toBeLessThanOrEqual(3);
    // The order is the input order with the skipped items removed.
    const positions = row.map(r => input.indexOf(r));
    expect(positions).toEqual([...positions].sort((a, b) => a - b));
  });

  it('returns an empty row for no recitations', () => {
    expect(selectNewlyAddedRow([])).toEqual([]);
  });
});
