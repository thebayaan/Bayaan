// @ai-generated
/**
 * The reader keeps page plus page edition (page-edition decision 2,
 * stock-layout.md). When the edition served changes (IndoPak's own 610 pages
 * and a Madani font), the reader converts its page in the render: by the
 * selected verse, else the verse playing, else the verse it kept from the last
 * switch, else the page that holds most of the page's words. The kept verse
 * goes with a page turn.
 *
 * The data service here serves either edition, with the page and surah maps
 * of the real page editions (pageEditions.ts, the generated tables), and
 * tells its listeners when the edition changes, as settleServing does.
 * Mocks as in MushafViewerCurrentPage.test.tsx otherwise.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';

type MockViewability = {viewableItems: Array<{item: unknown; index: number}>};
/** The page and surah maps the data service serves for an edition. */
type MockMaps = {
  pageToSurah: Record<number, number>;
  surahStartPages: Record<number, number>;
};

const mockServing = {
  edition: 'madani' as PageEdition,
  listeners: new Set<() => void>(),
  /** False: the surah maps have not loaded yet. */
  initialized: true,
};
const mockLayout = {facingPages: false};
var mockGlass = {on: false};
const mockSession = {
  page: null as number | null,
  surahId: null as number | null,
};
/** The pager: its data and first index, each scroll asked of it, and how
 *  many times it mounted (a new key remounts it). */
const mockList = {
  data: [] as unknown[],
  initialScrollIndex: undefined as number | undefined,
  onViewableItemsChanged: null as ((info: MockViewability) => void) | null,
  scrolls: [] as number[],
  mounts: 0,
};
/** The vertical Mushaf view: the page each render opens it on, its mounts,
 *  and how it reports the page in view. */
const mockVertical = {
  initialPages: [] as number[],
  mounts: 0,
  onPageChange: null as ((page: number) => void) | null,
};
/** Every list key the viewer made, in order. */
const mockKeys: string[] = [];
const mockNavigation = {
  setOptions: jest.fn(),
  addListener: jest.fn(() => () => {}),
};
/** The page turn the viewer hands the playback follow, and the Recent reads
 *  resume and the page jump it hands the search view (shown in search mode). */
const mockTurns = {
  auto: null as ((page: number) => void) | null,
  resumeChain: null as ((index: number, page: number) => void) | null,
  navigateToPage: null as ((page: number) => void) | null,
};

jest.mock('react-native-gesture-handler', () => {
  const ReactActual = jest.requireActual('react');
  return {
    FlatList: ReactActual.forwardRef(
      (
        props: {
          data: unknown[];
          initialScrollIndex?: number;
          onViewableItemsChanged?: (info: MockViewability) => void;
        },
        ref: unknown,
      ) => {
        mockList.data = props.data;
        mockList.initialScrollIndex = props.initialScrollIndex;
        mockList.onViewableItemsChanged = props.onViewableItemsChanged ?? null;
        ReactActual.useEffect(() => {
          mockList.mounts += 1;
        }, []);
        ReactActual.useImperativeHandle(ref, () => ({
          scrollToIndex: ({index}: {index: number}) => {
            mockList.scrolls.push(index);
          },
        }));
        return null;
      },
    ),
  };
});
jest.mock('../skia/SkiaPage', () => () => null);
jest.mock('../qcf/QCFPage', () => () => null);
jest.mock('../reading/ReadingPageView', () => () => null);
jest.mock('../skia/ContinuousMushafView', () => {
  const ReactActual = jest.requireActual('react');
  function MockContinuousMushafView(props: {
    initialPage: number;
    onCurrentPageChange?: (page: number) => void;
  }) {
    mockVertical.initialPages.push(props.initialPage);
    mockVertical.onPageChange = props.onCurrentPageChange ?? null;
    ReactActual.useEffect(() => {
      mockVertical.mounts += 1;
    }, []);
    return null;
  }
  return {__esModule: true, default: MockContinuousMushafView};
});
jest.mock('../reading/ContinuousListView', () => () => null);
jest.mock('../RecitationMicButton', () => ({
  useRecitationFollowAlong: () => undefined,
}));

jest.mock('../constants', () => {
  const actual = jest.requireActual('../constants');
  return {
    ...actual,
    readerListKey: (...args: unknown[]) => {
      const key: string = actual.readerListKey(...args);
      mockKeys.push(key);
      return key;
    },
    useMushafLayout: () => ({
      ...mockLayout,
      scrollContainerHeight: undefined,
      pageWidth: 300,
      screenWidth: 800,
      screenHeight: 800,
      contentWidth: 280,
      contentHeight: 700,
      paddingHorizontal: 10,
      paddingTop: 50,
      paddingBottom: 50,
      baseLineHeight: 40,
      facingGap: 8,
      pageOffsetX: 0,
    }),
  };
});

