// @ai-generated
/**
 * The check that this build's Skia draws a line of the stock layout right
 * (stockDrawingProbe.ts): four relations between widths of one line of text,
 * checked for each family on the text it draws, and what a failure does.
 *
 * Skia's ParagraphBuilder is a model of SkParagraph here, in the terms the
 * stock layout rests on. In font units (1000 to the em): a letter is 510
 * wide (20.4 px at the 40 px the line is checked at), a space 100, the ayah
 * marker 1200 with its digit inside it, a vowel mark nothing. As a Skia that
 * draws the line right it also:
 *  1. gives the override character no width;
 *  2. sets every advance at its exact px, so a width follows the font size;
 *  3. shapes neighbouring blocks together, so cutting a line into blocks
 *     leaves its width alone;
 *  4. adds a block's `wordSpacing` after a space where the space and the
 *     block before it both carry one.
 * `mockSkia` breaks each of these in turn, 3 and 4 also for one only of the
 * two ways the probe cuts its line (a block a letter, a block a word), and
 * the first also for one family only. stockDrawingProbe.canvaskit.test.ts
 * runs the check on a real Skia.
 */

interface MockStyle {
  fontFamilies?: string[];
  fontSize?: number;
  wordSpacing?: number;
}
interface MockBlock {
  text: string;
  style: MockStyle;
}
interface MockBuilt {
  paragraphStyle: {textDirection?: number};
  fontMgr: unknown;
  blocks: MockBlock[];
  layouts: number[];
  disposed: number;
}

// Shared with the mock factories below (read lazily, after module init).
const mockSkia = {
  /** Font units the override takes. */
  overrideUnits: 0,
  /** The one family the override takes them in, or null for every family. */
  overrideFamily: null as string | null,
  /** Every advance set at a whole px, as hinted text is. */
  wholePixelAdvances: false,
  /** Px lost where one block meets the next: blocks shaped apart. */
  seamLoss: 0,
  /** The blocks that lose it at their start: every block, or only a block
   *  of several characters. */
  seamLossAt: 'everyBlock' as 'everyBlock' | 'longBlocks',
  /**
   * The gaps that take their `wordSpacing`: 'pair' is every gap whose space
   * and the block before it carry one; 'runEnds' leaves out the gaps beside
   * the verse number, as when a second run begins there; 'twice' adds it
   * two times; 'afterOneCharacter' leaves out a gap whose block before it
   * holds several characters.
   */
  gaps: 'pair' as 'pair' | 'none' | 'runEnds' | 'twice' | 'afterOneCharacter',
  /** What making a paragraph builder throws: `{value}`, or null. */
  thrown: null as {value: unknown} | null,
  built: [] as MockBuilt[],
};

function mockUnitsOf(char: string, family: string | undefined): number {
  const code = char.charCodeAt(0);
  if (char === ' ') return 100;
  if (code === 0x202e) {
    const takesRoom =
      mockSkia.overrideFamily === null || family === mockSkia.overrideFamily;
    return takesRoom ? mockSkia.overrideUnits : 0;
  }
  if (code === 0x06dd) return 1200;
  if (code >= 0x0660 && code <= 0x0669) return 0;
  if ((code >= 0x064b && code <= 0x065f) || code === 0x0670) return 0;
  return 510;
}

/** Whether a block is part of a verse number: the marker or a digit. */
function mockIsNumber(block: MockBlock | undefined): boolean {
  const code = block?.text.charCodeAt(0) ?? 0;
  return code === 0x06dd || (code >= 0x0660 && code <= 0x0669);
}

