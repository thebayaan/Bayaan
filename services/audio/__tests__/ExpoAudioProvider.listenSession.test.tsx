// @ai-generated
// The listening session of a track, end to end: the real provider over the
// real player store and the real AnalyticsService. Only the native player, its
// service and the side services are fakes. The test sends native status
// updates the way expo-audio does: after the store action that caused them.
import React from 'react';
import {act, create, ReactTestRenderer} from 'react-test-renderer';
import type {Track} from '@/types/audio';

type Status = {
  isLoaded: boolean;
  playing: boolean;
  isBuffering: boolean;
  currentTime: number;
  duration: number;
  didJustFinish: boolean;
};

let mockStatus: Status = {
  isLoaded: false,
  playing: false,
  isBuffering: false,
  currentTime: 0,
  duration: 0,
  didJustFinish: false,
};
const mockStatusListeners = new Set<() => void>();
// The provider's own listeners on the player: it reads the end of a track
// there. expo-audio sends each status to them as well as to the hook.
const mockPlayerListeners = new Set<(status: object) => void>();
let mockNow = 1_000_000;

jest.mock('expo-audio', () => {
  const {useSyncExternalStore} = jest.requireActual('react');
  const player = {
    playing: false,
    playbackRate: 1,
    get currentStatus() {
      return mockStatus;
    },
    addListener: (_event: string, listener: (status: object) => void) => {
      mockPlayerListeners.add(listener);
      return {remove: () => mockPlayerListeners.delete(listener)};
    },
  };
  const subscribe = (listener: () => void) => {
    mockStatusListeners.add(listener);
    return () => mockStatusListeners.delete(listener);
  };
  return {
    createAudioPlayer: () => player,
    useAudioPlayerStatus: () =>
      useSyncExternalStore(subscribe, () => mockStatus),
  };
});

jest.mock('@/services/audio/ExpoAudioService', () => ({
  expoAudioService: {
    initialize: jest.fn(() => Promise.resolve()),
    setPlayer: jest.fn(),
    loadTrack: jest.fn(() => Promise.resolve()),
    play: jest.fn(() => Promise.resolve()),
    pause: jest.fn(() => Promise.resolve()),
    seekTo: jest.fn(() => Promise.resolve()),
    setRate: jest.fn(),
    cleanup: jest.fn(),
    getPosition: jest.fn(() => mockStatus.currentTime),
    getCurrentTime: jest.fn(() => mockStatus.currentTime),
    getDuration: jest.fn(() => mockStatus.duration),
    getIsLoaded: jest.fn(() => true),
    getIsPlaying: jest.fn(() => mockStatus.playing),
    isSourceReady: jest.fn(() => true),
  },
}));
jest.mock('@/services/audio/LockScreenService', () => ({
  lockScreenService: {
    startSync: jest.fn(() => Promise.resolve()),
    stopSync: jest.fn(),
  },
}));
jest.mock('@/services/audio/AmbientAudioService', () => ({
  ambientAudioService: {hasPlayer: () => false, getIsPlaying: () => false},
}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {getActiveSource: () => 'main', mainWillPlay: jest.fn()},
}));
jest.mock('@/services/audio/MushafAudioService', () => ({
  mushafAudioService: {},
}));
jest.mock('@/services/widgets/syncWidgets', () => ({
  markPlayerReadyForWidgets: jest.fn(),
}));
jest.mock('@/services/adhkar/playback/adhkarPlaybackEngine', () => ({
  startAdhkarPlaybackEngine: () => () => undefined,
}));
jest.mock('@/services/widgets/live-activity/syncAdhkarActivity', () => ({
  startAdhkarActivitySync: () => () => undefined,
}));
jest.mock('@/services/adhkar/playback/sessionPersistence', () => ({
  startSessionSaving: () => () => undefined,
  restoreSavedSession: () => Promise.resolve(),
}));
const mockUpdateProgress = jest.fn();
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: {
    getState: () => ({
      updateProgress: (...args: unknown[]) => mockUpdateProgress(...args),
      updateUploadProgress: jest.fn(),
    }),
  },
}));
jest.mock('@/store/ambientStore', () => ({
  useAmbientStore: {getState: () => ({isEnabled: false, currentSound: null})},
}));
jest.mock('@/store/mushafPlayerStore', () => ({
  useMushafPlayerStore: (select: (s: {playbackState: string}) => unknown) =>
    select({playbackState: 'idle'}),
}));

