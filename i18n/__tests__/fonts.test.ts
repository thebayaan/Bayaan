// @ai-generated
jest.mock('../language', () => ({currentLanguage: 'en'}));

import {
  getUiFontFiles,
  resolveUiFontFamily,
  uiLetterSpacing,
  usesSystemUiFont,
} from '../fonts';
import {LANGUAGES, NO_LETTER_SPACING_SCRIPTS} from '../languages';

describe('i18n/fonts', () => {
  it('loads bundled Manrope assets for Manrope-covered Latin and Cyrillic languages', () => {
    for (const lang of [
      'en',
      'id',
      'tr',
      'fr',
      'ms',
      'es',
      'de',
      'ru',
      'sw',
      'bs',
      'nl',
    ] as const) {
      const files = getUiFontFiles(lang);
      expect(Object.keys(files)).toContain('Manrope-Regular');
      expect(Object.keys(files)).toContain('Manrope-Bold');
      expect(usesSystemUiFont(lang)).toBe(false);
      expect(resolveUiFontFamily('Manrope-SemiBold', lang)).toBe(
        'Manrope-SemiBold',
      );
    }
  });

  it('loads bundled IBM Plex Sans Arabic assets for Arabic, Urdu, and Persian', () => {
    for (const lang of ['ar', 'ur', 'fa'] as const) {
      const files = getUiFontFiles(lang);
      expect(Object.keys(files)).toContain('Manrope-Regular');
      expect(Object.keys(files)).toContain('Manrope-SemiBold');
      expect(usesSystemUiFont(lang)).toBe(false);
      expect(resolveUiFontFamily('Manrope-Regular', lang)).toBe(
        'Manrope-Regular',
      );
    }
  });

  it('keeps Manrope weights loaded for systemFallback languages so OS fallback preserves bold/semibold weight cascading', () => {
    for (const lang of ['bn', 'hi', 'ha', 'uz', 'ml', 'ta'] as const) {
      const files = getUiFontFiles(lang);
      expect(Object.keys(files)).toContain('Manrope-Regular');
      expect(Object.keys(files)).toContain('Manrope-Bold');
      expect(Object.keys(files)).toContain('Manrope-SemiBold');
      expect(usesSystemUiFont(lang)).toBe(true);
      expect(resolveUiFontFamily('Manrope-Regular', lang)).toBeUndefined();
      expect(resolveUiFontFamily('Manrope-Bold', lang)).toBeUndefined();
    }
  });

  it('drops forced letterSpacing for cursive and Indic scripts in NO_LETTER_SPACING_SCRIPTS', () => {
    expect(NO_LETTER_SPACING_SCRIPTS).toEqual(
      expect.arrayContaining(['Arab', 'Beng', 'Deva', 'Taml', 'Mlym', 'Thaa']),
    );
    expect(uiLetterSpacing(1.2, 'ar')).toBe(0);
    expect(uiLetterSpacing(1.2, 'ur')).toBe(0);
    expect(uiLetterSpacing(1.2, 'fa')).toBe(0);
    expect(uiLetterSpacing(1.2, 'bn')).toBe(0);
    expect(uiLetterSpacing(-0.5, 'bn')).toBe(0);
    expect(uiLetterSpacing(1.2, 'hi')).toBe(0);
    expect(uiLetterSpacing(1.2, 'ml')).toBe(0);
    expect(uiLetterSpacing(1.2, 'ta')).toBe(0);
    expect(uiLetterSpacing(1.2, 'en')).toBe(1.2);
    expect(uiLetterSpacing(1.2, 'tr')).toBe(1.2);
    expect(uiLetterSpacing(1.2, 'fr')).toBe(1.2);
    expect(uiLetterSpacing(1.2, 'ru')).toBe(1.2);
    expect(LANGUAGES.bn.allowsLetterSpacing).toBe(false);
    expect(LANGUAGES.hi.allowsLetterSpacing).toBe(false);
    expect(LANGUAGES.ml.allowsLetterSpacing).toBe(false);
    expect(LANGUAGES.ta.allowsLetterSpacing).toBe(false);
  });
});
