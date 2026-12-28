// @ai-generated
/**
 * The hit test of the two DigitalKhatt page renderers: SkiaPage (the paged
 * view) and MushafPageContent (a page of the vertical view). Each keeps the
 * paragraph of each drawn line for its hit test. A line that stops drawing
 * while its page stays mounted (its text goes empty, or it has no layout
 * any more) disposes its paragraph, and its entry leaves the hit test with
 * it: a touch on that line finds no text and never reads the freed
 * paragraph.
 *
 * SkiaLine is a stand-in with SkiaLine's contract: it builds one paragraph
 * for a line with text, registers it in an effect (onParagraphReady), and in
 * the cleanup of that paragraph calls onParagraphDisposed and then disposes
 * it. A disposed paragraph throws on use, as Skia's does. The hit test is
 * read through the charAt function each page gives useVerseUnitDragSelect.
 *
 * The same pages pin what the two share (one hook since #541), on each
 * page's own layout: the hit test (the canvas origin, the line lookup and
 * the touch point inside the line's paragraph), the tap (a word marked while
 * reciting opens it, any other tap is the page's own), the long-press and
 * iOS drag-select gestures, and the playback and selection colours.
 * SkiaPage centres IndoPak's last page (610) as it centres pages 1 and 2, and
 * its hit test finds the lines where they are drawn.
 *
 * A line of the stock layout (dkStockLayout.ts) registers its paragraph with
 * how it is read (stockLine.ts): the paragraph holds an override character
 * and the line's stock text, and is drawn narrowed sideways. `mockStock.lines`
 * names the lines the stand-in registers so. The block before the last pins
 * the geometry a page of a family set the stock way gives its lines and its
 * justifier.
 *
 * The last block pins which surah titles of the vertical view are told of a
 * line drawn above them (SkiaSurahHeader's hasLineAbove), also on a page on
 * screen that switches family: its pages are stacked with no gap, so a title
 * that opens a page is under the last line of the page above.
 * SkiaSurahHeader is a stand-in that keeps what it was last told.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import type {SkParagraph} from '@shopify/react-native-skia';

// Types used inside the jest.mock factories (which may only reference
// mock-prefixed names).
interface MockLine {
  line_type: 'surah_name' | 'basmallah' | 'ayah';
  surah_number: number;
}
interface MockHit {
  xScale: number;
  charIndexOf: (paragraphIndex: number) => number;
}
interface MockSkiaLineProps {
  pageNumber: number;
  lineIndex: number;
  pageWidth?: number;
  fontSize?: number;
  margin?: number;
  fontFamily?: string;
  yPos?: number;
  textIdentity?: string | null;
  onParagraphReady?: (
    lineIndex: number,
    paragraph: SkParagraph,
    xPos: number,
    hit?: MockHit,
  ) => void;
  onParagraphDisposed?: (lineIndex: number) => void;
}
type MockCharAt = (
  x: number,
  y: number,
) => {lineIndex: number; charIndex: number} | null;
interface MockGesture {
  kind: string;
  config: [string, unknown][];
  handlers: Record<string, (event?: {x: number; y: number}) => void>;
  gestures?: MockGesture[];
}

// Shared with the mock factories below (read lazily, after module init).
const mockPage = {
  lines: [] as MockLine[],
  /** The text of each line (quranTextService.getLineText). */
  texts: [] as string[],
  /** The layout of each line; a line with none is not drawn. */
  layout: [] as unknown[],
  identity: 'hafs@1',
  /** The text the page is served (getPageText): its face follows it. */
  text: 'uthmani' as 'uthmani' | 'indopak',
  /** The page edition served (servedPageEdition). */
  edition: 'madani' as 'madani' | 'indopak',
  listeners: new Set<() => void>(),
};
/** Where each stand-in SkiaLine draws its paragraph (its xPos). */
const MOCK_X_POS = -500;
const mockHitTest = {charAt: null as MockCharAt | null};
/** Where each touch landed in a paragraph (getGlyphPositionAtCoordinate). */
const mockParagraphReads: {lineIndex: number; x: number; y: number}[] = [];
/** The gesture each page last gave its GestureDetector. */
const mockGestures = {detector: null as MockGesture | null};
const mockDrag = {calls: [] as [string, ...number[]][]};
const mockSheets: {name: string; payload: unknown}[] = [];
const mockRecitation = {
  marks: [] as unknown[],
  /** The line and character the first mark is on (markAtChar). */
  markedAt: null as {lineIndex: number; charIndex: number} | null,
};
const mockTheme = {isDarkMode: false};
const mockStock = {
  /** The lines drawn the stock way: how far each is narrowed, and where its
   *  stock text has a space the line text has not (after a rub el hizb). */
  lines: new Map<number, {xScale: number; insertedSpaces: number[]}>(),
};
/** What each stand-in SkiaLine was last drawn with. */
const mockLineProps = new Map<
  number,
  {pageWidth?: number; fontSize?: number; margin?: number; fontFamily?: string}
>();
/** Where each stand-in SkiaLine was last drawn (its yPos), by line index. */
const mockLineTops = new Map<number, number | undefined>();
/** The layouts the pages asked JustService for. */
const mockLayoutAsks: {ratio: number; page: number; fontFamily: string}[] = [];
/** The family of each quranTextService.getLineInfo call. */
const mockLineInfoFamilies: (string | undefined)[] = [];
/** What each stand-in SkiaSurahHeader was last told of a line above it, by
 *  its yPos. */
