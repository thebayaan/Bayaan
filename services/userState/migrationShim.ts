/**
 * One-shot api-v2 → QF migration shim.
 *
 * Existing installs (Qariah and inherited upstream layout) hold local state in:
 *   - useFavoriteRecitersStore (zustand persist key 'player-favorite-reciters-storage')
 *   - useRecentlyPlayedStore (zustand persist key 'player-recently-played-storage')
 *
 * Pre-Sprint-4 these were local-only. After Sprint 4, signed-in users get them
 * mirrored to QF user-data API. To avoid losing already-local state on first
 * sign-in, this shim:
 *
 *   1. On first authenticated mount (per device), checks `@qariah:v2migrationDone`.
 *   2. If unset:
 *      a. Reads local favorites and recently-played head.
 *      b. Pulls QF preferences + latest reading_session.
 *      c. Seeds QF if QF is empty for that key — never overwrites QF state.
 *      d. Sets `@qariah:v2migrationDone = '1'`.
 *
 * Idempotent: a second call after the flag is set is a no-op.
 *
 * NOTE on the persist key: Sprint 3 plan referenced 'favorite-reciters-storage'
 * but the actual Zustand persist key (per `services/player/store/favoriteRecitersStore.ts`)
 * is 'player-favorite-reciters-storage'. We read the actual key.
 *
 * Sprint 4 (S4.4).
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import {getPreference, QARIAH_PREF_KEYS} from './preferences';
import {getLatestReadingSession} from './readingSessions';
import {enqueueFavoritesSync, enqueueReadingSessionSync} from './syncBus';

const MIGRATION_FLAG_KEY = '@qariah:v2migrationDone';
const FAVORITES_PERSIST_KEY = 'player-favorite-reciters-storage';
const RECENTLY_PLAYED_PERSIST_KEY = 'player-recently-played-storage';

interface ZustandPersistEnvelope<S> {
  state: S;
  version?: number;
}

interface PersistedFavoritesState {
  favoriteReciterIds?: string[];
}

interface PersistedRecentlyPlayedState {
  recentTracks?: Array<{
    reciter?: {id?: string};
    surah?: {id?: number};
    timestamp?: number;
  }>;
}

async function readPersistedJson<T>(asyncStorageKey: string): Promise<T | null> {
  try {
    const raw = await AsyncStorage.getItem(asyncStorageKey);
    if (!raw) return null;
    const env = JSON.parse(raw) as ZustandPersistEnvelope<T>;
    return env?.state ?? null;
  } catch {
    return null;
  }
}

export async function runMigrationShimIfNeeded(): Promise<void> {
  const flag = await AsyncStorage.getItem(MIGRATION_FLAG_KEY).catch(() => null);
  if (flag) return; // already migrated on this device

  // Read local state ─────────────────────────────────────────────────
  const localFavorites = await readPersistedJson<PersistedFavoritesState>(
    FAVORITES_PERSIST_KEY,
  );
  const favoriteIds = localFavorites?.favoriteReciterIds ?? [];

  const localRecent = await readPersistedJson<PersistedRecentlyPlayedState>(
    RECENTLY_PLAYED_PERSIST_KEY,
  );
  const recentHead = localRecent?.recentTracks?.[0];

  // Read QF state ───────────────────────────────────────────────────
  let qfFavorites: string[] | null = null;
  try {
    qfFavorites = await getPreference<string[]>(
      QARIAH_PREF_KEYS.favoriteReciterIds,
    );
  } catch {
    // Treat as unknown — fail-safe to skip migration this round.
    return;
  }

  let qfReadingSession;
  try {
    qfReadingSession = await getLatestReadingSession();
  } catch {
    return;
  }

  // Seed empty QF keys ───────────────────────────────────────────────
  const qfFavoritesEmpty =
    qfFavorites === null ||
    (Array.isArray(qfFavorites) && qfFavorites.length === 0);
  if (qfFavoritesEmpty && favoriteIds.length > 0) {
    enqueueFavoritesSync(favoriteIds);
  }

  if (
    qfReadingSession === null &&
    recentHead?.reciter?.id !== undefined &&
    recentHead?.surah?.id !== undefined
  ) {
    enqueueReadingSessionSync({
      reciterId: String(recentHead.reciter.id),
      surahNumber: Number(recentHead.surah.id),
      ayahNumber: 1,
      timestamp: recentHead.timestamp
        ? new Date(recentHead.timestamp).toISOString()
        : new Date().toISOString(),
    });
  }

  // Mark migration complete — survives reinstalls only via QF state, not this
  // flag. AsyncStorage on a fresh install starts empty, but QF will already
  // have the data (so the second seed is a no-op).
  try {
    await AsyncStorage.setItem(MIGRATION_FLAG_KEY, '1');
  } catch {
    // If we can't write the flag, the worst case is the shim runs once more
    // next launch — both reads will see QF non-empty and seed nothing. Safe.
  }
}

/**
 * Test-only — clears the flag so the shim re-runs on next call.
 * @internal
 */
export async function _clearMigrationFlag(): Promise<void> {
  await AsyncStorage.removeItem(MIGRATION_FLAG_KEY);
}
