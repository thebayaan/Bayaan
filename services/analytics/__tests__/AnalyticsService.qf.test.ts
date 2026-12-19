jest.mock('@/store/analyticsConsentStore', () => ({
  useAnalyticsConsentStore: {
    getState: () => ({analyticsEnabled: true}),
    subscribe: jest.fn(),
    persist: {hasHydrated: () => true, onFinishHydration: jest.fn()},
  },
}));
jest.mock('../qf', () => ({
  qfAnalytics: {
    get listening() {
      return {};
    },
  },
}));
jest.mock('react-native-mmkv', () => ({
  createMMKV: () => ({
    getString: () => undefined,
    set: () => undefined,
    remove: () => undefined,
    getAllKeys: () => [],
  }),
}));
jest.mock('expo-crypto', () => ({randomUUID: () => 'id'}));
jest.mock('../LocalAggregationStore', () => ({
  localAggregationStore: {
    getToday: () => '2026-11-02',
    addListeningTime: jest.fn(),
  },
}));

import {analyticsService} from '../AnalyticsService';
import {localAggregationStore} from '../LocalAggregationStore';
import {qfAnalytics} from '../qf';

const listening = {
  started: jest.fn(),
  paused: jest.fn(),
  resumed: jest.fn(),
  completed: jest.fn(),
  skipped: jest.fn(),
  // @ai-start
  progress: jest.fn(),
  seeked: jest.fn(),
  // @ai-end
  segmentOpened: jest.fn(),
  segmentClosed: jest.fn(),
  rateChanged: jest.fn(),
  checkpoint: jest.fn(),
  reset: jest.fn(),
};
const capture = jest.fn();

const TRACK = {
  surahId: 2,
  reciterId: 'r1',
  reciterName: 'R',
  rewayahId: 'hafs',
};

const session = analyticsService.listenSession;
const at = {positionMs: 1000, durationMs: 600_000};

beforeEach(() => {
  jest.clearAllMocks();
  // The service is constructed before the facade installs its live tracker.
  jest.spyOn(qfAnalytics, 'listening', 'get').mockReturnValue(listening);
  analyticsService.setPostHogInstance({
    capture,
    register: jest.fn(),
    optIn: jest.fn().mockResolvedValue(undefined),
  } as unknown as Parameters<typeof analyticsService.setPostHogInstance>[0]);
});

afterEach(() => {
  session.end('replaced');
  jest.restoreAllMocks();
});

it('sends each playback action once to PostHog and Quran Foundation', () => {
  session.start(TRACK, 0);
  session.playingChanged(false, at);
  session.playingChanged(true, at);
  session.end('completed', {durationMs: at.durationMs, autoplayNext: false});

  expect(capture.mock.calls.map(([event]) => event)).toEqual([
    'playback_started',
    'playback_paused',
    'playback_resumed',
    'playback_completed',
  ]);
  expect(listening.started.mock.calls).toEqual([[capture.mock.calls[0][1]]]);
  expect(listening.paused.mock.calls).toEqual([[capture.mock.calls[1][1]]]);
  expect(listening.resumed.mock.calls).toEqual([[capture.mock.calls[2][1]]]);
  expect(listening.completed.mock.calls).toEqual([[capture.mock.calls[3][1]]]);
  expect(listening.segmentOpened.mock.calls).toEqual([[TRACK], [TRACK]]);
  expect(listening.segmentClosed).toHaveBeenCalledTimes(2);
});

it('excludes stalls from both the listening timer and local totals', () => {
  const clock = jest.spyOn(Date, 'now').mockReturnValue(1000);
  session.playingChanged(true, {...at, isBuffering: true});
  session.start(TRACK, 0);
  expect(listening.segmentOpened).not.toHaveBeenCalled();
  session.playingChanged(true, at);
  clock.mockReturnValue(2000);
  session.playingChanged(true, {...at, isBuffering: true});
  expect(listening.segmentClosed).toHaveBeenCalledTimes(1);
  clock.mockReturnValue(8000);
  session.playingChanged(true, at);
  clock.mockReturnValue(10_000);
  session.end('skipped', {direction: 'next', positionMs: 3000});

  expect(listening.segmentOpened.mock.calls).toEqual([[TRACK], [TRACK]]);
  expect(listening.segmentClosed).toHaveBeenCalledTimes(2);
  expect(listening.resumed).not.toHaveBeenCalled();
  expect(listening.skipped).toHaveBeenCalledWith(
    expect.objectContaining({listened_ms: 3000}),
  );
  expect(capture).toHaveBeenCalledWith(
    'playback_skipped',
    listening.skipped.mock.calls[0][0],
  );
  const addTime = jest.mocked(localAggregationStore.addListeningTime);
  expect(addTime.mock.calls).toEqual([
    ['2026-11-02', 1000, '2', 'r1'],
    ['2026-11-02', 2000, '2', 'r1'],
  ]);
});

it('keeps playback running if the Quran Foundation listener throws', () => {
  listening.started.mockImplementationOnce(() => {
    throw new Error('playback rate unavailable');
  });
  expect(() => session.start(TRACK, 0)).not.toThrow();
  expect(listening.started).toHaveBeenCalledTimes(1);
  expect(capture).toHaveBeenCalledWith('playback_started', expect.any(Object));
});

it('keeps rate changes independent of the listening session', () => {
  listening.rateChanged.mockImplementationOnce(() => {
    throw new Error('rate unavailable');
  });
  const props = {old_rate: 1, new_rate: 1.5};
  expect(() => analyticsService.trackRateChanged(props)).not.toThrow();
  expect(capture).toHaveBeenCalledWith('rate_changed', props);
  expect(listening.rateChanged).toHaveBeenCalledTimes(1);
});

it('routes speed changes through both adapters', () => {
  const props = {old_rate: 1, new_rate: 1.25};
  analyticsService.trackRateChanged(props);
  expect(capture).toHaveBeenCalledWith('rate_changed', props);
  expect(listening.rateChanged).toHaveBeenCalledWith(1.25);
});
