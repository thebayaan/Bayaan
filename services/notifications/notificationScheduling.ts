// @ai-generated
// Qariah (Sprint 48, S48.6, Task 16): the scheduled types follow the player,
// the Notifications page switches and the app state.
//
// `startNotificationScheduling()` starts three subscriptions, once in a
// process (`startQariahNotifications`):
// - The player store: at each play start (the playback state becomes
//   `playing`), the "continue listening" notice moves to 3 calendar days
//   later, at the same local time (`continueListeningTrigger`), with the surah
//   and the reciter of that track. The id `continue_listening` replaces the
//   pending notice. A Qariah subscription; the upstream player does not
//   change.
// - The prefs store: the Al-Kahf switch syncs the native state
//   (`notificationsSync.ts`); "continue listening" OFF cancels its notice.
//   (ON schedules nothing: the next play does.)
// - The app state: back to `active`, a sync (the permission can have changed
//   in the system settings, or in the Android 13+ dialog of the first launch).
//
// Nothing native runs before `setNotificationSchedulingReady()` (the boot
// step, 5 s after the catalog): `expo-notifications` stays off the cold start.
// A play start before then is kept, and handled when ready.
//
// A play start reschedules at most once in `CONTINUE_RESCHEDULE_MIN_MS` for
// the same track: a stream goes `buffering` → `playing` many times.
import {AppState, type AppStateStatus} from 'react-native';
import {SURAHS} from '@/data/surahData';
import {getReciterByIdSync} from '@/services/dataService';
import {getReciterDisplayName, getSurahDisplayName} from '@/i18n/format';
import {usePlayerStore} from '@/services/player/store/playerStore';
import type {Track} from '@/types/audio';
import {isNotificationsHoldout} from './holdout';
import {
  getHydratedNotificationPrefs,
  useNotificationPrefsStore,
  type NotificationPrefsState,
} from './prefsStore';
import {
  continueListeningCandidate,
  continueListeningTrigger,
  type ContinueListeningText,
} from './scheduler';
import type {NotificationPrefsSnapshot, Notifier} from './types';

/** The same track does not reschedule more often than this. */
export const CONTINUE_RESCHEDULE_MIN_MS = 10 * 60_000;

/** A foreground sync at most this often (iOS goes `inactive` → `active` for each pull-down). */
export const FOREGROUND_SYNC_MIN_MS = 30_000;

/** The track of a play start, the part that the notice needs. */
export interface PlayedTrack {
  reciterId: string;
  reciterName: string;
  surahId: number;
  rewayatId: string | null;
}

/**
 * - `scheduled`: a new notice (none was pending).
 * - `rescheduled`: the pending notice moved.
 * - `skipped`: off, the holdout, no permission, the toggles unreadable, or
 *   the same track a short time ago.
 * - `failed`: a native call failed.
 */
export type ContinueScheduleResult =
  | 'scheduled'
  | 'rescheduled'
  | 'skipped'
  | 'failed';

export interface ContinueScheduleDeps {
  notifier: Notifier;
  isHoldout: () => boolean;
  readPrefs: () => Promise<NotificationPrefsSnapshot | null>;
  /** The surah and the reciter in the app language. */
  textFor: (track: PlayedTrack) => ContinueListeningText;
}

/** The part of a player track that the notice needs, or `null` (an upload, no surah). */
export function playedTrackOf(
  track: Track | null | undefined,
): PlayedTrack | null {
  if (!track || track.isUserUpload || !track.surahId) return null;
  const surahId = parseInt(track.surahId, 10);
  if (!Number.isInteger(surahId) || surahId < 1 || !track.reciterId) {
    return null;
  }
  return {
    reciterId: track.reciterId,
    reciterName: track.reciterName,
    surahId,
    rewayatId: track.rewayatId ?? null,
  };
}

/** The surah and the reciter names in the app language of now. */
export function continueTextFor(track: PlayedTrack): ContinueListeningText {
  const surah = SURAHS[track.surahId - 1];
  const reciter = getReciterByIdSync(track.reciterId);
  return {
    surahName: surah ? getSurahDisplayName(surah) : String(track.surahId),
    reciterName: reciter ? getReciterDisplayName(reciter) : track.reciterName,
  };
}

