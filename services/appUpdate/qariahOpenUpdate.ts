// @ai-generated
// Qariah (Sprint 55): `branding.openUpdate` (RFC-025).
//
// Android: Google Play's flexible in-app update (`expo-in-app-updates`). The
// download runs while the person uses the app, and the module installs it
// when the download is complete. Resolves `true` only when the sheet started;
// `false` (Play has no update for this person, no Play services, iOS, or any
// failure) lets `openStoreForUpdate()` open the store page.
//
// The native module is required on first use, so this file is not on the
// cold-start path.
import {Platform} from 'react-native';

interface InAppUpdatesModule {
  checkForUpdate: () => Promise<{
    updateAvailable: boolean;
    flexibleAllowed?: boolean;
  }>;
  startUpdate: (isImmediate?: boolean) => Promise<boolean>;
}

export interface QariahOpenUpdateDeps {
  os?: string;
  /** The in-app update module, or `null` when it is not in the build. */
  load?: () => InAppUpdatesModule | null;
}

function loadInAppUpdates(): InAppUpdatesModule | null {
  try {
    return require('expo-in-app-updates') as InAppUpdatesModule;
  } catch {
    return null;
  }
}

export async function qariahOpenUpdate(
  deps: QariahOpenUpdateDeps = {},
): Promise<boolean> {
  if ((deps.os ?? Platform.OS) !== 'android') return false;
  const module = (deps.load ?? loadInAppUpdates)();
  if (!module) return false;
  try {
    const info = await module.checkForUpdate();
    if (!info.updateAvailable || info.flexibleAllowed === false) return false;
    return (await module.startUpdate(false)) === true;
  } catch {
    return false;
  }
}
