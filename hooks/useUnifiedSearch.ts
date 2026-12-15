// @ai-generated
/**
 * Shared React hook over the RFC-024 unified search runner (§8).
 *
 * Holds local `SearchQuery` state, executes one abortable `runSearch` per
 * query change, computes text-to-filter suggestions, and exposes pure
 * mutators (`setText`, `toggleKind`, `addFilter`, `removeFilter`,
 * `toggleFilter`, `setFilter`, `clearFilters`, `reset`).
 */
import {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {
  addFilterValue,
  clearFilters as clearQueryFilters,
  createEmptyQuery,
  DEFAULT_UNIFIED_SOURCES,
  isQueryEmpty,
  removeFilterValue,
  runSearch,
  setFilter as setQueryFilter,
  setKinds as setQueryKinds,
  suggestFilters,
  toggleFilterValue,
  toggleKind as toggleQueryKind,
  type FilterId,
  type FilterRegistry,
  type FilterSuggestion,
  type FilterValue,
  type ResultKind,
  type SearchContext,
  type SearchHost,
  type SearchQuery,
  type SearchRunSnapshot,
  type SearchSource,
} from '@/utils/search/unified';

export interface UseUnifiedSearchOptions {
  initialQuery?: Partial<SearchQuery>;
  host?: SearchHost;
  sources?: readonly SearchSource<unknown>[];
  registry?: FilterRegistry;
  /** Skip running sources while false (e.g. while Explore is shown). */
  enabled?: boolean;
  /** Translates a `FilterValue` to its display label for suggestions. */
  resolveFilterLabel?: (value: FilterValue) => string;
}

const EMPTY_SNAPSHOT: SearchRunSnapshot = {
  allSections: {},
  visibleSections: {},
  hiddenKinds: [],
  isPending: false,
};

export function useUnifiedSearch(
  ctx: SearchContext | null,
  options: UseUnifiedSearchOptions = {},
) {
  const {
    initialQuery,
    host,
    sources = DEFAULT_UNIFIED_SOURCES,
    registry,
    enabled = true,
    resolveFilterLabel,
  } = options;

  const [query, setQuery] = useState<SearchQuery>(() =>
    createEmptyQuery(initialQuery),
  );
  const [snapshot, setSnapshot] = useState<SearchRunSnapshot>(EMPTY_SNAPSHOT);
  const runRef = useRef<{abort: () => void} | null>(null);

  const effectiveRegistry = registry ?? ctx?.registry;

  useEffect(() => {
    runRef.current?.abort();
    runRef.current = null;

    if (!enabled || !ctx || isQueryEmpty(query)) {
      setSnapshot(EMPTY_SNAPSHOT);
      return;
    }

    const handle = runSearch(query, sources, ctx, {
      host,
      registry: effectiveRegistry,
      onUpdate: next => setSnapshot(next),
    });
    runRef.current = handle;

    return () => {
      handle.abort();
    };
  }, [enabled, ctx, query, sources, host, effectiveRegistry]);

  const filterSuggestions = useMemo<FilterSuggestion[]>(() => {
    if (!enabled || !ctx || !effectiveRegistry || !query.text.trim()) return [];
    return suggestFilters(
      query.text,
      query,
      effectiveRegistry,
      ctx,
      resolveFilterLabel,
    );
  }, [enabled, ctx, effectiveRegistry, query, resolveFilterLabel]);

  const setText = useCallback((text: string) => {
    setQuery(prev => (prev.text === text ? prev : {...prev, text}));
  }, []);

  const toggleKind = useCallback((kind: ResultKind) => {
    setQuery(prev => toggleQueryKind(prev, kind));
  }, []);

  const setKinds = useCallback((kinds: readonly ResultKind[]) => {
    setQuery(prev => setQueryKinds(prev, kinds));
  }, []);

  const addFilter = useCallback((filterId: FilterId, value: string) => {
    setQuery(prev => addFilterValue(prev, filterId, value));
  }, []);

  const removeFilter = useCallback((filterId: FilterId, value: string) => {
    setQuery(prev => removeFilterValue(prev, filterId, value));
  }, []);

  const toggleFilter = useCallback((filterId: FilterId, value: string) => {
    setQuery(prev => toggleFilterValue(prev, filterId, value));
  }, []);

  const setFilter = useCallback(
    (filterId: FilterId, values: readonly string[]) => {
      setQuery(prev => setQueryFilter(prev, filterId, values));
    },
    [],
  );

  const clearFilters = useCallback(() => {
    setQuery(prev => clearQueryFilters(prev));
  }, []);

  const reset = useCallback(() => {
    setQuery(createEmptyQuery(initialQuery));
  }, [initialQuery]);

  return {
    query,
    setQuery,
    setText,
    toggleKind,
    setKinds,
    addFilter,
    removeFilter,
    toggleFilter,
    setFilter,
    clearFilters,
    reset,
    sections: snapshot.visibleSections,
    allSections: snapshot.allSections,
    hiddenKinds: snapshot.hiddenKinds,
    isPending: snapshot.isPending,
    filterSuggestions,
    isEmpty: isQueryEmpty(query),
  };
}
