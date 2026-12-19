// The one adhkar playback session. Screens dispatch SessionEvents; the
// engine (services/adhkar/playback/adhkarPlaybackEngine.ts) follows it.
import {create} from 'zustand';
// @ai-start
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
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
    // @ai-start
    // Play All started a session (its completion is below); pressing it
    // again pauses or resumes the same session, which keeps its start.
    if (
      event.type === 'pressPlayAll' &&
      next?.mode === 'all' &&
      next.playAllProgress &&
      next.playAllProgress.startedAt !== previous?.playAllProgress?.startedAt
    )
      qfAction('adhkar_session_started', {category: next.listId});
    // @ai-end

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
    qfAction('adhkar_session_completed', {
      category: previous.listId,
      dhikr_count: playable.length,
      session_seconds: Math.round(Math.max(0, now - progress.startedAt) / 1000),
      source: 'app',
    });
  },
  // @ai-end
  requestReveal: () => set(state => ({revealToken: state.revealToken + 1})),
}));
