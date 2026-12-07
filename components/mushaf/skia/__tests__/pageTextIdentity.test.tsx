// @ai-generated
/**
 * The mushaf page renderers (SkiaPage, ContinuousMushafView) follow the
 * identity of the text they draw (the active DigitalKhatt data), not every
 * DigitalKhatt cache event:
 * - across a rewayah switch, no line is ever built from the new text with a
 *   layout (justification) computed for other text, not even for one frame;
 * - a side-cache load, or a failed one, for another rewayah (the player, a
 *   share, the word-by-word sheet) neither re-renders a mounted page nor
 *   rebuilds its lines.
 *
 * The same holds for a font change: a line is never built with the layout of
 * another font. Nor, when the font sets the pages on other lines (Madani
 * 1441 on the 1441H print's, in the same face as Madani 1421), with the
 * layout of the other lines.
 *
 * The face a page draws follows the text it is served (pageText), not the
 * renderer: under renderer dk_indopak the IndoPak face draws the IndoPak text
 * and nothing else, so the Uthmani words served until the IndoPak text has
 * loaded, or after it fails, are drawn in Madani 1421's face.
 *
 * While IndoPak's own lines wait for the IndoPak words (isPageTextPending),
 * no words are drawn on them and no layout is computed: SkiaPage draws its
 * placeholder, ContinuousMushafView blank items of the page height. When the
 * wait ends, the page is drawn, with the IndoPak words or, after a failed
 * load, with the Uthmani words. Tajweed follows the lines served: none is
 * mapped on IndoPak's own lines, whatever they draw.
 *
 * Both renderers also band the words a Quran search matched (the word flash,
 * chained after the recitation highlights in SkiaPage and in
 * MushafPageContent, the page of ContinuousMushafView).
 *
 * DigitalKhattDataService is the fixture-backed stand-in (real slot texts of
 * the bundled words DBs) with a data identity and cache listeners added.
 * JustService is a stand-in whose layouts mark the line text and font they
 * were computed for, and Skia's ParagraphBuilder records what each paragraph
 * it builds holds, so every line built can be checked against its layout.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import Color from 'color';
import type {DKLine} from '@/services/mushaf/DigitalKhattDataService';
import type {RewayahId} from '@/services/rewayah/RewayahIdentity';
import type {FixtureDb} from '@/services/mushaf/__fixtures__/rewayahOverlayFixture';

// Types used inside the jest.mock factories (which may only reference
// mock-prefixed names).
type MockDKLine = DKLine;
type MockRewayahId = RewayahId;
type MockFixtureDb = FixtureDb;
type MockLineLayout = MushafLineLayout;
/** The text the fake data service serves the pages (its pageText). */
const mockPageText = {current: 'uthmani' as 'uthmani' | 'indopak'};
interface MockStyle {
  fontFamilies?: string[];
  fontFeatures?: {name: string; value: number}[];
}
interface MockFlatListProps {
  data: number[];
  renderItem: (info: {item: number; index: number}) => React.ReactNode;
  initialScrollIndex?: number;
  getItemLayout?: (
    data: unknown,
    index: number,
  ) => {length: number; offset: number; index: number};
  contentContainerStyle?: {paddingTop?: number};
}

interface MockParagraph {
  text: string;
  font: string | undefined;
  /** Ids (mockLayouts.textIds) of the texts its layout marks were computed for. */
  layoutOf: number[];
  /** Ids (mockLayouts.fontIds) of the fonts its layout marks were computed for. */
  layoutFont: number[];
}

// Shared with the mock factories below (read lazily, after module init).
const mockSkia = {
  paragraphs: [] as MockParagraph[],
  canvasRenders: 0,
  canvasMounts: 0,
};

function mockIdIn(ids: Map<string, number>, key: string): number {
  let id = ids.get(key);
  if (id === undefined) {
    id = ids.size + 1;
    ids.set(key, id);
  }
  return id;
}

const mockLayouts = {
  // Keyed by data identity, font, size and page (like the MMKV layer).
  cache: new Map<string, unknown[]>(),
  textIds: new Map<string, number>(),
  fontIds: new Map<string, number>(),
  computed: 0,
};

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