const mockHeaders = new Map<number, boolean | undefined>();
// @ai The last text canvas's style, and how far down its lines are drawn.
const mockCanvas = {
  style: null as {height: number; marginTop?: number} | null,
  drop: 0,
};
const mockHighlightLayers = {
  last: null as {playbackColor: string; selectionColor: string} | null,
};

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
// The Canvas draws its children in a React root of its own, from a layout
// effect, as Skia's Canvas does: a line's effects run after its page's.
jest.mock('@shopify/react-native-skia', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const Renderer = jest.requireActual<typeof import('react-test-renderer')>(
    'react-test-renderer',
  );
  const Canvas = ({
    children,
    style,
  }: {
    children?: React.ReactNode;
    style?: {height: number; marginTop?: number};
  }) => {
    mockCanvas.style = style ?? null; // @ai
    const root = ReactActual.useRef<ReturnType<typeof Renderer.create> | null>(
      null,
    );
    ReactActual.useLayoutEffect(() => {
      const element = ReactActual.createElement(
        ReactActual.Fragment,
        null,
        children,
      ) as unknown as Parameters<typeof Renderer.create>[0];
      if (root.current) root.current.update(element);
      else root.current = Renderer.create(element);
    }, [children]);
    ReactActual.useEffect(
      () => () => {
        root.current?.unmount();
        root.current = null;
      },
      [],
    );
    return null;
  };
  // @ai-start
  const Group = ({
    children,
    transform,
  }: {
    children?: React.ReactNode;
    transform?: {translateY: number}[];
  }) => {
    mockCanvas.drop = transform?.[0]?.translateY ?? 0;
    return ReactActual.createElement(ReactActual.Fragment, null, children);
  };
  // @ai-end
  return {Canvas, Group, Skia: {}};
});
jest.mock('@/hooks/useMushafFontMgr', () => {
  const fontMgr = {};
  return {useMushafFontMgr: () => fontMgr};
});
jest.mock('react-native-gesture-handler', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  // A gesture builder that records its configuration and its callbacks.
  const builder = (kind: string) => () => {
    const gesture: MockGesture & Record<string, unknown> = {
      kind,
      config: [],
      handlers: {},
    };
    for (const method of [
      'minDuration',
      'maxDistance',
      'activateAfterLongPress',
      'minDistance',
    ]) {
      gesture[method] = (value: unknown) => {
        gesture.config.push([method, value]);
        return gesture;
      };
    }
    for (const method of ['onStart', 'onUpdate', 'onEnd']) {
      gesture[method] = (handler: () => void) => {
        gesture.handlers[method] = handler;
        return gesture;
      };
    }
    return gesture;
  };
  return {
    Gesture: {
      LongPress: builder('LongPress'),
      Pan: builder('Pan'),
      Tap: builder('Tap'),
      Exclusive: (...gestures: MockGesture[]) => ({
        kind: 'Exclusive',
        config: [],
        handlers: {},
        gestures,
      }),
    },
    GestureDetector: ({
      gesture,
      children,
    }: {
      gesture: MockGesture;
      children?: React.ReactNode;
    }) => {
      mockGestures.detector = gesture;
      return ReactActual.createElement(ReactActual.Fragment, null, children);
    },
  };
});
jest.mock('react-native-worklets', () => ({runOnJS: (fn: unknown) => fn}));
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {
    show: (name: string, options: {payload: unknown}) => {
      mockSheets.push({name, payload: options.payload});
      return Promise.resolve();
    },
  },
}));
jest.mock('@/services/mushaf/QuranTextService', () => ({
  quranTextService: {
    getLineInfo: (_page: number, _lineIndex: number, fontFamily?: string) => {
      mockLineInfoFamilies.push(fontFamily);
      return {lineWidthRatio: 1};
    },
    getLineText: (_page: number, lineIndex: number) =>
      mockPage.texts[lineIndex] ?? '',
  },
  PAGE_WIDTH: 1000,
  MARGIN: 10,
  FONTSIZE: 100,
}));
jest.mock('@/services/mushaf/JustificationService', () => ({
  JustService: {
    getCachedPageLayout: (ratio: number, page: number, fontFamily: string) => {
      mockLayoutAsks.push({ratio, page, fontFamily});
      return mockPage.layout;
    },
    getPageLayout: (
      page: number,
      ratio: number,
      _fontMgr: unknown,
      fontFamily: string,
    ) => {
      mockLayoutAsks.push({ratio, page, fontFamily});
      return mockPage.layout;
    },
  },
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'hafs',
    get servedPageEdition() {
      return mockPage.edition;
    },
    getPageLines: () => mockPage.lines,
    getBasmalaSurah: () => null,
    subscribeCacheChanges: (listener: () => void) => {
      mockPage.listeners.add(listener);
      return () => {
        mockPage.listeners.delete(listener);
      };
    },
  },
  // Hafs has no family of its own: the page's comes from the font setting
  // and the text served.
  getRewayahFontFamily: () => null,
}));
jest.mock('@/services/mushaf/MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {setPageLayout: () => undefined},
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getShownVerseUnits: () => null,
    // The word flash of a search hit (useWordFlashHighlights).
    getOrderedVerseKeysForPage: () => [],
  },
}));
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: {
    subscribe: () => () => undefined,
    getVersion: () => 0,
  },
}));
jest.mock('@/services/mushaf/ThemeDataService', () => ({
  themeDataService: {},
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {quranCommonTypeface: null},
}));
jest.mock('@/constants/mushafAllahHighlight', () => ({
  getAllahNameHighlightColorHex: () => '#000000',
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {isDarkMode: mockTheme.isDarkMode},
    isDarkMode: mockTheme.isDarkMode,
  }),
}));
jest.mock('@/store/mushafSettingsStore', () => {
  const settings = {
    showTajweed: false,
    showThemes: false,
    uthmaniFont: 'v2',
    mushafRenderer: 'dk_v2',
    arabicTextWeight: 'normal',
    showAllahNameHighlight: false,
    allahNameHighlightColor: 'default',
    rewayah: 'hafs',
    showRewayahDiffs: false,
  };
  return {
    useMushafSettingsStore: (selector: (s: typeof settings) => unknown) =>
      selector(settings),
  };
});
jest.mock('@/store/tajweedStore', () => ({
  useTajweedStore: (selector: (s: {indexedTajweedData: null}) => unknown) =>
    selector({indexedTajweedData: null}),
}));
jest.mock('@/store/mushafVerseSelectionStore', () => {
  const selection = {
    selectedVerseKeys: [],
    selectedRewayah: null,
    selectedPageNumber: null,
  };
  return {
    useMushafVerseSelectionStore: (
      selector: (s: typeof selection) => unknown,
    ) => selector(selection),
  };
});
jest.mock('@/store/verseAnnotationsStore', () => {
  const annotations = {
    highlights: {},
    bookmarkedVerseKeys: new Set<string>(),
    bookmarkRows: [],
    highlightRows: [],
  };
  return {
    useVerseAnnotationsStore: (selector: (s: typeof annotations) => unknown) =>
      selector(annotations),
  };
});
jest.mock('@/store/mushafPlayerStore', () => ({
  usePlaybackBasmalaSurah: () => null,
}));
jest.mock('@/store/recitationTrackingStore', () => ({
  useRecitationTrackingStore: {
    getState: () => ({marks: mockRecitation.marks}),
  },
}));
jest.mock('../recitationTap', () => ({
  markAtChar: (line: MockLine, charIndex: number, marks: unknown[]) => {
    const at = mockRecitation.markedAt;
    const {lines} = mockPage;
    return at && line === lines[at.lineIndex] && charIndex === at.charIndex
      ? marks[0]
      : null;
  },
}));
jest.mock('../SkiaLine', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const {quranTextService} = jest.requireMock<{
    quranTextService: {getLineText: (page: number, line: number) => string};
  }>('@/services/mushaf/QuranTextService');
  // SkiaLine reads a stock paragraph's index with this.
  const {stockSourceIndex} =
    jest.requireActual<typeof import('../stockLine')>('../stockLine');
  const makeParagraph = (lineIndex: number) => {
    let disposed = false;
    return {
      getGlyphPositionAtCoordinate: (x: number, y: number) => {
        if (disposed) {
          throw new Error(
            `Attempted to access a disposed object (line ${lineIndex})`,
          );
        }
        mockParagraphReads.push({lineIndex, x, y});
        return 7;
      },
      dispose: () => {
        disposed = true;
      },
    } as unknown as SkParagraph;
  };
  const MockSkiaLine = ({
    pageNumber,
    lineIndex,
    pageWidth,
    fontSize,
    margin,
    fontFamily,
    yPos,
    textIdentity,
    onParagraphReady,
    onParagraphDisposed,
  }: MockSkiaLineProps) => {
    mockLineProps.set(lineIndex, {pageWidth, fontSize, margin, fontFamily});
    mockLineTops.set(lineIndex, yPos);
    const paragraph = ReactActual.useMemo(
      () =>
        quranTextService.getLineText(pageNumber, lineIndex)
          ? makeParagraph(lineIndex)
          : null,
      // textIdentity: the line text follows it, as in SkiaLine.
      [pageNumber, lineIndex, textIdentity],
    );
    ReactActual.useEffect(
      () => () => {
        if (paragraph) {
          onParagraphDisposed?.(lineIndex);
        }
        paragraph?.dispose();
      },
      [paragraph, lineIndex, onParagraphDisposed],
    );
    ReactActual.useEffect(() => {
      if (paragraph && onParagraphReady) {
        // As SkiaLine: a line of the older layout registers no `hit`.
        const stock = mockStock.lines.get(lineIndex);
        const hit = stock
          ? {
              xScale: stock.xScale,
              charIndexOf: (paragraphIndex: number) =>
                stockSourceIndex(stock, paragraphIndex),
            }
          : undefined;
        onParagraphReady(lineIndex, paragraph, MOCK_X_POS, hit);
      }
    }, [paragraph, lineIndex, onParagraphReady]);
    return null;
  };
  return {__esModule: true, default: MockSkiaLine};
});
jest.mock('../SkiaSurahHeader', () => ({
  __esModule: true,
  default: ({yPos, hasLineAbove}: {yPos: number; hasLineAbove?: boolean}) => {
    mockHeaders.set(yPos, hasLineAbove);
    return null;
  },
}));
jest.mock('../pageOverlays', () => ({
  computeLineAllahNameColorMaps: () => null,
  computeLineCharRuleMaps: () => null,
  computeLineTajweedMaps: () => null,
  computePageDiffBackgrounds: () => null,
  getPageText: () => mockPage.text,
  getPageTextIdentity: () => mockPage.identity,
  isRewayahDiffPaintEnabled: () => false,
  isTajweedEnabled: () => false,
}));
jest.mock('../verseHighlightLayers', () => ({
  basmalaPlaybackLines: () => null,
  computeUnitPageHighlightLayers: (args: {
    playbackColor: string;
    selectionColor: string;
  }) => {
    mockHighlightLayers.last = {
      playbackColor: args.playbackColor,
      selectionColor: args.selectionColor,
    };
    return null;
  },
}));
jest.mock('../playbackBand', () => ({usePlaybackBand: () => null}));
jest.mock('../useRecitationLineHighlights', () => {
  const none = new Map();
  return {useRecitationLineHighlights: () => none};
});
jest.mock('../useRecitationHiddenText', () => ({
  useRecitationHiddenText: () => null,
}));
jest.mock('../useRecitationMarkColors', () => ({
  useRecitationMarkColors: () => null,
}));
jest.mock('../verseUnitDragSelect', () => {
  const handlers = {
    onDragStart: (x: number, y: number) => {
      mockDrag.calls.push(['start', x, y]);
    },
    onDragUpdate: (x: number, y: number) => {
      mockDrag.calls.push(['update', x, y]);
    },
    onDragEnd: () => {
      mockDrag.calls.push(['end']);
    },
  };
  return {
    useVerseUnitDragSelect: (_page: number, charAt: MockCharAt) => {
      mockHitTest.charAt = charAt;
      return handlers;
    },
  };
});

