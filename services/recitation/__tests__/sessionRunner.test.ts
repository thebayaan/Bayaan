import {AppState} from 'react-native';
import * as mockRecitation from '@/test-utils/recitationMocks';
import {
  captureAppStateChange,
  correctionError,
  engineControl,
  finalSequence,
  flush,
  micControl,
  mockAnalytics,
  mockEngine,
  mockMic,
  mockPlayerPause,
  mockPlayerPlay,
  playerControl,
  recitationAssetsModule,
  recitationEngineModule,
  resetRecitationControls,
  verseMatch,
  wordProgress,
} from '@/test-utils/recitationMocks';
import type {SessionHandlers} from '../sessionRunner';

jest.mock(
  '@/services/recitation/recitationEngine',
  () => mockRecitation.recitationEngineModule,
);
jest.mock(
  '@/services/recitation/micStream',
  () => mockRecitation.micStreamModule,
);
jest.mock(
  '@/services/recitation/recitationAssets',
  () => mockRecitation.recitationAssetsModule,
);
jest.mock(
  '@/services/analytics/AnalyticsService',
  () => mockRecitation.analyticsModule,
);
jest.mock(
  '@/services/player/store/playerStore',
  () => mockRecitation.playerStoreModule,
);
jest.mock(
  '@/store/mushafPlayerStore',
  () => mockRecitation.mushafPlayerStoreModule,
);

type Runner = typeof import('../sessionRunner');
type Host = typeof import('../engineHost');

let runner: Runner;
let host: Host;
let ring: (typeof import('../secondLook/audioRing'))['recentAudio'];
// @ai The adhkar session store the runner under test sees.
let adhkarStore: (typeof import('@/store/adhkarSessionStore'))['useAdhkarSessionStore'];
let appState: {fire: (next: string) => void};

function handlers(): jest.Mocked<SessionHandlers> {
  return {onUpdate: jest.fn(), onEvent: jest.fn(), onFinish: jest.fn()};
}

/** The statuses reported, with repeats in a row collapsed. */
function statuses(h: jest.Mocked<SessionHandlers>): string[] {
  const all = h.onUpdate.mock.calls.map(([update]) => update.status);
  return all.filter((status, i) => status !== all[i - 1]);
}

beforeEach(() => {
  jest.clearAllMocks();
  resetRecitationControls();
  appState = captureAppStateChange();
  jest.isolateModules(() => {
    runner = require('../sessionRunner');
    host = require('../engineHost');
    ring = require('../secondLook/audioRing').recentAudio;
    adhkarStore = require('@/store/adhkarSessionStore').useAdhkarSessionStore; // @ai
  });
});

afterEach(async () => {
  await runner.stopSession('user');
  await host.unloadRecitationModel();
  jest.useRealTimers();
});

