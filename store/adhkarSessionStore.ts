// The one adhkar playback session. Screens dispatch SessionEvents; the
// engine (services/adhkar/playback/adhkarPlaybackEngine.ts) follows it.
import {create} from 'zustand';
// @ai-start
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {
  currentItem,
  reduceSession,
} from '@/services/adhkar/playback/sessionReducer';
// @ai-end
import type {
  AdhkarSession,
  SessionEvent,
} from '@/services/adhkar/playback/types';

interface AdhkarSessionState {
  session: AdhkarSession | null;
  // Increments when a surface asks the screen showing the session's list to
  // scroll to the current dhikr.
  revealToken: number;
  dispatch: (event: SessionEvent) => void;
  requestReveal: () => void;
}

// @ai-start
export const useAdhkarSessionStore = create<AdhkarSessionState>((set, get) => ({
  session: null,
  revealToken: 0,
  dispatch: event => {
    const previous = get().session;
    const now = Date.now();
    const next = reduceSession(previous, event, now);
    if (next === previous) return;
    set({session: next});

    // Play All heard every playable dhikr of the list to its end: an adhkar
    // session completed in the app (the widget reports its own sessions).
    if (next || event.type !== 'trackEnded' || previous?.mode !== 'all') return;
    const progress = previous.playAllProgress;
    const last = currentItem(previous);
    if (!progress || !last?.playable) return;
    const finished = new Set([...progress.finishedIds, last.dhikrId]);
    const playable = previous.items.filter(item => item.playable);
    if (!playable.every(item => finished.has(item.dhikrId))) return;
    analyticsService.trackAdhkarSessionCompleted({
      category: previous.listId,
      duration_ms: Math.max(0, now - progress.startedAt),
      dhikr_count: playable.length,
    });
  },
  // @ai-end
  requestReveal: () => set(state => ({revealToken: state.revealToken + 1})),
}));
