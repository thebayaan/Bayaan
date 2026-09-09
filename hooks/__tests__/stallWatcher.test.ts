/**
 * Guards the two defects a Pixel 3 telemetry run found on 2026-08-27.
 *
 * 1. `playback_stalled` was emitted once PER MOUNTED PLAYER. Three components
 *    render the notice, so every severity fired two or three times with
 *    independently computed elapsed values. The multiplier moves with UI state,
 *    so the inflation could not be divided out later.
 * 2. `playback_first_audio` was fully defined but had NO call site, so the
 *    stall rate had no denominator.
 *
 * @ai
 */
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackPlaybackStalled: jest.fn(),
    trackPlaybackFirstAudio: jest.fn(),
  },
}));
jest.mock('@/services/audio/ExpoAudioService', () => ({
  expoAudioService: {
    getWaitingDiagnostics: () => ({
      timeControlStatus: null,
      reasonForWaitingToPlay: null,
      isLoaded: null,
    }),
    getLoadTimedOut: () => false,
  },
}));

const playback = {state: 'buffering'};
const queue = {
  tracks: [{id: 't1', surahId: '36', reciterId: 'r1'}],
  currentIndex: 0,
};
const progress = {position: 0};

jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => ({playback, queue})},
}));
jest.mock('@/services/player/store/progressStore', () => ({
  useProgressStore: {getState: () => progress},
}));

import {analyticsService} from '@/services/analytics/AnalyticsService';
import {
  __stallWatcherInternals,
  __resetStallWatcherForTests,
} from '@/hooks/useStalledPlaybackNotice';

const stalled = analyticsService.trackPlaybackStalled as jest.Mock;
const firstAudio = analyticsService.trackPlaybackFirstAudio as jest.Mock;

describe('stall watcher — singleton emission', () => {
  beforeEach(() => {
    __resetStallWatcherForTests();
    stalled.mockClear();
    firstAudio.mockClear();
    playback.state = 'buffering';
    progress.position = 0;
    queue.tracks = [{id: 't1', surahId: '36', reciterId: 'r1'}];
    jest.useFakeTimers();
    jest.setSystemTime(0);
  });
  afterEach(() => {
    jest.clearAllTimers();
    jest.useRealTimers();
  });

  it('emits playback_stalled ONCE per severity, however many players render it', () => {
    // Drive the shared tick directly — this is the singleton every mounted
    // player now shares. Before the fix each player owned its own tracker and
    // its own guard, so this same sequence produced one event per player.
    __stallWatcherInternals.tick(); // opens the window
    jest.setSystemTime(9000);
    __stallWatcherInternals.tick(); // past slowMs
    jest.setSystemTime(10000);
    __stallWatcherInternals.tick(); // still slow — must NOT re-emit

    expect(stalled).toHaveBeenCalledTimes(1);
    expect(stalled.mock.calls[0][0].severity).toBe('slow');

    jest.setSystemTime(26000);
    __stallWatcherInternals.tick(); // escalate
    jest.setSystemTime(27000);
    __stallWatcherInternals.tick(); // still stalled — must NOT re-emit

    expect(stalled).toHaveBeenCalledTimes(2);
    expect(stalled.mock.calls[1][0].severity).toBe('stalled');
  });

  it('emits playback_first_audio once, when the position first advances', () => {
    playback.state = 'playing';
    __stallWatcherInternals.tick(); // registers the track, starts the clock
    expect(firstAudio).not.toHaveBeenCalled();

    jest.setSystemTime(3000);
    progress.position = 1.5;
    __stallWatcherInternals.tick();

    expect(firstAudio).toHaveBeenCalledTimes(1);
    const p = firstAudio.mock.calls[0][0];
    expect(p.surah_id).toBe(36);
    expect(p.time_to_first_audio_ms).toBe(3000);

    // It is a FIRST-audio event: further progress must not re-emit.
    jest.setSystemTime(4000);
    progress.position = 2.5;
    __stallWatcherInternals.tick();
    expect(firstAudio).toHaveBeenCalledTimes(1);
  });

  it('re-arms first-audio for the next track', () => {
    playback.state = 'playing';
    __stallWatcherInternals.tick();
    jest.setSystemTime(2000);
    progress.position = 1;
    __stallWatcherInternals.tick();
    expect(firstAudio).toHaveBeenCalledTimes(1);

    queue.tracks = [{id: 't2', surahId: '55', reciterId: 'r1'}];
    progress.position = 0;
    jest.setSystemTime(5000);
    __stallWatcherInternals.tick(); // new track registers
    jest.setSystemTime(6500);
    progress.position = 1.2;
    __stallWatcherInternals.tick();

    expect(firstAudio).toHaveBeenCalledTimes(2);
    expect(firstAudio.mock.calls[1][0].surah_id).toBe(55);
  });

  it('does not report first audio while the user has it paused', () => {
    playback.state = 'paused';
    __stallWatcherInternals.tick();
    jest.setSystemTime(3000);
    progress.position = 12; // a scrub, not playback
    __stallWatcherInternals.tick();
    expect(firstAudio).not.toHaveBeenCalled();
  });
});