function mockWidthOf(blocks: MockBlock[]): number {
  let width = 0;
  blocks.forEach((block, index) => {
    const size = block.style.fontSize ?? 0;
    for (const char of block.text) {
      const advance =
        (mockUnitsOf(char, block.style.fontFamilies?.[0]) * size) / 1000;
      width += mockSkia.wholePixelAdvances ? Math.round(advance) : advance;
    }
    if (
      index > 0 &&
      (mockSkia.seamLossAt === 'everyBlock' || block.text.length > 1)
    ) {
      width -= mockSkia.seamLoss;
    }

    const before = blocks[index - 1];
    const spacing = block.style.wordSpacing;
    if (
      block.text !== ' ' ||
      spacing === undefined ||
      before?.style.wordSpacing === undefined ||
      mockSkia.gaps === 'none'
    ) {
      return;
    }
    if (
      mockSkia.gaps === 'runEnds' &&
      (mockIsNumber(before) || mockIsNumber(blocks[index + 1]))
    ) {
      return;
    }
    if (mockSkia.gaps === 'afterOneCharacter' && before.text.length > 1) {
      return;
    }
    width += mockSkia.gaps === 'twice' ? 2 * spacing : spacing;
  });
  return width;
}

jest.mock('@shopify/react-native-skia', () => {
  const makeBuilder = (
    paragraphStyle: {textDirection?: number},
    fontMgr: unknown,
  ) => {
    const open: MockStyle[] = [];
    const record: MockBuilt = {
      paragraphStyle,
      fontMgr,
      blocks: [],
      layouts: [],
      disposed: 0,
    };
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
        record.blocks.push({text, style: open[open.length - 1]});
        return builder;
      },
      build() {
        mockSkia.built.push(record);
        return {
          layout: (width: number) => {
            record.layouts.push(width);
          },
          getLongestLine: () => mockWidthOf(record.blocks),
          dispose: () => {
            record.disposed += 1;
          },
        };
      },
    };
    return builder;
  };
  return {
    Skia: {
      Color: (color: string) => color,
      ParagraphBuilder: {
        Make: (style: {textDirection?: number}, fontMgr: unknown) => {
          if (mockSkia.thrown) throw mockSkia.thrown.value;
          return makeBuilder(style, fontMgr);
        },
      },
    },
    TextDirection: {RTL: 0, LTR: 1},
    TextHeightBehavior: {DisableAll: 3},
  };
});

const mockCaptureMessage = jest.fn();
jest.mock('@sentry/react-native', () => ({
  captureMessage: (...args: unknown[]) => mockCaptureMessage(...args),
}));

// QuranTextService loads the data service; the probe reads no data.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {},
}));

import {RLO, stockFamilies} from '@/services/mushaf/dkStockLayout';
import {
  checkStockDrawing,
  probeStockDrawing,
  probeTextOf,
  PROBE_TOLERANCE,
} from '../stockDrawingProbe';

const V2 = 'DigitalKhattV2';
const INDOPAK = 'DigitalKhattIndoPak';
const FONT_MGR = {fonts: 'loaded'} as never;

const textOf = (built: MockBuilt) =>
  built.blocks.map(block => block.text).join('');

let warn: jest.SpyInstance;

beforeEach(() => {
  mockSkia.overrideUnits = 0;
  mockSkia.overrideFamily = null;
  mockSkia.wholePixelAdvances = false;
  mockSkia.seamLoss = 0;
  mockSkia.seamLossAt = 'everyBlock';
  mockSkia.gaps = 'pair';
  mockSkia.thrown = null;
  mockSkia.built = [];
  mockCaptureMessage.mockReset();
  warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});

afterEach(() => {
  jest.restoreAllMocks();
});

