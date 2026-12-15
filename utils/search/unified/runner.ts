// @ai-generated
/**
 * Pure RFC-024 search runner (§3).
 *
 * For each Query:
 *  - Filters sources by `host.lockedKinds`, `query.kinds`, `hiddenKindsByFilters`,
 *    `registry.hiddenSources`, and `source.runs(q, ctx)`.
 *  - Runs sync sources immediately (`status: 'done'`).
 *  - Marks async sources `'loading'` immediately, waits `debounceMs` (abortable
 *    via `AbortSignal`), then emits `'done'` or isolated `'error'`.
 *  - Applies `exclusive` / `holds` semantics so e.g. a root query holds the
 *    list while loading and hides other sections once it resolves as a root.
 */
import {hiddenKindsByFilters} from './filters';
import {buildFilterRegistry} from './registry';
import {
  ALL_RESULT_KINDS,
  type FilterRegistry,
  type HiddenKindInfo,
  type ResultKind,
  type SearchContext,
  type SearchHost,
  type SearchQuery,
  type SearchSource,
  type Section,
  type UnifiedSectionMap,
} from './types';

export interface RunSearchOptions {
  host?: SearchHost;
  registry?: FilterRegistry;
  signal?: AbortSignal;
  /** Called immediately with sync + loading sections, and again as each async source settles. */
  onUpdate?: (snapshot: SearchRunSnapshot) => void;
}

export interface SearchRunSnapshot {
  /** All sections computed by active sources, keyed by source id. */
  allSections: UnifiedSectionMap;
  /**
   * Visible sections after applying `exclusive` and `holds` rules:
   * if any holding source is still loading or any exclusive source returned
   * rows, only that source's section is visible.
   */
  visibleSections: UnifiedSectionMap;
  /** Kinds hidden by currently active filter chips. */
  hiddenKinds: HiddenKindInfo[];
  /** True while any active source is still loading. */
  isPending: boolean;
}

function sourceAllowedByKinds(
  source: SearchSource<unknown>,
  allowedKinds: ReadonlySet<ResultKind>,
): boolean {
  if (allowedKinds.has(source.kind)) return true;
  return Boolean(source.alsoKinds?.some(k => allowedKinds.has(k)));
}

function computeVisible(
  allSections: UnifiedSectionMap,
  holdingIds: ReadonlySet<string>,
): UnifiedSectionMap {
  // 1. If any exclusive section resolved with rows, it owns the whole list.
  for (const [id, sec] of Object.entries(allSections)) {
    if (sec.status === 'done' && sec.exclusive && sec.rows.length > 0) {
      return {[id]: sec};
    }
  }
  // 2. While a holding source is still loading, hold the whole list so other
  //    sections do not flash and disappear (RFC-024 §3, showsOwnRows rule).
  for (const id of holdingIds) {
    const sec = allSections[id];
    if (sec && sec.status === 'loading') {
      return {[id]: sec};
    }
  }
  return {...allSections};
}

function makeSnapshot(
  allSections: UnifiedSectionMap,
  holdingIds: ReadonlySet<string>,
  hiddenKinds: HiddenKindInfo[],
): SearchRunSnapshot {
  const visibleSections = computeVisible(allSections, holdingIds);
  const isPending = Object.values(allSections).some(
    s => s.status === 'loading',
  );
  return {
    allSections: {...allSections},
    visibleSections,
    hiddenKinds,
    isPending,
  };
}

function waitAbortable(ms: number, signal: AbortSignal): Promise<boolean> {
  if (ms <= 0) return Promise.resolve(!signal.aborted);
  return new Promise(resolve => {
    if (signal.aborted) {
      resolve(false);
      return;
    }
    const onAbort = () => {
      clearTimeout(timer);
      resolve(false);
    };
    const timer = setTimeout(() => {
      signal.removeEventListener('abort', onAbort);
      resolve(!signal.aborted);
    }, ms);
    signal.addEventListener('abort', onAbort, {once: true});
  });
}

function isPromiseLike<T>(value: T | Promise<T>): value is Promise<T> {
  return (
    value !== null &&
    typeof value === 'object' &&
    typeof (value as Promise<T>).then === 'function'
  );
}

