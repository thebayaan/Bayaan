import * as Notifications from 'expo-notifications';
import {Platform} from 'react-native';
import Constants from 'expo-constants';
import * as Device from 'expo-device';

/**
 * Returns this device's Expo push token, if notifications are already
 * allowed. It never asks for permission: Bayaan asks only when someone turns
 * a reminder on (services/notifications/notificationPermission.ts).
 * Nothing calls this yet; Bayaan sends no remote notifications.
 */
export async function registerForPushNotificationsAsync(): Promise<
  string | undefined
> {
  let token;

  // Check if the app is running on a physical device (not simulator/emulator)
  if (Device.isDevice) {
    const {status} = await Notifications.getPermissionsAsync();
    if (status !== 'granted') return undefined;

    // Get the token
    token = (
      await Notifications.getExpoPushTokenAsync({
        projectId: Constants.expoConfig?.extra?.eas?.projectId,
      })
    ).data;
  } else {
    console.log('Must use physical device for Push Notifications');
  }

  // Set up notification channels for Android
  if (Platform.OS === 'android') {
    Notifications.setNotificationChannelAsync('default', {
      name: 'default',
      importance: Notifications.AndroidImportance.MAX,
      vibrationPattern: [0, 250, 250, 250],
      lightColor: '#FF231F7C',
    });
  }

  return token;
}