describe('sessionRunner', () => {
  it('a session loads the model, opens the mic and reports listening', async () => {
    const h = handlers();
    await expect(
      runner.startSession({purpose: 'follow', hint: {surah: 36, ayah: 1}}, h),
    ).resolves.toBe(true);
    expect(statuses(h)).toEqual(['loading', 'listening']);
    expect(h.onUpdate).toHaveBeenLastCalledWith({
      status: 'listening',
      modelWasLoaded: false,
    });
    expect(mockEngine.reset).toHaveBeenCalledTimes(1);
    expect(mockEngine.setHint).toHaveBeenCalledWith({surah: 36, ayah: 1});
    expect(runner.activeSessionPurpose()).toBe('follow');
  });

  it('starting identify while follow is active stops follow with superseded', async () => {
    const follow = handlers();
    const identify = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, follow);
    await runner.startSession({purpose: 'identify', hint: null}, identify);

    expect(follow.onUpdate).toHaveBeenCalledWith(
      expect.objectContaining({status: 'off', reason: 'superseded'}),
    );
    expect(follow.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'superseded', listened: true}),
    );
    expect(runner.activeSessionPurpose()).toBe('identify');
    expect(identify.onUpdate).toHaveBeenLastCalledWith({
      status: 'listening',
      modelWasLoaded: true,
    });

    engineControl.sendEvent?.(wordProgress(55, 13, 0, 3));
    expect(identify.onEvent).toHaveBeenCalledWith(wordProgress(55, 13, 0, 3));
    expect(follow.onEvent).not.toHaveBeenCalled();
  });

  it('stopSession flushes the engine and hands its messages to onFinish', async () => {
    const final = finalSequence([{surah: 1, ayah: 1, confidence: 0.9}]);
    mockEngine.stop.mockResolvedValueOnce([final]);
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    await runner.stopSession('user');

    expect(mockMic.stop).toHaveBeenCalledTimes(1);
    expect(h.onUpdate).toHaveBeenLastCalledWith(
      expect.objectContaining({status: 'off', reason: 'user', listened: true}),
    );
    expect(h.onFinish).toHaveBeenCalledWith({
      messages: [final],
      reason: 'user',
      listened: true,
    });
    expect(runner.activeSessionPurpose()).toBeNull();
  });

  it('events the flush emits go to onFinish, not onEvent', async () => {
    mockEngine.stop.mockImplementationOnce(async () => {
      engineControl.sendEvent?.(verseMatch(1, 2));
      return [verseMatch(1, 2)];
    });
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    await runner.stopSession('user');
    expect(h.onEvent).not.toHaveBeenCalled();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({messages: [verseMatch(1, 2)]}),
    );
  });

  it('mic audio goes to the engine', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    const pcm = new Float32Array(8);
    micControl.chunk?.(pcm, 16000);
    expect(mockEngine.feed).toHaveBeenCalledWith(pcm);
  });

  it('going to the background stops the session', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'identify', hint: null}, h);
    appState.fire('background');
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background'}),
    );
    expect(runner.activeSessionPurpose()).toBeNull();
  });

  it('no audio for 3 s stops the session with mic_silent', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    await jest.advanceTimersByTimeAsync(4100);
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'mic_silent', listened: true}),
    );
  });

  it('a denied microphone ends in a permission error without opening the mic', async () => {
    micControl.granted = false;
    const h = handlers();
    await expect(
      runner.startSession({purpose: 'identify', hint: null}, h),
    ).resolves.toBe(false);
    expect(h.onUpdate).toHaveBeenLastCalledWith(
      expect.objectContaining({
        status: 'error',
        stage: 'permission',
        kind: 'permission',
        detail: 'denied',
      }),
    );
    const {startMicStream} = jest.requireMock(
      '@/services/recitation/micStream',
    );
    expect(startMicStream).not.toHaveBeenCalled();
    expect(runner.activeSessionPurpose()).toBeNull();
  });

  it('a first run downloads the model, then loads it', async () => {
    recitationAssetsModule.getRecitationAssets.mockResolvedValueOnce(
      null as never,
    );
    recitationAssetsModule.ensureRecitationAssets.mockImplementationOnce(
      async (onProgress: (progress: number) => void) => {
        onProgress(0.5);
        return {modelPath: 'file:///m.onnx', corpusPath: 'file:///c.json'};
      },
    );
    const h = handlers();
    await runner.startSession({purpose: 'identify', hint: null}, h);
    expect(statuses(h)).toEqual([
      'loading',
      'downloading',
      'loading',
      'listening',
    ]);
    expect(h.onUpdate).toHaveBeenCalledWith({
      status: 'downloading',
      progress: 0.5,
    });
    expect(mockAnalytics.trackRecitationModelDownloaded).toHaveBeenCalledWith(
      expect.objectContaining({outcome: 'completed', error_message: null}),
    );
  });

  it('a model that fails to load ends in a model_load error', async () => {
    recitationEngineModule.createRecitationEngine.mockRejectedValueOnce(
      new Error('bad model'),
    );
    const h = handlers();
    await expect(
      runner.startSession({purpose: 'follow', hint: null}, h),
    ).resolves.toBe(false);
    expect(h.onUpdate).toHaveBeenLastCalledWith({
      status: 'error',
      stage: 'model_load',
      message: 'bad model',
      detail: 'bad model',
      kind: 'other',
    });
    expect(runner.activeSessionPurpose()).toBeNull();
  });

  it('stop while the model loads never opens the mic', async () => {
    let release: () => void = () => undefined;
    engineControl.gate = new Promise<void>(resolve => {
      release = resolve;
    });
    const h = handlers();
    const starting = runner.startSession({purpose: 'identify', hint: null}, h);
    await flush();
    await runner.stopSession('user');
    release();
    await expect(starting).resolves.toBe(false);
    const {startMicStream} = jest.requireMock(
      '@/services/recitation/micStream',
    );
    expect(startMicStream).not.toHaveBeenCalled();
    expect(h.onUpdate).toHaveBeenLastCalledWith(
      expect.objectContaining({status: 'off', listened: false}),
    );
  });

  it("pauses Bayaan's own audio before opening the mic", async () => {
    playerControl.playing = true;
    await runner.startSession({purpose: 'identify', hint: null}, handlers());
    // @ai-start
    // Asked at the start and again before the mic opens (the mock keeps
    // reporting 'playing'; a real player is paused by the first).
    expect(mockPlayerPause).toHaveBeenCalled();
    // @ai-end
  });

  // @ai-start
  // The permission prompt and the model load can take a while. Audio left
  // playing through them reached its next clip or surah, and a starting
  // track ends any listening session: the mic never opened.
  it('pauses it before the permission prompt and the model load', async () => {
    playerControl.playing = true;
    const order: string[] = [];
    mockPlayerPause.mockImplementation(() => void order.push('pause'));
    mockRecitation.micStreamModule.requestMicPermission.mockImplementationOnce(
      async () => {
        order.push('permission');
        return true;
      },
    );
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    mockPlayerPause.mockReset();
    expect(order.slice(0, 2)).toEqual(['pause', 'permission']);
  });
  // @ai-end

  // @ai-start
  it.each(['buffering', 'loading'])(
    'pauses a player that is still %s, so it cannot start under the mic',
    async state => {
      playerControl.state = state;
      await runner.startSession({purpose: 'identify', hint: null}, handlers());
      expect(mockPlayerPause).toHaveBeenCalled();
    },
  );

  it('pauses adhkar that is playing before opening the mic', async () => {
    const session = {status: 'playing'} as NonNullable<
      ReturnType<typeof adhkarStore.getState>['session']
    >;
    adhkarStore.setState({session});
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    expect(adhkarStore.getState().session?.status).toBe('paused');
  });

  it('leaves paused adhkar as it is', async () => {
    const session = {status: 'paused', lastActiveAt: 7} as NonNullable<
      ReturnType<typeof adhkarStore.getState>['session']
    >;
    adhkarStore.setState({session});
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    expect(adhkarStore.getState().session).toBe(session);
  });
  // @ai-end

  it('the model stays loaded while a session runs', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    await host.unloadRecitationModel();
    expect(mockEngine.dispose).not.toHaveBeenCalled();
    await runner.stopSession('user');
    await host.unloadRecitationModel();
    expect(mockEngine.dispose).toHaveBeenCalledTimes(1);
  });
});

