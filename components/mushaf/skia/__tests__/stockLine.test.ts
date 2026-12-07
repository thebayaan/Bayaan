// @ai-generated
/**
 * The paragraph of a line of the stock layout (stockLine.ts): what it is
 * built from, where it is placed on the page, and how its indexes map to the
 * line text.
 *
 * Skia's ParagraphBuilder is a recorder here: a paragraph keeps the blocks it
 * was built from (the text, its style, and the paint the style was pushed
 * with) and the widths it was laid out in.
 */

interface MockStyle {
  color?: unknown;
  fontFamilies?: string[];
  fontSize?: number;
  fontFeatures?: {name: string; value: number}[];
  wordSpacing?: number;
}
interface MockPaint {
  antiAlias?: boolean;
  color?: unknown;
  style?: number;
  strokeWidth?: number;
  strokeCap?: number;
  strokeJoin?: number;
}
interface MockBlock {
  text: string;
  style: MockStyle;
  paint?: MockPaint;
}
interface MockBuilt {
  paragraphStyle: unknown;
  fontMgr: unknown;
  blocks: MockBlock[];
  /** How many arguments each pushStyle took. */
  pushArgs: number[];
  /** Styles still pushed when the paragraph was built. */
  unpopped: number;
  layouts: number[];
  paragraph: unknown;
}

// Shared with the mock factory below (read lazily, after module init).
const mockSkia = {
  built: [] as MockBuilt[],
  paints: 0,
};

jest.mock('@shopify/react-native-skia', () => {
  const makeBuilder = (paragraphStyle: unknown, fontMgr: unknown) => {
    const open: {style: MockStyle; paint?: MockPaint}[] = [];
    const record: MockBuilt = {
      paragraphStyle,
      fontMgr,
      blocks: [],
      pushArgs: [],
      unpopped: 0,
      layouts: [],
      paragraph: null,
    };
    const builder = {
      pushStyle(...args: [MockStyle, {state: MockPaint}?]) {
        record.pushArgs.push(args.length);
        open.push({style: args[0], paint: args[1]?.state});
        return builder;
      },
      pop() {
        open.pop();
        return builder;
      },
      addText(text: string) {
        const top = open[open.length - 1];
        record.blocks.push({text, style: top.style, paint: top.paint});
        return builder;
      },
      build() {
        record.unpopped = open.length;
        record.paragraph = {
          layout: (width: number) => {
            record.layouts.push(width);
          },
          getLongestLine: () => 0,
          dispose: () => undefined,
        };
        mockSkia.built.push(record);
        return record.paragraph;
      },
    };
    return builder;
  };
  return {
    Skia: {
      Paint: () => {
        mockSkia.paints += 1;
        const state: MockPaint = {};
        return {
          state,
          setAntiAlias: (value: boolean) => {
            state.antiAlias = value;
          },
          setColor: (value: unknown) => {
            state.color = value;
          },
          setStyle: (value: number) => {
            state.style = value;
          },
          setStrokeWidth: (value: number) => {
            state.strokeWidth = value;
          },
          setStrokeCap: (value: number) => {
            state.strokeCap = value;
          },
          setStrokeJoin: (value: number) => {
            state.strokeJoin = value;
          },
        };
      },
      ParagraphBuilder: {
        Make: (style: unknown, fontMgr: unknown) => makeBuilder(style, fontMgr),
      },
    },
    TextDirection: {RTL: 0, LTR: 1},
    TextHeightBehavior: {DisableAll: 3},
    PaintStyle: {Fill: 0, Stroke: 1},
    StrokeCap: {Butt: 0, Round: 1, Square: 2},
    StrokeJoin: {Bevel: 0, Miter: 1, Round: 2},
  };
});

// QuranTextService loads the data service; a line is given as its text here.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {},
}));

import {quranTextService} from '@/services/mushaf/QuranTextService';
import {RLO} from '@/services/mushaf/dkStockLayout';
import {
  buildStockParagraph,
  stockFirstWordRange,
  stockLayoutWidth,
  stockLineSetting,
  stockLineX,
  stockParagraphIndex,
  stockSourceIndex,
  type StockParagraphOptions,
} from '../stockLine';

