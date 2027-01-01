// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';

jest.mock('@/services/downloadService', () => ({
  removeDownload: jest.fn(async () => undefined),
}));
jest.mock('@/services/database/DatabaseService', () => ({
  databaseService: {deleteReciterItems: jest.fn(async () => undefined)},
}));
jest.mock('@/services/uploads/UploadsDatabaseService', () => ({
  uploadsDatabaseService: {
    initialize: jest.fn(async () => undefined),
    clearReciterTag: jest.fn(async () => undefined),
  },
}));
jest.mock('@/services/analytics/LocalAggregationStore', () => ({
  localAggregationStore: {removeReciterIds: jest.fn()},
}));
jest.mock('@/services/persistedStores', () => ({
  PERSISTED_STORES: [
    {
      persist: {
        rehydrate: jest.fn(async () => undefined),
        hasHydrated: () => true,
      },
    },
  ],
}));

import {localAggregationStore} from '@/services/analytics/LocalAggregationStore';
import {databaseService} from '@/services/database/DatabaseService';
import {removeDownload} from '@/services/downloadService';
import {PERSISTED_STORES} from '@/services/persistedStores';
import {uploadsDatabaseService} from '@/services/uploads/UploadsDatabaseService';
import {applyReciterRemovalsToSavedData} from '../removedReciterSweep';
import {
  REMOVED_IDS_KEY,
  REMOVED_RECITERS,
  resetRemovedReciterIdsForTests,
} from '@/utils/removedReciters';

const RID = REMOVED_RECITERS[0].rewayatIds[0];
const SLUG = REMOVED_RECITERS[0].slug;
const GONE = 'removed-reciter-id';
const KEPT = 'kept-reciter-id';

const mockRemoveDownload = removeDownload as jest.Mock;
const mockDeleteReciterItems = databaseService.deleteReciterItems as jest.Mock;
const mockClearReciterTag = uploadsDatabaseService.clearReciterTag as jest.Mock;
const mockRemoveReciterIds =
  localAggregationStore.removeReciterIds as jest.Mock;
const mockRehydrate = PERSISTED_STORES[0].persist.rehydrate as jest.Mock;

beforeEach(async () => {
  await AsyncStorage.clear();
  resetRemovedReciterIdsForTests();
  jest.clearAllMocks();
});

it('deletes the files, prunes saved data and runs once', async () => {
  const goneDownload = {
    reciterId: GONE,
    rewayatId: RID,
    surahId: '2',
    filePath: 'a.mp3',
  };
  const keptDownload = {
    reciterId: KEPT,
    rewayatId: 'k',
    surahId: '2',
    filePath: 'b.mp3',
  };
  await AsyncStorage.setItem(
    'downloads-store',
    JSON.stringify({
      state: {downloads: [goneDownload, keptDownload]},
      version: 0,
    }),
  );
  await AsyncStorage.setItem(
    'player-favorite-reciters-storage',
    JSON.stringify({
      state: {
        favoriteReciterIds: [GONE, KEPT],
        favoriteReciters: {
          [GONE]: {id: GONE, slug: SLUG, name: 'x', rewayat: []},
          [KEPT]: {id: KEPT, slug: 'kept', name: 'y', rewayat: []},
        },
      },
      version: 0,
    }),
  );
  await AsyncStorage.setItem(
    'play-count-storage',
    JSON.stringify({state: {counts: {[`${GONE}:2`]: 4}}}),
  );

  await applyReciterRemovalsToSavedData();

  expect(mockRemoveDownload).toHaveBeenCalledTimes(1);
  expect(mockRemoveDownload).toHaveBeenCalledWith(goneDownload);
  const downloads = JSON.parse(
    (await AsyncStorage.getItem('downloads-store'))!,
  );
  expect(downloads.state.downloads).toEqual([keptDownload]);
  const favs = JSON.parse(
    (await AsyncStorage.getItem('player-favorite-reciters-storage'))!,
  );
  expect(favs.state.favoriteReciterIds).toEqual([KEPT]);
  expect(Object.keys(favs.state.favoriteReciters)).toEqual([KEPT]);
  const counts = JSON.parse(
    (await AsyncStorage.getItem('play-count-storage'))!,
  );
  expect(counts.state.counts).toEqual({});
  expect(JSON.parse((await AsyncStorage.getItem(REMOVED_IDS_KEY))!)).toEqual([
    GONE,
  ]);
  expect(mockDeleteReciterItems).toHaveBeenCalledWith([GONE], [RID]);
  expect(mockClearReciterTag).toHaveBeenCalledWith([GONE]);
  expect(mockRemoveReciterIds).toHaveBeenCalledWith([GONE]);
  expect(mockRehydrate).toHaveBeenCalled();

  jest.clearAllMocks();
  await applyReciterRemovalsToSavedData();
  expect(mockRemoveDownload).not.toHaveBeenCalled();
  expect(mockDeleteReciterItems).not.toHaveBeenCalled();
});
