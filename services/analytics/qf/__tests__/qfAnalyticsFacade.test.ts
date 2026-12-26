// @ai-generated
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {qfAnalytics} from '../index';
import * as clients from '../QfAnalyticsClient';
import {createAnalyticsDependencies} from '../appDependencies';

jest.mock('@/services/auth/bayaanSessionStorage', () => ({
  getBayaanSession: async () => null,
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => ({playback: {rate: 1}})},
}));
jest.mock('@/utils/responsive', () => ({getIsTablet: () => false}));
const mockStore = new Map<string, string>();
const mockStorage = {failing: false};
jest.mock('react-native-mmkv', () => ({
  createMMKV: () => ({
    getString: (key: string) => mockStore.get(key),
    set: (key: string, value: string) => {
      if (mockStorage.failing) throw new Error('storage failed');
      mockStore.set(key, value);
    },
    remove: (key: string) => mockStore.delete(key),
    getAllKeys: () => [...mockStore.keys()],
  }),
}));
jest.mock('expo-crypto', () => {
  let id = 0;
  return {
    getRandomBytes: () => new Uint8Array([1, 2, 3, 4]),
    randomUUID: () =>
      `5b0c4e1a-2f7d-4c1e-9a65-${String((id += 1)).padStart(12, '0')}`,
  };
});
jest.mock('@/config/bayaanAuth', () => ({
  bayaanAuthConfig: {apiUrl: 'https://api.example.test'},
}));
jest.mock('@/utils/appVersion', () => ({readVersionInfo: () => null}));
jest.mock('@/i18n', () => ({__esModule: true, default: {language: 'en'}}));
jest.mock('@/store/analyticsConsentStore', () => ({
  useAnalyticsConsentStore: {
    persist: {
      hasHydrated: () => true,
      onFinishHydration: () => () => undefined,
    },
    getState: () => ({analyticsEnabled: true}),
    subscribe: () => () => undefined,
  },
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {getOrderedVerseKeysForPage: () => ['1:1', '1:2']},
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: {
    getState: () => ({
      viewMode: 'mushaf',
      rewayah: 'hafs',
      mushafRenderer: 'dk_v1',
    }),
  },
}));

process.env.EXPO_PUBLIC_BAYAAN_QF_ANALYTICS_ENABLED = 'true';
process.env.EXPO_PUBLIC_BAYAAN_API_KEY = 'byn_test_key';

function queuedRecords() {
  return [...mockStore.entries()]
    .filter(([key]) => key.startsWith('q:'))
    .map(([, value]) => JSON.parse(value))
    .sort((a, b) => a.seq - b.seq);
}

function totalSeconds(
  events: ReturnType<typeof queuedRecords>,
  name: string,
  account: string | null,
): number {
  return events
    .filter(record => record.event.name === name && record.account === account)
    .reduce((sum, record) => sum + record.event.properties.duration_seconds, 0);
}

function queued(): {name: string; location: unknown}[] {
  return queuedRecords().map(record => ({
    name: record.event.name,
    location: record.event.properties.page_location,
  }));
}

let client: clients.QfAnalyticsClient;

beforeAll(() => {
  jest.useFakeTimers();
  useBayaanAuthStore.getState().setSignedOut();
  const create = jest.spyOn(clients, 'createQfAnalyticsClient');
  qfAnalytics.start(createAnalyticsDependencies);
  client = create.mock.results[0].value;
  create.mockRestore();
  qfAnalytics.handleAppStateChange('active');
});
afterAll(() => jest.useRealTimers());