const V2 = 'DigitalKhattV2';
const FONT_MGR = {fonts: 'loaded'} as never;
// Colours as Skia makes them: four numbers, made anew each time one is asked
// for.
const INK = Float32Array.of(0, 0, 0, 1);
const RED = Float32Array.of(1, 0, 0, 1);
const BLUE = Float32Array.of(0, 0, 1, 1);
/** ARABIC START OF RUB EL HIZB. */
const MARK = '۞';

// Four words, the third a verse number: a space between words (at 3), then
// one on each side of the number (at 7 and 10).
const LINE = 'ابت جحخ ۝١ دذر';
// The mark joined to the word it opens, as the words data has it. Its stock
// text has a space after the mark.
const MARKED = `${MARK}بت ثج`;
const MARKED_STOCK = `${MARK} بت ثج`;
// Two marks: at the start and in the line.
const TWO_MARKS = `${MARK}بت ثج ${MARK}حخ دذ`;

const NO_FEATURES = new Map<number, {name: string; value: number}[]>();
const PLAIN = {fontFeatures: NO_FEATURES, simpleSpacing: 100, ayaSpacing: 100};

function build(
  lineText: string,
  options: Partial<Omit<StockParagraphOptions, 'line'>> = {},
) {
  const paragraph = buildStockParagraph({
    line: quranTextService.stockLineOf(lineText),
    justification: PLAIN,
    fontMgr: FONT_MGR,
    fontFamily: V2,
    fontSize: 40,
    color: INK,
    layoutWidth: 768,
    ...options,
  });
  const built = mockSkia.built[mockSkia.built.length - 1];
  return {paragraph, built, blocks: built.blocks};
}

const textOf = (blocks: MockBlock[]) => blocks.map(block => block.text);
const spacingOf = (blocks: MockBlock[]) =>
  blocks.map(block => block.style.wordSpacing);

beforeEach(() => {
  mockSkia.built = [];
  mockSkia.paints = 0;
});

describe('the indexes of a stock paragraph', () => {
  // A stock paragraph holds the override, then the stock text.
  const paragraphTextOf = (lineText: string) =>
    RLO + quranTextService.stockLineOf(lineText).text;

  it.each([LINE, MARKED, TWO_MARKS, `بت ${MARK}ثج`])(
    'finds each character of the line text %p in its paragraph',
    lineText => {
      const line = quranTextService.stockLineOf(lineText);
      const paragraphText = paragraphTextOf(lineText);
      for (let index = 0; index < lineText.length; index++) {
        expect(paragraphText.charAt(stockParagraphIndex(line, index))).toBe(
          lineText.charAt(index),
        );
      }
    },
  );

  it.each([LINE, MARKED, TWO_MARKS, `بت ${MARK}ثج`])(
    'reads each character of the paragraph of %p back in the line text',
    lineText => {
      const line = quranTextService.stockLineOf(lineText);
      const paragraphText = paragraphTextOf(lineText);
      // From 1: the override is no character of the line.
      for (let index = 1; index < paragraphText.length; index++) {
        const sourceIndex = stockSourceIndex(line, index);
        if (line.insertedSpaces.includes(index - 1)) {
          // The space set after a mark belongs to the mark's word.
          expect(lineText.charAt(sourceIndex)).toBe(MARK);
          expect(sourceIndex).toBe(stockSourceIndex(line, index - 1));
        } else {
          expect(lineText.charAt(sourceIndex)).toBe(
            paragraphText.charAt(index),
          );
          expect(stockParagraphIndex(line, sourceIndex)).toBe(index);
        }
      }
    },
  );

  it('shifts by the override alone on a line without a mark', () => {
    const line = quranTextService.stockLineOf(LINE);
    expect(stockParagraphIndex(line, 0)).toBe(1);
    expect(stockParagraphIndex(line, 13)).toBe(14);
    expect(stockSourceIndex(line, 1)).toBe(0);
    expect(stockSourceIndex(line, 14)).toBe(13);
  });

  it('shifts by one more after each mark that got a space', () => {
    const line = quranTextService.stockLineOf(TWO_MARKS);
    // In the line text: the first mark at 0, the second at 7.
    expect(TWO_MARKS.charAt(7)).toBe(MARK);
    expect([0, 1, 7, 8].map(index => stockParagraphIndex(line, index))).toEqual(
      [1, 3, 9, 11],
    );
    expect([1, 2, 3, 9, 10, 11].map(i => stockSourceIndex(line, i))).toEqual([
      0, 0, 1, 7, 7, 8,
    ]);
  });

  it('reads the override, and an index before it, as the start of the line', () => {
    for (const lineText of [LINE, MARKED]) {
      const line = quranTextService.stockLineOf(lineText);
      expect(stockSourceIndex(line, 0)).toBe(0);
      expect(stockSourceIndex(line, -1)).toBe(0);
      expect(stockSourceIndex(line, -40)).toBe(0);
    }
  });

  it('reads the end of the paragraph as the end of the line text', () => {
    for (const lineText of [LINE, MARKED, TWO_MARKS]) {
      const line = quranTextService.stockLineOf(lineText);
      expect(stockSourceIndex(line, paragraphTextOf(lineText).length)).toBe(
        lineText.length,
      );
    }
  });
});