jest.mock('@shopify/react-native-skia', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const makeBuilder = () => {
    const styles: MockStyle[] = [];
    let text = '';
    let font: string | undefined;
    const layoutOf: number[] = [];
    const layoutFont: number[] = [];
    const builder = {
      pushStyle(style: MockStyle) {
        if (styles.length === 0) font = style.fontFamilies?.[0];
        styles.push(style);
        return builder;
      },
      pop() {
        styles.pop();
        return builder;
      },
      addText(chunk: string) {
        for (const feature of styles[styles.length - 1]?.fontFeatures ?? []) {
          if (feature.name === 'layout-of') layoutOf.push(feature.value);
          if (feature.name === 'layout-font') layoutFont.push(feature.value);
        }
        text += chunk;
        return builder;
      },
      build() {
        const paragraph = {
          text,
          font,
          layoutOf,
          layoutFont,
          layout: () => undefined,
          getLongestLine: () => 0,
          getHeight: () => 0,
          getRectsForRange: () => [],
          getGlyphPositionAtCoordinate: () => 0,
          dispose: () => undefined,
        };
        mockSkia.paragraphs.push(paragraph);
        return paragraph;
      },
    };
    return builder;
  };
  const Canvas = ({children}: {children?: React.ReactNode}) => {
    mockSkia.canvasRenders += 1;
    ReactActual.useEffect(() => {
      mockSkia.canvasMounts += 1;
    }, []);
    return ReactActual.createElement(ReactActual.Fragment, null, children);
  };
  const Group = ({children}: {children?: React.ReactNode}) =>
    ReactActual.createElement(ReactActual.Fragment, null, children);
  return {
    Canvas,
    Group,
    Paragraph: () => null,
    RoundedRect: () => null,
    Skia: {
      Color: (color: string) => color,
      ParagraphBuilder: {Make: () => makeBuilder()},
    },
    TextAlign: {Left: 0},
    TextDirection: {RTL: 0},
    TextHeightBehavior: {DisableAll: 3},
    PaintStyle: {Stroke: 1},
    StrokeCap: {Round: 1},
    StrokeJoin: {Round: 1},
  };
});