// Bayaan's audio is paused before the permission prompt and the model load.
// A start that fails there plays it again: the surah or adhkar goes on as it
// did when only a mic about to open paused it.
describe('a start that fails before the mic opens', () => {
  type AdhkarSession = NonNullable<
    ReturnType<typeof adhkarStore.getState>['session']
  >;

  beforeEach(() => {
    playerControl.playing = true;
    // A real player reports 'paused' once it is paused.
    mockPlayerPause.mockImplementation(() => {
      playerControl.playing = false;
    });
  });

  afterEach(() => {
    mockPlayerPause.mockReset();
  });

  it('a denied microphone plays the paused surah again', async () => {
    micControl.granted = false;
    const h = handlers();
    await expect(
      runner.startSession({purpose: 'identify', hint: null}, h),
    ).resolves.toBe(false);
    expect(h.onUpdate).toHaveBeenLastCalledWith(
      expect.objectContaining({status: 'error', stage: 'permission'}),
    );
    expect(mockPlayerPause).toHaveBeenCalledTimes(1);
    expect(mockPlayerPlay).toHaveBeenCalledTimes(1);
  });

  it('a model that fails to load plays the paused surah again', async () => {
    recitationEngineModule.createRecitationEngine.mockRejectedValueOnce(
      new Error('offline'),
    );
    const h = handlers();
    await expect(
      runner.startSession({purpose: 'follow', hint: null}, h),
    ).resolves.toBe(false);
    expect(h.onUpdate).toHaveBeenLastCalledWith(
      expect.objectContaining({status: 'error', stage: 'model_load'}),
    );
    expect(mockPlayerPlay).toHaveBeenCalledTimes(1);
  });

  it('plays the paused adhkar clip again', async () => {
    playerControl.playing = false;
    micControl.granted = false;
    adhkarStore.setState({
      session: {status: 'playing', trackToken: 3} as AdhkarSession,
    });
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    expect(adhkarStore.getState().session).toMatchObject({
      status: 'loading',
      trackToken: 3,
    });
  });

  it('a surah stopped meanwhile is not started again', async () => {
    mockRecitation.micStreamModule.requestMicPermission.mockImplementationOnce(
      async () => {
        playerControl.state = 'stopped';
        return false;
      },
    );
    await runner.startSession({purpose: 'identify', hint: null}, handlers());
    expect(mockPlayerPlay).not.toHaveBeenCalled();
  });

  it('a mic that fails to open leaves it paused', async () => {
    mockRecitation.micStreamModule.startMicStream.mockRejectedValueOnce(
      new Error('mic busy'),
    );
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    expect(h.onUpdate).toHaveBeenLastCalledWith(
      expect.objectContaining({status: 'error', stage: 'mic'}),
    );
    expect(mockPlayerPlay).not.toHaveBeenCalled();
  });

  it('a start that opens the mic leaves it paused', async () => {
    await expect(
      runner.startSession({purpose: 'follow', hint: null}, handlers()),
    ).resolves.toBe(true);
    expect(mockPlayerPause).toHaveBeenCalledTimes(1);
    expect(mockPlayerPlay).not.toHaveBeenCalled();
  });
});

