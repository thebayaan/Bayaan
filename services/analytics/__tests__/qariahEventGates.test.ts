// @ai Qariah (TECH_DEBT #391): the rules that send each analytics signal once.

// The pause, resume, skip and app-lifecycle rules moved to upstream's
// ListenSession (services/analytics/__tests__/ListenSession*.test.ts).

const mockAnalytics = {
  trackPlaybackSeeked: jest.fn(),
};
jest.mock('../AnalyticsService', () => ({
  get analyticsService() {
    return mockAnalytics;
  },
}));

import {
  firstOpenInSession,
  flushPendingSeek,
  noteSeek,
  SEEK_RUN_MS,
} from '../qariahEventGates';

beforeEach(() => {
  jest.clearAllMocks();
});

describe('noteSeek (line 9)', () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => {
    flushPendingSeek();
    jest.useRealTimers();
  });

  it('sends one event for a run, SEEK_RUN_MS after the last seek', () => {
    noteSeek('r:1', {surah_id: 1, from_ms: 0, to_ms: 15_000});
    jest.advanceTimersByTime(SEEK_RUN_MS - 1);
    noteSeek('r:1', {surah_id: 1, from_ms: 15_000, to_ms: 30_000});
    jest.advanceTimersByTime(SEEK_RUN_MS - 1);
    expect(mockAnalytics.trackPlaybackSeeked).not.toHaveBeenCalled();

    jest.advanceTimersByTime(1);
    expect(mockAnalytics.trackPlaybackSeeked).toHaveBeenCalledTimes(1);
    expect(mockAnalytics.trackPlaybackSeeked).toHaveBeenCalledWith({
      surah_id: 1,
      from_ms: 0,
      to_ms: 30_000,
    });
  });

  it('a seek on another track sends the pending event at once', () => {
    noteSeek('r:1', {surah_id: 1, from_ms: 0, to_ms: 15_000});
    noteSeek('r:2', {surah_id: 2, from_ms: 0, to_ms: 9_000});
    expect(mockAnalytics.trackPlaybackSeeked).toHaveBeenCalledTimes(1);
    expect(mockAnalytics.trackPlaybackSeeked).toHaveBeenCalledWith({
      surah_id: 1,
      from_ms: 0,
      to_ms: 15_000,
    });
  });

  it('flushPendingSeek with nothing pending sends nothing', () => {
    flushPendingSeek();
    expect(mockAnalytics.trackPlaybackSeeked).not.toHaveBeenCalled();
  });
});

describe('firstOpenInSession (line 6)', () => {
  it('is true once for each page of a session', () => {
    const opened = new Set<number>();
    expect(firstOpenInSession(opened, 5)).toBe(true);
    expect(firstOpenInSession(opened, 6)).toBe(true);
    expect(firstOpenInSession(opened, 5)).toBe(false);
    expect(firstOpenInSession(new Set<number>(), 5)).toBe(true);
  });
});
