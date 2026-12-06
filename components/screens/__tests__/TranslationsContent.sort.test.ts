// @ai-generated
jest.mock('@shopify/flash-list', () => ({FlashList: () => null}));
jest.mock('expo-router', () => ({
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

import {sortTranslationLanguages} from '../TranslationsContent';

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