describe('sessionRunner and the audio ring', () => {
  const samples = (value: number, length = 16000) =>
    new Float32Array(length).fill(value);

  it('a follow session keeps what it feeds the engine, on the same clock', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    micControl.chunk?.(samples(0.25), 16000);
    micControl.chunk?.(samples(0.5), 16000);
    expect(mockEngine.feed).toHaveBeenCalledTimes(2);
    expect(ring.slice(0, 2).length).toBe(32000);
    expect(ring.slice(0, 1)[0]).toBe(0.25);
    expect(ring.slice(1, 2)[0]).toBe(0.5);
  });

  it.each(['identify', 'practice'] as const)(
    'a %s session keeps nothing',
    async purpose => {
      await runner.startSession({purpose, hint: null}, handlers());
      micControl.chunk?.(samples(0.25), 16000);
      expect(mockEngine.feed).toHaveBeenCalledTimes(1);
      expect(ring.slice(0, 1).length).toBe(0);
    },
  );

  it('audio held back from the engine is not kept either', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    micControl.chunk?.(samples(0.25), 16000);
    runner.holdSession();
    micControl.chunk?.(samples(0.5), 16000);
    runner.releaseSession();
    micControl.chunk?.(samples(0.75), 16000);
    expect(mockEngine.feed).toHaveBeenCalledTimes(2);
    expect(ring.slice(0, 3).length).toBe(32000);
    expect(ring.slice(1, 2)[0]).toBe(0.75);
  });

  it('each take starts its clock again', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    micControl.chunk?.(samples(0.25), 16000);
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    expect(ring.slice(0, 1).length).toBe(0);
    micControl.chunk?.(samples(0.5), 16000);
    expect(ring.slice(0, 1)[0]).toBe(0.5);
  });

  it('the audio goes when the take ends', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    micControl.chunk?.(samples(0.25), 16000);
    await runner.stopSession('user');
    expect(ring.slice(0, 1).length).toBe(0);
  });
});