const mockStorage = new Map<string, string>();
jest.mock('react-native-mmkv', () => ({
  createMMKV: () => ({
    getString: (key: string) => mockStorage.get(key),
    set: (key: string, value: string) => mockStorage.set(key, value),
    delete: (key: string) => mockStorage.delete(key),
    getAllKeys: () => Array.from(mockStorage.keys()),
  }),
}));
jest.mock('expo-crypto', () => ({randomUUID: () => 'test-device-id'}));
const mockAddListeningTime = jest.fn();
jest.mock('@/services/analytics/LocalAggregationStore', () => ({
  localAggregationStore: {
    getToday: () => '2026-11-14',
    addListeningTime: (...args: unknown[]) => mockAddListeningTime(...args),
    incrementMeaningfulListens: jest.fn(),
    markSurahCompleted: jest.fn(),
  },
}));

import {ExpoAudioProvider} from '../ExpoAudioProvider';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {qfAnalytics} from '@/services/analytics/qf';
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';
// @ai-start
import {
  createQfListening,
  type QfListeningDeps,
} from '@/services/analytics/qf/qfListening';
import {seekBy} from '@/components/player/v2/seekBy';
// @ai-end

const capture = jest.fn();

function track(id: string, surahId: string): Track {
  return {
    id,
    url: `https://cdn.example.com/${id}.mp3`,
    title: `Surah ${surahId}`,
    artist: 'Reciter',
    reciterId: 'reciter-1',
    reciterName: 'Reciter One',
    surahId,
  };
}

/** The playback events that went to PostHog, in order. */
function events(): string[] {
  return capture.mock.calls
    .map(([name]) => name as string)
    .filter(name => name.startsWith('playback_'));
}

function eventProps(name: string): Record<string, unknown>[] {
  return capture.mock.calls
    .filter(([event]) => event === name)
    .map(([, props]) => props as Record<string, unknown>);
}

function listenedTotal(): number {
  return mockAddListeningTime.mock.calls.reduce(
    (sum, [, ms]) => sum + (ms as number),
    0,
  );
}

/** A native status update from expo-audio. */
async function native(patch: Partial<Status>): Promise<void> {
  await act(async () => {
    mockStatus = {...mockStatus, didJustFinish: false, ...patch};
    mockStatusListeners.forEach(listener => listener());
    mockPlayerListeners.forEach(listener => listener(mockStatus));
  });
}

async function wait(seconds: number): Promise<void> {
  mockNow += seconds * 1000;
  await native({
    currentTime: mockStatus.playing
      ? mockStatus.currentTime + seconds
      : mockStatus.currentTime,
  });
}

async function storeAction(action: () => Promise<void>): Promise<void> {
  await act(async () => {
    await action();
  });
}

let renderer: ReactTestRenderer | undefined;

/** A queue of surahs 1 and 2 by one reciter, surah 1 playing from 0. */
async function playQueue(durationS: number): Promise<void> {
  await storeAction(() =>
    usePlayerStore
      .getState()
      .updateQueue([track('a', '1'), track('b', '2')], 0),
  );
  await native({isLoaded: true, duration: durationS, currentTime: 0});
  await storeAction(() => usePlayerStore.getState().play());
  await native({playing: true});
}

beforeAll(async () => {
  if (!useAnalyticsConsentStore.persist.hasHydrated()) {
    await new Promise<void>(resolve => {
      const unsub = useAnalyticsConsentStore.persist.onFinishHydration(() => {
        unsub();
        resolve();
      });
    });
  }
  analyticsService.setPostHogInstance({
    capture,
    register: jest.fn(),
    identify: jest.fn(),
    optIn: jest.fn(() => Promise.resolve()),
    optOut: jest.fn(() => Promise.resolve()),
  } as unknown as Parameters<typeof analyticsService.setPostHogInstance>[0]);
});

