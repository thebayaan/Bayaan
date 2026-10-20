// @ai-generated
// Qariah (Sprint 48, S48.8): the foreground record of the announcement id,
// once for each process.
//
// `components/QariahRootEffects.tsx` calls `useForegroundAnnouncementRecord()`.
// Why there, and not in `qariahBootCompleted()` (`services/qariahBoot.ts`):
// - `bootApp()` also runs when the app starts without a user: a background
//   launch, or another root that boots first. A record there would store the
//   id before the background task can post, so the notice would never post.
// - The root effects mount in the same commit as the What's New onboarding,
//   so the last seen version is read before the user can close it (see
//   `readIsFreshInstall`).
//
// The read starts at the mount. The record waits for the first `active` app
// state, because an iOS background launch can mount the React tree too.
import {useEffect} from 'react';
import {AppState, type AppStateStatus} from 'react-native';
import {
  readIsFreshInstall,
  recordForegroundAnnouncement,
  type ForegroundAnnouncementResult,
} from './announcementStore';

/** The part of `AppState` that this module uses, so a test can pass a fake. */
export interface AppStateSource {
  currentState: AppStateStatus | null | undefined;
  addEventListener(
    type: 'change',
    listener: (state: AppStateStatus) => void,
  ): {remove(): void};
}

export interface ForegroundAnnouncementDeps {
  appState?: AppStateSource;
  readFreshInstall?: () => Promise<boolean>;
  record?: (isFreshInstall: boolean) => ForegroundAnnouncementResult;
  onResult?: (result: ForegroundAnnouncementResult) => void;
}

let started = false;

/**
 * Starts the foreground record. The first call in a process does the work;
 * each later call does nothing. Never throws.
 */
export function startForegroundAnnouncementRecord(
  deps: ForegroundAnnouncementDeps = {},
): void {
  if (started) return;
  started = true;
  try {
    const appState = deps.appState ?? AppState;
    const record =
      deps.record ??
      ((isFreshInstall: boolean) =>
        recordForegroundAnnouncement({isFreshInstall}));
    // Read now, before the user can close the onboarding (it writes the
    // last seen version). A failed read counts as a fresh install, as in
    // `readIsFreshInstall`: the id is recorded and nothing is announced.
    const read = deps.readFreshInstall ?? readIsFreshInstall;
    let freshInstall: Promise<boolean>;
    try {
      freshInstall = read().catch(() => true);
    } catch {
      freshInstall = Promise.resolve(true);
    }

    let ran = false;
    const run = (): void => {
      if (ran) return;
      ran = true;
      freshInstall
        .then(isFreshInstall => {
          const result = record(isFreshInstall);
          if (__DEV__) {
            console.log('[notifications] announcement (foreground):', result);
          }
          deps.onResult?.(result);
        })
        .catch(error => {
          if (__DEV__) {
            console.warn('[notifications] announcement record failed:', error);
          }
        });
    };

    if (appState.currentState === 'active') {
      run();
      return;
    }
    // The subscription lives until the first `active` state, also after an
    // unmount: the record is once for each process, not for each mount.
    const subscription = appState.addEventListener('change', state => {
      if (state !== 'active') return;
      subscription.remove();
      run();
    });
  } catch (error) {
    if (__DEV__) {
      console.warn('[notifications] announcement record failed:', error);
    }
  }
}

/** Records the announcement id when the user opens the app (see the file header). */
export function useForegroundAnnouncementRecord(): void {
  useEffect(() => {
    startForegroundAnnouncementRecord();
  }, []);
}
