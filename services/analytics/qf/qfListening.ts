// @ai-generated
/**
 * Recitation listening time (`audio_listening_time`, standard §5.4) and the
 * playback action events, fed by the existing ListenSession of
 * AnalyticsService: one listened segment runs while the native player plays
 * and does not buffer. Time is sent at every stopping point (pause, track
 * end, skip, replacement, stall, speed change) and every 60 seconds while
 * playback goes on. Background playback counts: listening is what Bayaan is
 * for, and the lock screen and car keep playing.
 */
import type {
  PlaybackCompletedProps,
  PlaybackPausedProps,
  PlaybackResumedProps,
  PlaybackSkippedProps,
  PlaybackStartedProps,
} from '../events';
import type {ListenTrack} from '../ListenSession';
import type {QfEventName, QfEventProps} from './qfEventCatalog';

export const LISTENING_FLUSH_MS = 60_000;

/** `1x`, `1.25x`, `0.75x` (standard §7.4). */
export function formatPlaybackSpeed(rate: number): string {
  const safe = Number.isFinite(rate) && rate > 0 ? rate : 1;
  return `${Number(safe.toFixed(2))}x`;
}

const seconds = (ms: number) => Math.max(0, Math.round(ms / 1000));

export interface QfListeningDeps {
  track<N extends QfEventName>(name: N, props: QfEventProps[N]): void;
  getPlaybackRate(): number;
  now(): number;
}

interface OpenSegment {
  track: ListenTrack;
  speed: string;
  since: number;
  /** Milliseconds counted but not yet sent (under one second). */
  carryMs: number;
}

export interface QfListening {
  // ListenSession events
  started(props: PlaybackStartedProps): void;
  paused(props: PlaybackPausedProps): void;
  resumed(props: PlaybackResumedProps): void;
  completed(props: PlaybackCompletedProps): void;
  skipped(props: PlaybackSkippedProps): void;
  segmentOpened(track: ListenTrack): void;
  segmentClosed(): void;
  /** The speed changed: the open slice ends and a new one starts. */
  rateChanged(rate: number): void;
  /** The app goes to the background: send what was counted, keep counting. */
  checkpoint(): void;
  /** Opt-out: forget the time counted so far in the open slice. */
  reset(): void;
}

export function createQfListening(deps: QfListeningDeps): QfListening {
  let open: OpenSegment | null = null;
  let timer: ReturnType<typeof setInterval> | null = null;
  /** The track of the latest start, for the rewayah of later events. */
  let current: ListenTrack | null = null;

  function recitation(surahId: number, reciterId: string) {
    const rewayahId =
      current?.surahId === surahId && current.reciterId === reciterId
        ? current.rewayahId
        : '';
    return {
      surah_number: surahId,
      recitation_id: reciterId,
      ...(rewayahId ? {rewayah_id: rewayahId} : {}),
    };
  }

  function send(segment: OpenSegment, ms: number, final: boolean): number {
    const whole = final ? Math.round(ms / 1000) : Math.floor(ms / 1000);
    // Zero-second entries are skipped.
    if (whole >= 1) {
      deps.track('audio_listening_time', {
        ...recitationOf(segment.track),
        duration_seconds: whole,
        playback_speed: segment.speed,
      });
    }
    return final ? 0 : Math.max(0, ms - whole * 1000);
  }

  function recitationOf(track: ListenTrack) {
    return {
      surah_number: track.surahId,
      recitation_id: track.reciterId,
      ...(track.rewayahId ? {rewayah_id: track.rewayahId} : {}),
    };
  }

  function stopTimer(): void {
    if (timer !== null) clearInterval(timer);
    timer = null;
  }

  function checkpoint(): void {
    if (!open) return;
    const now = deps.now();
    open.carryMs = send(open, now - open.since + open.carryMs, false);
    open.since = now;
  }

  function openSegment(track: ListenTrack, rate: number): void {
    if (open) return;
    open = {
      track,
      speed: formatPlaybackSpeed(rate),
      since: deps.now(),
      carryMs: 0,
    };
    timer = setInterval(checkpoint, LISTENING_FLUSH_MS);
  }

  function closeSegment(): void {
    if (!open) return;
    const segment = open;
    open = null;
    stopTimer();
    send(segment, deps.now() - segment.since + segment.carryMs, true);
  }

  return {
    started(props) {
      current = {
        surahId: props.surah_id,
        reciterId: props.reciter_id,
        reciterName: props.reciter_name,
        rewayahId: props.rewayah_id,
      };
      deps.track('audio_playback_started', {
        ...recitation(props.surah_id, props.reciter_id),
        source: props.source,
        position_seconds: seconds(props.position_ms),
        playback_speed: formatPlaybackSpeed(deps.getPlaybackRate()),
      });
    },
    paused(props) {
      deps.track('audio_playback_paused', {
        ...recitation(props.surah_id, props.reciter_id),
        position_seconds: seconds(props.position_ms),
        listened_seconds: seconds(props.listened_ms),
      });
    },
    resumed(props) {
      deps.track('audio_playback_resumed', {
        ...recitation(props.surah_id, props.reciter_id),
        position_seconds: seconds(props.position_ms),
      });
    },
    completed(props) {
      deps.track('audio_playback_completed', {
        ...recitation(props.surah_id, props.reciter_id),
        track_duration_seconds: seconds(props.duration_ms),
        listened_seconds: seconds(props.listened_ms),
        completion_pct: props.completion_pct,
      });
    },
    skipped(props) {
      deps.track('audio_track_skipped', {
        ...recitation(props.surah_id, props.reciter_id),
        direction: props.direction,
        position_seconds: seconds(props.position_ms),
        listened_seconds: seconds(props.listened_ms),
      });
    },
    segmentOpened(track) {
      openSegment(track, deps.getPlaybackRate());
    },
    segmentClosed: closeSegment,
    rateChanged(rate) {
      if (!open) return;
      const {track} = open;
      closeSegment();
      openSegment(track, rate);
    },
    checkpoint,
    reset() {
      // Forget the counted time but keep the slice: the player still plays,
      // and ListenSession opens no new segment until it stops.
      if (!open) return;
      open.since = deps.now();
      open.carryMs = 0;
    },
  };
}
