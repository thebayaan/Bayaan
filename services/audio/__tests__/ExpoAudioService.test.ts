/**
 * Characterization tests for ExpoAudioService — Group A from
 * bayaan-platform/planning/Characterization-Test-Plan.md.
 *
 * These tests lock in current state-machine behavior before any
 * AudioCoordinator / ExpoAudioProvider / LockScreenService refactor begins
 * (RFC-006 onward). They use a per-test `FakeAudioPlayer` that mirrors the
 * slice of expo-audio's AudioPlayer surface that ExpoAudioService.ts actually
 * touches. Once Group B reuses the same fake, it gets promoted into
 * @bayaan/test-utils.
 *
 * See docs/rfcs/005-audio-characterization-tests.md.
 */

// Mock setAudioModeAsync — the only native call ExpoAudioService.initialize()
// makes. The rest of the service flows through the injected FakeAudioPlayer.
jest.mock('expo-audio', () => ({
  setAudioModeAsync: jest.fn(() => Promise.resolve()),
}));

import {setAudioModeAsync} from 'expo-audio';
import {ExpoAudioService} from '../ExpoAudioService';
import type {ExpoAudioServiceState} from '../ExpoAudioService';

/**
 * Test double for expo-audio's AudioPlayer. Exposes the slice of the surface
 * ExpoAudioService.ts uses (replace, play, pause, seekTo, setPlaybackRate,
 * volume, muted, currentTime, duration, playing, isLoaded, isBuffering,
 * playbackRate). Adds `simulate*` drivers for deterministic state changes.
 */
// Minimal subset of expo-audio's playbackStatusUpdate payload that
// waitForLoaded() reads (it only keys on `isLoaded`).
type FakeStatus = {
  isLoaded: boolean;
  duration: number;
  currentTime: number;
  playing: boolean;
};

class FakeAudioPlayer {
  // expo-audio AudioPlayer surface (only what ExpoAudioService consumes)
  isLoaded = false;
  playing = false;
  isBuffering = false;
  currentTime = 0;
  duration = 0;
  playbackRate = 1;
  volume = 1;
  muted = false;

  replace = jest.fn(async (_source: {uri: string}) => {
    // Mimic expo-audio: replace() resets isLoaded then loads the new source.
    // Tests drive the loaded state via simulateLoaded().
    this.isLoaded = false;
    this.currentTime = 0;
    this.duration = 0;
  });

  play = jest.fn(async () => {
    this.playing = true;
  });

  pause = jest.fn(async () => {
    this.playing = false;
  });

  seekTo = jest.fn(async (positionSec: number) => {
    this.currentTime = positionSec;
  });

  setPlaybackRate = jest.fn(
    (rate: number, _quality: 'low' | 'medium' | 'high') => {
      this.playbackRate = rate;
    },
  );

  // --- event surface: expo-audio AudioPlayer.addListener ------------------
  // The event-driven waitForLoaded() (Redmi play-freeze fix, kept after the
  // H1 revert in #227) subscribes to 'playbackStatusUpdate' instead of
  // busy-polling isLoaded; the fake mirrors that contract.
  private statusListeners = new Set<(status: FakeStatus) => void>();

  addListener(
    event: string,
    cb: (status: FakeStatus) => void,
  ): {remove: () => void} {
    if (event === 'playbackStatusUpdate') {
      this.statusListeners.add(cb);
    }
    return {remove: () => void this.statusListeners.delete(cb)};
  }

  /** How many status listeners are currently attached (leak assertions). */
  get listenerCount(): number {
    return this.statusListeners.size;
  }

  private emitStatus(isLoaded: boolean) {
    const status: FakeStatus = {
      isLoaded,
      duration: this.duration,
      currentTime: this.currentTime,
      playing: this.playing,
    };
    for (const cb of [...this.statusListeners]) cb(status);
  }

  /**
   * Test driver: emit ONE status with the given isLoaded, without touching
   * this.isLoaded. Models a stale periodic status describing the OUTGOING
   * source, which is what the grace window used to accept.
   */
  emitRawStatus(isLoaded: boolean) {
    this.emitStatus(isLoaded);
  }

