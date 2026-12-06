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
  it('loads bundled Manrope assets for Latin languages', () => {
    for (const lang of ['en', 'id', 'tr', 'fr', 'ms'] as const) {
      const files = getUiFontFiles(lang);
      expect(Object.keys(files)).toContain('Manrope-Regular');
      expect(Object.keys(files)).toContain('Manrope-Bold');
      expect(usesSystemUiFont(lang)).toBe(false);
      expect(resolveUiFontFamily('Manrope-SemiBold', lang)).toBe(
        'Manrope-SemiBold',
      );
    }
  });

  it('loads bundled IBM Plex Sans Arabic assets for Arabic and Urdu', () => {
    for (const lang of ['ar', 'ur'] as const) {
      const files = getUiFontFiles(lang);
      expect(Object.keys(files)).toContain('Manrope-Regular');
      expect(Object.keys(files)).toContain('Manrope-SemiBold');
      expect(usesSystemUiFont(lang)).toBe(false);
      expect(resolveUiFontFamily('Manrope-Regular', lang)).toBe(
        'Manrope-Regular',
      );
    }
  });

  it('uses OS system-font fallback (0 bundled font files, undefined family) for Bengali', () => {
    expect(getUiFontFiles('bn')).toEqual({});
    expect(usesSystemUiFont('bn')).toBe(true);
    expect(resolveUiFontFamily('Manrope-Regular', 'bn')).toBeUndefined();
    expect(resolveUiFontFamily('Manrope-Bold', 'bn')).toBeUndefined();
  });

  it('drops forced letterSpacing for cursive and Indic scripts in NO_LETTER_SPACING_SCRIPTS', () => {
    expect(NO_LETTER_SPACING_SCRIPTS).toEqual(
      expect.arrayContaining(['Arab', 'Beng', 'Deva', 'Taml', 'Mlym', 'Thaa']),
    );
    expect(uiLetterSpacing(1.2, 'ar')).toBe(0);
    expect(uiLetterSpacing(1.2, 'ur')).toBe(0);
    expect(uiLetterSpacing(1.2, 'bn')).toBe(0);
    expect(uiLetterSpacing(-0.5, 'bn')).toBe(0);
    expect(uiLetterSpacing(1.2, 'en')).toBe(1.2);
    expect(uiLetterSpacing(1.2, 'tr')).toBe(1.2);
    expect(uiLetterSpacing(1.2, 'fr')).toBe(1.2);
    expect(LANGUAGES.bn.allowsLetterSpacing).toBe(false);
  });
});