describe('stockFirstWordRange', () => {
  it('is the range of the first word in the paragraph, end excluded', () => {
    const range = stockFirstWordRange(quranTextService.stockLineOf(LINE));
    expect(range).toEqual([1, 4]);
    const [start, end] = range ?? [0, 0];
    expect((RLO + LINE).slice(start, end)).toBe('ابت');
  });

  it('is the mark alone where a mark opens the line', () => {
    const range = stockFirstWordRange(quranTextService.stockLineOf(MARKED));
    expect(range).toEqual([1, 2]);
    const [start, end] = range ?? [0, 0];
    expect((RLO + MARKED_STOCK).slice(start, end)).toBe(MARK);
  });

  it('is null for a line without text', () => {
    expect(stockFirstWordRange(quranTextService.stockLineOf(''))).toBeNull();
  });
});

describe('stockLineSetting', () => {
  it('sets a basmala line smaller, in the form the font has for it, on the line box of the text', () => {
    expect(stockLineSetting(2, 40)).toEqual({
      fontSize: 36,
      lineBoxSize: 40,
      lineFeatures: [{name: 'basm', value: 1}],
    });
    const {fontSize, lineBoxSize} = stockLineSetting(2, 22.31);
    expect(fontSize).toBeCloseTo(0.9 * 22.31, 12);
    expect(lineBoxSize).toBe(22.31);
  });

  it.each([0, 1])(
    'sets a line of type %i as plain text at the text size',
    lineType => {
      const setting = stockLineSetting(lineType, 40);
      expect(setting).toEqual({fontSize: 40, lineBoxSize: 40});
      expect(setting).not.toHaveProperty('lineFeatures');
    },
  );

  it('sets a basmala the layout gives a width of its own (IndoPak 2:2, 0.56) as plain text at the text size', () => {
    const setting = stockLineSetting(2, 40, 0.56);
    expect(setting).toEqual({fontSize: 40, lineBoxSize: 40});
    expect(setting).not.toHaveProperty('lineFeatures');
    // A width of 1 is no width of its own: the font's form of the basmala.
    expect(stockLineSetting(2, 40, 1)).toEqual(stockLineSetting(2, 40));
  });
});

describe('stockLayoutWidth', () => {
  it.each([384, 320, 390.4, 744.5, 61.32, 1024])(
    'is a whole number, the least that is twice a page of %p',
    pageWidth => {
      const width = stockLayoutWidth(pageWidth);
      expect(Number.isInteger(width)).toBe(true);
      expect(width).toBeGreaterThanOrEqual(2 * pageWidth);
      expect(width).toBeLessThan(2 * pageWidth + 1);
    },
  );

  it('is twice the page where that is whole, and the next whole number where it is not', () => {
    expect(stockLayoutWidth(384)).toBe(768);
    expect(stockLayoutWidth(390.5)).toBe(781);
    expect(stockLayoutWidth(390.4)).toBe(781);
    expect(stockLayoutWidth(61.32)).toBe(123);
  });
});

