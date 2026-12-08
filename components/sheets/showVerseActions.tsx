// @ai-generated
import type {SheetProps} from 'react-native-actions-sheet';
import {showSheet} from './sheetControl';
import {
  isNativeSwiftUISheetsEnabled,
  showNativeVerseActions,
} from '@/services/mushaf/nativeMushafBridge';

type VerseActionsPayload = NonNullable<SheetProps<'verse-actions'>['payload']>;

/**
 * Opens the verse actions sheet: pure native SwiftUI sheet (`BayaanVerseActionsHost`)
 * on iOS when `BayaanCore` is available, falling back to `showSheet` elsewhere.
 */
export function showVerseActions(payload: VerseActionsPayload): Promise<void> {
  if (isNativeSwiftUISheetsEnabled()) {
    return showNativeVerseActions(payload).catch(error => {
      console.warn('[showVerseActions] Native SwiftUI sheet failed, falling back:', error);
      return showSheet('verse-actions', {payload}).then(
        () => undefined,
        () => undefined,
      );
    });
  }
  return showSheet('verse-actions', {payload}).then(
    () => undefined,
    error => {
      console.warn('[showVerseActions] Failed to show sheet:', error);
    },
  );
}