describe('sessionRunner holds', () => {
  it('a held session keeps the mic open but does not hear it', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    expect(runner.holdSession()).toBe(true);
    expect(h.onUpdate).toHaveBeenLastCalledWith({status: 'paused'});
    micControl.chunk?.(new Float32Array(8), 16000);
    expect(mockEngine.feed).not.toHaveBeenCalled();
    expect(mockMic.stop).not.toHaveBeenCalled();
  });

  it('releasing the hold hears the mic again', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    runner.holdSession();
    runner.releaseSession();
    expect(h.onUpdate).toHaveBeenLastCalledWith({status: 'resumed'});
    const pcm = new Float32Array(8);
    micControl.chunk?.(pcm, 16000);
    expect(mockEngine.feed).toHaveBeenCalledWith(pcm);
  });

  it('a hold does not end the take, however long it lasts', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    runner.holdSession();
    for (let i = 0; i < 100; i++) {
      micControl.chunk?.(new Float32Array(8), 16000);
      await jest.advanceTimersByTimeAsync(1000);
    }
    expect(h.onFinish).not.toHaveBeenCalled();
  });

  it('with no session there is nothing to hold', () => {
    expect(runner.holdSession()).toBe(false);
  });
});

describe('sessionRunner interruptions', () => {
  it('an interruption pauses the session and the watchdog does not fire while paused', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    micControl.interrupt?.('began');
    expect(h.onUpdate).toHaveBeenLastCalledWith({status: 'paused'});
    await jest.advanceTimersByTimeAsync(10_000);
    expect(h.onFinish).not.toHaveBeenCalled();
    expect(runner.activeSessionPurpose()).toBe('follow');
  });

  it('when the interruption ends the mic resumes and the session listens again', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    micControl.interrupt?.('began');
    micControl.interrupt?.('ended');
    await flush();
    expect(mockMic.resume).toHaveBeenCalledTimes(1);
    expect(h.onUpdate).toHaveBeenLastCalledWith({status: 'resumed'});
    // The watchdog is back: silence after the resume still stops the take.
    await jest.advanceTimersByTimeAsync(4100);
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'mic_silent'}),
    );
  });

  it('no end within 60 s stops the session with interruption', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession({purpose: 'identify', hint: null}, h);
    micControl.interrupt?.('began');
    await jest.advanceTimersByTimeAsync(59_000);
    expect(h.onFinish).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(1100);
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'interruption', listened: true}),
    );
  });

  it('a failed resume stops the session with interruption', async () => {
    mockMic.resume.mockRejectedValueOnce(new Error('input busy'));
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    micControl.interrupt?.('began');
    micControl.interrupt?.('ended');
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'interruption'}),
    );
    expect(runner.activeSessionPurpose()).toBeNull();
  });

  it('an inactive app keeps listening; the background stops it', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    appState.fire('inactive');
    await flush();
    expect(runner.activeSessionPurpose()).toBe('follow');
    appState.fire('background');
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background'}),
    );
  });
});

