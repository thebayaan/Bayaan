// @ai-generated
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';
import type {AppLanguage} from '@/i18n/languages';

let mockLang: AppLanguage = 'en';

interface CapturedFlashListProps {
  data: Array<{
    type: string;
    id?: string;
    title?: string;
    language?: string;
    isRecommended?: boolean;
  }>;
  renderItem: (info: {
    item: unknown;
    index: number;
  }) => React.ReactElement | null;
  ListHeaderComponent?: React.ReactElement | null;
}

const mockCapturedFlashLists: CapturedFlashListProps[] = [];

jest.mock('@/i18n/language', () => {
  const {getLanguageConfig} =
    jest.requireActual<typeof import('@/i18n/languages')>('@/i18n/languages');
  return {
    get currentLanguage() {
      return mockLang ?? 'en';
    },
    get currentLanguageConfig() {
      return getLanguageConfig(mockLang ?? 'en');
    },
    isRTLLanguage: (lang: AppLanguage) =>
      getLanguageConfig(lang ?? 'en').direction === 'rtl',
  };
});
jest.mock('@shopify/flash-list', () => {
  const mockReact = require('react') as typeof React;
  return {
    FlashList: (props: CapturedFlashListProps) => {
      mockCapturedFlashLists.push(props);
      return mockReact.createElement(
        mockReact.Fragment,
        null,
        props.ListHeaderComponent ?? null,
        ...props.data
          .slice(0, 3)
          .map((item, index) =>
            mockReact.createElement(
              mockReact.Fragment,
              {key: index},
              props.renderItem({item, index}),
            ),
          ),
      );
    },
  };
});
jest.mock('expo-router', () => ({
  DefaultTheme: {colors: {}},
  useNavigation: () => ({setOptions: jest.fn()}),
}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        text: '#06151C',
        textSecondary: '#052c39',
        textTertiary: '#48646b',
        background: '#f4f3ec',
        primary: '#00623a',
      },
    },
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
jest.mock('react-i18next', () => ({
  useTranslation: () => ({
    t: (key: string) => key,
  }),
}));
jest.mock('@/i18n', () => ({
  __esModule: true,
  default: {
    t: (key: string) => key,
  },
}));
jest.mock('@/store/translationStore', () => ({
  useTranslationStore: (selector: (s: Record<string, unknown>) => unknown) =>
    selector({
      downloadedMeta: [],
      downloadingId: null,
      downloadProgress: 0,
      downloadTranslation: jest.fn(),
      deleteTranslation: jest.fn(),
      loadDownloadedMeta: jest.fn(),
    }),
}));
jest.mock('@/store/tafseerStore', () => ({
  useTafseerStore: (selector: (s: Record<string, unknown>) => unknown) =>
    selector({
      downloadedMeta: [
        {
          identifier: '169',
          name: 'Ibn Kathir (Abridged)',
          englishName: 'Ibn Kathir (Abridged)',
          language: 'English',
          direction: 'ltr',
          downloadedAt: 1,
          verseCount: 6231,
        },
      ],
      downloadingId: null,
      downloadProgress: 0,
      selectedTafseerId: '169',
      downloadTafseer: jest.fn(),
      deleteTafseer: jest.fn(),
      setSelectedTafseerId: jest.fn(),
      loadDownloadedMeta: jest.fn(),
    }),
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (selector: (s: Record<string, unknown>) => unknown) =>
    selector({
      selectedTranslationId: 'saheeh',
      setSelectedTranslationId: jest.fn(),
    }),
}));

import TranslationsContent from '../TranslationsContent';

function renderForLanguage(language: AppLanguage) {
  mockLang = language;
  mockCapturedFlashLists.length = 0;

  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(<TranslationsContent />);
  });
  return {
    tree,
    translationsList: mockCapturedFlashLists[0],
    tafseerList: mockCapturedFlashLists[1],
  };
}

describe('TranslationsContent rendered catalog & recommendations', () => {
  it('promotes Indonesian translations to the top with id.indonesian recommended first', () => {
    const {tree, translationsList} = renderForLanguage('id');
    try {
      expect(translationsList.data[0]).toMatchObject({
        type: 'lang-header',
        title: 'home:languages.id',
        count: 3,
      });
      expect(translationsList.data[1]).toMatchObject({
        type: 'row',
        id: 'id.indonesian',
        language: 'id',
        isRecommended: true,
      });

      const texts = tree.root
        .findAllByType('Text' as never)
        .map(n => n.props.children);
      expect(texts).toContain('Bahasa Indonesia');
      expect(texts).not.toContain('Unknown');
      expect(texts).toContain('common:actions.download');

      // Verify quran-buck is absent and ba.mehanovic is under Bosnian (bs)
      expect(
        translationsList.data.find(item => item.id === 'quran-buck'),
      ).toBeUndefined();
      expect(
        translationsList.data.find(item => item.id === 'ba.mehanovic'),
      ).toMatchObject({language: 'bs'});
    } finally {
      act(() => {
        tree.unmount();
      });
    }
  });

  it('promotes Arabic tafaseer with Tafsir Muyassar (16) recommended first and shows 0 Arabic translations', () => {
    const {tree, translationsList, tafseerList} = renderForLanguage('ar');
    try {
      expect(
        translationsList.data.filter(
          item => item.type === 'row' && item.language === 'ar',
        ),
      ).toEqual([]);

      expect(tafseerList.data[0]).toMatchObject({
        type: 'lang-header',
        title: 'home:languages.ar',
        count: 7,
      });
      expect(tafseerList.data[1]).toMatchObject({
        type: 'row',
        id: '16',
        isRecommended: true,
      });

      const texts = tree.root
        .findAllByType('Text' as never)
        .map(n => n.props.children);
      expect(texts).toContain('common:actions.download');
    } finally {
      act(() => {
        tree.unmount();
      });
    }
  });

  it('keeps English default sections intact without duplicating the active translation', () => {
    const {tree, translationsList} = renderForLanguage('en');
    try {
      expect(translationsList.data[0]).toMatchObject({
        type: 'meta-header',
        title: 'translations.available',
      });
      expect(translationsList.data[1]).toMatchObject({
        type: 'row',
        id: 'clear-quran',
        isRecommended: false,
      });
      expect(
        translationsList.data.find(item => item.id === 'saheeh'),
      ).toBeUndefined();
    } finally {
      act(() => {
        tree.unmount();
      });
    }
  });
});