/**
 * Schedules "continue listening" 3 calendar days after `playedAt` for
 * `track`, when its toggle is on, the user is not in the holdout and the
 * permission is granted. Never throws.
 */
export async function scheduleContinueListening(
  track: PlayedTrack,
  playedAt: Date,
  deps: ContinueScheduleDeps,
): Promise<ContinueScheduleResult> {
  try {
    if (deps.isHoldout()) return 'skipped';
    const prefs = await deps.readPrefs();
    if (!prefs || prefs.continue_listening !== true) return 'skipped';
    if ((await deps.notifier.getPermission()) !== 'granted') return 'skipped';
    const candidate = continueListeningCandidate(deps.textFor(track));
    const pending = deps.notifier.listScheduled
      ? (await deps.notifier.listScheduled()).some(
          request => request.id === candidate.dedupeKey,
        )
      : false;
    await deps.notifier.schedule(candidate, continueListeningTrigger(playedAt));
    return pending ? 'rescheduled' : 'scheduled';
  } catch {
    return 'failed';
  }
}

function trackKey(track: PlayedTrack): string {
  return `${track.reciterId}|${track.rewayatId ?? ''}|${track.surahId}`;
}

/** The sources of the subscriptions, injected in the tests. */
export interface NotificationSchedulingDeps {
  subscribePlayStarts?: (listener: (track: PlayedTrack) => void) => () => void;
  subscribePrefs?: (
    listener: (
      next: NotificationPrefsState,
      previous: NotificationPrefsState,
    ) => void,
  ) => () => void;
  subscribeAppActive?: (listener: () => void) => () => void;
  /** Default: the `Notifier` of `expoNotifier.ts`, required on first use. */
  notifier?: () => Notifier;
  isHoldout?: () => boolean;
  readPrefs?: () => Promise<NotificationPrefsSnapshot | null>;
  textFor?: (track: PlayedTrack) => ContinueListeningText;
  /** Default: `syncNotifications` of `notificationsSync.ts`. */
  sync?: (reason: string) => Promise<unknown>;
  now?: () => number;
  /** Each "continue listening" result. Default: `notification_scheduled` for a new notice. */
  onContinueScheduled?: (result: ContinueScheduleResult) => void;
}

/** Play starts from the player store: the state becomes `playing`. */
function subscribePlayerPlayStarts(
  listener: (track: PlayedTrack) => void,
): () => void {
  return usePlayerStore.subscribe((state, previous) => {
    if (state.playback.state !== 'playing') return;
    if (previous.playback.state === 'playing') return;
    const played = playedTrackOf(state.queue.tracks[state.queue.currentIndex]);
    if (played) listener(played);
  });
}

function subscribeNotificationPrefs(
  listener: (
    next: NotificationPrefsState,
    previous: NotificationPrefsState,
  ) => void,
): () => void {
  return useNotificationPrefsStore.subscribe(listener);
}

function subscribeAppStateActive(listener: () => void): () => void {
  let last: AppStateStatus | null = AppState.currentState;
  const subscription = AppState.addEventListener('change', state => {
    const previous = last;
    last = state;
    if (state === 'active' && previous !== 'active') listener();
  });
  return () => subscription.remove();
}

function defaultNotifier(): Notifier {
  const {createExpoNotifier} =
    require('./expoNotifier') as typeof import('./expoNotifier');
  return createExpoNotifier();
}

function defaultSync(reason: string): Promise<unknown> {
  const {syncNotifications} =
    require('./notificationsSync') as typeof import('./notificationsSync');
  return syncNotifications(reason);
}

interface SchedulingState {
  ready: boolean;
  /** A play start before `ready`. */
  pendingPlay: {track: PlayedTrack; at: number} | null;
  lastScheduled: {key: string; at: number} | null;
  lastForegroundSync: number;
  stop: (() => void) | null;
  deps: NotificationSchedulingDeps;
}

const state: SchedulingState = {
  ready: false,
  pendingPlay: null,
  lastScheduled: null,
  lastForegroundSync: 0,
  stop: null,
  deps: {},
};

