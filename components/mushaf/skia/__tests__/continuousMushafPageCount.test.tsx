// @ai-generated
/**
 * The vertical Mushaf view lists the pages of the edition served: IndoPak's
 * own 610, or the 604 Madani pages. It scrolls only to a page of that list
 * (scrollToIndex throws for an index past the data) and opens on the page
 * asked for, at most the last one. The reader re-keys the view when the
 * edition changes (readerListKey), so a view mounts with one count.
 *
 * Set up as continuousMushafFontWait.test.tsx, with a data service that
 * serves either page edition.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';

interface MockListProps {
  data: number[];
  initialScrollIndex: number;
}

// Shared with the mock factories below (read lazily, after module init).
const mockFonts = {
  current: null as object | null,
  listeners: new Set<() => void>(),
};
/** The list: its props at each mount, and each scroll asked of it. */
const mockList = {mounts: [] as MockListProps[], scrolls: [] as number[]};
const mockServing = {edition: 'indopak' as PageEdition};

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
  const FlatList = ReactActual.forwardRef((props: MockListProps, ref) => {
    // Mount only: the props of this first render are the ones to check.
    ReactActual.useEffect(() => {
      mockList.mounts.push(props);
    }, []);
    ReactActual.useImperativeHandle(ref, () => ({
      scrollToIndex: ({index}: {index: number}) => {
        mockList.scrolls.push(index);
      },
    }));
    return null;
  });
  return {__esModule: true, default: FlatList};
});

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'hafs',
    initialized: true,
    get servedPageEdition() {
      return mockServing.edition;
    },
    getCacheVersion: () => 0,
    subscribeCacheChanges: () => () => undefined,
    getLayoutIdentityKey: () => 'hafs@test',
    // The start pages of the edition served (pageEditions.test.ts).
    getSurahStartPages: () =>
      mockServing.edition === 'indopak' ? {113: 610, 114: 610} : {114: 604},
    getPageToSurah: () => ({}),
    getPageLines: () => [],
  },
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
  getPageText: () => 'indopak',
  getPageTextIdentity: () => 'hafs@test',
}));
jest.mock('../verseHighlightLayers', () => ({}));
jest.mock('../playbackBand', () => ({usePlaybackBand: () => null}));
jest.mock('../verseUnitDragSelect', () => ({}));

import ContinuousMushafView, {
  type ContinuousMushafViewHandle,
} from '../ContinuousMushafView';
import {getMushafLayout} from '../../constants';

const METRICS = getMushafLayout({width: 390, height: 844, isTablet: false});

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;
const view = React.createRef<ContinuousMushafViewHandle>();

/** Mounts the view on `initialPage`; the fonts are there, so the list
 *  mounts at once. */
function renderView(initialPage: number): void {
  act(() => {
    renderer = TestRenderer.create(
      <ContinuousMushafView
        ref={view}
        textColor="#111111"
        dividerColor="#666666"
        initialPage={initialPage}
        metrics={METRICS}
      />,
    );
  });
  act(() => {
    mockFonts.current = {};
    for (const listener of [...mockFonts.listeners]) listener();
  });
  expect(mockList.mounts).toHaveLength(1);
}

beforeEach(() => {
  mockFonts.current = null;
  mockServing.edition = 'indopak';
  mockList.mounts = [];
  mockList.scrolls = [];
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

describe("IndoPak's own pages served", () => {
  it('lists 610 pages and opens on page 610', () => {
    renderView(610);
    const [list] = mockList.mounts;
    expect(list.data).toHaveLength(610);
    expect(list.data.at(-1)).toBe(610);
    expect(list.initialScrollIndex).toBe(609);
  });

  it('scrolls to page 610, and nowhere for 611', () => {
    renderView(1);
    act(() => view.current?.scrollToPage(610));
    expect(mockList.scrolls).toEqual([609]);
    act(() => view.current?.scrollToPage(611));
    act(() => view.current?.scrollToPage(0));
    expect(mockList.scrolls).toEqual([609]);
  });

  it('scrolls to a surah on its IndoPak start page', () => {
    renderView(1);
    act(() => view.current?.scrollToSurah(114));
    expect(mockList.scrolls).toEqual([609]);
  });
});

describe('the Madani pages served', () => {
  beforeEach(() => {
    mockServing.edition = 'madani';
  });

  it('lists 604 pages; a page past them opens the last one', () => {
    renderView(610);
    const [list] = mockList.mounts;
    expect(list.data).toHaveLength(604);
    expect(list.initialScrollIndex).toBe(603);
  });

  it('scrolls to page 604, and nowhere for 605', () => {
    renderView(1);
    act(() => view.current?.scrollToPage(605));
    expect(mockList.scrolls).toEqual([]);
    act(() => view.current?.scrollToPage(604));
    expect(mockList.scrolls).toEqual([603]);
  });
});
