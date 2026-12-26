// @ai-generated
import * as Notifications from 'expo-notifications';
import i18n from '@/i18n';
import {localAggregationStore} from '@/services/analytics/LocalAggregationStore';
import {
  reminderPreferences,
  type ReminderPreferences,
} from '@/store/remindersStore';
import {
  ensureReminderChannel,
  getNotificationPermission,
  REMINDER_CHANNEL_ID,
} from './notificationPermission';
import {
  planReminders,
  REMINDER_ID_PREFIX,
  type PlannedReminder,
  type ReminderKind,
} from './reminderPlan';

/** Read a page or listened to a surah today, on this device. */
export function hasReadToday(): boolean {
  const today = localAggregationStore.getDailyAggregate(
    localAggregationStore.getToday(),
  );
  return Boolean(today && (today.pagesRead > 0 || today.meaningfulListens > 0));
}

export function reminderChannelName(): string {
  return i18n.t('settings:reminders.channelName');
}

function reminderContent(kind: ReminderKind): {title: string; body: string} {
  return {
    title: i18n.t(`settings:reminders.notification.${kind}.title`),
    body: i18n.t(`settings:reminders.notification.${kind}.body`),
  };
}

/** What a scheduled reminder must match to be kept as it is. */
function fingerprint(reminder: PlannedReminder): string {
  const {title, body} = reminderContent(reminder.kind);
  return JSON.stringify([reminder.date.getTime(), title, body]);
}

interface SchedulerDeps {
  now: () => Date;
  readToday: () => boolean;
  preferences: () => ReminderPreferences;
}

const defaultDeps: SchedulerDeps = {
  now: () => new Date(),
  readToday: hasReadToday,
  preferences: () => reminderPreferences(),
};

let running: Promise<void> | null = null;
let again = false;

/**
 * Makes the scheduled reminders match the choices. Never asks for
 * permission: without it, Bayaan's reminders are cleared and nothing is
 * scheduled. Calls overlapping a run coalesce into one more run.
 */
export function syncReminders(
  deps: SchedulerDeps = defaultDeps,
): Promise<void> {
  if (running) {
    again = true;
    return running;
  }
  running = (async () => {
    try {
      do {
        again = false;
        await syncOnce(deps);
      } while (again);
    } finally {
      running = null;
    }
  })();
  return running;
}

async function syncOnce(deps: SchedulerDeps): Promise<void> {
  const permission = await getNotificationPermission();
  const wanted =
    permission === 'granted'
      ? planReminders(deps.preferences(), deps.now(), deps.readToday())
      : [];
  const scheduled = (
    await Notifications.getAllScheduledNotificationsAsync()
  ).filter(request => request.identifier.startsWith(REMINDER_ID_PREFIX));

  const wantedById = new Map(wanted.map(item => [item.identifier, item]));
  const kept = new Set<string>();
  for (const request of scheduled) {
    const item = wantedById.get(request.identifier);
    if (item && request.content.data?.fingerprint === fingerprint(item)) {
      kept.add(item.identifier);
      continue;
    }
    await Notifications.cancelScheduledNotificationAsync(request.identifier);
  }
  if (!wanted.length) return;

  await ensureReminderChannel(reminderChannelName());
  for (const item of wanted) {
    if (kept.has(item.identifier)) continue;
    await Notifications.scheduleNotificationAsync({
      identifier: item.identifier,
      content: {
        ...reminderContent(item.kind),
        sound: 'default',
        data: {reminder: item.kind, fingerprint: fingerprint(item)},
      },
      trigger: {
        type: Notifications.SchedulableTriggerInputTypes.DATE,
        date: item.date,
        channelId: REMINDER_CHANNEL_ID,
      },
    });
  }
}