import {Platform} from 'react-native';
import SkiaPage from '../SkiaPage';
import MushafPageContent from '../MushafPageContent';
import {buildRenderConstants} from '../continuousRenderConstants';
import {calculateLineYPositions, getMushafLayout} from '../../constants';
import {dkPageGeometry} from '@/services/mushaf/dkPageGeometry';
import {
  INDOPAK_MIN_LINE_PITCH,
  STOCK_LINE_UNITS,
  setStockDrawingSupported,
} from '@/services/mushaf/dkStockLayout';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const PAGE = 50;
const LINE_COUNT = 3;

/** The paged view's page box (explicit metrics: no default constants). */
const PAGED = {
  screenWidth: 400,
  screenHeight: 800,
  contentWidth: 384,
  contentHeight: 600,
  baseLineHeight: 40,
  paddingHorizontal: 8,
  paddingTop: 100,
};
const CONTINUOUS = buildRenderConstants(
  getMushafLayout({width: 390, height: 844, isTablet: false}),
);
const onTap = jest.fn();

interface PageCase {
  name: string;
  render: () => JSX.Element;
  /** A touch point in the middle of a line, in the page's own frame. */
  pointOnLine: (lineIndex: number) => {x: number; y: number};
}

const PAGES: PageCase[] = [
  {
    name: 'SkiaPage (paged view)',
    render: () => (
      <SkiaPage
        pageNumber={PAGE}
        textColor="#111111"
        dividerColor="#666666"
        onTap={onTap}
        {...PAGED}
      />
    ),
    pointOnLine: lineIndex => ({
      x: PAGED.paddingHorizontal + 20,
      y:
        PAGED.paddingTop +
        lineIndex * PAGED.baseLineHeight +
        PAGED.baseLineHeight / 2,
    }),
  },
  {
    name: 'MushafPageContent (vertical view)',
    render: () => (
      <MushafPageContent
        pageNumber={PAGE}
        fontMgr={{} as never}
        textColor="#111111"
        dividerColor="#666666"
        showTajweed={false}
        indexedTajweedData={null}
        fontFamily="DigitalKhattV2"
        arabicTextWeight="normal"
        showAllahNameHighlight={false}
        allahNameHighlightColor="#000000"
        rewayah="hafs"
        showRewayahDiffs={false}
        textIdentity={mockPage.identity}
        dividerFont={null}
        nameFontSize={0}
        onTap={onTap}
        render={CONTINUOUS}
        pageHeight={15 * CONTINUOUS.baseLineHeight}
      />
    ),
    pointOnLine: lineIndex => ({
      x: CONTINUOUS.canvasMarginX + 20,
      y: lineIndex * CONTINUOUS.baseLineHeight + CONTINUOUS.baseLineHeight / 2,
    }),
  },
];