jest.mock('expo-keep-awake', () => ({useKeepAwake: () => undefined}));
jest.mock('react-native-worklets', () => ({
  runOnJS: (fn: unknown) => fn,
}));
jest.mock('react-native-reanimated', () => {
  const {View: AnimatedView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: {View: AnimatedView},
    Easing: {bezier: () => (v: number) => v, out: (fn: unknown) => fn},
    cancelAnimation: () => undefined,
    useReducedMotion: () => false,
    useSharedValue: (value: unknown) => ({value}),
    useAnimatedStyle: () => ({}),
    withTiming: (value: unknown) => value,
  };
});
jest.mock('expo-router', () => ({
  useRouter: () => ({back: jest.fn()}),
  useNavigation: () => mockNavigation,
  useIsFocused: () => true,
}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        background: '#ffffff',
        text: '#111111',
        textSecondary: '#666666',
        border: '#cccccc',
      },
    },
    isDarkMode: false,
  }),
}));
jest.mock('@/hooks/useReadingThemeColors', () => ({
  useReadingThemeColors: () => ({
    card: '#ffffff',
    background: '#fafafa',
    text: '#111111',
    textSecondary: '#666666',
  }),
}));
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: false}),
}));
jest.mock('@/hooks/useGlassProps', () => ({
  get USE_GLASS() {
    return mockGlass?.on ?? false;
  },
  useGlassColorScheme: () => 'light',
  useGlassTint: () => undefined,
}));
jest.mock('@/hooks/useMushafAutoPageTurn', () => ({
  useMushafAutoPageTurn: (_page: number, turnTo: (page: number) => void) => {
    mockTurns.auto = turnTo;
  },
}));
jest.mock('@expo/vector-icons', () => ({
  Ionicons: () => null,
  Feather: () => null,
}));
// The real share link; only the share itself is a stand-in.
jest.mock('@/utils/shareUtils', () => ({
  mushafShareUrl: jest.requireActual('@/utils/shareUtils').mushafShareUrl,
  shareUrl: jest.fn(),
}));
jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {appName: 'Reader', shareBaseUrl: 'https://share.test'},
}));
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn()},
}));
jest.mock('expo-glass-effect', () => ({
  GlassView: ({children}: {children?: unknown}) => children ?? null,
}));
jest.mock('@/components/FrostedView', () => ({FrostedView: () => null}));
jest.mock('@/components/BackButton', () => ({BackButton: () => null}));
jest.mock('../MushafSearchView', () => ({
  __esModule: true,
  default: (props: {
    onResumeChain: (index: number, page: number) => void;
    onNavigateToPage: (page: number) => void;
  }) => {
    mockTurns.resumeChain = props.onResumeChain;
    mockTurns.navigateToPage = props.onNavigateToPage;
    return null;
  },
}));
jest.mock('@/components/layout/TabletDialog', () => ({
  TabletDialog: () => null,
}));
jest.mock('@/components/sheets/AdaptiveActionSheet', () => ({
  SHEET_MAX_HEIGHT: 600,
}));
jest.mock('@/components/MushafSettingsContent', () => ({
  RewayahFallbackBanner: () => null,
}));
jest.mock('@/components/keyboard/ReaderKeyCommands', () => ({
  ReaderKeyCommands: () => null,
}));
jest.mock('@/services/keyboard/keyCommands', () => ({
  keyCommandsSupported: () => false,
}));
jest.mock('@/services/keyboard/keyActions', () => ({
  closeTopSheet: () => false,
}));
jest.mock('@/components/popovers/ToolPopovers', () => ({
  ReadingSettingsPopover: () => null,
}));
jest.mock('../MushafPlayerBar', () => ({MushafPlayerBar: () => null}));
jest.mock('../PageEdgeDecoration', () => ({
  __esModule: true,
  default: () => null,
  EDGE_BORDER_RADIUS: 40,
  EDGE_HORIZONTAL_INSET: 4,
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackMushafPageOpened: jest.fn(),
    trackMushafPageRead: jest.fn(),
    trackMushafSessionEnded: jest.fn(),
  },
}));
jest.mock('@/services/mushaf/QCFFontLoader', () => ({
  qcfFontLoader: {ensure: jest.fn(() => Promise.resolve())},
  getQCFFontVariant: () => 'v2',
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {fontMgr: null},
}));
// Serves `mockServing.edition`: its page and surah maps and verse pages are
// those of the real page editions.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => {
  const editions = jest.requireActual('@/services/mushaf/pageEditions');
  const built = new Map<PageEdition, MockMaps>();
  const mapsOf = (edition: PageEdition): MockMaps => {
    let maps = built.get(edition);
    if (!maps) {
      maps = {pageToSurah: {}, surahStartPages: {}};
      for (let page = 1; page <= editions.pageCount(edition); page++) {
        maps.pageToSurah[page] = editions.headerSurahOfPage(page, edition);
      }
      for (let surah = 1; surah <= 114; surah++) {
        maps.surahStartPages[surah] = editions.surahStartPage(surah, edition);
      }
      built.set(edition, maps);
    }
    return maps;
  };
  return {
    digitalKhattDataService: {
      get initialized() {
        return mockServing.initialized;
      },
      rewayah: 'hafs',
      get servedPageEdition() {
        return mockServing.edition;
      },
      getPageLines: () => [],
      getPageToSurah: () => mapsOf(mockServing.edition).pageToSurah,
      getSurahStartPages: () => mapsOf(mockServing.edition).surahStartPages,
      getPageForVerse: (key: string) =>
        editions.pageOfVerse(key, mockServing.edition),
      subscribeCacheChanges: (listener: () => void) => {
        mockServing.listeners.add(listener);
        return () => {
          mockServing.listeners.delete(listener);
        };
      },
    },
  };
});
jest.mock('@/services/mushaf/MushafSessionStore', () => ({
  mushafSessionStore: {
    getLastReadPage: () => mockSession.page,
    getLastReadSurahId: () => mockSession.surahId,
    setLastRead: jest.fn(),
    setLastReadPage: jest.fn(),
  },
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  followShownRewayah: () => () => undefined,
  mushafVerseMapService: {getOrderedVerseKeysForPage: () => []},
  verseNavigationTarget: () => ({}),
}));
jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      loadAnnotationsForSurahs: () => undefined,
    })),
  };
});
jest.mock('@/store/mushafPlayerStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useMushafPlayerStore: create(() => ({
      playbackState: 'idle',
      isSearchMode: false,
      currentPage: 1,
    })),
  };
});
jest.mock('@/store/mushafSettingsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useMushafSettingsStore: create(() => ({
      pageLayout: 'book',
      viewMode: 'mushaf',
      scrollDirection: 'horizontal',
      rewayah: 'hafs',
      mushafRenderer: 'dk_v2',
      rewayahFallbackFrom: null,
      chains: [],
      activeChainIndex: 0,
      updateActiveChain: jest.fn(),
      startNewChain: jest.fn(),
      resumeChain: () => undefined,
    })),
  };
});
jest.mock('@/utils/rewayahLabels', () => ({
  getRewayahShortLabel: () => 'Hafs',
}));
jest.mock('@/utils/rtl', () => ({appLayoutDirection: {}, isRTL: false}));
jest.mock('@/i18n', () => ({
  __esModule: true,
  default: {t: (key: string) => key},
}));
jest.mock('@/i18n/format', () => ({
  getSurahDisplayName: (surah: {name: string}) => surah.name,
  localizeDigits: (value: unknown) => String(value),
}));