describe('on a Skia that draws a stock line right', () => {
  it('finds nothing wrong', () => {
    expect(checkStockDrawing(FONT_MGR, V2)).toBeNull();
  });

  it('passes for every family of the stock layout, with no warning and no report', () => {
    expect(probeStockDrawing(FONT_MGR)).toEqual([V2, INDOPAK]);
    expect(warn).not.toHaveBeenCalled();
    expect(mockCaptureMessage).not.toHaveBeenCalled();
  });

  it('checks each family on the text it draws', () => {
    probeStockDrawing(FONT_MGR);

    for (const family of [V2, INDOPAK]) {
      const {line, word} = probeTextOf(family);
      const built = mockSkia.built.filter(paragraph =>
        paragraph.blocks.every(block =>
          block.style.fontFamilies?.includes(family),
        ),
      );
      // The word with and without the override, the line whole at two sizes
      // and cut four ways.
      expect(built).toHaveLength(8);
      for (const paragraph of built) {
        expect([word, RLO + word, RLO + line]).toContain(textOf(paragraph));
      }
    }
    expect(probeTextOf(INDOPAK).line).not.toBe(probeTextOf(V2).line);
    expect(probeTextOf(INDOPAK).line).toMatch(/ ۝٣ۙ /);
  });

  it('measures right-to-left paragraphs in the family and the fonts given, and gives each back', () => {
    checkStockDrawing(FONT_MGR, V2);

    expect(mockSkia.built.length).toBeGreaterThan(0);
    for (const built of mockSkia.built) {
      expect(built.fontMgr).toBe(FONT_MGR);
      expect(built.paragraphStyle.textDirection).toBe(0);
      for (const block of built.blocks) {
        expect(block.style.fontFamilies).toEqual([V2]);
      }
      // Laid out once, in a width no line reaches.
      expect(built.layouts).toHaveLength(1);
      expect(built.layouts[0]).toBeGreaterThan(mockWidthOf(built.blocks));
      expect(built.disposed).toBe(1);
    }
  });

  it('checks a line that holds a verse number, cut a block a letter and a block a word', () => {
    checkStockDrawing(FONT_MGR, V2);

    const cut = mockSkia.built.filter(built => built.blocks.length > 1);
    // Each cut at the font's own gaps and at wider ones, the letters first.
    expect(cut).toHaveLength(4);
    const [letters, lettersSpaced, words, wordsSpaced] = cut;
    for (const built of cut) {
      expect(built.blocks[0].text).toBe(RLO);
      expect(textOf(built)).toBe(textOf(letters));
      expect(textOf(built)).toMatch(/ ۝[٠-٩]+ /);
    }
    for (const built of [letters, lettersSpaced]) {
      expect(built.blocks.every(block => block.text.length === 1)).toBe(true);
    }
    for (const built of [words, wordsSpaced]) {
      // After the override: each word and each space.
      expect(built.blocks.slice(1).map(block => block.text)).toEqual(
        textOf(built).slice(RLO.length).split(/( )/),
      );
    }
    for (const plain of [letters, words]) {
      expect(plain.blocks.some(block => 'wordSpacing' in block.style)).toBe(
        false,
      );
    }
    for (const spaced of [lettersSpaced, wordsSpaced]) {
      // Both kinds of gap are widened, by different amounts.
      const spacings = new Set(
        spaced.blocks
          .filter(block => block.text === ' ')
          .map(block => block.style.wordSpacing),
      );
      expect(spacings.size).toBe(2);
      expect(spacings.has(undefined)).toBe(false);
    }
    // The same line is measured whole, behind the override, at two sizes.
    const whole = mockSkia.built.filter(
      built => built.blocks.length === 1 && textOf(built) === textOf(letters),
    );
    expect(whole.map(built => built.blocks[0].style.fontSize)).toEqual([
      1000,
      letters.blocks[0].style.fontSize,
    ]);
  });

  it('lets a width be off by the tolerance, and no more', () => {
    // The line is drawn at 40 px an em here: a font unit is 0.04 px.
    expect(PROBE_TOLERANCE).toBe(0.1);
    mockSkia.overrideUnits = 2; // 0.08 px
    expect(checkStockDrawing(FONT_MGR, V2)).toBeNull();
    mockSkia.overrideUnits = 3; // 0.12 px
    expect(checkStockDrawing(FONT_MGR, V2)).toMatchObject({check: 'override'});
  });
});