describe('sessionRunner overlapping starts and stops', () => {
  it('a start right after a stop waits for the flush, and the tail stays with the old session', async () => {
    let finishFlush: (msgs: never[]) => void = () => undefined;
    mockEngine.stop.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          finishFlush = resolve as (msgs: never[]) => void;
        }),
    );
    const first = handlers();
    const second = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, first);
    const stopping = runner.stopSession('user');
    const starting = runner.startSession(
      {purpose: 'follow', hint: null},
      second,
    );
    await flush();
    // The old flush is still running: the new session has not started.
    expect(second.onUpdate).not.toHaveBeenCalled();
    engineControl.sendEvent?.(wordProgress(2, 255, 3, 50));
    finishFlush([]);
    await stopping;
    await expect(starting).resolves.toBe(true);
    expect(first.onFinish).toHaveBeenCalledTimes(1);
    expect(second.onEvent).not.toHaveBeenCalled();
    expect(mockEngine.reset).toHaveBeenCalledTimes(2);
  });

  it('two starts during a superseding stop leave exactly one session and no open mic', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    // A slow flush of the session being superseded opens the race window.
    let finishFlush: (msgs: never[]) => void = () => undefined;
    mockEngine.stop.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          finishFlush = resolve as (msgs: never[]) => void;
        }),
    );
    const b = handlers();
    const c = handlers();
    const startB = runner.startSession({purpose: 'identify', hint: null}, b);
    const startC = runner.startSession({purpose: 'identify', hint: null}, c);
    await flush();
    finishFlush([]);
    const [okB, okC] = await Promise.all([startB, startC]);
    expect([okB, okC].filter(Boolean)).toHaveLength(1);
    const {startMicStream} = jest.requireMock(
      '@/services/recitation/micStream',
    );
    // follow's mic, plus the one session that won; every other mic stopped.
    expect(
      startMicStream.mock.calls.length - mockMic.stop.mock.calls.length,
    ).toBe(1);
    expect(runner.activeSessionPurpose()).toBe('identify');
  });

  it('a session that goes to the background while the model loads never opens the mic', async () => {
    let release: () => void = () => undefined;
    engineControl.gate = new Promise<void>(resolve => {
      release = resolve;
    });
    const h = handlers();
    const starting = runner.startSession({purpose: 'identify', hint: null}, h);
    await flush();
    appState.fire('background');
    await flush();
    release();
    await expect(starting).resolves.toBe(false);
    const {startMicStream} = jest.requireMock(
      '@/services/recitation/micStream',
    );
    expect(startMicStream).not.toHaveBeenCalled();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background', listened: false}),
    );
  });

  it('a start while the model is still downloading shares that download', async () => {
    let finishDownload: () => void = () => undefined;
    recitationAssetsModule.getRecitationAssets.mockResolvedValue(null as never);
    recitationAssetsModule.ensureRecitationAssets.mockImplementation(
      () =>
        new Promise(resolve => {
          finishDownload = () =>
            resolve({
              modelPath: 'file:///m.onnx',
              corpusPath: 'file:///c.json',
            });
        }),
    );
    try {
      const first = runner.startSession(
        {purpose: 'identify', hint: null},
        handlers(),
      );
      await flush();
      await runner.stopSession('user');
      const second = runner.startSession(
        {purpose: 'identify', hint: null},
        handlers(),
      );
      await flush();
      finishDownload();
      await expect(first).resolves.toBe(false);
      await expect(second).resolves.toBe(true);
      expect(
        recitationAssetsModule.ensureRecitationAssets,
      ).toHaveBeenCalledTimes(1);
      expect(
        recitationEngineModule.createRecitationEngine,
      ).toHaveBeenCalledTimes(1);
    } finally {
      recitationAssetsModule.getRecitationAssets.mockReset();
      recitationAssetsModule.getRecitationAssets.mockResolvedValue({
        modelPath: 'file:///model.onnx',
        corpusPath: 'file:///corpus.json',
      } as never);
      recitationAssetsModule.ensureRecitationAssets.mockReset();
    }
  });

  it('a model that finishes loading after its session was stopped is unloaded later', async () => {
    jest.useFakeTimers();
    let release: () => void = () => undefined;
    engineControl.gate = new Promise<void>(resolve => {
      release = resolve;
    });
    const starting = runner.startSession(
      {purpose: 'identify', hint: null},
      handlers(),
    );
    await flush();
    await runner.stopSession('user');
    release();
    await expect(starting).resolves.toBe(false);
    await jest.advanceTimersByTimeAsync(5 * 60 * 1000 + 100);
    expect(mockEngine.dispose).toHaveBeenCalledTimes(1);
  });
});

