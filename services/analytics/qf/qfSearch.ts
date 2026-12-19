// @ai-generated
/**
 * Search events (data team build list): one `search_query` per finished
 * search, not one per pause in typing. The screen reports what is searched
 * as results come in (`update`); the search is sent once, with the final
 * text, when the person opens a result or leaves the search (`opened`,
 * `left`). A result opened also sends `search_result_opened`.
 */
import {qfAction} from './qfAction';
import type {QfEventProps, QfSearchLocation} from './qfEventCatalog';

export const QF_SEARCH_QUERY_MAX = 100;

type ResultType = QfEventProps['search_result_opened']['result_type'];

export interface QfSearch {
  /** The search shown now: its text, what it covers, how many results. */
  update(
    query: string,
    searched: readonly string[],
    resultsCount: number,
  ): void;
  /** A result was opened: the search is sent first, then the result. */
  opened(resultType: ResultType, itemId: string): void;
  /** The person left the search (closed, cleared, screen gone). */
  left(): void;
}

export function createQfSearch(location: QfSearchLocation): QfSearch {
  let pending: QfEventProps['search_query'] | null = null;
  /** The text of the search sent last, not sent again until it changes. */
  let sentQuery: string | null = null;

  function send(): void {
    if (!pending || pending.query === sentQuery) return;
    qfAction('search_query', pending);
    sentQuery = pending.query;
  }

  return {
    update(query, searched, resultsCount) {
      const text = query.trim().slice(0, QF_SEARCH_QUERY_MAX);
      if (!text) {
        // Cleared: what was searched before is finished.
        send();
        pending = null;
        sentQuery = null;
        return;
      }
      pending = {
        query: text,
        searched: [...new Set(searched)].sort(),
        results_count: resultsCount,
        search_location: location,
      };
    },
    opened(resultType, itemId) {
      send();
      qfAction('search_result_opened', {
        result_type: resultType,
        item_id: itemId,
        search_location: location,
      });
    },
    left() {
      send();
      pending = null;
      sentQuery = null;
    },
  };
}

/** What a Quran search outcome found: its kind and its ayahs. */
export function quranSearchFound(
  state:
    | {status: 'idle'}
    | {status: 'searching'}
    | {status: 'error'}
    | {
        status: 'done';
        outcome:
          | {kind: 'none'}
          | {kind: 'text'; result: {hits: readonly unknown[]}}
          | {
              kind: 'root';
              result: {hits(lemmaId: number | null): readonly unknown[]} | null;
            };
      },
): {searched: 'verses' | 'roots' | null; count: number} {
  if (state.status !== 'done') return {searched: null, count: 0};
  const {outcome} = state;
  if (outcome.kind === 'text')
    return {searched: 'verses', count: outcome.result.hits.length};
  if (outcome.kind === 'root')
    return {searched: 'roots', count: outcome.result?.hits(null).length ?? 0};
  return {searched: null, count: 0};
}
