// Sprint 17 (S17.6) — App-side half of RFC-010 (was RFC-009 pre-2026-05-16;
// renumbered when upstream RFC-009 was taken by translation/tafsir provider
// seams in Bayaan PR #262). See planning/rfc-010-catalog-version-endpoint.md.
//
// Reads `branding.catalogVersionEndpoint` (currently typed on QariahBranding;
// moves to upstream Branding once RFC-010 merges). When set, polls on
// cold-start and AppState 'active' (debounced), and triggers a catalog
// refetch when the published version exceeds the last-seen version we
// persisted to AsyncStorage.
//
// Fail-open: any poll failure (offline, 5xx, parse error, AbortError) is
// swallowed. The bundled catalog always wins on cold-start; the poll only
// upgrades, never downgrades.

import {AppState, type AppStateStatus} from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import branding from '../config/branding';

type CatalogVersion = {
  version: number;
  updated_at?: string;
  actor_email?: string;
  /**
   * Versioned, immutable catalog URL (e.g. .../catalog/history/v8.json).
   * Prefer this over the live mutable catalog URL — it's CDN-cacheable
   * forever AND propagation is instant because the URL changes per version.
   */
  url?: string;
};

const LAST_SEEN_KEY = 'qariah:lastSeenCatalogVersion';
const POLL_TIMEOUT_MS = 1500;
const FOREGROUND_DEBOUNCE_MS = 5 * 60 * 1000;

let lastPolledAt = 0;
let stateSubscription: {remove: () => void} | null = null;

export type RefetchCatalog = (
  newVersion: number,
  versionedUrl?: string,
) => Promise<void> | void;

export function initCatalogVersionPolling(refetch: RefetchCatalog): void {
  const endpoint = (branding as {catalogVersionEndpoint?: string})
    .catalogVersionEndpoint;
  if (!endpoint) return;

  void pollOnce(endpoint, refetch);

  if (stateSubscription) stateSubscription.remove();
  stateSubscription = AppState.addEventListener(
    'change',
    (s: AppStateStatus) => {
      if (
        s === 'active' &&
        Date.now() - lastPolledAt > FOREGROUND_DEBOUNCE_MS
      ) {
        void pollOnce(endpoint, refetch);
      }
    },
  );
}

export function teardownCatalogVersionPolling(): void {
  stateSubscription?.remove();
  stateSubscription = null;
  lastPolledAt = 0;
}

async function pollOnce(
  endpoint: string,
  refetch: RefetchCatalog,
): Promise<void> {
  lastPolledAt = Date.now();
  const ctrl = new AbortController();
  const timeout = setTimeout(() => ctrl.abort(), POLL_TIMEOUT_MS);
  try {
    const res = await fetch(endpoint, {cache: 'no-store', signal: ctrl.signal});
    if (!res.ok) return;
    const body = (await res.json()) as Partial<CatalogVersion>;
    if (typeof body.version !== 'number') return;

    const stored = await AsyncStorage.getItem(LAST_SEEN_KEY);
    const lastSeen = stored ? Number(stored) : 0;
    if (!Number.isFinite(lastSeen) || body.version > lastSeen) {
      await refetch(body.version, body.url);
      await AsyncStorage.setItem(LAST_SEEN_KEY, String(body.version));
    }
  } catch {
    // fail-open by design
  } finally {
    clearTimeout(timeout);
  }
}
