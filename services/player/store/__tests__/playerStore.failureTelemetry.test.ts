// @ai-generated
// The player store sends play_requested for each play intent, names the track
// of a failed load, and passes the audio service's load failures to
// failureTelemetry. Report-only: these hooks change no player state.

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
    setSourceLostHandler: jest.fn(),
    setLoadFailureListener: jest.fn(),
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
jest.mock('@/services/analytics/failureTelemetry', () => ({
  reportPlayRequested: jest.fn(),
  reportPlaybackFailure: jest.fn(() => Promise.resolve()),
  setFailureTrackLookup: jest.fn(),
}));

import {usePlayerStore} from '../playerStore';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {
  reportPlaybackFailure,
  reportPlayRequested,
  setFailureTrackLookup,
} from '@/services/analytics/failureTelemetry';
import type {Track} from '@/types/audio';

const RECITER = '362a60f0-7699-4c3e-9a1b-0d2f6c1e8a55';

function makeTrack(id: string, surahId = '1'): Track {
  return {
    id,
    url: `https://cdn.example.com/${id}.mp3`,
    title: `Track ${id}`,
    artist: 'Reciter',
    reciterId: RECITER,
    reciterName: 'Reciter',
    surahId,
    rewayatId: 'rw-1',
  } as unknown as Track;
}

const flush = () => new Promise<void>(r => setTimeout(r, 0));

// The registrations run once, at module load; read them before any clear.
const lookup = (setFailureTrackLookup as jest.Mock).mock.calls[0]?.[0] as (
  url: string,
) => unknown;
const failureListener = (expoAudioService.setLoadFailureListener as jest.Mock)
  .mock.calls[0]?.[0] as ((f: unknown) => void) | undefined;

describe('playerStore failure telemetry', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  it('registers a track lookup and a load-failure listener at load', () => {
    expect(typeof lookup).toBe('function');
    expect(typeof failureListener).toBe('function');
  });

  it('play() sends play_requested with the held source', async () => {
    await usePlayerStore
      .getState()
      .updateQueue([makeTrack('a'), makeTrack('b', '2')], 0);
    await flush();
    (reportPlayRequested as jest.Mock).mockClear();

    await usePlayerStore.getState().play();
    expect(reportPlayRequested).toHaveBeenCalledWith(
      'https://cdn.example.com/a.mp3',
      'play',
      true,
    );
  });

  it('play() of a source the player does not hold sends held_source false, once', async () => {
    await usePlayerStore
      .getState()
      .updateQueue([makeTrack('a'), makeTrack('b', '2')], 0);
    await flush();
    (reportPlayRequested as jest.Mock).mockClear();
    (expoAudioService.loadTrack as jest.Mock).mockClear();
    const holds = expoAudioService.holdsSource as jest.Mock;
    holds.mockReturnValue(false);
    try {
      await usePlayerStore.getState().play();
      await flush();
    } finally {
      holds.mockReturnValue(true);
    }
    expect(reportPlayRequested).toHaveBeenCalledTimes(1);
    expect(reportPlayRequested).toHaveBeenCalledWith(
      'https://cdn.example.com/a.mp3',
      'play',
      false,
    );
    // The load that play() does first plays nothing by itself: no second event.
    expect(expoAudioService.loadTrack).toHaveBeenCalled();
  });

  it('a load that plays at once sends play_requested with load_and_play', async () => {
    await usePlayerStore
      .getState()
      .updateQueue([makeTrack('a'), makeTrack('b', '2')], 0);
    await flush();
    (reportPlayRequested as jest.Mock).mockClear();

    await usePlayerStore.getState().skipToNext();
    await flush();
    expect(reportPlayRequested).toHaveBeenCalledWith(
      'https://cdn.example.com/b.mp3',
      'load_and_play',
      false,
    );
  });

  it('the lookup names the track of a URL, and null for an unknown URL', async () => {
    await usePlayerStore
      .getState()
      .updateQueue([makeTrack('a', '18'), makeTrack('b', '2')], 0);
    await flush();
    expect(lookup('https://cdn.example.com/a.mp3')).toEqual({
      reciterId: RECITER,
      rewayahId: 'rw-1',
      surahId: 18,
      isUserUpload: false,
    });
    expect(lookup('https://cdn.example.com/b.mp3')).toMatchObject({
      surahId: 2,
    });
    expect(lookup('https://cdn.example.com/none.mp3')).toBeNull();
  });

  it('a load failure goes to reportPlaybackFailure and changes no state', () => {
    const before = usePlayerStore.getState().playback;
    const failure = {
      url: 'https://cdn.example.com/a.mp3',
      stage: 'load_error',
      error: 'Source error',
      elapsedMs: 50,
    };
    failureListener?.(failure);
    expect(reportPlaybackFailure).toHaveBeenCalledWith(failure);
    expect(usePlayerStore.getState().playback).toBe(before);
    expect(expoAudioService.loadTrack).not.toHaveBeenCalled();
  });
});
