// @ai-generated
// Qariah (Sprint 48, S48.6, Task 16): the root hook of the local
// notifications. `components/QariahRootEffects.tsx` calls it once, inside
// `PostHogProvider` and the router.
//
// - The holdout enrollment (`holdoutEnrollment.ts`): the arm is decided as
//   soon as the consent and the flags allow, so the Settings row (which reads
//   the arm on focus) and the next boot step see it.
import {useEffect} from 'react';
import {usePostHog} from 'posthog-react-native';
import {onNotificationsHoldoutAssigned} from './backgroundTask';
import {
  startHoldoutEnrollment,
  type HoldoutAssignment,
  type HoldoutFlagClient,
} from './holdoutEnrollment';

/** The arm is known: log it in DEV; a new arm syncs the native state. */
export function handleHoldoutAssigned(
  assignment: HoldoutAssignment,
  isNew: boolean,
): void {
  if (__DEV__) {
    console.log(
      `[notifications] holdout arm: ${assignment.arm} (${assignment.enrollment})` +
        (isNew ? ', written now' : ', stored'),
    );
  }
  if (isNew) onNotificationsHoldoutAssigned(assignment.arm);
}

/** The root hook (see the file header). */
export function useQariahNotifications(): void {
  const posthog = usePostHog();
  useEffect(() => {
    const client = (posthog ?? null) as HoldoutFlagClient | null;
    return startHoldoutEnrollment({client, onAssigned: handleHoldoutAssigned});
  }, [posthog]);
}
