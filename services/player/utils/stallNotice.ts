/**
 * Stall notice — decides when to tell the user that playback is still waiting.
 *
 * WHY THIS EXISTS. Two users reported "the recitations won't play": the
 * transport showed the pause glyph, a duration was visible, and the position
 * sat at 0:00 indefinitely. Reproduced on-device: the player sits in
 * BUFFERING with `error=null` and buffered position creeping a few hundred
 * milliseconds at a time. Nothing is technically broken — and nothing on
 * screen says anything at all, so the app looks dead. This module supplies the
 * missing signal.
 *
 * It is deliberately a PURE reducer rather than a hook body: the interesting
 * behaviour is all in the edge cases (position jitter, seeks, state flapping,
 * a clock that does not advance), and those are far easier to pin down in a
 * table of unit tests than by driving fake timers through React.
 *
 * @ai
 */

/** Player states that mean "waiting for audio", as surfaced by the store. */
const WAITING_STATES = ['buffering', 'loading'] as const;

export type StallNotice = null | 'slow' | 'stalled';

export interface StallThresholds {
  /** Waiting this long without progress → gentle "still loading" notice. */
  slowMs: number;
  /** Waiting this long without progress → "connection may be too slow". */
  stalledMs: number;
  /**
   * Position growth (seconds) below which we treat playback as NOT advancing.
   * Guards against float jitter in reported position — a player that reports
   * 0.0001s of drift is not playing.
   */
  progressEpsilonSec: number;
}

export const DEFAULT_STALL_THRESHOLDS: StallThresholds = {
  slowMs: 8000,
  stalledMs: 25000,
  progressEpsilonSec: 0.25,
};

export interface StallTracker {
  /** When the current no-progress window began; null when not waiting. */
  waitingSince: number | null;
  /** Highest position seen in this window, for progress comparison. */
  lastPositionSec: number;
  notice: StallNotice;
}

export const INITIAL_STALL_TRACKER: StallTracker = {
  waitingSince: null,
  lastPositionSec: 0,
  notice: null,
};

export interface StallInput {
  nowMs: number;
  /** The store's playback state. Anything outside WAITING_STATES clears. */
  state: string;
  positionSec: number;
}

function isWaiting(state: string): boolean {
  return (WAITING_STATES as readonly string[]).includes(state);
}

/** Non-finite position (NaN/Infinity) is treated as 0 rather than propagated. */
function sanitize(positionSec: number): number {
  return Number.isFinite(positionSec) ? Math.max(0, positionSec) : 0;
}

/**
 * Advance the tracker one tick. Pure: same inputs → same output, no clock or
 * timer access of its own.
 */
export function advanceStallTracker(
  prev: StallTracker,
  input: StallInput,
  thresholds: StallThresholds = DEFAULT_STALL_THRESHOLDS,
): StallTracker {
  const position = sanitize(input.positionSec);

  // Not waiting → nothing to report, and the window resets so the next wait
  // starts from zero rather than inheriting a stale timestamp.
  if (!isWaiting(input.state)) {
    return {waitingSince: null, lastPositionSec: position, notice: null};
  }

  // Audio actually advanced (or the user seeked, which also moves position).
  // Either way playback is not stuck: restart the window. A backwards jump is
  // treated the same — it means something happened.
  const moved =
    Math.abs(position - prev.lastPositionSec) >= thresholds.progressEpsilonSec;
  if (moved || prev.waitingSince === null) {
    return {waitingSince: input.nowMs, lastPositionSec: position, notice: null};
  }

  // Waiting, and position has not moved since the window opened.
  const elapsed = input.nowMs - prev.waitingSince;
  let notice: StallNotice = null;
  if (elapsed >= thresholds.stalledMs) notice = 'stalled';
  else if (elapsed >= thresholds.slowMs) notice = 'slow';

  return {
    waitingSince: prev.waitingSince,
    lastPositionSec: prev.lastPositionSec,
    notice,
  };
}