describe('sessionRunner correction sessions', () => {
  it('a correction session applies mode, expected passage and structural rules at start', async () => {
    await runner.startSession(
      {
        purpose: 'practice',
        hint: null,
        mode: 'correction',
        expected: {surah: 2, ayah: 1, ayahEnd: 5},
        structural: true,
      },
      handlers(),
    );
    expect(mockEngine.setMode).toHaveBeenLastCalledWith('correction');
    expect(mockEngine.setExpected).toHaveBeenLastCalledWith({
      surah: 2,
      ayah: 1,
      ayahEnd: 5,
    });
    expect(mockEngine.setStructural).toHaveBeenLastCalledWith(true);
  });

  it('a tracking session clears what a previous correction session set', async () => {
    await runner.startSession({purpose: 'follow', hint: null}, handlers());
    expect(mockEngine.setMode).toHaveBeenLastCalledWith('tracking');
    expect(mockEngine.setExpected).toHaveBeenLastCalledWith(null);
    expect(mockEngine.setStructural).toHaveBeenLastCalledWith(false);
  });

  it('a live flag reaches the handlers, and its deferral is left to the engine', async () => {
    const h = handlers();
    await runner.startSession(
      {purpose: 'follow', hint: null, mode: 'correction', structural: true},
      h,
    );
    const flag = correctionError(18, 22, 4, 'possible_omission');
    engineControl.sendEvent?.(flag);
    expect(h.onEvent).toHaveBeenCalledWith(flag);
    // The engine defers it with the chunk that raised it; a second
    // deferral queued here would only run after later chunks.
    expect(mockEngine.correct).not.toHaveBeenCalled();
  });

  it('configureSession switches the active session to correction', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    runner.configureSession({
      mode: 'correction',
      expected: {surah: 18, ayah: 5, ayahEnd: 12},
      structural: true,
    });
    expect(mockEngine.setMode).toHaveBeenLastCalledWith('correction');
    expect(mockEngine.setExpected).toHaveBeenLastCalledWith({
      surah: 18,
      ayah: 5,
      ayahEnd: 12,
    });
    expect(mockEngine.setStructural).toHaveBeenLastCalledWith(true);
    const flag = correctionError(18, 6, 2, 'possible_omission');
    engineControl.sendEvent?.(flag);
    expect(h.onEvent).toHaveBeenCalledWith(flag);
    expect(mockEngine.correct).not.toHaveBeenCalled();
  });
});

describe('beforeStop', () => {
  it('a stop runs it first: no more audio reaches the engine, but its events still do', async () => {
    const h = handlers();
    const order: string[] = [];
    h.beforeStop = jest.fn(async () => {
      order.push('before');
      micControl.chunk?.(new Float32Array(160), 16000);
      engineControl.sendEvent?.(wordProgress(1, 2, 0, 4));
    });
    h.onUpdate.mockImplementation(update => {
      if (update.status === 'off') order.push('off');
    });
    await runner.startSession({purpose: 'follow', hint: null}, h);
    mockEngine.feed.mockClear();
    await runner.stopSession('user');
    expect(order).toEqual(['before', 'off']);
    expect(h.beforeStop).toHaveBeenCalledWith('user');
    expect(mockEngine.feed).not.toHaveBeenCalled();
    expect(h.onEvent).toHaveBeenCalledWith(wordProgress(1, 2, 0, 4));
  });

  it('a stop waits for it at most BEFORE_STOP_MS', async () => {
    jest.useFakeTimers();
    const h = handlers();
    h.beforeStop = jest.fn(() => new Promise<void>(() => undefined));
    await runner.startSession({purpose: 'follow', hint: null}, h);
    let stopped = false;
    void runner.stopSession('user').then(() => (stopped = true));
    await jest.advanceTimersByTimeAsync(runner.BEFORE_STOP_MS - 100);
    expect(stopped).toBe(false);
    await jest.advanceTimersByTimeAsync(200);
    expect(stopped).toBe(true);
    expect(h.onFinish).toHaveBeenCalledTimes(1);
  });

  it('a second stop while it runs waits for the first and stops once', async () => {
    const h = handlers();
    let release: () => void = () => undefined;
    h.beforeStop = jest.fn(() => new Promise<void>(r => (release = r)));
    await runner.startSession({purpose: 'follow', hint: null}, h);
    const first = runner.stopSession('user');
    const second = runner.stopSession('mic_silent');
    release();
    await Promise.all([first, second]);
    expect(h.beforeStop).toHaveBeenCalledTimes(1);
    expect(h.onFinish).toHaveBeenCalledTimes(1);
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'user'}),
    );
  });
});

