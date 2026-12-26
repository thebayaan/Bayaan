/**
 * Regression tests for GitHub #482 covering the Mushaf viewer render lifecycle
 * and Skia object disposal:
 * - Horizontal Mushaf FlatLists use bounded windowSize={3} / maxToRenderPerBatch={2}.
 * - Page turns keep `renderItem` stable and do not re-render already-mounted pages.
 * - SkiaLine disposes every ParagraphBuilder and reuses/disposes one stroke SkPaint.
 * - SkiaSurahHeader disposes builders/filters/paints/paragraphs, avoids Skia.Point
 *   allocation, and clips in an outer Group BEFORE inner layer saveLayer.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

type MockViewability = {viewableItems: Array<{item: unknown; index: number}>};

interface CapturedListProps {
  data: unknown[];
  renderItem: (info: {
    item: unknown;
    index: number;
  }) => React.ReactElement | null;
  windowSize?: number;
  maxToRenderPerBatch?: number;
  onViewableItemsChanged?: (info: MockViewability) => void;
}

const mockListCapture = {
  props: null as CapturedListProps | null,
  renderItemHistory: [] as Array<CapturedListProps['renderItem']>,
  mountedPages: [1, 2, 3],
};

const mockSkiaPageRenders = new Map<number, number>();
const mockFacing = {facingPages: false};
const mockI18nState = {language: 'en'};

jest.mock('react-i18next', () => ({
  ...jest.requireActual('react-i18next'),
  useTranslation: () => ({
    t: (key: string) => `${mockI18nState.language}:${key}`,
    i18n: {language: mockI18nState.language},
  }),
}));

const mockSkiaTracker = {
  builders: [] as Array<{disposed: boolean}>,
  paragraphs: [] as Array<{disposed: boolean}>,
  paints: [] as Array<{disposed: boolean; colorSets: number}>,
  colorFilters: [] as Array<{disposed: boolean}>,
  deferredDisposed: [] as unknown[],
  pointCalls: 0,
};

jest.mock('@shopify/react-native-skia', () => {
  const makeBuilder = () => {
    const bState = {disposed: false};
    mockSkiaTracker.builders.push(bState);
    const builder: Record<string, jest.Mock> = {
      pushStyle: jest.fn(() => builder),
      pop: jest.fn(() => builder),
      addText: jest.fn(() => builder),
      build: jest.fn(() => {
        const pState = {disposed: false};
        mockSkiaTracker.paragraphs.push(pState);
        return {
          layout: jest.fn(),
          getLongestLine: jest.fn(() => 120),
          getHeight: jest.fn(() => 36),
          getRectsForRange: jest.fn(() => []),
          dispose: jest.fn(() => {
            pState.disposed = true;
          }),
        };
      }),
      dispose: jest.fn(() => {
        bState.disposed = true;
      }),
    };
    return builder;
  };
  return {
    Group: 'Group',
    Paragraph: 'Paragraph',
    RoundedRect: 'RoundedRect',
    Text: 'SkiaText',
    Line: 'Line',
    DashPathEffect: 'DashPathEffect',
    vec: (x: number, y: number) => ({x, y}),
    BlendMode: {SrcIn: 5},
    PaintStyle: {Stroke: 1},
    StrokeCap: {Round: 1},
    StrokeJoin: {Round: 1},
    TextHeightBehavior: {DisableAll: 3},
    TextDirection: {RTL: 0, LTR: 1},
    Skia: {
      Color: (c: string) => c,
      Point: (x: number, y: number) => {
        mockSkiaTracker.pointCalls += 1;
        return {x, y};
      },
      ParagraphBuilder: {Make: jest.fn(() => makeBuilder())},
      Paint: jest.fn(() => {
        const state = {disposed: false, colorSets: 0};
        mockSkiaTracker.paints.push(state);
        return {
          setAntiAlias: jest.fn(),
          setColor: jest.fn(() => {
            state.colorSets += 1;
          }),
          setStyle: jest.fn(),
          setStrokeWidth: jest.fn(),
          setStrokeCap: jest.fn(),
          setStrokeJoin: jest.fn(),
          setColorFilter: jest.fn(),
          dispose: jest.fn(() => {
            state.disposed = true;
          }),
        };
      }),
      ColorFilter: {
        MakeBlend: jest.fn(() => {
          const state = {disposed: false};
          mockSkiaTracker.colorFilters.push(state);
          return {
            dispose: jest.fn(() => {
              state.disposed = true;
            }),
          };
        }),
      },
    },
  };
});

jest.mock('@/utils/skiaDeferredDispose', () => ({
  disposeAfterPendingDraws: (objects: ReadonlyArray<unknown>) => {
    for (const obj of objects) {
      if (obj != null) mockSkiaTracker.deferredDisposed.push(obj);
    }
  },
}));

jest.mock('react-native-gesture-handler', () => {
  const ReactActual = jest.requireActual('react');
  // Simulate VirtualizedList's CellRenderer memoization: cells only re-render
  // when `renderItem` or `item` changes identity.
  const Cell = ReactActual.memo(
    ({
      renderItem,
      item,
      index,
    }: {
      renderItem: CapturedListProps['renderItem'];
      item: unknown;
      index: number;
    }) => renderItem({item, index}),
  );
  return {
    FlatList: ReactActual.forwardRef(
      (props: CapturedListProps, ref: unknown) => {
        mockListCapture.props = props;
        mockListCapture.renderItemHistory.push(props.renderItem);
        ReactActual.useImperativeHandle(ref, () => ({
          scrollToIndex: jest.fn(),
        }));
        const items = props.data.slice(0, 3);
        return ReactActual.createElement(
          ReactActual.Fragment,
          null,
          items.map((item, index) =>
            ReactActual.createElement(Cell, {
              key: String(index),
              renderItem: props.renderItem,
              item,
              index,
            }),
          ),
        );
      },
    ),
  };
});

jest.mock('../skia/SkiaPage', () => {
  const ReactActual = jest.requireActual('react');
  return {
    __esModule: true,
    default: ReactActual.memo(({pageNumber}: {pageNumber: number}) => {
      mockSkiaPageRenders.set(
        pageNumber,
        (mockSkiaPageRenders.get(pageNumber) ?? 0) + 1,
      );
      return null;
    }),
  };
});
jest.mock('../qcf/QCFPage', () => () => null);
jest.mock('../reading/ReadingPageView', () => () => null);
jest.mock('../skia/ContinuousMushafView', () => () => null);
jest.mock('../reading/ContinuousListView', () => () => null);
jest.mock('../RecitationMicButton', () => ({
  useRecitationFollowAlong: () => undefined,
}));

const stableLayoutMetrics = () => ({
  facingPages: mockFacing.facingPages,
  scrollContainerHeight: undefined,
  pageWidth: 390,
  screenWidth: mockFacing.facingPages ? 1024 : 390,
  screenHeight: 844,
  contentWidth: 374,
  contentHeight: 614,
  paddingHorizontal: 8,
  paddingTop: 130,
  paddingBottom: 100,
  baseLineHeight: 40,
  facingGap: 8,
  pageOffsetX: 0,
  centerShortPages: true,
  symmetricEdges: false,
});
let mockCachedMetrics = stableLayoutMetrics();

jest.mock('../constants', () => ({
  ...jest.requireActual('../constants'),
  useMushafLayout: () => mockCachedMetrics,
}));

jest.mock('expo-keep-awake', () => ({useKeepAwake: () => undefined}));
jest.mock('react-native-worklets', () => ({
  runOnJS: (fn: (...args: unknown[]) => unknown) => fn,
  scheduleOnRN: (fn: (...args: unknown[]) => unknown, ...args: unknown[]) =>
    fn(...args),
}));
jest.mock('react-native-reanimated', () => {
  const {View: AnimatedView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: {View: AnimatedView},
    Easing: {
      bezier: () => () => 0,
      cubic: () => 0,
      linear: () => 0,
      out: (fn: unknown) => fn,
      inOut: (fn: unknown) => fn,
    },
    useSharedValue: (value: unknown) => ({value}),
    useAnimatedStyle: () => ({}),
    useReducedMotion: () => false,
    withTiming: (value: unknown) => value,
  };
});
jest.mock('expo-router', () => ({
  useRouter: () => ({back: jest.fn()}),
  useNavigation: () => ({
    setOptions: jest.fn(),
    addListener: jest.fn(() => () => undefined),
  }),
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
  USE_GLASS: true,
  useGlassColorScheme: () => 'light',
  useGlassTint: () => undefined,
}));
jest.mock('@/hooks/useMushafAutoPageTurn', () => ({
  useMushafAutoPageTurn: () => undefined,
}));
jest.mock('@expo/vector-icons', () => ({
  Ionicons: () => null,
  Feather: () => null,
}));
jest.mock('@/utils/shareUtils', () => ({
  mushafShareUrl: () => '',
  shareUrl: () => undefined,
}));
jest.mock('@/config/branding', () => ({__esModule: true, default: {}}));
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn()},
}));
jest.mock('expo-glass-effect', () => ({GlassView: () => null}));
jest.mock('@/components/FrostedView', () => ({FrostedView: () => null}));
jest.mock('@/components/BackButton', () => ({BackButton: () => null}));
jest.mock('../MushafSearchView', () => ({
  __esModule: true,
  default: () => null,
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
jest.mock('@/services/mushaf/MushafSessionStore', () => ({
  mushafSessionStore: {
    getLastReadPage: () => null,
    getLastReadSurahId: () => null,
    setLastRead: jest.fn(),
    setLastReadPage: jest.fn(),
  },
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => {
  const pageToSurah = {1: 1, 2: 2, 3: 2, 4: 2, 5: 2};
  const surahStartPages = {1: 1, 2: 2};
  return {
    digitalKhattDataService: {
      initialized: true,
      rewayah: 'hafs',
      getPageLines: () => [],
      getPageToSurah: () => pageToSurah,
      getSurahStartPages: () => surahStartPages,
      subscribeCacheChanges: () => () => undefined,
    },
  };
});
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: () => ['2:1'],
  },
  followShownRewayah: () => () => undefined,
  verseNavigationTarget: () => ({}),
}));
jest.mock('@/services/mushaf/QuranTextService', () => {
  const word = (startIndex: number, endIndex: number) => ({
    startIndex,
    endIndex,
    text: '',
    baseText: '',
    baseIndexes: [],
    subwords: [],
  });
  return {
    FONTSIZE: 1000,
    SPACEWIDTH: 100,
    SpaceType: {Simple: 1, Aya: 2},
    quranTextService: {
      getLineInfo: () => ({lineType: 0, lineWidthRatio: 1, isCentered: false}),
      getLineText: () => 'ابت جحخ دذر',
      analyzeText: () => ({
        ayaSpaceIndexes: [],
        simpleSpaceIndexes: [3, 7],
        spaces: new Map([
          [3, 1],
          [7, 1],
        ]),
        wordInfos: [word(0, 2), word(4, 6), word(8, 10)],
      }),
    },
  };
});
jest.mock('@/services/mushaf/lineFitCache', () => ({
  getLineFit: () => undefined,
  lineFitKey: () => 'k',
  setLineFit: () => undefined,
}));
jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      loadAnnotationsForSurahs: jest.fn(async () => undefined),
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
      updateActiveChain: jest.fn(),
      startNewChain: jest.fn(),
    })),
  };
});
jest.mock('@/store/mushafNavigationStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useMushafNavigationStore: create(() => ({
      pendingNavigation: null,
      clearPendingNavigation: jest.fn(),
      readerOpened: () => () => undefined,
      requestId: 0,
    })),
  };
});
jest.mock('@/store/mushafPlayerStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useMushafPlayerStore: create(() => ({
      playbackState: 'idle',
      currentPage: 1,
      isSearchMode: false,
      isImmersive: false,
    })),
  };
});
jest.mock('@/store/mushafVerseSelectionStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    SELECTION_FLASH_MS: 1000,
    flashedSelectionClearer: () => () => undefined,
    useMushafVerseSelectionStore: create(() => ({
      selectedVerseKeys: [],
      clearSelection: jest.fn(),
    })),
  };
});
jest.mock('@/services/mushaf/QCFDataService', () => ({
  qcfDataService: {getPage: () => ({lines: []})},
}));
jest.mock('@/services/mushaf/QCFFontLoader', () => ({
  qcfFontLoader: {
    prefetch: jest.fn(),
    ensure: jest.fn(() => Promise.resolve()),
  },
  getQCFFontVariant: () => 'v4',
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: true, fontMgr: null},
}));
jest.mock('../qcf/useDrawsQCF', () => ({useDrawsQCF: () => false}));

import MushafViewer from '../main';
import SkiaLine from '../skia/SkiaLine';
import SkiaSurahHeader from '../skia/SkiaSurahHeader';

describe('MushafViewer virtualization and page-turn render isolation (#482)', () => {
  beforeEach(() => {
    mockListCapture.props = null;
    mockListCapture.renderItemHistory.length = 0;
    mockSkiaPageRenders.clear();
    mockFacing.facingPages = false;
    mockI18nState.language = 'en';
    mockCachedMetrics = stableLayoutMetrics();
  });

  it('bounds single-page FlatList windowSize to 3 and does not re-render mounted pages on page turns', () => {
    let tree!: TestRenderer.ReactTestRenderer;
    act(() => {
      tree = TestRenderer.create(<MushafViewer pageNumber={1} />);
    });

    expect(mockListCapture.props?.windowSize).toBe(3);
    expect(mockListCapture.props?.maxToRenderPerBatch).toBe(2);
    expect(mockSkiaPageRenders.get(1)).toBe(1);
    expect(mockSkiaPageRenders.get(2)).toBe(1);
    expect(mockSkiaPageRenders.get(3)).toBe(1);

    const initialRenderItem = mockListCapture.renderItemHistory[0];

    // Simulate 10 page turns
    for (let page = 2; page <= 11; page++) {
      act(() => {
        mockListCapture.props?.onViewableItemsChanged?.({
          viewableItems: [{item: page, index: page - 1}],
        });
      });
    }

    // `renderItem` never changed identity across any page turn
    for (const fn of mockListCapture.renderItemHistory) {
      expect(fn).toBe(initialRenderItem);
    }
    // Already-mounted SkiaPage instances were never needlessly re-rendered
    expect(mockSkiaPageRenders.get(1)).toBe(1);
    expect(mockSkiaPageRenders.get(2)).toBe(1);
    expect(mockSkiaPageRenders.get(3)).toBe(1);

    act(() => tree.unmount());
  });

  it('bounds iPad spread FlatList windowSize to 3', () => {
    mockFacing.facingPages = true;
    mockCachedMetrics = stableLayoutMetrics();

    let tree!: TestRenderer.ReactTestRenderer;
    act(() => {
      tree = TestRenderer.create(<MushafViewer pageNumber={1} />);
    });

    expect(mockListCapture.props?.windowSize).toBe(3);
    expect(mockListCapture.props?.maxToRenderPerBatch).toBe(2);

    act(() => tree.unmount());
  });

  it('invalidates renderItem and updates DKSpreadView when i18n language changes', () => {
    let tree!: TestRenderer.ReactTestRenderer;
    act(() => {
      tree = TestRenderer.create(<MushafViewer pageNumber={1} />);
    });

    const renderItemEn = mockListCapture.renderItemHistory[0];
    expect(mockSkiaPageRenders.get(1)).toBe(1);

    mockI18nState.language = 'ar';
    act(() => {
      tree.update(<MushafViewer pageNumber={1} />);
    });

    const renderItemAr =
      mockListCapture.renderItemHistory[
        mockListCapture.renderItemHistory.length - 1
      ];
    expect(renderItemAr).not.toBe(renderItemEn);

    act(() => tree.unmount());
  });
});

describe('Skia component disposal and saveLayer clipping (#482)', () => {
  beforeEach(() => {
    mockSkiaTracker.builders.length = 0;
    mockSkiaTracker.paragraphs.length = 0;
    mockSkiaTracker.paints.length = 0;
    mockSkiaTracker.colorFilters.length = 0;
    mockSkiaTracker.deferredDisposed.length = 0;
    mockSkiaTracker.pointCalls = 0;
  });

  it('SkiaLine disposes every ParagraphBuilder and reuses/disposes one stroke SkPaint', () => {
    const charToColor = new Map<number, string>([
      [0, '#ff0000'],
      [1, '#00ff00'],
      [4, '#0000ff'],
      [8, '#ff00ff'],
    ]);

    let tree!: TestRenderer.ReactTestRenderer;
    act(() => {
      tree = TestRenderer.create(
        <SkiaLine
          pageNumber={10}
          lineIndex={1}
          fontMgr={{} as never}
          justResult={{
            fontFeatures: new Map(),
            simpleSpacing: 150,
            ayaSpacing: 150,
            fontSizeRatio: 1,
          }}
          pageWidth={140}
          fontSize={20}
          margin={10}
          yPos={40}
          textColor="#000000"
          charToColor={charToColor}
          arabicTextWeight="bold"
        />,
      );
    });

    // Every ParagraphBuilder created (base + fit + stroke) is disposed synchronously
    expect(mockSkiaTracker.builders.length).toBeGreaterThanOrEqual(2);
    expect(mockSkiaTracker.builders.every(b => b.disposed)).toBe(true);

    // Only ONE SkPaint was allocated for the entire stroke pass (reused via setColor),
    // and it was disposed synchronously in finally.
    expect(mockSkiaTracker.paints).toHaveLength(1);
    expect(mockSkiaTracker.paints[0].colorSets).toBeGreaterThan(1);
    expect(mockSkiaTracker.paints[0].disposed).toBe(true);

    // Unmounting defer-disposes the active paragraph & strokeParagraph
    act(() => tree.unmount());
    expect(mockSkiaTracker.deferredDisposed.length).toBeGreaterThanOrEqual(2);
  });

  it('SkiaSurahHeader clips outer Group before inner layer saveLayer and disposes all resources', () => {
    const mockDividerFont = {
      getGlyphIDs: jest.fn(() => [1]),
      getGlyphWidths: jest.fn(() => [300]),
      getMetrics: jest.fn(() => ({ascent: -24, descent: 6})),
    };

    let tree!: TestRenderer.ReactTestRenderer;
    act(() => {
      tree = TestRenderer.create(
        <SkiaSurahHeader
          dividerFont={mockDividerFont as never}
          fontMgr={{} as never}
          nameFontSize={24}
          surahNumber={2}
          yPos={80}
          pageWidth={360}
          dividerColor="#333333"
          nameColor="#111111"
          lineHeight={40}
          variant="withIcon"
        />,
      );
    });

    // No JSI Skia.Point allocations during render
    expect(mockSkiaTracker.pointCalls).toBe(0);
    // ParagraphBuilder and temporary ColorFilter disposed immediately
    expect(mockSkiaTracker.builders).toHaveLength(1);
    expect(mockSkiaTracker.builders[0].disposed).toBe(true);
    expect(mockSkiaTracker.colorFilters).toHaveLength(1);
    expect(mockSkiaTracker.colorFilters[0].disposed).toBe(true);

    // Outer Group clips to a header-sized rect BEFORE inner Group runs layer saveLayer
    const groups = tree.root.findAll(n => (n.type as unknown) === 'Group');
    const clipGroup = groups.find(g => g.props.clip != null);
    expect(clipGroup).toBeDefined();
    expect(clipGroup?.props.layer).toBeUndefined();
    expect(clipGroup?.props.clip.width).toBeLessThanOrEqual(360);
    expect(clipGroup?.props.clip.height).toBeLessThan(120);

    const innerLayerGroup = clipGroup?.findAll(
      n => (n.type as unknown) === 'Group' && n.props.layer != null,
    );
    expect(innerLayerGroup).toHaveLength(1);

    // Unmount defer-disposes both qcfParagraph and qcfColorPaint
    act(() => tree.unmount());
    expect(mockSkiaTracker.deferredDisposed).toHaveLength(2);
  });
});
