// @ai-generated
/**
 * Lets a view inside a sheet take the sheet's back press (Android's back
 * button or gesture, and the sheet's own back row) before the sheet steps
 * back or closes: Community Reflections steps from a post's comments back
 * to the list, the comments from a report form back to the comments.
 *
 * A handler answers true when it handled the press. Handlers register once,
 * on mount, and the newest is asked first, so a view opened later (the
 * comments, inside the list) goes before the one that opened it. A view's
 * own back control asks the same handlers (useSheetBackPress), so every
 * Back steps back the same way. Outside a sheet that offers this,
 * useSheetBack does nothing.
 *
 * A view holding text the reader wrote also tells the sheet
 * (useSheetDraftGuard), so a swipe or a backdrop tap asks before closing
 * the sheet over it.
 */
import {createContext, useContext, useEffect, useMemo, useRef} from 'react';
import type {ActionSheetProps} from 'react-native-actions-sheet';

export type SheetBackHandler = () => boolean;

type Unregister = () => void;

interface SheetDraft {
  has: () => boolean;
  discard: () => void;
}

export interface SheetBackStack {
  register: (handler: SheetBackHandler) => Unregister;
  /** Asks the handlers, newest first; true when one handled it. */
  handle: () => boolean;
  /** Registers whether a view holds a draft closing would throw away. */
  registerDraft: (draft: SheetDraft) => Unregister;
  /** Whether any view holds such a draft. */
  hasDraft: () => boolean;
  /** The reader chose to throw them away. */
  discardDrafts: () => void;
}

export const SheetBackContext = createContext<SheetBackStack | null>(null);

export type SheetCloseRequest = Parameters<
  NonNullable<ActionSheetProps['onRequestClose']>
>[0];
/**
 * Why a sheet is asked to close, besides a swipe: the library's
 * CloseRequestType, which its package entry does not export.
 */
export const SHEET_CLOSE = {
  /** Android's back button or gesture, or a hardware keyboard's Escape. */
  BACK_PRESS: 1 as SheetCloseRequest,
  TOUCH_BACKDROP: 2 as SheetCloseRequest,
} as const;

/** Asks `handler` first when the sheet is asked to go back. */
export function useSheetBack(handler: SheetBackHandler): void {
  const stack = useContext(SheetBackContext);
  const latest = useRef(handler);
  latest.current = handler;
  useEffect(() => {
    if (!stack) return undefined;
    return stack.register(() => latest.current());
  }, [stack]);
}

/**
 * For a view's own back control: asks the sheet's handlers, newest first,
 * and answers whether one handled it (always false outside such a sheet).
 */
export function useSheetBackPress(): () => boolean {
  const stack = useContext(SheetBackContext);
  return useMemo(() => () => stack?.handle() ?? false, [stack]);
}

/**
 * Tells the sheet whether this view holds a draft closing would lose.
 * `onDiscard`: the reader chose to; for a draft that is saved.
 */
export function useSheetDraftGuard(
  hasDraft: () => boolean,
  onDiscard?: () => void,
): void {
  const stack = useContext(SheetBackContext);
  const latest = useRef({hasDraft, onDiscard});
  latest.current = {hasDraft, onDiscard};
  useEffect(() => {
    if (!stack) return undefined;
    return stack.registerDraft({
      has: () => latest.current.hasDraft(),
      discard: () => latest.current.onDiscard?.(),
    });
  }, [stack]);
}

function removeFrom<T>(list: T[], item: T): void {
  const index = list.lastIndexOf(item);
  if (index >= 0) list.splice(index, 1);
}

/** For a sheet: the registered handlers and drafts, given to its views. */
export function useSheetBackStack(): SheetBackStack {
  return useMemo(() => {
    const handlers: SheetBackHandler[] = [];
    const drafts: SheetDraft[] = [];
    return {
      register: handler => {
        handlers.push(handler);
        return () => removeFrom(handlers, handler);
      },
      handle: () => {
        for (let index = handlers.length - 1; index >= 0; index -= 1) {
          if (handlers[index]()) return true;
        }
        return false;
      },
      registerDraft: draft => {
        drafts.push(draft);
        return () => removeFrom(drafts, draft);
      },
      hasDraft: () => drafts.some(draft => draft.has()),
      discardDrafts: () =>
        drafts.filter(draft => draft.has()).forEach(draft => draft.discard()),
    };
  }, []);
}
