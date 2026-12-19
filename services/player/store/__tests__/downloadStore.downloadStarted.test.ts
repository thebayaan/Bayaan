// @ai-generated
/**
 * `download_started` names the reciter and surah of the download that
 * started. Reciter and rewayah IDs are UUIDs with dashes in them, so the
 * download ID must be parsed, not split on '-' (which sent the UUID's first
 * group as the reciter and a piece of hex as the surah).
 */
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackDownloadCompleted: jest.fn(),
    trackDownloadStarted: jest.fn(),
  },
}));
jest.mock('@/services/downloadService', () => ({
  resolveFilePath: (name: string) => `file:///docs/${name}`,
  clearAllDownloads: jest.fn(async () => undefined),
  removeDownload: jest.fn(async () => undefined),
  extractFilename: (path: string) => path,
}));

import {analyticsService} from '@/services/analytics/AnalyticsService';
import {parseDownloadId} from '@/services/player/downloadId';
import {useDownloadStore} from '../downloadStore';

const RECITER = '072a646c-73f7-4443-a749-f55e1b011fb0';
const REWAYAH = '087ec556-62b2-459b-ba78-772ccbd2a2b7';
const trackDownloadStarted = analyticsService.trackDownloadStarted as jest.Mock;

beforeEach(() => {
  trackDownloadStarted.mockClear();
  useDownloadStore.setState({downloading: []});
});

describe('parseDownloadId', () => {
  it('reads a reciter UUID, the surah and a rewayah UUID', () => {
    expect(parseDownloadId(`${RECITER}-18-${REWAYAH}`)).toEqual({
      reciterId: RECITER,
      surahId: 18,
      rewayatId: REWAYAH,
    });
  });

  it('reads an ID without a rewayah', () => {
    expect(parseDownloadId(`${RECITER}-114`)).toEqual({
      reciterId: RECITER,
      surahId: 114,
    });
  });

  it('is null for an ID without a surah', () => {
    expect(parseDownloadId(`${RECITER}-`)).toBeNull();
    expect(parseDownloadId('__none__')).toBeNull();
  });
});

describe('setDownloading: download_started', () => {
  it('sends the whole reciter ID and the surah of a rewayah download', () => {
    useDownloadStore.getState().setDownloading(`${RECITER}-18-${REWAYAH}`);
    expect(trackDownloadStarted).toHaveBeenCalledTimes(1);
    expect(trackDownloadStarted).toHaveBeenCalledWith({
      surah_id: 18,
      reciter_id: RECITER,
    });
  });

  it('sends the whole reciter ID and the surah without a rewayah', () => {
    useDownloadStore.getState().setDownloading(`${RECITER}-2`);
    expect(trackDownloadStarted).toHaveBeenCalledWith({
      surah_id: 2,
      reciter_id: RECITER,
    });
  });

  it('sends nothing for an ID without a surah, and still marks it', () => {
    useDownloadStore.getState().setDownloading(`${RECITER}-`);
    expect(trackDownloadStarted).not.toHaveBeenCalled();
    expect(useDownloadStore.getState().downloading).toEqual([`${RECITER}-`]);
  });
});
