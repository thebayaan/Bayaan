// @ai-generated
/**
 * Shared local-list search hook (search-guidelines §2.2 B1/B6, §3.1).
 *
 * Uses `useDeferredValue` so typing stays immediate without cursor jumps,
 * trims blank queries to return the unfiltered list (never "no results"),
 * and delegates ranking to the caller's `rankSurahs` / `rankReciters` /
 * `rankList` matcher in relevance order.
 */
import {useCallback, useDeferredValue, useMemo, useState} from 'react';

export interface UseListSearchResult<T> {
  query: string;
  setQuery: (next: string) => void;
  deferredQuery: string;
  results: readonly T[];
  isSearching: boolean;
  clear: () => void;
}

export function useListSearch<T>(
  items: readonly T[],
  matcher: (items: readonly T[], query: string) => readonly T[],
  initialQuery = '',
): UseListSearchResult<T> {
  const [query, setQuery] = useState(initialQuery);
  const deferredQuery = useDeferredValue(query);
  const trimmed = deferredQuery.trim();
  const isSearching = trimmed.length > 0;

  const results = useMemo(
    () => (isSearching ? matcher(items, trimmed) : items),
    [items, matcher, isSearching, trimmed],
  );

  const clear = useCallback(() => {
    setQuery('');
  }, []);

  return {
    query,
    setQuery,
    deferredQuery,
    results,
    isSearching,
    clear,
  };
}
