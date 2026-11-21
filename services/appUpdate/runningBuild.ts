// @ai-generated
// The build number of the running app: iOS `buildNumber` (CFBundleVersion),
// Android `versionCode`. Both come from the app config that the native build
// embeds (`expo-constants`), so a JS-only update does not change them.
import Constants from 'expo-constants';
import {Platform} from 'react-native';
import {parseBuildNumber, type UpdatePlatform} from './appUpdateCheck';

export function currentPlatform(): UpdatePlatform {
  return Platform.OS === 'ios' ? 'ios' : 'android';
}

/** The running build number, or `null` when the config does not have it. */
export function getRunningBuild(
  platform: UpdatePlatform = currentPlatform(),
): number | null {
  const config = Constants.expoConfig;
  return parseBuildNumber(
    platform === 'ios'
      ? config?.ios?.buildNumber
      : config?.android?.versionCode,
  );
}