import MushafViewer from '../main';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {shareUrl} from '@/utils/shareUtils';
import {useMushafNavigationStore} from '@/store/mushafNavigationStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;
let errorSpy: jest.SpyInstance;

function renderViewer(props: React.ComponentProps<typeof MushafViewer>): void {
  act(() => {
    renderer = TestRenderer.create(<MushafViewer {...props} />);
  });
}

/** The data service now serves `edition` and tells its listeners. */
function serve(edition: PageEdition): void {
  act(() => {
    mockServing.edition = edition;
    for (const listener of [...mockServing.listeners]) listener();
  });
}

/** The pager reports the item at `index` as the one in view. */
function listShows(index: number): void {
  act(() => {
    mockList.onViewableItemsChanged?.({
      viewableItems: [{item: mockList.data[index], index}],
    });
  });
}

/** The vertical Mushaf view reports `page` as the one in view. */
function verticalShows(page: number): void {
  act(() => mockVertical.onPageChange?.(page));
}

/** Opens search mode from the header (without glass), which shows the
 *  search view. */
function openSearch(): void {
  if (!renderer) throw new Error('not rendered');
  const [title] = renderer.root.findAll(
    node =>
      node.props.accessibilityLabel === 'Search surahs' &&
      typeof node.props.onPress === 'function',
  );
  act(() => title.props.onPress());
}

/** A link to the open reader. */
function request(
  target: Parameters<
    ReturnType<typeof useMushafNavigationStore.getState>['navigateTo']
  >[0],
): void {
  act(() => {
    useMushafNavigationStore.getState().navigateTo(target);
  });
}