beforeEach(async () => {
  jest.spyOn(Date, 'now').mockImplementation(() => mockNow);
  mockStatus = {
    isLoaded: false,
    playing: false,
    isBuffering: false,
    currentTime: 0,
    duration: 0,
    didJustFinish: false,
  };
  usePlayerStore.getState().reset();
  await act(async () => {
    renderer = create(
      <ExpoAudioProvider>
        <></>
      </ExpoAudioProvider>,
    );
  });
  capture.mockClear();
  mockAddListeningTime.mockClear();
  mockUpdateProgress.mockClear();
});

afterEach(async () => {
  // Stop the player, so no listened time runs on into the next test.
  await native({playing: false});
  await act(async () => renderer?.unmount());
  jest.restoreAllMocks();
});

it('passes every playing status on as listening progress', async () => {
  // Android pauses JavaScript timers with the screen locked; these statuses
  // are what drives the 60-second listening send there.
  const progress = jest.spyOn(qfAnalytics.listening, 'progress');
  await playQueue(300);
  await wait(10);
  await wait(10);
  expect(progress.mock.calls.map(([ms]) => ms)).toEqual(
    expect.arrayContaining([10_000, 20_000]),
  );
  progress.mockRestore();
});

/** A status only the player's own listeners see: no render follows it. */
function listenerOnly(patch: Partial<Status>): void {
  mockStatus = {...mockStatus, didJustFinish: false, ...patch};
  mockPlayerListeners.forEach(listener => listener(mockStatus));
}

it('takes the listening position from the player listener, without a render', async () => {
  const progress = jest.spyOn(qfAnalytics.listening, 'progress');
  await playQueue(300);
  progress.mockClear();
  for (let s = 1; s <= 3; s++) {
    mockNow += 1000;
    listenerOnly({currentTime: s});
  }
  expect(progress.mock.calls.map(([ms]) => ms)).toEqual([1000, 2000, 3000]);
  progress.mockRestore();
});

it('passes on no position of a stall, a pause or the next track loading', async () => {
  const progress = jest.spyOn(analyticsService.listenSession, 'progress');
  await playQueue(300);
  await wait(5);
  progress.mockClear();
  listenerOnly({isBuffering: true, currentTime: 5});
  listenerOnly({isBuffering: false, playing: false, currentTime: 5});
  expect(progress).not.toHaveBeenCalled();
  await native({playing: true});
  progress.mockClear();
  // The next surah loads; the player still reports the outgoing one.
  let finish: () => void = () => undefined;
  jest.mocked(expoAudioService.loadTrack).mockImplementationOnce(
    () =>
      new Promise<void>(resolve => {
        finish = resolve;
      }),
  );
  let skipped: Promise<void> = Promise.resolve();
  await act(async () => {
    skipped = usePlayerStore.getState().skipToNext();
  });
  listenerOnly({currentTime: 6});
  expect(progress).not.toHaveBeenCalled();
  await act(async () => {
    finish();
    await skipped;
  });
  progress.mockRestore();
});

it.each(['home', 'reciter_page', 'playlist', 'search', 'direct'] as const)(
  'attributes the first start to %s but not a manual skip',
  async source => {
    await storeAction(() =>
      usePlayerStore
        .getState()
        .updateQueue([track('a', '1'), track('b', '2')], 0, 0, source),
    );
    expect(events()).toEqual([]);
    await native({isLoaded: true, playing: true, duration: 120});
    await native({playing: false, currentTime: 15});
    await storeAction(() => usePlayerStore.getState().play(source));
    await native({playing: true});
    await storeAction(() => usePlayerStore.getState().skipToNext());
    await native({playing: true, currentTime: 0});
    expect(eventProps('playback_started').map(p => p.source)).toEqual([
      source,
      'queue',
    ]);
  },
);

