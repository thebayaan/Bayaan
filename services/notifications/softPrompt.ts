// @ai-generated
// Qariah (Sprint 48, S48.6, Task 16): the iOS card that asks before the
// system notification dialog (`components/notifications/NotificationSoftPrompt.tsx`).
//
// It shows after a completed play (`playbackEvents.ts`) when each of these
// holds (`shouldShowSoftPrompt`):
// - iOS. Android 13+ asks at the first launch (`ExpoAudioProvider`), so
//   nothing more there.
// - The user is not in the holdout (`isNotificationsHoldout()`).
// - The system can still ask: the permission is `undetermined`.
// - The card got no answer before (`softPromptAnswered`, read from the store
//   only after a successful read).
// It shows at most once in a process. A completion while the app is in the
// background shows the card when the app is active again.
//
// "Allow" shows the system dialog (`requestPermissionsAsync`, no badge); a
// grant syncs the native state (`notificationsSync.ts`: the background task
// and the Al-Kahf reminder). "Not now" asks nothing. Each answer sets
// `softPromptAnswered`, so the card does not come back by itself; the
// Notifications page can still ask.
import {AppState, Platform} from 'react-native';
import {create} from 'zustand';
import {isNotificationsHoldout} from './holdout';
import {onPlaybackCompleted} from './playbackEvents';
import {
  getHydratedNotificationPrefs,
  useNotificationPrefsStore,
} from './prefsStore';
import {
  notificationPermissionAction,
  type NotificationPermissionSnapshot,
} from './permissionAction';

/** The iOS options of the request (GATE 1: no badge), as the Notifications page. */
export const IOS_PERMISSION_REQUEST = {
  ios: {allowAlert: true, allowSound: true, allowBadge: false},
} as const;

export interface SoftPromptConditions {
  platform: string;
  holdout: boolean;
  /** `null`: the toggles could not be read. */
  softPromptAnswered: boolean | null;
  /** `null`: the permission could not be read. */
  permission: NotificationPermissionSnapshot | null;
}

/** `true` when the card may show (see the file header). */
export function shouldShowSoftPrompt(input: SoftPromptConditions): boolean {
  if (input.platform !== 'ios') return false;
  if (input.holdout) return false;
  if (input.softPromptAnswered !== false) return false;
  if (!input.permission) return false;
  return (
    input.permission.status === 'undetermined' &&
    notificationPermissionAction(input.permission) === 'ask'
  );
}

/** The visibility of the card (not persisted). */
export const useSoftPromptStore = create<{visible: boolean}>(() => ({
  visible: false,
}));

export type SoftPromptAnswer = 'allow' | 'not_now';

/** The native and store parts, injected in the tests. */
export interface SoftPromptDeps {
  platform?: () => string;
  isHoldout?: () => boolean;
  readAnswered?: () => Promise<boolean | null>;
  getPermission?: () => Promise<NotificationPermissionSnapshot>;
  requestPermission?: () => Promise<NotificationPermissionSnapshot>;
  setAnswered?: () => void;
  /** After a grant. Default: `syncNotifications('permission_granted')`. */
  onGranted?: () => Promise<unknown>;
  isAppActive?: () => boolean;
  /** Calls `listener` when the app is active again. Returns the unsubscribe. */
  onAppActive?: (listener: () => void) => () => void;
  subscribeCompleted?: (listener: () => void) => () => void;
  /** The card showed. Default: `notification_permission_prompted`. */
  onPrompted?: () => void;
  /** The answer and the permission after it. Default: `notification_permission_result`. */
  onResult?: (
    answer: SoftPromptAnswer,
    permission: NotificationPermissionSnapshot | null,
  ) => void;
}

function notificationsModule(): typeof import('expo-notifications') {
  return require('expo-notifications') as typeof import('expo-notifications');
}

function analyticsModule(): typeof import('./notificationAnalytics') {
  return require('./notificationAnalytics') as typeof import('./notificationAnalytics');
}

