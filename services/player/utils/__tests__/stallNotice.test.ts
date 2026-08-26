import {
  advanceStallTracker,
  DEFAULT_STALL_THRESHOLDS as T,
  INITIAL_STALL_TRACKER,
  type StallInput,
  type StallTracker,
} from '../stallNotice';

/** Drive a sequence of ticks and return the notice after each. */
function run(
  // Use the real StallInput type rather than a local structural copy, so a
  // new field on the reducer's input cannot silently bypass typechecking here.
  ticks: StallInput[],
  start: StallTracker = INITIAL_STALL_TRACKER,
) {
  let t = start;
  return ticks.map(tick => {
    t = advanceStallTracker(t, tick);
    return t.notice;
  });
}

describe('advanceStallTracker', () => {
  it('reports nothing while idle, paused, ready or errored', () => {
    // NB: 'playing' is deliberately NOT here — see the frozen-playing tests
    // below. A motionless position is only *correct* in these states.
    for (const state of ['idle', 'paused', 'ready', 'error']) {
      expect(
        advanceStallTracker(INITIAL_STALL_TRACKER, {
          nowMs: 999_999,
          state,
          positionSec: 0,
        }).notice,
      ).toBeNull();
    }
  });

  it('opens the window on the first waiting tick without reporting', () => {
    const t = advanceStallTracker(INITIAL_STALL_TRACKER, {
      nowMs: 1000,
      state: 'buffering',
      positionSec: 0,
    });
    expect(t.waitingSince).toBe(1000);
    expect(t.notice).toBeNull();
  });

  it('stays quiet below the slow threshold', () => {
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs - 1, state: 'buffering', positionSec: 0},
    ]);
    expect(notices).toEqual([null, null]);
  });

  it('reports slow at the threshold, then stalled at the higher one', () => {
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs - 1, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs * 100, state: 'buffering', positionSec: 0},
    ]);
    expect(notices).toEqual([null, 'slow', 'slow', 'stalled', 'stalled']);
  });

  it("treats 'loading' the same as 'buffering'", () => {
    const notices = run([
      {nowMs: 0, state: 'loading', positionSec: 0},
      {nowMs: T.slowMs, state: 'loading', positionSec: 0},
    ]);
    expect(notices).toEqual([null, 'slow']);
  });

  it('clears once playback is SUSTAINED, not on one advancing tick', () => {
    // Measured on an iOS simulator: the failing player advanced for one or two
    // ticks and then waited six, over and over. So a single advancing tick is
    // the stutter's own signature and cannot be the clear condition. Three
    // consecutive healthy ticks clears it, which is a few seconds at 1 Hz.
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs + 1000, state: 'playing', positionSec: 1},
      {nowMs: T.stalledMs + 2000, state: 'playing', positionSec: 2},
      {nowMs: T.stalledMs + 3000, state: 'playing', positionSec: 3},
    ]);
    expect(notices).toEqual([null, 'stalled', 'stalled', 'stalled', null]);
  });

  it('holds the notice until progress is SUSTAINED, not on one jump', () => {
    // A burst of audio followed by another wait is the measured stutter, not
    // recovery. Ticks 3 and 4 are one healthy tick and then a stalled one, so
    // the run never reaches three and the notice correctly persists.
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs + 100, state: 'buffering', positionSec: 5},
      {nowMs: T.slowMs + 200, state: 'buffering', positionSec: 5},
    ]);
    expect(notices).toEqual([null, 'slow', 'slow', 'slow']);
  });

  it('ignores sub-epsilon position jitter — that is not progress', () => {
    const jitter = T.progressEpsilonSec / 10;
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: jitter},
      {nowMs: T.stalledMs, state: 'buffering', positionSec: jitter * 2},
    ]);
    expect(notices).toEqual([null, 'slow', 'stalled']);
  });

  it('treats a backwards jump (a seek) as activity and resets', () => {
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 60},
      {nowMs: T.stalledMs, state: 'buffering', positionSec: 60},
      {nowMs: T.stalledMs + 10, state: 'buffering', positionSec: 5},
    ]);
    // The seek restarts the window, so the third tick reports nothing.
    expect(notices).toEqual([null, 'stalled', null]);
  });

  it('restarts the clock when the state flaps out of waiting and back', () => {
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs + 1, state: 'paused', positionSec: 0},
      {nowMs: T.slowMs + 2, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs + 3, state: 'buffering', positionSec: 0},
    ]);
    // The final tick is only 1ms into a fresh window, so it must be quiet.
    expect(notices).toEqual([null, 'slow', null, null, null]);
  });

  // --- The reported bug, exactly as reproduced on a Pixel 3 -------------
  // media_session showed state=PLAYING, position pinned at 0, pause glyph on
  // screen, and nothing on screen said anything was wrong.

  it('reports a stall when the player claims to be playing but never advances', () => {
    const notices = run([
      {nowMs: 0, state: 'playing', positionSec: 0},
      {nowMs: T.slowMs, state: 'playing', positionSec: 0},
      {nowMs: T.stalledMs, state: 'playing', positionSec: 0},
    ]);
    expect(notices).toEqual([null, 'slow', 'stalled']);
  });

  it('stays silent while playback is genuinely advancing', () => {
    // The false-positive guard for the change above: normal playback moves
    // position every tick, so the window resets and the user is never nagged.
    const notices = run(
      Array.from({length: 40}, (_, i) => ({
        nowMs: i * 1000,
        state: 'playing',
        positionSec: i,
      })),
    );
    expect(notices.every(n => n === null)).toBe(true);
  });

  it('escalates across a buffering -> frozen-playing transition', () => {
    // The player flipping to 'playing' must not reset the clock when nothing
    // actually moved; that flip is what hid the bug from the first version.
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs, state: 'playing', positionSec: 0},
    ]);
    expect(notices).toEqual([null, 'slow', 'stalled']);
  });

  // --- loadTimedOut: the signal that survives an un-updating store --------
  // Measured on a Pixel 3 against a throttled CDN: 77s of store state 'ready'
  // + trackLoading false, while the media session sat in BUFFERING with a
  // frozen position. State alone cannot see this; loadTimedOut can.

  it("reports a stall when the load timed out and the store still says 'ready'", () => {
    const notices = run([
      {nowMs: 0, state: 'ready', positionSec: 0, loadTimedOut: true},
      {nowMs: T.slowMs, state: 'ready', positionSec: 0, loadTimedOut: true},
      {nowMs: T.stalledMs, state: 'ready', positionSec: 0, loadTimedOut: true},
    ]);
    expect(notices).toEqual([null, 'slow', 'stalled']);
  });

  it("stays silent in 'ready' when the load did NOT time out", () => {
    // A cued-but-not-started track is a normal resting state, not a stall.
    const notices = run([
      {nowMs: 0, state: 'ready', positionSec: 0},
      {nowMs: T.stalledMs, state: 'ready', positionSec: 0},
    ]);
    expect(notices).toEqual([null, null]);
  });

  it('never nags when the user deliberately paused, even after a timeout', () => {
    for (const state of ['paused', 'stopped', 'ended', 'error']) {
      const notices = run([
        {nowMs: 0, state, positionSec: 12, loadTimedOut: true},
        {nowMs: T.stalledMs, state, positionSec: 12, loadTimedOut: true},
      ]);
      expect(notices).toEqual([null, null]);
    }
  });

  it('clears a timed-out stall once audio moves for a sustained run', () => {
    // loadTimedOut stays true until the next load, so position movement is
    // what must clear the notice — otherwise it would stick during playback.
    const notices = run([
      {nowMs: 0, state: 'playing', positionSec: 0, loadTimedOut: true},
      {
        nowMs: T.stalledMs,
        state: 'playing',
        positionSec: 0,
        loadTimedOut: true,
      },
      {
        nowMs: T.stalledMs + 1000,
        state: 'playing',
        positionSec: 3,
        loadTimedOut: true,
      },
      {
        nowMs: T.stalledMs + 2000,
        state: 'playing',
        positionSec: 6,
        loadTimedOut: true,
      },
      {
        nowMs: T.stalledMs + 3000,
        state: 'playing',
        positionSec: 9,
        loadTimedOut: true,
      },
    ]);
    expect(notices).toEqual([null, 'stalled', 'stalled', 'stalled', null]);
  });

  // --- the iOS trigger: AVPlayer's own account ---------------------------
  // On iOS neither other trigger fires. The item reaches readyToPlay, so
  // loadTimedOut stays false and the store can sit at 'ready'. Measured: the
  // playhead frozen 31 s while AVPlayer reported waitingToPlayAtSpecifiedRate.

  it("reports a stall on playerWaiting even when the store says 'ready'", () => {
    const notices = run([
      {nowMs: 0, state: 'ready', positionSec: 3.16, playerWaiting: true},
      {nowMs: T.slowMs, state: 'ready', positionSec: 3.16, playerWaiting: true},
      {
        nowMs: T.stalledMs,
        state: 'ready',
        positionSec: 3.16,
        playerWaiting: true,
      },
    ]);
    expect(notices).toEqual([null, 'slow', 'stalled']);
  });

  it('ignores playerWaiting when the user deliberately stopped', () => {
    for (const state of ['paused', 'stopped', 'ended', 'error']) {
      const notices = run([
        {nowMs: 0, state, positionSec: 9, playerWaiting: true},
        {nowMs: T.stalledMs, state, positionSec: 9, playerWaiting: true},
      ]);
      expect(notices).toEqual([null, null]);
    }
  });

  it('clears once the player stops waiting and audio sustains', () => {
    const notices = run([
      {nowMs: 0, state: 'ready', positionSec: 3.16, playerWaiting: true},
      {
        nowMs: T.stalledMs,
        state: 'ready',
        positionSec: 3.16,
        playerWaiting: true,
      },
      {nowMs: T.stalledMs + 1000, state: 'playing', positionSec: 4.5},
      {nowMs: T.stalledMs + 2000, state: 'playing', positionSec: 5.5},
      {nowMs: T.stalledMs + 3000, state: 'playing', positionSec: 6.5},
    ]);
    expect(notices).toEqual([null, 'stalled', 'stalled', 'stalled', null]);
  });

  it('does not report when the clock does not advance', () => {
    const notices = run([
      {nowMs: 5000, state: 'buffering', positionSec: 0},
      {nowMs: 5000, state: 'buffering', positionSec: 0},
      {nowMs: 5000, state: 'buffering', positionSec: 0},
    ]);
    expect(notices).toEqual([null, null, null]);
  });

  it('never reports a negative elapsed time if the clock goes backwards', () => {
    const notices = run([
      {nowMs: 100_000, state: 'buffering', positionSec: 0},
      {nowMs: 1000, state: 'buffering', positionSec: 0},
    ]);
    expect(notices).toEqual([null, null]);
  });

  it('sanitizes NaN / Infinity position instead of propagating them', () => {
    let t = advanceStallTracker(INITIAL_STALL_TRACKER, {
      nowMs: 0,
      state: 'buffering',
      positionSec: Number.NaN,
    });
    expect(t.lastPositionSec).toBe(0);
    t = advanceStallTracker(t, {
      nowMs: T.slowMs,
      state: 'buffering',
      positionSec: Number.POSITIVE_INFINITY,
    });
    expect(t.notice).toBe('slow');
    expect(Number.isFinite(t.lastPositionSec)).toBe(true);
  });

  it('clamps a negative position to zero', () => {
    const t = advanceStallTracker(INITIAL_STALL_TRACKER, {
      nowMs: 0,
      state: 'buffering',
      positionSec: -42,
    });
    expect(t.lastPositionSec).toBe(0);
  });

  it('is pure — the same input twice yields the same output', () => {
    const prev: StallTracker = {
      waitingSince: 0,
      lastPositionSec: 0,
      notice: null,
      healthyStreak: 0,
      prevTickMs: null,
      prevTickPositionSec: 0,
    };
    const input = {nowMs: T.stalledMs, state: 'buffering', positionSec: 0};
    expect(advanceStallTracker(prev, input)).toEqual(
      advanceStallTracker(prev, input),
    );
    expect(prev.notice).toBeNull(); // prev not mutated
  });

  it('honours custom thresholds', () => {
    const custom = {
      slowMs: 100,
      stalledMs: 200,
      progressEpsilonSec: 0.25,
      minProgressRate: 0.5,
    };
    let t = advanceStallTracker(
      INITIAL_STALL_TRACKER,
      {nowMs: 0, state: 'buffering', positionSec: 0},
      custom,
    );
    t = advanceStallTracker(
      t,
      {nowMs: 150, state: 'buffering', positionSec: 0},
      custom,
    );
    expect(t.notice).toBe('slow');
    t = advanceStallTracker(
      t,
      {nowMs: 250, state: 'buffering', positionSec: 0},
      custom,
    );
    expect(t.notice).toBe('stalled');
  });
});