it('picking the paused track again from Home sends one start, not a resume', async () => {
  await playQueue(120);
  await wait(15);
  await storeAction(() => usePlayerStore.getState().pause());
  await native({playing: false});
  // The same surah picked again: it loads anew and plays from 0:00.
  await storeAction(() =>
    usePlayerStore
      .getState()
      .updateQueue([track('a', '1'), track('b', '2')], 0, 0, 'home'),
  );
  await native({playing: true, currentTime: 0});
  await wait(5);
  expect(events()).toEqual([
    'playback_started',
    'playback_paused',
    'playback_started',
  ]);
  expect(eventProps('playback_paused')).toEqual([
    expect.objectContaining({position_ms: 15_000}),
  ]);
  expect(eventProps('playback_started')[1]).toMatchObject({source: 'home'});
});

it('picking the playing track again closes its listening at the tap', async () => {
  await playQueue(120);
  await wait(20);
  const closed = jest.spyOn(qfAnalytics.listening, 'segmentClosed');
  await storeAction(() =>
    usePlayerStore
      .getState()
      .updateQueue([track('a', '1'), track('b', '2')], 0, 0, 'home'),
  );
  expect(closed).toHaveBeenCalledTimes(1);
  await native({playing: true, currentTime: 0});
  expect(events()).toEqual(['playback_started', 'playback_started']);
  closed.mockRestore();
});

it('a new selection of the same track starts once, then advances automatically', async () => {
  await playQueue(120);
  await storeAction(() =>
    usePlayerStore
      .getState()
      .updateQueue([track('a', '1'), track('b', '2')], 0, 0, 'playlist'),
  );
  await native({playing: true});
  await wait(119);
  await native({playing: false, currentTime: 120, didJustFinish: true});
  await native({playing: true, currentTime: 0});
  expect(eventProps('playback_started').map(p => p.source)).toEqual([
    'queue',
    'playlist',
    'autoplay',
  ]);
});

it('takes the new selection over an auto-advance still loading', async () => {
  await playQueue(120);
  let finish: () => void = () => undefined;
  jest.mocked(expoAudioService.loadTrack).mockImplementationOnce(
    () =>
      new Promise<void>(resolve => {
        finish = resolve;
      }),
  );
  await native({playing: false, currentTime: 120, didJustFinish: true});
  await storeAction(() =>
    usePlayerStore.getState().updateQueue([track('c', '3')], 0, 0, 'search'),
  );
  await act(async () => finish());
  await native({playing: true, currentTime: 0});
  expect(eventProps('playback_started')[1]).toMatchObject({
    surah_id: 3,
    source: 'search',
  });
});

it('one finished track in a queue sends completed once, and no paused or skipped', async () => {
  await playQueue(120);
  await wait(119);
  // iOS: the periodic time observer reports the stop first, then the end.
  await native({playing: false, currentTime: 119.6});
  await native({playing: false, currentTime: 120, didJustFinish: true});
  // skipToNext() loaded surah 2; expo-audio reports it playing.
  await native({playing: true, currentTime: 0, duration: 90});

  expect(events()).toEqual([
    'playback_started',
    'playback_completed',
    'playback_started',
  ]);
  expect(eventProps('playback_completed')[0]).toMatchObject({
    surah_id: 1,
    listened_ms: 119_000,
  });
  expect(eventProps('playback_started')[1]).toMatchObject({
    surah_id: 2,
    source: 'autoplay',
  });
  expect(listenedTotal()).toBe(119_000);
});

it('99 s of listening with a 10-minute pause in the middle reports 99 s', async () => {
  await playQueue(99);
  await wait(50);
  await storeAction(() => usePlayerStore.getState().pause());
  await native({playing: false});
  await wait(600);
  await storeAction(() => usePlayerStore.getState().play());
  await native({playing: true});
  await wait(49);
  await native({playing: false, currentTime: 99, didJustFinish: true});

  expect(eventProps('playback_paused')).toEqual([
    expect.objectContaining({listened_ms: 50_000}),
  ]);
  expect(eventProps('playback_completed')).toEqual([
    expect.objectContaining({listened_ms: 99_000, completion_pct: 100}),
  ]);
  expect(listenedTotal()).toBe(99_000);
});

