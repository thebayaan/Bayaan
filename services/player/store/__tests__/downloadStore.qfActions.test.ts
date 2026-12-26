// @ai-generated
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
jest.mock('@/services/analytics/qf/qfAction', () => ({qfAction: jest.fn()}));

import {qfAction} from '@/services/analytics/qf/qfAction';
import {useDownloadStore} from '../downloadStore';

const sent = () =>
  (qfAction as jest.Mock).mock.calls.map(([name, props]) => ({name, props}));

beforeEach(() => {
  (qfAction as jest.Mock).mockClear();
  useDownloadStore.setState({downloading: []});
});

describe('audio_download_started', () => {
  it('reads reciter and rewayah IDs that hold dashes', () => {
    const reciter = '0c8b1f2e-4a5d-4e3f-9a1b-2c3d4e5f6a7b';
    const rewayah = '9f8e7d6c-5b4a-4c3d-8e2f-1a0b9c8d7e6f';
    useDownloadStore.getState().setDownloading(`${reciter}-36-${rewayah}`);
    useDownloadStore.getState().setDownloading('abdul-basit-2');
    expect(sent()).toEqual([
      {
        name: 'audio_download_started',
        props: {surah_number: 36, recitation_id: reciter, rewayah_id: rewayah},
      },
      {
        name: 'audio_download_started',
        props: {surah_number: 2, recitation_id: 'abdul-basit'},
      },
    ]);
  });
});
