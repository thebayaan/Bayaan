// STAGED — not merged. Implements the app-side half of RFC-010 (was RFC-009
// pre-2026-05-16; bumped because upstream RFC-009 was taken by translation/tafsir
// provider seams PR #262). See planning/rfc-010-catalog-version-endpoint.md.
//
// Reads `branding.catalogVersionEndpoint?: string`. When set, polls on
// cold-start (and optionally on AppState 'active') and schedules a
// CatalogProvider refetch when the published version exceeds the bundled
// DATA_VERSION.
//
// Fail-open: any poll failure (offline, 5xx, parse error, AbortError) is
// swallowed. The bundled catalog always wins on cold-start; the poll only
// upgrades, never downgrades.

import { AppState, type AppStateStatus } from 'react-native';
import branding from '../config/branding';
import { DATA_VERSION } from './dataService';

type CatalogVersion = {
  version: number;
  updated_at?: string;
  actor_email?: string;
  /**
   * Versioned, immutable catalog URL (e.g. .../catalog/history/v8.json).
   * Prefer this over the live mutable catalog URL — it's CDN-cacheable
   * forever AND propagation is instant because the URL changes per version.
   * Falls back to the bundled URL if absent.
   */
  url?: string;
};

const POLL_TIMEOUT_MS = 1500;
const FOREGROUND_DEBOUNCE_MS = 5 * 60 * 1000;

let lastPolledAt = 0;
let stateSubscription: { remove: () => void } | null = null;

export type RefetchCatalog = (newVersion: number, versionedUrl?: string) => Promise<void> | void;

export function initCatalogVersionPolling(refetch: RefetchCatalog): void {
  const endpoint = (branding as { catalogVersionEndpoint?: string }).catalogVersionEndpoint;
  if (!endpoint) return;

  // Cold-start poll — fire-and-forget; does not block UI.
  void pollOnce(endpoint, refetch);

  // Foreground poll, debounced.
  if (stateSubscription) stateSubscription.remove();
  stateSubscription = AppState.addEventListener('change', (s: AppStateStatus) => {
    if (s === 'active' && Date.now() - lastPolledAt > FOREGROUND_DEBOUNCE_MS) {
      void pollOnce(endpoint, refetch);
    }
  });
}

export function teardownCatalogVersionPolling(): void {
  stateSubscription?.remove();
  stateSubscription = null;
  lastPolledAt = 0;
}

async function pollOnce(endpoint: string, refetch: RefetchCatalog): Promise<void> {
  lastPolledAt = Date.now();
  const ctrl = new AbortController();
  const timeout = setTimeout(() => ctrl.abort(), POLL_TIMEOUT_MS);
  try {
    const res = await fetch(endpoint, { cache: 'no-store', signal: ctrl.signal });
    if (!res.ok) return;
    const body = (await res.json()) as Partial<CatalogVersion>;
    if (typeof body.version !== 'number') return;
    if (body.version > DATA_VERSION) {
      // Pass the versioned URL through. It's CDN-cacheable forever (per-version
      // immutable), so this avoids the "remote version bumped but CDN still
      // serves stale catalog-v1.json" window the live mutable URL has.
      await refetch(body.version, body.url);
    }
  } catch {
    // fail-open by design
  } finally {
    clearTimeout(timeout);
  }
}
