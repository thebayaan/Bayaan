// @ai-generated
import {SheetManager} from 'react-native-actions-sheet';
import {RECITATION_AVAILABLE} from '../recitationAvailability';
import {useAyahIdentifyStore} from '@/store/ayahIdentifyStore';

/**
 * Opens "Which ayah?" from outside the app: the iOS control, the Siri phrase
 * and the bayaan://which-ayah link. The sheet starts listening as it opens.
 * Nothing happens where recitation is not available, or when the sheet is
 * already open and listening (a second press of the control).
 * @returns whether the sheet was asked to open
 */
export function openWhichAyah(): boolean {
  if (!RECITATION_AVAILABLE) return false;
  if (useAyahIdentifyStore.getState().status !== 'idle') return false;
  void SheetManager.show('which-ayah');
  return true;
}