function hitAt(point: {x: number; y: number}) {
  const charAt = mockHitTest.charAt;
  if (!charAt) throw new Error('the page gave no hit test');
  return charAt(point.x, point.y);
}

beforeEach(() => {
  mockStock.lines.clear();
  mockLineProps.clear();
  mockLineTops.clear();
  mockLayoutAsks.length = 0;
  mockLineInfoFamilies.length = 0;
  mockPage.text = 'uthmani';
  mockPage.edition = 'madani';
});

// The stock switch is state of dkStockLayout: no test may leave it on.
afterEach(() => {
  setStockDrawingSupported(false);
});

describe.each(PAGES)('$name', ({render, pointOnLine}) => {
  let renderer: TestRenderer.ReactTestRenderer;

  /** A new text (a rewayah switch, a data reload) reaches the page. */
  function textChanges(): void {
    act(() => {
      mockPage.identity = 'hafs@2';
      for (const listener of [...mockPage.listeners]) listener();
      renderer.update(render());
    });
  }

  beforeEach(() => {
    mockPage.lines = Array.from({length: LINE_COUNT}, () => ({
      line_type: 'ayah' as const,
      surah_number: 2,
    }));
    mockPage.texts = ['first line', 'second line', 'third line'];
    mockPage.layout = Array.from({length: LINE_COUNT}, () => ({}));
    mockPage.identity = 'hafs@1';
    mockHitTest.charAt = null;
    act(() => {
      renderer = TestRenderer.create(render());
    });
  });

  afterEach(() => {
    act(() => renderer.unmount());
  });

  it('finds the text under a touch on each drawn line', () => {
    for (let lineIndex = 0; lineIndex < LINE_COUNT; lineIndex++) {
      expect(hitAt(pointOnLine(lineIndex))).toEqual({lineIndex, charIndex: 7});
    }
  });

  it('finds no text on a line whose text goes empty, and never reads its freed paragraph', () => {
    mockPage.texts = ['first line', '', 'third line'];
    textChanges();
    expect(() => hitAt(pointOnLine(1))).not.toThrow();
    expect(hitAt(pointOnLine(1))).toBeNull();
    expect(hitAt(pointOnLine(0))).toEqual({lineIndex: 0, charIndex: 7});
    expect(hitAt(pointOnLine(2))).toEqual({lineIndex: 2, charIndex: 7});
  });

  it('finds no text on a line that has no layout any more, and never reads its freed paragraph', () => {
    mockPage.layout = [{}, undefined, {}];
    textChanges();
    expect(() => hitAt(pointOnLine(1))).not.toThrow();
    expect(hitAt(pointOnLine(1))).toBeNull();
    expect(hitAt(pointOnLine(0))).toEqual({lineIndex: 0, charIndex: 7});
    expect(hitAt(pointOnLine(2))).toEqual({lineIndex: 2, charIndex: 7});
  });
});

// ── What the two pages share, on each page's own layout ─────────────────

function threeLines(): void {
  mockPage.lines = Array.from({length: LINE_COUNT}, () => ({
    line_type: 'ayah' as const,
    surah_number: 2,
  }));
  mockPage.texts = ['first line', 'second line', 'third line'];
  mockPage.layout = Array.from({length: LINE_COUNT}, () => ({}));
  mockPage.identity = 'hafs@1';
}

function mount(element: JSX.Element): TestRenderer.ReactTestRenderer {
  mockHitTest.charAt = null;
  mockGestures.detector = null;
  mockHighlightLayers.last = null;
  let renderer: TestRenderer.ReactTestRenderer | undefined;
  act(() => {
    renderer = TestRenderer.create(element);
  });
  if (!renderer) throw new Error('no renderer');
  return renderer;
}

/** Where a page's text canvas sits in the page, and where its lines are. */
interface TextFrame {
  originX: number;
  originY: number;
  width: number;
  height: number;
  lineTops: number[];
}

interface LayoutCase {
  name: string;
  render: () => JSX.Element;
  frame: () => TextFrame;
}

const LAYOUTS: LayoutCase[] = [
  {
    // Pages 1 and 2 centre their short block: the lines start lower.
    name: 'SkiaPage, page 1 (a centred short page)',
    render: () => (
      <SkiaPage
        pageNumber={1}
        textColor="#111111"
        dividerColor="#666666"
        {...PAGED}
      />
    ),
    frame: () => ({
      originX: PAGED.paddingHorizontal,
      originY: PAGED.paddingTop,
      width: PAGED.contentWidth,
      height: PAGED.contentHeight,
      lineTops: calculateLineYPositions(
        mockPage.lines,
        1,
        PAGED.contentHeight,
        PAGED.baseLineHeight,
      ),
    }),
  },
  {
    name: 'SkiaPage, a page with a left content margin',
    render: () => (
      <SkiaPage
        pageNumber={PAGE}
        textColor="#111111"
        dividerColor="#666666"
        contentMarginLeft={30}
        {...PAGED}
      />
    ),
    frame: () => ({
      originX: 30,
      originY: PAGED.paddingTop,
      width: PAGED.contentWidth,
      height: PAGED.contentHeight,
      lineTops: mockPage.lines.map((_, i) => i * PAGED.baseLineHeight),
    }),
  },
  {
    name: 'MushafPageContent',
    render: PAGES[1].render,
    frame: () => ({
      originX: CONTINUOUS.canvasMarginX,
      originY: 0,
      width: CONTINUOUS.contentWidth,
      height: 15 * CONTINUOUS.baseLineHeight,
      lineTops: mockPage.lines.map((_, i) => i * CONTINUOUS.baseLineHeight),
    }),
  },
];