jest.mock('@/services/mushaf/DigitalKhattDataService', () => {
  const actual = jest.requireActual<
    typeof import('@/services/mushaf/DigitalKhattDataService')
  >('@/services/mushaf/DigitalKhattDataService');
  const {createFakeDKService} = jest.requireActual<
    typeof import('@/services/mushaf/__fixtures__/rewayahOverlayFixture')
  >('@/services/mushaf/__fixtures__/rewayahOverlayFixture');
  const base = createFakeDKService();
  const listeners = new Set<() => void>();
  let version = 0;
  let identity: string | null = null;
  let loaded: MockFixtureDb | null = null;
  let lineLayout: MockLineLayout = '1421r';
  let pending = false;
  const identityOf = (db: MockFixtureDb) =>
    `${base.rewayah}@fixture-${db}${lineLayout === '1421' ? '' : `.${lineLayout}`}`;
  // The 1441H print's lines of a page: here its first ayah line ends one word
  // later, and the next begins one word later. Madani 1421's own lines
  // ('1421r') move one word on one page only, none of the fixture's, so here
  // they are the 1421H lines under their own identity.
  const lines1441 = new Map<number, MockDKLine[]>();
  const linesOf = (page: number): MockDKLine[] => {
    if (lineLayout !== '1441') return base.getPageLines(page);
    const kept = lines1441.get(page);
    if (kept) return kept;
    const lines = base.getPageLines(page).map(line => ({...line}));
    const ayah = lines.filter(line => line.line_type === 'ayah');
    const next = ayah.findIndex(
      (line, i) => i > 0 && line.last_word_id > line.first_word_id,
    );
    if (next > 0) {
      ayah[next - 1].last_word_id += 1;
      ayah[next].first_word_id += 1;
    }
    lines1441.set(page, lines);
    return lines;
  };
  const service = {
    get rewayah() {
      return base.rewayah;
    },
    get pageText() {
      return mockPageText.current;
    },
    get initialized() {
      return identity !== null;
    },
    get servedLineLayout() {
      return lineLayout;
    },
    get isPageTextPending() {
      return pending;
    },
    getCacheVersion: () => version,
    subscribeCacheChanges: (listener: () => void) => {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    getLayoutIdentityKey: () => identity,
    getPageLines: (page: number) => linesOf(page),
    getWordText: (wordId: number) => base.getWordText(wordId),
    getWordInfo: (wordId: number) => base.getWordInfo(wordId),
    getLineText: (line: MockDKLine) => base.getLineText(line),
    getVerseWords: (verseKey: string, rewayah?: MockRewayahId) =>
      base.getVerseWords(verseKey, rewayah),
    getVerseText: (verseKey: string, rewayah?: MockRewayahId) =>
      base.getVerseText(verseKey, rewayah),
    getSurahStartPages: () => ({}),
    getPageToSurah: () => ({}),
    /** swapMain: words, identity (content-addressed) and version flip together. */
    swapMain(db: MockFixtureDb) {
      base.load(db);
      lines1441.clear();
      loaded = db;
      identity = identityOf(db);
      version += 1;
    },
    /**
     * The settle of a font change (settleServing), run as the font in the
     * settings store changes: the identity names the other lines and the
     * version is bumped, the line-layout listeners run (MushafPreloadService
     * clears the line-text caches), then cache subscribers wake.
     */
    setLineLayout(layout: MockLineLayout) {
      if (layout === lineLayout) return;
      lineLayout = layout;
      if (loaded) identity = identityOf(loaded);
      version += 1;
      const {quranTextService} = require('@/services/mushaf/QuranTextService');
      quranTextService.clearCaches();
      service.notify();
    },
    /** IndoPak's own lines start or stop waiting for the IndoPak words
     *  (isPageTextPending), and cache subscribers wake. */
    setPending(value: boolean) {
      pending = value;
      service.notify();
    },
    /** A side-cache load or failed load: a cache event, same main text. */
    sideCacheEvent() {
      version += 1;
      service.notify();
    },
    notify() {
      for (const listener of [...listeners]) listener();
    },
  };
  return {...actual, digitalKhattDataService: service};
});

jest.mock('@/services/mushaf/JustificationService', () => {
  const layoutKey = (ratio: number, page: number, font: string): string => {
    const {
      digitalKhattDataService,
    } = require('@/services/mushaf/DigitalKhattDataService');
    return `${digitalKhattDataService.getLayoutIdentityKey()}|${font}|${ratio}|${page}`;
  };
  return {
    JustService: {
      getCachedPageLayout: (ratio: number, page: number, font: string) =>
        mockLayouts.cache.get(layoutKey(ratio, page, font)),
      getPageLayout: (
        page: number,
        ratio: number,
        _fontMgr: unknown,
        font: string,
      ) => {
        const key = layoutKey(ratio, page, font);
        const cached = mockLayouts.cache.get(key);
        if (cached) return cached;
        const {
          digitalKhattDataService,
        } = require('@/services/mushaf/DigitalKhattDataService');
        const {
          quranTextService,
        } = require('@/services/mushaf/QuranTextService');
        // Each line's layout marks (through font features on its first
        // character) the line text and the font it was computed for.
        const layout = digitalKhattDataService
          .getPageLines(page)
          .map((_line: MockDKLine, lineIndex: number) => ({
            fontFeatures: new Map([
              [
                0,
                [
                  {
                    name: 'layout-of',
                    value: mockIdIn(
                      mockLayouts.textIds,
                      quranTextService.getLineText(page, lineIndex),
                    ),
                  },
                  {
                    name: 'layout-font',
                    value: mockIdIn(mockLayouts.fontIds, font),
                  },
                ],
              ],
            ]),
            simpleSpacing: 100,
            ayaSpacing: 100,
            fontSizeRatio: 1,
          }));
        mockLayouts.computed += 1;
        mockLayouts.cache.set(key, layout);
        return layout;
      },
      clearPageLayoutCache: () => undefined,
    },
  };
});

jest.mock('@/services/mushaf/MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {
    getPageLayout: () => undefined,
    setPageLayout: () => undefined,
  },
}));

jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {quranCommonTypeface: null},
}));

jest.mock('@/hooks/useMushafFontMgr', () => {
  const fontMgr = {};
  return {useMushafFontMgr: () => fontMgr};
});

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false}, isDarkMode: false}),
}));

jest.mock('../SkiaSurahHeader', () => ({
  __esModule: true,
  default: () => null,
}));

jest.mock('react-native-gesture-handler', () => {
  const gesture = (): Record<string, unknown> => {
    const chain: Record<string, unknown> = {};
    for (const method of [
      'minDuration',
      'maxDistance',
      'activateAfterLongPress',
      'minDistance',
      'onStart',
      'onUpdate',
      'onEnd',
    ]) {
      chain[method] = () => chain;
    }
    return chain;
  };
  return {
    Gesture: {
      LongPress: gesture,
      Pan: gesture,
      Tap: gesture,
      Exclusive: () => ({}),
    },
    GestureDetector: ({children}: {children: React.ReactNode}) => children,
  };
});

jest.mock('react-native-worklets', () => ({
  runOnJS: (fn: unknown) => fn,
}));

jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
jest.mock('expo-haptics', () => ({
  impactAsync: () => undefined,
  ImpactFeedbackStyle: {Light: 'light', Medium: 'medium'},
}));

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: () => undefined},
}));

jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));

