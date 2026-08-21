import {
  advanceStallTracker,
  DEFAULT_STALL_THRESHOLDS as T,
  INITIAL_STALL_TRACKER,
  type StallTracker,
} from '../stallNotice';

/** Drive a sequence of ticks and return the notice after each. */
function run(
  ticks: Array<{nowMs: number; state: string; positionSec: number}>,
  start: StallTracker = INITIAL_STALL_TRACKER,
) {
  let t = start;
  return ticks.map(tick => {
    t = advanceStallTracker(t, tick);
    return t.notice;
  });
}

describe('advanceStallTracker', () => {
  it('reports nothing while idle, playing, paused or ready', () => {
    for (const state of ['idle', 'playing', 'paused', 'ready', 'error']) {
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

  it('clears the moment playback actually starts', () => {
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs, state: 'buffering', positionSec: 0},
      {nowMs: T.stalledMs + 500, state: 'playing', positionSec: 0.5},
    ]);
    expect(notices).toEqual([null, 'stalled', null]);
  });

  it('clears when position advances even while still buffering', () => {
    // Buffering that is genuinely making progress must not nag the user.
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs + 100, state: 'buffering', positionSec: 5},
      {nowMs: T.slowMs + 200, state: 'buffering', positionSec: 5},
    ]);
    expect(notices).toEqual([null, 'slow', null, null]);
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
    expect(notices).toEqual([null, 'stalled', null]);
  });

  it('restarts the clock when the state flaps out of waiting and back', () => {
    const notices = run([
      {nowMs: 0, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs + 1, state: 'playing', positionSec: 0},
      {nowMs: T.slowMs + 2, state: 'buffering', positionSec: 0},
      {nowMs: T.slowMs + 3, state: 'buffering', positionSec: 0},
    ]);
    // The final tick is only 1ms into a fresh window, so it must be quiet.
    expect(notices).toEqual([null, 'slow', null, null, null]);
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
    };
    const input = {nowMs: T.stalledMs, state: 'buffering', positionSec: 0};
    expect(advanceStallTracker(prev, input)).toEqual(
      advanceStallTracker(prev, input),
    );
    expect(prev.notice).toBeNull(); // prev not mutated
  });

  it('honours custom thresholds', () => {
    const custom = {slowMs: 100, stalledMs: 200, progressEpsilonSec: 0.25};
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
