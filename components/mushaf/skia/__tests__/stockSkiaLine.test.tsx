// @ai-generated
/**
 * A line of the stock layout as SkiaLine draws it (dkStockLayout.ts,
 * stockLine.ts): one paragraph of the stock text after the override, built
 * once and laid out in a whole width, placed in the middle of the page, and
 * narrowed sideways where it is drawn when its text is wider than its line.
 * Its highlights, and what it registers for the hit test, follow the drawn
 * line. Every other family, and every family while the switch is off, is
 * drawn as before.
 *
 * Skia's ParagraphBuilder is a recorder that lays a line out right to left
 * here. A character is half its font size wide (10 px at 20), a space a tenth
 * of its size plus its block's `wordSpacing`, the override nothing; a line
 * loses `mockSkia.shapingLoss` px to shaping. The first character ends where
 * the layout width ends, and a range's rects are the boxes of its characters
 * there, from y 2 to y 42.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

interface MockStyle {
  color?: unknown;
  fontFamilies?: string[];
  fontSize?: number;
  fontFeatures?: {name: string; value: number}[];
  wordSpacing?: number;
}
interface MockPaint {
  color?: unknown;
  style?: number;
  strokeWidth?: number;
}
interface MockRect {
  x: number;
  y: number;
  width: number;
  height: number;
}
interface MockBlock {
  text: string;
  style: MockStyle;
  /** The paint the block's style was pushed with: a stroked block. */
  stroke?: MockPaint;
}
interface MockParagraph {
  getLongestLine: () => number;
}
interface MockBuilt {
  paragraphStyle: unknown;
  fontMgr: unknown;
  blocks: MockBlock[];
  layouts: number[];
  disposed: boolean;
  paragraph: MockParagraph;
}
interface MockLine {
  text: string;
  type?: 'ayah' | 'surah_name' | 'basmallah';
  centred?: boolean;
}

// Shared with the mock factories below (read lazily, after module init).
const mockSkia = {
  built: [] as MockBuilt[],
  /** Px a text stack's shaping takes off a line's width. */
  shapingLoss: 0,
};
const mockData = {
  pages: new Map<number, MockLine[]>(),
  /** The data service's servedLineLayout: unset reads as the 1421H lines. */
  lineLayout: undefined as MushafLineLayout | undefined,
};

