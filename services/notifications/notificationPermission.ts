// @ai-generated
import {Linking, Platform} from 'react-native';
import * as Notifications from 'expo-notifications';

/**
 * Whether this device lets Bayaan show notifications.
 *
 * - `granted`: allowed.
 * - `undetermined`: never asked (or Android below 13, before the channel
 *   exists); asking shows the system prompt.
 * - `blocked`: refused, and the system won't ask again. Only the phone's
 *   Settings can turn them back on.
 */
export type NotificationPermission = 'granted' | 'undetermined' | 'blocked';

/** Android's channel for reminders, shown by that name in system settings. */
export const REMINDER_CHANNEL_ID = 'reminders';

function toPermission(
  response: Notifications.NotificationPermissionsStatus,
): NotificationPermission {
  if (response.granted) return 'granted';
  const iosStatus = response.ios?.status;
  if (
    iosStatus === Notifications.IosAuthorizationStatus.PROVISIONAL ||
    iosStatus === Notifications.IosAuthorizationStatus.EPHEMERAL
  ) {
    return 'granted';
  }
  if (response.status === 'undetermined' || response.canAskAgain) {
    return 'undetermined';
  }
  return 'blocked';
}

export async function getNotificationPermission(): Promise<NotificationPermission> {
  return toPermission(await Notifications.getPermissionsAsync());
}

let channelReady: Promise<void> | null = null;

/**
 * Android 13+ shows the permission prompt only once a channel exists, and
 * reminders post to their own channel so people can silence them alone.
 */
export function ensureReminderChannel(name: string): Promise<void> {
  if (Platform.OS !== 'android') return Promise.resolve();
  channelReady ??= Notifications.setNotificationChannelAsync(
    REMINDER_CHANNEL_ID,
    {
      name,
      importance: Notifications.AndroidImportance.DEFAULT,
      showBadge: false,
    },
  )
    .then(() => undefined)
    .catch(error => {
      channelReady = null;
      throw error;
    });
  return channelReady;
}

/**
 * Asks for permission. Call this only from a person's action that turns a
 * reminder on (Settings or onboarding), never on launch or from sync.
 */
export async function requestNotificationPermission(
  channelName: string,
): Promise<NotificationPermission> {
  await ensureReminderChannel(channelName);
  const current = await Notifications.getPermissionsAsync();
  if (toPermission(current) !== 'undetermined') return toPermission(current);
  return toPermission(
    await Notifications.requestPermissionsAsync({
      ios: {allowAlert: true, allowSound: true, allowBadge: false},
    }),
  );
}

export function openNotificationSettings(): Promise<void> {
  return Linking.openSettings();
}