/** Last read as last saved: [page, surah, edition], the page shown. */
const lastRead = () =>
  (mushafSessionStore.setLastRead as jest.Mock).mock.calls.at(-1);

/** The last key the viewer gave a list of `kind`. */
const lastKey = (kind: string) =>
  [...mockKeys].reverse().find(key => key.startsWith(`${kind}-`));

/** The surah name and the page / juz line of a header title. */
function titleTexts(root: TestRenderer.ReactTestInstance): {
  surah: unknown;
  meta: string;
} {
  const title = root.find(
    node =>
      typeof node.type === 'string' &&
      node.props.accessibilityLabel === 'Search surahs',
  );
  const [surah, meta] = title.findAll(
    node => (node.type as unknown) === 'Text',
  );
  return {
    surah: surah.props.children,
    meta: [meta.props.children].flat().join(''),
  };
}

/** The surah name and the page / juz line of the header (without glass). */
function header(): {surah: unknown; meta: string} {
  if (!renderer) throw new Error('not rendered');
  return titleTexts(renderer.root);
}

/** The same of the glass header: the title the viewer last gave the
 *  navigation header, without its glass wrapper (a stand-in here). */
function glassHeader(): {surah: unknown; meta: string} {
  const options = mockNavigation.setOptions.mock.calls
    .map(([value]) => value)
    .filter(value => typeof value.headerTitle === 'function')
    .at(-1);
  let title!: TestRenderer.ReactTestRenderer;
  act(() => {
    title = TestRenderer.create(options.headerTitle());
  });
  const texts = titleTexts(title.root);
  act(() => title.unmount());
  return texts;
}

const chainCalls = (name: 'updateActiveChain' | 'startNewChain') =>
  (useMushafSettingsStore.getState()[name] as jest.Mock).mock.calls;

beforeEach(() => {
  mockServing.edition = 'madani';
  mockServing.initialized = true;
  mockLayout.facingPages = false;
  mockGlass.on = false;
  mockSession.page = null;
  mockSession.surahId = null;
  mockList.scrolls.length = 0;
  mockList.mounts = 0;
  mockVertical.initialPages.length = 0;
  mockVertical.mounts = 0;
  mockVertical.onPageChange = null;
  mockTurns.auto = null;
  mockTurns.resumeChain = null;
  mockTurns.navigateToPage = null;
  mockKeys.length = 0;
  mockNavigation.setOptions.mockClear();
  (mushafSessionStore.setLastRead as jest.Mock).mockClear();
  (mushafSessionStore.setLastReadPage as jest.Mock).mockClear();
  (analyticsService.trackMushafPageOpened as jest.Mock).mockClear();
  (shareUrl as jest.Mock).mockClear();
  for (const name of ['updateActiveChain', 'startNewChain'] as const) {
    (useMushafSettingsStore.getState()[name] as jest.Mock).mockClear();
  }
  useMushafSettingsStore.setState({scrollDirection: 'horizontal'});
  useMushafPlayerStore.setState({
    playbackState: 'idle',
    currentVerseKey: null,
    currentPage: 1,
    isSearchMode: false,
  });
  useRecitationTrackingStore.setState({status: 'off', verseKey: null});
  useMushafVerseSelectionStore.getState().clearSelection();
  // react-test-renderer prints a deprecation notice under React 19.
  errorSpy = jest.spyOn(console, 'error').mockImplementation(() => undefined);
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
  errorSpy.mockRestore();
});

