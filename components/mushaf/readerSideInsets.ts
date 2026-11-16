// @ai-generated
// Qariah (TECH_DEBT #386, issue #902): the reader's side insets in the Arabic UI.
//
// `getMushafLayout()` and `useSafeAreaInsets()` give PHYSICAL left and right
// insets: in landscape, the side navigation bar and the cutout. The app calls
// `I18nManager.swapLeftAndRightInRTL(true)` (i18n/language.ts), so in a tree
// laid out right to left, React Native reads the `left` style keys (`left`,
// `paddingLeft`, `marginLeft`) as the START side, which is the physical right.
// A physical inset written to `left` then lands on the wrong side: on the
// Pixel 3 in Arabic, rotation 1, the page went under the navigation bar on
// the right and left a blank strip of the bar's width on the left.
//
// A node that must keep right-to-left order for its children (verse rows,
// the header buttons) takes its insets through `sideInsetsFor`. A node whose
// children use physical coordinates (a Skia page) takes `direction: 'ltr'`.
import {I18nManager} from 'react-native';
import {isRTL} from '@/utils/rtl';

export interface SideInsets {
  left: number;
  right: number;
}

/**
 * The values to write to the `left` and `right` style keys of a node that is
 * laid out right to left when `rtl` is true, so that each physical inset
 * lands on its own physical side.
 */
export function sideInsetsFor(insets: SideInsets, rtl: boolean): SideInsets {
  return rtl
    ? {left: insets.right, right: insets.left}
    : {left: insets.left, right: insets.right};
}

/**
 * The layout direction of the page pagers and their pages: the native
 * direction (pagerDirection.ts, TECH_DEBT #315).
 */
export function pagerTreeIsRTL(): boolean {
  return I18nManager.isRTL;
}

/**
 * The layout direction of the reader screen outside the pagers: the app
 * language (the root view sets `appLayoutDirection`). Callers also set
 * `direction` from it, so the swap and the layout cannot disagree.
 */
export function screenTreeIsRTL(): boolean {
  return isRTL;
}
