// @ai-generated
/**
 * The fonts finish after the data, so the reader can open before them. The
 * continuous view mounts no list until they are there: its first layout then
 * has the text of the page it opens on, and no page is drawn blank first. The
 * view reports its first content once, when the list has laid out the page
 * asked for (RFC-023 step 5).
 *
 * Whether a family is set the stock way (dkStockLayout.ts) is settled when
 * the fonts load, so the pages of that list are drawn with the text geometry
 * of the layout in force then, and of the family the pages draw.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

interface MockListProps {
  data: number[];
  initialScrollIndex: number;
  onContentSizeChange?: (width: number, height: number) => void;
  viewabilityConfig?: object;
  renderItem: (info: {item: number}) => React.ReactElement<{
    fontFamily: string;
    render: RenderConstants;
  }> | null;
}

// Shared with the mock factories below (read lazily, after module init).
const mockFonts = {
  current: null as object | null,
  listeners: new Set<() => void>(),
};
const mockList = {mounts: [] as MockListProps[]};
/** The text the pages are served (getPageText): their face follows it. */
const mockPageText = {current: 'uthmani' as 'uthmani' | 'indopak'};

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

jest.mock('@shopify/react-native-skia', () => ({
  Canvas: () => null,
  Skia: {},
}));

jest.mock('@/hooks/useMushafFontMgr', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  return {
    useMushafFontMgr: () =>
      ReactActual.useSyncExternalStore(
        (listener: () => void) => {
          mockFonts.listeners.add(listener);
          return () => {
            mockFonts.listeners.delete(listener);
          };
        },
        () => mockFonts.current,
      ),
  };
});

jest.mock('react-native/Libraries/Lists/FlatList', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const FlatList = ReactActual.forwardRef((props: MockListProps, _ref) => {
    ReactActual.useEffect(() => {
      mockList.mounts.push(props);
      // Mount only: the props of this first render are the ones to check.
      // eslint-disable-next-line react-hooks/exhaustive-deps
    }, []);
    return null;
  });
  return {__esModule: true, default: FlatList};
});

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'hafs',
    initialized: true,
    getCacheVersion: () => 0,
    subscribeCacheChanges: () => () => undefined,
    getLayoutIdentityKey: () => 'hafs@test',
    getSurahStartPages: () => ({}),
    getPageToSurah: () => ({}),
    getPageLines: () => [],
  },
  // Hafs has no family of its own: the pages' comes from the renderer and
  // the text served.
  getRewayahFontFamily: () => null,
}));

jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {quranCommonTypeface: null},
}));
jest.mock('@/services/mushaf/JustificationService', () => ({JustService: {}}));
jest.mock('@/services/mushaf/MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {},
}));
jest.mock('@/services/mushaf/QuranTextService', () => ({
  quranTextService: {},
  PAGE_WIDTH: 1000,
  MARGIN: 10,
  FONTSIZE: 100,
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {},
}));
jest.mock('@/services/mushaf/RewayahVerseUnits', () => ({
  parseAnchorKey: () => null,
}));
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: {},
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false}, isDarkMode: false}),
}));
jest.mock('@/store/mushafPlayerStore', () => ({
  usePlaybackBasmalaSurah: () => null,
}));
jest.mock('@/store/verseAnnotationsStore', () => ({
  useVerseAnnotationsStore: () => undefined,
}));
jest.mock('@/store/mushafVerseSelectionStore', () => ({
  useMushafVerseSelectionStore: () => undefined,
}));
jest.mock('@/store/tajweedStore', () => ({
  useTajweedStore: () => null,
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (selector: (s: object) => unknown) =>
    selector({rewayah: 'hafs', mushafRenderer: 'dk_v2'}),
}));
jest.mock('react-native-gesture-handler', () => ({
  Gesture: {},
  GestureDetector: () => null,
}));
jest.mock('react-native-worklets', () => ({runOnJS: (fn: unknown) => fn}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('react-native-actions-sheet', () => ({SheetManager: {}}));
jest.mock('../SkiaLine', () => ({__esModule: true, default: () => null}));
jest.mock('../SkiaSurahHeader', () => ({
  __esModule: true,
  default: () => null,
}));
jest.mock('../pageOverlays', () => ({
  getPageText: () => mockPageText.current,
  getPageTextIdentity: () => 'hafs@test',
}));
jest.mock('../verseHighlightLayers', () => ({}));
jest.mock('../playbackBand', () => ({usePlaybackBand: () => null}));
jest.mock('../verseUnitDragSelect', () => ({}));

import ContinuousMushafView from '../ContinuousMushafView';
import {VERTICAL_READER_VIEWABILITY, getMushafLayout} from '../../constants';
import {
  buildRenderConstants,
  type RenderConstants,
} from '../continuousRenderConstants';
import {
  INDOPAK_MIN_LINE_PITCH,
  STOCK_LINE_UNITS,
  setStockDrawingSupported,
} from '@/services/mushaf/dkStockLayout';

const METRICS = getMushafLayout({width: 390, height: 844, isTablet: false});

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

function fontsArrive(): void {
  act(() => {
    mockFonts.current = {};
    for (const listener of [...mockFonts.listeners]) listener();
  });
}

describe('ContinuousMushafView while the fonts load', () => {
  let renderer: TestRenderer.ReactTestRenderer;
  const onFirstContent = jest.fn();

  beforeEach(() => {
    mockFonts.current = null;
    mockPageText.current = 'uthmani';
    mockList.mounts = [];
    onFirstContent.mockClear();
    act(() => {
      renderer = TestRenderer.create(
        <ContinuousMushafView
          textColor="#111111"
          dividerColor="#666666"
          initialPage={68}
          metrics={METRICS}
          onFirstContent={onFirstContent}
        />,
      );
    });
  });

  afterEach(() => {
    act(() => renderer.unmount());
    // The switch of the stock layout is shared by every test of this file.
    setStockDrawingSupported(false);
  });

  it('mounts no list until the fonts are there', () => {
    expect(mockList.mounts).toHaveLength(0);
  });

  it('then mounts one list at the saved page', () => {
    fontsArrive();
    expect(mockList.mounts).toHaveLength(1);
    expect(mockList.mounts[0].initialScrollIndex).toBe(67);
    // The rule that keeps the page reported in phone landscape
    // (verticalReaderViewability.test.ts).
    expect(mockList.mounts[0].viewabilityConfig).toBe(
      VERTICAL_READER_VIEWABILITY,
    );
  });

  // FlatList's first onContentSizeChange: the cells of the page asked for
  // have their layout, and the list has scrolled to it.
  it('reports its first content once, when the list has laid out its page', () => {
    fontsArrive();
    expect(onFirstContent).not.toHaveBeenCalled();
    const {onContentSizeChange} = mockList.mounts[0];
    expect(onContentSizeChange).toBeDefined();
    act(() => onContentSizeChange?.(390, 50000));
    act(() => onContentSizeChange?.(390, 50000));
    expect(onFirstContent).toHaveBeenCalledTimes(1);
  });

  // The page the list draws for an item: what the view hands its page.
  const pageOf = (item: number) => {
    const page = mockList.mounts[0].renderItem({item});
    if (!page) throw new Error('the list drew no page');
    return page.props;
  };

  it('draws its pages with the older text geometry while the stock layout is off', () => {
    fontsArrive();

    const {fontFamily, render} = pageOf(68);
    expect(fontFamily).toBe('DigitalKhattV2');
    expect(render).toEqual(buildRenderConstants(METRICS));
    expect(render.fontSizeLineWidthRatio).toBe(
      render.skiaFontSize / render.lineWidth,
    );
  });

  // The preload service settles the stock layout of a family just before it
  // shows the fonts, which is after this view mounted.
  it('draws them with the stock text geometry when the fonts arrive with the stock layout on', () => {
    setStockDrawingSupported(true);
    fontsArrive();

    const {fontFamily, render} = pageOf(68);
    expect(fontFamily).toBe('DigitalKhattV2');
    expect(render).toEqual(buildRenderConstants(METRICS, true));
    // A line of 16,400 units (the em is 100 units in this file).
    expect(render.fontSizeLineWidthRatio).toBe(100 / STOCK_LINE_UNITS);
    expect(render).not.toEqual(buildRenderConstants(METRICS));
  });

  // Its marks reach further below a line than the Madani text's
  // (INDOPAK_MIN_LINE_PITCH).
  it('sizes the IndoPak face for 1.8 em between lines', () => {
    // The reference page and em, as QuranTextService has them: at this
    // file's, no line pitch ever limits the letters.
    const text = jest.requireMock<{
      PAGE_WIDTH: number;
      MARGIN: number;
      FONTSIZE: number;
    }>('@/services/mushaf/QuranTextService');
    const replaced = [
      jest.replaceProperty(text, 'PAGE_WIDTH', 17000),
      jest.replaceProperty(text, 'MARGIN', 400),
      jest.replaceProperty(text, 'FONTSIZE', 1000),
    ];
    try {
      mockPageText.current = 'indopak';
      setStockDrawingSupported(true);
      fontsArrive();

      const {fontFamily, render} = pageOf(68);
      expect(fontFamily).toBe('DigitalKhattIndoPak');
      expect(render).toEqual(
        buildRenderConstants(METRICS, true, INDOPAK_MIN_LINE_PITCH),
      );
      expect(render.skiaFontSize).toBeCloseTo(
        render.baseLineHeight / INDOPAK_MIN_LINE_PITCH,
        9,
      );
      // Lines this far apart (1.72 em) leave the Madani text its full size.
      expect(render.skiaFontSize).toBeLessThan(
        buildRenderConstants(METRICS, true).skiaFontSize,
      );
    } finally {
      for (const each of replaced) each.restore();
    }
  });
});
