// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';
import type {Reciter, Rewayat} from '@/data/reciterData';
import {
  REMOVED_IDS_KEY,
  collectRemovedReciterIds,
  dropRemovedReciters,
  isRemovedReciter,
  loadRemovedReciterIds,
  pruneRemovedReciterJson,
  pruneRemovedReciterRefs,
  resetRemovedReciterIdsForTests,
  type RemovedReciter,
} from '../removedReciters';

const GONE_ID = 'gone-reciter-id';
const GONE_RID = 'gone-rewayat-id';
const KEPT_ID = 'kept-reciter-id';
const KEPT_RID = 'kept-rewayat-id';

const REMOVED: readonly RemovedReciter[] = [
  {slug: 'gone-reciter', name: 'Gone Reciter', rewayatIds: [GONE_RID]},
];

function rewayat(id: string, reciterId: string): Rewayat {
  return {
    id,
    reciter_id: reciterId,
    name: "Hafs A'n Assem",
    style: 'murattal',
    server: `https://cdn.example/${id}`,
    surah_total: 114,
    surah_list: [1, 2],
    source_type: 'bayaan',
    created_at: '2026-04-08',
  };
}

function reciter(
  id: string,
  name: string,
  slug: string | null,
  rw: Rewayat[],
): Reciter {
  return {id, name, slug, date: null, image_url: null, rewayat: rw};
}

const gone = reciter(GONE_ID, 'Gone Reciter', 'gone-reciter', [
  rewayat(GONE_RID, GONE_ID),
]);
const kept = reciter(KEPT_ID, 'Kept Reciter', 'kept-reciter', [
  rewayat(KEPT_RID, KEPT_ID),
]);

describe('isRemovedReciter / dropRemovedReciters', () => {
  it('matches by slug, or by having only removed recitations', () => {
    expect(isRemovedReciter(gone, REMOVED)).toBe(true);
    expect(isRemovedReciter({...gone, slug: null}, REMOVED)).toBe(true);
    expect(isRemovedReciter(kept, REMOVED)).toBe(false);
  });

  it('drops the reciter and a removed recitation listed elsewhere', () => {
    const mixed = reciter(KEPT_ID, 'Kept Reciter', 'kept-reciter', [
      rewayat(KEPT_RID, KEPT_ID),
      rewayat(GONE_RID, KEPT_ID),
    ]);
    expect(dropRemovedReciters([gone, kept], REMOVED)).toEqual([kept]);
    expect(
      dropRemovedReciters([mixed], REMOVED)[0].rewayat.map(r => r.id),
    ).toEqual([KEPT_RID]);
  });

  it('returns the same array when nothing is removed', () => {
    const list = [kept];
    expect(dropRemovedReciters(list, REMOVED)).toBe(list);
  });
});

describe('collectRemovedReciterIds', () => {
  it('finds the id from a catalog entry, a favourite and a download', () => {
    expect(
      collectRemovedReciterIds(
        {version: 1, data: [gone, kept]},
        new Set(),
        REMOVED,
      ),
    ).toEqual(new Set([GONE_ID]));
    expect(
      collectRemovedReciterIds(
        {
          state: {
            downloads: [{reciterId: 'x', rewayatId: GONE_RID, surahId: '2'}],
          },
        },
        new Set(),
        REMOVED,
      ),
    ).toEqual(new Set(['x']));
  });
});

describe('pruneRemovedReciterRefs', () => {
  const ids = new Set([GONE_ID]);

  it('drops list items and object entries that point at the reciter', () => {
    const state = {
      state: {
        favoriteReciterIds: [GONE_ID, KEPT_ID],
        favoriteReciters: {[GONE_ID]: gone, [KEPT_ID]: kept},
        lovedTracks: [
          {reciterId: GONE_ID, surahId: '1', rewayatId: GONE_RID},
          {reciterId: KEPT_ID, surahId: '1', rewayatId: KEPT_RID},
        ],
        counts: {[`${GONE_ID}:2`]: 3, [`${KEPT_ID}:2`]: 1},
        trackIds: [`${GONE_ID}:2:${GONE_RID}`, `${KEPT_ID}:2:${KEPT_RID}`],
        queue: [
          {reciter: gone, surah: 1},
          {reciter: kept, surah: 1},
        ],
        currentTrack: {reciter: gone, surah: 1},
      },
      version: 1,
    };
    expect(pruneRemovedReciterRefs(state, ids, REMOVED)).toEqual({
      state: {
        favoriteReciterIds: [KEPT_ID],
        favoriteReciters: {[KEPT_ID]: kept},
        lovedTracks: [{reciterId: KEPT_ID, surahId: '1', rewayatId: KEPT_RID}],
        counts: {[`${KEPT_ID}:2`]: 1},
        trackIds: [`${KEPT_ID}:2:${KEPT_RID}`],
        queue: [{reciter: kept, surah: 1}],
      },
      version: 1,
    });
  });

  it('drops a saved track by recitation id even without the reciter id', () => {
    const value = [
      {reciterId: 'unknown', rewayatId: GONE_RID},
      {reciterId: KEPT_ID},
    ];
    expect(pruneRemovedReciterRefs(value, new Set(), REMOVED)).toEqual([
      {reciterId: KEPT_ID},
    ]);
  });

  it('leaves values that do not mention the reciter alone', () => {
    const value = {state: {a: [KEPT_ID], b: {c: 1}}};
    expect(pruneRemovedReciterRefs(value, ids, REMOVED)).toBe(value);
    const text = JSON.stringify(value);
    expect(pruneRemovedReciterJson(text, ids, REMOVED)).toBe(text);
    expect(
      pruneRemovedReciterJson('not json gone-rewayat-id', ids, REMOVED),
    ).toBe('not json gone-rewayat-id');
  });
});

describe('loadRemovedReciterIds', () => {
  beforeEach(async () => {
    await AsyncStorage.clear();
    resetRemovedReciterIdsForTests();
  });

  it('reads saved ids', async () => {
    await AsyncStorage.setItem(REMOVED_IDS_KEY, JSON.stringify(['saved-id']));
    expect([...(await loadRemovedReciterIds())]).toEqual(['saved-id']);
  });
});
