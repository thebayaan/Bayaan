// @ai-generated
import {startQuickIdentify} from './quickIdentify';

/**
 * Opens "Which ayah?" from outside the app: the iOS control, the Siri phrase
 * and the bayaan://which-ayah link. It listens with a card at the top and
 * opens the ayah in the Mushaf as soon as it is placed (quickIdentify.ts).
 * Nothing happens where recitation is not available, or when Which ayah? is
 * already listening (a second press of the control).
 */
export function openWhichAyah(): void {
  void startQuickIdentify();
}