describe('a switch of page editions converts the page shown', () => {
  it('Madani 23 -> IndoPak 23 -> Madani 23; the pager has 610 pages and its own key, then 604', () => {
    renderViewer({pageNumber: 23});
    expect(mockList.data).toHaveLength(604);
    expect(lastKey('pages')).toBe('pages-800');
    expect(mockList.mounts).toBe(1);

    serve('indopak');
    expect(lastRead()).toEqual([23, 2, 'indopak']);
    expect(mockList.data).toHaveLength(610);
    expect(lastKey('pages')).toBe('pages-800-indopak');
    // Remounted on the converted page.
    expect(mockList.mounts).toBe(2);
    expect(mockList.initialScrollIndex).toBe(22);

    serve('madani');
    expect(lastRead()).toEqual([23, 2, 'madani']);
    expect(mockList.data).toHaveLength(604);
    expect(lastKey('pages')).toBe('pages-800');
    expect(mockList.mounts).toBe(3);
  });

  it('a verse selected on the page decides it (Madani 23, 2:146 -> IndoPak 22), and the selection moves with it', () => {
    renderViewer({pageNumber: 23});
    act(() => useMushafVerseSelectionStore.getState().selectVerse('2:146', 23));
    const units = useMushafVerseSelectionStore.getState().selectedUnits;

    serve('indopak');
    expect(lastRead()).toEqual([22, 2, 'indopak']);
    expect(mockList.initialScrollIndex).toBe(21);
    let selection = useMushafVerseSelectionStore.getState();
    expect(selection.selectedPageNumber).toBe(22);
    expect(selection.selectedUnits).toBe(units);

    serve('madani');
    expect(lastRead()).toEqual([23, 2, 'madani']);
    selection = useMushafVerseSelectionStore.getState();
    expect(selection.selectedPageNumber).toBe(23);
    expect(selection.selectedUnits).toBe(units);
  });

  it('a report of the page shown before the switch changes nothing (Madani 23, 2:146 -> IndoPak 22 only)', () => {
    renderViewer({pageNumber: 23});
    act(() => useMushafVerseSelectionStore.getState().selectVerse('2:146', 23));
    // The pager reports the page it shows, as it does after each remount.
    listShows(22);
    const saved = (mushafSessionStore.setLastRead as jest.Mock).mock.calls
      .length;

    serve('indopak');
    expect(
      (mushafSessionStore.setLastRead as jest.Mock).mock.calls.slice(saved),
    ).toEqual([[22, 2, 'indopak']]);
    expect(mockList.initialScrollIndex).toBe(21);
    expect(header().meta).toBe('Page 22 · Juz 2 · Hafs');
    expect(useMushafVerseSelectionStore.getState().selectedPageNumber).toBe(22);
  });

  it('after such a report, the way back lands on the page left (IndoPak 22 -> Madani 23 by the verse kept)', () => {
    renderViewer({pageNumber: 23});
    act(() => useMushafVerseSelectionStore.getState().selectVerse('2:146', 23));
    listShows(22);
    serve('indopak');
    // The remounted pager reports the page it opened on: no page turn.
    listShows(21);
    act(() => useMushafVerseSelectionStore.getState().clearSelection());
    serve('madani');
    expect(lastRead()).toEqual([23, 2, 'madani']);
  });

  it('with spreads, a verse selected on the facing page decides it (Madani 1, 2:5 on 2 -> IndoPak 3)', () => {
    mockLayout.facingPages = true;
    renderViewer({pageNumber: 1});
    act(() => useMushafVerseSelectionStore.getState().selectVerse('2:5', 2));
    serve('indopak');
    // By Madani 1 alone: IndoPak 1, a spread without the selection.
    expect(lastRead()).toEqual([3, 2, 'indopak']);
    expect(mockList.initialScrollIndex).toBe(1);
    expect(useMushafVerseSelectionStore.getState().selectedPageNumber).toBe(3);
  });

  it('the verse playing decides it: Madani 293 with 18:1 -> IndoPak 293 -> 293', () => {
    renderViewer({pageNumber: 293});
    act(() =>
      useMushafPlayerStore.setState({
        playbackState: 'playing',
        currentVerseKey: '18:1',
      }),
    );
    serve('indopak');
    // Most of Madani 293 is on IndoPak 292; Al-Kahf starts on 293.
    expect(lastRead()).toEqual([293, 18, 'indopak']);
    serve('madani');
    expect(lastRead()).toEqual([293, 18, 'madani']);
  });

  it('so does the verse of a paused player (18:1 -> IndoPak 293 -> 293)', () => {
    renderViewer({pageNumber: 293});
    act(() =>
      useMushafPlayerStore.setState({
        playbackState: 'paused',
        currentVerseKey: '18:1',
      }),
    );
    serve('indopak');
    expect(lastRead()).toEqual([293, 18, 'indopak']);
    serve('madani');
    expect(lastRead()).toEqual([293, 18, 'madani']);
  });

  it('so does the verse of a recitation take, the player idle (18:1 -> IndoPak 293 -> 293)', () => {
    renderViewer({pageNumber: 293});
    act(() =>
      useRecitationTrackingStore.setState({
        status: 'listening',
        verseKey: '18:1',
      }),
    );
    serve('indopak');
    expect(lastRead()).toEqual([293, 18, 'indopak']);
    serve('madani');
    expect(lastRead()).toEqual([293, 18, 'madani']);
  });

  it('the verse recited comes before the verse played (18:1, not 17:105 of IndoPak 292)', () => {
    renderViewer({pageNumber: 293});
    act(() => {
      useMushafPlayerStore.setState({
        playbackState: 'playing',
        currentVerseKey: '17:105',
      });
      useRecitationTrackingStore.setState({status: 'paused', verseKey: '18:1'});
    });
    serve('indopak');
    expect(lastRead()).toEqual([293, 18, 'indopak']);
    serve('madani');
    expect(lastRead()).toEqual([293, 18, 'madani']);
  });

  it('keeps the verse it converted by until a page turn (Madani 28 -> IndoPak 27 -> 28; after a turn to 28, Madani 29)', () => {
    renderViewer({pageNumber: 28});
    serve('indopak');
    expect(lastRead()).toEqual([27, 2, 'indopak']);
    serve('madani');
    expect(lastRead()).toEqual([28, 2, 'madani']);

    serve('indopak');
    expect(lastRead()).toEqual([27, 2, 'indopak']);
    // The remounted pager reports the page it opened on: no page turn.
    listShows(26);
    serve('madani');
    expect(lastRead()).toEqual([28, 2, 'madani']);

    serve('indopak');
    listShows(27); // a page turn: IndoPak 27 -> 28
    expect(lastRead()).toEqual([28, 2, 'indopak']);
    // Without the kept verse: the page that holds most of IndoPak 28.
    serve('madani');
    expect(lastRead()).toEqual([29, 2, 'madani']);
  });

  // A link to IndoPak 29 worked out while a Madani edition is served opens
  // Madani 29 with the verse that converted it (initialAnchor, from
  // useMushafOpenTarget's pageAnchor). When IndoPak is served later (the
  // settings load at launch), that verse brings the reader back to the page
  // linked: most of Madani 29 is on IndoPak 28.
  it('opened with the verse that converted its page, lands on the page linked (IndoPak 29 -> Madani 29 by 2:188 -> IndoPak 29)', () => {
    renderViewer({
      pageNumber: 29,
      pageEdition: 'madani',
      initialAnchor: '2:188',
    });
    expect(lastRead()).toEqual([29, 2, 'madani']);
    serve('indopak');
    expect(lastRead()).toEqual([29, 2, 'indopak']);
    expect(mockList.initialScrollIndex).toBe(28);
  });

  it('opened without it, the same switch goes by most of the page (Madani 29 -> IndoPak 28)', () => {
    renderViewer({pageNumber: 29, pageEdition: 'madani'});
    serve('indopak');
    expect(lastRead()).toEqual([28, 2, 'indopak']);
  });
});

