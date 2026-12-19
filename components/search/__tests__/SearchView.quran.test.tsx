// @ai-generated
/**
 * SearchView with the Quran text search: an Arabic query lists the catalogue
 * rows, then the Ayahs section; a Latin query leaves the Quran search off
 * (unless the catalogue finds nothing and the keys spell Arabic on the
 * Arabic layout); a root query lists only the root's words; a verse opens
 * the Mushaf on its matched words and is remembered; the empty state needs
 * both searches empty.
 */
import React from 'react';
import {AppState, FlatList, Text, type AppStateStatus} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import AsyncStorage from '@react-native-async-storage/async-storage';
import type {QuranSearchState} from '@/hooks/useQuranSearch';
import type {QuranResultRowViewProps} from '@/components/search/quran/QuranResultRowView';
import type {
  QuranRoot,
  QuranSearchOutcome,
} from '@/services/search/QuranSearchDataService';
import type {QuranVerseHit} from '@/utils/search/quranSearch';

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

const mockPush = jest.fn();
// The Search tab is in the tabs, the root stack's first route: no reader
// is open while it shows, so a hit pushes one.
jest.mock('expo-router', () => ({
  useRouter: () => ({push: mockPush}),
  useNavigationContainerRef: () => ({
    isReady: () => true,
    getRootState: () => ({
      routeNames: ['__root'],
      routes: [
        {
          name: '__root',
          state: {routeNames: ['(tabs)', 'mushaf'], routes: [{name: '(tabs)'}]},
        },
      ],
    }),
  }),
}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));

// The catalogue: surah and reciter matches by query.
const mockCatalog = new Map<string, {type: string; item: object}[]>();
const mockCatalogQueries: string[] = [];
jest.mock('@/utils/search/catalog', () => ({
  createCatalogSearch: () => ({
    search: (query: string) => {
      mockCatalogQueries.push(query);
      return (mockCatalog.get(query) ?? []).map(r => ({...r, score: 1}));
    },
  }),
}));
// The reciters at once, or held: on a slow network the killswitch fetch
// keeps them (and so the catalogue) waiting for up to 3 s.
const mockReciters: {held: Promise<unknown[]> | null} = {held: null};
jest.mock('@/services/dataService', () => ({
  getAllReciters: () => mockReciters.held ?? Promise.resolve([]),
  getAllSurahs: async () => [],
}));

// The Quran search: a state per query; like the hook, idle (the service
// never asked) unless enabled and a Quran query by the service's own check.
const mockQuranStates = new Map<string, QuranSearchState>();
const mockQuranCalls: {query: string; asked: boolean}[] = [];
jest.mock('expo-sqlite', () => ({}));
jest.mock('@/hooks/useQuranSearch', () => {
  const {isQuranQuery, mayBeRootQuery} = jest.requireActual(
    '@/services/search/QuranSearchDataService',
  );
  return {
    useQuranSearch: (query: string, options: {enabled?: boolean} = {}) => {
      const asked = (options.enabled ?? true) && isQuranQuery(query);
      mockQuranCalls.push({query, asked});
      if (!asked) return {status: 'idle'};
      return mockQuranStates.get(query) ?? {status: 'idle'};
    },
    isQuranQuery,
    mayBeRootQuery,
    prefetchQuranSearch: jest.fn(),
  };
});

// Rows render as text: the row key (and a header's note); a press acts on
// the verse, the root suggestion, or the first lemma chip.
jest.mock('@/components/search/quran/QuranResultRowView', () => {
  const {Text: MockText} = jest.requireActual('react-native');
  return {
    QuranResultRowView: ({
      row,
      onVersePress,
      onRootPress,
      onLemmaPress,
    }: QuranResultRowViewProps) => (
      <MockText
        testID="quran-row"
        onPress={() => {
          if (row.type === 'quran-verse') onVersePress(row.hit);
          if (row.type === 'quran-root-suggestion') onRootPress(row.root);
          if (row.type === 'quran-lemmas') onLemmaPress(row.lemmas[0].id);
        }}>
        {row.type === 'quran-header' ? `${row.key}:${row.note}` : row.key}
      </MockText>
    ),
  };
});
// Each recent ayah as drawn: its key, and the slots it is named by.
const mockRecentVerses: {verseKey: string; positions: readonly number[]}[] = [];
jest.mock('@/components/search/quran/RecentVerseRow', () => {
  const {Text: MockText} = jest.requireActual('react-native');
  return {
    RecentVerseRow: ({
      verseKey,
      positions,
      onPress,
    }: {
      verseKey: string;
      positions: readonly number[];
      onPress: () => void;
    }) => {
      mockRecentVerses.push({verseKey, positions});
      return (
        <MockText testID="recent-verse" onPress={onPress}>
          {verseKey}
        </MockText>
      );
    },
  };
});
jest.mock('@/components/SurahItem', () => {
  const {Text: MockText} = jest.requireActual('react-native');
  return {
    SurahItem: ({item}: {item: {name: string}}) => (
      <MockText testID="catalog-row">{item.name}</MockText>
    ),
  };
});
jest.mock('@/components/ReciterItem', () => {
  const {Text: MockText} = jest.requireActual('react-native');
  return {
    ReciterItem: ({item}: {item: {name: string}}) => (
      <MockText testID="catalog-row">{item.name}</MockText>
    ),
  };
});