function handlePlayStart(track: PlayedTrack, at: number): void {
  if (!state.ready) {
    state.pendingPlay = {track, at};
    return;
  }
  const key = trackKey(track);
  const last = state.lastScheduled;
  if (last && last.key === key && at - last.at < CONTINUE_RESCHEDULE_MIN_MS) {
    return;
  }
  state.lastScheduled = {key, at};
  const deps = state.deps;
  void scheduleContinueListening(track, new Date(at), {
    notifier: (deps.notifier ?? defaultNotifier)(),
    isHoldout: deps.isHoldout ?? isNotificationsHoldout,
    readPrefs: deps.readPrefs ?? (() => getHydratedNotificationPrefs()),
    textFor: deps.textFor ?? continueTextFor,
  }).then(result => {
    if (result === 'failed') state.lastScheduled = null;
    if (__DEV__) {
      console.log(`[notifications] continue listening: ${result}`);
      (
        require('./notificationsSync') as typeof import('./notificationsSync')
      ).devLogScheduled();
    }
    try {
      (deps.onContinueScheduled ?? reportContinueScheduled)(result);
    } catch {
      // A listener must not break the scheduling.
    }
  });
}

/** `notification_scheduled` for a NEW "continue listening" notice. */
function reportContinueScheduled(result: ContinueScheduleResult): void {
  if (result !== 'scheduled') return;
  const analytics =
    require('./notificationAnalytics') as typeof import('./notificationAnalytics');
  void analytics.trackNotificationScheduled(
    analytics.scheduledProps(
      {type: 'continue_listening', dedupeKey: 'continue_listening'},
      'date',
      'play',
    ),
  );
}

function handlePrefsChange(
  next: NotificationPrefsState,
  previous: NotificationPrefsState,
): void {
  if (!state.ready) return;
  const deps = state.deps;
  if (next.kahf_friday !== previous.kahf_friday) {
    void (deps.sync ?? defaultSync)('toggle').catch(() => undefined);
  }
  if (previous.continue_listening && !next.continue_listening) {
    state.lastScheduled = null;
    try {
      void (deps.notifier ?? defaultNotifier)()
        .cancelByType('continue_listening')
        .catch(() => undefined);
    } catch {
      // Best effort: the next sync cancels it.
    }
  }
}

function handleAppActive(): void {
  if (!state.ready) return;
  const now = (state.deps.now ?? Date.now)();
  if (now - state.lastForegroundSync < FOREGROUND_SYNC_MIN_MS) return;
  state.lastForegroundSync = now;
  void (state.deps.sync ?? defaultSync)('foreground').catch(() => undefined);
}

/**
 * Starts the subscriptions (see the file header), once in a process. Returns
 * the stop function. Never throws.
 */
export function startNotificationScheduling(
  deps: NotificationSchedulingDeps = {},
): () => void {
  if (state.stop) return state.stop;
  state.deps = deps;
  const now = deps.now ?? Date.now;
  const unsubscribers: (() => void)[] = [];
  try {
    unsubscribers.push(
      (deps.subscribePlayStarts ?? subscribePlayerPlayStarts)(track =>
        handlePlayStart(track, now()),
      ),
      (deps.subscribePrefs ?? subscribeNotificationPrefs)(handlePrefsChange),
      (deps.subscribeAppActive ?? subscribeAppStateActive)(handleAppActive),
    );
  } catch (error) {
    if (__DEV__) {
      console.warn('[notifications] the scheduling did not start', error);
    }
  }
  const stop = (): void => {
    unsubscribers.splice(0).forEach(unsubscribe => unsubscribe());
    state.stop = null;
    state.ready = false;
  };
  state.stop = stop;
  return stop;
}

/**
 * The boot step ran: from now on the subscriptions act. A play start that
 * came before is handled now. The boot sync already read the switches and
 * the permission, so the foreground sync waits `FOREGROUND_SYNC_MIN_MS`.
 */
export function setNotificationSchedulingReady(): void {
  if (state.ready) return;
  state.ready = true;
  state.lastForegroundSync = (state.deps.now ?? Date.now)();
  const pending = state.pendingPlay;
  state.pendingPlay = null;
  if (pending) handlePlayStart(pending.track, pending.at);
}

/** Tests only. */
export function __resetNotificationSchedulingForTests(): void {
  state.stop?.();
  state.ready = false;
  state.pendingPlay = null;
  state.lastScheduled = null;
  state.lastForegroundSync = 0;
  state.stop = null;
  state.deps = {};
}