const defaults: Required<SoftPromptDeps> = {
  platform: () => Platform.OS,
  isHoldout: () => isNotificationsHoldout(),
  readAnswered: async () => {
    const prefs = await getHydratedNotificationPrefs();
    return prefs ? prefs.softPromptAnswered : null;
  },
  getPermission: () => notificationsModule().getPermissionsAsync(),
  requestPermission: () =>
    notificationsModule().requestPermissionsAsync(IOS_PERMISSION_REQUEST),
  setAnswered: () =>
    useNotificationPrefsStore.getState().setSoftPromptAnswered(true),
  onGranted: () => {
    const {syncNotifications} =
      require('./notificationsSync') as typeof import('./notificationsSync');
    return syncNotifications('permission_granted');
  },
  isAppActive: () => AppState.currentState === 'active',
  onAppActive: listener => {
    const subscription = AppState.addEventListener('change', state => {
      if (state === 'active') listener();
    });
    return () => subscription.remove();
  },
  subscribeCompleted: onPlaybackCompleted,
  onPrompted: () => {
    void analyticsModule().trackPermissionPrompted('soft_prompt');
  },
  onResult: (answer, permission) => {
    void analyticsModule().trackPermissionResult(
      'soft_prompt',
      answer,
      permission,
    );
  },
};

const state: {
  deps: Required<SoftPromptDeps>;
  shown: boolean;
  checking: boolean;
  stop: (() => void) | null;
} = {deps: defaults, shown: false, checking: false, stop: null};

function show(): void {
  if (state.shown) return;
  state.shown = true;
  useSoftPromptStore.setState({visible: true});
  try {
    state.deps.onPrompted();
  } catch {
    // Analytics must not break the card.
  }
}

/** A completed play: show the card when the conditions hold. Never throws. */
export async function maybeShowSoftPrompt(): Promise<boolean> {
  const deps = state.deps;
  if (state.shown || state.checking) return false;
  if (deps.platform() !== 'ios') return false;
  state.checking = true;
  try {
    if (deps.isHoldout()) return false;
    const softPromptAnswered = await deps.readAnswered();
    if (softPromptAnswered !== false) return false;
    let permission: NotificationPermissionSnapshot | null;
    try {
      permission = await deps.getPermission();
    } catch {
      permission = null;
    }
    if (
      !shouldShowSoftPrompt({
        platform: deps.platform(),
        holdout: false,
        softPromptAnswered,
        permission,
      })
    ) {
      // An answered system dialog never asks again: stop checking.
      if (permission && permission.status !== 'undetermined') {
        state.shown = true;
      }
      return false;
    }
    if (deps.isAppActive()) {
      show();
    } else {
      const unsubscribe = deps.onAppActive(() => {
        unsubscribe();
        show();
      });
    }
    return true;
  } catch {
    return false;
  } finally {
    state.checking = false;
  }
}

/** The answer of the card (see the file header). Never throws. */
export async function answerSoftPrompt(
  answer: SoftPromptAnswer,
): Promise<NotificationPermissionSnapshot | null> {
  const deps = state.deps;
  useSoftPromptStore.setState({visible: false});
  try {
    deps.setAnswered();
  } catch {
    // The card does not show again in this process (`shown`).
  }
  let permission: NotificationPermissionSnapshot | null = null;
  if (answer === 'allow') {
    try {
      permission = await deps.requestPermission();
    } catch (error) {
      if (__DEV__) {
        console.warn('[notifications] permission request failed', error);
      }
    }
    if (permission?.granted || permission?.status === 'granted') {
      try {
        await deps.onGranted();
      } catch {
        // The next boot syncs.
      }
    }
  }
  try {
    deps.onResult(answer, permission);
  } catch {
    // Analytics must not break the card.
  }
  return permission;
}

/**
 * Starts listening for completed plays, once in a process (the card's
 * mount). Nothing on Android. Returns the stop function.
 */
export function startSoftPrompt(deps: SoftPromptDeps = {}): () => void {
  if (state.stop) return state.stop;
  state.deps = {...defaults, ...deps};
  if (state.deps.platform() !== 'ios') return () => undefined;
  const unsubscribe = state.deps.subscribeCompleted(() => {
    void maybeShowSoftPrompt();
  });
  const stop = (): void => {
    unsubscribe();
    state.stop = null;
  };
  state.stop = stop;
  return stop;
}

/** Tests only. */
export function __resetSoftPromptForTests(): void {
  state.stop?.();
  state.stop = null;
  state.shown = false;
  state.checking = false;
  state.deps = defaults;
  useSoftPromptStore.setState({visible: false});
}
