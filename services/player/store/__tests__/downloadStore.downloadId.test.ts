// @ai-generated
// The download id is "reciterId-surahId[-rewayatId]" and the ids are UUIDs, so
// a split on every "-" read the first UUID block as the reciter and the second
// block as the surah ("362a60f0", 7699). parseDownloadId keeps the id format.

const mockTrackDownloadStarted = jest.fn();
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackDownloadStarted: (...args: unknown[]) =>
      mockTrackDownloadStarted(...args),
    trackDownloadCompleted: jest.fn(),
  },
}));
jest.mock('@/services/downloadService', () => ({
  clearAllDownloads: jest.fn(),
  removeDownload: jest.fn(),
  extractFilename: (p: string) => p,
}));
jest.mock('@/services/storage/hydrationGuardedStorage', () => ({
  guardedJSONStorage: () => ({
    getItem: () => null,
    setItem: () => undefined,
    removeItem: () => undefined,
  }),
}));

import {
  parseDownloadId,
  useDownloadStore,
} from '@/services/player/store/downloadStore';

const RECITER = '362a60f0-7699-4c3e-9a1b-0d2f6c1e8a55';
const REWAYAH = '087ec556-62b2-459b-ba78-772ccbd2a2b7';

describe('parseDownloadId', () => {
  it('reads a UUID reciter and the surah', () => {
    expect(parseDownloadId(`${RECITER}-18`)).toEqual({
      reciterId: RECITER,
      surahId: 18,
      rewayatId: '',
    });
  });

  it('reads a UUID reciter, the surah and a UUID rewayah', () => {
    expect(parseDownloadId(`${RECITER}-114-${REWAYAH}`)).toEqual({
      reciterId: RECITER,
      surahId: 114,
      rewayatId: REWAYAH,
    });
  });

  it('does not take an all-digit UUID block for the surah', () => {
    const digitsBlock = '12345678-7699-1234-5678-123456789012';
    expect(parseDownloadId(`${digitsBlock}-2`)?.reciterId).toBe(digitsBlock);
    expect(parseDownloadId(`${digitsBlock}-2`)?.surahId).toBe(2);
  });

  it('reads a simple reciter slug', () => {
    expect(parseDownloadId('abdul_basit-1')).toEqual({
      reciterId: 'abdul_basit',
      surahId: 1,
      rewayatId: '',
    });
  });

  it('returns null when there is no surah from 1 to 114', () => {
    expect(parseDownloadId(RECITER)).toBeNull();
    expect(parseDownloadId(`${RECITER}-0`)).toBeNull();
    expect(parseDownloadId(`${RECITER}-115`)).toBeNull();
    expect(parseDownloadId('')).toBeNull();
  });
});

describe('setDownloading', () => {
  beforeEach(() => {
    mockTrackDownloadStarted.mockClear();
    useDownloadStore.setState({downloading: [], downloadProgress: {}});
  });

  it('sends download_started with the whole reciter id, the surah and the rewayah', () => {
    const id = `${RECITER}-36-${REWAYAH}`;
    useDownloadStore.getState().setDownloading(id);

    expect(mockTrackDownloadStarted).toHaveBeenCalledWith({
      surah_id: 36,
      reciter_id: RECITER,
      rewayah_id: REWAYAH,
    });
    // The id format in the store does not change.
    expect(useDownloadStore.getState().downloading).toEqual([id]);
    expect(
      useDownloadStore
        .getState()
        .isDownloadingWithRewayat(RECITER, '36', REWAYAH),
    ).toBe(true);
  });

  it('sends no rewayah_id for an id without a rewayah', () => {
    useDownloadStore.getState().setDownloading(`${RECITER}-1`);
    expect(mockTrackDownloadStarted).toHaveBeenCalledWith({
      surah_id: 1,
      reciter_id: RECITER,
    });
  });

  it('clearDownloading removes the entry', () => {
    const id = `${RECITER}-2`;
    useDownloadStore.getState().setDownloading(id);
    useDownloadStore.getState().clearDownloading(id);
    expect(useDownloadStore.getState().downloading).toEqual([]);
  });
});