jest.mock('@shopify/react-native-skia', () => {
  const advanceOf = (block: MockBlock) => {
    const size = block.style.fontSize ?? 0;
    if (block.text === '\u202e') return 0;
    if (block.text === ' ') return size / 10 + (block.style.wordSpacing ?? 0);
    return size / 2;
  };
  const makeBuilder = (paragraphStyle: unknown, fontMgr: unknown) => {
    const open: {style: MockStyle; stroke?: MockPaint}[] = [];
    const blocks: MockBlock[] = [];
    const builder = {
      pushStyle(style: MockStyle, paint?: {state: MockPaint}) {
        open.push({style, stroke: paint?.state});
        return builder;
      },
      pop() {
        open.pop();
        return builder;
      },
      addText(text: string) {
        const top = open[open.length - 1];
        for (const char of text) {
          blocks.push({text: char, style: top.style, stroke: top.stroke});
        }
        return builder;
      },
      build() {
        let width = -mockSkia.shapingLoss;
        for (const block of blocks) width += advanceOf(block);
        let layoutWidth = 0;
        const record: MockBuilt = {
          paragraphStyle,
          fontMgr,
          blocks,
          layouts: [],
          disposed: false,
          paragraph: {getLongestLine: () => width},
        };
        record.paragraph = {
          layout: (laidOutIn: number) => {
            record.layouts.push(laidOutIn);
            layoutWidth = laidOutIn;
          },
          getLongestLine: () => width,
          getHeight: () => 53,
          getRectsForRange: (start: number, end: number) => {
            const rects: MockRect[] = [];
            let right = layoutWidth;
            blocks.forEach((block, index) => {
              const advance = advanceOf(block);
              if (index >= start && index < end && advance > 0) {
                rects.push({
                  x: right - advance,
                  y: 2,
                  width: advance,
                  height: 40,
                });
              }
              right -= advance;
            });
            return rects;
          },
          dispose: () => {
            record.disposed = true;
          },
        } as MockParagraph;
        mockSkia.built.push(record);
        return record.paragraph;
      },
    };
    return builder;
  };
  return {
    Paragraph: 'Paragraph',
    Group: 'Group',
    RoundedRect: 'RoundedRect',
    Line: 'Line',
    DashPathEffect: 'DashPathEffect',
    vec: (x: number, y: number) => ({x, y}),
    Skia: {
      Color: (c: string) => c,
      Paint: () => {
        const state: MockPaint = {};
        return {
          state,
          setAntiAlias: () => undefined,
          setColor: (value: unknown) => {
            state.color = value;
          },
          setStyle: (value: number) => {
            state.style = value;
          },
          setStrokeWidth: (value: number) => {
            state.strokeWidth = value;
          },
          setStrokeCap: () => undefined,
          setStrokeJoin: () => undefined,
        };
      },
      ParagraphBuilder: {
        Make: (style: unknown, fontMgr: unknown) => makeBuilder(style, fontMgr),
      },
    },
    TextHeightBehavior: {DisableAll: 3},
    TextDirection: {RTL: 0, LTR: 1},
    PaintStyle: {Fill: 0, Stroke: 1},
    StrokeCap: {Butt: 0, Round: 1, Square: 2},
    StrokeJoin: {Bevel: 0, Miter: 1, Round: 2},
  };
});

// The line-fit store of services/mushaf/lineFitCache.ts, counting each fit
// read: a stock line has no fit.
const mockStore = {data: new Map<string, unknown>(), fitReads: 0};
jest.mock('react-native-mmkv', () => ({
  createMMKV: () => ({
    get length() {
      return mockStore.data.size;
    },
    getString: (key: string) => {
      if (key !== '#version') mockStore.fitReads += 1;
      const value = mockStore.data.get(key);
      return typeof value === 'string' ? value : undefined;
    },
    set: (key: string, value: unknown) => {
      mockStore.data.set(key, value);
    },
    clearAll: () => {
      mockStore.data.clear();
    },
  }),
}));
jest.mock('expo-updates', () => ({
  __esModule: true,
  updateId: 'aaaaaaaa-0000-4000-8000-000000000000',
}));

// The text service is the real one, on pages given as their lines here.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getPageLines: (page: number) =>
      (mockData.pages.get(page) ?? []).map((line, index) => ({
        page_number: page,
        line_number: index + 1,
        line_type: line.type ?? 'ayah',
        is_centered: line.centred ? 1 : 0,
        first_word_id: 1,
        last_word_id: 1,
        surah_number: '',
        text: line.text,
      })),
    getLineText: (line: {text: string}) => line.text,
    get servedLineLayout() {
      return mockData.lineLayout;
    },
  },
}));

import SkiaLine from '../SkiaLine';
import {tajweedColors} from '@/constants/tajweedColors';
import {clearLineFits, openLineFitCache} from '@/services/mushaf/lineFitCache';
import {RLO, setStockDrawingSupported} from '@/services/mushaf/dkStockLayout';
import {getArabicTextWeightStrokeWidth} from '@/utils/skiaTextWeight';
import type {MushafLineLayout} from '@/services/mushaf/mushafLineLayout';
import type {ParagraphHitInfo} from '../stockLine';

const V1 = 'DigitalKhattV1';
const V2 = 'DigitalKhattV2';
const FONT_MGR = {fonts: 'loaded'} as never;
/** ARABIC START OF RUB EL HIZB. */
const MARK = '۞';