let mockRewayah = 'hafs';
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (select: (s: {rewayah: string}) => unknown) =>
    select({rewayah: mockRewayah}),
}));

jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/search/ReciteToSearchRow', () => ({
  ReciteToSearchRow: () => null,
}));
jest.mock('@/components/search/ExploreView', () => ({ExploreView: () => null}));
jest.mock('@/components/LoadingIndicator', () => ({
  LoadingIndicator: () => null,
}));
const mockTabletRows: unknown[][] = [];
const mockTabletQueries: unknown[] = [];
jest.mock('@/components/search/TabletSearchResults', () => ({
  TabletSearchResults: ({
    quranRows,
    query,
  }: {
    quranRows: unknown[];
    query?: string;
  }) => {
    mockTabletRows.push(quranRows);
    mockTabletQueries.push(query);
    return null;
  },
}));
jest.mock('@/components/sheets/options/surahOptions', () => ({
  SurahOptionsProvider: ({children}: {children: React.ReactNode}) => children,
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#000000', textSecondary: '#666666', background: '#fff'},
      fonts: {bold: 'b', semiBold: 's', medium: 'm', regular: 'r'},
    },
  }),
}));
jest.mock('@/hooks/useSettings', () => ({
  useSettings: () => ({askEveryTime: true, defaultReciterSelection: 'ask'}),
}));
jest.mock('@/store/reciterStore', () => ({
  useReciterStore: (select: (s: {defaultReciter: null}) => unknown) =>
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
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn()},
}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
let mockTablet = false;
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({
    isTablet: mockTablet,
    width: mockTablet ? 1032 : 390,
  }),
}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {trackSearchPerformed: jest.fn()},
}));

import {SearchView} from '../SearchView';

const trackSearchPerformed = (
  jest.requireMock('@/services/analytics/AnalyticsService') as {
    analyticsService: {trackSearchPerformed: jest.Mock};
  }
).analyticsService.trackSearchPerformed;

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

function hit(verseKey: string, position: number, length = 1): QuranVerseHit {
  return {verseIndex: 0, verseKey, matches: [{position, length}], score: 100};
}

function textDone(
  hits: QuranVerseHit[],
  rootSuggestions: QuranRoot[] = [],
): QuranSearchState {
  return {
    status: 'done',
    outcome: {
      kind: 'text',
      result: {
        kind: 'phrase',
        hits,
        ayahCount: hits.length,
        occurrenceCount: hits.length,
      },
      rootSuggestions,
    },
  };
}

const RAHMA: QuranRoot = {id: 7, root: 'ر ح م', words: 339, ayahs: 313};

function rootOutcome(hits: QuranVerseHit[]): QuranSearchOutcome {
  return {
    kind: 'root',
    letters: 'رحم',
    candidates: [RAHMA],
    result: {
      root: RAHMA,
      lemmas: [{id: 1, rootId: 7, lemma: 'رَحِيم', words: 116, ayahs: 114}],
      hits: () => hits,
    },
  };
}

function rootDone(hits: QuranVerseHit[]): QuranSearchState {
  return {status: 'done', outcome: rootOutcome(hits)};
}

const onQueryChange = jest.fn();
let renderer: TestRenderer.ReactTestRenderer | null = null;
let errorSpy: jest.SpyInstance;