describe('on a Skia that does not', () => {
  it('names the override where it takes room', () => {
    // 300 units: 12 px at the size the line is drawn at.
    mockSkia.overrideUnits = 300;

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect(failure?.check).toBe('override');
    // No built line was measured for it: it names no cut.
    expect(failure).not.toHaveProperty('cut');
    expect((failure?.measured ?? 0) - (failure?.expected ?? 0)).toBeCloseTo(
      12,
      9,
    );
  });

  it('names the size where a width does not follow it', () => {
    // A letter is 510 px at 1000 px an em, which is 20.4 px at 40; set at a
    // whole px it is 20.
    mockSkia.wholePixelAdvances = true;

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect(failure?.check).toBe('size');
    expect(failure).not.toHaveProperty('cut');
    expect(
      Math.abs((failure?.measured ?? 0) - (failure?.expected ?? 0)),
    ).toBeGreaterThan(PROBE_TOLERANCE);
  });

  it('names the blocks where cutting the line into blocks changes its width', () => {
    mockSkia.seamLoss = 0.5;

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect(failure).toMatchObject({check: 'blocks', cut: 'letters'});
    // Narrower by half a px for every block after the first.
    const cut = mockSkia.built.find(built => built.blocks.length > 1);
    expect((failure?.expected ?? 0) - (failure?.measured ?? 0)).toBeCloseTo(
      0.5 * ((cut?.blocks.length ?? 0) - 1),
      6,
    );
  });

  it('names the blocks of the line cut a block a word where only that cut changes its width', () => {
    mockSkia.seamLoss = 0.5;
    mockSkia.seamLossAt = 'longBlocks';

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect(failure).toMatchObject({check: 'blocks', cut: 'words'});
    // Narrower by half a px for each of its eight words.
    expect((failure?.expected ?? 0) - (failure?.measured ?? 0)).toBeCloseTo(
      0.5 * 8,
      6,
    );
  });

  it.each(['none', 'runEnds', 'twice'] as const)(
    'names the gaps where word spacing is added as %p',
    gaps => {
      mockSkia.gaps = gaps;

      const failure = checkStockDrawing(FONT_MGR, V2);
      expect(failure).toMatchObject({check: 'gaps', cut: 'letters'});
      expect(
        Math.abs((failure?.measured ?? 0) - (failure?.expected ?? 0)),
      ).toBeGreaterThan(PROBE_TOLERANCE);
    },
  );

  it('names the gaps of the line cut a block a word where only that cut loses them', () => {
    mockSkia.gaps = 'afterOneCharacter';

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect(failure).toMatchObject({check: 'gaps', cut: 'words'});
    // Every gap is lost: 3.5 px for each of five, 6.49 for each of two.
    expect((failure?.expected ?? 0) - (failure?.measured ?? 0)).toBeCloseTo(
      5 * 3.5 + 2 * 6.49,
      6,
    );
  });

  it('misses exactly the two gaps beside the verse number where a run ends there', () => {
    // 262.25 units beside the number are 162.25 over the font's space: 6.49
    // px at 40 px an em, twice.
    mockSkia.gaps = 'runEnds';

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect((failure?.expected ?? 0) - (failure?.measured ?? 0)).toBeCloseTo(
      2 * 6.49,
      6,
    );
  });

  it('expects the gaps to add their px: 3.5 for each of five, 6.49 for each of two', () => {
    mockSkia.gaps = 'none';

    const failure = checkStockDrawing(FONT_MGR, V2);
    expect((failure?.expected ?? 0) - (failure?.measured ?? 0)).toBeCloseTo(
      5 * 3.5 + 2 * 6.49,
      6,
    );
  });

  it('names the first relation that fails', () => {
    mockSkia.overrideUnits = 300;
    mockSkia.seamLoss = 0.5;
    mockSkia.gaps = 'none';
    expect(checkStockDrawing(FONT_MGR, V2)?.check).toBe('override');

    mockSkia.overrideUnits = 0;
    expect(checkStockDrawing(FONT_MGR, V2)?.check).toBe('blocks');
  });

  it.each([
    ['override', {overrideUnits: 300}],
    ['size', {wholePixelAdvances: true}],
    ['blocks', {seamLoss: 0.5}],
    ['gaps', {gaps: 'none'}],
  ] as const)(
    'keeps the older layout on a failed %s check: no family, a warning and a report for each',
    (check, broken) => {
      Object.assign(mockSkia, broken);
      const failures = [V2, INDOPAK].map(family =>
        checkStockDrawing(FONT_MGR, family),
      );
      expect(failures.map(failure => failure?.check)).toEqual([check, check]);

      expect(probeStockDrawing(FONT_MGR)).toEqual([]);

      expect(warn).toHaveBeenCalledTimes(2);
      expect(mockCaptureMessage).toHaveBeenCalledTimes(2);
      [V2, INDOPAK].forEach((family, index) => {
        expect(warn.mock.calls[index][0]).toContain(family);
        expect(warn.mock.calls[index][1]).toEqual(failures[index]);
        expect(mockCaptureMessage).toHaveBeenNthCalledWith(
          index + 1,
          'stock-drawing-unsupported',
          {level: 'warning', extra: {fontFamily: family, ...failures[index]}},
        );
      });
    },
  );

  it.each([V2, INDOPAK])(
    'keeps the older layout for %s alone where only its line is drawn wrong',
    family => {
      mockSkia.overrideUnits = 300;
      mockSkia.overrideFamily = family;

      expect(probeStockDrawing(FONT_MGR)).toEqual(
        [V2, INDOPAK].filter(other => other !== family),
      );

      expect(warn).toHaveBeenCalledTimes(1);
      expect(warn.mock.calls[0][0]).toContain(family);
      expect(mockCaptureMessage).toHaveBeenCalledTimes(1);
      expect(mockCaptureMessage.mock.calls[0][1].extra).toMatchObject({
        fontFamily: family,
        check: 'override',
      });
    },
  );
});

