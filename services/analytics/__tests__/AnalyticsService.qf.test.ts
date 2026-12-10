// @ai-generated
// The listening session feeds the QF sink as well as PostHog.
jest.mock('../qf', () => ({
  qfAnalytics: {
    listening: {
      started: jest.fn(),
      paused: jest.fn(),
      resumed: jest.fn(),
      completed: jest.fn(),
      skipped: jest.fn(),
      segmentOpened: jest.fn(),
      segmentClosed: jest.fn(),
      rateChanged: jest.fn(),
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

const mockQf = (
  jest.requireMock('../qf') as {
    qfAnalytics: {listening: Record<string, jest.Mock>};
  }
).qfAnalytics.listening;

const TRACK = {
  surahId: 2,
  reciterId: 'r1',
  reciterName: 'R',
  rewayahId: 'hafs',
};

describe('AnalyticsService → QF listening', () => {
  it('passes the session events and segments through', () => {
    const session = analyticsService.listenSession;
    session.start(TRACK, 0);
    expect(mockQf.started).toHaveBeenCalledWith(
      expect.objectContaining({surah_id: 2, reciter_id: 'r1'}),
    );
    expect(mockQf.segmentOpened).toHaveBeenCalledWith(TRACK);
    session.playingChanged(false, {positionMs: 1000, durationMs: 600_000});
    expect(mockQf.segmentClosed).toHaveBeenCalledTimes(1);
    expect(mockQf.paused).toHaveBeenCalledTimes(1);
    session.end('completed', {durationMs: 600_000, autoplayNext: false});
    expect(mockQf.completed).toHaveBeenCalledTimes(1);
  });

  it('passes speed changes through', () => {
    analyticsService.trackRateChanged({old_rate: 1, new_rate: 1.25});
    expect(mockQf.rateChanged).toHaveBeenCalledWith(1.25);
  });
});