/**
 * Executes a single RFC-024 search run across `sources`.
 *
 * Returns `{initial, done}` where `initial` is the synchronous snapshot
 * (sync sections done + async sections marked `'loading'`) and `done`
 * resolves with the final snapshot once all async sources finish or abort.
 */
export function runSearch(
  query: SearchQuery,
  sources: readonly SearchSource<unknown>[],
  ctx: SearchContext,
  options: RunSearchOptions = {},
): {
  initial: SearchRunSnapshot;
  done: Promise<SearchRunSnapshot>;
  abort: () => void;
} {
  const controller = new AbortController();
  const signal = controller.signal;
  if (options.signal) {
    if (options.signal.aborted) {
      controller.abort();
    } else {
      options.signal.addEventListener('abort', () => controller.abort(), {
        once: true,
      });
    }
  }

  const registry = options.registry ?? ctx.registry ?? buildFilterRegistry();
  const hostKinds: readonly ResultKind[] =
    options.host?.lockedKinds && options.host.lockedKinds.length > 0
      ? options.host.lockedKinds
      : ALL_RESULT_KINDS;

  const hiddenKinds = hiddenKindsByFilters(query, registry, hostKinds);
  const hiddenSet = new Set(hiddenKinds.map(h => h.kind));

  const effectiveKinds = new Set<ResultKind>(
    (query.kinds.length > 0
      ? query.kinds.filter(k => hostKinds.includes(k))
      : hostKinds
    ).filter(k => !hiddenSet.has(k)),
  );

  const enrichedCtx: SearchContext =
    ctx.registry === registry ? ctx : {...ctx, registry};

  const sections: UnifiedSectionMap = {};
  const holdingIds = new Set<string>();
  const pendingTasks: Promise<void>[] = [];

  const emit = () => {
    if (signal.aborted) return;
    options.onUpdate?.(makeSnapshot(sections, holdingIds, hiddenKinds));
  };

  for (const source of sources) {
    if (registry.hiddenSources.has(source.id)) continue;
    if (!sourceAllowedByKinds(source, effectiveKinds)) continue;

    let shouldRun = false;
    try {
      shouldRun = source.runs(query, enrichedCtx);
    } catch (error) {
      sections[source.id] = {
        status: 'error',
        rows: [],
        total: 0,
        error: error instanceof Error ? error.message : String(error),
      };
      continue;
    }
    if (!shouldRun) continue;

    if (source.holds?.(query, enrichedCtx)) {
      holdingIds.add(source.id);
    }

    const delay = source.debounceMs ?? 0;

    if (delay > 0) {
      sections[source.id] = {status: 'loading', rows: [], total: 0};
      const task = (async () => {
        const proceed = await waitAbortable(delay, signal);
        if (!proceed) return;
        try {
          const out = await source.search(query, enrichedCtx, {signal});
          if (signal.aborted) return;
          sections[source.id] = out;
        } catch (error) {
          if (signal.aborted) return;
          sections[source.id] = {
            status: 'error',
            rows: [],
            total: 0,
            error: error instanceof Error ? error.message : String(error),
          };
        }
        emit();
      })();
      pendingTasks.push(task);
      continue;
    }

    // Immediate execution (sync or un-debounced promise).
    try {
      const result = source.search(query, enrichedCtx, {signal});
      if (isPromiseLike(result)) {
        sections[source.id] = {status: 'loading', rows: [], total: 0};
        const task = result.then(
          out => {
            if (signal.aborted) return;
            sections[source.id] = out;
            emit();
          },
          error => {
            if (signal.aborted) return;
            sections[source.id] = {
              status: 'error',
              rows: [],
              total: 0,
              error: error instanceof Error ? error.message : String(error),
            };
            emit();
          },
        );
        pendingTasks.push(task);
      } else {
        sections[source.id] = result as Section<unknown>;
      }
    } catch (error) {
      sections[source.id] = {
        status: 'error',
        rows: [],
        total: 0,
        error: error instanceof Error ? error.message : String(error),
      };
    }
  }

  const initial = makeSnapshot(sections, holdingIds, hiddenKinds);
  if (!signal.aborted) {
    options.onUpdate?.(initial);
  }

  const done = Promise.all(pendingTasks).then(() =>
    makeSnapshot(sections, holdingIds, hiddenKinds),
  );

  return {
    initial,
    done,
    abort: () => controller.abort(),
  };
}
