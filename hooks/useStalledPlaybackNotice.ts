/**
 * Surfaces a user-facing notice when playback is waiting and getting nowhere.
 *
 * The decision logic lives in `services/player/utils/stallNotice.ts` as a pure
 * reducer (exhaustively unit-tested); this file supplies the clock, the store
 * reads and the telemetry. Ticking on an interval rather than reacting to
 * store updates is deliberate: the failure mode being reported is one where
 * NOTHING changes — no new status, no error, no position movement — so a
 * render-driven hook would never fire.
 *
 * ONE WATCHER, MANY SUBSCRIBERS. The interval, the tracker and the analytics
 * live at module scope, NOT inside the hook. Three components render this
 * notice — ProgressBar, MiniPlayer and FloatingPlayer — and when each owned its
 * own interval and its own "one event per severity" guard, each emitted its own
 * `playback_stalled`. Measured on a Pixel 3: every severity fired TWICE about
 * 4 ms apart, with independently computed elapsed values. The multiplier
 * changes with which players happen to be mounted, so the inflation cannot be
 * divided out after the fact. Emission must be a singleton; only the rendering
 * is per component.
 *
 * @ai
 */

import {useEffect, useState} from 'react';
import {Platform} from 'react-native';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useProgressStore} from '@/services/player/store/progressStore';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {
  advanceStallTracker,
  INITIAL_STALL_TRACKER,
  type StallNotice,
  type StallTracker,
} from '@/services/player/utils/stallNotice';

const TICK_MS = 1000;
/** Position growth that counts as real movement, matching the reducer. */
const MOVED_EPSILON_SEC = 0.25;

let tracker: StallTracker = INITIAL_STALL_TRACKER;
let lastPosition = 0;
/** One event per severity per stall episode. */
let reported: StallNotice = null;
let notice: StallNotice = null;
let timer: ReturnType<typeof setInterval> | null = null;

/** Identity of the track the current first-audio measurement belongs to. */
let firstAudioTrackId: string | null = null;
/** When that track's load began. Null once first audio has been reported. */
let firstAudioStartedAt: number | null = null;

const subscribers = new Set<(n: StallNotice) => void>();

function currentTrack(): {
  id: string | null;
  surahId: number | null;
  reciterId: string | null;
} {
  const s = usePlayerStore.getState();
  const t = s.queue.tracks?.[s.queue.currentIndex];
  return {
    id: t?.id ?? null,
    // Track.surahId is a string; the other playback_* events send a number, so
    // parse to keep this queryable alongside them.
    surahId: Number.isFinite(Number(t?.surahId)) ? Number(t?.surahId) : null,
    reciterId: t?.reciterId ?? null,
  };
}

/**
 * Emit `playback_first_audio` the first time a track's position actually
 * advances.
 *
 * This is the DENOMINATOR for the stall rate. Without it, a rise in
 * `playback_stalled` cannot be told apart from more people simply pressing
 * play. The event was defined but never emitted until a device run found it
 * had no call site at all.
 */
function trackFirstAudio(position: number, state: string): void {
  const t = currentTrack();
  if (t.id === null) return;

  // A new track resets the measurement.
  if (t.id !== firstAudioTrackId) {
    firstAudioTrackId = t.id;
    firstAudioStartedAt = Date.now();
    lastPosition = position;
    return;
  }
  if (firstAudioStartedAt === null) return; // already reported for this track
  // Require the player to be trying, so a scrub on a paused track is not
  // mistaken for audio starting.
  if (state !== 'playing' && state !== 'buffering' && state !== 'loading') {
    return;
  }
  if (position <= MOVED_EPSILON_SEC) return;

  analyticsService.trackPlaybackFirstAudio({
    platform: Platform.OS,
    surah_id: t.surahId,
    reciter_id: t.reciterId,
    time_to_first_audio_ms: Date.now() - firstAudioStartedAt,
  });
  firstAudioStartedAt = null;
}

function tick(): void {
  const playback = usePlayerStore.getState().playback;
  const state = playback.state;
  const position = useProgressStore.getState().position;

  trackFirstAudio(position, state);

  // Only ask the native player anything when the position did NOT move. In the
  // healthy case it moves every tick, so this costs nothing there.
  const moved = Math.abs(position - lastPosition) >= MOVED_EPSILON_SEC;
  lastPosition = position;
  const playerWaiting = moved
    ? false
    : expoAudioService.getWaitingDiagnostics().timeControlStatus ===
      'waitingToPlayAtSpecifiedRate';

  tracker = advanceStallTracker(tracker, {
    nowMs: Date.now(),
    state,
    positionSec: position,
    playerWaiting,
    // Read straight off the service rather than the store: during the real
    // failure the store never updates at all (measured: 77s of 'ready' while
    // the player sat in BUFFERING), so the store cannot be the source of truth
    // for "we gave up waiting".
    loadTimedOut: expoAudioService.getLoadTimedOut(),
  });
  const next = tracker.notice;

  // Emit the fault event on each ESCALATION, and reset when the stall clears.
  // This is the only signal that can distinguish a broken player from a user
  // who simply moved on; `meaningful_listen` cannot, because it is inferred
  // from an ABSENCE. See the investigation document, section 4.5.
  if (next !== reported) {
    if (next !== null) {
      const t = currentTrack();
      const waiting = expoAudioService.getWaitingDiagnostics();
      analyticsService.trackPlaybackStalled({
        platform: Platform.OS,
        surah_id: t.surahId,
        reciter_id: t.reciterId,
        elapsed_ms:
          tracker.waitingSince === null ? 0 : Date.now() - tracker.waitingSince,
        severity: next,
        store_state: state,
        load_timed_out: expoAudioService.getLoadTimedOut(),
        time_control_status: waiting.timeControlStatus,
        reason_for_waiting: waiting.reasonForWaitingToPlay,
        player_is_loaded: waiting.isLoaded,
      });
    }
    reported = next;
  }

  if (next !== notice) {
    notice = next;
    for (const fn of [...subscribers]) fn(next);
  }
}

/** Reset module state. Tests only. */
export function __resetStallWatcherForTests(): void {
  if (timer) clearInterval(timer);
  timer = null;
  tracker = INITIAL_STALL_TRACKER;
  lastPosition = 0;
  reported = null;
  notice = null;
  firstAudioTrackId = null;
  firstAudioStartedAt = null;
  subscribers.clear();
}

/** Exposed for tests so the singleton can be driven without a React tree. */
export const __stallWatcherInternals = {tick};

export function useStalledPlaybackNotice(): StallNotice {
  const [value, setValue] = useState<StallNotice>(notice);

  useEffect(() => {
    subscribers.add(setValue);
    // The FIRST subscriber starts the shared interval; the last one stops it.
    if (timer === null) timer = setInterval(tick, TICK_MS);
    return () => {
      subscribers.delete(setValue);
      if (subscribers.size === 0 && timer !== null) {
        clearInterval(timer);
        timer = null;
      }
    };
  }, []);

  return value;
}
