// @ai-generated
/**
 * Time counted while something runs rather than while it is on screen: the
 * adhkar audio (`adhkar_listening_time`) and the microphone of recitation
 * practice (`recitation_practice_time`). The method of `audio_listening_time`
 * (standard §5.4): a segment runs from start to stop; its seconds are sent at
 * every stop and every 60 seconds while it runs. Like listening, it can
 * overlap with reading time.
 *
 * The 60-second send must not depend on a JavaScript timer alone (Android
 * pauses them with the screen locked), so callers that get progress reports
 * pass them to `progress`, which sends when one is due; a timer remains as a
 * fallback.
 */
import {LISTENING_CHECK_MS, LISTENING_FLUSH_MS} from './qfListening';
import type {QfEventProps} from './qfEventCatalog';

export type QfSegmentEvent =
  | 'adhkar_listening_time'
  | 'recitation_practice_time';

type SegmentProps<N extends QfSegmentEvent> = Omit<
  QfEventProps[N],
  'duration_seconds'
>;

export interface QfSegmentTimeDeps {
  track<N extends QfSegmentEvent>(name: N, props: QfEventProps[N]): void;
  now(): number;
  /** Ask the queue to deliver (its own timer may be paused as well). */
  flush?(): void;
}

export interface QfSegmentTime<N extends QfSegmentEvent> {
  /**
   * Start counting (does nothing if already counting the same thing).
   * `props` is read at each send, so it can name what happened since the
   * previous one.
   */
  start(props: () => SegmentProps<N>, key: string): void;
  /** Stop counting and send. */
  stop(): void;
  /** A progress report: sends if 60 seconds have passed since the last. */
  progress(): void;
  /** Send what was counted, keep counting (the app goes to the background). */
  checkpoint(): void;
  /** Opt-out or a new owner: forget the seconds counted so far. */
  reset(): void;
}

interface Open<N extends QfSegmentEvent> {
  props: () => SegmentProps<N>;
  key: string;
  since: number;
  /** Milliseconds counted but not yet sent (under one second). */
  carryMs: number;
}

export function createQfSegmentTime<N extends QfSegmentEvent>(
  name: N,
  deps: QfSegmentTimeDeps,
): QfSegmentTime<N> {
  let open: Open<N> | null = null;
  let timer: ReturnType<typeof setInterval> | null = null;

  function send(final: boolean): void {
    if (!open) return;
    const now = deps.now();
    const ms = now - open.since + open.carryMs;
    open.since = now;
    const whole = final ? Math.round(ms / 1000) : Math.floor(ms / 1000);
    open.carryMs = final ? 0 : Math.max(0, ms - whole * 1000);
    if (whole < 1) return;
    deps.track(name, {
      ...open.props(),
      duration_seconds: whole,
    } as QfEventProps[N]);
    deps.flush?.();
  }

  function sendIfDue(): void {
    if (open && deps.now() - open.since >= LISTENING_FLUSH_MS) send(false);
  }

  function stop(): void {
    if (!open) return;
    send(true);
    open = null;
    if (timer !== null) clearInterval(timer);
    timer = null;
  }

  return {
    start(props, key) {
      if (open?.key === key) {
        open.props = props;
        return;
      }
      stop();
      open = {props, key, since: deps.now(), carryMs: 0};
      timer = setInterval(sendIfDue, LISTENING_CHECK_MS);
    },
    stop,
    progress: sendIfDue,
    checkpoint: () => send(false),
    reset() {
      if (!open) return;
      open.since = deps.now();
      open.carryMs = 0;
    },
  };
}