it('a button pause, a button resume and an outside pause each send one event', async () => {
  await playQueue(300);
  await wait(10);

  await storeAction(() => usePlayerStore.getState().pause());
  await native({playing: false});
  expect(events()).toEqual(['playback_started', 'playback_paused']);

  await storeAction(() => usePlayerStore.getState().play());
  await native({playing: true});
  expect(events()).toEqual([
    'playback_started',
    'playback_paused',
    'playback_resumed',
  ]);

  // An interruption, or the lock screen: the store did not ask for it.
  await wait(10);
  await native({playing: false});
  expect(events()).toEqual([
    'playback_started',
    'playback_paused',
    'playback_resumed',
    'playback_paused',
  ]);
});

it('a button pause saves the position at once', async () => {
  await playQueue(300);
  await wait(5);
  await wait(2);
  await storeAction(() => usePlayerStore.getState().pause());
  await native({playing: false});

  const [reciterId, surahId, progress] =
    mockUpdateProgress.mock.calls.at(-1) ?? [];
  expect([reciterId, surahId]).toEqual(['reciter-1', 1]);
  expect(progress).toBeCloseTo(7 / 300);
});

it('a stall is not a pause: iOS reports playing false while it buffers', async () => {
  await playQueue(300);
  await wait(10);
  await native({playing: false, isBuffering: true});
  mockNow += 3000;
  await native({playing: true, isBuffering: false});
  expect(events()).toEqual(['playback_started']);
});

it('a pause during a stall: the paused time is not listened time', async () => {
  await playQueue(900);
  await wait(10);
  await native({playing: false, isBuffering: true});
  // iOS: a paused player with an empty buffer reports isBuffering, and no
  // other status comes while it is paused.
  await storeAction(() => usePlayerStore.getState().pause());
  await wait(600);
  await storeAction(() => usePlayerStore.getState().play());
  await native({playing: true, isBuffering: false});
  await wait(10);
  await storeAction(() => usePlayerStore.getState().pause());
  await native({playing: false});

  expect(events()).toEqual(['playback_started', 'playback_paused']);
  expect(eventProps('playback_paused')).toEqual([
    expect.objectContaining({listened_ms: 10_000}),
  ]);
  expect(listenedTotal()).toBe(20_000);
});

it('a pause during a stall on Android: playing stays true while it buffers', async () => {
  await playQueue(900);
  await wait(10);
  // Android: while ExoPlayer buffers, expo-audio reports the playing the user
  // asked for, so a stall keeps playing true, and isLoaded is false.
  await native({isBuffering: true, isLoaded: false});
  mockNow += 20_000;
  await native({});
  // A pause while it buffers sends no status. The stop comes when the buffer
  // fills, here 10 s later, and by then isBuffering is false.
  await storeAction(() => usePlayerStore.getState().pause());
  mockNow += 10_000;
  await native({playing: false, isBuffering: false, isLoaded: true});
  await wait(60);
  await storeAction(() => usePlayerStore.getState().play());
  await native({playing: true});
  await wait(10);
  await storeAction(() => usePlayerStore.getState().pause());
  await native({playing: false});

  expect(events()).toEqual(['playback_started', 'playback_paused']);
  expect(eventProps('playback_paused')).toEqual([
    expect.objectContaining({listened_ms: 10_000}),
  ]);
  expect(listenedTotal()).toBe(20_000);
});

it('an error while it plays on Android closes the segment: a later Next skips with the time played', async () => {
  await playQueue(900);
  await wait(10);
  // Android: an error takes ExoPlayer from READY to IDLE. expo-audio reports
  // playing false, isLoaded false and isBuffering false.
  await native({playing: false, isLoaded: false, isBuffering: false});
  await wait(120);
  await storeAction(() => usePlayerStore.getState().skipToNext());
  await native({isLoaded: true, playing: true, currentTime: 0, duration: 90});

  expect(events()).toEqual([
    'playback_started',
    'playback_skipped',
    'playback_started',
  ]);
  expect(eventProps('playback_skipped')).toEqual([
    expect.objectContaining({surah_id: 1, listened_ms: 10_000}),
  ]);
  expect(listenedTotal()).toBe(10_000);
});

