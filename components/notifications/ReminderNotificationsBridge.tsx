// @ai-generated
import {useEffect} from 'react';
import {AppState} from 'react-native';
import * as Notifications from 'expo-notifications';
import {useRouter} from 'expo-router';
import {isFeatureEnabled} from '@/config/featureFlags';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {
  isReminderKind,
  type ReminderKind,
} from '@/services/notifications/reminderPlan';
import {syncReminders} from '@/services/notifications/reminderScheduler';
import {useRemindersStore} from '@/store/remindersStore';
import {runAfterInteractions} from '@/utils/afterInteractions';
import {editionParams} from '@/utils/pageEditionParams';

const SURAH_AL_KAHF = 18;

function reminderOf(
  response: Notifications.NotificationResponse | null,
): ReminderKind | null {
  const kind = response?.notification.request.content.data?.reminder;
  return isReminderKind(kind) ? kind : null;
}

function sync(): void {
  // Before the saved choices load, the store holds the defaults (all off),
  // which would cancel every reminder.
  if (!useRemindersStore.persist.hasHydrated()) return;
  syncReminders().catch(error => {
    console.warn('[Reminders] scheduling failed', error);
  });
}

/**
 * Keeps scheduled reminders in step with the choices, and opens the reader
 * when one is tapped. Mounted once at the app root.
 *
 * Re-plans when the choices change (here or from another device through
 * settings sync), when the app comes to the front (the permission or the
 * time zone may have changed) and when it goes to the back (so a day just
 * read loses its reminder).
 */
export function ReminderNotificationsBridge(): null {
  const router = useRouter();

  useEffect(() => {
    if (!isFeatureEnabled('readingReminders')) return;
    // A reminder that arrives while Bayaan is open isn't shown: the person
    // is already here.
    Notifications.setNotificationHandler({
      handleNotification: async notification => {
        const isReminder = reminderOf({
          notification,
        } as Notifications.NotificationResponse);
        return {
          shouldShowBanner: !isReminder,
          shouldShowList: !isReminder,
          shouldPlaySound: !isReminder,
          shouldSetBadge: false,
        };
      },
    });

    const persist = useRemindersStore.persist;
    const unsubscribeHydration = persist.hasHydrated()
      ? (sync(), () => undefined)
      : persist.onFinishHydration(sync);
    const unsubscribeStore = useRemindersStore.subscribe((state, previous) => {
      if (
        state.dailyEnabled !== previous.dailyEnabled ||
        state.dailyMinutes !== previous.dailyMinutes ||
        state.kahfEnabled !== previous.kahfEnabled ||
        state.kahfMinutes !== previous.kahfMinutes
      ) {
        sync();
      }
    });
    const appState = AppState.addEventListener('change', state => {
      if (state === 'active' || state === 'background') sync();
    });
    return () => {
      unsubscribeHydration();
      unsubscribeStore();
      appState.remove();
    };
  }, []);

  useEffect(() => {
    if (!isFeatureEnabled('readingReminders')) return;
    const handled = new Set<string>();
    const open = (response: Notifications.NotificationResponse | null) => {
      const kind = reminderOf(response);
      if (!kind || !response) return;
      if (response.actionIdentifier !== Notifications.DEFAULT_ACTION_IDENTIFIER)
        return;
      const id = response.notification.request.identifier;
      if (handled.has(id)) return;
      handled.add(id);
      Notifications.clearLastNotificationResponse();
      const page = mushafSessionStore.getLastReadPage();
      const params =
        kind === 'kahf'
          ? {surah: String(SURAH_AL_KAHF)}
          : page
            ? {
                page: String(page),
                ...editionParams(mushafSessionStore.getLastReadEdition()),
              }
            : {surah: '1'};
      // On a cold start, let the root stack mount first.
      runAfterInteractions(() => router.push({pathname: '/mushaf', params}));
    };
    // The tap that launched the app, then taps while it runs.
    open(Notifications.getLastNotificationResponse());
    const subscription =
      Notifications.addNotificationResponseReceivedListener(open);
    return () => subscription.remove();
  }, [router]);

  return null;
}