function view(query: string) {
  return (
    <SearchView
      visible
      onClose={jest.fn()}
      query={query}
      isSearchActive
      onQueryChange={onQueryChange}
    />
  );
}

/** Renders with `query` once the catalogue has loaded and the debounce ran. */
async function open(query: string): Promise<TestRenderer.ReactTestRenderer> {
  await act(async () => {
    renderer = TestRenderer.create(view(''));
  });
  await act(async () => {
    renderer?.update(view(query));
  });
  await act(async () => {
    jest.advanceTimersByTime(300);
  });
  if (!renderer) throw new Error('not rendered');
  return renderer;
}

async function retype(query: string) {
  await act(async () => {
    renderer?.update(view(query));
  });
  await act(async () => {
    jest.advanceTimersByTime(300);
  });
}

/** The rows on screen, in order: "<testID>|<text>". */
function rows(): string[] {
  const text: unknown = Text;
  return (
    renderer?.root.findAll(
      n => n.type === text && typeof n.props.testID === 'string',
    ) ?? []
  ).map(n => `${n.props.testID}|${n.props.children}`);
}

function press(testID: string, label: string) {
  const text: unknown = Text;
  const node = renderer?.root.find(
    n =>
      n.type === text &&
      n.props.testID === testID &&
      n.props.children === label,
  );
  act(() => node?.props.onPress());
}

function screenText(): string {
  const text: unknown = Text;
  return (renderer?.root.findAll(n => n.type === text) ?? [])
    .map(n => [n.props.children].flat().join(''))
    .join('\n');
}

beforeEach(async () => {
  jest.useFakeTimers();
  mockCatalog.clear();
  mockCatalogQueries.length = 0;
  mockQuranStates.clear();
  mockQuranCalls.length = 0;
  mockPush.mockClear();
  onQueryChange.mockClear();
  mockRecentVerses.length = 0;
  mockRewayah = 'hafs';
  mockTablet = false;
  mockTabletRows.length = 0;
  mockTabletQueries.length = 0;
  mockReciters.held = null;
  trackSearchPerformed.mockClear();
  await AsyncStorage.clear();
  // react-test-renderer prints a deprecation notice under React 19.
  errorSpy = jest.spyOn(console, 'error').mockImplementation(() => undefined);
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
  errorSpy.mockRestore();
  jest.useRealTimers();
});

