// @ai-generated
import {currentLanguage} from './language';
import {getLanguageConfig, type AppLanguage, type UiFont} from './languages';

export type UiFontFamily =
  | 'Manrope-Regular'
  | 'Manrope-Bold'
  | 'Manrope-Medium'
  | 'Manrope-SemiBold'
  | 'Manrope-Light'
  | 'Manrope-ExtraLight'
  | 'Manrope-ExtraBold';

type BundledFontMap = Record<UiFontFamily, number>;

const loadManropeFontFiles = (): BundledFontMap => ({
  'Manrope-Regular': require('@/assets/fonts/Manrope-Regular.ttf'),
  'Manrope-Bold': require('@/assets/fonts/Manrope-Bold.ttf'),
  'Manrope-Medium': require('@/assets/fonts/Manrope-Medium.ttf'),
  'Manrope-SemiBold': require('@/assets/fonts/Manrope-SemiBold.ttf'),
  'Manrope-Light': require('@/assets/fonts/Manrope-Light.ttf'),
  'Manrope-ExtraLight': require('@/assets/fonts/Manrope-ExtraLight.ttf'),
  'Manrope-ExtraBold': require('@/assets/fonts/Manrope-ExtraBold.ttf'),
});

// Lazily resolved so only the active language's bundled typeface assets are
// referenced, and `'system'` scripts (Bengali, Devanagari, Tamil, Malayalam,
// extended Latin, etc.) add 0 MB extra font binary bloat.
const fontLoaders: Record<UiFont, () => Partial<BundledFontMap>> = {
  manrope: loadManropeFontFiles,
  // Manrope has no Arabic glyphs. In Arabic/Urdu/Persian mode the Manrope
  // aliases resolve to the matching IBM Plex Sans Arabic weight so existing
  // styles need no changes. Plex Sans Arabic has no ExtraBold; Bold is closest.
  plexSansArabic: () => ({
    'Manrope-Regular': require('@/assets/fonts/IBMPlexSansArabic-Regular.ttf'),
    'Manrope-Bold': require('@/assets/fonts/IBMPlexSansArabic-Bold.ttf'),
    'Manrope-Medium': require('@/assets/fonts/IBMPlexSansArabic-Medium.ttf'),
    'Manrope-SemiBold': require('@/assets/fonts/IBMPlexSansArabic-SemiBold.ttf'),
    'Manrope-Light': require('@/assets/fonts/IBMPlexSansArabic-Light.ttf'),
    'Manrope-ExtraLight': require('@/assets/fonts/IBMPlexSansArabic-ExtraLight.ttf'),
    'Manrope-ExtraBold': require('@/assets/fonts/IBMPlexSansArabic-Bold.ttf'),
  }),
  // Non-Latin / extended-Latin scripts rely on OS system-font fallback (e.g.
  // Kohinoor Bangla / Noto Sans Indic on iOS/Android) with 0 MB extra font
  // binaries. Keep the already-bundled Manrope weight files registered so
  // styles using `fontFamily: 'Manrope-Bold'` / `'Manrope-SemiBold'` /
  // `'Manrope-Medium'` without an explicit `fontWeight` still cascade their
  // weight trait onto the OS fallback typeface instead of flattening to 400.
  system: loadManropeFontFiles,
};

/** Returns the Expo `useFonts` map for `language`. */
export function getUiFontFiles(
  language: AppLanguage = currentLanguage,
): Partial<BundledFontMap> {
  return fontLoaders[getLanguageConfig(language).uiFont]();
}

/** True when `language` uses OS system-font fallback instead of a bundled UI font. */
export function usesSystemUiFont(
  language: AppLanguage = currentLanguage,
): boolean {
  return getLanguageConfig(language).fontStrategy === 'systemFallback';
}

/**
 * Resolves a Manrope alias to `undefined` (OS system font) when `language`
 * uses `fontStrategy: 'systemFallback'`, or keeps the bundled alias for
 * Manrope / IBM Plex Sans Arabic.
 */
export function resolveUiFontFamily(
  family: UiFontFamily,
  language: AppLanguage = currentLanguage,
): UiFontFamily | undefined {
  return usesSystemUiFont(language) ? undefined : family;
}

/**
 * Drops letter spacing for scripts in `NO_LETTER_SPACING_SCRIPTS` (Arabic,
 * Bengali, Devanagari, Tamil, Malayalam, Thaana) where tracking breaks joining
 * or detaches Indic matras/conjuncts.
 */
export function uiLetterSpacing(
  value: number,
  language: AppLanguage = currentLanguage,
): number {
  return getLanguageConfig(language).allowsLetterSpacing ? value : 0;
}

export const uiFontFiles = getUiFontFiles(currentLanguage);
