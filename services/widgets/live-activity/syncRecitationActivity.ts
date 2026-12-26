// @ai-generated
// services/widgets/live-activity/syncRecitationActivity.ts
// Drives the "Follow my recitation" Live Activity from the follow-along store.
// The policy is planRecitationActivity.ts; native calls are serialized on one
// chain. iOS only, and only where the Live Activity surface ships.
import {Platform} from 'react-native';
import {
  endRecitationActivities,
  isLiveActivitySupported,
  startRecitationActivity,
  updateRecitationActivity,
  type ActivityStartResult,
  type RecitationActivityState,
} from 'bayaan-widgets';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName} from '@/i18n/format';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {isWidgetEnabled} from '../enabledWidgets';
import {
  INITIAL_RECITATION_ACTIVITY_MEMORY,
  afterRecitationStart,
  afterRecitationUpdate,
  planRecitationActivity,
  recitationActivityState,
  type RecitationActivityMemory,
  type RecitationActivitySource,
} from './planRecitationActivity';

const source: RecitationActivitySource = {
  surahName: surah => {
    const data = SURAHS.find(s => s.id === surah);
    return data ? getSurahDisplayName(data) : null;
  },
  ayahCount: surah => SURAHS.find(s => s.id === surah)?.verses_count ?? 0,
  verseText: key => digitalKhattDataService.tryGetVerseText(key, 'hafs'),
};

let memory: RecitationActivityMemory = INITIAL_RECITATION_ACTIVITY_MEMORY;
let chain: Promise<void> = Promise.resolve();
let unsubscribe: (() => void) | null = null;

function logError(error: unknown): void {
  console.error('[RecitationActivity] Failed to sync:', error);
}

async function safeStart(
  state: RecitationActivityState,
  staleAt: number,
): Promise<ActivityStartResult> {
  try {
    return await startRecitationActivity(state, staleAt);
  } catch (error) {
    logError(error);
    return 'error';
  }
}

async function safeUpdate(
  state: RecitationActivityState,
  staleAt: number,
): Promise<boolean> {
  try {
    return await updateRecitationActivity(state, staleAt);
  } catch (error) {
    logError(error);
    return false;
  }
}

// Reads the store when it runs, so queued calls collapse.
async function reconcileOnce(): Promise<void> {
  const now = Date.now();
  const desired = recitationActivityState(
    useRecitationTrackingStore.getState(),
    source,
  );
  const plan = planRecitationActivity(memory, desired, now);
  switch (plan.kind) {
    case 'start':
      memory = afterRecitationStart(
        memory,
        plan.state,
        await safeStart(plan.state, plan.staleAt),
        now,
      );
      return;
    case 'update':
      memory = afterRecitationUpdate(
        memory,
        plan.state,
        await safeUpdate(plan.state, plan.staleAt),
        now,
      );
      return;
    case 'end':
      await endRecitationActivities().catch(logError);
      memory = INITIAL_RECITATION_ACTIVITY_MEMORY;
      return;
    case 'reset':
      memory = INITIAL_RECITATION_ACTIVITY_MEMORY;
      return;
    case 'none':
      return;
  }
}

let queued = false;

/** Runs one reconcile after whatever is in flight; extra calls collapse. */
export function reconcileRecitationActivity(): Promise<void> {
  // Nothing to do until a take has started the sync on a build that shows it.
  if (!unsubscribe || queued) return chain;
  queued = true;
  chain = chain
    .then(() => {
      queued = false;
      return reconcileOnce();
    })
    .catch(logError);
  return chain;
}

/** Whether this build and device show the activity. */
export function recitationActivityEnabled(): boolean {
  return (
    Platform.OS === 'ios' &&
    isWidgetEnabled('LiveActivity') &&
    isLiveActivitySupported()
  );
}

/**
 * Starts following the store, once. Follow-along calls it as a take starts,
 * so a build that never listens never pays for it.
 */
export function ensureRecitationActivitySync(): void {
  if (unsubscribe || !recitationActivityEnabled()) return;
  memory = INITIAL_RECITATION_ACTIVITY_MEMORY;
  // An activity left by a killed process shows a take that is over.
  chain = chain.then(() => endRecitationActivities()).catch(logError);
  unsubscribe = useRecitationTrackingStore.subscribe((state, prev) => {
    if (
      state.status !== prev.status ||
      state.verseKey !== prev.verseKey ||
      state.recitedVerseKeys !== prev.recitedVerseKeys ||
      state.wordIndex !== prev.wordIndex
    ) {
      void reconcileRecitationActivity();
    }
  });
}

/** Stops following the store and forgets the activity (tests). */
export function resetRecitationActivitySyncForTests(): void {
  unsubscribe?.();
  unsubscribe = null;
  memory = INITIAL_RECITATION_ACTIVITY_MEMORY;
  chain = Promise.resolve();
  queued = false;
}