it('Next on the last track with repeat off sends nothing, and the completion has the whole listen', async () => {
  await storeAction(() =>
    usePlayerStore.getState().updateQueue([track('a', '1')], 0),
  );
  await native({isLoaded: true, duration: 90, currentTime: 0});
  await storeAction(() => usePlayerStore.getState().play());
  await native({playing: true});
  await wait(20);
  // The end of the queue: the store stays on the track, and the audio plays on.
  await storeAction(() => usePlayerStore.getState().skipToNext());
  // The next status: here a new session would start, mid-track.
  await wait(1);
  await wait(69);
  await native({playing: false, currentTime: 90, didJustFinish: true});

  expect(events()).toEqual(['playback_started', 'playback_completed']);
  expect(eventProps('playback_completed')).toEqual([
    expect.objectContaining({listened_ms: 90_000, completion_pct: 100}),
  ]);
  expect(listenedTotal()).toBe(90_000);
});

it('repeat one: each loop completes once and starts again as autoplay', async () => {
  usePlayerStore.getState().setRepeatMode('track');
  await playQueue(60);
  await wait(59);
  await native({playing: false, currentTime: 60, didJustFinish: true});
  // The provider seeks to 0 and plays again.
  await native({playing: true, currentTime: 0});
  await wait(59);
  await native({playing: false, currentTime: 60, didJustFinish: true});

  expect(events()).toEqual([
    'playback_started',
    'playback_completed',
    'playback_started',
    'playback_completed',
  ]);
  expect(eventProps('playback_started')[1]).toMatchObject({
    surah_id: 1,
    source: 'autoplay',
  });
  expect(listenedTotal()).toBe(118_000);
});

// The completion of surah 1 says the queue goes on by itself. When surah 2
// then does not start (held paused during its load, or not loaded), the
// play that starts it later is the listener's.
describe('an auto-advance that did not play', () => {
  /** Holds the next loadTrack() open; returns its release. */
  function holdNextLoad(): () => Promise<void> {
    let finish: () => void = () => undefined;
    jest.mocked(expoAudioService.loadTrack).mockImplementationOnce(
      () =>
        new Promise<void>(resolve => {
          finish = resolve;
        }),
    );
    return async () => {
      await act(async () => finish());
    };
  }

  /** The listener plays surah 2 later; returns the source of that start. */
  async function laterPlaySource(): Promise<unknown> {
    await wait(300);
    await storeAction(() => usePlayerStore.getState().play());
    await native({isLoaded: true, playing: true, currentTime: 0, duration: 90});
    expect(events()).toEqual([
      'playback_started',
      'playback_completed',
      'playback_started',
    ]);
    expect(eventProps('playback_started')[1]).toMatchObject({surah_id: 2});
    return eventProps('playback_started')[1].source;
  }

  it('a pause while the next surah loads: the later play is not an autoplay', async () => {
    await playQueue(120);
    await wait(119);
    const finishLoad = holdNextLoad();
    await native({playing: false, currentTime: 120, didJustFinish: true});
    await storeAction(() => usePlayerStore.getState().pause());
    await finishLoad();
    await native({
      isLoaded: true,
      playing: false,
      currentTime: 0,
      duration: 90,
    });
    expect(usePlayerStore.getState().playback.state).toBe('paused');

    expect(await laterPlaySource()).toBe('queue');
  });

  it('the sleep timer ending while the next surah loads: the same', async () => {
    await playQueue(120);
    await wait(119);
    usePlayerStore.setState(state => ({
      settings: {...state.settings, sleepTimerEnd: mockNow + 1500},
    }));
    const finishLoad = holdNextLoad();
    await native({playing: false, currentTime: 120, didJustFinish: true});
    // A status during the load checks the timer, which has run out by then.
    mockNow += 2000;
    await native({currentTime: 120});
    await finishLoad();
    await native({
      isLoaded: true,
      playing: false,
      currentTime: 0,
      duration: 90,
    });
    expect(usePlayerStore.getState().playback.state).toBe('paused');

    expect(await laterPlaySource()).toBe('queue');
  });

  it('a next surah that fails to load: the retry is not an autoplay', async () => {
    const isSourceReady = jest.mocked(expoAudioService.isSourceReady);
    await playQueue(120);
    await wait(119);
    let failLoad: () => void = () => undefined;
    jest.mocked(expoAudioService.loadTrack).mockImplementationOnce(
      () =>
        new Promise<void>((_resolve, reject) => {
          failLoad = () => reject(new Error('offline'));
        }),
    );
    isSourceReady.mockImplementation(() => false);
    try {
      await native({playing: false, currentTime: 120, didJustFinish: true});
      await native({isLoaded: false, currentTime: 0, duration: 0});
      await act(async () => failLoad());
      expect(usePlayerStore.getState().queue.currentIndex).toBe(1);
      expect(usePlayerStore.getState().playback.state).toBe('paused');

      // The retry reloads surah 2 and plays it.
      await wait(60);
      await storeAction(() => usePlayerStore.getState().play());
      isSourceReady.mockImplementation(() => true);
      await native({
        isLoaded: true,
        playing: true,
        currentTime: 0,
        duration: 90,
      });
    } finally {
      isSourceReady.mockImplementation(() => true);
    }

    expect(events()).toEqual([
      'playback_started',
      'playback_completed',
      'playback_started',
    ]);
    expect(eventProps('playback_started')[1]).toMatchObject({
      surah_id: 2,
      source: 'queue',
    });
  });

  it('an auto-advance that plays is still an autoplay', async () => {
    await playQueue(120);
    await wait(119);
    const finishLoad = holdNextLoad();
    await native({playing: false, currentTime: 120, didJustFinish: true});
    await finishLoad();
    await native({isLoaded: true, playing: true, currentTime: 0, duration: 90});

    expect(events()).toEqual([
      'playback_started',
      'playback_completed',
      'playback_started',
    ]);
    expect(eventProps('playback_started')[1]).toMatchObject({
      surah_id: 2,
      source: 'autoplay',
    });
  });
});

