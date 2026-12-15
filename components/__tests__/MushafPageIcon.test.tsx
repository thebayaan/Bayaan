// @ai-generated
/**
 * The page icon (MushafPageIcon) draws page 604 small. Its text geometry is
 * the pages' own (dkPageGeometry.ts), so the layout it asks JustService for,
 * and stores, is the one the pages use; and a line of a family set the stock
 * way (dkStockLayout.ts) is drawn as the pages draw it (stockLine.ts).
 *
 * Skia's ParagraphBuilder is a recorder that lays a line out right to left
 * here: a character is half its font size wide, a space a tenth of it, the
 * override nothing, and the first character ends where the layout width
 * ends. The page has a surah name line (not drawn here: its font is not
 * loaded), a basmala and two lines of text.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

interface MockStyle {
  fontFamilies?: string[];
  fontSize?: number;
  fontFeatures?: {name: string; value: number}[];
}
interface MockParagraph {
  getLongestLine: () => number;
}
interface MockBuilt {
  paragraphStyle: unknown;
  texts: string[];
  styles: MockStyle[];
  layouts: number[];
  paragraph: MockParagraph;
}
interface MockLine {
  text: string;
  type?: 'ayah' | 'surah_name' | 'basmallah';
}

// Shared with the mock factories below (read lazily, after module init).
const mockSkia = {built: [] as MockBuilt[]};
const mockFonts = {current: null as object | null};
const mockSettings = {uthmaniFont: 'v2', mushafRenderer: 'dk_v2'};
/** The text the data service serves the pages (its `pageText`). */
const mockPageText = {current: 'uthmani' as 'uthmani' | 'indopak'};
const mockData = {lines: [] as MockLine[]};
const mockJust = {
  asks: [] as {
    page: number;
    ratio: number;
    fontMgr: unknown;
    fontFamily: string;
  }[],
  results: [] as unknown[],
};
const mockLayouts = {stored: [] as unknown[][]};

jest.mock('@shopify/react-native-skia', () => {
  const makeBuilder = (paragraphStyle: unknown) => {
    const open: MockStyle[] = [];
    const texts: string[] = [];
    const styles: MockStyle[] = [];
    const builder = {
      pushStyle(style: MockStyle) {
        open.push(style);
        return builder;
      },
      pop() {
        open.pop();
        return builder;
      },
      addText(text: string) {
        for (const char of text) {
          texts.push(char);
          styles.push(open[open.length - 1]);
        }
        return builder;
      },
      build() {
        let width = 0;
        texts.forEach((char, index) => {
          const size = styles[index].fontSize ?? 0;
          if (char === '\u202e') return;
          width += char === ' ' ? size / 10 : size / 2;
        });
        const record: MockBuilt = {
          paragraphStyle,
          texts,
          styles,
          layouts: [],
          paragraph: {getLongestLine: () => width},
        };
        record.paragraph = {
          layout: (laidOutIn: number) => {
            record.layouts.push(laidOutIn);
          },
          getLongestLine: () => width,
          getHeight: () => 5,
        } as MockParagraph;
        mockSkia.built.push(record);
        return record.paragraph;
      },
    };
    return builder;
  };
  return {
    Canvas: 'Canvas',
    Paragraph: 'Paragraph',
    Text: 'SkiaText',
    Group: 'Group',
    BlendMode: {SrcIn: 5},
    Skia: {
      Color: (c: string) => c,
      Paint: () => ({setColorFilter: () => undefined}),
      ColorFilter: {MakeBlend: () => ({})},
      ParagraphBuilder: {Make: (style: unknown) => makeBuilder(style)},
    },
    TextHeightBehavior: {DisableAll: 3},
    TextDirection: {RTL: 0, LTR: 1},
    PaintStyle: {Fill: 0, Stroke: 1},
    StrokeCap: {Butt: 0, Round: 1, Square: 2},
    StrokeJoin: {Bevel: 0, Miter: 1, Round: 2},
  };
});

jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => mockFonts.current,
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {quranCommonTypeface: null},
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: (selector: (s: object) => unknown) =>
    selector(mockSettings),
}));
jest.mock('@/utils/scale', () => ({moderateScale: (size: number) => size}));
jest.mock('@/utils/rtl', () => ({
  latinLetterSpacing: (spacing: number) => spacing,
}));

// The text service is the real one, on the lines given here.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    get pageText() {
      return mockPageText.current;
    },
    subscribeCacheChanges: () => () => undefined,
    getPageLines: (page: number) =>
      mockData.lines.map((line, index) => ({
        page_number: page,
        line_number: index + 1,
        line_type: line.type ?? 'ayah',
        is_centered: 0,
        first_word_id: 1,
        last_word_id: 1,
        surah_number: line.type === 'surah_name' ? 112 : '',
        text: line.text,
      })),
    getLineText: (line: {text: string}) => line.text,
  },
}));

// JustService hands out the layout it is asked for; nothing is kept yet.
jest.mock('@/services/mushaf/JustificationService', () => ({
  JustService: {
    getCachedPageLayout: () => undefined,
    getPageLayout: (
      page: number,
      ratio: number,
      fontMgr: unknown,
      fontFamily: string,
    ) => {
      mockJust.asks.push({page, ratio, fontMgr, fontFamily});
      return mockJust.results;
    },
  },
}));
jest.mock('@/services/mushaf/MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {
    setPageLayout: (...stored: unknown[]) => {
      mockLayouts.stored.push(stored);
    },
  },
}));

import MushafPageIcon from '../MushafPageIcon';
import {FONTSIZE} from '@/services/mushaf/QuranTextService';
import {dkPageGeometry} from '@/services/mushaf/dkPageGeometry';
import {
  RLO,
  STOCK_LINE_UNITS,
  setStockDrawingSupported,
} from '@/services/mushaf/dkStockLayout';

const V1 = 'DigitalKhattV1';
const V2 = 'DigitalKhattV2';
const INDOPAK = 'DigitalKhattIndoPak';
const FONT_MGR = {fonts: 'loaded'};

// Four words, the third a verse number: 11 characters and 3 spaces.
const LINE = 'ابت جحخ ۝١ دذر';
const BASMALA = 'بسم ٱلله';
const LINES_PER_PAGE = 15;
// An icon whose canvas is no whole number of px wide: 61.32.
const ICON_SIZE = 73;

const PLAIN = {
  fontFeatures: new Map(),
  simpleSpacing: 100,
  ayaSpacing: 100,
  fontSizeRatio: 1,
  xScale: 1,
};
/** A text wider than its line by a ninth. */
const NARROWED = {...PLAIN, xScale: 0.9};

mockData.lines = [
  {text: 'سورة', type: 'surah_name'},
  {text: BASMALA, type: 'basmallah'},
  {text: LINE},
  {text: LINE},
];

function renderIcon() {
  const rendered: {tree?: TestRenderer.ReactTestRenderer} = {};
  act(() => {
    rendered.tree = TestRenderer.create(
      <MushafPageIcon size={ICON_SIZE} color="#112233" />,
    );
  });
  if (!rendered.tree) throw new Error('MushafPageIcon did not render');
  return rendered.tree;
}

const named = (tree: TestRenderer.ReactTestRenderer, type: string) =>
  tree.root.findAll(n => (n.type as unknown) === type);

/** The canvas the icon draws its 15 lines in. */
function canvasOf(tree: TestRenderer.ReactTestRenderer) {
  const {width, height} = named(tree, 'Canvas')[0].props.style as {
    width: number;
    height: number;
  };
  return {width, height, lineHeight: height / LINES_PER_PAGE};
}

interface Drawn {
  paragraph: MockParagraph;
  /** Canvas x of the paragraph's own x 0. */
  x: number;
  /** Canvas px per px of the paragraph, sideways. */
  scale: number;
  y: number;
  /** The width the paragraph is drawn in. */
  width: number;
  /** Canvas x of the ends of its text, which ends where that width ends. */
  left: number;
  right: number;
}