  // Test driver: mark the player as loaded with a duration. Mirrors expo-audio
  // emitting the new source's false→true `playbackStatusUpdate` edge, which is
  // what waitForLoaded()'s seenUnloaded gate keys on.
  simulateLoaded(durationSec: number) {
    this.isLoaded = true;
    this.duration = durationSec;
    this.emitStatus(false);
    this.emitStatus(true);
  }
}

/**
 * Helper: instantiate the singleton, set a fake player, and return both.
 * `reset()` clears state between tests; the singleton itself can't be
 * re-newed cheaply, so reset+re-setup is the supported pattern (the service
 * exposes `reset()` for exactly this use case — see ExpoAudioService.ts:454).
 */
function makeService(): {service: ExpoAudioService; player: FakeAudioPlayer} {
  const service = ExpoAudioService.getInstance();
  service.reset();
  const player = new FakeAudioPlayer();
  service.setPlayer(
    player as unknown as Parameters<typeof service.setPlayer>[0],
  );
  return {service, player};
}

describe('ExpoAudioService — Group A characterization', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  // ---------------------------------------------------------------- A1 ---
  it('A1: initialize() is idempotent — second call no-ops', async () => {
    const {service} = makeService();

    await service.initialize();
    expect(service.getIsInitialized()).toBe(true);
    expect(setAudioModeAsync).toHaveBeenCalledTimes(1);

    await service.initialize();
    expect(service.getIsInitialized()).toBe(true);
    expect(setAudioModeAsync).toHaveBeenCalledTimes(1);
  });

  // ---------------------------------------------------------------- A2 ---
  it('A2: setPlayer() stores the player; calling twice replaces it', () => {
    const service = ExpoAudioService.getInstance();
    service.reset();

    const first = new FakeAudioPlayer();
    service.setPlayer(
      first as unknown as Parameters<typeof service.setPlayer>[0],
    );
    expect(service.getPlayer()).toBe(first);
    expect(service.hasPlayer()).toBe(true);

    const second = new FakeAudioPlayer();
    service.setPlayer(
      second as unknown as Parameters<typeof service.setPlayer>[0],
    );
    expect(service.getPlayer()).toBe(second);
    expect(service.getPlayer()).not.toBe(first);
  });

  // ---------------------------------------------------------------- A3 ---
  it('A3: loadTrack(url) happy path — state idle → loading → ready', async () => {
    const {service, player} = makeService();
    const states: ExpoAudioServiceState['playbackState'][] = [];
    service.addStateListener(s => states.push(s.playbackState));

    expect(service.getPlaybackState()).toBe('idle');

    // Simulate the player completing the load shortly after replace() is called.
    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      // Schedule the loaded transition so waitForLoaded() observes the
      // false→true edge. Microtask is enough since the poll uses setTimeout.
      setTimeout(() => player.simulateLoaded(60), 0);
    });

    await service.loadTrack('https://example.test/track.mp3');

    expect(service.getPlaybackState()).toBe('ready');
    expect(service.getCurrentUrl()).toBe('https://example.test/track.mp3');
    expect(player.replace).toHaveBeenCalledWith({
      uri: 'https://example.test/track.mp3',
    });
    // Listeners observed loading then ready (idle is the pre-listener baseline).
    expect(states).toContain('loading');
    expect(states[states.length - 1]).toBe('ready');
  });

  // ---------------------------------------------------------------- A4 ---
  it('A4: loadTrack(url) error — state error, lastError set, listeners notified', async () => {
    const {service, player} = makeService();
    const states: ExpoAudioServiceState['playbackState'][] = [];
    service.addStateListener(s => states.push(s.playbackState));

    const networkErr = new Error('network down');
    player.replace.mockRejectedValueOnce(networkErr);

    await expect(
      service.loadTrack('https://example.test/track.mp3'),
    ).rejects.toThrow('network down');

    expect(service.getPlaybackState()).toBe('error');
    expect(service.getLastError()).toBe(networkErr);
    expect(states[states.length - 1]).toBe('error');
  });

  // ---------------------------------------------------------------- A5 ---
  it('A5: play() from ready → playing; pause() from playing → paused', async () => {
    const {service, player} = makeService();

    // Manually drive into 'ready' state without going through loadTrack
    // (covered by A3) — direct test of play/pause transitions.
    player.simulateLoaded(60);
    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(60), 0);
    });
    await service.loadTrack('https://example.test/x.mp3');
    expect(service.getPlaybackState()).toBe('ready');

    await service.play();
    expect(service.getPlaybackState()).toBe('playing');
    expect(player.play).toHaveBeenCalledTimes(1);

    await service.pause();
    expect(service.getPlaybackState()).toBe('paused');
    expect(player.pause).toHaveBeenCalledTimes(1);
  });

  // ---------------------------------------------------------------- A6 ---
  it('A6: seekTo(seconds) calls player.seekTo and does NOT change playback state', async () => {
    const {service, player} = makeService();

    // Get into 'playing'.
    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(60), 0);
    });
    await service.loadTrack('https://example.test/x.mp3');
    await service.play();
    expect(service.getPlaybackState()).toBe('playing');

    await service.seekTo(15);

    expect(player.seekTo).toHaveBeenCalledWith(15);
    expect(service.getPlaybackState()).toBe('playing'); // unchanged
  });

  // ---------------------------------------------------------------- A7 ---
  it('A7: setRate clamps to [0.5, 2.0] and calls player.setPlaybackRate(rate, "high")', () => {
    const {service, player} = makeService();

    service.setRate(1.25);
    expect(player.setPlaybackRate).toHaveBeenLastCalledWith(1.25, 'high');

    // Below clamp range — should clamp up to 0.5.
    service.setRate(0.1);
    expect(player.setPlaybackRate).toHaveBeenLastCalledWith(0.5, 'high');

    // Above clamp range — should clamp down to 2.0.
    service.setRate(5.0);
    expect(player.setPlaybackRate).toHaveBeenLastCalledWith(2.0, 'high');
  });

  // ---------------------------------------------------------------- A8 ---
  it('A8: state listeners receive correct state objects on each transition', async () => {
    const {service, player} = makeService();
    const observed: ExpoAudioServiceState[] = [];
    service.addStateListener(s => observed.push({...s}));

    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(60), 0);
    });
    await service.loadTrack('https://example.test/x.mp3');
    await service.play();

    // At minimum: loading, ready, playing — plus any intermediate notifications.
    const states = observed.map(s => s.playbackState);
    expect(states).toEqual(
      expect.arrayContaining(['loading', 'ready', 'playing']),
    );

    // Every notification carries the full state shape.
    for (const s of observed) {
      expect(s).toHaveProperty('isInitialized');
      expect(s).toHaveProperty('playbackState');
      expect(s).toHaveProperty('error');
    }
  });

  // ---------------------------------------------------------------- A9 ---
  it('A9: listener unsubscribe stops further notifications', async () => {
    const {service, player} = makeService();
    const listener = jest.fn();
    const unsubscribe = service.addStateListener(listener);

    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(60), 0);
    });
    await service.loadTrack('https://example.test/x.mp3');
    expect(listener).toHaveBeenCalled();
    const callCountBeforeUnsubscribe = listener.mock.calls.length;

    unsubscribe();

    await service.play();
    await service.pause();

    expect(listener).toHaveBeenCalledTimes(callCountBeforeUnsubscribe);
  });
});