/**
 * Ends surah 1 of 2 with `statuses`, rendered together, while the load of
 * surah 2 is held open, as waitForLoaded holds it on a device. Returns the
 * store and the progress saves (surah, progress, duration) at that moment.
 */
async function endWhileNextLoads(statuses: Partial<Status>[]) {
  await playQueue(120);
  await wait(60);
  let finishLoad: () => void = () => undefined;
  jest.mocked(expoAudioService.loadTrack).mockImplementationOnce(
    () =>
      new Promise<void>(resolve => {
        finishLoad = resolve;
      }),
  );
  mockUpdateProgress.mockClear();
  await act(async () => {
    for (const patch of statuses) {
      mockStatus = {...mockStatus, didJustFinish: false, ...patch};
      mockStatusListeners.forEach(listener => listener());
      mockPlayerListeners.forEach(listener => listener(mockStatus));
    }
  });
  const {queue, playback} = usePlayerStore.getState();
  const saved = mockUpdateProgress.mock.calls.map(call => call.slice(1));
  await act(async () => finishLoad());
  return {queue, playback, saved};
}

// The end of a track moves the store to the next one before React renders
// that end. The stop the end reports belongs to the track that ended.
it('the end of a track saves nothing into the next one while it loads', async () => {
  // Android: the status that reports the end is the first to report the stop.
  const {queue, playback, saved} = await endWhileNextLoads([
    {playing: false, currentTime: 120, didJustFinish: true},
  ]);

  expect([queue.currentIndex, playback.state]).toEqual([1, 'loading']);
  expect(saved).toEqual([[1, 1, 120]]);
  expect(playback.position).toBe(0);
});

it('the same when the stop and the end of a track reach one render', async () => {
  // iOS: the periodic observer's stop, then the end notification.
  const {queue, playback, saved} = await endWhileNextLoads([
    {playing: false, currentTime: 119.6},
    {playing: false, currentTime: 120, didJustFinish: true},
  ]);

  expect([queue.currentIndex, playback.state]).toEqual([1, 'loading']);
  expect(saved).toEqual([[1, 1, 120]]);
  expect(playback.position).toBe(0);
});

// @ai-start
/**
 * Counts listening time with the real Quran Foundation counter in place of
 * the idle one. Returns the records sent so far, as
 * [surah, start, end, duration] (seconds).
 */