describe('sessionRunner with the phone locked', () => {
  const follow = {purpose: 'follow' as const, hint: null, background: true};

  /** Chunks every 480 ms, so the mic watchdog stays quiet. */
  async function listenFor(ms: number): Promise<void> {
    for (let t = 0; t < ms; t += 480) {
      micControl.chunk?.(new Float32Array(8), 16000);
      await jest.advanceTimersByTimeAsync(480);
    }
  }

  it('a session that may keeps listening in the background', async () => {
    const h = handlers();
    await runner.startSession(follow, h);
    appState.fire('background');
    await flush();
    expect(runner.activeSessionPurpose()).toBe('follow');
    expect(mockMic.stop).not.toHaveBeenCalled();
    engineControl.sendEvent?.(wordProgress(36, 1, 0, 2));
    expect(h.onEvent).toHaveBeenCalledWith(wordProgress(36, 1, 0, 2));
  });

  it('a session that may not still stops', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'follow', hint: null}, h);
    appState.fire('background');
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background'}),
    );
  });

  it('a start still loading stops in the background even if it may listen there', async () => {
    let release: () => void = () => undefined;
    engineControl.gate = new Promise<void>(resolve => {
      release = resolve;
    });
    const h = handlers();
    const starting = runner.startSession(follow, h);
    await flush();
    appState.fire('background');
    await flush();
    release();
    await expect(starting).resolves.toBe(false);
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background', listened: false}),
    );
  });

  it('no followed word for a while in the background stops it', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession(follow, h);
    appState.fire('background');
    await listenFor(runner.BACKGROUND_IDLE_MS - 1000);
    expect(h.onFinish).not.toHaveBeenCalled();
    await listenFor(2000);
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background', listened: true}),
    );
  });

  // @ai-start
  it('a start made in the background (the Which Ayah? control) stops after the idle wait', async () => {
    jest.useFakeTimers();
    const state = AppState as {currentState: string};
    const before = state.currentState;
    state.currentState = 'background';
    try {
      const h = handlers();
      await runner.startSession(
        {purpose: 'identify', hint: null, background: true},
        h,
      );
      expect(runner.activeSessionPurpose()).toBe('identify');
      await listenFor(runner.BACKGROUND_IDLE_MS + 2000);
      await flush();
      expect(h.onFinish).toHaveBeenCalledWith(
        expect.objectContaining({reason: 'background', listened: true}),
      );
    } finally {
      state.currentState = before;
    }
  });
  // @ai-end

  it('each followed word in the background starts the wait again', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession(follow, h);
    appState.fire('background');
    for (let i = 0; i < 4; i++) {
      await listenFor(runner.BACKGROUND_IDLE_MS - 5000);
      engineControl.sendEvent?.(wordProgress(36, 1, i % 2, 2));
    }
    expect(h.onFinish).not.toHaveBeenCalled();
  });

  it('coming back to the app ends the wait', async () => {
    jest.useFakeTimers();
    const h = handlers();
    await runner.startSession(follow, h);
    appState.fire('background');
    await listenFor(10_000);
    appState.fire('active');
    await listenFor(runner.BACKGROUND_IDLE_MS + 5000);
    expect(h.onFinish).not.toHaveBeenCalled();
    expect(runner.activeSessionPurpose()).toBe('follow');
  });

  it('identify still stops in the background', async () => {
    const h = handlers();
    await runner.startSession({purpose: 'identify', hint: null}, h);
    appState.fire('background');
    await flush();
    expect(h.onFinish).toHaveBeenCalledWith(
      expect.objectContaining({reason: 'background'}),
    );
  });
});