describe('the surah the reader was sent to', () => {
  it('stays when it starts on the converted page (Madani 604 for Al-Falaq -> IndoPak 610)', () => {
    renderViewer({pageNumber: 604, initialSurahId: 113});
    expect(header().surah).toBe('Al-Falaq');
    serve('indopak');
    expect(lastRead()).toEqual([610, 113, 'indopak']);
    expect(header().surah).toBe('Al-Falaq');
    // Turning the page makes the question moot, as in one edition.
    listShows(608);
    expect(header().surah).toBe('Al-Ikhlas');
    listShows(609);
    expect(header().surah).toBe('An-Nas');
  });

  it('goes when it does not (Madani 604 for Al-Ikhlas -> IndoPak 610, An-Nas)', () => {
    renderViewer({pageNumber: 604, initialSurahId: 112});
    expect(header().surah).toBe('Al-Ikhlas');
    serve('indopak');
    expect(lastRead()).toEqual([610, 114, 'indopak']);
    expect(header().surah).toBe('An-Nas');
  });

  it('a Madani page opened in IndoPak keeps the surah asked for only where it starts', () => {
    mockServing.edition = 'indopak';
    renderViewer({pageNumber: 604, initialSurahId: 113});
    expect(header().surah).toBe('Al-Falaq');
    expect(lastRead()).toEqual([610, 113, 'indopak']);
    act(() => renderer?.unmount());

    // Al-Ikhlas starts on IndoPak 609, not on 610.
    renderViewer({pageNumber: 604, initialSurahId: 112});
    expect(header().surah).toBe('An-Nas');
    expect(lastRead()).toEqual([610, 114, 'indopak']);
  });

  it('an IndoPak page opened in IndoPak names the surah asked for, else the last to start there', () => {
    mockServing.edition = 'indopak';
    renderViewer({
      pageNumber: 610,
      pageEdition: 'indopak',
      initialSurahId: 113,
    });
    expect(header().surah).toBe('Al-Falaq');
    expect(lastRead()).toEqual([610, 113, 'indopak']);
    act(() => renderer?.unmount());

    renderViewer({pageNumber: 610, pageEdition: 'indopak'});
    expect(header().surah).toBe('An-Nas');
    expect(lastRead()).toEqual([610, 114, 'indopak']);
  });
});