/**
 * Group H — load-window behaviour (the "false ready" fix).
 *
 * WHY THIS EXISTS. Two users reported "the recitations won't play": pause
 * glyph shown, duration visible, position frozen at 0:00. 19 more were found
 * in telemetry pressing pause/skip/seek while position was still exactly 0.
 * Reproduced on-device: the player sits in BUFFERING with `error=null` while
 * buffered position creeps a few hundred ms at a time.
 *
 * `waitForLoaded()` resolves rather than rejects when its window expires, and
 * `loadTrack()` USED TO respond by reporting `state='ready'` and clearing
 * `lastError` — telling the whole app a track was playable when nothing had
 * loaded. These tests pin the corrected contract: a load that has not
 * confirmed is reported as still `loading`, never as `ready`, and never as an
 * error either (it is usually still downloading and will succeed).
 */
describe('ExpoAudioService — Group H: load-window behaviour', () => {
  beforeEach(() => {
    jest.clearAllMocks();
    jest.useFakeTimers();
  });

  afterEach(() => {
    // Clear BEFORE switching back to real timers. A test that starts a load
    // without awaiting it leaves the 5s load-window timer pending; handing
    // that to the real clock lets it fire after the test has finished, which
    // logs "Cannot log after tests are done" and leaves jest with an open
    // handle (a non-zero exit even though every test passed).
    jest.clearAllTimers();
    jest.useRealTimers();
  });

  it('H1: an unconfirmed load reports LOADING, not ready, and is not an error', async () => {
    const {service, player} = makeService();

    // The player never emits isLoaded:true — what a 195 MB surah looks like
    // on a weak link at t=5s.
    const loading = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(5000);
    await expect(loading).resolves.toBeUndefined();

    expect(player.isLoaded).toBe(false);
    expect(service.getIsLoaded()).toBe(false);

    // The fix: honest state. Still loading, flagged, and NOT an error —
    // the download is very likely still in flight.
    expect(service.getPlaybackState()).toBe('loading');
    expect(service.getLoadTimedOut()).toBe(true);
    expect(service.getLastError()).toBeNull();
    expect(service.getCurrentUrl()).toBe('https://example.test/002.mp3');
  });

  it('H2: a load that confirms in time still reports READY and clears the flag', async () => {
    const {service, player} = makeService();

    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(8524), 0);
    });

    const loading = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(10);
    await loading;

    expect(service.getPlaybackState()).toBe('ready');
    expect(service.getLoadTimedOut()).toBe(false);
    expect(service.getLastError()).toBeNull();
    expect(service.getDuration()).toBe(8524);
  });

  it('H3: a confirmed load AFTER a timed-out one clears the stale flag', async () => {
    const {service, player} = makeService();

    const slow = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(5000);
    await slow;
    expect(service.getLoadTimedOut()).toBe(true);

    // User backs out and picks a short surah that loads promptly.
    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(56), 0);
    });
    const fast = service.loadTrack('https://example.test/001.mp3');
    await jest.advanceTimersByTimeAsync(10);
    await fast;

    expect(service.getLoadTimedOut()).toBe(false);
    expect(service.getPlaybackState()).toBe('ready');
  });

  it('H4: a real load failure is still an error — the fix must not mask it', async () => {
    const {service, player} = makeService();
    const boom = new Error('network down');
    player.replace.mockRejectedValueOnce(boom);

    await expect(
      service.loadTrack('https://example.test/002.mp3'),
    ).rejects.toThrow('network down');

    expect(service.getPlaybackState()).toBe('error');
    expect(service.getLastError()).toBe(boom);
  });

  it('H5: a timed-out load does NOT clear a previously recorded error', async () => {
    const {service, player} = makeService();

    player.replace.mockRejectedValueOnce(new Error('first failure'));
    await expect(
      service.loadTrack('https://example.test/a.mp3'),
    ).rejects.toThrow();
    expect(service.getLastError()).not.toBeNull();

    // A subsequent slow load must not paper over the earlier failure by
    // clearing lastError on the strength of a load that never confirmed.
    const slow = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(5000);
    await slow;

    expect(service.getLastError()?.message).toBe('first failure');
    expect(service.getPlaybackState()).toBe('loading');
  });

  it('H6: cleanup() clears the timed-out flag', async () => {
    const {service} = makeService();
    const slow = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(5000);
    await slow;
    expect(service.getLoadTimedOut()).toBe(true);

    service.cleanup();
    expect(service.getLoadTimedOut()).toBe(false);
    expect(service.getPlaybackState()).toBe('idle');
  });

  it('H9: a stale isLoaded:true arriving BEFORE the swap must not resolve the wait', async () => {
    // R3, measured on a Pixel 3: 4 of 10 transitions resolved through the
    // grace branch at 807-1736 ms, accepting the PREVIOUS track's
    // isLoaded:true. Fewer than 500 bytes of the new source had arrived. The
    // service then reported `ready` with loadTimedOut false — silent, and
    // undetectable. The grace window is now anchored on the swap, so a status
    // that predates replace() resolving can never satisfy it.
    const {service, player} = makeService();

    player.replace.mockImplementationOnce(async () => {
      // The outgoing source is still loaded, and expo-audio's periodic timer
      // fires while replace() is still in flight.
      player.emitRawStatus(true);
      await jest.advanceTimersByTimeAsync(1500); // well past acceptStaleAfterMs
      player.emitRawStatus(true);
    });

    const loading = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(2000);

    // The stale statuses must NOT have resolved it as loaded.
    expect(service.getPlaybackState()).not.toBe('ready');

    // Let the window expire so the promise settles for the assertion.
    await jest.advanceTimersByTimeAsync(5000);
    await loading;
    expect(service.getLoadTimedOut()).toBe(true);
    expect(service.getPlaybackState()).toBe('loading');
  });

  it("H10: a failing load must not cancel a CONCURRENT load's wait window", async () => {
    // playerStore.loadTrackAtIndex() serialises nothing, so tapping a second
    // track while the first still awaits replace() runs two loadTrack() calls
    // at once. When the teardown handle lived on the SERVICE instance, the
    // later call overwrote it, and the earlier call's failure path then
    // cancelled the LATER call's window — marking a healthy load as timed out
    // and stranding it in `loading`, which is the very "won't play" state this
    // work exists to fix.
    const {service, player} = makeService();

    // Load A fails, but only after B has started and armed its own window.
    player.replace.mockImplementationOnce(async () => {
      await jest.advanceTimersByTimeAsync(200);
      throw new Error('network down');
    });
    // Attach the handler at creation: A is expected to reject, and an
    // unhandled rejection would fail the suite before allSettled sees it.
    const loadA = service
      .loadTrack('https://example.test/A.mp3')
      .catch(() => undefined);

    // Load B is healthy: it swaps, then confirms loaded shortly after.
    player.replace.mockImplementationOnce(async () => {
      player.isLoaded = false;
      setTimeout(() => player.simulateLoaded(120), 400);
    });
    const loadB = service.loadTrack('https://example.test/B.mp3');

    await jest.advanceTimersByTimeAsync(1000);
    await Promise.allSettled([loadA, loadB]);

    // B confirmed loaded on its own terms. A's failure must not take it down.
    expect(service.getLoadTimedOut()).toBe(false);
    expect(service.getPlaybackState()).toBe('ready');
  });

  it('H8: a failed replace() tears down the readiness window it armed', async () => {
    // The wait is armed BEFORE replace() so the load->ready edge cannot be
    // missed. That ordering means a replace() rejection used to leave the 5s
    // timer AND the playbackStatusUpdate listener alive: one leaked listener
    // per failed load, plus a misleading "Timeout waiting for track to load"
    // logged 5s after what was really a network error.
    const {service, player} = makeService();
    expect(player.listenerCount).toBe(0);

    player.replace.mockRejectedValueOnce(new Error('network down'));
    await expect(
      service.loadTrack('https://example.test/x.mp3'),
    ).rejects.toThrow('network down');

    // The window's listener must be gone, not left subscribed.
    expect(player.listenerCount).toBe(0);

    // And nothing is still pending: advancing well past the window must not
    // fire the timeout warning for a load that already failed.
    const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
    await jest.advanceTimersByTimeAsync(6000);
    expect(warn).not.toHaveBeenCalledWith(
      expect.stringContaining('Timeout waiting for track to load'),
    );
    warn.mockRestore();
  });

  it('H7: clearLoadTimedOut() resets the marker once audio is playing', async () => {
    // The provider calls this on every status update with playing===true.
    // Without it the marker survives until the NEXT loadTrack(), which would
    // pin the "still loading" notice over healthy playback if the JS progress
    // store ever desyncs from the native player after a wedge.
    const {service} = makeService();
    const slow = service.loadTrack('https://example.test/002.mp3');
    await jest.advanceTimersByTimeAsync(5000);
    await slow;
    expect(service.getLoadTimedOut()).toBe(true);

    service.clearLoadTimedOut();
    expect(service.getLoadTimedOut()).toBe(false);

    // Idempotent: the provider calls it on EVERY status update.
    service.clearLoadTimedOut();
    expect(service.getLoadTimedOut()).toBe(false);
  });
});
