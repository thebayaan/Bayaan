// @ai-generated
// downloadSurah: a non-2xx response is a failure (expo-file-system's
// downloadAsync() does not reject on one), and each failure sends
// download_failed. A download with no byte for DOWNLOAD_STALL_MS sends
// download_stalled once.
import * as FileSystem from 'expo-file-system/legacy';
import {fetchAudioUrl} from '@/services/dataService';
import {downloadSurah} from '@/services/downloadService';
import {
  DOWNLOAD_STALL_MS,
  reportDownloadFailed,
  reportDownloadStalled,
} from '@/services/analytics/failureTelemetry';

type ProgressCb = (p: {
  totalBytesWritten: number;
  totalBytesExpectedToWrite: number;
}) => void;

let mockDownloadAsync: jest.Mock;
let lastProgressCb: ProgressCb | undefined;

jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///docs/',
  getInfoAsync: jest.fn(async () => ({exists: false})),
  deleteAsync: jest.fn(async () => undefined),
  createDownloadResumable: jest.fn(
    (_url: string, _path: string, _opts: unknown, cb: ProgressCb) => {
      lastProgressCb = cb;
      return {downloadAsync: () => mockDownloadAsync()};
    },
  ),
}));
jest.mock('@/services/dataService', () => ({
  fetchAudioUrl: jest.fn(
    async () => 'https://new.qariah-storage.xyz/r/hafs/018.mp3?sig=SECRET',
  ),
}));
jest.mock('@/services/analytics/failureTelemetry', () => ({
  DOWNLOAD_STALL_MS: 30000,
  reportDownloadFailed: jest.fn(),
  reportDownloadStalled: jest.fn(),
}));

const RECITER = '362a60f0-7699-4c3e-9a1b-0d2f6c1e8a55';

beforeAll(() => {
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
});
afterAll(() => {
  jest.restoreAllMocks();
});
beforeEach(() => {
  jest.clearAllMocks();
  lastProgressCb = undefined;
});

describe('downloadSurah failures', () => {
  it('an HTTP 403 deletes the saved body, rejects, and sends download_failed with the status and bytes', async () => {
    mockDownloadAsync = jest.fn(async () => {
      lastProgressCb?.({totalBytesWritten: 512, totalBytesExpectedToWrite: 0});
      return {status: 403, headers: {'Content-Length': '512'}};
    });

    await expect(downloadSurah(18, RECITER, 'rw-1')).rejects.toThrow(
      'HTTP 403',
    );

    expect(FileSystem.deleteAsync).toHaveBeenCalledWith(
      'file:///docs/018_362a60f0-7699-4c3e-9a1b-0d2f6c1e8a55_rw-1.mp3',
      {idempotent: true},
    );
    expect(reportDownloadFailed).toHaveBeenCalledTimes(1);
    expect(reportDownloadFailed).toHaveBeenCalledWith(
      expect.objectContaining({
        reciterId: RECITER,
        rewayahId: 'rw-1',
        surahId: 18,
        stage: 'http_status',
        httpStatus: 403,
        bytesReceived: 512,
        url: 'https://new.qariah-storage.xyz/r/hafs/018.mp3?sig=SECRET',
      }),
    );
  });

  it('a transfer error sends download_failed with stage transfer', async () => {
    mockDownloadAsync = jest.fn(async () => {
      lastProgressCb?.({
        totalBytesWritten: 1000,
        totalBytesExpectedToWrite: 4000,
      });
      throw new Error('The network connection was lost.');
    });

    await expect(downloadSurah(18, RECITER)).rejects.toThrow(
      'Failed to download Surah 18',
    );
    expect(reportDownloadFailed).toHaveBeenCalledWith(
      expect.objectContaining({
        stage: 'transfer',
        httpStatus: null,
        bytesReceived: 1000,
        bytesExpected: 4000,
      }),
    );
  });

  it('a URL lookup error sends download_failed with stage url_lookup', async () => {
    (fetchAudioUrl as jest.Mock).mockRejectedValueOnce(new Error('no rewayah'));
    await expect(downloadSurah(18, RECITER)).rejects.toThrow('no rewayah');
    expect(reportDownloadFailed).toHaveBeenCalledWith(
      expect.objectContaining({stage: 'url_lookup', url: null}),
    );
  });

  it('a 200 response succeeds and sends no failure', async () => {
    mockDownloadAsync = jest.fn(async () => ({
      status: 200,
      headers: {'Content-Length': '10'},
    }));
    await expect(downloadSurah(18, RECITER)).resolves.toEqual({
      filePath: '018_362a60f0-7699-4c3e-9a1b-0d2f6c1e8a55.mp3',
      fileSize: 10,
    });
    expect(reportDownloadFailed).not.toHaveBeenCalled();
    expect(reportDownloadStalled).not.toHaveBeenCalled();
  });

  it('no byte for DOWNLOAD_STALL_MS sends download_stalled once; the download goes on', async () => {
    jest.useFakeTimers();
    try {
      let finish: (v: unknown) => void = () => undefined;
      mockDownloadAsync = jest.fn(
        () =>
          new Promise(resolve => {
            finish = resolve;
          }),
      );
      const done = downloadSurah(18, RECITER);
      await jest.advanceTimersByTimeAsync(DOWNLOAD_STALL_MS - 1);
      expect(reportDownloadStalled).not.toHaveBeenCalled();
      await jest.advanceTimersByTimeAsync(1);
      expect(reportDownloadStalled).toHaveBeenCalledTimes(1);
      expect(reportDownloadStalled).toHaveBeenCalledWith(
        expect.objectContaining({reciterId: RECITER, surahId: 18}),
      );

      finish({status: 200, headers: {'Content-Length': '10'}});
      await expect(done).resolves.toMatchObject({fileSize: 10});
      expect(jest.getTimerCount()).toBe(0);
    } finally {
      jest.useRealTimers();
    }
  });

  it('a download that gets bytes sends no download_stalled', async () => {
    jest.useFakeTimers();
    try {
      let finish: (v: unknown) => void = () => undefined;
      mockDownloadAsync = jest.fn(
        () =>
          new Promise(resolve => {
            lastProgressCb?.({
              totalBytesWritten: 1,
              totalBytesExpectedToWrite: 10,
            });
            finish = resolve;
          }),
      );
      const done = downloadSurah(18, RECITER);
      await jest.advanceTimersByTimeAsync(DOWNLOAD_STALL_MS + 1);
      expect(reportDownloadStalled).not.toHaveBeenCalled();
      finish({status: 200, headers: {}});
      await done;
    } finally {
      jest.useRealTimers();
    }
  });
});
