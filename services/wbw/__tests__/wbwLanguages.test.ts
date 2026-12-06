// @ai-generated
import {LANGUAGES, SHIPPED_LANGUAGES} from '@/i18n/languages';
import {
  WBW_BUNDLED_LANGUAGE,
  WBW_ON_DEMAND_LANGUAGES,
  WBW_SUPPORTED_LANGUAGES,
  WBW_SUPPORTED_LANGUAGE_CODES,
  getWbwGlossDirection,
  getWbwLanguageConfig,
  isWbwGlossRTL,
  isWbwOnDemandLanguage,
  isWbwSupportedLanguage,
  resolveWbwLanguage,
} from '../wbwLanguages';

const fetchScript = require('../../../scripts/fetch-wbw-translations.js') as {
  SHIPPED_WBW_LANGUAGES: Record<
    string,
    {
      quranComLang: string;
      resourceId: number;
      direction: 'ltr' | 'rtl';
      script: string;
      bundled: boolean;
    }
  >;
  ALL_SHIPPED_WBW_CODES: readonly string[];
  ON_DEMAND_WBW_CODES: readonly string[];
  parseArgs: (argv: string[]) => {
    list: boolean;
    allShipped: boolean;
    onDemand: boolean;
    cleanJson: boolean;
    force: boolean;
    languages: string[];
    chapters: {start: number; end: number};
    isBatch: boolean;
  };
  parseChapterRange: (spec: string | null) => {start: number; end: number};
};

describe('wbwLanguages registry', () => {
  it('includes exactly the 8 live-verified Quran.com v4 shipped languages and excludes ar', () => {
    expect(WBW_BUNDLED_LANGUAGE).toBe('en');
    expect(WBW_ON_DEMAND_LANGUAGES).toEqual([
      'ur',
      'id',
      'bn',
      'tr',
      'fa',
      'hi',
      'ta',
    ]);
    expect(WBW_SUPPORTED_LANGUAGE_CODES).toEqual([
      'en',
      'ur',
      'id',
      'bn',
      'tr',
      'fa',
      'hi',
      'ta',
    ]);
    expect(isWbwSupportedLanguage('ar')).toBe(false);
    expect(isWbwOnDemandLanguage('ar')).toBe(false);
    expect(getWbwLanguageConfig('ar')).toBeNull();
  });

  it('matches i18n/languages.ts direction and script for every supported language', () => {
    for (const code of WBW_SUPPORTED_LANGUAGE_CODES) {
      expect(SHIPPED_LANGUAGES).toContain(code);
      const wbw = WBW_SUPPORTED_LANGUAGES[code];
      const app = LANGUAGES[code];
      expect(wbw.code).toBe(code);
      expect(wbw.direction).toBe(app.direction);
      expect(wbw.script).toBe(app.script);
      expect(wbw.bundled).toBe(code === 'en');
    }
  });

  it('marks only ur and fa as RTL gloss languages; ar and LTR/unsupported languages are LTR', () => {
    expect(getWbwGlossDirection('ur')).toBe('rtl');
    expect(isWbwGlossRTL('ur')).toBe(true);
    expect(getWbwGlossDirection('fa')).toBe('rtl');
    expect(isWbwGlossRTL('fa')).toBe(true);

    for (const ltrCode of [
      'en',
      'ar',
      'id',
      'bn',
      'tr',
      'hi',
      'ta',
      'fr',
      'de',
      'ru',
      'ms',
      'es',
      'bs',
      'nl',
      'sw',
      'ha',
      'uz',
      'ml',
    ]) {
      expect(getWbwGlossDirection(ltrCode)).toBe('ltr');
      expect(isWbwGlossRTL(ltrCode)).toBe(false);
    }
  });

  it('resolves unsupported locales, ar, and empty/region codes cleanly', () => {
    expect(resolveWbwLanguage('ar')).toBe('en');
    expect(resolveWbwLanguage('en')).toBe('en');
    expect(resolveWbwLanguage('en-US')).toBe('en');
    expect(resolveWbwLanguage('ur-PK')).toBe('ur');
    expect(resolveWbwLanguage('FA')).toBe('fa');
    expect(resolveWbwLanguage('id_ID')).toBe('id');
    expect(resolveWbwLanguage(null)).toBe('en');
    expect(resolveWbwLanguage(undefined)).toBe('en');
    expect(resolveWbwLanguage('')).toBe('en');

    const unsupportedShipped = [
      'fr',
      'ms',
      'es',
      'de',
      'ru',
      'sw',
      'ha',
      'uz',
      'bs',
      'nl',
      'ml',
    ];
    for (const code of unsupportedShipped) {
      expect(isWbwSupportedLanguage(code)).toBe(false);
      expect(isWbwOnDemandLanguage(code)).toBe(false);
      expect(resolveWbwLanguage(code)).toBe('en');
    }
  });

  it('stays in lockstep with scripts/fetch-wbw-translations.js', () => {
    expect(fetchScript.ALL_SHIPPED_WBW_CODES).toEqual(
      WBW_SUPPORTED_LANGUAGE_CODES,
    );
    expect(fetchScript.ON_DEMAND_WBW_CODES).toEqual(WBW_ON_DEMAND_LANGUAGES);

    for (const code of WBW_SUPPORTED_LANGUAGE_CODES) {
      const expected = WBW_SUPPORTED_LANGUAGES[code];
      const scriptEntry = fetchScript.SHIPPED_WBW_LANGUAGES[code];
      expect(scriptEntry).toEqual({
        quranComLang: expected.quranComLang,
        resourceId: expected.quranComResourceId,
        direction: expected.direction,
        script: expected.script,
        bundled: expected.bundled,
      });
    }
  });

  it('fetch-wbw-translations CLI parses --all-shipped, --on-demand, batch --language, and rejects ar/unsupported', () => {
    expect(
      fetchScript.parseArgs(['node', 'script', '--all-shipped']),
    ).toMatchObject({
      allShipped: true,
      isBatch: true,
      languages: [...WBW_SUPPORTED_LANGUAGE_CODES],
      chapters: {start: 1, end: 114},
    });

    expect(
      fetchScript.parseArgs(['node', 'script', '--on-demand', '--clean-json']),
    ).toMatchObject({
      onDemand: true,
      cleanJson: true,
      isBatch: true,
      languages: [...WBW_ON_DEMAND_LANGUAGES],
    });

    expect(
      fetchScript.parseArgs([
        'node',
        'script',
        '--language',
        'ur,id,bn',
        '--chapters',
        '1-3',
      ]),
    ).toMatchObject({
      isBatch: true,
      languages: ['ur', 'id', 'bn'],
      chapters: {start: 1, end: 3},
    });

    expect(() =>
      fetchScript.parseArgs(['node', 'script', '--language', 'ar']),
    ).toThrow(/Unsupported Quran\.com v4 WBW language/);

    expect(() =>
      fetchScript.parseArgs(['node', 'script', '--language', 'fr']),
    ).toThrow(/Unsupported Quran\.com v4 WBW language/);

    expect(
      fetchScript.parseArgs(['node', 'script', '--language', 'fr', '--force'])
        .languages,
    ).toEqual(['fr']);
  });
});
