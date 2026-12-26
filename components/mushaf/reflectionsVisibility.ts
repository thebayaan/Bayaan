// @ai-generated
/**
 * RFC-018 — which verse rows are on screen, for the inline reflections slot.
 *
 * The lists mount rows the reader cannot see: FlashList draws ahead
 * (`drawDistance`) and the paged reader keeps neighbouring pages mounted.
 * A slot that fetches on mount would ask for all of them, so each list
 * publishes what is actually visible here and the slot receives it as its
 * `isVisible` prop.
 *
 * - A FlashList calls `useListRowVisibility()`, which feeds a
 *   `RowVisibilityStore` from `onViewableItemsChanged`, keyed by the list's
 *   row keys (`verse.verse_key`).
 * - The paged reader marks a whole page visible or not (`ALL_ROWS_VISIBLE`,
 *   `NO_ROWS_VISIBLE`).
 * - Without a provider (no list publishes visibility) every row counts as
 *   visible, which is how the slot behaved before.
 *
 * Rows read it through a subscription, so a scroll re-renders only the
 * slots whose visibility changed, not the memoised verse rows.
 */
import {
  createContext,
  useCallback,
  useContext,
  useState,
  useSyncExternalStore,
} from 'react';

export interface RowVisibility {
  isVisible(rowKey: string): boolean;
  subscribe(listener: () => void): () => void;
}

function unsubscribeNothing(): void {
  // A fixed visibility never changes, so there is nothing to undo.
}
const noSubscription = () => unsubscribeNothing;

export const ALL_ROWS_VISIBLE: RowVisibility = {
  isVisible: () => true,
  subscribe: noSubscription,
};

export const NO_ROWS_VISIBLE: RowVisibility = {
  isVisible: () => false,
  subscribe: noSubscription,
};

export class RowVisibilityStore implements RowVisibility {
  private visible = new Set<string>();
  private listeners = new Set<() => void>();

  isVisible = (rowKey: string): boolean => this.visible.has(rowKey);

  /** The keys of the rows on screen, as a stable string (`a,b`). @ai */
  visibleRowsKey = (): string => [...this.visible].join(',');

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  /** Replaces the visible rows, e.g. from `onViewableItemsChanged`. */
  setVisibleRows(rowKeys: Iterable<string>): void {
    const next = new Set(rowKeys);
    if (
      next.size === this.visible.size &&
      [...next].every(key => this.visible.has(key))
    ) {
      return;
    }
    this.visible = next;
    this.listeners.forEach(listener => listener());
  }
}

export const RowVisibilityContext =
  createContext<RowVisibility>(ALL_ROWS_VISIBLE);

/** Whether the row `rowKey` is on screen; true when no list says otherwise. */
export function useRowVisible(rowKey: string): boolean {
  const visibility = useContext(RowVisibilityContext);
  return useSyncExternalStore(visibility.subscribe, () =>
    visibility.isVisible(rowKey),
  );
}

export interface ListRowVisibility {
  /** The value for `RowVisibilityContext.Provider` around the list. */
  visibility: RowVisibility;
  /** The list's `onViewableItemsChanged`, or call it from the list's own. */
  onViewableItemsChanged: (info: {
    viewableItems: ReadonlyArray<{key: string}>;
  }) => void;
  /** The rows the list reports on screen, whether or not `active`. @ai */
  rows: RowVisibilityStore;
}

/**
 * A FlashList's row visibility. While `active` is false (e.g. the list stays
 * mounted behind a minimised player) no row counts as visible.
 */
export function useListRowVisibility(active = true): ListRowVisibility {
  const [store] = useState(() => new RowVisibilityStore());
  const onViewableItemsChanged = useCallback<
    ListRowVisibility['onViewableItemsChanged']
  >(
    ({viewableItems}) =>
      store.setVisibleRows(viewableItems.map(token => token.key)),
    [store],
  );
  return {
    visibility: active ? store : NO_ROWS_VISIBLE,
    onViewableItemsChanged,
    rows: store, // @ai
  };
}