// Renders the item of page 4 only (the fixture page under test), and keeps
// the list's props.
const mockList: {props: MockFlatListProps | null} = {props: null};
jest.mock('react-native/Libraries/Lists/FlatList', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const FlatList = ReactActual.forwardRef((props: MockFlatListProps, ref) => {
    mockList.props = props;
    ReactActual.useImperativeHandle(ref, () => ({
      scrollToIndex: () => undefined,
    }));
    return ReactActual.createElement(
      ReactActual.Fragment,
      null,
      props.data
        .filter(page => page === 4)
        .map(page =>
          ReactActual.createElement(
            ReactActual.Fragment,
            {key: page},
            props.renderItem({item: page, index: page - 1}),
          ),
        ),
    );
  });
  return {__esModule: true, default: FlatList};
});

jest.mock('@/store/mushafPlayerStore', () => {
  const idle: string[] = [];
  // @ai — the pages read the follow-along band (playbackBand.ts) from the
  // player store's state: nothing is playing.
  const idleState = {
    playbackState: 'idle',
    currentVerseKey: null,
    currentVerseKeys: idle,
    currentReciterVerseKey: null,
    numberingMode: null,
    _numbering: null,
  };
  return {
    usePlaybackVerseKeys: () => idle,
    usePlaybackBasmalaSurah: () => null, // @ai
    useMushafPlayerStore: (selector: (s: typeof idleState) => unknown) =>
      selector(idleState),
  };
});

jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual<typeof import('zustand')>('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      highlights: {},
      bookmarkedVerseKeys: new Set<string>(),
      loadAnnotationsForSurah: () => undefined,
    })),
  };
});

jest.mock('@/store/tajweedStore', () => {
  const {create} = jest.requireActual<typeof import('zustand')>('zustand');
  return {useTajweedStore: create(() => ({indexedTajweedData: null}))};
});

jest.mock('@/services/mushaf/ThemeDataService', () => ({
  themeDataService: {getThemeForVerse: () => undefined},
}));

// @ai — verse units (what the pages select and paint) play no part in the
// layout identity checked here: none are built.
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: jest
    .requireActual('@/services/mushaf/__fixtures__/verseUnitsServiceStub')
    .verseUnitsServiceStub({peek: () => null, status: () => 'loading'}),
}));

import {Canvas} from '@shopify/react-native-skia';
import SkiaPage from '../SkiaPage';
import ContinuousMushafView from '../ContinuousMushafView';
import {getMushafLayout} from '../../constants';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {JustService} from '@/services/mushaf/JustificationService';
import {
  lineLayoutFor,
  type MushafLineLayout,
} from '@/services/mushaf/mushafLineLayout';
import {quranTextService} from '@/services/mushaf/QuranTextService';
import * as TajweedMappingService from '@/services/mushaf/TajweedMappingService';
import {
  useMushafSettingsStore,
  type MushafRenderer,
} from '@/store/mushafSettingsStore';
import {useMushafWordFlashStore} from '@/store/mushafWordFlashStore';
import {useTajweedStore} from '@/store/tajweedStore';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import type {LineHighlight} from '../verseHighlightLayers';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

interface TestDKService {
  readonly rewayah: RewayahId;
  swapMain(db: FixtureDb): void;
  setLineLayout(layout: MushafLineLayout): void;
  setPending(value: boolean): void;
  sideCacheEvent(): void;
  notify(): void;
}

const dk = digitalKhattDataService as unknown as TestDKService;

const PAGE = 4;

const renderers: TestRenderer.ReactTestRenderer[] = [];

function mount(element: React.JSX.Element): void {
  act(() => {
    renderers.push(TestRenderer.create(element));
  });
}

const skiaPage = () => (
  <SkiaPage pageNumber={PAGE} textColor="#111111" dividerColor="#666666" />
);

const continuousView = () => (
  <ContinuousMushafView
    textColor="#111111"
    dividerColor="#666666"
    initialPage={PAGE}
    metrics={getMushafLayout({width: 390, height: 844, isTablet: false})}
  />
);

/**
 * A main-cache commit in DigitalKhattDataService's order: maps, identity and
 * version swap and the settings store follows (swapMain), the rewayah
 * listeners run (MushafPreloadService clears the line-text caches), then cache
 * subscribers wake (announceMainCommit).
 */
function commit(db: FixtureDb): void {
  act(() => {
    dk.swapMain(db);
    useMushafSettingsStore.getState().setRewayah(dk.rewayah);
    quranTextService.clearCaches();
    dk.notify();
  });
}

/**
 * The reader picks a font. DigitalKhattDataService follows the store (its
 * subscription runs first) onto the lines the font is set on; the pages see
 * the new font in the same update.
 */
