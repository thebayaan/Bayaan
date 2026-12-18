// @ai-generated
import {startQuickIdentify} from './quickIdentify';

/**
 * Opens "Which ayah?" from outside the app: the iOS control, the Siri phrase
 * and the bayaan://which-ayah link. In the app it listens with a card at the
 * top and opens the ayah in the Mushaf as soon as it is placed; from the
 * iOS 18 control (`background`) it listens without opening the app, and the
 * Live Activity names the ayah (quickIdentify.ts). Nothing happens where
 * recitation is not available, or when Which ayah? is already listening.
 */
export async function openWhichAyah(
  options: {background?: boolean} = {},
): Promise<void> {
  await startQuickIdentify(options);
}
