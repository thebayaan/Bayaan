// @ai-generated
// Qariah (Sprint 55, owner decision 3Y): one local "Update available" notice
// for each recommended build.
//
// The background run (`backgroundTask.ts`) asks the update source
// (`branding.updateSource`) for the recommended build. When it is newer than
// the running build and this phone has not had the notice for that build, the
// run gives the catalog check one more `whats_new` candidate. So the "New
// features" toggle, the permission, the holdout and the daily limit apply, as
// for the announcement. A tap opens Listen, then the store
// (`{kind: 'app_update'}`, `tapRouter.ts`).
//
// MMKV (`qariah-notifications`) key `app_update_notified_build`: the last
// recommended build that got a notice. It is written only after the notice
// posted, so a run that did not post tries again later.
import type {UpdateSource} from '@/services/updateCheck';
import {notificationsStorage} from './catalogDiff';
import type {KeyValueStorage, NotificationCandidate} from './types';

export const APP_UPDATE_NOTIFIED_BUILD_KEY = 'app_update_notified_build';
const DEDUPE_PREFIX = 'app_update:';

/** The last notified build, `null` when none, `undefined` when unreadable. */
export function readNotifiedBuild(
  storage: KeyValueStorage = notificationsStorage,
): number | null | undefined {
  try {
    if (storage.isAvailable && !storage.isAvailable()) return undefined;
    const value = storage.getString(APP_UPDATE_NOTIFIED_BUILD_KEY);
    if (value === undefined || value === '') return null;
    const n = Number(value);
    return Number.isSafeInteger(n) ? n : null;
  } catch {
    return undefined;
  }
}

/** The notice of one recommended build. */
export function appUpdateCandidate(recommended: number): NotificationCandidate {
  return {
    type: 'whats_new',
    title: {key: 'qariah:notifications.appUpdate.title'},
    body: {key: 'qariah:notifications.appUpdate.body'},
    target: {kind: 'app_update'},
    dedupeKey: `${DEDUPE_PREFIX}${recommended}`,
    coveredKeys: [],
  };
}

/**
 * The candidate of this run, or `null`: no update, no recommended build, an
 * unreadable record (decide nothing), or a notice for this build (or a newer
 * one) already posted.
 */
export function appUpdateNoticeCandidate(
  result: {updateAvailable: boolean; recommended: number | null},
  storage: KeyValueStorage = notificationsStorage,
): NotificationCandidate | null {
  if (!result.updateAvailable || result.recommended === null) return null;
  const notified = readNotifiedBuild(storage);
  if (notified === undefined) return null;
  if (notified !== null && notified >= result.recommended) return null;
  return appUpdateCandidate(result.recommended);
}

/** Records the build after its notice posted. `true` when it wrote. */
export function recordPostedAppUpdate(
  candidate: NotificationCandidate | null,
  posted: NotificationCandidate | null | undefined,
  storage: KeyValueStorage = notificationsStorage,
): boolean {
  if (!candidate || !posted || posted.dedupeKey !== candidate.dedupeKey) {
    return false;
  }
  if (!candidate.dedupeKey.startsWith(DEDUPE_PREFIX)) return false;
  const build = candidate.dedupeKey.slice(DEDUPE_PREFIX.length);
  try {
    storage.set(APP_UPDATE_NOTIFIED_BUILD_KEY, build);
    return storage.getString(APP_UPDATE_NOTIFIED_BUILD_KEY) === build;
  } catch {
    return false;
  }
}

/** The recommended build of one platform in a source value, or `null`. */
export function recommendedBuildOf(
  info: unknown,
  platform: 'ios' | 'android',
): number | null {
  if (!info || typeof info !== 'object') return null;
  const entry = (info as Record<string, unknown>)[platform];
  if (!entry || typeof entry !== 'object') return null;
  const value = (entry as Record<string, unknown>).recommended;
  return typeof value === 'number' && Number.isInteger(value) && value > 0
    ? value
    : null;
}

/**
 * The candidate of the background run. It reads the source once, and lets
 * `checkForUpdate` (RFC-025, `services/updateCheck.ts`) decide with the same
 * rules as the card. Never throws: any failure gives `null`, and the catalog
 * check runs as before.
 */
export async function backgroundAppUpdateCandidate(deps: {
  source: UpdateSource | undefined;
  storage?: KeyValueStorage;
  platform?: 'ios' | 'android';
}): Promise<NotificationCandidate | null> {
  if (!deps.source) return null;
  try {
    const {checkForUpdate} =
      require('@/services/updateCheck') as typeof import('@/services/updateCheck');
    const platform =
      deps.platform ??
      ((require('react-native') as typeof import('react-native')).Platform
        .OS === 'ios'
        ? 'ios'
        : 'android');
    const info = await deps.source();
    const result = await checkForUpdate({
      source: async () => info,
      platform,
    });
    return appUpdateNoticeCandidate(
      {
        updateAvailable: result.updateAvailable,
        recommended: recommendedBuildOf(info, platform),
      },
      deps.storage,
    );
  } catch {
    return null;
  }
}