describe('SearchView: Quran results', () => {
  it('lists the catalogue rows, then the Ayahs header, then the ayahs', async () => {
    mockCatalog.set('الرحمن', [
      {type: 'surah', item: {id: 55, name: 'Ar-Rahman'}},
    ]);
    mockQuranStates.set('الرحمن', textDone([hit('1:1', 3), hit('1:3', 1)]));
    await open('الرحمن');
    expect(rows()).toEqual([
      'catalog-row|Ar-Rahman',
      'quran-row|quran-header:none',
      'quran-row|quran-verse-1:1',
      'quran-row|quran-verse-1:3',
    ]);
  });

  it('says the results are the Hafs text when another rewayah is read', async () => {
    mockRewayah = 'warsh';
    mockQuranStates.set('الرحمن', textDone([hit('1:1', 3)]));
    await open('الرحمن');
    expect(rows()).toContain('quran-row|quran-header:hafs');
  });

  it('leaves the Quran search off for a Latin query', async () => {
    mockCatalog.set('husary', [
      {type: 'reciter', item: {id: 'h', name: 'Mahmoud Khalil Al-Husary'}},
    ]);
    await open('husary');
    expect(rows()).toEqual(['catalog-row|Mahmoud Khalil Al-Husary']);
    expect(mockQuranCalls.length).toBeGreaterThan(0);
    expect(mockQuranCalls.every(call => !call.asked)).toBe(true);
  });

  it('searches the Arabic-layout letters of a Latin query the catalogue cannot match', async () => {
    // "hgpl]" is الحمد typed on a US keyboard.
    mockQuranStates.set('الحمد', textDone([hit('1:2', 1)]));
    await open('hgpl]');
    expect(mockQuranCalls).toContainEqual({query: 'الحمد', asked: true});
    expect(rows()).toEqual([
      'quran-row|quran-header:none',
      'quran-row|quran-verse-1:2',
    ]);
  });

  it('lists only the root for a root query, without catalogue rows', async () => {
    mockCatalog.set('root:رحم', [
      {type: 'surah', item: {id: 55, name: 'Ar-Rahman'}},
    ]);
    mockQuranStates.set('root:رحم', rootDone([hit('1:1', 3)]));
    await open('root:رحم');
    expect(mockCatalogQueries).not.toContain('root:رحم');
    expect(rows()).toEqual([
      'quran-row|quran-root-7',
      'quran-row|quran-lemmas-7',
      'quran-row|quran-verse-1:1',
    ]);
  });

  it('lists ر ح م as the root the search says it is, without the catalogue', async () => {
    // The tab does not parse the query: the service, which holds the root
    // list, says ر ح م is a root.
    mockCatalog.set('ر ح م', [
      {type: 'surah', item: {id: 55, name: 'Ar-Rahman'}},
    ]);
    mockQuranStates.set('ر ح م', rootDone([hit('1:1', 3)]));
    await open('ر ح م');
    expect(mockCatalogQueries).not.toContain('ر ح م');
    expect(trackSearchPerformed).not.toHaveBeenCalled();
    expect(rows()).toEqual([
      'quran-row|quran-root-7',
      'quran-row|quran-lemmas-7',
      'quran-row|quran-verse-1:1',
    ]);
  });

  it('runs the catalogue once the search says letters that may be a root are text', async () => {
    // ل ك ن could spell a root until the root list says it is لكن.
    mockCatalog.set('ل ك ن', [
      {type: 'surah', item: {id: 2, name: 'Al-Baqarah'}},
    ]);
    mockQuranStates.set('ل ك ن', {status: 'searching', previous: null});
    await open('ل ك ن');
    expect(mockCatalogQueries).not.toContain('ل ك ن');
    expect(rows()).toEqual(['quran-row|quran-loading']);

    mockQuranStates.set('ل ك ن', textDone([hit('3:198', 1)]));
    await retype('ل ك ن');
    expect(mockCatalogQueries.filter(q => q === 'ل ك ن')).toHaveLength(1);
    // Sent once the search is finished, not when its results come in. @ai
    expect(trackSearchPerformed).not.toHaveBeenCalled();
    expect(rows()).toEqual([
      'catalog-row|Al-Baqarah',
      'quran-row|quran-header:none',
      'quran-row|quran-verse-3:198',
    ]);
  });

  it('runs the catalogue at once for a query that cannot be a root', async () => {
    // A surah name, and a surah opening typed as letters (its root ء ل م
    // is only a suggestion): neither waits for the Quran search, which may
    // be slow on first use.
    mockCatalog.set('البقرة', [
      {type: 'surah', item: {id: 2, name: 'Al-Baqarah'}},
    ]);
    mockQuranStates.set('البقرة', {status: 'searching', previous: null});
    await open('البقرة');
    expect(rows()).toEqual([
      'catalog-row|Al-Baqarah',
      'quran-row|quran-loading',
    ]);
    expect(trackSearchPerformed).not.toHaveBeenCalled(); // @ai

    mockCatalog.set('ا ل م', [
      {type: 'surah', item: {id: 2, name: 'Al-Baqarah'}},
    ]);
    mockQuranStates.set('ا ل م', {status: 'searching', previous: null});
    await retype('ا ل م');
    expect(rows()).toEqual([
      'catalog-row|Al-Baqarah',
      'quran-row|quran-loading',
    ]);
    const pain: QuranRoot = {id: 3, root: 'ء ل م', words: 75, ayahs: 73};
    mockQuranStates.set('ا ل م', textDone([hit('2:1', 1)], [pain]));
    await retype('ا ل م');
    expect(rows()).toEqual([
      'catalog-row|Al-Baqarah',
      'quran-row|quran-header:none',
      'quran-row|quran-root-suggestion-3',
      'quran-row|quran-verse-2:1',
    ]);

    // After a root, the next query's catalogue does not wait either, though
    // the root's rows stay until its own answer arrives.
    mockQuranStates.set('ر ح م', rootDone([hit('1:1', 3)]));
    await retype('ر ح م');
    mockCatalog.set('رحمة', [{type: 'surah', item: {id: 19, name: 'Maryam'}}]);
    mockQuranStates.set('رحمة', {
      status: 'searching',
      previous: rootOutcome([hit('1:1', 3)]),
    });
    await retype('رحمة');
    expect(rows()[0]).toBe('catalog-row|Maryam');
  });

  it('never leaves rows of the last query under one whose answer may be a root', async () => {
    mockCatalog.set('husary', [
      {type: 'reciter', item: {id: 'r1', name: 'Mahmoud Khalil Al-Husary'}},
    ]);
    await open('husary');
    expect(rows()).toEqual(['catalog-row|Mahmoud Khalil Al-Husary']);

    mockQuranStates.set('ر ح م', {status: 'searching', previous: null});
    await retype('ر ح م');
    expect(rows()).toEqual(['quran-row|quran-loading']);

    mockQuranStates.set('ر ح م', rootDone([hit('1:1', 3)]));
    await retype('ر ح م');
    expect(rows()).toEqual([
      'quran-row|quran-root-7',
      'quran-row|quran-lemmas-7',
      'quran-row|quran-verse-1:1',
    ]);
  });

  it("a lemma chip of the last root, tapped while the next one searches, hides none of the new root's ayahs", async () => {
    mockQuranStates.set('root:رحم', rootDone([hit('1:1', 3)]));
    await open('root:رحم');
    // root:كتب searches; the rows on screen are still ر ح م's.
    mockQuranStates.set('root:كتب', {
      status: 'searching',
      previous: rootOutcome([hit('1:1', 3)]),
    });
    await retype('root:كتب');
    press('quran-row', 'quran-lemmas-7');
    const kataba: QuranRoot = {id: 8, root: 'ك ت ب', words: 319, ayahs: 2};
    mockQuranStates.set('root:كتب', {
      status: 'done',
      outcome: {
        kind: 'root',
        letters: 'كتب',
        candidates: [kataba],
        result: {
          root: kataba,
          lemmas: [{id: 21, rootId: 8, lemma: 'كِتَٰب', words: 1, ayahs: 1}],
          // Like the service: no ayahs for a lemma of another root.
          hits: lemmaId =>
            lemmaId === null || lemmaId === 21 ? [hit('2:2', 1)] : [],
        },
      },
    });
    await retype('root:كتب');
    expect(rows()).toEqual([
      'quran-row|quran-root-8',
      'quran-row|quran-lemmas-8',
      'quran-row|quran-verse-2:2',
    ]);
  });

  it('opens a root suggestion as a root query', async () => {
    mockQuranStates.set('رحم', textDone([hit('19:21', 5)], [RAHMA]));
    await open('رحم');
    press('quran-row', 'quran-root-suggestion-7');
    expect(onQueryChange).toHaveBeenCalledWith('root:ر ح م');
  });

  it('opens a verse on its matched words and remembers it', async () => {
    mockQuranStates.set('الله لا اله', textDone([hit('2:255', 3, 2)]));
    await open('الله لا اله');
    press('quran-row', 'quran-verse-2:255');
    // No page: the reader opens the page of the first matched word.
    expect(mockPush).toHaveBeenCalledWith({
      pathname: '/mushaf',
      params: {
        surah: '2',
        ayah: '255',
        anchor: '2:255:3',
        words: '3,4',
      },
    });
    await act(async () => undefined);
    const stored = JSON.parse(
      (await AsyncStorage.getItem('recentSearches')) ?? '[]',
    );
    expect(stored).toEqual([
      {
        type: 'verse',
        verseKey: '2:255',
        positions: [3, 4],
        timestamp: expect.any(Number),
      },
    ]);

    // The recent searches list it, and it opens the same way. The row gets
    // the matched slots: in another rewayah it names the verse holding the
    // first one, which the reader selects.
    await retype('');
    expect(rows()).toEqual(['recent-verse|2:255']);
    expect(mockRecentVerses.at(-1)).toEqual({
      verseKey: '2:255',
      positions: [3, 4],
    });
    mockPush.mockClear();
    press('recent-verse', '2:255');
    expect(mockPush).toHaveBeenCalledWith(
      expect.objectContaining({
        pathname: '/mushaf',
        params: expect.objectContaining({anchor: '2:255:3', words: '3,4'}),
      }),
    );
  });

  describe('recent searches saved before', () => {
    const SAVED = [
      {type: 'surah', item: {id: 1, name: 'Al-Fatihah'}, timestamp: 2},
      {type: 'reciter', item: {id: 'r1', name: 'A Reciter'}, timestamp: 1},
    ];
    const storedIds = async () =>
      (
        JSON.parse((await AsyncStorage.getItem('recentSearches')) ?? '[]') as {
          verseKey?: string;
          item?: {id: unknown};
        }[]
      ).map(entry => entry.verseKey ?? entry.item?.id);

    it('survive an ayah opened while the catalogue still loads', async () => {
      // The Ayahs rows can be tapped before the reciters arrive.
      let release: (reciters: unknown[]) => void = () => undefined;
      mockReciters.held = new Promise(resolve => {
        release = resolve;
      });
      await AsyncStorage.setItem('recentSearches', JSON.stringify(SAVED));
      mockQuranStates.set('الله لا اله', textDone([hit('2:255', 3, 2)]));
      await open('الله لا اله');
      press('quran-row', 'quran-verse-2:255');
      expect(mockPush).toHaveBeenCalledTimes(1);
      await act(async () => undefined);
      expect(await storedIds()).toEqual(['2:255', 1, 'r1']);

      await act(async () => {
        release([]);
      });
      await retype('');
      expect(rows()).toEqual([
        'recent-verse|2:255',
        'catalog-row|Al-Fatihah',
        'catalog-row|A Reciter',
      ]);
    });

    it('survive an ayah opened before they are read', async () => {
      // A slow read of the stored list: the ayah opens at once, and is
      // remembered on top of the list once it is read.
      await AsyncStorage.setItem('recentSearches', JSON.stringify(SAVED));
      const getItem = AsyncStorage.getItem as jest.Mock;
      const realGetItem = getItem.getMockImplementation();
      let release: () => void = () => undefined;
      getItem.mockImplementationOnce(
        (key: string) =>
          new Promise(resolve => {
            release = () => resolve(realGetItem?.(key));
          }),
      );
      mockQuranStates.set('الله لا اله', textDone([hit('2:255', 3, 2)]));
      await open('الله لا اله');
      press('quran-row', 'quran-verse-2:255');
      expect(mockPush).toHaveBeenCalledTimes(1);
      await act(async () => {
        release();
      });
      expect(await storedIds()).toEqual(['2:255', 1, 'r1']);
    });
  });

  it('a new query starts its results at the top', async () => {
    // The ayahs are ranked: the best matches are at the top of the list.
    const scrollToOffset = jest.spyOn(FlatList.prototype, 'scrollToOffset');
    try {
      mockQuranStates.set('الله', textDone([hit('1:1', 2), hit('2:255', 1)]));
      await open('الله');
      scrollToOffset.mockClear();
      mockQuranStates.set('الرحمن', textDone([hit('1:1', 3)]));
      await retype('الرحمن');
      expect(scrollToOffset).toHaveBeenCalledWith({offset: 0, animated: false});
      // The same query again leaves the list where it is.
      scrollToOffset.mockClear();
      await retype('الرحمن');
      expect(scrollToOffset).not.toHaveBeenCalled();
    } finally {
      scrollToOffset.mockRestore();
    }
  });

  it('iPad: Quran rows alone open the tablet results; a root keeps the list', async () => {
    mockTablet = true;
    mockQuranStates.set('الحمد لله', textDone([hit('1:2', 1, 2)]));
    await open('الحمد لله');
    expect(mockTabletRows[mockTabletRows.length - 1]).toHaveLength(2);
    // The query, so a new one starts the tablet results at the top.
    expect(mockTabletQueries[mockTabletQueries.length - 1]).toBe('الحمد لله');
    expect(rows()).toEqual([]);

    mockQuranStates.set('root:رحم', rootDone([hit('1:1', 3)]));
    await retype('root:رحم');
    expect(rows()).toEqual([
      'quran-row|quran-root-7',
      'quran-row|quran-lemmas-7',
      'quran-row|quran-verse-1:1',
    ]);

    // Spaced letters the search calls a root: the list too, also while
    // their answer is pending (no jump from the tablet results).
    const tabletRenders = mockTabletRows.length;
    mockQuranStates.set('ر ح م', {status: 'searching', previous: null});
    await retype('ر ح م');
    expect(rows()).toEqual(['quran-row|quran-loading']);
    mockQuranStates.set('ر ح م', rootDone([hit('1:1', 3)]));
    await retype('ر ح م');
    expect(rows()).toEqual([
      'quran-row|quran-root-7',
      'quran-row|quran-lemmas-7',
      'quran-row|quran-verse-1:1',
    ]);
    expect(mockTabletRows).toHaveLength(tabletRenders);
  });

  it('shows the empty state only when both searches are empty', async () => {
    mockCatalog.set('الرحمن', [
      {type: 'surah', item: {id: 55, name: 'Ar-Rahman'}},
    ]);
    mockQuranStates.set('الرحمن', textDone([]));
    await open('الرحمن');
    expect(screenText()).not.toContain('No results');

    mockQuranStates.set('ابرهيمز', textDone([]));
    await retype('ابرهيمز');
    expect(rows()).toEqual([]);
    expect(screenText()).toContain('No results');
    expect(screenText()).toContain('Try fewer words or another spelling');

    await retype('zzzz');
    expect(screenText()).toContain('No results');
    expect(screenText()).toContain(
      'Try different keywords or check the spelling',
    );
  });
});

