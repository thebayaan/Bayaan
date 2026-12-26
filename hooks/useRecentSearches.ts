// @ai-generated
/**
 * Unified recent searches hook keyed by surface (search-guidelines §2.2 B7, §3.1).
 *
 * Preserves existing AsyncStorage keys for `search:home` (`recentSearches`)
 * and `search:mushaf` (`mushaf-search-history`) so user history upgrades
 * seamlessly. Serializes reads before writes so an early tap never overwrites
 * stored items that haven't finished loading yet.
 */
import {useCallback, useEffect, useRef, useState} from 'react';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {MAX_RECENTS} from '@/utils/search/constants';

export type SearchSurfaceKey = 'search:home' | 'search:mushaf' | string;

const LEGACY_STORAGE_KEYS: Readonly<Record<string, string>> = {
  'search:home': 'recentSearches',
  'search:mushaf': 'mushaf-search-history',
};

export function storageKeyForSurface(surfaceKey: SearchSurfaceKey): string {
  return LEGACY_STORAGE_KEYS[surfaceKey] ?? `recent-searches:${surfaceKey}`;
}

export interface UseRecentSearchesOptions<T> {
  /** Deduplication key for an item (items with the same key move to the top). */
  getId: (item: T) => string;
  /** Drops corrupted or obsolete entries on read. */
  isUsable?: (item: unknown) => item is T;
  /** Maximum items retained. Defaults to `MAX_RECENTS` (10). */
  max?: number;
  /** Whether to load immediately on mount. Defaults to true. */
  autoLoad?: boolean;
}

export interface UseRecentSearchesResult<T> {
  recents: T[];
  loaded: boolean;
  load: () => Promise<void>;
  reload: () => Promise<void>;
  addRecent: (item: T) => Promise<void>;
  clearRecents: () => Promise<void>;
}

export function useRecentSearches<T>(
  surfaceKey: SearchSurfaceKey,
  options: UseRecentSearchesOptions<T>,
): UseRecentSearchesResult<T> {
  const {getId, isUsable, max = MAX_RECENTS, autoLoad = true} = options;
  const storageKey = storageKeyForSurface(surfaceKey);

  const [recents, setRecents] = useState<T[]>([]);
  const [loaded, setLoaded] = useState(false);

  const recentsRef = useRef<T[]>([]);
  const readPromiseRef = useRef<Promise<void> | null>(null);
  const getIdRef = useRef(getId);
  getIdRef.current = getId;
  const isUsableRef = useRef(isUsable);
  isUsableRef.current = isUsable;

  const load = useCallback(() => {
    readPromiseRef.current ??= AsyncStorage.getItem(storageKey)
      .then(async raw => {
        if (!raw) {
          recentsRef.current = [];
          setRecents([]);
          setLoaded(true);
          return;
        }
        const parsed: unknown = JSON.parse(raw);
        if (!Array.isArray(parsed)) {
          recentsRef.current = [];
          setRecents([]);
          setLoaded(true);
          return;
        }
        // Clear legacy plain-string entries from older builds.
        if (parsed.length > 0 && typeof parsed[0] === 'string') {
          await AsyncStorage.setItem(storageKey, JSON.stringify([]));
          recentsRef.current = [];
          setRecents([]);
          setLoaded(true);
          return;
        }
        const check = isUsableRef.current;
        const valid = check ? (parsed.filter(check) as T[]) : (parsed as T[]);
        recentsRef.current = valid.slice(0, max);
        setRecents(recentsRef.current);
        setLoaded(true);
      })
      .catch(error => {
        console.error(`Error loading recent searches (${surfaceKey}):`, error);
        setLoaded(true);
      });
    return readPromiseRef.current;
  }, [storageKey, surfaceKey, max]);

  useEffect(() => {
    if (autoLoad) {
      load();
    }
  }, [autoLoad, load]);

  const addRecent = useCallback(
    async (item: T) => {
      await load();
      const targetId = getIdRef.current(item);
      const updated = [
        item,
        ...recentsRef.current.filter(
          existing => getIdRef.current(existing) !== targetId,
        ),
      ].slice(0, max);
      recentsRef.current = updated;
      setRecents(updated);
      await AsyncStorage.setItem(storageKey, JSON.stringify(updated));
    },
    [load, max, storageKey],
  );

  const clearRecents = useCallback(async () => {
    await load();
    recentsRef.current = [];
    setRecents([]);
    await AsyncStorage.setItem(storageKey, JSON.stringify([]));
  }, [load, storageKey]);

  const reload = useCallback(() => {
    readPromiseRef.current = null;
    return load();
  }, [load]);

  return {recents, loaded, load, reload, addRecent, clearRecents};
}
