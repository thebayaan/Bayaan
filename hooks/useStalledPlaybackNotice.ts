/**
 * Surfaces a user-facing notice when playback is waiting and getting nowhere.
 *
 * The decision logic lives in `services/player/utils/stallNotice.ts` as a pure
 * reducer (exhaustively unit-tested); this hook only supplies the clock and
 * the store subscriptions. Ticking on an interval rather than reacting to
 * store updates is deliberate: the failure mode being reported is one where
 * NOTHING changes — no new status, no error, no position movement — so a
 * render-driven hook would never fire.
 *
 * @ai
 */

import {useEffect, useRef, useState} from 'react';
import {Platform} from 'react-native';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useProgress} from '@/services/player/store/progressStore';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {
  advanceStallTracker,
  INITIAL_STALL_TRACKER,
  type StallNotice,
  type StallTracker,
} from '@/services/player/utils/stallNotice';

const TICK_MS = 1000;

export function useStalledPlaybackNotice(): StallNotice {
  const playbackState = usePlayerStore(state => state.playback.state);
  const progress = useProgress();
  const [notice, setNotice] = useState<StallNotice>(null);

  // Latest values without re-arming the interval on every progress tick.
  const latest = useRef({state: playbackState, position: progress.position});
  latest.current = {state: playbackState, position: progress.position};

  const tracker = useRef<StallTracker>(INITIAL_STALL_TRACKER);
  const lastPosition = useRef<number>(0);
  // One event per severity per stall episode. Without this the 1 Hz tick would
  // emit continuously for as long as the stall lasts.
  const reported = useRef<StallNotice>(null);

  useEffect(() => {
    const id = setInterval(() => {
      // Only ask the native player anything when the position did NOT move.
      // In the healthy case it moves every tick, so this costs nothing there.
      const pos = latest.current.position;
      const moved = Math.abs(pos - lastPosition.current) >= 0.25;
      lastPosition.current = pos;
      const playerWaiting = moved
        ? false
        : expoAudioService.getWaitingDiagnostics().timeControlStatus ===
          'waitingToPlayAtSpecifiedRate';

      tracker.current = advanceStallTracker(tracker.current, {
        nowMs: Date.now(),
        state: latest.current.state,
        positionSec: latest.current.position,
        playerWaiting,
        // Read straight off the service rather than the store: during the
        // real failure the store never updates at all (measured: 77s of
        // 'ready' while the player sat in BUFFERING), so the store cannot be
        // the source of truth for "we gave up waiting".
        loadTimedOut: expoAudioService.getLoadTimedOut(),
      });
      const next = tracker.current.notice;

      // Emit the fault event on each ESCALATION, and reset when the stall
      // clears. This is the only signal that can distinguish a broken player
      // from a user who simply moved on; `meaningful_listen` cannot, because it
      // is inferred from an ABSENCE. See the investigation document, section 4.5.
      if (next !== reported.current) {
        if (next !== null) {
          const state = usePlayerStore.getState();
          const track = state.queue.tracks?.[state.queue.currentIndex];
          const waiting = expoAudioService.getWaitingDiagnostics();
          analyticsService.trackPlaybackStalled({
            platform: Platform.OS,
            // Track.surahId is a string; the other playback_* events send a
            // number, so parse to keep this queryable alongside them.
            surah_id: Number.isFinite(Number(track?.surahId))
              ? Number(track?.surahId)
              : null,
            reciter_id: track?.reciterId ?? null,
            elapsed_ms:
              tracker.current.waitingSince === null
                ? 0
                : Date.now() - tracker.current.waitingSince,
            severity: next,
            store_state: latest.current.state,
            load_timed_out: expoAudioService.getLoadTimedOut(),
            time_control_status: waiting.timeControlStatus,
            reason_for_waiting: waiting.reasonForWaitingToPlay,
            player_is_loaded: waiting.isLoaded,
          });
        }
        reported.current = next;
      }

      setNotice(prev => (prev === next ? prev : next));
    }, TICK_MS);
    return () => clearInterval(id);
  }, []);

  return notice;
}