describe.each(LAYOUTS)('the hit test of $name', ({render, frame}) => {
  let renderer: TestRenderer.ReactTestRenderer | undefined;

  beforeEach(() => {
    threeLines();
    mockParagraphReads.length = 0;
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
  });

  it("maps a touch on each line to that line, at the touch's place in its paragraph", () => {
    renderer = mount(render());
    const {originX, originY, lineTops} = frame();
    for (let lineIndex = 0; lineIndex < LINE_COUNT; lineIndex++) {
      const hit = hitAt({
        x: originX + 20,
        y: originY + lineTops[lineIndex] + 3,
      });
      expect(hit).toEqual({lineIndex, charIndex: 7});
      expect(mockParagraphReads[mockParagraphReads.length - 1]).toEqual({
        lineIndex,
        x: 20 - MOCK_X_POS,
        y: 3,
      });
    }
  });

  it('reads a touch on a stock line where it falls in the paragraph before the narrowing, and gives the index in the line text', () => {
    // Line 0: a stock line drawn at its own width. Line 1: one that opens
    // with a rub el hizb mark, narrowed to 0.8. Line 2: the older layout.
    mockStock.lines.set(0, {xScale: 1, insertedSpaces: []});
    mockStock.lines.set(1, {xScale: 0.8, insertedSpaces: [1]});
    renderer = mount(render());
    const {originX, originY, lineTops} = frame();
    const touch = (lineIndex: number) =>
      hitAt({x: originX + 20, y: originY + lineTops[lineIndex] + 3});
    const lastRead = () => mockParagraphReads[mockParagraphReads.length - 1];

    // The paragraph is drawn from MOCK_X_POS, so the touch is 520 px into it.
    // Its index 7 is 6 of the line text: the override comes first.
    expect(touch(0)).toEqual({lineIndex: 0, charIndex: 6});
    expect(lastRead()).toEqual({lineIndex: 0, x: 20 - MOCK_X_POS, y: 3});

    // Drawn at 0.8, those 520 px are 650 px of the paragraph. The override
    // and the space set after the mark come before its index 7: 5.
    expect(touch(1)).toEqual({lineIndex: 1, charIndex: 5});
    expect(lastRead().lineIndex).toBe(1);
    expect(lastRead().x).toBeCloseTo(650, 9);
    expect(lastRead().y).toBe(3);

    expect(touch(2)).toEqual({lineIndex: 2, charIndex: 7});
    expect(lastRead()).toEqual({lineIndex: 2, x: 20 - MOCK_X_POS, y: 3});
  });

  // @ai-start
  it('keeps the lines in place below the room it leaves above them', () => {
    mockCanvas.style = null;
    mockCanvas.drop = 0;
    renderer = mount(render());
    const {originY} = frame();
    const style = mockCanvas.style as {marginTop?: number} | null;
    if (style?.marginTop === undefined) return; // The continuous canvas.
    expect(style.marginTop + mockCanvas.drop).toBe(originY);
  });
  // @ai-end

  it('finds no text outside the text canvas', () => {
    renderer = mount(render());
    const {originX, originY, width, height, lineTops} = frame();
    const y = originY + lineTops[0] + 3;
    expect(hitAt({x: originX - 1, y})).toBeNull();
    expect(hitAt({x: originX + width + 1, y})).toBeNull();
    expect(hitAt({x: originX + 20, y: originY - 1})).toBeNull();
    expect(hitAt({x: originX + 20, y: originY + height + 1})).toBeNull();
    expect(mockParagraphReads).toHaveLength(0);
  });

  it('finds no text on a surah name line', () => {
    mockPage.lines[1] = {line_type: 'surah_name', surah_number: 3};
    renderer = mount(render());
    const {originX, originY, lineTops} = frame();
    expect(hitAt({x: originX + 20, y: originY + lineTops[1] + 3})).toBeNull();
    expect(hitAt({x: originX + 20, y: originY + lineTops[2] + 3})).toEqual({
      lineIndex: 2,
      charIndex: 7,
    });
  });
});

// IndoPak's last page holds ten lines, and is centred as pages 1 and 2 are
// (calculateLineYPositions' centreShortPage): only on IndoPak's own pages,
// and only where short pages are centred. The hit test reads the same line
// positions as the drawing.
describe("the lines of IndoPak's last page in SkiaPage", () => {
  const TEN = 10;
  const atTop = Array.from({length: TEN}, (_, i) => i * PAGED.baseLineHeight);
  const centred = atTop.map(
    y => y + (PAGED.contentHeight - TEN * PAGED.baseLineHeight) / 2,
  );
  let renderer: TestRenderer.ReactTestRenderer | undefined;

  /** Mounts the page; gives where each of its lines is drawn (yPos). */
  function drawn(pageNumber: number, centerShortPages = true): unknown[] {
    act(() => renderer?.unmount());
    renderer = mount(
      <SkiaPage
        pageNumber={pageNumber}
        textColor="#111111"
        dividerColor="#666666"
        centerShortPages={centerShortPages}
        {...PAGED}
      />,
    );
    return Array.from({length: TEN}, (_, i) => mockLineTops.get(i));
  }

  /** The line a touch 3 pt below `lineTop` finds. */
  function touchAt(lineTop: number) {
    return hitAt({
      x: PAGED.paddingHorizontal + 20,
      y: PAGED.paddingTop + lineTop + 3,
    });
  }

  beforeEach(() => {
    mockPage.lines = Array.from({length: TEN}, () => ({
      line_type: 'ayah' as const,
      surah_number: 114,
    }));
    mockPage.texts = Array.from({length: TEN}, (_, i) => `line ${i + 1}`);
    mockPage.layout = Array.from({length: TEN}, () => ({}));
    mockPage.identity = 'hafs@1';
    mockParagraphReads.length = 0;
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
  });

  it("centres IndoPak's page 610, and a touch finds each line where it is drawn", () => {
    mockPage.edition = 'indopak';
    expect(centred[0]).toBeGreaterThan(0);
    expect(drawn(610)).toEqual(centred);
    for (let lineIndex = 0; lineIndex < TEN; lineIndex++) {
      expect(touchAt(centred[lineIndex])).toEqual({lineIndex, charIndex: 7});
    }
    // Above the centred block there is no text.
    expect(touchAt(0)).toBeNull();
  });

  it('leaves Madani page 604 and IndoPak page 609 at the top', () => {
    mockPage.edition = 'madani';
    expect(drawn(604)).toEqual(atTop);
    expect(touchAt(0)).toEqual({lineIndex: 0, charIndex: 7});

    mockPage.edition = 'indopak';
    expect(drawn(609)).toEqual(atTop);
    expect(touchAt(0)).toEqual({lineIndex: 0, charIndex: 7});
  });

  it("leaves IndoPak's page 610 at the top where short pages are not centred", () => {
    mockPage.edition = 'indopak';
    expect(drawn(610, false)).toEqual(atTop);
    expect(touchAt(0)).toEqual({lineIndex: 0, charIndex: 7});
  });
});