describe('stockLineX', () => {
  // A paragraph laid out `layoutWidth` wide, right to left: its line ends at
  // `layoutWidth` and starts `lineWidth` before that. Placed at `x` and
  // narrowed by `xScale` from there, a point `p` of it is drawn at
  // x + p * xScale.
  const drawnEdges = (
    pageWidth: number,
    layoutWidth: number,
    lineWidth: number,
    xScale: number,
  ) => {
    const x = stockLineX(pageWidth, layoutWidth, lineWidth, xScale);
    return {
      left: x + (layoutWidth - lineWidth) * xScale,
      right: x + layoutWidth * xScale,
    };
  };

  it('ends a full line on the right margin of the page and starts it on the left one', () => {
    // A page of 400 with margins of 10: a column of 380.
    const {left, right} = drawnEdges(400, 800, 380, 1);
    expect(right).toBeCloseTo(390, 9);
    expect(left).toBeCloseTo(10, 9);
  });

  it('puts a narrowed line on the same margins', () => {
    // 475 px of text narrowed into the column of 380.
    const {left, right} = drawnEdges(400, 800, 475, 380 / 475);
    expect(right).toBeCloseTo(390, 9);
    expect(left).toBeCloseTo(10, 9);
  });

  it('centres a line that is shorter than the column', () => {
    // A basmala at its natural width, a centred line a little short.
    for (const lineWidth of [200, 379, 61.3]) {
      const {left, right} = drawnEdges(400, 800, lineWidth, 1);
      expect(right - left).toBeCloseTo(lineWidth, 9);
      expect(left).toBeCloseTo(400 - right, 9);
    }
  });

  it('centres a narrowed line by its drawn width', () => {
    // A centred line of 300 px drawn at 0.9: 270 px, 65 from each edge.
    const {left, right} = drawnEdges(400, 800, 300, 0.9);
    expect(left).toBeCloseTo(65, 9);
    expect(right).toBeCloseTo(335, 9);
  });

  it('does not depend on how wide the paragraph was laid out', () => {
    for (const layoutWidth of [768, 781, 1600]) {
      const {left, right} = drawnEdges(384, layoutWidth, 365.9, 0.97);
      expect(right - left).toBeCloseTo(365.9 * 0.97, 9);
      expect(left).toBeCloseTo(384 - right, 9);
    }
  });
});