describe("IndoPak's 610 pages", () => {
  beforeEach(() => {
    mockServing.edition = 'indopak';
  });

  it('a request for page 611 moves nothing; 610 is the last page', () => {
    renderViewer({pageNumber: 1, pageEdition: 'indopak'});
    request({page: 611, edition: 'indopak'});
    expect(mockList.scrolls).toEqual([]);
    request({page: 610, edition: 'indopak'});
    expect(mockList.scrolls).toEqual([609]);
  });

  it('saves last read and Recent reads with the edition (610, An-Nas, IndoPak)', () => {
    renderViewer({pageNumber: 610, pageEdition: 'indopak'});
    expect(lastRead()).toEqual([610, 114, 'indopak']);
    expect(chainCalls('startNewChain')).toEqual([[114, 610, 'indopak']]);
  });

  it('after a switch, the active Recent reads chain is on the converted page', () => {
    mockServing.edition = 'madani';
    renderViewer({pageNumber: 604});
    expect(lastRead()).toEqual([604, 114, 'madani']);
    serve('indopak');
    expect(lastRead()).toEqual([610, 114, 'indopak']);
    expect(chainCalls('updateActiveChain').at(-1)).toEqual([
      114,
      610,
      'indopak',
    ]);
  });

  // A Recent reads page saved without its edition is a Madani page
  // (page-edition decision 1, stock-layout.md), so every chain write under
  // IndoPak names the edition.
  it('a page turn moves the active Recent reads chain with the edition (IndoPak 609 -> 610)', () => {
    renderViewer({pageNumber: 609, pageEdition: 'indopak'});
    listShows(609);
    expect(chainCalls('updateActiveChain').at(-1)).toEqual([
      114,
      610,
      'indopak',
    ]);
  });

  it('so does a page turn in the vertical Mushaf view (IndoPak 609 -> 610)', () => {
    useMushafSettingsStore.setState({scrollDirection: 'vertical'});
    renderViewer({pageNumber: 609, pageEdition: 'indopak'});
    verticalShows(610);
    expect(chainCalls('updateActiveChain').at(-1)).toEqual([
      114,
      610,
      'indopak',
    ]);
  });

  it('a jump from search starts a Recent reads chain with the edition (IndoPak 586, An-Naba)', () => {
    renderViewer({pageNumber: 1, pageEdition: 'indopak'});
    openSearch();
    act(() => mockTurns.navigateToPage?.(586));
    expect(mockList.scrolls).toEqual([585]);
    expect(chainCalls('startNewChain').at(-1)).toEqual([78, 586, 'indopak']);
  });

  it('spreads of facing pages: 305, the last opened at index 304', () => {
    mockLayout.facingPages = true;
    renderViewer({pageNumber: 610, pageEdition: 'indopak'});
    expect(mockList.data).toHaveLength(305);
    expect(mockList.data.at(-1)).toEqual({right: 609, left: 610});
    expect(mockList.initialScrollIndex).toBe(304);
    expect(lastKey('spreads')).toBe('spreads-800-indopak');
  });

  it('spreads after a switch from Madani 604: 302, then 305 at index 304', () => {
    mockServing.edition = 'madani';
    mockLayout.facingPages = true;
    renderViewer({pageNumber: 604});
    expect(mockList.data).toHaveLength(302);
    expect(lastKey('spreads')).toBe('spreads-800');
    serve('indopak');
    expect(mockList.data).toHaveLength(305);
    expect(mockList.initialScrollIndex).toBe(304);
    expect(lastKey('spreads')).toBe('spreads-800-indopak');
    expect(mockList.mounts).toBe(2);
  });

  it('requests: a Madani page converts, a verse decides, an IndoPak page is as asked', () => {
    renderViewer({pageNumber: 1, pageEdition: 'indopak'});
    // No edition: a Madani page (page-edition decision 1, stock-layout.md).
    request({page: 604});
    expect(mockList.scrolls.at(-1)).toBe(609);
    request({page: 23, verseKey: '2:146'});
    expect(mockList.scrolls.at(-1)).toBe(21);
    request({page: 609, edition: 'indopak'});
    expect(mockList.scrolls.at(-1)).toBe(608);
  });

  it('a surah request names its surah on the converted page', () => {
    renderViewer({pageNumber: 1, pageEdition: 'indopak'});
    request({page: 604, surahId: 113});
    expect(mockList.scrolls.at(-1)).toBe(609);
    listShows(609);
    expect(header().surah).toBe('Al-Falaq');
    expect(lastRead()).toEqual([610, 113, 'indopak']);
  });

  it('the page turn of the playback follow reaches 610, not 611; Recent reads resume 607', () => {
    renderViewer({pageNumber: 609, pageEdition: 'indopak'});
    act(() => mockTurns.auto?.(610));
    expect(mockList.scrolls).toEqual([609]);
    act(() => mockTurns.auto?.(611));
    expect(mockList.scrolls).toEqual([609]);
    openSearch();
    act(() => mockTurns.resumeChain?.(0, 607));
    expect(mockList.scrolls).toEqual([609, 606]);
  });

  it('saves the last page read with its edition before the surah maps load', () => {
    mockServing.initialized = false;
    renderViewer({pageNumber: 610, pageEdition: 'indopak'});
    expect(mushafSessionStore.setLastRead).not.toHaveBeenCalled();
    expect(
      (mushafSessionStore.setLastReadPage as jest.Mock).mock.calls,
    ).toEqual([[610, 'indopak']]);
  });
});

