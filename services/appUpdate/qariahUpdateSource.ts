// @ai-generated
// Qariah (Sprint 55): the update source of `branding.updateSource`.
//
// Production: `app-update.json`, beside `catalog-version.json` on R2 (the same
// folder as `branding.catalogVersionEndpoint`, so no new host or env var). The
// release flow writes it when a production rollout reaches 100%
// (`scripts/set-recommended-build.mjs`). It is a file of its own, not a field
// of `catalog-version.json`: the ops console, `catalog-r2-mutate.mjs` and
// `upload-catalog.mjs` write `catalog-version.json` again on each catalog
// change with only `{version, updated_at, url}`, so a field there would
// disappear at the next catalog upload.
//
// Test override (development builds only): `EXPO_PUBLIC_APP_UPDATE_TEST_BUILD`
// in `.env.local` sets the recommended build of both platforms, so a device
// shows the card with no write to live R2. A release build ignores it.
import branding from '@/config/branding';
import type {UpdateInfo, UpdateSource} from '@/services/updateCheck';
import {createJsonUpdateSource} from './jsonUpdateSource';

export const APP_UPDATE_FILE = 'app-update.json';

/** The `app-update.json` URL beside the version endpoint, or `null`. */
export function appUpdateUrl(
  versionEndpoint: string | undefined = branding.catalogVersionEndpoint,
): string | null {
  if (!versionEndpoint) return null;
  try {
    return new URL(APP_UPDATE_FILE, versionEndpoint).toString();
  } catch {
    return null;
  }
}

/** The dev override, or `null`. Exported for the tests. */
export function devOverrideManifest(
  isDev: boolean,
  value: string | undefined,
): UpdateInfo | null {
  if (!isDev || !value || !/^\d+$/.test(value.trim())) return null;
  const recommended = Number(value.trim());
  if (!Number.isSafeInteger(recommended) || recommended <= 0) return null;
  return {ios: {recommended}, android: {recommended}};
}

const fileSource = createJsonUpdateSource({url: () => appUpdateUrl()});

export const qariahUpdateSource: UpdateSource = async () =>
  devOverrideManifest(__DEV__, process.env.EXPO_PUBLIC_APP_UPDATE_TEST_BUILD) ??
  fileSource();
