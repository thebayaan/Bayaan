// @ai-generated
/**
 * What the Search tab hands its phone results, and where their rows go.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockPush = jest.fn();
let mockEdition: 'madani' | 'indopak' = 'madani';
jest.mock('@/hooks/useServedPageEdition', () => ({
  useServedPageEdition: () => mockEdition,
}));
jest.mock('expo-router', () => ({
  useSegments: () => ['(tabs)', '(b.search)'],
  useRouter: () => ({push: mockPush}),
  useNavigationContainerRef: () => ({isReady: () => false}),
}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@/hooks/useAppWideSearch', () => ({
  useAppWideSearch: () => ({adhkar: [], uploads: []}),
}));
jest.mock('@/components/search/SearchResultsPhone', () => ({
  SearchResultsPhone: (props: Record<string, unknown>) =>
    jest.requireActual('react').createElement('PhoneResults', props),
}));
jest.mock('@/services/dataService', () => ({
  getAllReciters: async () => [],
  getAllSurahs: async () => [],
}));
jest.mock('@/utils/search/catalog', () => ({
  createCatalogSearch: () => ({search: () => []}),
  rankSurahs: jest.requireActual('@/utils/search/catalog').rankSurahs,
}));
jest.mock('@/components/LoadingIndicator', () => ({
  LoadingIndicator: () => null,
}));
jest.mock('@/components/ReciterItem', () => ({ReciterItem: () => null}));
jest.mock('@/components/SurahItem', () => ({SurahItem: () => null}));
jest.mock('@/components/search/ExploreView', () => ({ExploreView: () => null}));
jest.mock('@/components/search/ReciteToSearchRow', () => ({
  ReciteToSearchRow: () => null,
}));
jest.mock('@/components/search/TabletSearchResults', () => ({
  TabletSearchResults: () => null,
}));
jest.mock('@/components/sheets/options/surahOptions', () => ({
  SurahOptionsProvider: ({children}: {children: React.ReactNode}) => children,
}));
jest.mock('react-native-actions-sheet', () => ({SheetManager: {}}));
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('expo-sqlite', () => ({}));
jest.mock('@/hooks/useQuranSearch', () => {
  const {isQuranQuery, mayBeRootQuery} = jest.requireActual(
    '@/services/search/QuranSearchDataService',
  );
  return {
    useQuranSearch: () => ({status: 'idle'}),
    isQuranQuery,
    mayBeRootQuery,
    prefetchQuranSearch: jest.fn(),
  };
});
jest.mock('@/components/search/quran/QuranResultRowView', () => ({
  QuranResultRowView: () => null,
}));
jest.mock('@/components/search/quran/RecentVerseRow', () => ({
  RecentVerseRow: () => null,
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (select: (s: {rewayah: string}) => unknown) =>
    select({rewayah: 'hafs'}),
}));
jest.mock('@/hooks/useSettings', () => ({
  useSettings: () => ({askEveryTime: true, defaultReciterSelection: null}),
}));
jest.mock('@/store/reciterStore', () => ({
  useReciterStore: (select: (state: unknown) => unknown) =>
    select({defaultReciter: null}),
}));
jest.mock('@/hooks/useReciterSelection', () => ({
  useReciterSelection: () => ({
    playWithReciter: jest.fn(),
    playWithRandomReciter: jest.fn(),
  }),
}));
jest.mock('@/hooks/usePlayerActions', () => ({
  usePlayerActions: () => ({addToQueue: jest.fn()}),
}));
jest.mock('@/utils/track', () => ({createTracksForReciter: jest.fn()}));
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: false}),
}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#000000', textSecondary: '#666', background: '#fff'},
      fonts: {bold: 'b', semiBold: 's', medium: 'm', regular: 'r'},
    },
  }),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {trackSearchPerformed: jest.fn()},
}));

import {SearchView} from '../SearchView';
import {juzStartPage} from '@/services/mushaf/pageEditions';

/** The phone results for `query`, once the debounce has passed. */
async function search(query: string) {
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(
      <SearchView visible onClose={jest.fn()} query={query} isSearchActive />,
    );
  });
  await act(async () => {
    jest.advanceTimersByTime(300);
  });
  return () =>
    renderer.root.find(n => (n.type as unknown) === 'PhoneResults').props;
}

beforeEach(() => {
  jest.useFakeTimers();
  mockPush.mockClear();
  mockEdition = 'madani';
});
afterEach(() => jest.useRealTimers());

it('opens an upload hit with the Library home under it', async () => {
  const results = await search('ahmed');

  act(() =>
    results().onUploadPress({
      kind: 'reciter',
      key: 'r-c1',
      reciter: {id: 'c1', name: 'Ahmed'},
      count: 1,
    }),
  );

  expect(mockPush).toHaveBeenCalledWith(
    {
      pathname: '/(tabs)/(c.collection)/collection/uploads',
      params: {q: 'Ahmed'},
    },
    {withAnchor: true},
  );
});

it.each([
  ['page 42', {kind: 'page', page: 42}],
  ['p50', {kind: 'page', page: 50}],
  ['juz 30', {kind: 'juz', juz: 30, page: 582}],
  ['2:255-257', {kind: 'range', startSurah: 2, startAyah: 255, endAyah: 257}],
  ['ayat al kursi', {kind: 'verse', surah: 2, ayah: 255}],
  ['kahf 10', {kind: 'verse', surah: 18, ayah: 10}],
  ['2:255', {kind: 'verse', surah: 2, ayah: 255}],
  ['2.255', {kind: 'verse', surah: 2, ayah: 255}],
])('offers to go to "%s"', async (query, ref) => {
  const results = await search(query);

  expect(results().goTo[0].ref).toMatchObject(ref);
});

it('opens the page of a page reference in the Mushaf', async () => {
  const results = await search('page 42');

  act(() => results().onGoTo(results().goTo[0].ref));

  expect(mockPush).toHaveBeenCalledWith({
    pathname: '/mushaf',
    params: {page: '42'},
  });
});

it('numbers pages and juz in the IndoPak mushaf when it is served', async () => {
  mockEdition = 'indopak';
  const juz = await search('juz 30');
  expect(juz().goTo[0].ref.page).toBe(juzStartPage(30, 'indopak'));

  // A page only IndoPak has, opened as an IndoPak page.
  const results = await search('page 610');
  act(() => results().onGoTo(results().goTo[0].ref));

  expect(mockPush).toHaveBeenCalledWith({
    pathname: '/mushaf',
    params: {page: '610', edition: 'indopak'},
  });
});
