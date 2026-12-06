// @ai-generated
import {AVAILABLE_TAFASEER} from '@/data/availableTafaseer';
import {AVAILABLE_TRANSLATIONS} from '@/data/availableTranslations';
import {BUNDLED_TRANSLATIONS} from '@/types/translation';
import {
  LANGUAGES,
  SHIPPED_LANGUAGES,
  SUPPORTED_LANGUAGES,
  type AppLanguage,
} from '../languages';
import {
  BUNDLED_TAFSEER_ID,
  DEFAULT_TRANSLATION_ID,
  RECOMMENDED_CONTENT_BY_LANGUAGE,
  getRecommendedContentForLanguage,
  getRecommendedDownloadsForLanguage,
  isRecommendedTafseer,
  isRecommendedTranslation,
} from '../recommendedContent';

const REMOTE_TRANSLATIONS_BY_ID = new Map(
  AVAILABLE_TRANSLATIONS.map(e => [e.identifier, e]),
);
const TAFSEER_BY_ID = new Map(AVAILABLE_TAFASEER.map(e => [e.identifier, e]));

describe('catalog cleanup invariants', () => {
  it('removes Buckwalter ASCII quran-buck and leaves 0 Arabic translations', () => {
    expect(REMOTE_TRANSLATIONS_BY_ID.has('quran-buck')).toBe(false);
    const arabicTranslations = AVAILABLE_TRANSLATIONS.filter(
      e => e.language === 'ar',
    );
    expect(arabicTranslations).toEqual([]);
  });

  it('fixes ba.mehanovic to Bosnian (bs) with no stray ba language code', () => {
    const mehanovic = REMOTE_TRANSLATIONS_BY_ID.get('ba.mehanovic');
    expect(mehanovic).toBeDefined();
    expect(mehanovic?.language).toBe('bs');

    const strayBashkir = AVAILABLE_TRANSLATIONS.filter(
      e => e.language === 'ba',
    );
    expect(strayBashkir).toEqual([]);

    const bosnianIds = AVAILABLE_TRANSLATIONS.filter(
      e => e.language === 'bs',
    ).map(e => e.identifier);
    expect(bosnianIds).toEqual(
      expect.arrayContaining(['bs.korkut', 'bs.mlivo', 'ba.mehanovic']),
    );
  });

  it('has unique identifiers across availableTranslations and availableTafaseer', () => {
    expect(REMOTE_TRANSLATIONS_BY_ID.size).toBe(AVAILABLE_TRANSLATIONS.length);
    expect(TAFSEER_BY_ID.size).toBe(AVAILABLE_TAFASEER.length);
  });
});

describe('RECOMMENDED_CONTENT_BY_LANGUAGE', () => {
  it('covers every shipped and supported language (20 total)', () => {
    expect(SHIPPED_LANGUAGES).toHaveLength(20);
    expect(Object.keys(RECOMMENDED_CONTENT_BY_LANGUAGE).sort()).toEqual(
      [...SUPPORTED_LANGUAGES].sort(),
    );
    for (const lang of SHIPPED_LANGUAGES) {
      expect(getRecommendedContentForLanguage(lang)).toBeDefined();
    }
  });

  it('sets translationId to null for Arabic and a verified catalog edition for all 19 non-AR languages', () => {
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.ar.translationId).toBeNull();
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.en.translationId).toBe(
      DEFAULT_TRANSLATION_ID,
    );
    expect(BUNDLED_TRANSLATIONS[DEFAULT_TRANSLATION_ID]).toBeDefined();

    for (const lang of SHIPPED_LANGUAGES) {
      if (lang === 'ar' || lang === 'en') continue;
      const {translationId} = RECOMMENDED_CONTENT_BY_LANGUAGE[lang];
      expect(translationId).not.toBeNull();
      const edition = REMOTE_TRANSLATIONS_BY_ID.get(translationId as string);
      expect(edition).toBeDefined();
      expect(edition?.language).toBe(lang);
    }
  });

  it('maps every non-null tafseerId to a verified AVAILABLE_TAFASEER entry matching the language', () => {
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.en.tafseerId).toBe(
      BUNDLED_TAFSEER_ID,
    );
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.ar.tafseerId).toBe('16');
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.ur.tafseerId).toBe('160');
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.bn.tafseerId).toBe('164');
    expect(RECOMMENDED_CONTENT_BY_LANGUAGE.ru.tafseerId).toBe('170');

    for (const lang of SHIPPED_LANGUAGES) {
      const {tafseerId} = RECOMMENDED_CONTENT_BY_LANGUAGE[lang];
      if (tafseerId === null) {
        // Confirm no native tafseer exists in AVAILABLE_TAFASEER for this language yet.
        const matching = AVAILABLE_TAFASEER.filter(
          t =>
            t.language.toLowerCase() ===
            LANGUAGES[lang].englishName.toLowerCase(),
        );
        expect(matching).toEqual([]);
        continue;
      }
      const edition = TAFSEER_BY_ID.get(tafseerId);
      expect(edition).toBeDefined();
      expect(edition?.language.toLowerCase()).toBe(
        LANGUAGES[lang].englishName.toLowerCase(),
      );
    }
  });

  it('identifies recommended translations and tafaseer accurately', () => {
    expect(isRecommendedTranslation('saheeh', 'en')).toBe(true);
    expect(isRecommendedTranslation('clear-quran', 'en')).toBe(false);
    expect(isRecommendedTranslation('id.indonesian', 'id')).toBe(true);
    expect(isRecommendedTranslation('id.muntakhab', 'id')).toBe(false);
    expect(isRecommendedTranslation('quran-buck', 'ar')).toBe(false);

    expect(isRecommendedTafseer('169', 'en')).toBe(true);
    expect(isRecommendedTafseer('16', 'ar')).toBe(true);
    expect(isRecommendedTafseer('14', 'ar')).toBe(false);
    expect(isRecommendedTafseer('160', 'ur')).toBe(true);
    expect(isRecommendedTafseer('164', 'bn')).toBe(true);
    expect(isRecommendedTafseer('170', 'ru')).toBe(true);
    expect(isRecommendedTafseer('169', 'id')).toBe(false);
  });
});