describe.each(PAGES)('the tap on $name', ({render, pointOnLine}) => {
  let renderer: TestRenderer.ReactTestRenderer | undefined;
  const MARK = {surah: 2, ayah: 5, word: 1, kind: 'wrong'};

  function tap(point: {x: number; y: number}): void {
    const tapGesture = mockGestures.detector?.gestures?.[1];
    if (tapGesture?.kind !== 'Tap') throw new Error('no tap gesture');
    act(() => tapGesture.handlers.onEnd(point));
  }

  beforeEach(() => {
    threeLines();
    onTap.mockClear();
    mockSheets.length = 0;
    mockParagraphReads.length = 0;
    mockRecitation.marks = [];
    mockRecitation.markedAt = null;
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
  });

  it("is the page's own while nothing is marked, with no hit test", () => {
    renderer = mount(render());
    tap(pointOnLine(1));
    expect(onTap).toHaveBeenCalledTimes(1);
    expect(mockSheets).toHaveLength(0);
    expect(mockParagraphReads).toHaveLength(0);
  });

  it('opens the mark under the touch', () => {
    mockRecitation.marks = [MARK];
    mockRecitation.markedAt = {lineIndex: 1, charIndex: 7};
    renderer = mount(render());
    tap(pointOnLine(1));
    expect(mockSheets).toEqual([
      {name: 'recitation-mistake', payload: {mark: MARK}},
    ]);
    expect(onTap).not.toHaveBeenCalled();
  });

  it("is the page's own on a word that is not marked", () => {
    mockRecitation.marks = [MARK];
    mockRecitation.markedAt = {lineIndex: 1, charIndex: 7};
    renderer = mount(render());
    tap(pointOnLine(0));
    expect(onTap).toHaveBeenCalledTimes(1);
    expect(mockSheets).toHaveLength(0);
  });

  it('opens the mark under a touch on a stock line by its index in the line text', () => {
    // A stock line that opens with a rub el hizb mark: index 7 of its
    // paragraph is 5 of the line text, which the marks are kept in.
    mockStock.lines.set(1, {xScale: 0.8, insertedSpaces: [1]});
    mockRecitation.marks = [MARK];
    mockRecitation.markedAt = {lineIndex: 1, charIndex: 5};
    renderer = mount(render());
    tap(pointOnLine(1));
    expect(mockSheets).toEqual([
      {name: 'recitation-mistake', payload: {mark: MARK}},
    ]);
    expect(onTap).not.toHaveBeenCalled();
  });

  it('opens no mark that sits at the paragraph index of that touch', () => {
    mockStock.lines.set(1, {xScale: 0.8, insertedSpaces: [1]});
    mockRecitation.marks = [MARK];
    mockRecitation.markedAt = {lineIndex: 1, charIndex: 7};
    renderer = mount(render());
    tap(pointOnLine(1));
    expect(onTap).toHaveBeenCalledTimes(1);
    expect(mockSheets).toHaveLength(0);
  });
});

describe.each(PAGES)('the gestures of $name', ({render}) => {
  let renderer: TestRenderer.ReactTestRenderer | undefined;

  beforeEach(() => {
    threeLines();
    mockDrag.calls = [];
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
  });

  it('on iOS: a pan after a 400 ms press drag-selects, and a tap', () => {
    const replaced = jest.replaceProperty(Platform, 'OS', 'ios');
    try {
      renderer = mount(render());
    } finally {
      replaced.restore();
    }
    const detector = mockGestures.detector;
    expect(detector?.kind).toBe('Exclusive');
    const [press, tapGesture] = detector?.gestures ?? [];
    expect(press.kind).toBe('Pan');
    expect(press.config).toEqual([
      ['activateAfterLongPress', 400],
      ['minDistance', 0],
    ]);
    expect(tapGesture.kind).toBe('Tap');
    press.handlers.onStart({x: 1, y: 2});
    press.handlers.onUpdate({x: 3, y: 4});
    press.handlers.onEnd();
    expect(mockDrag.calls).toEqual([
      ['start', 1, 2],
      ['update', 3, 4],
      ['end'],
    ]);
  });

  it('on Android: a still 400 ms long-press selects, and a tap', () => {
    const replaced = jest.replaceProperty(Platform, 'OS', 'android');
    try {
      renderer = mount(render());
    } finally {
      replaced.restore();
    }
    const [press, tapGesture] = mockGestures.detector?.gestures ?? [];
    expect(press.kind).toBe('LongPress');
    expect(press.config).toEqual([
      ['minDuration', 400],
      ['maxDistance', 20],
    ]);
    expect(press.handlers.onUpdate).toBeUndefined();
    expect(tapGesture.kind).toBe('Tap');
    press.handlers.onStart({x: 1, y: 2});
    press.handlers.onEnd();
    expect(mockDrag.calls).toEqual([['start', 1, 2], ['end']]);
  });
});