/** Where each paragraph of the icon is drawn, in drawing order. */
function drawnParagraphs(tree: TestRenderer.ReactTestRenderer): Drawn[] {
  return named(tree, 'Paragraph').map(node => {
    const paragraph = node.props.paragraph as MockParagraph;
    const transform = node.parent?.props.transform as unknown;
    let x: number = node.props.x;
    let scale = 1;
    if (transform !== undefined) {
      // Skia applies a list of transforms in order: the paragraph is moved to
      // `translateX`, then narrowed from there.
      expect(transform).toEqual([
        {translateX: expect.any(Number)},
        {scaleX: expect.any(Number)},
      ]);
      const [{translateX}, {scaleX}] = transform as [
        {translateX: number},
        {scaleX: number},
      ];
      scale = scaleX;
      x = translateX + node.props.x * scaleX;
    }
    const right = x + node.props.width * scale;
    return {
      paragraph,
      x,
      scale,
      y: node.props.y,
      width: node.props.width,
      left: right - paragraph.getLongestLine() * scale,
      right,
    };
  });
}

beforeEach(() => {
  mockSkia.built = [];
  mockFonts.current = FONT_MGR;
  mockSettings.uthmaniFont = 'v2';
  mockSettings.mushafRenderer = 'dk_v2';
  mockPageText.current = 'uthmani';
  mockJust.asks = [];
  mockJust.results = [PLAIN, PLAIN, PLAIN, NARROWED];
  mockLayouts.stored = [];
});

// The switch is shared by every test of this file.
afterEach(() => {
  setStockDrawingSupported(false);
});