describe('getRecommendedDownloadsForLanguage', () => {
  it('returns no pending downloads for English because saheeh and 169 are bundled', () => {
    const result = getRecommendedDownloadsForLanguage('en', [], []);
    expect(result).toEqual({
      language: 'en',
      translation: null,
      tafseer: null,
      hasPendingDownloads: false,
    });
  });

  it('returns only native tafseer (no translation) for Arabic', () => {
    const pending = getRecommendedDownloadsForLanguage('ar', [], ['169']);
    expect(pending.language).toBe('ar');
    expect(pending.translation).toBeNull();
    expect(pending.tafseer?.identifier).toBe('16');
    expect(pending.hasPendingDownloads).toBe(true);

    const installed = getRecommendedDownloadsForLanguage(
      'ar',
      [],
      new Set(['169', '16']),
    );
    expect(installed.translation).toBeNull();
    expect(installed.tafseer).toBeNull();
    expect(installed.hasPendingDownloads).toBe(false);
  });

  it.each([
    ['ur', 'ur.jalandhry', '160'],
    ['bn', 'bn.bengali', '164'],
    ['ru', 'ru.kuliev', '170'],
  ] as const)(
    'returns both translation and native tafseer for %s and clears each as downloaded',
    (lang, expectedTranslationId, expectedTafseerId) => {
      const bothPending = getRecommendedDownloadsForLanguage(lang);
      expect(bothPending.translation?.identifier).toBe(expectedTranslationId);
      expect(bothPending.tafseer?.identifier).toBe(expectedTafseerId);
      expect(bothPending.hasPendingDownloads).toBe(true);

      const onlyTafseer = getRecommendedDownloadsForLanguage(
        lang,
        [expectedTranslationId],
        ['169'],
      );
      expect(onlyTafseer.translation).toBeNull();
      expect(onlyTafseer.tafseer?.identifier).toBe(expectedTafseerId);
      expect(onlyTafseer.hasPendingDownloads).toBe(true);

      const onlyTranslation = getRecommendedDownloadsForLanguage(
        lang,
        [],
        [expectedTafseerId],
      );
      expect(onlyTranslation.translation?.identifier).toBe(
        expectedTranslationId,
      );
      expect(onlyTranslation.tafseer).toBeNull();
      expect(onlyTranslation.hasPendingDownloads).toBe(true);

      const allDone = getRecommendedDownloadsForLanguage(
        lang,
        new Set([expectedTranslationId]),
        new Set(['169', expectedTafseerId]),
      );
      expect(allDone.translation).toBeNull();
      expect(allDone.tafseer).toBeNull();
      expect(allDone.hasPendingDownloads).toBe(false);
    },
  );

  const translationOnlyLocales: readonly AppLanguage[] = [
    'id',
    'tr',
    'fr',
    'ms',
    'fa',
    'es',
    'de',
    'hi',
    'sw',
    'ha',
    'uz',
    'bs',
    'nl',
    'ml',
    'ta',
  ];

  it.each(translationOnlyLocales)(
    'returns the verified recommended translation (and null tafseer) for %s',
    lang => {
      const expectedId = RECOMMENDED_CONTENT_BY_LANGUAGE[lang].translationId;
      const pending = getRecommendedDownloadsForLanguage(lang, [], ['169']);
      expect(pending.translation?.identifier).toBe(expectedId);
      expect(pending.translation?.language).toBe(lang);
      expect(pending.tafseer).toBeNull();
      expect(pending.hasPendingDownloads).toBe(true);

      const done = getRecommendedDownloadsForLanguage(
        lang,
        [expectedId as string],
        ['169'],
      );
      expect(done.translation).toBeNull();
      expect(done.tafseer).toBeNull();
      expect(done.hasPendingDownloads).toBe(false);
    },
  );
});
