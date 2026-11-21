// @ai-generated
// The store links of the app, from `config/branding` (never a literal).
//
// iOS: the App Store app (`itms-apps:`), then the web page.
// Android: the Play Store app (`market:`), then the web page.
import branding from '@/config/branding';
import type {UpdatePlatform} from './appUpdateCheck';

export interface StoreIds {
  /** The App Store numeric id (`branding.appStoreId`). */
  appStoreId?: string;
  /** The application ids (`branding.bundleId`). */
  bundleId: {ios: string; android: string};
}

function brandingStoreIds(): StoreIds {
  return {appStoreId: branding.appStoreId, bundleId: branding.bundleId};
}

/** The store URLs to try, in order. Empty when the ids are not set. */
export function getStoreLinks(
  platform: UpdatePlatform,
  ids: StoreIds = brandingStoreIds(),
): string[] {
  if (platform === 'ios') {
    const id = ids.appStoreId?.trim();
    if (!id || !/^\d+$/.test(id)) return [];
    return [
      `itms-apps://apps.apple.com/app/id${id}`,
      `https://apps.apple.com/app/id${id}`,
    ];
  }
  const pkg = ids.bundleId.android?.trim();
  if (!pkg) return [];
  const query = `id=${encodeURIComponent(pkg)}`;
  return [
    `market://details?${query}`,
    `https://play.google.com/store/apps/details?${query}`,
  ];
}