describe('buildStockParagraph', () => {
  it('builds one right-to-left paragraph on the strut of the line, with the fonts given', () => {
    const {built} = build(LINE);

    expect(mockSkia.built).toHaveLength(1);
    expect(built.paragraphStyle).toEqual({
      textHeightBehavior: 3,
      textDirection: 0,
      strutStyle: {
        strutEnabled: true,
        forceStrutHeight: true,
        fontFamilies: [V2],
        fontSize: 40,
      },
    });
    expect(built.fontMgr).toBe(FONT_MGR);
  });

  it('sets the override first, then each word and each space as a block', () => {
    const {blocks, built} = build(LINE);

    expect(textOf(blocks)).toEqual([
      RLO,
      'ابت',
      ' ',
      'جحخ',
      ' ',
      '۝١',
      ' ',
      'دذر',
    ]);
    for (const block of blocks) {
      expect(block.style).toMatchObject({
        color: INK,
        fontFamilies: [V2],
        fontSize: 40,
      });
    }
    // Every style pushed is popped again.
    expect(built.unpopped).toBe(0);
  });

  it.each([LINE, MARKED, TWO_MARKS, ''])(
    'sets the override and the stock text of %p, whole and in order',
    lineText => {
      const {blocks} = build(lineText, {
        justification: {...PLAIN, simpleSpacing: 150, ayaSpacing: 300},
      });
      expect(textOf(blocks).join('')).toBe(
        RLO + quranTextService.stockLineOf(lineText).text,
      );
    },
  );

  it('sets the stock text: a space after a rub el hizb mark', () => {
    const {blocks} = build(MARKED);
    expect(textOf(blocks)).toEqual([RLO, MARK, ' ', 'بت', ' ', 'ثج']);
    expect(textOf(blocks).join('')).toBe(RLO + MARKED_STOCK);
  });

  it('lays the paragraph out in the width given, once, and returns it', () => {
    const {paragraph, built} = build(LINE, {layoutWidth: 781});
    expect(built.layouts).toEqual([781]);
    expect(paragraph).toBe(built.paragraph);
  });

  it('names no word spacing where every gap is the space of the font', () => {
    const {blocks} = build(LINE);
    for (const block of blocks) {
      expect(block.style).not.toHaveProperty('wordSpacing');
    }
  });

  it('gives a gap its extra px on its space and on the word before it', () => {
    // At 40 px an em a font unit is 0.04 px. A gap of 187.5 units is 87.5
    // over the font's space: 3.5 px. One of 262.25 beside the number: 6.49.
    const {blocks} = build(LINE, {
      justification: {...PLAIN, simpleSpacing: 187.5, ayaSpacing: 262.25},
    });

    const spacing = spacingOf(blocks);
    expect(textOf(blocks)).toEqual([
      RLO,
      'ابت',
      ' ',
      'جحخ',
      ' ',
      '۝١',
      ' ',
      'دذر',
    ]);
    // The override; the first word and its space; the second word and the
    // space before the number; the number and the space after it; the last
    // word, which no gap follows.
    expect(spacing[0]).toBeUndefined();
    for (const index of [1, 2]) {
      expect(spacing[index]).toBeCloseTo(3.5, 9);
    }
    for (const index of [3, 4, 5, 6]) {
      expect(spacing[index]).toBeCloseTo(6.49, 9);
    }
    expect(blocks[7].style).not.toHaveProperty('wordSpacing');
  });

  it('gives a gap its extra px on every block of the word before it', () => {
    // The second word in three blocks: its middle letter is lengthened.
    const {blocks} = build(LINE, {
      justification: {
        ...PLAIN,
        ayaSpacing: 300,
        fontFeatures: new Map([[5, [{name: 'cv01', value: 1}]]]),
      },
    });

    expect(textOf(blocks)).toEqual([
      RLO,
      'ابت',
      ' ',
      'ج',
      'ح',
      'خ',
      ' ',
      '۝١',
      ' ',
      'دذر',
    ]);
    expect(spacingOf(blocks)).toEqual([
      undefined,
      undefined,
      undefined,
      8,
      8,
      8,
      8,
      8,
      8,
      undefined,
    ]);
  });

  it('widens only the kind of gap that is wider', () => {
    // Gaps beside the number at three times the font's space: 8 px more.
    const {blocks} = build(LINE, {
      justification: {...PLAIN, ayaSpacing: 300},
    });

    expect(spacingOf(blocks)).toEqual([
      undefined,
      // The first word and the space after it.
      undefined,
      undefined,
      // The second word, the number, and the space after each.
      8,
      8,
      8,
      8,
      // The last word.
      undefined,
    ]);
  });

  it('takes the narrower space of stockSpaceKern off its gap', () => {
    // 80:40: the teh marbuta stands alone, so the space before the number is
    // 70 units narrower. 262.25 - 70 is 92.25 over the font's space: 3.69 px.
    const {blocks} = build('غَبَرَةࣱ ۝٤٠', {
      justification: {...PLAIN, simpleSpacing: 187.5, ayaSpacing: 262.25},
    });
    expect(textOf(blocks)).toEqual([RLO, 'غَبَرَةࣱ', ' ', '۝٤٠']);
    expect(spacingOf(blocks)[1]).toBeCloseTo(3.69, 9);
    expect(spacingOf(blocks)[2]).toBeCloseTo(3.69, 9);
  });

  it('sets the space inside the word of 37:130 at the width of the font', () => {
    const word = '\u0627\u0655\u034f\u0650\u0644\u0652 يَاسِينَ';
    const {blocks} = build(`${word} ۝١٣٠`, {
      justification: {...PLAIN, simpleSpacing: 187.5, ayaSpacing: 262.25},
    });
    expect(textOf(blocks)).toEqual([
      RLO,
      '\u0627\u0655\u034f\u0650\u0644\u0652',
      ' ',
      'يَاسِينَ',
      ' ',
      '۝١٣٠',
    ]);
    // The word's parts and the gap after it grow as a gap beside a number;
    // the space inside the word keeps the font's width.
    const spacing = spacingOf(blocks);
    for (const index of [1, 3, 4]) {
      expect(spacing[index]).toBeCloseTo(6.49, 9);
    }
    expect(blocks[2].style).not.toHaveProperty('wordSpacing');
  });

  it('counts the extra of a gap at the size of the characters', () => {
    const {blocks} = build(LINE, {
      fontSize: 20,
      justification: {...PLAIN, simpleSpacing: 187.5},
    });
    expect(spacingOf(blocks).slice(1, 3)).toEqual([1.75, 1.75]);
  });

  it('widens the space set after a mark as a gap beside a verse number', () => {
    const {blocks} = build(MARKED, {
      justification: {...PLAIN, simpleSpacing: 150, ayaSpacing: 300},
    });

    expect(textOf(blocks)).toEqual([RLO, MARK, ' ', 'بت', ' ', 'ثج']);
    // The mark and its space: 8 px; the next word and its space: 2 px.
    expect(spacingOf(blocks)).toEqual([undefined, 8, 8, 2, 2, undefined]);
  });

  it('gives a character its features, by its index in the stock text, in a block of its own', () => {
    const lengthened = [{name: 'cv01', value: 2}];
    const {blocks} = build(MARKED, {
      justification: {
        ...PLAIN,
        simpleSpacing: 150,
        // 3 of the stock text: the second letter after the mark.
        fontFeatures: new Map([[3, lengthened]]),
      },
    });

    expect(MARKED_STOCK.charAt(3)).toBe('ت');
    expect(textOf(blocks)).toEqual([RLO, MARK, ' ', 'ب', 'ت', ' ', 'ثج']);
    const featured = blocks.filter(block => block.style.fontFeatures);
    expect(textOf(featured)).toEqual(['ت']);
    expect(featured[0].style.fontFeatures).toEqual(lengthened);
    // It keeps the gap of its word.
    expect(featured[0].style.wordSpacing).toBe(2);
  });

  it('ends a block at every lengthened letter, and sets the letters between two of them as one', () => {
    const first = [{name: 'cv01', value: 1}];
    const second = [{name: 'cv02', value: 3}];
    // One word of seven letters: the second and the fifth are lengthened.
    const apart = build('ابتثجحخ', {
      justification: {
        ...PLAIN,
        fontFeatures: new Map([
          [1, first],
          [4, second],
        ]),
      },
    }).blocks;
    expect(textOf(apart)).toEqual([RLO, 'ا', 'ب', 'تث', 'ج', 'حخ']);
    expect(apart.map(block => block.style.fontFeatures)).toEqual([
      undefined,
      undefined,
      first,
      undefined,
      second,
      undefined,
    ]);

    // Two lengthened letters side by side are a block each, alike or not.
    const together = build('ابتثجحخ', {
      justification: {
        ...PLAIN,
        fontFeatures: new Map([
          [2, first],
          [3, first],
          [4, second],
        ]),
      },
    }).blocks;
    expect(textOf(together)).toEqual([RLO, 'اب', 'ت', 'ث', 'ج', 'حخ']);
  });

  it('asks for a colour by the index in the line text, and colours that character only', () => {
    const asked: number[] = [];
    const {blocks} = build(MARKED, {
      justification: {...PLAIN, simpleSpacing: 150},
      colorAt: sourceIndex => {
        asked.push(sourceIndex);
        // 2 of the line text: the second letter after the mark.
        return sourceIndex === 2 ? RED : undefined;
      },
    });

    // Every character of the line text but its space; the space set after
    // the mark is no character of it.
    expect(asked).toEqual([0, 1, 2, 4, 5]);
    expect(MARKED.charAt(2)).toBe('ت');
    expect(textOf(blocks)).toEqual([RLO, MARK, ' ', 'ب', 'ت', ' ', 'ثج']);
    expect(blocks.map(block => block.style.color)).toEqual([
      INK,
      INK,
      INK,
      INK,
      RED,
      INK,
      INK,
    ]);
    expect(blocks[4].style.wordSpacing).toBe(2);
  });

  it('sets neighbouring letters of one colour as one block, and ends a block where the colour changes', () => {
    // A colour is made anew for every character, as SkiaLine makes them.
    const colours = new Map([
      // The first word: red, none, red.
      [0, RED],
      [2, RED],
      // The second: red throughout.
      [4, RED],
      [5, RED],
      [6, RED],
      // The last: red, then blue twice.
      [11, RED],
      [12, BLUE],
      [13, BLUE],
    ]);
    const {blocks} = build(LINE, {
      colorAt: sourceIndex => {
        const colour = colours.get(sourceIndex);
        return colour && Float32Array.from(colour);
      },
    });

    expect(textOf(blocks)).toEqual([
      RLO,
      'ا',
      'ب',
      'ت',
      ' ',
      'جحخ',
      ' ',
      '۝١',
      ' ',
      'د',
      'ذر',
    ]);
    expect(blocks.map(block => block.style.color)).toEqual([
      INK,
      RED,
      INK,
      RED,
      INK,
      RED,
      INK,
      INK,
      INK,
      RED,
      BLUE,
    ]);
  });

  it('keeps a lengthened letter apart from letters of its colour', () => {
    const {blocks} = build('ابتثج', {
      justification: {
        ...PLAIN,
        fontFeatures: new Map([[2, [{name: 'cv01', value: 1}]]]),
      },
      colorAt: () => Float32Array.from(RED),
    });

    expect(textOf(blocks)).toEqual([RLO, 'اب', 'ت', 'ثج']);
    expect(blocks.map(block => block.style.color)).toEqual([
      INK,
      RED,
      RED,
      RED,
    ]);
  });

  it('pushes no paint with a style while the text is not stroked', () => {
    for (const strokeWidth of [undefined, 0, -1]) {
      const {built} = build(LINE, {strokeWidth});
      expect(built.pushArgs).toHaveLength(8);
      expect(new Set(built.pushArgs)).toEqual(new Set([1]));
      for (const block of built.blocks) expect(block.paint).toBeUndefined();
    }
    expect(mockSkia.paints).toBe(0);
  });

  it('strokes every block in its own colour when a stroke width is given', () => {
    const {blocks, built} = build(MARKED, {
      strokeWidth: 0.6,
      colorAt: sourceIndex => (sourceIndex === 2 ? RED : undefined),
    });

    expect(blocks).toHaveLength(7);
    expect(new Set(built.pushArgs)).toEqual(new Set([2]));
    for (const block of blocks) {
      expect(block.paint).toEqual({
        antiAlias: true,
        color: block.text === 'ت' ? RED : INK,
        style: 1,
        strokeWidth: 0.6,
        strokeCap: 1,
        strokeJoin: 2,
      });
    }
  });

  it('makes one stroke paint a colour, shared by the blocks of that colour', () => {
    // Red letters in two words, each asked for with a colour of its own.
    const {blocks} = build(LINE, {
      strokeWidth: 0.6,
      colorAt: sourceIndex =>
        sourceIndex === 1 || sourceIndex === 12
          ? Float32Array.from(RED)
          : undefined,
    });

    expect(textOf(blocks)).toEqual([
      RLO,
      'ا',
      'ب',
      'ت',
      ' ',
      'جحخ',
      ' ',
      '۝١',
      ' ',
      'د',
      'ذ',
      'ر',
    ]);
    expect(mockSkia.paints).toBe(2);
    const inkPaint = blocks[0].paint;
    const redPaint = blocks[2].paint;
    expect(redPaint).not.toBe(inkPaint);
    blocks.forEach((block, index) => {
      expect(block.paint).toBe(
        index === 2 || index === 10 ? redPaint : inkPaint,
      );
    });
  });

  it('sets a basmala as stockLineSetting names it: smaller letters, its own form, the line box of the text', () => {
    const {blocks, built} = build('بسم ٱلله', {...stockLineSetting(2, 40)});

    expect(built.paragraphStyle).toMatchObject({strutStyle: {fontSize: 40}});
    for (const block of blocks) {
      expect(block.style.fontSize).toBe(36);
      expect(block.style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
    }
  });

  it('keeps the features of the whole line on a character with its own', () => {
    const {blocks} = build('بسم ٱلله', {
      ...stockLineSetting(2, 40),
      justification: {
        ...PLAIN,
        fontFeatures: new Map([[1, [{name: 'cv01', value: 1}]]]),
      },
    });

    expect(blocks[2].text).toBe('س');
    expect(blocks[2].style.fontFeatures).toEqual([
      {name: 'basm', value: 1},
      {name: 'cv01', value: 1},
    ]);
    // The others keep the line's alone.
    expect(blocks[1].style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
    expect(blocks[3].style.fontFeatures).toEqual([{name: 'basm', value: 1}]);
  });

  it('sets the line box apart from the letters only where it is asked to', () => {
    expect(build(LINE, {fontSize: 22}).built.paragraphStyle).toMatchObject({
      strutStyle: {fontSize: 22},
    });
    expect(
      build(LINE, {fontSize: 22, lineBoxSize: 30}).built.paragraphStyle,
    ).toMatchObject({strutStyle: {fontSize: 30}});
  });

  it('builds a line without text as the override alone', () => {
    const {blocks, built} = build('');
    expect(textOf(blocks)).toEqual([RLO]);
    expect(built.layouts).toEqual([768]);
  });
});
