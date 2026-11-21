// @ai-generated
// Opens the update for the person.
//
// Android: Google Play's in-app update sheet (a flexible update: the download
// runs while the person uses the app, and `expo-in-app-updates` installs it
// when the download is complete). When Play has no update for this person, or
// the sheet does not start, the Play Store page opens (`market:`, then the web
// page).
// iOS: the App Store page (`itms-apps:`, then the web page).
//
// Never throws. The native module is required lazily, so this file is not on
// the cold-start path and a build without the module still opens the store.
import {Linking, Platform} from 'react-native';
import type {UpdatePlatform} from './appUpdateCheck';
import {getStoreLinks, type StoreIds} from './storeLinks';

/** What opened: the in-app update sheet, a store page, or nothing. */
export type OpenStoreUpdateResult = 'in_app' | 'store' | 'failed';

interface InAppUpdatesModule {
  checkForUpdate: () => Promise<{
    updateAvailable: boolean;
    flexibleAllowed?: boolean;
  }>;
  startUpdate: (isImmediate?: boolean) => Promise<boolean>;
}

export interface OpenStoreUpdateDeps {
  platform?: UpdatePlatform;
  storeIds?: StoreIds;
  openURL?: (url: string) => Promise<unknown>;
  /** The Android in-app update module, or `null` when it is not in the build. */
  inAppUpdates?: () => InAppUpdatesModule | null;
}

function loadInAppUpdates(): InAppUpdatesModule | null {
  try {
    return require('expo-in-app-updates') as InAppUpdatesModule;
  } catch {
    return null;
  }
}

async function startFlexibleUpdate(
  module: InAppUpdatesModule | null,
): Promise<boolean> {
  if (!module) return false;
  try {
    const info = await module.checkForUpdate();
    if (!info.updateAvailable || info.flexibleAllowed === false) return false;
    return await module.startUpdate(false);
  } catch {
    return false;
  }
}

export async function openStoreUpdate(
  deps: OpenStoreUpdateDeps = {},
): Promise<OpenStoreUpdateResult> {
  const platform = deps.platform ?? (Platform.OS === 'ios' ? 'ios' : 'android');
  if (platform === 'android') {
    const module = (deps.inAppUpdates ?? loadInAppUpdates)();
    if (await startFlexibleUpdate(module)) return 'in_app';
  }
  const openURL = deps.openURL ?? ((url: string) => Linking.openURL(url));
  for (const url of getStoreLinks(platform, deps.storeIds)) {
    try {
      await openURL(url);
      return 'store';
    } catch {
      // Try the next link (no store app: the web page).
    }
  }
  return 'failed';
}
