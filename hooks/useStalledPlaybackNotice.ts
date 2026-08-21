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
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useProgress} from '@/services/player/store/progressStore';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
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

  useEffect(() => {
    const id = setInterval(() => {
      tracker.current = advanceStallTracker(tracker.current, {
        nowMs: Date.now(),
        state: latest.current.state,
        positionSec: latest.current.position,
        // Read straight off the service rather than the store: during the
        // real failure the store never updates at all (measured: 77s of
        // 'ready' while the player sat in BUFFERING), so the store cannot be
        // the source of truth for "we gave up waiting".
        loadTimedOut: expoAudioService.getLoadTimedOut(),
      });
      setNotice(prev =>
        prev === tracker.current.notice ? prev : tracker.current.notice,
      );
    }, TICK_MS);
    return () => clearInterval(id);
  }, []);

  return notice;
}
