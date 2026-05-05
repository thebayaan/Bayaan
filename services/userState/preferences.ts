/**
 * QF user-data API — Preferences resource.
 *
 * QF preferences are a key-value store. Values are TEXT — for non-string
 * Qariah values (arrays, objects, booleans) we JSON-encode on write and
 * JSON-decode on read. setPreference auto-detects: strings pass through;
 * everything else gets JSON.stringify'd.
 *
 * Qariah-namespaced keys (sprint 4 scope):
 *   qariah:favoriteReciterIds  - JSON array of reciter slug strings
 *   qariah:defaultReciter      - reciter slug (string)
 *   qariah:theme               - theme name (string)
 *   qariah:defaultRewayah      - rewayah identifier (string)
 *
 * Endpoints (relative to getQfApiBase()):
 *   GET  /preferences
 *   GET  /preferences/{key}
 *   POST /preferences          {key, value}
 *
 * Sprint 4 (S4.1).
 */

import {qfGet, qfPost, QfApiError} from './qfApiClient';

export interface QfPreference {
  key: string;
  value: string;
}

export const QARIAH_PREF_KEYS = {
  favoriteReciterIds: 'qariah:favoriteReciterIds',
  defaultReciter: 'qariah:defaultReciter',
  theme: 'qariah:theme',
  defaultRewayah: 'qariah:defaultRewayah',
} as const;

export type QariahPrefKey = (typeof QARIAH_PREF_KEYS)[keyof typeof QARIAH_PREF_KEYS];

interface QfPreferencesListResponse {
  preferences?: QfPreference[];
  data?: QfPreference[];
}

export async function listPreferences(): Promise<QfPreference[]> {
  const res = await qfGet<QfPreferencesListResponse | QfPreference[]>(
    '/preferences',
  );
  if (Array.isArray(res)) return res;
  return res.preferences ?? res.data ?? [];
}

/**
 * Type-narrow generic getter. `T` defaults to string for the common case;
 * pass an explicit type parameter for JSON-encoded values:
 *   getPreference<string[]>('qariah:favoriteReciterIds')
 *
 * Returns null on 404 (key not set) — callers should treat this as "use local
 * default". Re-throws other errors for the sync queue to handle.
 */
export async function getPreference<T = string>(
  key: string,
): Promise<T | null> {
  let raw: QfPreference;
  try {
    raw = await qfGet<QfPreference>(`/preferences/${encodeURIComponent(key)}`);
  } catch (e) {
    if (e instanceof QfApiError && e.status === 404) return null;
    throw e;
  }
  // Try JSON-decode; on parse failure, return the raw string. This makes the
  // signature ergonomic for both cases without forcing callers to remember
  // which keys are JSON-encoded.
  try {
    return JSON.parse(raw.value) as T;
  } catch {
    return raw.value as unknown as T;
  }
}

/**
 * Sets a preference. Strings pass through; everything else is JSON-encoded.
 */
export async function setPreference(
  key: string,
  value: unknown,
): Promise<void> {
  const stringValue =
    typeof value === 'string' ? value : JSON.stringify(value ?? null);
  await qfPost('/preferences', {key, value: stringValue});
}