function chooseFont(renderer: MushafRenderer): void {
  act(() => {
    useMushafSettingsStore.setState({
      mushafRenderer: renderer,
      uthmaniFont: renderer === 'dk_v1' ? 'v1' : 'v2',
    });
    dk.setLineLayout(lineLayoutFor(renderer, dk.rewayah));
  });
}

function lineTexts(): string[] {
  return digitalKhattDataService
    .getPageLines(PAGE)
    .map((_line, lineIndex) => quranTextService.getLineText(PAGE, lineIndex))
    .filter(text => text !== '');
}

/**
 * Paragraphs built from one text or font with a layout computed for another,
 * as "text <id> in font <id> with the layout of text <id> in font <id>" (ids
 * from mockLayouts.textIds / fontIds).
 */
function mispairedParagraphs(paragraphs: readonly MockParagraph[]): string[] {
  const out: string[] = [];
  for (const paragraph of paragraphs) {
    const textId = mockLayouts.textIds.get(paragraph.text);
    const fontId = mockLayouts.fontIds.get(paragraph.font ?? '');
    if (
      paragraph.layoutOf.length === 1 &&
      paragraph.layoutOf[0] === textId &&
      paragraph.layoutFont.length === 1 &&
      paragraph.layoutFont[0] === fontId
    ) {
      continue;
    }
    out.push(
      `text ${textId ?? '(never laid out)'} in font ${fontId ?? '(none)'} ` +
        `with the layout of text ${paragraph.layoutOf.join(', ') || '(none)'} ` +
        `in font ${paragraph.layoutFont.join(', ') || '(none)'}`,
    );
  }
  return out;
}

beforeEach(() => {
  useMushafSettingsStore.setState({
    mushafRenderer: 'dk_v2',
    uthmaniFont: 'v2',
    arabicTextWeight: 'normal',
    showTajweed: false,
    showThemes: false,
    showAllahNameHighlight: false,
    showRewayahDiffs: false,
    rewayah: 'hafs',
  });
  mockLayouts.cache.clear();
  mockLayouts.computed = 0;
  mockSkia.paragraphs.length = 0;
  mockSkia.canvasRenders = 0;
  mockSkia.canvasMounts = 0;
  act(() => dk.setLineLayout('1421r'));
  commit('hafs');
});

afterEach(() => {
  act(() => {
    for (const renderer of renderers.splice(0)) renderer.unmount();
  });
});

describe.each([
  ['SkiaPage', skiaPage],
  ['ContinuousMushafView', continuousView],
])('%s across rewayah switches', (_name, view) => {
  it('never builds a line from the new text with a layout of other text', () => {
    mount(view());
    const hafsLines = lineTexts();
    expect(hafsLines.length).toBeGreaterThan(0);
    expect(mockSkia.paragraphs.map(p => p.text)).toEqual(hafsLines);
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);

    // The first switch to a rewayah computes the page layout once; switching
    // back to Hafs finds its layout cached.
    for (const db of ['warsh', 'qaloon', 'hafs'] as const) {
      const before = lineTexts();
      const computed = mockLayouts.computed;
      mockSkia.paragraphs.length = 0;
      commit(db);
      const after = lineTexts();
      // The page text really changes, so a stale layout would show.
      expect(after).not.toEqual(before);
      expect(mockLayouts.computed - computed).toBe(db === 'hafs' ? 0 : 1);
      expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);
      // Every line is drawn from the new text.
      expect(mockSkia.paragraphs.slice(-after.length).map(p => p.text)).toEqual(
        after,
      );
    }
  });

  it('never builds a line with the layout of another font', () => {
    mount(view());
    mockSkia.paragraphs.length = 0;
    act(() => {
      useMushafSettingsStore.setState({
        mushafRenderer: 'dk_v1',
        uthmaniFont: 'v1',
      });
    });
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    expect(mockSkia.paragraphs.every(p => p.font === 'DigitalKhattV1')).toBe(
      true,
    );
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);
  });

  it('keeps the page drawn while it takes the new layout (no blank frame)', () => {
    mount(view());
    expect(mockSkia.canvasMounts).toBe(1);
    commit('warsh');
    commit('hafs');
    expect(mockSkia.canvasMounts).toBe(1);
  });
});