describe('the vertical Mushaf view', () => {
  beforeEach(() => {
    useMushafSettingsStore.setState({scrollDirection: 'vertical'});
  });

  it('remounts on the converted page with its own key, and tracks the page once', () => {
    renderViewer({pageNumber: 28});
    expect(lastKey('mushaf-scroll')).toBe('mushaf-scroll-800');
    expect(mockVertical.mounts).toBe(1);

    serve('indopak');
    expect(lastKey('mushaf-scroll')).toBe('mushaf-scroll-800-indopak');
    expect(mockVertical.mounts).toBe(2);
    expect(mockVertical.initialPages.at(-1)).toBe(27);
    const opened = (
      analyticsService.trackMushafPageOpened as jest.Mock
    ).mock.calls.map(([props]) => props);
    expect(opened).toEqual([
      expect.objectContaining({page_number: 28, page_edition: 'madani'}),
      expect.objectContaining({page_number: 27, page_edition: 'indopak'}),
    ]);
  });

  it('keeps the verse it converted by until a page turn (Madani 28 -> IndoPak 27 -> 28; after a turn to 28, Madani 29)', () => {
    renderViewer({pageNumber: 28});
    serve('indopak');
    expect(lastRead()).toEqual([27, 2, 'indopak']);
    // The remounted view reports the page it opened on: no page turn.
    verticalShows(27);
    serve('madani');
    expect(lastRead()).toEqual([28, 2, 'madani']);

    serve('indopak');
    verticalShows(28); // a page turn: IndoPak 27 -> 28
    expect(lastRead()).toEqual([28, 2, 'indopak']);
    // Without the kept verse: the page that holds most of IndoPak 28.
    serve('madani');
    expect(lastRead()).toEqual([29, 2, 'madani']);
  });
});

describe('the header and the share', () => {
  it('names the juz of the edition: Madani 121 is in juz 7, IndoPak 121 in juz 6', () => {
    renderViewer({pageNumber: 121});
    expect(header().meta).toBe('Page 121 · Juz 7 · Hafs');
    serve('indopak');
    expect(header().meta).toBe('Page 121 · Juz 6 · Hafs');
  });

  it('so does the glass header', () => {
    mockGlass.on = true;
    renderViewer({pageNumber: 121});
    expect(glassHeader().meta).toBe('Page 121 · Juz 7 · Hafs');
    serve('indopak');
    expect(glassHeader().meta).toBe('Page 121 · Juz 6 · Hafs');
  });

  /** Presses the share button of the (glass) header. */
  function share(): void {
    const options = mockNavigation.setOptions.mock.calls
      .map(([value]) => value)
      .filter(
        value =>
          typeof value.headerRight === 'function' ||
          typeof value.unstable_headerRightItems === 'function',
      )
      .at(-1);
    const element =
      typeof options.headerRight === 'function'
        ? options.headerRight()
        : options.unstable_headerRightItems()[0].element;
    let right!: TestRenderer.ReactTestRenderer;
    act(() => {
      right = TestRenderer.create(element);
    });
    const [button] = right.root.findAll(
      node =>
        node.props.accessibilityLabel === 'Share page' &&
        typeof node.props.onPress === 'function',
    );
    act(() => button.props.onPress());
    act(() => right.unmount());
  }

  it('shares an IndoPak page as the Madani page that holds most of it (609 -> 603)', () => {
    mockGlass.on = true;
    mockServing.edition = 'indopak';
    renderViewer({pageNumber: 609, pageEdition: 'indopak'});
    share();
    expect((shareUrl as jest.Mock).mock.calls).toEqual([
      [
        'https://share.test/mushaf/603?theme=light',
        'Check out page 603 of the Quran on Reader',
      ],
    ]);
  });

  it('shares a Madani page as it is', () => {
    mockGlass.on = true;
    renderViewer({pageNumber: 604});
    share();
    expect((shareUrl as jest.Mock).mock.calls).toEqual([
      [
        'https://share.test/mushaf/604?theme=light',
        'Check out page 604 of the Quran on Reader',
      ],
    ]);
  });
});