function countListening(): () => number[][] {
  const sent: Record<string, number>[] = [];
  const send = ((name: string, props: Record<string, number>) => {
    if (name === 'audio_listening_time') sent.push(props);
  }) as unknown as QfListeningDeps['track'];
  const listening = createQfListening({
    track: send,
    getPlaybackRate: () => 1,
    now: () => mockNow,
  });
  jest.spyOn(qfAnalytics, 'listening', 'get').mockReturnValue(listening);
  return () =>
    sent.map(p => [
      p.surah_number,
      p.start_seconds,
      p.end_seconds,
      p.duration_seconds,
    ]);
}

// Removing the current track reloads the next one. Until that load returned,
// the store still said the removed surah was playing, so the next surah's
// first positions went to its session: a seek back to 0:00, and a record of
// the removed surah from 0:00 for audio that was the next one.
it('removing the track that plays ends its listening there; the next one stays out of it', async () => {
  const records = countListening();
  await playQueue(300);
  await wait(30);
  mockUpdateProgress.mockClear();
  let finishLoad: () => void = () => undefined;
  jest.mocked(expoAudioService.loadTrack).mockImplementationOnce(
    () =>
      new Promise<void>(resolve => {
        finishLoad = resolve;
      }),
  );
  let removed: Promise<void> = Promise.resolve();
  await act(async () => {
    removed = usePlayerStore.getState().removeFromQueue([0]);
  });
  // iOS plays the next surah by itself as soon as it is ready, before the
  // load returns.
  mockNow += 1000;
  await native({currentTime: 0.5, duration: 90});
  mockNow += 2000;
  await native({currentTime: 2.5});
  await act(async () => {
    finishLoad();
    await removed;
  });
  mockNow += 500;
  await native({currentTime: 3});
  await wait(10);
  mockNow += 500;
  await native({playing: false, currentTime: 13.5});

  expect(records()).toEqual([
    [1, 0, 30, 30],
    [2, 3, 14, 11],
  ]);
  // Nor did the next surah's position go into the removed one's progress.
  expect(
    mockUpdateProgress.mock.calls.filter(([, surah]) => surah === 1),
  ).toEqual([]);
});

it('passes on no position while the player holds another source than the track', async () => {
  const loadTrack = jest.mocked(expoAudioService.loadTrack);
  const isSourceReady = jest.mocked(expoAudioService.isSourceReady);
  let held: string | null = null;
  loadTrack.mockImplementation(async url => {
    held = url;
  });
  isSourceReady.mockImplementation(url => url === held);
  const progress = jest.spyOn(analyticsService.listenSession, 'progress');
  try {
    await playQueue(300);
    await wait(5);
    expect(progress).toHaveBeenCalled();
    progress.mockClear();
    // The player was given another source, and the store does not know.
    held = 'https://cdn.example.com/elsewhere.mp3';
    mockNow += 1000;
    listenerOnly({currentTime: 0.5});
    expect(progress).not.toHaveBeenCalled();
  } finally {
    loadTrack.mockImplementation(() => Promise.resolve());
    isSourceReady.mockImplementation(() => true);
  }
});

// The store takes a seek's target only once the seek returns. A second tap
// before that read the place the first one left as where the audio was.
it('two quick taps back: the second does not end the record where the first left', async () => {
  const records = countListening();
  await playQueue(300);
  await wait(100);
  let finishSeek: () => void = () => undefined;
  jest.mocked(expoAudioService.seekTo).mockImplementationOnce(
    () =>
      new Promise<void>(resolve => {
        finishSeek = resolve;
      }),
  );
  let first: Promise<void> = Promise.resolve();
  await act(async () => {
    first = seekBy(-15);
  });
  mockNow += 500;
  listenerOnly({currentTime: 85.5});
  mockNow += 200;
  await storeAction(() => seekBy(-15));
  await act(async () => {
    finishSeek();
    await first;
  });
  mockNow += 500;
  listenerOnly({currentTime: 70.5});
  mockNow += 4500;
  await native({playing: false, currentTime: 75});

  expect(records()).toEqual([
    [1, 0, 100, 100],
    [1, 85, 86, 1],
    [1, 70, 75, 5],
  ]);
});
// @ai-end
