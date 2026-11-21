// @ai-generated
// The generic "update available" check.
//
// A fork (or Bayaan) gives an `UpdateSource` through `branding.updateSource`.
// The source returns the recommended build number for each platform. The check
// compares it with the build number of the running app, and returns whether an
// update is available and the store URL to open.
//
// The check never blocks the app and never throws: a source that throws,
// returns `null`, or returns a value of the wrong shape gives "no update".
// There is no "required" mode: the result only drives a card that a person can
// close, and one local notification.
import {getStoreLinks, type StoreIds} from './storeLinks';

export type UpdatePlatform = 'ios' | 'android';

/** The recommended build of one platform. `null`: no recommendation. */
export interface PlatformUpdateInfo {
  recommended: number | null;
}

/** The value of an `UpdateSource`. A platform that is absent has no recommendation. */
export interface UpdateManifest {
  ios?: PlatformUpdateInfo;
  android?: PlatformUpdateInfo;
}

/** Gives the update manifest, or `null` when it is not known. */
export type UpdateSource = () => Promise<UpdateManifest | null>;

export interface AppUpdateResult {
  updateAvailable: boolean;
  /** The first store URL to open (`getStoreLinks`), or `null` when the store ids are not set. */
  storeUrl: string | null;
  /** The recommended build of this platform, or `null`. */
  recommended: number | null;
}

export interface CheckAppUpdateOptions {
  platform: UpdatePlatform;
  /** The build number of the running app (iOS `CFBundleVersion`, Android `versionCode`). */
  currentBuild: number | null;
  /** Default: the store ids of `config/branding`. */
  storeIds?: StoreIds;
}

const NO_UPDATE: Omit<AppUpdateResult, 'storeUrl'> = {
  updateAvailable: false,
  recommended: null,
};

/** A positive integer build number, or `null`. */
export function parseBuildNumber(value: unknown): number | null {
  const n =
    typeof value === 'number'
      ? value
      : typeof value === 'string' && /^\d+$/.test(value.trim())
        ? Number(value.trim())
        : NaN;
  return Number.isSafeInteger(n) && n > 0 ? n : null;
}

/**
 * Reads an update manifest from an unknown value (for example the `update`
 * field of a JSON file). Keeps only the platforms with a valid shape.
 * Returns `null` when the value is not an object.
 */
export function parseUpdateManifest(raw: unknown): UpdateManifest | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const manifest: UpdateManifest = {};
  for (const platform of ['ios', 'android'] as const) {
    const entry = (raw as Record<string, unknown>)[platform];
    if (!entry || typeof entry !== 'object' || Array.isArray(entry)) continue;
    const value = (entry as Record<string, unknown>).recommended;
    if (value === null) {
      manifest[platform] = {recommended: null};
      continue;
    }
    const recommended = parseBuildNumber(value);
    if (recommended !== null) manifest[platform] = {recommended};
  }
  return manifest;
}

/** `true` when the recommended build is newer than the running build. */
export function isUpdateAvailable(
  recommended: number | null,
  currentBuild: number | null,
): boolean {
  if (recommended === null || currentBuild === null) return false;
  return recommended > currentBuild;
}

/** Runs the source and compares. Never throws. */
export async function checkAppUpdate(
  source: UpdateSource | undefined | null,
  options: CheckAppUpdateOptions,
): Promise<AppUpdateResult> {
  const storeUrl = getStoreLinks(options.platform, options.storeIds)[0] ?? null;
  if (!source) return {...NO_UPDATE, storeUrl};
  let manifest: UpdateManifest | null;
  try {
    manifest = parseUpdateManifest(await source());
  } catch {
    manifest = null;
  }
  const recommended = manifest?.[options.platform]?.recommended ?? null;
  // No store page to open: never show an update that a person cannot install.
  const updateAvailable =
    storeUrl !== null && isUpdateAvailable(recommended, options.currentBuild);
  return {updateAvailable, storeUrl, recommended};
}
