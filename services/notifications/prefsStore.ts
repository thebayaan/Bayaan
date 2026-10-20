// @ai-generated
// Qariah (Sprint 48, S48.6 and S48.7): the notification preferences.
//
// A persisted zustand store on `guardedJSONStorage`, like the other 17
// persisted stores (see `services/storage/hydrationGuardedStorage.ts`, GitHub
// #329, #457 and Sentry QARIAHV2-20). The guard keeps a failed read from
// writing the defaults over the stored toggles.
//
// The guard does not stop a READER from seeing the defaults. After a failed
// read the store keeps its defaults: every type ON and `lastNotifiedDay` null.
// The background task can run before the first unlock after a reboot, when the
// iOS container is not readable, so it must not decide from those defaults: it
// would post a type that the user turned off, or post a second notice on the
// same day. Use `getHydratedNotificationPrefs()` there; it gives `null` unless
// a read succeeded.
//
// The state is flat (one top-level key for each type), not a map: zustand's
// default shallow merge then gives a type that a later version adds its default
// value, and the guard's deferred-write merge works key by key.
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {guardedJSONStorage} from '@/services/storage/hydrationGuardedStorage';
import type {NotificationType, NotificationTypePrefs} from './types';

export const NOTIFICATION_PREFS_STORAGE_KEY = 'qariah-notification-prefs';
export const NOTIFICATION_PREFS_VERSION = 1;

/** Each type is ON after the user allows notifications (GATE 1). */
export const DEFAULT_NOTIFICATION_TYPE_PREFS: NotificationTypePrefs = {
  followed_recitation: true,
  new_recitation: true,
  kahf_friday: true,
  continue_listening: true,
  whats_new: true,
};

export interface NotificationPrefsState extends NotificationTypePrefs {
  /** The iOS soft prompt got an answer ("Allow" or "Not now"); do not ask again by itself. */
  softPromptAnswered: boolean;
  /** The local day (`YYYY-MM-DD`) of the last notification that the app posted; the daily limit. */
  lastNotifiedDay: string | null;
  setTypeEnabled: (type: NotificationType, enabled: boolean) => void;
  setSoftPromptAnswered: (answered: boolean) => void;
  setLastNotifiedDay: (day: string | null) => void;
}

// The result of the last hydrating read. It is set from `onRehydrateStorage`,
// which zustand calls with an error when the read (or the JSON parse) fails.
// Declared before the store: `persist` starts the read inside `create()`.
let hydrationResult: 'pending' | 'ok' | 'failed' = 'pending';
const hydrationWaiters = new Set<(ok: boolean) => void>();

function settleHydration(ok: boolean): void {
  hydrationResult = ok ? 'ok' : 'failed';
  const waiters = [...hydrationWaiters];
  hydrationWaiters.clear();
  waiters.forEach(waiter => waiter(ok));
}

export const useNotificationPrefsStore = create<NotificationPrefsState>()(
  persist(
    set => ({
      ...DEFAULT_NOTIFICATION_TYPE_PREFS,
      softPromptAnswered: false,
      lastNotifiedDay: null,
      setTypeEnabled: (type, enabled) =>
        set(() => {
          const next: Partial<NotificationTypePrefs> = {};
          next[type] = enabled;
          return next;
        }),
      setSoftPromptAnswered: answered => set({softPromptAnswered: answered}),
      setLastNotifiedDay: day => set({lastNotifiedDay: day}),
    }),
    {
      name: NOTIFICATION_PREFS_STORAGE_KEY,
      storage: guardedJSONStorage(NOTIFICATION_PREFS_STORAGE_KEY),
      version: NOTIFICATION_PREFS_VERSION,
      // zustand calls this when a read starts (also for `persist.rehydrate()`),
      // and the function that it returns with `(state, undefined)` on success
      // or `(undefined, error)` on failure.
      onRehydrateStorage: () => {
        hydrationResult = 'pending';
        return (state, error) =>
          settleHydration(state !== undefined && error === undefined);
      },
    },
  ),
);

/**
 * Resolves `true` when the hydrating read succeeded, `false` when it failed or
 * did not finish within `timeoutMs`. A fresh install is a success (the read
 * resolves with no value).
 */
export function whenNotificationPrefsHydrated(
  timeoutMs = 5000,
): Promise<boolean> {
  if (hydrationResult !== 'pending') {
    return Promise.resolve(hydrationResult === 'ok');
  }
  return new Promise(resolve => {
    const waiter = (ok: boolean) => {
      clearTimeout(timer);
      resolve(ok);
    };
    const timer = setTimeout(() => {
      hydrationWaiters.delete(waiter);
      resolve(false);
    }, timeoutMs);
    hydrationWaiters.add(waiter);
  });
}

/**
 * The preferences, or `null` when the stored values could not be read. With
 * `null`, the caller posts nothing (see the note at the top of this file).
 */
export async function getHydratedNotificationPrefs(
  timeoutMs?: number,
): Promise<NotificationPrefsState | null> {
  const ok = await whenNotificationPrefsHydrated(timeoutMs);
  return ok ? useNotificationPrefsStore.getState() : null;
}