// @ai-start
describe('SearchView: search_performed', () => {
  function leave(visible: boolean) {
    act(() => {
      renderer?.update(
        <SearchView
          visible={visible}
          onClose={jest.fn()}
          query=""
          isSearchActive={visible}
          onQueryChange={onQueryChange}
        />,
      );
    });
  }

  it('sends one event for a search typed with pauses, when it is cleared', async () => {
    mockCatalog.set('husary', [
      {type: 'reciter', item: {id: 'h', name: 'Mahmoud Khalil Al-Husary'}},
    ]);
    // Each pause runs the debounced search: none of them is sent.
    await open('hu');
    await retype('husa');
    await retype('husary');
    expect(mockCatalogQueries).toEqual(
      expect.arrayContaining(['hu', 'husa', 'husary']),
    );
    expect(trackSearchPerformed).not.toHaveBeenCalled();

    leave(true);
    expect(trackSearchPerformed).toHaveBeenCalledTimes(1);
    expect(trackSearchPerformed).toHaveBeenCalledWith({
      query: 'husary',
      results_count: 1,
    });
  });

  it('sends the search when the search is closed', async () => {
    mockCatalog.set('husary', [
      {type: 'reciter', item: {id: 'h', name: 'Mahmoud Khalil Al-Husary'}},
    ]);
    await open('husary');
    leave(false);
    expect(trackSearchPerformed).toHaveBeenCalledTimes(1);
    expect(trackSearchPerformed).toHaveBeenCalledWith({
      query: 'husary',
      results_count: 1,
    });
  });

  it('sends the search once when results are opened, not again for the next one', async () => {
    mockCatalog.set('الله', [
      {type: 'surah', item: {id: 112, name: 'Al-Ikhlas'}},
    ]);
    mockQuranStates.set('الله', textDone([hit('2:255', 1), hit('112:1', 3)]));
    await open('الله');
    press('quran-row', 'quran-verse-2:255');
    press('quran-row', 'quran-verse-112:1');
    leave(true);
    expect(trackSearchPerformed).toHaveBeenCalledTimes(1);
    expect(trackSearchPerformed).toHaveBeenCalledWith({
      query: 'الله',
      results_count: 1,
    });
  });

  it('sends the search on screen when the app goes to the background, once', async () => {
    // AppState is a mock under jest: the listeners are its calls.
    const addListener = jest.mocked(AppState.addEventListener);
    addListener.mockClear();
    mockCatalog.set('husary', [
      {type: 'reciter', item: {id: 'h', name: 'Mahmoud Khalil Al-Husary'}},
    ]);
    // The person leaves for another tab, the text stays, the app goes to
    // the background.
    await open('husary');
    const listeners = addListener.mock.calls
      .filter(([type]) => type === 'change')
      .map(([, listener]) => listener as (state: AppStateStatus) => void);
    expect(listeners.length).toBeGreaterThan(0);
    act(() => listeners.forEach(listener => listener('background')));
    expect(trackSearchPerformed).toHaveBeenCalledTimes(1);
    expect(trackSearchPerformed).toHaveBeenCalledWith({
      query: 'husary',
      results_count: 1,
    });
    // Back, and the search is cleared: it was sent already.
    leave(true);
    expect(trackSearchPerformed).toHaveBeenCalledTimes(1);
  });

  it('sends nothing for a root search, which the catalogue does not answer', async () => {
    mockQuranStates.set('ر ح م', rootDone([hit('1:1', 3)]));
    await open('ر ح م');
    leave(true);
    expect(trackSearchPerformed).not.toHaveBeenCalled();
  });
});
// @ai-end