describe('where the failure cannot be reported', () => {
  it.each([
    ['the warning', () => warn],
    ['the Sentry message', () => mockCaptureMessage],
  ] as const)(
    'keeps the older layout without throwing when %s throws',
    (_what, thrower) => {
      mockSkia.gaps = 'none';
      thrower().mockImplementation(() => {
        throw new Error('no report');
      });

      expect(probeStockDrawing(FONT_MGR)).toEqual([]);
    },
  );
});

describe('on a Skia that throws', () => {
  it('lets checkStockDrawing throw what Skia throws', () => {
    mockSkia.thrown = {value: new Error('no paragraph builder')};
    expect(() => checkStockDrawing(FONT_MGR, V2)).toThrow(
      'no paragraph builder',
    );
  });

  it('keeps the older layout and reports the error, without throwing', () => {
    mockSkia.thrown = {value: new Error('no paragraph builder')};

    expect(probeStockDrawing(FONT_MGR)).toEqual([]);

    expect(warn).toHaveBeenCalledTimes(2);
    expect(mockCaptureMessage).toHaveBeenCalledTimes(2);
    [V2, INDOPAK].forEach((family, index) => {
      expect(warn.mock.calls[index][1]).toBe(mockSkia.thrown?.value);
      expect(mockCaptureMessage).toHaveBeenNthCalledWith(
        index + 1,
        'stock-drawing-unsupported',
        {
          level: 'warning',
          extra: {fontFamily: family, error: 'Error: no paragraph builder'},
        },
      );
    });
  });

  it.each([undefined, null])('takes a thrown %p as a failure too', value => {
    mockSkia.thrown = {value};

    expect(probeStockDrawing(FONT_MGR)).toEqual([]);

    expect(warn).toHaveBeenCalledTimes(2);
    expect(mockCaptureMessage).toHaveBeenCalledTimes(2);
    const [, report] = mockCaptureMessage.mock.calls[0];
    expect(report.extra.fontFamily).toBe(V2);
    expect(typeof report.extra.error).toBe('string');
    expect(report.extra.error).not.toBe('');
  });
});

it('probes the families the stock layout is meant for', () => {
  expect(stockFamilies()).toEqual([V2, INDOPAK]);
  probeStockDrawing(FONT_MGR);
  const families = new Set(
    mockSkia.built.flatMap(built =>
      built.blocks.flatMap(block => block.style.fontFamilies ?? []),
    ),
  );
  expect([...families]).toEqual([...stockFamilies()]);
});
