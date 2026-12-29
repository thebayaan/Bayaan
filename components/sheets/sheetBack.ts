// @ai-generated
/**
 * Lets a view inside a sheet take the sheet's back press (Android's back
 * button or gesture, and the sheet's own back row) before the sheet steps
 * back or closes: Community Reflections steps from a post's comments back
 * to the list, the comments from a report form back to the comments.
 *
 * A handler answers true when it handled the press. Handlers register once,
 * on mount, and the newest is asked first, so a view opened later (the
 * comments, inside the list) goes before the one that opened it. Outside a
 * sheet that offers this, useSheetBack does nothing.
 */
import {createContext, useContext, useEffect, useMemo, useRef} from 'react';
import type {AdaptiveActionSheetProps} from './AdaptiveActionSheet';

export type SheetBackHandler = () => boolean;

type RegisterSheetBack = (handler: SheetBackHandler) => () => void;

export const SheetBackContext = createContext<RegisterSheetBack | null>(null);

// Why a sheet is asked to close (the library's CloseRequestType, which its
// package entry does not export): a swipe, a backdrop tap, or BACK_PRESS:
// Android's back button, its back gesture or a hardware keyboard's Escape.
export type SheetCloseRequest = Parameters<
  NonNullable<AdaptiveActionSheetProps['onRequestClose']>
>[0];
export const SHEET_BACK_PRESS = 1 as SheetCloseRequest;

/** Asks `handler` first when the sheet is asked to go back. */
export function useSheetBack(handler: SheetBackHandler): void {
  const register = useContext(SheetBackContext);
  const latest = useRef(handler);
  latest.current = handler;
  useEffect(() => {
    if (!register) return undefined;
    return register(() => latest.current());
  }, [register]);
}

/** For a sheet: the registered handlers; `handle` asks the newest first. */
export function useSheetBackStack(): {
  register: RegisterSheetBack;
  handle: () => boolean;
} {
  return useMemo(() => {
    const handlers: SheetBackHandler[] = [];
    return {
      register: handler => {
        handlers.push(handler);
        return () => {
          const index = handlers.lastIndexOf(handler);
          if (index >= 0) handlers.splice(index, 1);
        };
      },
      handle: () => {
        for (let index = handlers.length - 1; index >= 0; index -= 1) {
          if (handlers[index]()) return true;
        }
        return false;
      },
    };
  }, []);
}