describe.each([
  ['SkiaPage', skiaPage],
  ['ContinuousMushafView', continuousView],
])('%s: the face follows the text served', (_name, view) => {
  afterEach(() => {
    mockPageText.current = 'uthmani';
  });

  const fonts = () => [...new Set(mockSkia.paragraphs.map(p => p.font))];

  it('draws the IndoPak face for the IndoPak text only, under renderer dk_indopak', () => {
    act(() => {
      useMushafSettingsStore.setState({mushafRenderer: 'dk_indopak'});
    });
    // The IndoPak text has not loaded: the Uthmani words, in Madani 1421's
    // face.
    mount(view());
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    expect(fonts()).toEqual(['DigitalKhattV2']);

    // It has loaded and is served.
    mockSkia.paragraphs.length = 0;
    act(() => {
      mockPageText.current = 'indopak';
      dk.notify();
    });
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    expect(fonts()).toEqual(['DigitalKhattIndoPak']);
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);

    // A read of it failed: the Uthmani words again, in Madani 1421's face.
    mockSkia.paragraphs.length = 0;
    act(() => {
      mockPageText.current = 'uthmani';
      dk.notify();
    });
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    expect(fonts()).toEqual(['DigitalKhattV2']);
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);
  });
});

describe("while IndoPak's lines wait for the words", () => {
  const fonts = () => [...new Set(mockSkia.paragraphs.map(p => p.font))];
  let getPageLayout: jest.SpyInstance;

  beforeEach(() => {
    getPageLayout = jest.spyOn(JustService, 'getPageLayout');
  });

  afterEach(() => {
    getPageLayout.mockRestore();
    mockPageText.current = 'uthmani';
    act(() => dk.setPending(false));
  });

  /** IndoPak is chosen: its own lines, its words still loading. */
  function chooseIndoPak(): void {
    act(() => {
      useMushafSettingsStore.setState({mushafRenderer: 'dk_indopak'});
      dk.setPending(true);
      dk.setLineLayout('indopak');
    });
  }

  /** The IndoPak words have loaded: the lines draw them. */
  function wordsLoaded(): void {
    act(() => {
      mockPageText.current = 'indopak';
      dk.setPending(false);
    });
  }

  /** The load (or a read) of the IndoPak words failed: only the wait ends.
   *  The text and its identity stay: the Uthmani words on IndoPak's lines. */
  function loadFailed(): void {
    act(() => dk.setPending(false));
  }

  /** The page is drawn: its lines, in `face`, with their layout. */
  function expectPageDrawn(face = 'DigitalKhattIndoPak'): void {
    expect(getPageLayout).toHaveBeenCalled();
    expect(renderers[0].root.findAllByType(Canvas)).toHaveLength(1);
    expect(mockSkia.paragraphs.map(p => p.text)).toEqual(lineTexts());
    expect(fonts()).toEqual([face]);
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);
  }

  it('SkiaPage draws its placeholder and computes no layout, then draws the page', () => {
    mount(skiaPage());
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    getPageLayout.mockClear();
    mockSkia.paragraphs.length = 0;

    chooseIndoPak();

    expect(getPageLayout).not.toHaveBeenCalled();
    expect(mockSkia.paragraphs).toEqual([]);
    expect(renderers[0].root.findAllByType(Canvas)).toHaveLength(0);
    const placeholder =
      renderers[0].toJSON() as TestRenderer.ReactTestRendererJSON;
    expect(placeholder.type).toBe('View');
    expect(placeholder.children).toBeNull();

    wordsLoaded();
    expectPageDrawn();
  });

  it('SkiaPage draws its placeholder even with a layout of the words served cached', () => {
    // A failed load: the Uthmani words on IndoPak's own lines, drawn, their
    // layout cached.
    act(() => {
      useMushafSettingsStore.setState({mushafRenderer: 'dk_indopak'});
      dk.setLineLayout('indopak');
    });
    mount(skiaPage());
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    act(() => {
      for (const renderer of renderers.splice(0)) renderer.unmount();
    });
    getPageLayout.mockClear();
    mockSkia.paragraphs.length = 0;

    // The words load again (IndoPak chosen again), and the page mounts.
    act(() => dk.setPending(true));
    mount(skiaPage());

    expect(getPageLayout).not.toHaveBeenCalled();
    expect(mockSkia.paragraphs).toEqual([]);
    expect(renderers[0].root.findAllByType(Canvas)).toHaveLength(0);

    wordsLoaded();
    expectPageDrawn();
  });

  it('ContinuousMushafView draws blank items of the page height and computes no layout, then draws the page', () => {
    mount(continuousView());
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    getPageLayout.mockClear();
    mockSkia.paragraphs.length = 0;

    chooseIndoPak();

    expect(getPageLayout).not.toHaveBeenCalled();
    expect(mockSkia.paragraphs).toEqual([]);
    expect(renderers[0].root.findAllByType(Canvas)).toHaveLength(0);
    const getItemLayout = mockList.props?.getItemLayout;
    if (!getItemLayout) throw new Error('the list estimates its pages');
    // The list stays mounted, and each page as tall as its layout entry.
    expect(renderers[0].toJSON()).toEqual({
      type: 'View',
      props: {style: {height: getItemLayout(null, PAGE - 1).length}},
      children: null,
    });

    wordsLoaded();
    expectPageDrawn();
  });

  it('SkiaPage mounted while the lines wait computes no layout, and draws the Uthmani words when the wait ends without the IndoPak words', () => {
    // No layout of the page is cached, for any text: the page has none when
    // it mounts, and only its effect could compute one.
    mockLayouts.cache.clear();
    chooseIndoPak();

    mount(skiaPage());

    expect(getPageLayout).not.toHaveBeenCalled();
    expect(mockSkia.paragraphs).toEqual([]);
    expect(renderers[0].root.findAllByType(Canvas)).toHaveLength(0);
    const placeholder =
      renderers[0].toJSON() as TestRenderer.ReactTestRendererJSON;
    expect(placeholder.type).toBe('View');
    expect(placeholder.children).toBeNull();

    loadFailed();
    expectPageDrawn('DigitalKhattV2');
  });

  it('ContinuousMushafView draws the Uthmani words again when the wait ends without the IndoPak words', () => {
    mount(continuousView());
    chooseIndoPak();
    expect(renderers[0].root.findAllByType(Canvas)).toHaveLength(0);
    getPageLayout.mockClear();
    mockSkia.paragraphs.length = 0;

    // Neither the text nor its identity changes: only the wait ends.
    loadFailed();

    expectPageDrawn('DigitalKhattV2');
  });
});

