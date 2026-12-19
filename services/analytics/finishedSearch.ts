// @ai-generated
/**
 * `search_performed`: one event per finished search, not one per pause in
 * typing. The screen reports the search on screen as its results come in
 * (`update`); it is sent once, with its final text, when the person opens a
 * result or leaves the search (`opened`, `left`), or when the app goes to
 * the background, where it may be closed (`backgrounded`). The same text is
 * not sent twice in a row, so opening a second result of one search sends
 * nothing more.
 */
import type {SearchPerformedProps} from './events';

export interface FinishedSearch {
  /** The search on screen: its text and results; null for none. */
  update(query: string | null, resultsCount: number): void;
  /** A result of the search was opened. */
  opened(): void;
  /** The app went to the background: the search on screen is sent. */
  backgrounded(): void;
  /** The person left the search (cleared it, closed it, screen gone). */
  left(): void;
}

export function createFinishedSearch(
  send: (props: SearchPerformedProps) => void,
): FinishedSearch {
  let pending: SearchPerformedProps | null = null;
  /** The text sent last, not sent again until another search is sent. */
  let sentQuery: string | null = null;

  function flush(): void {
    if (!pending || pending.query === sentQuery) return;
    send(pending);
    sentQuery = pending.query;
  }

  return {
    update(query, resultsCount) {
      const text = query?.trim() ?? '';
      pending = text ? {query: text, results_count: resultsCount} : null;
    },
    opened() {
      flush();
    },
    backgrounded() {
      flush();
    },
    left() {
      flush();
      pending = null;
      sentQuery = null;
    },
  };
}
