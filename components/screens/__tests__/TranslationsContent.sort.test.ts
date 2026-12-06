// @ai-generated
jest.mock('@shopify/flash-list', () => ({FlashList: () => null}));
jest.mock('expo-router', () => ({
  DefaultTheme: {colors: {}},
  useNavigation: () => ({setOptions: jest.fn()}),
}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#111', background: '#fff'}},
    isDarkMode: false,
  }),
}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('@/utils/haptics', () => ({lightHaptics: jest.fn()}));
jest.mock('@/components/TabSelector', () => ({
  __esModule: true,
  default: () => null,
}));

import {
  compareTafseerRows,
  compareTranslationRows,
  getTranslationRowTitle,
  shouldAutoSelectDownloadedTranslation,
  sortTranslationLanguages,
} from '../TranslationsContent';
import {AVAILABLE_TAFASEER} from '@/data/availableTafaseer';
import {AVAILABLE_TRANSLATIONS} from '@/data/availableTranslations';

describe('sortTranslationLanguages', () => {
  const sample = ['ar', 'bn', 'en', 'fr', 'id', 'ms', 'tr', 'ur'];
  const names: Record<string, string> = {
    ar: 'Arabic',
    bn: 'Bengali',
    en: 'English',
    fr: 'French',
    id: 'Indonesian',
    ms: 'Malay',
    tr: 'Turkish',
    ur: 'Urdu',
  };
  const label = (code: string) => names[code] ?? code;

  it.each(['en', 'ar', 'id', 'ur', 'tr', 'fr', 'bn', 'ms'] as const)(
    'pins currentLanguage "%s" first instead of hardcoding English',
    lang => {
      const sorted = sortTranslationLanguages(sample, lang, label);
      expect(sorted[0]).toBe(lang);
      const rest = sorted.slice(1);
      expect(rest).toEqual(
        [...rest].sort((a, b) => label(a).localeCompare(label(b), lang)),
      );
    },
  );
});

describe('getTranslationRowTitle', () => {
  it('falls back to native name when upstream englishName is "Unknown" or empty', () => {
    expect(
      getTranslationRowTitle({
        name: 'Bahasa Indonesia',
        englishName: 'Unknown',
      }),
    ).toBe('Bahasa Indonesia');
    expect(getTranslationRowTitle({name: 'Japanese', englishName: '   '})).toBe(
      'Japanese',
    );
    expect(
      getTranslationRowTitle({
        name: 'Diyanet İşleri',
        englishName: 'Diyanet Isleri',
      }),
    ).toBe('Diyanet Isleri');
  });
});

describe('compareTranslationRows', () => {
  it.each([
    ['id', 'id.indonesian'],
    ['ur', 'ur.jalandhry'],
    ['tr', 'tr.diyanet'],
    ['fa', 'fa.fooladvand'],
    ['es', 'es.garcia'],
    ['ru', 'ru.kuliev'],
    ['bs', 'bs.korkut'],
    ['nl', 'nl.siregar'],
    ['hi', 'hi.hindi'],
  ] as const)(
    'pins the recommended translation (%s -> %s) first in its language group',
    (lang, recommendedId) => {
      const rows = AVAILABLE_TRANSLATIONS.filter(e => e.language === lang).map(
        e => ({
          id: e.identifier,
          name: e.name,
          englishName: e.englishName,
          isDownloaded: false,
        }),
      );
      expect(rows.length).toBeGreaterThan(1);
      const sorted = [...rows].sort((a, b) =>
        compareTranslationRows(a, b, lang),
      );
      expect(sorted[0].id).toBe(recommendedId);
    },
  );
});

describe('compareTafseerRows', () => {
  it.each([
    ['ar', 'Arabic', '16'],
    ['ur', 'Urdu', '160'],
    ['bn', 'Bengali', '164'],
    ['ru', 'Russian', '170'],
    ['en', 'English', '169'],
  ] as const)(
    'pins the recommended tafseer (%s -> %s) first in its language group',
    (lang, languageName, recommendedId) => {
      const rows = AVAILABLE_TAFASEER.filter(
        e => e.language === languageName,
      ).map(e => ({
        id: e.identifier,
        name: e.name,
        englishName: e.englishName,
        language: e.language,
      }));
      const sorted = [...rows].sort((a, b) => compareTafseerRows(a, b, lang));
      expect(sorted[0].id).toBe(recommendedId);
    },
  );
});

describe('shouldAutoSelectDownloadedTranslation', () => {
  it('switches a non-English reader from default saheeh to a freshly downloaded native translation', () => {
    expect(shouldAutoSelectDownloadedTranslation('saheeh', 'id', 'id')).toBe(
      true,
    );
    expect(shouldAutoSelectDownloadedTranslation('saheeh', 'ur', 'ur')).toBe(
      true,
    );
    expect(shouldAutoSelectDownloadedTranslation('saheeh', 'bs', 'bs')).toBe(
      true,
    );
  });

  it('does not override an existing non-default choice, English readers, or foreign-language downloads', () => {
    expect(
      shouldAutoSelectDownloadedTranslation('id.indonesian', 'id', 'id'),
    ).toBe(false);
    expect(shouldAutoSelectDownloadedTranslation('saheeh', 'en', 'en')).toBe(
      false,
    );
    expect(shouldAutoSelectDownloadedTranslation('saheeh', 'fr', 'id')).toBe(
      false,
    );
    expect(
      shouldAutoSelectDownloadedTranslation('saheeh', undefined, 'id'),
    ).toBe(false);
  });
});
