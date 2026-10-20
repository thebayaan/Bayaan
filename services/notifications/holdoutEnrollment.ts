// @ai-generated
// Qariah (Sprint 48, S48.6, Task 16): the notifications holdout arm is
// decided once, then kept.
//
// The rule (controller decision 2026-10-20, `planning/sprint-48-tasks.md`,
// Task 17 notes):
// - Analytics consent OFF: the arm is `notify` and the user is NOT in the
//   experiment (enrollment `unenrolled`). The user gets notifications, and
//   nothing measures them.
// - Consent ON: the PostHog flag `local_notifications_holdout` (id 976784;
//   variants `holdout` 15%, `notify` 85%) gives the arm, once the flags load.
// - A build without analytics (no PostHog key, or
//   `EXPO_PUBLIC_ANALYTICS_ENABLED=false`) counts as consent OFF: no flag can
//   load and nothing can measure the arm. (Production builds always have a
//   key; the agent test builds do not.)
// - Until the arm is known, the user counts as the holdout
//   (`isNotificationsHoldout()`): no notice, no permission card, no
//   Notifications page.
//
// Only the two variant values decide. Any other flag value (`false`, a
// missing flag, no response yet) leaves the arm unknown, so the next flag
// response can decide. To end the experiment, roll `notify` out to 100%; do
// not turn the flag off (an unknown arm is the holdout).
//
// The arm is written once (MMKV id `qariah-notifications`, keys `holdout_arm`
// and `holdout_enrollment`) and never changes after: a later consent change
// does not roll it again. The super property `notif_holdout` (`holdout`,
// `notify` or `unenrolled`) marks each later event with it.
import {useAnalyticsConsentStore} from '@/store/analyticsConsentStore';
import {notificationsStorage} from './catalogDiff';
import {
  NOTIFICATIONS_HOLDOUT_ARM_KEY,
  readNotificationsHoldoutArm,
  type NotificationsHoldoutArm,
} from './holdout';
import type {KeyValueStorage} from './types';

export const NOTIFICATIONS_HOLDOUT_FLAG = 'local_notifications_holdout';
/** MMKV (`qariah-notifications`): `'flag'` or `'unenrolled'`. */
export const NOTIFICATIONS_HOLDOUT_ENROLLMENT_KEY = 'holdout_enrollment';
export const NOTIF_HOLDOUT_SUPER_PROPERTY = 'notif_holdout';

/** `flag`: the PostHog flag gave the arm. `unenrolled`: not in the experiment. */
export type HoldoutEnrollment = 'flag' | 'unenrolled';

/** The value of the `notif_holdout` super property. */
export type NotifHoldoutValue = 'holdout' | 'notify' | 'unenrolled';

export interface HoldoutAssignment {
  arm: NotificationsHoldoutArm;
  enrollment: HoldoutEnrollment;
}

/** The analytics consent: `unknown` until the stored choice is read. */
export type ConsentState = 'unknown' | 'granted' | 'denied';

export interface HoldoutDecisionInput {
  consent: ConsentState;
  /** The build has PostHog (an API key, no env kill switch) and a client. */
  analyticsAvailable: boolean;
  /** `getFeatureFlag(NOTIFICATIONS_HOLDOUT_FLAG)`; read only with consent ON. */
  flagValue: unknown;
}

/** The arm for these facts, or `null` while it is not known yet (see the file header). */
export function decideHoldoutAssignment(
  input: HoldoutDecisionInput,
): HoldoutAssignment | null {
  if (input.consent === 'unknown') return null;
  if (input.consent === 'denied' || !input.analyticsAvailable) {
    return {arm: 'notify', enrollment: 'unenrolled'};
  }
  if (input.flagValue === 'holdout') {
    return {arm: 'holdout', enrollment: 'flag'};
  }
  if (input.flagValue === 'notify') return {arm: 'notify', enrollment: 'flag'};
  return null;
}

/** The value of `notif_holdout` for an arm. */
export function notifHoldoutValue(
  assignment: HoldoutAssignment,
): NotifHoldoutValue {
  if (assignment.arm === 'holdout') return 'holdout';
  return assignment.enrollment === 'unenrolled' ? 'unenrolled' : 'notify';
}

/** The written arm, or `null` when there is none (or MMKV cannot read it). */
export function readHoldoutAssignment(
  storage: KeyValueStorage = notificationsStorage,
): HoldoutAssignment | null {
  const arm = readNotificationsHoldoutArm(storage);
  if (!arm) return null;
  let enrollment: string | undefined;
  try {
    enrollment = storage.getString(NOTIFICATIONS_HOLDOUT_ENROLLMENT_KEY);
  } catch {
    enrollment = undefined;
  }
  // The holdout comes only from the flag. A `notify` arm without a readable
  // enrollment (a DEV build that wrote the arm by hand) counts as the flag's.
  return {
    arm,
    enrollment:
      arm === 'notify' && enrollment === 'unenrolled' ? 'unenrolled' : 'flag',
  };
}

/**
 * Writes the arm. The enrollment goes first and the arm last: the arm is the
 * value that the rest of the app reads. `true` only when a read-back gives
 * the written arm.
 */
export function writeHoldoutAssignment(
  assignment: HoldoutAssignment,
  storage: KeyValueStorage = notificationsStorage,
): boolean {
  try {
    if (storage.isAvailable && !storage.isAvailable()) return false;
    storage.set(NOTIFICATIONS_HOLDOUT_ENROLLMENT_KEY, assignment.enrollment);
    storage.set(NOTIFICATIONS_HOLDOUT_ARM_KEY, assignment.arm);
    return storage.getString(NOTIFICATIONS_HOLDOUT_ARM_KEY) === assignment.arm;
  } catch {
    return false;
  }
}

