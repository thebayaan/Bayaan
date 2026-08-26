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

/**
 * Player states during which a frozen position means playback is stuck.
 *
 * `playing` is deliberately included, and it is the load-bearing one. The
 * on-device reproduction of the reported bug showed the media session in
 * state=PLAYING with position pinned at 0:00 and the transport showing the
 * pause glyph — the app believed it was playing while nothing was arriving.
 * An earlier version of this module gated on buffering/loading alone, which
 * left exactly the reported symptom uncovered. A player that claims to be
 * playing while its position does not move is the strongest stall signal we
 * have, so it must be in this set.
 *
 * `paused` / `ready` / `idle` / `error` stay OUT: a motionless position is
 * correct in those states and a notice there would be a lie.
 */
const STALL_CANDIDATE_STATES = ['buffering', 'loading', 'playing'] as const;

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
  /**
   * The store's playback state. Anything outside STALL_CANDIDATE_STATES
   * clears the notice — unless `loadTimedOut` says otherwise.
   */
  state: string;
  positionSec: number;
  /**
   * True when the last loadTrack() gave up waiting for the player to confirm
   * the source loaded.
   *
   * This exists because the store's own state is NOT trustworthy during the
   * failure we are detecting. Measured on a Pixel 3 against a throttled CDN:
   * for 77 seconds the store reported 'ready' and trackLoading false while
   * the media session sat in BUFFERING with position frozen. No status update
   * ever arrived, so nothing in the store ever moved off its initial value.
   * Keying the notice on state alone therefore misses the real bug entirely.
   */
  loadTimedOut?: boolean;
  /**
   * True when the native player itself reports that it is waiting rather than
   * playing. iOS only; see ExpoAudioService.getWaitingDiagnostics().
   *
   * This exists because on iOS NEITHER other trigger fires. AVPlayer holds the
   * item at `readyToPlay`, so `isLoaded` is true, `waitForLoaded` resolves with
   * success, `loadTimedOut` stays false, and the store can sit at `ready` —
   * which is not a stall-candidate state. Measured: the playhead frozen for 31
   * continuous seconds in exactly that condition, with AVPlayer reporting
   * `waitingToPlayAtSpecifiedRate` / `toMinimizeStalls` the whole time.
   *
   * The player's own account is the only thing telling the truth there, so it
   * is a trigger in its own right.
   */
  playerWaiting?: boolean;
}

function isStallCandidate(state: string): boolean {
  return (STALL_CANDIDATE_STATES as readonly string[]).includes(state);
}

/**
 * States in which a timed-out load must stay silent.
 *
 * 'paused' / 'stopped' / 'ended' mean the user (or the queue) deliberately
 * stopped, so a frozen position is expected and a notice would be a lie.
 * 'error' already has its own user-facing surface; two messages for one
 * failure is worse than one.
 */
const SILENT_STATES = ['paused', 'stopped', 'ended', 'error'] as const;

function timedOutAndNotSilenced(input: StallInput): boolean {
  return (
    input.loadTimedOut === true &&
    !(SILENT_STATES as readonly string[]).includes(input.state)
  );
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

  // Not a state where a frozen position means trouble → nothing to report,
  // and the window resets so the next wait starts from zero rather than
  // inheriting a stale timestamp.
  const nativeWaiting =
    input.playerWaiting === true &&
    !(SILENT_STATES as readonly string[]).includes(input.state);
  if (
    !isStallCandidate(input.state) &&
    !timedOutAndNotSilenced(input) &&
    !nativeWaiting
  ) {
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
