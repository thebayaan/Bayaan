// @ai-generated
/**
 * Counts reading time for the content a screen shows (see
 * services/analytics/qf/qfContentTime.ts). `content` null while it loads
 * or is empty: nothing counts then. `isFront` says whether nothing
 * covers the screen; `useSheetFront` and `useScreenFront` give the usual
 * ones.
 */
import {useCallback, useEffect, useRef} from 'react';
import {qfAnalytics} from '@/services/analytics/qf';
import {guarded} from '@/services/analytics/qf/guarded';
import {
  playerInFront,
  screenUncovered,
  sheetInFront,
} from '@/services/analytics/qf/qfFront';
import type {
  QfContent,
  QfContentHandle,
} from '@/services/analytics/qf/qfContentTime';

// The sheet and navigation hooks, required on first use: the actions-sheet
// module loads the worklets native runtime, which Jest suites rendering a
// screen without mocking it do not have. Without the hook, nothing counts.
let sheetIdHook: (() => string | undefined) | undefined;
let focusedHook: (() => boolean) | undefined;

function useSheetId(): string | undefined {
  if (!sheetIdHook) {
    try {
      sheetIdHook = (
        require('react-native-actions-sheet') as typeof import('react-native-actions-sheet')
      ).useSheetIDContext;
    } catch {
      // stays undefined
    }
    sheetIdHook ??= () => undefined;
  }
  return sheetIdHook();
}

function useFocused(): boolean {
  if (!focusedHook) {
    try {
      focusedHook = (require('expo-router') as typeof import('expo-router'))
        .useIsFocused;
    } catch {
      // stays undefined
    }
    focusedHook ??= () => false;
  }
  return focusedHook();
}

export function useQfContentTime(
  content: QfContent | null,
  isFront: () => boolean,
): void {
  const latest = useRef({content, isFront});
  latest.current = {content, isFront};
  const shown = useRef<{
    handle: QfContentHandle;
    timer: typeof qfAnalytics.content;
  } | null>(null);
  const key = content ? `${content.name}:${JSON.stringify(content.props)}` : '';

  useEffect(() => {
    // Screens rendered by tests may mock the facade without a timer.
    const timer = qfAnalytics.content as typeof qfAnalytics.content | undefined;
    if (!timer) return;
    guarded(() => {
      const handle = timer.show(latest.current.content, () =>
        latest.current.isFront(),
      );
      shown.current = {handle, timer};
    });
    return () => {
      const current = shown.current;
      shown.current = null;
      if (current) guarded(current.timer.hide, current.handle);
    };
  }, []);

  useEffect(() => {
    const current = shown.current;
    if (!current) return;
    guarded(() => current.timer.update(current.handle, latest.current.content));
  }, [key]);
}

/** In front while the sheet this content is rendered in is the top one. */
export function useSheetFront(sheetId?: string): () => boolean {
  const contextId = useSheetId();
  const id = sheetId ?? contextId;
  return useCallback(() => !!id && sheetInFront(id), [id]);
}

/** In front while the screen is focused and no sheet or player covers it. */
export function useScreenFront(): () => boolean {
  const focused = useFocused();
  const ref = useRef(focused);
  ref.current = focused;
  return useCallback(() => ref.current && screenUncovered(), []);
}

/** In front while the full player is open and no sheet covers it. */
export function usePlayerFront(): () => boolean {
  return playerInFront;
}
