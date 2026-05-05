/**
 * UserStateProvider — boots the user-state DB, runs the api-v2 → QF migration
 * shim on first authenticated mount, pulls QF state into the local cache, and
 * wires the sync queue's flush scheduler into syncBus.
 *
 * Renders without errors regardless of auth status. Unauthenticated:
 *   - DB still opens (cache is read-only)
 *   - syncBus.setAuthSnapshot('unauthenticated') → side-effect helpers no-op
 *   - No QF network requests
 *
 * Authenticated:
 *   - Pull preferences (`qariah:favoriteReciterIds`, `qariah:defaultReciter`,
 *     `qariah:theme`) and the latest reading session into the local cache.
 *   - Run the migration shim if `@qariah:v2migrationDone` is unset.
 *   - Schedule a sync flush.
 *
 * Sprint 4 (S4.3).
 */

import React, {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import {AppState, type AppStateStatus} from 'react-native';
import {useAuth} from '@/services/auth';
import {initUserStateDb, upsertCachedPreference, upsertCachedReadingSession} from './db';
import {
  registerFlushScheduler,
  setAuthSnapshot,
  notifyDbReady,
} from './syncBus';
import {scheduleSyncFlush, flushSyncQueue} from './syncQueue';
import {getPreference, QARIAH_PREF_KEYS} from './preferences';
import {getLatestReadingSession} from './readingSessions';
import {runMigrationShimIfNeeded} from './migrationShim';

interface UserStateContextValue {
  isReady: boolean;
  /** Force a flush; returns when the in-flight flush settles. */
  syncNow: () => Promise<void>;
}

const Ctx = createContext<UserStateContextValue | undefined>(undefined);

export function UserStateProvider({children}: {children: React.ReactNode}) {
  const {status} = useAuth();
  const [isReady, setIsReady] = useState(false);
  const dbInitRef = useRef<Promise<void> | null>(null);
  const initialPullDoneForUserRef = useRef<string | null>(null);

  // Wire the flush scheduler exactly once.
  useEffect(() => {
    registerFlushScheduler(reason => {
      scheduleSyncFlush(reason);
    });
  }, []);

  // Push auth snapshot to syncBus on every status change.
  useEffect(() => {
    setAuthSnapshot(status);
  }, [status]);

  // Open the DB once on mount; ready state flips when init resolves.
  useEffect(() => {
    if (dbInitRef.current) return;
    dbInitRef.current = (async () => {
      try {
        await initUserStateDb();
        await notifyDbReady();
        setIsReady(true);
        if (__DEV__) console.log('[userState] DB ready');
      } catch (e) {
        console.error('[userState] DB init failed:', e);
        // Leaving isReady=false means side-effects keep buffering. The next
        // app launch tries init again.
      }
    })();
  }, []);

  // On first transition into 'authenticated': pull QF → cache, then migrate.
  // Re-runs whenever a different user signs in (we key by access-token-derived
  // marker; in practice we just re-run on every auth state change).
  useEffect(() => {
    if (!isReady || status !== 'authenticated') return;
    let cancelled = false;
    const userMarker = 'session'; // Sprint 4: per-session marker. v2.x: hash sub claim.
    if (initialPullDoneForUserRef.current === userMarker) return;
    initialPullDoneForUserRef.current = userMarker;
    (async () => {
      try {
        await pullQfStateIntoCache();
        if (cancelled) return;
      } catch (e) {
        if (__DEV__) console.warn('[userState] initial QF pull failed:', e);
      }
      try {
        await runMigrationShimIfNeeded();
      } catch (e) {
        if (__DEV__) console.warn('[userState] migration shim failed:', e);
      }
      if (!cancelled) scheduleSyncFlush('initial-auth-pull');
    })();
    return () => {
      cancelled = true;
    };
  }, [isReady, status]);

  // Reset the user marker on sign-out so the next sign-in re-pulls.
  useEffect(() => {
    if (status === 'unauthenticated') {
      initialPullDoneForUserRef.current = null;
    }
  }, [status]);

  // Flush on app foreground (catches writes queued while in background).
  useEffect(() => {
    function onAppStateChange(next: AppStateStatus) {
      if (next === 'active' && status === 'authenticated' && isReady) {
        scheduleSyncFlush('app-foreground');
      }
    }
    const sub = AppState.addEventListener('change', onAppStateChange);
    return () => sub.remove();
  }, [status, isReady]);

  const syncNow = useCallback(async () => {
    if (!isReady) return;
    await flushSyncQueue('manual-syncNow');
  }, [isReady]);

  const value = useMemo<UserStateContextValue>(
    () => ({isReady, syncNow}),
    [isReady, syncNow],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useUserState(): UserStateContextValue {
  const ctx = useContext(Ctx);
  if (!ctx)
    throw new Error('useUserState() must be used inside <UserStateProvider>');
  return ctx;
}

// ────────────────────── Initial QF → cache pull ──────────────────────

async function pullQfStateIntoCache(): Promise<void> {
  // Preferences we care about for this sprint.
  const prefKeys = [
    QARIAH_PREF_KEYS.favoriteReciterIds,
    QARIAH_PREF_KEYS.defaultReciter,
    QARIAH_PREF_KEYS.theme,
    QARIAH_PREF_KEYS.defaultRewayah,
  ];
  await Promise.all(
    prefKeys.map(async key => {
      try {
        const value = await getPreference<string>(key);
        if (value !== null) {
          await upsertCachedPreference(key, value);
        }
      } catch (e) {
        if (__DEV__)
          console.warn(`[userState] pull ${key} failed:`, e);
      }
    }),
  );

  try {
    const rs = await getLatestReadingSession();
    if (rs) {
      await upsertCachedReadingSession({
        id: rs.id,
        reciterId: rs.reciterId,
        surahNumber: rs.surahNumber,
        ayahNumber: rs.ayahNumber,
        updatedAt: Date.parse(rs.timestamp) || Date.now(),
      });
    }
  } catch (e) {
    if (__DEV__)
      console.warn('[userState] pull reading_session failed:', e);
  }
}
