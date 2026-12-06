// @ai-generated
jest.mock('expo-sqlite', () => ({}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'hafs',
    getPageForVerse: () => 42,
    getPageForWord: () => 42,
  },
}));
jest.mock('@/hooks/useQuranSearch', () => ({
  useQuranSearch: () => ({status: 'idle'}),
  isQuranQuery: () => false,
  mayBeRootQuery: () => false,
  prefetchQuranSearch: () => undefined,
}));
jest.mock('@/components/search/quran/QuranResultRowView', () => ({
  QuranResultRowView: () => null,
}));
jest.mock('@/hooks/useRewayahVerseUnits', () => ({
  useRewayahVerseUnits: () => ({units: null, status: 'unavailable'}),
}));
jest.mock('@/services/verse-annotations/restoreSavedRewayah', () => ({
  restoreSavedRewayah: () => Promise.resolve(),
}));
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: {peek: () => null},
}));
jest.mock('../BookmarkChips', () => ({BookmarkChips: () => null}));
jest.mock('@shopify/flash-list', () => ({FlashList: () => null}));
jest.mock('@/components/SurahItem', () => ({SurahItem: () => null}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#111', textSecondary: '#666', background: '#fff'}},
    isDarkMode: false,
  }),
}));

import {parseSearchQuery} from '../MushafSearchView';

const SURAH_START_PAGES: Record<number, number> = {
  1: 1,
  2: 2,
  36: 440,
  112: 604,
};
const PAGE_TO_SURAH: Record<number, number> = {
  1: 1,
  12: 2,
  22: 2,
  42: 2,
  582: 78,
};
const SHOWN = {rewayah: 'hafs' as const, units: null};

describe('MushafSearchView Wave 1 localized command parsing', () => {
  it.each([
    ['halaman 22', 22],
    ['hal 22', 22],
    ['muka surat 22', 22],
    ['sayfa 22', 22],
    ['sf 22', 22],
    ['page 22', 22],
    ['صفحہ ۱۲', 12],
    ['পৃষ্ঠা ২২', 22],
    ['পাতা ২২', 22],
  ])('parses page command "%s" -> page %i', (query, expectedPage) => {
    const results = parseSearchQuery(
      query,
      SURAH_START_PAGES,
      PAGE_TO_SURAH,
      SHOWN,
    );
    expect(results).toHaveLength(1);
    expect(results[0]).toMatchObject({type: 'page', page: expectedPage});
  });

  it.each([
    ['para 30', 30],
    ['پارہ 30', 30],
    ['پارہ ۳۰', 30],
    ['cüz 30', 30],
    ['cuz 30', 30],
    ['juzuk 30', 30],
    ['পারা ৩০', 30],
    ['জুজ ৩০', 30],
  ])('parses juz command "%s" -> juz %i', (query, expectedJuz) => {
    const results = parseSearchQuery(
      query,
      SURAH_START_PAGES,
      PAGE_TO_SURAH,
      SHOWN,
    );
    expect(results).toHaveLength(1);
    expect(results[0]).toMatchObject({
      type: 'juz',
      juz: expectedJuz,
      page: 582,
    });
  });

  it.each(['para', 'پارہ', 'cüz', 'cuz', 'juzuk', 'পারা', 'জুজ'])(
    'lists all 30 juz for bare command "%s"',
    query => {
      const results = parseSearchQuery(
        query,
        SURAH_START_PAGES,
        PAGE_TO_SURAH,
        SHOWN,
      );
      expect(results).toHaveLength(30);
      expect(results[0]).toMatchObject({type: 'juz', juz: 1});
      expect(results[29]).toMatchObject({type: 'juz', juz: 30});
    },
  );

  it('parses Bengali verse references like "২:২৫৫"', () => {
    const results = parseSearchQuery(
      '২:২৫৫',
      SURAH_START_PAGES,
      PAGE_TO_SURAH,
      SHOWN,
    );
    expect(results).toHaveLength(1);
    expect(results[0]).toMatchObject({
      type: 'verse',
      surahId: 2,
      verse: 255,
    });
  });
});