describe.each(PAGES)('the highlight colours of $name', ({render}) => {
  let renderer: TestRenderer.ReactTestRenderer | undefined;

  beforeEach(() => {
    threeLines();
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
    mockTheme.isDarkMode = false;
  });

  it('paints playback and selection in the text colour, in light mode', () => {
    mockTheme.isDarkMode = false;
    renderer = mount(render());
    expect(mockHighlightLayers.last).toEqual({
      playbackColor: 'rgba(17, 17, 17, 0.12)',
      selectionColor: 'rgba(17, 17, 17, 0.18)',
    });
  });

  it('paints them lighter in dark mode', () => {
    mockTheme.isDarkMode = true;
    renderer = mount(render());
    expect(mockHighlightLayers.last).toEqual({
      playbackColor: 'rgba(17, 17, 17, 0.1)',
      selectionColor: 'rgba(17, 17, 17, 0.15)',
    });
  });
});

// ── The geometry of a page whose family is set the stock way ────────────

describe('the text geometry of a page', () => {
  const V2 = 'DigitalKhattV2';
  // The paged view on a phone, its lines 36 px apart.
  const TIGHT = {...PAGED, baseLineHeight: 36};
  const renderPaged = () => (
    <SkiaPage
      pageNumber={PAGE}
      textColor="#111111"
      dividerColor="#666666"
      {...TIGHT}
    />
  );
  let renderer: TestRenderer.ReactTestRenderer | undefined;
  let restore: (() => void)[] = [];

  beforeEach(() => {
    threeLines();
    // The reference page and font size as QuranTextService has them (the
    // mock above names smaller ones, which no hit test reads).
    const text = jest.requireMock<{
      PAGE_WIDTH: number;
      MARGIN: number;
      FONTSIZE: number;
    }>('@/services/mushaf/QuranTextService');
    restore = [
      jest.replaceProperty(text, 'PAGE_WIDTH', 17000),
      jest.replaceProperty(text, 'MARGIN', 400),
      jest.replaceProperty(text, 'FONTSIZE', 1000),
    ].map(replaced => () => replaced.restore());
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
    for (const undo of restore) undo();
  });

  it('SkiaPage sizes a stock family for its width and its line pitch, and justifies for that size', () => {
    setStockDrawingSupported(true);
    renderer = mount(renderPaged());

    const geometry = dkPageGeometry(TIGHT.contentWidth, true, 36);
    // Lines 36 px apart hold the letters under the full stock size.
    expect(geometry.fontSize).toBeCloseTo(36 / 1.683, 9);
    expect(geometry.fontSize).toBeLessThan(
      dkPageGeometry(TIGHT.contentWidth, true).fontSize,
    );

    expect(mockLineProps.size).toBe(LINE_COUNT);
    for (const props of mockLineProps.values()) {
      expect(props).toEqual({
        pageWidth: TIGHT.contentWidth,
        fontSize: geometry.fontSize,
        margin: geometry.margin,
        fontFamily: V2,
      });
    }
    // One layout of a page serves every screen: 16,400 units a line.
    expect(mockLayoutAsks.length).toBeGreaterThan(0);
    for (const ask of mockLayoutAsks) {
      expect(ask).toEqual({
        ratio: 1000 / STOCK_LINE_UNITS,
        page: PAGE,
        fontFamily: V2,
      });
    }
  });

  it('SkiaPage keeps the older geometry while the stock layout is off', () => {
    renderer = mount(renderPaged());

    const older = dkPageGeometry(TIGHT.contentWidth, false);
    expect(older.fontSize).toBeCloseTo(1000 * (384 / 17000) * 0.9, 12);
    expect(mockLineProps.size).toBe(LINE_COUNT);
    for (const props of mockLineProps.values()) {
      expect(props).toEqual({
        pageWidth: TIGHT.contentWidth,
        fontSize: older.fontSize,
        margin: older.margin,
        fontFamily: V2,
      });
    }
    for (const ask of mockLayoutAsks) {
      expect(ask.ratio).toBe(older.fontSizeLineWidthRatio);
    }
  });

  // Its marks reach further below a line than the Madani text's
  // (INDOPAK_MIN_LINE_PITCH).
  it('SkiaPage sizes the IndoPak face for 1.8 em between lines', () => {
    const INDOPAK = 'DigitalKhattIndoPak';
    setStockDrawingSupported(true);
    mockPage.text = 'indopak';
    renderer = mount(
      <SkiaPage
        pageNumber={PAGE}
        textColor="#111111"
        dividerColor="#666666"
        {...PAGED}
        baseLineHeight={38}
      />,
    );

    // Lines 38 px apart leave the Madani text its full size (1.70 em), and
    // the IndoPak text less.
    const madani = dkPageGeometry(PAGED.contentWidth, true, 38);
    expect(madani).toEqual(dkPageGeometry(PAGED.contentWidth, true));
    const geometry = dkPageGeometry(
      PAGED.contentWidth,
      true,
      38,
      INDOPAK_MIN_LINE_PITCH,
    );
    expect(geometry.fontSize).toBeCloseTo(38 / 1.8, 9);
    expect(geometry.fontSize).toBeLessThan(madani.fontSize);

    expect(mockLineProps.size).toBe(LINE_COUNT);
    for (const props of mockLineProps.values()) {
      expect(props).toEqual({
        pageWidth: PAGED.contentWidth,
        fontSize: geometry.fontSize,
        margin: geometry.margin,
        fontFamily: INDOPAK,
      });
    }
    // The same 16,400 units a line: the letter size changes, not the layout.
    expect(mockLayoutAsks.length).toBeGreaterThan(0);
    for (const ask of mockLayoutAsks) {
      expect(ask).toEqual({
        ratio: 1000 / STOCK_LINE_UNITS,
        page: PAGE,
        fontFamily: INDOPAK,
      });
    }
  });

  it.each(PAGES)(
    '$name asks for the width of each line in the family it draws',
    ({render}) => {
      renderer = mount(render());
      expect(mockLineInfoFamilies.length).toBeGreaterThanOrEqual(LINE_COUNT);
      expect(new Set(mockLineInfoFamilies)).toEqual(new Set([V2]));
    },
  );
});

// ── The surah titles of the vertical view ───────────────────────────────

