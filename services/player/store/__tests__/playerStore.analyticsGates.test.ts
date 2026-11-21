/**
 * @ai Qariah (TECH_DEBT #391, line 9 of
 * planning/posthog-event-cut-proposal.md).
 *
 * A run of seeks (a slider drag, taps on ±15 s) sent one `playback_seeked`
 * for each step. The store now sends one event for the run, with the first
 * `from_ms` and the last `to_ms`. (Line 4, the skip at an automatic advance,
 * moved to upstream's ListenSession in the 2026-11-16 sync.)
 */

jest.mock('@/services/audio/ExpoAudioService', () => ({
  expoAudioService: {
    loadTrack: jest.fn(() => Promise.resolve()),
    play: jest.fn(() => Promise.resolve(true)),
    pause: jest.fn(() => Promise.resolve()),
    seekTo: jest.fn(() => Promise.resolve()),
    getDuration: jest.fn(() => 120),
    getIsLoaded: jest.fn(() => true),
    holdsSource: jest.fn(() => true),
    runningLoad: jest.fn(() => null),
    getCurrentTime: jest.fn(() => 0),
    getPosition: jest.fn(() => 0),
    getIsPlaying: jest.fn(() => false),
    setRate: jest.fn(),
    cleanup: jest.fn(),
  },
}));

jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mainWillPlay: jest.fn()},
}));

jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackPlaybackSkipped: jest.fn(),
    trackPlaybackSeeked: jest.fn(),
    trackRateChanged: jest.fn(),
    listenSession: {end: jest.fn(), start: jest.fn()},
  },
}));

jest.mock('@/services/diagnostics/diagnostics', () => ({
  diagBreadcrumb: jest.fn(),
}));

jest.mock('@/services/diagnostics/playbackHealth', () => ({
  notePlaybackAutoPlayLoad: jest.fn(),
}));

import {usePlayerStore} from '../playerStore';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {
  flushPendingSeek,
  SEEK_RUN_MS,
} from '@/services/analytics/qariahEventGates';
import type {Track} from '@/types/audio';

const analytics = analyticsService as unknown as {
  trackPlaybackSeeked: jest.Mock;
};

function makeTrack(id: string, surahId: string): Track {
  return {
    id,
    url: `https://cdn.example.com/${id}.mp3`,
    title: `Track ${id}`,
    artist: 'Test Reciter',
    reciterId: 'test-reciter',
    reciterName: 'Test Reciter',
    surahId,
  } as unknown as Track;
}

const flush = () => new Promise<void>(r => setTimeout(r, 0));

/** A loaded queue of two surahs on track 0, in 'playing'. */
async function startQueue(): Promise<void> {
  await usePlayerStore
    .getState()
    .updateQueue([makeTrack('r:1', '1'), makeTrack('r:2', '2')], 0);
  await flush();
  usePlayerStore.getState().updatePlaybackState({state: 'playing'});
  jest.clearAllMocks();
}

describe('playback_seeked: one event for a run of seeks (TECH_DEBT #391 line 9)', () => {
  beforeEach(async () => {
    usePlayerStore.getState().reset();
    await startQueue();
    jest.useFakeTimers();
  });

  afterEach(() => {
    flushPendingSeek();
    jest.useRealTimers();
  });

  it('three ±15 s taps in a row send one event: the first from, the last to', async () => {
    usePlayerStore.getState().updatePlaybackState({position: 10});

    await usePlayerStore.getState().seekTo(25);
    await jest.advanceTimersByTimeAsync(400);
    await usePlayerStore.getState().seekTo(40);
    await jest.advanceTimersByTimeAsync(400);
    await usePlayerStore.getState().seekTo(55);

    expect(analytics.trackPlaybackSeeked).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(SEEK_RUN_MS);

    expect(analytics.trackPlaybackSeeked).toHaveBeenCalledTimes(1);
    expect(analytics.trackPlaybackSeeked).toHaveBeenCalledWith({
      surah_id: 1,
      from_ms: 10_000,
      to_ms: 55_000,
    });
  });

  it('two seeks further apart than the run window send two events', async () => {
    usePlayerStore.getState().updatePlaybackState({position: 10});

    await usePlayerStore.getState().seekTo(30);
    await jest.advanceTimersByTimeAsync(SEEK_RUN_MS + 100);
    await usePlayerStore.getState().seekTo(90);
    await jest.advanceTimersByTimeAsync(SEEK_RUN_MS + 100);

    expect(analytics.trackPlaybackSeeked).toHaveBeenCalledTimes(2);
    expect(analytics.trackPlaybackSeeked.mock.calls[0][0]).toEqual({
      surah_id: 1,
      from_ms: 10_000,
      to_ms: 30_000,
    });
    expect(analytics.trackPlaybackSeeked.mock.calls[1][0]).toEqual({
      surah_id: 1,
      from_ms: 30_000,
      to_ms: 90_000,
    });
  });

  it('a seek on the next track sends the pending seek of the last track first', async () => {
    usePlayerStore.getState().updatePlaybackState({position: 10});
    await usePlayerStore.getState().seekTo(20);

    await usePlayerStore.getState().skipToNext();
    usePlayerStore.getState().updatePlaybackState({position: 0});
    await usePlayerStore.getState().seekTo(5);

    expect(analytics.trackPlaybackSeeked).toHaveBeenCalledTimes(1);
    expect(analytics.trackPlaybackSeeked).toHaveBeenCalledWith({
      surah_id: 1,
      from_ms: 10_000,
      to_ms: 20_000,
    });
    await jest.advanceTimersByTimeAsync(SEEK_RUN_MS);
    expect(analytics.trackPlaybackSeeked).toHaveBeenCalledTimes(2);
    expect(analytics.trackPlaybackSeeked).toHaveBeenLastCalledWith({
      surah_id: 2,
      from_ms: 0,
      to_ms: 5_000,
    });
  });
});