describe.each([
  ['SkiaPage', skiaPage],
  ['ContinuousMushafView', continuousView],
])('%s: tajweed follows the served lines', (_name, view) => {
  let tajweedMaps: jest.SpyInstance;

  beforeEach(() => {
    tajweedMaps = jest
      .spyOn(TajweedMappingService, 'getLineTajweedMap')
      .mockReturnValue(new Map());
    act(() => {
      useMushafSettingsStore.setState({showTajweed: true});
      useTajweedStore.setState({
        indexedTajweedData: {} as IndexedTajweedData,
      });
    });
  });

  afterEach(() => {
    act(() => useTajweedStore.setState({indexedTajweedData: null}));
    tajweedMaps.mockRestore();
  });

  it("computes no tajweed maps on IndoPak's own lines drawing the Uthmani words, and computes them again on the 1421H lines", () => {
    mount(view());
    expect(tajweedMaps).toHaveBeenCalled();
    tajweedMaps.mockClear();
    mockSkia.paragraphs.length = 0;

    // IndoPak's own lines, with the Uthmani words (a failed load of the
    // IndoPak words).
    act(() => {
      useMushafSettingsStore.setState({mushafRenderer: 'dk_indopak'});
      dk.setLineLayout('indopak');
    });
    // The page is drawn again (a memoized MushafPageContent too: its
    // textIdentity changes with the lines), with no tajweed map.
    expect(mockSkia.paragraphs.length).toBeGreaterThan(0);
    expect(tajweedMaps).not.toHaveBeenCalled();

    act(() => {
      useMushafSettingsStore.setState({mushafRenderer: 'dk_v2'});
      dk.setLineLayout('1421');
    });
    expect(tajweedMaps).toHaveBeenCalled();
  });
});

describe.each([
  ['SkiaPage', skiaPage],
  ['ContinuousMushafView', continuousView],
])("%s across a switch of the print's lines", (_name, view) => {
  it('never builds a line of the 1441H lines with the layout of the 1421H lines, nor the reverse', () => {
    mount(view());
    const lines1421 = lineTexts();
    const computed = mockLayouts.computed;
    mockSkia.paragraphs.length = 0;

    chooseFont('dk_1441');
    const lines1441 = lineTexts();
    // The page's lines really change, so a stale layout would show.
    expect(lines1441).not.toEqual(lines1421);
    expect(lines1441).toHaveLength(lines1421.length);
    expect(mockLayouts.computed - computed).toBe(1);
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);
    expect(
      mockSkia.paragraphs.slice(-lines1441.length).map(p => p.text),
    ).toEqual(lines1441);
    // Madani 1441 is drawn in the face of Madani 1421.
    expect(mockSkia.paragraphs.every(p => p.font === 'DigitalKhattV2')).toBe(
      true,
    );

    // Back on Madani 1421: its lines, with their layout, found again.
    mockSkia.paragraphs.length = 0;
    chooseFont('dk_v2');
    expect(lineTexts()).toEqual(lines1421);
    expect(mockLayouts.computed - computed).toBe(1);
    expect(mispairedParagraphs(mockSkia.paragraphs)).toEqual([]);
    expect(
      mockSkia.paragraphs.slice(-lines1421.length).map(p => p.text),
    ).toEqual(lines1421);
  });

  it('keeps the page drawn while it takes the other lines (no blank frame)', () => {
    mount(view());
    chooseFont('dk_1441');
    chooseFont('dk_v2');
    expect(mockSkia.canvasMounts).toBe(1);
  });
});