describe('the surah titles of MushafPageContent', () => {
  /** A page that opens with a title, and has another on its fourth line. */
  function titledPage(): void {
    mockPage.lines = [
      {line_type: 'surah_name', surah_number: 3},
      {line_type: 'basmallah', surah_number: 3},
      {line_type: 'ayah', surah_number: 3},
      {line_type: 'surah_name', surah_number: 4},
    ];
    mockPage.texts = ['', 'basmala', 'first verse', ''];
    mockPage.layout = mockPage.lines.map(() => ({}));
    mockPage.identity = 'hafs@1';
  }
  /** A page whose one title is on its second line, under the last verse of
   *  the surah before it (as on pages 586, 590 and 595). */
  function titleOnSecondLine(): void {
    mockPage.lines = [
      {line_type: 'ayah', surah_number: 80},
      {line_type: 'surah_name', surah_number: 81},
      {line_type: 'basmallah', surah_number: 81},
      {line_type: 'ayah', surah_number: 81},
    ];
    mockPage.texts = ['last verse', '', 'basmala', 'first verse'];
    mockPage.layout = mockPage.lines.map(() => ({}));
    mockPage.identity = 'hafs@1';
  }
  /** The families set the stock way once the start-up check passes them
   *  (dkStockLayout.ts): Madani 1421 and Madani 1441 draw in the first,
   *  IndoPak's text in the second. */
  const STOCK = [
    {name: 'Madani 1421 and Madani 1441', fontFamily: 'DigitalKhattV2'},
    {name: 'IndoPak', fontFamily: 'DigitalKhattIndoPak'},
  ];
  /** The families, and the stock switch, of pages not set the stock way. */
  const OLDER: {
    name: string;
    fontFamily: string;
    stockOn: boolean | readonly string[];
  }[] = [
    {name: 'Madani 1405', fontFamily: 'DigitalKhattV1', stockOn: true},
    {
      name: 'Madani 1421 with the stock layout off',
      fontFamily: 'DigitalKhattV2',
      stockOn: false,
    },
    {
      name: 'IndoPak with the stock layout off',
      fontFamily: 'DigitalKhattIndoPak',
      stockOn: false,
    },
    {
      name: 'IndoPak whose start-up check failed, beside Madani 1421 whose passed',
      fontFamily: 'DigitalKhattIndoPak',
      stockOn: ['DigitalKhattV2'],
    },
  ];
  const renderPage = (pageNumber: number, fontFamily: string) => (
    <MushafPageContent
      pageNumber={pageNumber}
      fontMgr={{} as never}
      textColor="#111111"
      dividerColor="#666666"
      showTajweed={false}
      indexedTajweedData={null}
      fontFamily={fontFamily}
      arabicTextWeight="normal"
      showAllahNameHighlight={false}
      allahNameHighlightColor="#000000"
      rewayah="hafs"
      showRewayahDiffs={false}
      textIdentity={mockPage.identity}
      dividerFont={{} as never}
      nameFontSize={10}
      onTap={onTap}
      render={CONTINUOUS}
      pageHeight={15 * CONTINUOUS.baseLineHeight}
    />
  );
  /** What the title that opens the page and the one on its fourth line were
   *  told of a line above them. */
  const titles = () => ({
    opening: mockHeaders.get(0),
    fourthLine: mockHeaders.get(3 * CONTINUOUS.baseLineHeight),
  });
  let renderer: TestRenderer.ReactTestRenderer | undefined;

  beforeEach(() => {
    titledPage();
    mockHeaders.clear();
  });

  afterEach(() => {
    act(() => renderer?.unmount());
    renderer = undefined;
  });

  describe.each(STOCK)('$name, set the stock way', ({fontFamily}) => {
    // Page 2 is the first page with a page above it.
    it.each([2, PAGE])(
      'tells a title that opens page %i of the last line of the page above',
      pageNumber => {
        setStockDrawingSupported(true);
        renderer = mount(renderPage(pageNumber, fontFamily));
        expect(mockHeaders.size).toBe(2);
        expect(titles()).toEqual({opening: true, fourthLine: true});
      },
    );

    it('tells a title that opens page 1 of none: no page is above it', () => {
      setStockDrawingSupported(true);
      renderer = mount(renderPage(1, fontFamily));
      expect(titles()).toEqual({opening: false, fourthLine: true});
    });
  });

  it.each(OLDER)(
    '$name: tells a title that opens a page of no line above it, and one lower down of the line above it, as before',
    ({fontFamily, stockOn}) => {
      setStockDrawingSupported(stockOn);
      renderer = mount(renderPage(PAGE, fontFamily));
      expect(titles()).toEqual({opening: false, fourthLine: true});
    },
  );

  it.each([...STOCK.map(family => ({...family, stockOn: true})), ...OLDER])(
    '$name: tells a title on the second line of a page of the line above it',
    ({fontFamily, stockOn}) => {
      titleOnSecondLine();
      setStockDrawingSupported(stockOn);
      renderer = mount(renderPage(PAGE, fontFamily));
      expect(mockHeaders.size).toBe(1);
      expect(mockHeaders.get(CONTINUOUS.baseLineHeight)).toBe(true);
    },
  );

  it.each(STOCK)(
    'tells a title that opens a page anew when the page, on screen, switches family ($name)',
    ({fontFamily}) => {
      // The vertical list is keyed by its width only (main.tsx): a switch of
      // family draws the pages it has again, with the new family.
      setStockDrawingSupported(true);
      renderer = mount(renderPage(PAGE, 'DigitalKhattV1'));
      expect(titles().opening).toBe(false);
      act(() => renderer?.update(renderPage(PAGE, fontFamily)));
      expect(titles().opening).toBe(true);
      act(() => renderer?.update(renderPage(PAGE, 'DigitalKhattV1')));
      expect(titles().opening).toBe(false);
    },
  );

  it('tells a title that opens a page anew as the IndoPak text replaces the Uthmani words it waited on', () => {
    // Under IndoPak the page draws the Uthmani words in DigitalKhattV2 until
    // the IndoPak text has loaded, then that text in its own face: both are
    // set the stock way when both pass the start-up check, and the title
    // keeps its inset; where only DigitalKhattV2 passed, the IndoPak face
    // keeps the older layout and the title its place at the top of its line.
    setStockDrawingSupported(true);
    renderer = mount(renderPage(PAGE, 'DigitalKhattV2'));
    expect(titles().opening).toBe(true);
    act(() => renderer?.update(renderPage(PAGE, 'DigitalKhattIndoPak')));
    expect(titles().opening).toBe(true);

    act(() => renderer?.unmount());
    mockHeaders.clear();
    setStockDrawingSupported(['DigitalKhattV2']);
    renderer = mount(renderPage(PAGE, 'DigitalKhattV2'));
    expect(titles().opening).toBe(true);
    act(() => renderer?.update(renderPage(PAGE, 'DigitalKhattIndoPak')));
    expect(titles().opening).toBe(false);
  });
});