// Four words, the third a verse number. 11 characters and 3 spaces: 116 px
// at 20 px with the font's own spaces. Its second word starts 32 px from the
// line's right end (a word and a space) and ends 62 px from it.
const LINE = 'ابت جحخ ۝١ دذر';
// The mark joined to the word it opens, as the words data has it. The stock
// text has a space after the mark: 5 characters and 2 spaces, 54 px. From the
// line's right end: the mark to 10 px, the space set after it to 12, the word
// the mark opens to 32, a space to 34, the last word to 54.
const MARKED = `${MARK}بت ثج`;
// Seven characters and a space.
const BASMALA = 'بسم ٱلله';

const TEXT_LINE = 0;
const MARKED_LINE = 1;
const BASMALA_LINE = 2;
const CENTRED_LINE = 3;
mockData.pages.set(6, [
  {text: LINE},
  {text: MARKED},
  {text: BASMALA, type: 'basmallah'},
  // A line the layout centres, on a page the width table does not name.
  {text: LINE, centred: true},
]);
mockData.pages.set(2, [
  {text: 'سورة', type: 'surah_name'},
  {text: BASMALA, type: 'basmallah'},
]);

type Features = Map<number, {name: string; value: number}[]>;
const NO_FEATURES: Features = new Map();
/** The font's own spaces, at the width of the text. */
const PLAIN = {
  fontFeatures: NO_FEATURES,
  simpleSpacing: 100,
  ayaSpacing: 100,
  fontSizeRatio: 1,
  xScale: 1,
};
/** A space between words half as wide again; one beside a verse number three
 *  times as wide. */
const WIDENED = {...PLAIN, simpleSpacing: 150, ayaSpacing: 300};
/** A text wider than its line by a quarter. */
const NARROWED = {...PLAIN, xScale: 0.8};

// Twice this page is 272.4 px, and its text column is 116.2 px (the margins
// are 10 px): LINE at its own width fits it within the fit pass's tolerance.
const PAGE_WIDTH = 136.2;
const baseProps = {
  pageNumber: 6,
  lineIndex: TEXT_LINE,
  fontMgr: FONT_MGR,
  justResult: PLAIN,
  pageWidth: PAGE_WIDTH,
  fontSize: 20,
  margin: 10,
  yPos: 100,
  textColor: '#000000',
  fontFamily: V2,
};

function renderLine(
  extra: Partial<React.ComponentProps<typeof SkiaLine>> = {},
) {
  const rendered: {tree?: TestRenderer.ReactTestRenderer} = {};
  act(() => {
    rendered.tree = TestRenderer.create(<SkiaLine {...baseProps} {...extra} />);
  });
  if (!rendered.tree) throw new Error('SkiaLine did not render');
  return rendered.tree;
}

const named = (tree: TestRenderer.ReactTestRenderer, type: string) =>
  tree.root.findAll(n => (n.type as unknown) === type);

const lastBuilt = () => mockSkia.built[mockSkia.built.length - 1];
const textOf = (built: MockBuilt) => built.blocks.map(block => block.text);

interface Drawn {
  paragraph: MockParagraph;
  /** Canvas x of the paragraph's own x 0. */
  x: number;
  /** Canvas px per px of the paragraph, sideways. */
  scale: number;
  y: number;
  /** The width the paragraph is drawn in. */
  width: number;
}

/** Where each paragraph of a line is drawn, in drawing order. */
function drawnParagraphs(tree: TestRenderer.ReactTestRenderer): Drawn[] {
  return named(tree, 'Paragraph').map(node => {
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
    return {
      paragraph: node.props.paragraph,
      x,
      scale,
      y: node.props.y,
      width: node.props.width,
    };
  });
}

/** Canvas x of the two ends of a drawn line: its text ends where the width
 *  it is drawn in ends, and runs left from there. */
function endsOf(drawn: Drawn): {left: number; right: number} {
  const right = drawn.x + drawn.width * drawn.scale;
  return {
    left: right - drawn.paragraph.getLongestLine() * drawn.scale,
    right,
  };
}

