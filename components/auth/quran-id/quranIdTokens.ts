// @ai-generated
/**
 * "Sign in with Quran ID" tokens from the Quran Foundation partner kit v1.0
 * (code/tokens/quran-id.css and code/web/quran-id.css). Use these values as
 * they are: the kit forbids deriving other tints, shades or sizes.
 */

export type QuranIdButtonVariant = 'green' | 'dark' | 'white' | 'black';
export type QuranIdButtonSize = 'lg' | 'md' | 'sm';

/** Button heights in points. The one 237 x 48 artwork, scaled; 32 is the floor. */
export const QURAN_ID_BUTTON_HEIGHT: Record<QuranIdButtonSize, number> = {
  lg: 48,
  md: 40,
  sm: 32,
};

/** Minimum tap target. The pill keeps its size; transparent padding makes up the rest. */
export const QURAN_ID_TAP_MIN = 44;

/** Transparent padding above and below a pill of this size to reach the tap target. */
export function quranIdTapPadding(size: QuranIdButtonSize): number {
  return Math.max(0, (QURAN_ID_TAP_MIN - QURAN_ID_BUTTON_HEIGHT[size]) / 2);
}

/** Clear space: half the button height on every side. Nothing sits inside it. */
export function quranIdClearSpace(size: QuranIdButtonSize): number {
  return QURAN_ID_BUTTON_HEIGHT[size] / 2;
}

/** Keyboard focus ring: 3pt solid, offset 3pt, brighter green on dark surfaces. */
export const QURAN_ID_FOCUS_RING = {
  width: 3,
  offset: 3,
  light: '#0B7557',
  dark: '#1BDAA5',
} as const;

/**
 * Pressed is `brightness(.88)` with `scale(.985)`. Brightness multiplies each
 * channel by .88, which is the same as covering the pill with black at 12%.
 */
export const QURAN_ID_PRESSED_OVERLAY = 'rgba(0, 0, 0, 0.12)';
export const QURAN_ID_PRESSED_SCALE = 0.985;
export const QURAN_ID_DISABLED_OPACITY = 0.5;

/**
 * Dark and Black almost disappear on dark surfaces (1.14:1 and 1.22:1). The
 * kit says never to use them there and recommends Green on dark (White is the
 * alternative), so in dark mode this falls back to those two.
 */
export function resolveQuranIdVariant(
  variant: QuranIdButtonVariant,
  isDarkMode: boolean,
): QuranIdButtonVariant {
  if (!isDarkMode) return variant;
  if (variant === 'dark') return 'green';
  if (variant === 'black') return 'white';
  return variant;
}
