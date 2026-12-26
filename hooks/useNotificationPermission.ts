// @ai-generated
import {useCallback, useEffect, useState} from 'react';
import {AppState} from 'react-native';
import {
  getNotificationPermission,
  type NotificationPermission,
} from '@/services/notifications/notificationPermission';

/**
 * This device's notification permission, read again whenever the app comes
 * back to the front (the person may have changed it in the phone's Settings).
 * `null` until the first read.
 */
export function useNotificationPermission(): {
  permission: NotificationPermission | null;
  refresh: () => Promise<NotificationPermission | null>;
} {
  const [permission, setPermission] = useState<NotificationPermission | null>(
    null,
  );
  const refresh = useCallback(async () => {
    try {
      const next = await getNotificationPermission();
      setPermission(next);
      return next;
    } catch {
      return null;
    }
  }, []);
  useEffect(() => {
    refresh();
    const subscription = AppState.addEventListener('change', state => {
      if (state === 'active') refresh();
    });
    return () => subscription.remove();
  }, [refresh]);
  return {permission, refresh};
}