/** A line as far from the left edge of the page as from the right. */
function expectInTheMiddle(drawn: Drawn, drawnWidth: number): void {
  const {left, right} = endsOf(drawn);
  expect(right - left).toBeCloseTo(drawnWidth, 9);
  expect(left).toBeCloseTo(PAGE_WIDTH - right, 9);
}

beforeAll(() => {
  // The store is on in release and preview builds only.
  const devFlag = globalThis as unknown as {__DEV__: boolean};
  const devAtStart = devFlag.__DEV__;
  devFlag.__DEV__ = false;
  openLineFitCache();
  devFlag.__DEV__ = devAtStart;
});

beforeEach(() => {
  clearLineFits();
  mockStore.data.clear();
  mockStore.fitReads = 0;
  mockSkia.built = [];
  mockSkia.shapingLoss = 0;
});

// The switch is shared by every test of this file, and so are the lines the
// pages are set on.
afterEach(() => {
  setStockDrawingSupported(false);
  mockData.lineLayout = undefined;
});

describe('a line of the stock layout', () => {
  beforeEach(() => {
    setStockDrawingSupported(true);
  });

  it('is one paragraph: the override, then its text', () => {
    renderLine();

    expect(mockSkia.built).toHaveLength(1);
    const [built] = mockSkia.built;
    expect(textOf(built)).toEqual([RLO, ...LINE]);
    for (const block of built.blocks) {
      expect(block.style.fontSize).toBe(20);
      expect(block.style.fontFamilies).toEqual([V2]);
      expect(block.style.fontFeatures).toBeUndefined();
      expect(block.stroke).toBeUndefined();
    }
    expect(built.fontMgr).toBe(FONT_MGR);
    // Right to left, the line box pinned at the text size.
    expect(built.paragraphStyle).toMatchObject({
      textDirection: 0,
      textHeightBehavior: 3,
      strutStyle: {
        strutEnabled: true,
        forceStrutHeight: true,
        fontFamilies: [V2],
        fontSize: 20,
      },
    });
  });

  it('has the space the stock text sets after a rub el hizb mark', () => {
    renderLine({lineIndex: MARKED_LINE});

    expect(textOf(lastBuilt())).toEqual([
      RLO,
      MARK,
      ' ',
      'ب',
      'ت',
      ' ',
      'ث',
      'ج',
    ]);
  });

  it('gives its gaps their justified widths and its letters their lengthening', () => {
    // The font's space is 2 px at 20 px. 150 units is 3 px, and 300 units,
    // on each side of the verse number, 6 px: 110 + 3 + 6 + 6.
    renderLine({
      justResult: {
        ...WIDENED,
        fontFeatures: new Map([[1, [{name: 'cv01', value: 3}]]]),
      },
    });

    const built = lastBuilt();
    expect(built.paragraph.getLongestLine()).toBeCloseTo(125, 9);
    for (const block of built.blocks) expect(block.style.fontSize).toBe(20);
    // The second character of the line: the third of the paragraph.
    expect(
      built.blocks.map(block => block.style.fontFeatures !== undefined),
    ).toEqual(built.blocks.map((_block, index) => index === 2));
    expect(built.blocks[2].style.fontFeatures).toEqual([
      {name: 'cv01', value: 3},
    ]);
  });

  it('is built once whatever width it comes to, and keeps no fit', () => {
    // 4 px short of its width: the older layout fits such a line again.
    mockSkia.shapingLoss = 4;
    const tree = renderLine();

    expect(mockSkia.built).toHaveLength(1);
    expect(mockSkia.built[0].disposed).toBe(false);
    expect(mockStore.fitReads).toBe(0);
    expect(mockStore.data.size).toBe(0);

    // Another colour: one more paragraph.
    act(() => {
      tree.update(<SkiaLine {...baseProps} textColor="#111111" />);
    });
    expect(mockSkia.built).toHaveLength(2);
    expect(mockStore.fitReads).toBe(0);
    expect(mockStore.data.size).toBe(0);
  });

  it('is laid out in a whole width, and drawn in that width', () => {
    const tree = renderLine();

    // Twice the page is 272.4 px.
    expect(lastBuilt().layouts).toEqual([273]);
    expect(drawnParagraphs(tree).map(drawn => drawn.width)).toEqual([273]);
  });

  it.each([
    ['at the width of its text', PLAIN, 0, 116],
    ['with its gaps widened', WIDENED, 0, 125],
    ['when shaping takes 4 px of its width', PLAIN, 4, 112],
  ])(
    'sits in the middle of the page %s',
    (_what, justResult, shapingLoss, width) => {
      mockSkia.shapingLoss = shapingLoss;
      const tree = renderLine({justResult});

      const drawn = drawnParagraphs(tree);
      expect(drawn).toHaveLength(1);
      expect(drawn[0].scale).toBe(1);
      expect(drawn[0].y).toBe(100);
      expectInTheMiddle(drawn[0], width);
    },
  );

  it('draws a text wider than its line narrowed sideways, in the middle of the page', () => {
    const tree = renderLine({justResult: NARROWED});

    // Its letters keep their size: the 116 px of its text are drawn in 92.8.
    expect(mockSkia.built).toHaveLength(1);
    for (const block of lastBuilt().blocks) {
      expect(block.style.fontSize).toBe(20);
    }
    const [paragraph] = named(tree, 'Paragraph');
    expect(paragraph.props.x).toBe(0);
    expect(paragraph.props.y).toBe(100);
    expect(paragraph.parent?.props.transform).toEqual([
      {translateX: expect.any(Number)},
      {scaleX: 0.8},
    ]);
    const [drawn] = drawnParagraphs(tree);
    expect(drawn.scale).toBe(0.8);
    expectInTheMiddle(drawn, 92.8);
  });

  it.each([
    ['at the width of its text', PLAIN],
    ['narrowed', NARROWED],
  ])(
    'registers its paragraph for the hit test where it is drawn, %s',
    (_what, justResult) => {
      const ready = jest.fn();
      const tree = renderLine({
        lineIndex: MARKED_LINE,
        justResult,
        onParagraphReady: ready,
      });

      expect(ready).toHaveBeenCalledTimes(1);
      const [lineIndex, paragraph, xPos, hit] = ready.mock.calls[0] as [
        number,
        unknown,
        number,
        ParagraphHitInfo,
      ];
      const [drawn] = drawnParagraphs(tree);
      expect(lineIndex).toBe(MARKED_LINE);
      expect(paragraph).toBe(lastBuilt().paragraph);
      expect(paragraph).toBe(drawn.paragraph);
      expect(xPos).toBeCloseTo(drawn.x, 9);
      expect(hit.xScale).toBe(drawn.scale);
      expect(hit.xScale).toBe(justResult.xScale);
    },
  );

  it('reads an index of its paragraph in the line text', () => {
    const ready = jest.fn();
    renderLine({lineIndex: MARKED_LINE, onParagraphReady: ready});

    const hit = ready.mock.calls[0][3] as ParagraphHitInfo;
    const paragraphText = textOf(lastBuilt());
    // The override reads as the first character of the line, and the space
    // set after the mark as the mark: both lie in the mark's word.
    expect(paragraphText.map((_char, index) => hit.charIndexOf(index))).toEqual(
      [0, 0, 0, 1, 2, 3, 4, 5],
    );
    paragraphText.forEach((char, index) => {
      if (index > 0 && index !== 2) {
        expect(MARKED.charAt(hit.charIndexOf(index))).toBe(char);
      }
    });
  });

  it('colours a character by its index in the line text', () => {
    renderLine({
      lineIndex: MARKED_LINE,
      // The first letter after the mark has a colour of its own and a rule;
      // the next has a rule; the last has a rule without a colour.
      charToColor: new Map([[1, '#ff0000']]),
      charToRule: new Map([
        [1, 'qalaqah'],
        [2, 'ghunnah'],
        [5, 'no-such-rule'],
      ]),
    });

    const ink = '#000000';
    expect(lastBuilt().blocks.map(block => block.style.color)).toEqual([
      ink,
      ink,
      ink,
      '#ff0000',
      tajweedColors.ghunnah,
      ink,
      ink,
      ink,
    ]);
  });

  it('draws a stroked copy under the text for a heavier weight', () => {
    const tree = renderLine({justResult: NARROWED, arabicTextWeight: 'bold'});

    expect(mockSkia.built).toHaveLength(2);
    const [fill, stroke] = mockSkia.built;
    expect(textOf(stroke)).toEqual(textOf(fill));
    for (const block of fill.blocks) expect(block.stroke).toBeUndefined();
    // As wide as the weight asks at the letters' size.
    const strokeWidth = getArabicTextWeightStrokeWidth('bold', 20);
    expect(strokeWidth).toBeGreaterThan(0);
    for (const block of stroke.blocks) {
      expect(block.stroke).toMatchObject({strokeWidth, color: '#000000'});
    }
    // The stroked copy first, both where the line is.
    const drawn = drawnParagraphs(tree);
    expect(drawn.map(each => each.paragraph)).toEqual([
      stroke.paragraph,
      fill.paragraph,
    ]);
    expect(drawn[0]).toMatchObject({x: drawn[1].x, scale: 0.8, y: 100});
    expectInTheMiddle(drawn[1], 92.8);
  });

  it('sets a basmala in the form the font has for it, smaller, on the line box of the text', () => {
    const tree = renderLine({
      lineIndex: BASMALA_LINE,
      lineHeight: 61,
      arabicTextWeight: 'bold',
    });

    const [fill, stroke] = mockSkia.built;
    expect(textOf(fill)).toEqual([RLO, ...BASMALA]);
    for (const block of fill.blocks) {
      expect(block.style.fontSize).toBe(18);
      expect(block.style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
    }
    expect(fill.paragraphStyle).toMatchObject({strutStyle: {fontSize: 20}});
    // The weight's stroke follows the letters' size, not the text's.
    expect(stroke.blocks[1].stroke?.strokeWidth).toBe(
      getArabicTextWeightStrokeWidth('bold', 18),
    );
    expect(getArabicTextWeightStrokeWidth('bold', 18)).not.toBe(
      getArabicTextWeightStrokeWidth('bold', 20),
    );

    // At the top of its slot, like a line of text in its place (the older
    // layout centres its smaller box in the slot), and in the middle of the
    // page at its own width: 7 characters at 9 px and a space of 1.8.
    const drawn = drawnParagraphs(tree);
    expect(drawn.map(each => each.y)).toEqual([100, 100]);
    expectInTheMiddle(drawn[1], 64.8);
  });

  it('sets the basmala of page 2 the same way', () => {
    renderLine({pageNumber: 2, lineIndex: 1});

    for (const block of lastBuilt().blocks) {
      expect(block.style.fontSize).toBe(18);
      expect(block.style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
    }
  });

  it("sets a basmala its line layout gives a width of its own as text, at the text's size: page 2's on IndoPak's own lines", () => {
    // 2:2 is 0.56 of the line there (INDOPAK_LINE_WIDTHS), and is justified
    // as text on that width: it is drawn as the text it was justified as.
    mockData.lineLayout = 'indopak';
    renderLine({pageNumber: 2, lineIndex: 1});

    expect(textOf(lastBuilt())).toEqual([RLO, ...BASMALA]);
    for (const block of lastBuilt().blocks) {
      expect(block.style.fontSize).toBe(20);
      expect(block.style.fontFeatures).toBeUndefined();
    }
  });

  it('draws a centred line without a width of its own at the width of its text', () => {
    const tree = renderLine({
      lineIndex: CENTRED_LINE,
      justResult: {
        ...WIDENED,
        fontFeatures: new Map([[1, [{name: 'cv01', value: 5}]]]),
      },
    });

    expect(mockSkia.built).toHaveLength(1);
    for (const block of lastBuilt().blocks) {
      expect(block.style.fontFeatures).toBeUndefined();
      expect(block.style.wordSpacing).toBeUndefined();
    }
    expectInTheMiddle(drawnParagraphs(tree)[0], 116);
  });

  describe('its highlights', () => {
    it.each([
      ['at the width of its text', PLAIN],
      ['narrowed', NARROWED],
    ])('a band lies on its words where they are drawn, %s', (_what, just) => {
      const tree = renderLine({
        justResult: just,
        backgroundHighlights: [{start: 4, end: 6, color: 'tint'}],
      });

      const rects = named(tree, 'RoundedRect');
      expect(rects).toHaveLength(1);
      const {right} = endsOf(drawnParagraphs(tree)[0]);
      // The second word: from 32 to 62 px of the text from its right end.
      expect(rects[0].props.x).toBeCloseTo(right - 62 * just.xScale, 9);
      expect(rects[0].props.width).toBeCloseTo(30 * just.xScale, 9);
      expect(rects[0].props.y).toBeCloseTo(102, 9);
      expect(rects[0].props.height).toBeCloseTo(40, 9);
      expect(rects[0].props.color).toBe('tint');
    });

    it.each([
      // start and end in the line text; px of the stock text from the right
      // end of the line: where the band starts and where it ends.
      ['the word a mark opens, without the mark', 1, 2, 12, 32],
      ['the word after it', 4, 5, 34, 54],
      ['a mark with the word it opens', 0, 2, 0, 32],
    ])(
      'on a line with a rub el hizb mark, a band lies on %s',
      (_what, start, end, near, far) => {
        for (const xScale of [1, 0.8]) {
          const tree = renderLine({
            lineIndex: MARKED_LINE,
            justResult: {...PLAIN, xScale},
            backgroundHighlights: [{start, end, color: 'tint'}],
          });

          const rects = named(tree, 'RoundedRect');
          expect(rects).toHaveLength(1);
          const {right} = endsOf(drawnParagraphs(tree)[0]);
          expect(rects[0].props.x).toBeCloseTo(right - far * xScale, 9);
          expect(rects[0].props.width).toBeCloseTo((far - near) * xScale, 9);
        }
      },
    );

    it('a dotted underline runs under its words where they are drawn', () => {
      const tree = renderLine({
        justResult: NARROWED,
        backgroundHighlights: [
          {start: 4, end: 6, color: 'ink', style: 'underline'},
        ],
      });

      expect(named(tree, 'RoundedRect')).toHaveLength(0);
      const lines = named(tree, 'Line');
      expect(lines).toHaveLength(1);
      const {right} = endsOf(drawnParagraphs(tree)[0]);
      // The second word is drawn from 49.6 to 25.6 px left of the line's
      // right end; the dots stay inside it by the same inset at both ends.
      const wordLeft = right - 62 * 0.8;
      const wordRight = right - 32 * 0.8;
      const inset = lines[0].props.p1.x - wordLeft;
      expect(inset).toBeGreaterThan(0);
      expect(inset).toBeLessThan(3);
      expect(lines[0].props.p2.x).toBeCloseTo(wordRight - inset, 9);
    });

    it.each([
      // The word the caret is for, and px of the stock text from the right
      // end of the line to the middle of the gap before that word.
      ['a word', 4, 5, 33],
      ['the word a mark opens, in the gap set after the mark', 1, 2, 11],
    ])(
      'a caret sits in the gap before %s where the line is drawn',
      (_what, start, end, gapMiddle) => {
        for (const xScale of [1, 0.8]) {
          const tree = renderLine({
            lineIndex: MARKED_LINE,
            justResult: {...PLAIN, xScale},
            backgroundHighlights: [
              {start, end, color: '#D32F2F', style: 'caret'},
            ],
          });

          const lines = named(tree, 'Line');
          expect(lines).toHaveLength(2);
          const {right} = endsOf(drawnParagraphs(tree)[0]);
          for (const line of lines) {
            expect(line.props.p1.x).toBeCloseTo(right - gapMiddle * xScale, 9);
          }
        }
      },
    );
  });
});

describe.each([
  ['another family while the switch is on', V1, true],
  ['the family of the stock layout while the switch is off', V2, false],
])('the older layout, as it was: %s', (_what, fontFamily, supported) => {
  beforeEach(() => {
    setStockDrawingSupported(supported);
  });

  it('draws the line text as it is, from the margin, and registers no hit info', () => {
    const ready = jest.fn();
    const tree = renderLine({fontFamily, onParagraphReady: ready});

    expect(mockSkia.built).toHaveLength(1);
    const [built] = mockSkia.built;
    expect(textOf(built).join('')).toBe(LINE);
    // Twice the page, as it is.
    expect(built.layouts).toEqual([2 * PAGE_WIDTH]);
    const drawn = drawnParagraphs(tree);
    expect(drawn).toHaveLength(1);
    expect(drawn[0]).toMatchObject({scale: 1, width: 2 * PAGE_WIDTH, y: 100});
    expect(endsOf(drawn[0]).right).toBeCloseTo(PAGE_WIDTH - 10, 9);

    expect(ready).toHaveBeenCalledTimes(1);
    const [lineIndex, paragraph, xPos, hit] = ready.mock.calls[0];
    expect(lineIndex).toBe(TEXT_LINE);
    expect(paragraph).toBe(built.paragraph);
    expect(xPos).toBe(drawn[0].x);
    expect(hit).toBeUndefined();
  });

  it('fits a line again when its drawn width misses its width, and keeps the fit', () => {
    mockSkia.shapingLoss = 4;
    renderLine({fontFamily});

    expect(mockSkia.built).toHaveLength(2);
    expect(mockSkia.built[0].disposed).toBe(true);
    expect(mockStore.data.size).toBeGreaterThan(0);
  });

  it('takes a highlight in the indexes of the line text', () => {
    const tree = renderLine({
      fontFamily,
      lineIndex: MARKED_LINE,
      backgroundHighlights: [{start: 1, end: 2, color: 'tint'}],
    });

    // No space after the mark here: the word it opens starts 10 px from the
    // right end of the line.
    expect(textOf(lastBuilt()).join('')).toBe(MARKED);
    const rects = named(tree, 'RoundedRect');
    expect(rects).toHaveLength(1);
    const {right} = endsOf(drawnParagraphs(tree)[0]);
    const size = lastBuilt().blocks[1].style.fontSize ?? 0;
    expect(rects[0].props.x).toBeCloseTo(right - (3 * size) / 2, 9);
    expect(rects[0].props.width).toBeCloseTo(size, 9);
  });

  it('centres a basmala in its slot, at the size of the text', () => {
    const tree = renderLine({
      fontFamily,
      lineIndex: BASMALA_LINE,
      lineHeight: 61,
    });

    expect(mockSkia.built).toHaveLength(1);
    expect(textOf(lastBuilt()).join('')).toBe(BASMALA);
    for (const block of lastBuilt().blocks) {
      expect(block.style.fontSize).toBe(20);
      expect(block.style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
    }
    // The paragraph is 53 px high in a slot of 61.
    expect(drawnParagraphs(tree)[0].y).toBe(104);
  });

  it('sets the basmala of page 2 as text', () => {
    renderLine({fontFamily, pageNumber: 2, lineIndex: 1});

    for (const block of lastBuilt().blocks) {
      expect(block.style.fontFeatures).toBeUndefined();
    }
  });
});