describe('the page icon of a family set the stock way', () => {
  beforeEach(() => {
    setStockDrawingSupported(true);
  });

  it('asks for, and stores, the layout its pages use: 16,400 units a line', () => {
    renderIcon();

    expect(mockJust.asks).toEqual([
      {
        page: 604,
        ratio: FONTSIZE / STOCK_LINE_UNITS,
        fontMgr: FONT_MGR,
        fontFamily: V2,
      },
    ]);
    expect(mockLayouts.stored).toEqual([[604, V2, mockJust.results]]);
  });

  it('draws a line as one run of the stock text, at the size of the page geometry', () => {
    const tree = renderIcon();
    const {width, lineHeight} = canvasOf(tree);
    const geometry = dkPageGeometry(width, true, lineHeight);

    expect(mockSkia.built).toHaveLength(3);
    const [basmala, line] = mockSkia.built;
    expect(line.texts).toEqual([RLO, ...LINE]);
    for (const style of line.styles) {
      expect(style.fontSize).toBe(geometry.fontSize);
      expect(style.fontFamilies).toEqual([V2]);
      expect(style.fontFeatures).toBeUndefined();
    }
    // The basmala: the form the font has for it, smaller, on the line box of
    // the text.
    expect(basmala.texts).toEqual([RLO, ...BASMALA]);
    for (const style of basmala.styles) {
      expect(style.fontSize).toBeCloseTo(geometry.fontSize * 0.9, 12);
      expect(style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
    }
    for (const built of mockSkia.built) {
      expect(built.paragraphStyle).toMatchObject({
        textDirection: 0,
        strutStyle: {fontSize: geometry.fontSize},
      });
    }
  });

  it('lays a line out in a whole width, and draws it in the middle of the icon', () => {
    const tree = renderIcon();
    const {width, lineHeight} = canvasOf(tree);
    expect(Number.isInteger(2 * width)).toBe(false);

    const drawn = drawnParagraphs(tree);
    expect(drawn).toHaveLength(3);
    drawn.forEach((each, index) => {
      const built = mockSkia.built[index];
      expect(each.paragraph).toBe(built.paragraph);
      // Twice the canvas, rounded up to a whole number.
      expect(built.layouts).toEqual([each.width]);
      expect(Number.isInteger(each.width)).toBe(true);
      expect(each.width - 2 * width).toBeGreaterThanOrEqual(0);
      expect(each.width - 2 * width).toBeLessThan(1);
      // The surah name line is the first of the page.
      expect(each.y).toBeCloseTo((index + 1) * lineHeight, 9);
      // As far from the left edge of the canvas as from the right.
      expect(each.left).toBeCloseTo(width - each.right, 9);
    });
  });

  it('draws a text wider than its line narrowed sideways', () => {
    const tree = renderIcon();

    const drawn = drawnParagraphs(tree);
    expect(drawn.map(each => each.scale)).toEqual([1, 1, 0.9]);
    // The same text at the same size: nine tenths as wide where it is drawn.
    const [, line, narrowed] = drawn;
    expect(narrowed.paragraph.getLongestLine()).toBe(
      line.paragraph.getLongestLine(),
    );
    expect(narrowed.right - narrowed.left).toBeCloseTo(
      (line.right - line.left) * 0.9,
      9,
    );
  });
});

describe.each([
  ['the family of the stock layout while the switch is off', 'v2', V2, false],
  ['another family while the switch is on', 'v1', V1, true],
])(
  'the page icon in the older layout: %s',
  (_what, uthmaniFont, fontFamily, supported) => {
    beforeEach(() => {
      mockSettings.uthmaniFont = uthmaniFont;
      setStockDrawingSupported(supported);
    });

    it('asks for, and stores, the layout its pages use: 18,000 units a line', () => {
      const tree = renderIcon();
      const {width} = canvasOf(tree);

      const {fontSizeLineWidthRatio} = dkPageGeometry(width, false);
      expect(FONTSIZE / fontSizeLineWidthRatio).toBeCloseTo(18000, 6);
      expect(mockJust.asks).toEqual([
        {
          page: 604,
          ratio: fontSizeLineWidthRatio,
          fontMgr: FONT_MGR,
          fontFamily,
        },
      ]);
      expect(mockLayouts.stored).toEqual([[604, fontFamily, mockJust.results]]);
    });

    it('draws the line text as it is, from the margin', () => {
      const tree = renderIcon();
      const {width} = canvasOf(tree);
      const geometry = dkPageGeometry(width, false);

      expect(mockSkia.built).toHaveLength(3);
      const [, line] = mockSkia.built;
      expect(line.texts.join('')).toBe(LINE);
      for (const style of line.styles) {
        expect(style.fontSize).toBe(geometry.fontSize);
        expect(style.fontFamilies).toEqual([fontFamily]);
      }
      const drawn = drawnParagraphs(tree);
      expect(drawn).toHaveLength(3);
      for (const each of drawn) {
        expect(each.scale).toBe(1);
        expect(each.width).toBe(2 * width);
      }
      expect(drawn[1].right).toBeCloseTo(width - geometry.margin, 9);
    });
  },
);

describe('the page icon of the IndoPak text', () => {
  it('asks for, stores and draws the layout of the IndoPak face, set the stock way', () => {
    mockSettings.mushafRenderer = 'dk_indopak';
    mockPageText.current = 'indopak';
    setStockDrawingSupported(true);

    renderIcon();

    expect(mockJust.asks).toEqual([
      {
        page: 604,
        ratio: FONTSIZE / STOCK_LINE_UNITS,
        fontMgr: FONT_MGR,
        fontFamily: INDOPAK,
      },
    ]);
    expect(mockLayouts.stored).toEqual([[604, INDOPAK, mockJust.results]]);
    const [, line] = mockSkia.built;
    expect(line.texts).toEqual([RLO, ...LINE]);
    for (const style of line.styles) {
      expect(style.fontFamilies).toEqual([INDOPAK]);
    }
  });

  it('keeps the Uthmani face while the pages are served the Uthmani text', () => {
    // As while the IndoPak words load: the face follows the text served.
    mockSettings.mushafRenderer = 'dk_indopak';
    setStockDrawingSupported(true);

    renderIcon();

    expect(mockJust.asks.map(ask => ask.fontFamily)).toEqual([V2]);
  });
});

describe('the page icon before the fonts are there', () => {
  it('asks for no layout and draws nothing', () => {
    setStockDrawingSupported(true);
    mockFonts.current = null;
    const tree = renderIcon();

    expect(mockJust.asks).toEqual([]);
    expect(mockLayouts.stored).toEqual([]);
    expect(named(tree, 'Canvas')).toHaveLength(0);
    expect(mockSkia.built).toHaveLength(0);
  });
});