describe.each([
  ['SkiaPage', skiaPage],
  ['ContinuousMushafView', continuousView],
])('%s and side-cache events', (_name, view) => {
  it('a side-cache load or failed load neither re-renders the page nor rebuilds its lines', () => {
    commit('warsh');
    mount(view());
    const built = mockSkia.paragraphs.length;
    const canvasRenders = mockSkia.canvasRenders;
    expect(built).toBeGreaterThan(0);

    // e.g. the player loading Hafs for a Hafs reciter, then a failed load.
    act(() => dk.sideCacheEvent());
    act(() => dk.sideCacheEvent());

    expect(mockSkia.canvasRenders).toBe(canvasRenders);
    expect(mockSkia.paragraphs.length).toBe(built);
  });

  it('a rewayah switch still rebuilds every line from the new text', () => {
    mount(view());
    const before = lineTexts();
    mockSkia.paragraphs.length = 0;
    commit('doori');
    const after = lineTexts();
    expect(after).not.toEqual(before);
    expect(mockSkia.paragraphs.slice(-after.length).map(p => p.text)).toEqual(
      after,
    );
  });
});

describe.each([
  ['SkiaPage', skiaPage],
  ['ContinuousMushafView', continuousView],
])('%s and the Quran search word flash', (_name, view) => {
  afterEach(() => {
    act(() => useMushafWordFlashStore.getState().clear());
  });

  it('bands the matched word on its line until the flash ends', () => {
    // The page's first word, banded in the colour of the word being recited.
    const lines = digitalKhattDataService.getPageLines(PAGE);
    const lineIndex = lines.findIndex(line => line.line_type === 'ayah');
    const word = digitalKhattDataService.getWordInfo(
      lines[lineIndex].first_word_id,
    );
    if (!word) throw new Error('the page has words');
    const flash = Color('#111111').alpha(0.25).toString();
    const flashedLines = () =>
      renderers[0].root
        .findAll(node =>
          ((node.props.backgroundHighlights ?? []) as LineHighlight[]).some(
            h => h.color === flash && h.style === 'band',
          ),
        )
        .map(node => node.props.lineIndex);

    mount(view());
    expect(flashedLines()).toEqual([]);
    act(() =>
      useMushafWordFlashStore
        .getState()
        .show(word.verseKey, [word.wordPositionInVerse]),
    );
    expect(flashedLines()).toEqual([lineIndex]);
    act(() => useMushafWordFlashStore.getState().clear());
    expect(flashedLines()).toEqual([]);
  });
});

describe('ContinuousMushafView list', () => {
  it('opens on its page, and is told where each page is: page 4 starts after pages 1 to 3', () => {
    mount(continuousView());
    const props = mockList.props;
    expect(props?.initialScrollIndex).toBe(PAGE - 1);
    const getItemLayout = props?.getItemLayout;
    if (!getItemLayout) throw new Error('the list estimates its pages');
    const layoutOf = (index: number) => getItemLayout(null, index);
    const lines = (page: number) =>
      digitalKhattDataService.getPageLines(page).length;
    // The line height the view draws with (a page is its lines times it).
    const lineHeight = layoutOf(PAGE - 1).length / lines(PAGE);
    expect(lineHeight).toBeGreaterThan(0);

    let pagesAbove = 0;
    for (let page = 1; page < PAGE; page++) pagesAbove += lines(page);
    expect(pagesAbove).toBeGreaterThan(0);
    expect(layoutOf(0).offset).toBe(props?.contentContainerStyle?.paddingTop);
    expect(layoutOf(PAGE - 1).offset).toBeCloseTo(
      layoutOf(0).offset + pagesAbove * lineHeight,
      6,
    );
    // The page drawn is exactly as tall as its layout entry: a taller page
    // would move every page below it off its offset.
    const drawn = renderers[0].toJSON() as TestRenderer.ReactTestRendererJSON;
    expect(drawn.props.style.height).toBe(layoutOf(PAGE - 1).length);
  });
});