/** The part of the PostHog client that the enrollment uses. */
export interface HoldoutFlagClient {
  getFeatureFlag(key: string): unknown;
  /** Calls `callback` after each flag response; returns the unsubscribe. */
  onFeatureFlags(callback: (flags: unknown) => void): () => void;
  register(properties: Record<string, string>): unknown;
}

/** The analytics consent, injected (the tests use a fake). */
export interface ConsentSource {
  read(): ConsentState;
  /** Calls `listener` when the consent or its read state can have changed. */
  subscribe(listener: () => void): () => void;
}

/** The app's consent: the persisted store of Settings → Privacy. */
export const analyticsConsentSource: ConsentSource = {
  read: () => {
    const persist = useAnalyticsConsentStore.persist;
    if (!persist.hasHydrated()) return 'unknown';
    return useAnalyticsConsentStore.getState().analyticsEnabled
      ? 'granted'
      : 'denied';
  },
  subscribe: listener => {
    const unsubscribeState = useAnalyticsConsentStore.subscribe(() =>
      listener(),
    );
    const unsubscribeHydration =
      useAnalyticsConsentStore.persist.onFinishHydration(() => listener());
    return () => {
      unsubscribeState();
      unsubscribeHydration();
    };
  },
};

/**
 * `true` when this build sends analytics at all: a PostHog API key and no
 * env kill switch (the same two checks as `qariahPostHogClient.ts` and
 * `AnalyticsService.ts`).
 */
export function isAnalyticsAvailableInBuild(): boolean {
  return (
    !!process.env.EXPO_PUBLIC_POSTHOG_API_KEY &&
    process.env.EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false'
  );
}

export interface HoldoutEnrollmentDeps {
  /** The PostHog client, or `null` when there is none. */
  client: HoldoutFlagClient | null;
  /** Default: `isAnalyticsAvailableInBuild()`. */
  analyticsAvailable?: boolean;
  /** Default: `analyticsConsentSource`. */
  consent?: ConsentSource;
  /** Default: `notificationsStorage`. */
  storage?: KeyValueStorage;
  /**
   * Called once when the arm is known: at once for a written arm
   * (`isNew: false`), or when this start writes it (`isNew: true`).
   */
  onAssigned?: (assignment: HoldoutAssignment, isNew: boolean) => void;
}

/**
 * Starts the enrollment (see the file header). A written arm only sets the
 * super property. Else it decides at once and after each consent change and
 * flag response, until the arm is written. Returns the stop function. Never
 * throws.
 */
export function startHoldoutEnrollment(
  deps: HoldoutEnrollmentDeps,
): () => void {
  const storage = deps.storage ?? notificationsStorage;
  const consent = deps.consent ?? analyticsConsentSource;
  const analyticsAvailable =
    (deps.analyticsAvailable ?? isAnalyticsAvailableInBuild()) &&
    deps.client !== null;

  const setSuperProperty = (assignment: HoldoutAssignment): void => {
    try {
      const result = deps.client?.register({
        [NOTIF_HOLDOUT_SUPER_PROPERTY]: notifHoldoutValue(assignment),
      });
      void Promise.resolve(result).catch(() => undefined);
    } catch {
      // A super property must not break the enrollment.
    }
  };
  const announce = (assignment: HoldoutAssignment, isNew: boolean): void => {
    setSuperProperty(assignment);
    try {
      deps.onAssigned?.(assignment, isNew);
    } catch {
      // The caller's work must not break the enrollment.
    }
  };

  const stored = readHoldoutAssignment(storage);
  if (stored) {
    announce(stored, false);
    return () => undefined;
  }

  let done = false;
  const unsubscribers: (() => void)[] = [];
  const stop = (): void => {
    done = true;
    unsubscribers.splice(0).forEach(unsubscribe => {
      try {
        unsubscribe();
      } catch {
        // Best effort.
      }
    });
  };

  const evaluate = (): void => {
    if (done) return;
    try {
      const consentState = consent.read();
      let flagValue: unknown;
      // Read the flag only with consent: a read sends the exposure event.
      if (consentState === 'granted' && analyticsAvailable && deps.client) {
        try {
          flagValue = deps.client.getFeatureFlag(NOTIFICATIONS_HOLDOUT_FLAG);
        } catch {
          flagValue = undefined;
        }
      }
      const decision = decideHoldoutAssignment({
        consent: consentState,
        analyticsAvailable,
        flagValue,
      });
      if (!decision) return;
      // Another root of this process can have written it meanwhile.
      const existing = readHoldoutAssignment(storage);
      if (existing) {
        stop();
        announce(existing, false);
        return;
      }
      // Not stored: the arm stays unknown (the holdout); try again on the
      // next event.
      if (!writeHoldoutAssignment(decision, storage)) return;
      stop();
      announce(decision, true);
    } catch {
      // Try again on the next event.
    }
  };

  try {
    unsubscribers.push(consent.subscribe(evaluate));
    if (deps.client && analyticsAvailable) {
      unsubscribers.push(deps.client.onFeatureFlags(() => evaluate()));
    }
  } catch {
    // Without the subscriptions, the evaluation below is the only one.
  }
  evaluate();
  return stop;
}