describe('qfAnalytics facade', () => {
  it('sends reading time under the screen it was read on', () => {
    qfAnalytics.screenViewed('/mushaf', 'mushaf');
    qfAnalytics.reading.setReaderFocused(true);
    qfAnalytics.reading.showPages([1]);
    jest.advanceTimersByTime(3_000);
    // The new screen's path comes before the reader's blur.
    qfAnalytics.screenViewed('/settings', 'settings');
    qfAnalytics.reading.setReaderFocused(false);
    expect(queued()).toEqual([
      {name: 'page_view', location: 'bayaan://mushaf'},
      {name: 'quran_reading_time', location: 'bayaan://mushaf'},
      {name: 'page_view', location: 'bayaan://settings'},
    ]);
  });

  it.each(['interactive', 'retry', 'direct'])(
    'keeps guest listening and reading separate on %s sign-in',
    mode => {
      const auth = useBayaanAuthStore.getState();
      qfAnalytics.reading.setReaderFocused(true);
      qfAnalytics.reading.showPages([1]);
      qfAnalytics.listening.segmentOpened({
        surahId: 2,
        reciterId: 'r1',
        reciterName: 'R',
        rewayahId: 'hafs',
      });
      jest.advanceTimersByTime(3000);
      const before = queued().length;
      if (mode === 'retry') {
        const failed = auth.setSigningIn();
        jest.advanceTimersByTime(4000);
        auth.setError('cancelled', failed);
        jest.advanceTimersByTime(2000);
      }
      const attempt = mode === 'direct' ? undefined : auth.setSigningIn();
      if (attempt !== undefined) jest.advanceTimersByTime(30_000);
      jest.advanceTimersByTime(800);
      auth.setAuthenticated({accountId: 'new'}, attempt);
      jest.advanceTimersByTime(3300);
      qfAnalytics.listening.segmentClosed();
      qfAnalytics.reading.setReaderFocused(false);
      const events = queuedRecords().slice(before);
      const guestSeconds = {interactive: 33, retry: 39, direct: 3}[mode];
      for (const name of ['audio_listening_time', 'quran_reading_time']) {
        expect(totalSeconds(events, name, null)).toBe(guestSeconds);
        expect(totalSeconds(events, name, 'new')).toBe(3);
      }
      expect(
        events
          .filter(record => record.event.name === 'sign_in')
          .map(record => record.account),
      ).toEqual(mode === 'direct' ? [] : ['new']);
      auth.setSignedOut();
    },
  );

  it('checkpointAll sends adhkar listening time too', () => {
    const before = queuedRecords().length;
    qfAnalytics.adhkarListening.start(
      () => ({dhikr_id: 'd1', category: 'morning', playback_speed: '1x'}),
      'd1',
    );
    jest.advanceTimersByTime(3_000);
    qfAnalytics.checkpointAll();
    const events = queuedRecords().slice(before);
    expect(totalSeconds(events, 'adhkar_listening_time', null)).toBe(3);
    qfAnalytics.adhkarListening.stop();
  });

  it('contains dependency failures during app state changes and flush', async () => {
    const active = jest
      .spyOn(client, 'setAppActive')
      .mockImplementationOnce(() => {
        throw new Error('clock failed');
      });
    const flush = jest
      .spyOn(client, 'flush')
      .mockImplementationOnce(() => {
        throw new Error('send check failed');
      })
      .mockRejectedValue(new Error('send failed'));
    try {
      expect(() =>
        qfAnalytics.handleAppStateChange('background'),
      ).not.toThrow();
      await expect(qfAnalytics.flush()).resolves.toBeUndefined();
    } finally {
      active.mockRestore();
      flush.mockRestore();
      qfAnalytics.handleAppStateChange('active');
    }
  });

  it('never throws into its caller', () => {
    mockStorage.failing = true;
    try {
      expect(() =>
        qfAnalytics.track('sign_out', {method: 'quran_foundation'}),
      ).not.toThrow();
      expect(() => qfAnalytics.screenViewed('/home', 'home')).not.toThrow();
      expect(() => {
        qfAnalytics.listening.segmentOpened({
          surahId: 2,
          reciterId: 'r1',
          reciterName: 'R',
          rewayahId: 'hafs',
        });
        jest.advanceTimersByTime(2_000);
        qfAnalytics.listening.segmentClosed();
        qfAnalytics.reading.stop();
      }).not.toThrow();
      return expect(qfAnalytics.flush()).resolves.toBeUndefined();
    } finally {
      mockStorage.failing = false;
    }
  });
});
