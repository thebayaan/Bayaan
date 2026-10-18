// @ai
// Qariah (Sprint 46, Pass B review M1): the car snapshot service starts at
// every cold start. With user uploads off it must not load the uploads, because
// that opens the uploads DB in the boot window (the S38.2 skip,
// services/qariahInitConfig.ts).

const mockFlags: Record<string, boolean> = {userUploads: false};
jest.mock('@/config/featureFlags', () => ({
  isFeatureEnabled: (flag: string) => mockFlags[flag] ?? false,
}));
jest.mock('@/modules/bayaan-car', () => ({
  BayaanCar: {
    isAvailable: true,
    writeSnapshot: jest.fn(),
    addConnectionListener: () => () => undefined,
  },
}));
jest.mock('@/config/branding', () => ({}));
jest.mock('@/data/reciterData', () => ({RECITERS: []}));
jest.mock('@/data/surahData', () => ({SURAHS: []}));
jest.mock('@/data/systemPlaylists', () => ({getSystemPlaylists: () => []}));
jest.mock('@/data/juzData', () => ({SURAH_TO_JUZ: {}}));
jest.mock('@/utils/reciterImages', () => ({reciterImages: {}}));
jest.mock('@/utils/artworkUtils', () => ({formatReciterName: jest.fn()}));

function mockStore(state: object) {
  return {getState: () => state, subscribe: () => () => undefined};
}
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: mockStore({recentTracks: []}),
}));
jest.mock('@/services/player/store/lovedStore', () => ({
  useLovedStore: mockStore({tracks: []}),
}));
jest.mock('@/services/player/store/downloadStore', () => ({
  useDownloadStore: mockStore({downloads: []}),
}));
jest.mock('@/services/player/store/favoriteRecitersStore', () => ({
  useFavoriteRecitersStore: mockStore({favoriteReciterIds: []}),
}));
jest.mock('@/store/playlistsStore', () => ({
  usePlaylistsStore: mockStore({playlists: [], getPlaylistItems: jest.fn()}),
}));
jest.mock('@/store/reciterStore', () => ({
  useReciterStore: mockStore({defaultReciter: {id: ''}}),
}));
const mockLoadRecitations = jest.fn(() => Promise.resolve());
jest.mock('@/store/uploadsStore', () => ({
  useUploadsStore: mockStore({
    // The store's initial state: nothing loaded yet.
    loading: true,
    isLoading: false,
    recitations: [],
    customReciters: [],
    loadRecitations: () => mockLoadRecitations(),
    loadCustomReciters: () => Promise.resolve(),
  }),
}));
jest.mock('@/services/analytics/LocalAggregationStore', () => ({
  localAggregationStore: {getDailyAggregate: () => null},
}));
jest.mock('@/services/car/snapshot/buildCarSnapshot', () => ({
  buildCarSnapshot: () => ({
    version: 1,
    generatedAt: '',
    topReciterId: null,
    home: {sections: []},
    library: [],
    lists: {},
    reciters: [],
    surahs: [],
    juz: [],
    downloadedKeys: [],
  }),
}));

import {startCarSnapshotService} from '../CarSnapshotService';

describe('startCarSnapshotService and the uploads DB', () => {
  beforeEach(() => mockLoadRecitations.mockClear());

  it('does not load the uploads when user uploads are off', async () => {
    mockFlags.userUploads = false;
    const service = startCarSnapshotService();
    await service.ready;
    service.stop();
    expect(mockLoadRecitations).not.toHaveBeenCalled();
  });

  it('loads the uploads when user uploads are on (upstream behaviour)', async () => {
    mockFlags.userUploads = true;
    const service = startCarSnapshotService();
    await service.ready;
    service.stop();
    expect(mockLoadRecitations).toHaveBeenCalledTimes(1);
  });
});
