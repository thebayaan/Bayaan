// @ai-generated
/**
 * The justification of a line of the stock layout (dkStockLayout.ts):
 * JustService for a family set the stock way, after DigitalKhatt's reference
 * justifier. Such a line holds 16,400 font units whatever size it is drawn
 * at. A short line's spaces grow first, by up to their own width (twice that
 * beside a verse number); then its letters are lengthened, never past the
 * line; the spaces take what is left. A line wider than its width is narrowed
 * sideways (`xScale`) and keeps its letters' size. A surah name is not
 * justified, nor is a basmala unless the layout gives it a width of its own
 * (IndoPak 2:2). Every other family, and every family while the switch is
 * off, is justified as before.
 *
 * Skia's ParagraphBuilder is a ruler here. In font units (1000 to the em): a
 * letter is 500 wide, a space 100 (SPACEWIDTH), the ayah marker 1200, the rub
 * el hizb sign 1000, a vowel mark and the override character nothing; a
 * character carrying cv01 is 100 wider per level, cv02 50. The digits of a
 * verse number sit inside the marker only in a paragraph that starts with the
 * override: without it they leave the words' run and take 600 each. A
 * paragraph is never longer than the width it is laid out in.
 */
import type {MushafLineLayout} from '../mushafLineLayout';

interface MockStyle {
  fontSize: number;
  fontFeatures?: {name: string; value: number}[];
}

interface MockLine {
  text: string;
  type?: 'ayah' | 'surah_name' | 'basmallah';
  /** The layout's own number of the line, where it is not its index + 1. */
  number?: number;
}

// Shared with the mock factories below (read lazily, after module init).
const mockRuler = {
  /** The paragraph styles of the builders made. */
  made: [] as {textDirection?: number}[],
  /** Every paragraph built: its text, its font sizes, its direction. */
  built: [] as {text: string; fontSizes: number[]; rightToLeft: boolean}[],
  disposed: 0,
  /** Px added to every width: what a text stack leaves in the last decimals. */
  noise: 0,
};
const mockData = {
  pages: new Map<number, MockLine[]>(),
  /** The lines the pages are set on (mushafLineLayout.ts): '1441' for
   *  Madani 1441, 'indopak' for IndoPak's own. */
  lineLayout: '1421' as MushafLineLayout,
};

/** Font units of a character on the ruler. `overridden`: its paragraph starts
 *  with the override. */
function mockUnitsOf(
  char: string,
  features: readonly {name: string; value: number}[] | undefined,
  overridden: boolean,
): number {
  const code = char.charCodeAt(0);
  let units = 500;
  if (char === ' ') units = 100;
  else if (code === 0x202e) units = 0;
  else if (code === 0x06dd) units = 1200;
  else if (code === 0x06de) units = 1000;
  else if (code >= 0x0660 && code <= 0x0669) units = overridden ? 0 : 600;
  else if (code >= 0x064b && code <= 0x065f) units = 0;
  for (const feature of features ?? []) {
    if (feature.name === 'cv01') units += 100 * feature.value;
    else if (feature.name === 'cv02') units += 50 * feature.value;
  }
  return units;
}

jest.mock('@shopify/react-native-skia', () => {
  const make = (rightToLeft: boolean) => {
    let styles: MockStyle[] = [];
    let pieces: {char: string; style: MockStyle}[] = [];
    const builder = {
      reset() {
        styles = [];
        pieces = [];
        return builder;
      },
      pushStyle(style: MockStyle) {
        styles.push(style);
        return builder;
      },
      pop() {
        styles.pop();
        return builder;
      },
      addText(text: string) {
        const style = styles[styles.length - 1];
        for (const char of text) pieces.push({char, style});
        return builder;
      },
      build() {
        const text = pieces.map(piece => piece.char).join('');
        const overridden = text.startsWith('\u202e');
        let width = mockRuler.noise;
        for (const {char, style} of pieces) {
          width +=
            (mockUnitsOf(char, style.fontFeatures, overridden) *
              style.fontSize) /
            1000;
        }
        mockRuler.built.push({
          text,
          fontSizes: [...new Set(pieces.map(piece => piece.style.fontSize))],
          rightToLeft,
        });
        let laidOut = Infinity;
        return {
          layout: (layoutWidth: number) => {
            laidOut = layoutWidth;
          },
          getLongestLine: () => Math.min(width, laidOut),
          dispose: () => {
            mockRuler.disposed += 1;
          },
        };
      },
    };
    return builder;
  };
  return {
    Skia: {
      ParagraphBuilder: {
        Make: (style: {textDirection?: number}) => {
          mockRuler.made.push(style);
          return make(style.textDirection === 0);
        },
      },
    },
    TextAlign: {Left: 0},
    TextDirection: {RTL: 0, LTR: 1},
    TextHeightBehavior: {DisableAll: 3},
  };
});

jest.mock('../DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getPageLines: (page: number) =>
      (mockData.pages.get(page) ?? []).map((line, index) => ({
        page_number: page,
        line_number: line.number ?? index + 1,
        line_type: line.type ?? 'ayah',
        is_centered: 0,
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

jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: {getState: () => ({rewayah: 'hafs'})},
}));

// No layout is stored: every page is justified here.
jest.mock('../MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {getPageLayout: () => undefined},
}));

import {JustService, type JustResultByLine} from '../JustificationService';
import {
  FONTSIZE,
  quranTextService,
  SPACEWIDTH,
  SpaceType,
} from '../QuranTextService';
import {
  RLO,
  STOCK_LINE_UNITS,
  setStockDrawingSupported,
} from '../dkStockLayout';

const V1 = 'DigitalKhattV1';
const V2 = 'DigitalKhattV2';
const FONT_MGR = {} as never;

/** The ratio dkPageGeometry names for a stock family: 16,400 units a line. */
const STOCK_RATIO = FONTSIZE / STOCK_LINE_UNITS;
/** The older layout's: 18,000 units a line. */
const OLDER_RATIO = 900 / 16200;

/** Letters that join on both sides: a word of them is one piece. */
const LETTERS = 'بتثجحخع';
const word = (letters: number) => LETTERS.slice(0, letters);
/** Words of so many letters each, a space between them. */
const words = (...letters: number[]) => letters.map(word).join(' ');
/** A word no letter of which joins the next: nothing in it can lengthen. */
const LOOSE_WORD = 'ورد';
/** A verse number: END OF AYAH and a digit. */
const MARKER = '۝١';
/** ARABIC START OF RUB EL HIZB. */
const MARK = '۞';

/** What a line that is not justified gets. */
const UNJUSTIFIED = {
  fontFeatures: new Map(),
  simpleSpacing: SPACEWIDTH,
  ayaSpacing: SPACEWIDTH,
  fontSizeRatio: 1,
};

function setPage(page: number, ...lines: (string | MockLine)[]): void {
  mockData.pages.set(
    page,
    lines.map(line => (typeof line === 'string' ? {text: line} : line)),
  );
}

function layoutOf(
  page: number,
  fontFamily = V2,
  ratio = STOCK_RATIO,
): JustResultByLine[] {
  return JustService.getPageLayout(page, ratio, FONT_MGR, fontFamily);
}

/** The justification of one line of text, on a page of its own. */
function justify(
  text: string,
  fontFamily = V2,
  ratio = STOCK_RATIO,
): JustResultByLine {
  setPage(7, text);
  // Page 7 may have held another line: drop it and its layout.
  quranTextService.clearCaches();
  return layoutOf(7, fontFamily, ratio)[0];
}

/**
 * Font units of a line drawn with a stock justification: the characters of
 * its stock text on the ruler, lengthened by their features, and each gap at
 * its spacing.
 */
function drawnUnits(lineText: string, just: JustResultByLine): number {
  const {text, info} = quranTextService.stockLineOf(lineText);
  let units = 0;
  for (let i = 0; i < text.length; i++) {
    const space = info.spaces.get(i);
    if (space === SpaceType.Aya) units += just.ayaSpacing;
    else if (space === SpaceType.Simple) units += just.simpleSpacing;
    else units += mockUnitsOf(text.charAt(i), just.fontFeatures.get(i), true);
  }
  return units;
}

beforeEach(() => {
  mockData.pages.clear();
  mockData.lineLayout = '1421';
  quranTextService.clearCaches();
  mockRuler.made = [];
  mockRuler.built = [];
  mockRuler.disposed = 0;
  mockRuler.noise = 0;
});

// The switch is state of dkStockLayout: no test may leave it on.
afterEach(() => {
  setStockDrawingSupported(false);
});

describe('a line of the stock layout', () => {
  beforeEach(() => {
    setStockDrawingSupported(true);
  });

  it('grows its spaces alike to fill a line that is a little short', () => {
    // 31 letters and 5 spaces: 16,000 units. The 400 missing are 80 a space.
    const text = words(5, 5, 5, 5, 5, 6);
    const result = justify(text);

    expect(result.simpleSpacing).toBeCloseTo(180, 9);
    expect(result.fontFeatures.size).toBe(0);
    expect(result.xScale).toBe(1);
    expect(result.fontSizeRatio).toBe(1);
    expect(drawnUnits(text, result)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it('grows a space beside a verse number twice as far', () => {
    // 28 letters, a marker and 6 spaces: 15,800 units. The four spaces
    // between words and the two beside the number share 600 as 1 to 2.
    const text = [words(5, 5, 5), MARKER, words(5, 5, 3)].join(' ');
    const result = justify(text);

    expect(result.simpleSpacing).toBeCloseTo(175, 9);
    expect(result.ayaSpacing).toBeCloseTo(250, 9);
    expect(result.fontFeatures.size).toBe(0);
    expect(result.xScale).toBe(1);
    expect(drawnUnits(text, result)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it('lets a space reach twice its width, and one beside a verse number three times, before any letter is lengthened', () => {
    // 28 letters, a marker and 5 spaces: 15,700 units. The 700 missing are
    // all its spaces may take: 100 each of the three between words, 200 each
    // of the two beside the number.
    const text = [words(6, 6), MARKER, words(6, 5, 5)].join(' ');
    const result = justify(text);

    expect(result.simpleSpacing).toBe(2 * SPACEWIDTH);
    expect(result.ayaSpacing).toBe(3 * SPACEWIDTH);
    expect(result.fontFeatures.size).toBe(0);
    expect(result.xScale).toBe(1);
  });

  it('then lengthens letters, never past the line, and gives the spaces what is left', () => {
    // 30 letters and 5 spaces: 15,500 units, and 16,000 with every space at
    // twice its width. One lengthening (200 on the ruler) fits under 16,400;
    // a second would reach it, so the five spaces share the last 200.
    const text = words(5, 5, 5, 5, 5, 5);
    const result = justify(text);

    // In the first word, between its second and third letters.
    expect([...result.fontFeatures]).toEqual([
      [
        1,
        [
          {name: 'cv01', value: 1},
          {name: 'cv10', value: 1},
        ],
      ],
      [2, [{name: 'cv02', value: 2}]],
    ]);
    expect(result.simpleSpacing).toBeCloseTo(240, 9);
    expect(result.xScale).toBe(1);
    expect(result.fontSizeRatio).toBe(1);
    expect(drawnUnits(text, result)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it('lengthens word after word on a line far too short, and still ends on the line', () => {
    // 25 letters, a marker and 5 spaces: 14,200 units, and 14,900 with the
    // spaces at their limits. Seven lengthenings fit under 16,400; both kinds
    // of space take a fifth of the last 100 over their limits.
    const text = [words(5, 5), MARKER, words(5, 5, 5)].join(' ');
    const result = justify(text);

    const {info} = quranTextService.stockLineOf(text);
    for (const wordInfo of info.wordInfos) {
      const lengthened = [...result.fontFeatures.keys()].some(
        index => index >= wordInfo.startIndex && index <= wordInfo.endIndex,
      );
      expect(lengthened).toBe(wordInfo.text !== MARKER);
    }
    expect(result.simpleSpacing).toBeCloseTo(220, 9);
    expect(result.ayaSpacing).toBeCloseTo(320, 9);
    expect(result.xScale).toBe(1);
    expect(drawnUnits(text, result)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it('gives the spaces everything where no letter can be lengthened', () => {
    // Nine words and 8 spaces: 14,300 units. The spaces take 2,100.
    const text = Array.from({length: 9}, () => LOOSE_WORD).join(' ');
    const result = justify(text);

    expect(result.fontFeatures.size).toBe(0);
    expect(result.simpleSpacing).toBeCloseTo(362.5, 9);
    expect(result.xScale).toBe(1);
    expect(drawnUnits(text, result)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it.each([
    ['of one word that cannot lengthen', LOOSE_WORD],
    ['with no text', ''],
  ])(
    'leaves a line %s at the spacing of the font: there is no space to divide the rest among',
    (_, text) => {
      expect(justify(text)).toEqual({...UNJUSTIFIED, xScale: 1});
    },
  );

  it('leaves a line that is exactly full as it is', () => {
    // 32 letters and 4 spaces: 16,400 units.
    expect(justify(words(7, 7, 6, 6, 6))).toEqual({...UNJUSTIFIED, xScale: 1});
  });

  it('narrows a line wider than its width sideways, and keeps its letters and its spaces', () => {
    // 34 letters and 5 spaces: 17,500 units on a line of 16,400.
    const text = words(6, 6, 6, 6, 5, 5);
    const result = justify(text);

    expect(result.xScale).toBeCloseTo(16400 / 17500, 12);
    expect(result.fontSizeRatio).toBe(1);
    expect(result.simpleSpacing).toBe(SPACEWIDTH);
    expect(result.ayaSpacing).toBe(SPACEWIDTH);
    expect(result.fontFeatures.size).toBe(0);
    // Narrowed, it is as wide as the line.
    expect(drawnUnits(text, result) * (result.xScale ?? NaN)).toBeCloseTo(
      STOCK_LINE_UNITS,
      6,
    );
  });

  it('lengthens a tah after a dagger alef on a line narrowed by 5% or more, and keeps its xScale', () => {
    // 30 letters and 4 spaces, a space, then four characters of 500 each
    // on the ruler (the dagger alef among them): 17,500 units.
    const text = `${words(6, 6, 6, 6, 6)} بَٰطِلِ`;
    const result = justify(text);

    expect(result.xScale).toBeCloseTo(16400 / 17500, 12);
    expect(result.fontFeatures).toEqual(
      new Map([[text.indexOf('ط'), [{name: 'cv02', value: 1}]]]),
    );
    expect(result.simpleSpacing).toBe(SPACEWIDTH);
  });

  it('lengthens no tah on a line narrowed by less than 5%', () => {
    // 17,000 units: narrowed to 0.965.
    const text = `${words(6, 6, 6, 6, 5)} بَٰطِلِ`;
    const result = justify(text);

    expect(result.xScale).toBeCloseTo(16400 / 17000, 12);
    expect(result.fontFeatures.size).toBe(0);
  });

  it('counts the narrower space before a verse number in the width of the line', () => {
    // A teh marbuta standing alone under an open dammatan, then a verse
    // number: that space is 70 units narrower, so the line is 70 shorter.
    const text = `${words(6, 6, 6, 6, 6)} رة\u08f1 ${MARKER}`;
    const plain = `${words(6, 6, 6, 6, 6)} رب\u08f1 ${MARKER}`;
    const width = (line: string) => 16400 / (justify(line).xScale ?? 1);
    expect(width(plain)).toBeGreaterThan(16400);
    expect(width(text)).toBeCloseTo(width(plain) - 70, 6);
  });

  it('holds 16,400 units whatever ratio the caller draws at', () => {
    const texts = [
      [words(5, 5, 5), MARKER, words(5, 5, 3)].join(' '),
      words(5, 5, 5, 5, 5, 5),
      words(6, 6, 6, 6, 5, 5),
    ];
    const atStockRatio = texts.map(text => justify(text));

    for (const ratio of [OLDER_RATIO, 0.2, 0.01]) {
      expect(texts.map(text => justify(text, V2, ratio))).toEqual(atStockRatio);
    }
  });

  it('measures the line and each word as a right-to-left run behind the override, at one px a unit', () => {
    const text = words(5, 5, 5, 5, 5, 5);
    justify(text, V2, OLDER_RATIO);

    // One builder for the page, right to left.
    expect(mockRuler.made).toEqual([
      expect.objectContaining({textDirection: 0}),
    ]);
    // The words, the line, and the lengthenings tried.
    expect(mockRuler.built.length).toBeGreaterThan(7);
    for (const paragraph of mockRuler.built) {
      expect(paragraph.text.startsWith(RLO)).toBe(true);
      expect(paragraph.fontSizes).toEqual([FONTSIZE]);
      expect(paragraph.rightToLeft).toBe(true);
    }
    const measured = mockRuler.built.map(paragraph => paragraph.text);
    expect(measured).toContain(RLO + text);
    expect(measured).toContain(RLO + word(5));
    // Every measuring paragraph is given back.
    expect(mockRuler.disposed).toBe(mockRuler.built.length);
  });

  it.each([0.3, -0.3])(
    'counts in whole font units: %p px on every width changes nothing',
    noise => {
      const texts = [
        [words(5, 5), MARKER, words(5, 5, 5)].join(' '),
        words(5, 5, 5, 5, 5, 5),
        words(6, 6, 6, 6, 5, 5),
      ];
      const exact = texts.map(text => justify(text));

      mockRuler.noise = noise;
      expect(texts.map(text => justify(text))).toEqual(exact);
    },
  );

  it('justifies the stock text: the space set after a rub el hizb sign grows like one beside a verse number', () => {
    // The sign opens the line, joined to its word. With a space of its own
    // after it: the sign, 28 letters and 5 spaces, 15,500 units.
    const lineText = MARK + words(6, 6, 6, 5, 5);
    const stockText = `${MARK} ${words(6, 6, 6, 5, 5)}`;
    const result = justify(lineText);

    expect(mockRuler.built.map(paragraph => paragraph.text)).toContain(
      RLO + stockText,
    );
    // The spaces may take 600: 200 after the sign, 100 each of the other
    // four. One lengthening fits in the 300 left, and the five spaces share
    // the last 100.
    expect(result.simpleSpacing).toBeCloseTo(220, 9);
    expect(result.ayaSpacing).toBeCloseTo(320, 9);
    // The lengthened letters are the second and third of the first word: at
    // 3 and 4 of the stock text, one further than in the line text.
    expect([...result.fontFeatures.keys()]).toEqual([3, 4]);
    expect(lineText.slice(2, 4)).toBe(stockText.slice(3, 5));
    expect(drawnUnits(lineText, result)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it('sets a line the layout centres on its width of the stock table', () => {
    // 600:10 is 0.71 of the line: 11,644 units. 30 letters and 4 spaces are
    // 15,400.
    setPage(600, {text: words(6, 6, 6, 6, 6), number: 10});
    // 602:5 is 0.6 of it: 9,840 units. 19 letters and 3 spaces are 9,800.
    const short = words(5, 5, 5, 4);
    setPage(602, {text: short, number: 5});

    const [narrowed] = layoutOf(600);
    expect(narrowed.xScale).toBeCloseTo(11644 / 15400, 12);
    expect(narrowed.fontSizeRatio).toBe(1);

    const [filled] = layoutOf(602);
    expect(filled.simpleSpacing).toBeCloseTo(100 + 40 / 3, 9);
    expect(filled.xScale).toBe(1);
    expect(drawnUnits(short, filled)).toBeCloseTo(0.6 * STOCK_LINE_UNITS, 6);
  });

  it("sets it on the width of the 1441H print's line where the pages are set on those lines", () => {
    // Madani 1441. 600:10 is 0.63 of the line there: 10,332 units.
    mockData.lineLayout = '1441';
    setPage(600, {text: words(6, 6, 6, 6, 6), number: 10});
    // 602:5 is 0.54 of it there, narrower than on the 1421H lines: 8,856
    // units, less than the 9,800 its 19 letters and 3 spaces take.
    const short = words(5, 5, 5, 4);
    setPage(602, {text: short, number: 5});

    const [narrowed] = layoutOf(600);
    expect(narrowed.xScale).toBeCloseTo(10332 / 15400, 12);

    const [shortNarrowed] = layoutOf(602);
    expect(shortNarrowed.xScale).toBeCloseTo(8856 / 9800, 12);
  });

  it('measures a line whole, however far it is over its own width', () => {
    // 604:15 is 0.45 of the line: 7,380 units. 23 letters and 3 spaces are
    // 11,800, more than one and a half times that.
    setPage(604, {text: words(6, 6, 6, 5), number: 15});

    expect(layoutOf(604)[0].xScale).toBeCloseTo(7380 / 11800, 12);
  });

  it.each(['1421', '1441'] as const)(
    'does not justify a surah name or a basmala on the %s lines, on any page, except a basmala the layout gives a width (IndoPak 2:2)',
    lineLayout => {
      mockData.lineLayout = lineLayout;
      for (const page of [1, 2, 3]) {
        setPage(
          page,
          {type: 'surah_name', text: words(4, 5)},
          {type: 'basmallah', text: words(3, 4, 6, 6)},
        );
      }
      // 2:2, the basmala of al-Baqarah, has no width on these lines.
      for (const page of [2, 3]) {
        expect(layoutOf(page)).toEqual([
          {...UNJUSTIFIED, xScale: 1},
          {...UNJUSTIFIED, xScale: 1},
        ]);
      }
      expect(mockRuler.built).toHaveLength(0);

      // 1:2 has one, 0.61 (10,004 units): it is an ayah line on these lines,
      // and a basmala set there is justified on that width like IndoPak's
      // 2:2. 19 letters and 3 spaces are 9,800; the 204 missing are 68 a
      // space. The surah name above it is not justified.
      const [name, basmala] = layoutOf(1);
      expect(name).toEqual({...UNJUSTIFIED, xScale: 1});
      expect(basmala.simpleSpacing).toBeCloseTo(168, 9);
      expect(basmala.fontFeatures.size).toBe(0);
      expect(basmala.xScale).toBe(1);
      expect(drawnUnits(words(3, 4, 6, 6), basmala)).toBeCloseTo(
        0.61 * STOCK_LINE_UNITS,
        6,
      );
    },
  );

  it('justifies the text lines of a page beside them, each in its place', () => {
    const full = words(7, 7, 6, 6, 6);
    const wide = words(6, 6, 6, 6, 5, 5);
    setPage(
      3,
      {type: 'surah_name', text: words(4, 5)},
      {type: 'basmallah', text: words(3, 4, 6, 6)},
      wide,
      full,
    );

    const layout = layoutOf(3);
    expect(layout).toHaveLength(4);
    expect(layout[2].xScale).toBeCloseTo(16400 / 17500, 12);
    expect(layout[3]).toEqual({...UNJUSTIFIED, xScale: 1});
  });

  describe("on IndoPak's own lines", () => {
    beforeEach(() => {
      mockData.lineLayout = 'indopak';
    });

    it('justifies the basmala of 2:2, which the layout gives a width, on that width as text', () => {
      // 2:2 is 0.56 of the line: 9,184 units. 17 letters and 4 spaces are
      // 8,900; the 284 missing are 71 a space.
      const basmala = words(4, 4, 3, 3, 3);
      setPage(
        2,
        {type: 'surah_name', text: words(4, 5)},
        {type: 'basmallah', text: basmala},
      );

      const [name, justified] = layoutOf(2);
      expect(name).toEqual({...UNJUSTIFIED, xScale: 1});
      expect(justified.simpleSpacing).toBeCloseTo(171, 9);
      expect(justified.fontFeatures.size).toBe(0);
      expect(justified.xScale).toBe(1);
      expect(justified.fontSizeRatio).toBe(1);
      expect(drawnUnits(basmala, justified)).toBeCloseTo(
        0.56 * STOCK_LINE_UNITS,
        6,
      );

      // On the Madani lines 2:2 has no width: the same basmala is left as it
      // is there.
      mockData.lineLayout = '1421';
      expect(layoutOf(2)[1]).toEqual({...UNJUSTIFIED, xScale: 1});
    });

    it('leaves a surah name, and a basmala the layout gives no width, as they are', () => {
      setPage(
        3,
        {type: 'surah_name', text: words(4, 5)},
        {type: 'basmallah', text: words(3, 4, 6, 6)},
      );

      expect(layoutOf(3)).toEqual([
        {...UNJUSTIFIED, xScale: 1},
        {...UNJUSTIFIED, xScale: 1},
      ]);
      expect(mockRuler.built).toHaveLength(0);
    });

    it('narrows 467:2, a line wider than its width of 0.83, sideways', () => {
      // 467:2 is 0.83 of the line: 13,612 units. 29 letters and 4 spaces are
      // 14,900.
      const text = words(6, 6, 6, 6, 5);
      setPage(467, {text, number: 2});

      const [narrowed] = layoutOf(467);
      expect(narrowed.xScale).toBeCloseTo(13612 / 14900, 12);
      expect(narrowed.xScale).toBeLessThan(1);
      expect(narrowed.fontSizeRatio).toBe(1);
      expect(narrowed.fontFeatures.size).toBe(0);
      expect(drawnUnits(text, narrowed) * (narrowed.xScale ?? NaN)).toBeCloseTo(
        0.83 * STOCK_LINE_UNITS,
        6,
      );
    });

    it('justifies 498:7, which has no width there, to the whole line', () => {
      // 31 letters and 5 spaces: 16,000 units. The 400 missing are 80 a
      // space.
      const text = words(5, 5, 5, 5, 5, 6);
      setPage(498, {text, number: 7});

      const [filled] = layoutOf(498);
      expect(filled.simpleSpacing).toBeCloseTo(180, 9);
      expect(filled.xScale).toBe(1);
      expect(drawnUnits(text, filled)).toBeCloseTo(STOCK_LINE_UNITS, 6);
    });
  });
});

describe.each([
  [V1, 'on'],
  ['DigitalKhattIndoPak', 'off'],
  [V2, 'off'],
  [V1, 'off'],
] as const)(
  'the older layout, as it was: %s with the switch %s',
  (fontFamily, state) => {
    beforeEach(() => {
      setStockDrawingSupported(state === 'on');
    });

    it('shrinks the letters of a line wider than 18,000 units, and names no narrowing', () => {
      // 36 letters and 5 spaces: 18,500 units.
      const result = justify(words(6, 6, 6, 6, 6, 6), fontFamily, OLDER_RATIO);

      expect(result.fontSizeRatio).toBeCloseTo(18000 / 18500, 9);
      expect(result.simpleSpacing).toBe(SPACEWIDTH);
      expect(result.ayaSpacing).toBe(SPACEWIDTH);
      expect(result.fontFeatures.size).toBe(0);
      expect(result).not.toHaveProperty('xScale');
    });

    it('lets a space grow by half its width only', () => {
      // 35 letters and 4 spaces: 17,900 units. The 100 missing are half of
      // what the four spaces may take.
      const result = justify(words(7, 7, 7, 7, 7), fontFamily, OLDER_RATIO);

      expect(result.simpleSpacing).toBeCloseTo(125, 6);
      expect(result.ayaSpacing).toBeCloseTo(200, 6);
      expect(result.fontSizeRatio).toBe(1);
      expect(result.fontFeatures.size).toBe(0);
      expect(result).not.toHaveProperty('xScale');
    });

    it('measures the line text left to right at the ratio the caller gives, with no override', () => {
      // A rub el hizb sign stays joined to its word.
      const lineText = MARK + words(7, 7, 7, 7, 6);
      justify(lineText, fontFamily, OLDER_RATIO);

      expect(mockRuler.made).toHaveLength(1);
      expect(mockRuler.made[0]).not.toHaveProperty('textDirection');
      // Five words and the line.
      expect(mockRuler.built).toHaveLength(6);
      for (const paragraph of mockRuler.built) {
        expect(paragraph.text).not.toContain(RLO);
        expect(paragraph.fontSizes).toHaveLength(1);
        expect(paragraph.fontSizes[0]).toBeCloseTo(OLDER_RATIO * 2000, 9);
        expect(paragraph.rightToLeft).toBe(false);
      }
      const measured = mockRuler.built.map(paragraph => paragraph.text);
      expect(measured).toContain(lineText);
      expect(measured).toContain(MARK + word(7));
    });

    it('keeps the older width of a line the layout centres', () => {
      // 600:10 is 0.84 of the line: 15,120 units. 30 letters and 4 spaces
      // are 15,400.
      setPage(600, {text: words(6, 6, 6, 6, 6), number: 10});

      const [result] = layoutOf(600, fontFamily, OLDER_RATIO);
      expect(result.fontSizeRatio).toBeCloseTo(15120 / 15400, 9);
      expect(result).not.toHaveProperty('xScale');
    });

    it('justifies the basmala of page 2 as text, and no other', () => {
      const basmala = words(5, 5, 5, 5);
      for (const page of [2, 3]) {
        setPage(
          page,
          {type: 'surah_name', text: words(4, 5)},
          {type: 'basmallah', text: basmala},
        );
      }

      // 2:2 is 0.45 of the line: 8,100 units. 20 letters and 3 spaces are
      // 10,300.
      const [name, onPage2] = layoutOf(2, fontFamily, OLDER_RATIO);
      expect(name).toEqual(UNJUSTIFIED);
      expect(name).not.toHaveProperty('xScale');
      expect(onPage2.fontSizeRatio).toBeCloseTo(8100 / 10300, 9);

      const onPage3 = layoutOf(3, fontFamily, OLDER_RATIO);
      expect(onPage3).toEqual([UNJUSTIFIED, UNJUSTIFIED]);
      expect(onPage3[1]).not.toHaveProperty('xScale');
    });
  },
);

describe("the older layout on the 1441H print's lines (Madani 1441, the switch off)", () => {
  it('sets 600:10 on the width of its own line', () => {
    mockData.lineLayout = '1441';
    // 600:10 is 0.77 of the line there: 13,860 units. 30 letters and 4
    // spaces are 15,400.
    setPage(600, {text: words(6, 6, 6, 6, 6), number: 10});

    const [result] = layoutOf(600, V2, OLDER_RATIO);
    expect(result.fontSizeRatio).toBeCloseTo(13860 / 15400, 9);
    expect(result).not.toHaveProperty('xScale');
  });
});

describe('the layouts kept in memory', () => {
  it('keeps a stock layout and an older one of one family and ratio apart', () => {
    // 34 letters and 5 spaces: 17,500 units. Wider than a stock line, and
    // short of an older one.
    setPage(9, words(6, 6, 6, 6, 5, 5));

    setStockDrawingSupported(true);
    const stock = layoutOf(9, V2, OLDER_RATIO);
    expect(stock[0].xScale).toBeCloseTo(16400 / 17500, 12);
    // Kept: asked again it is the same layout, and nothing is measured.
    const measured = mockRuler.built.length;
    expect(layoutOf(9, V2, OLDER_RATIO)).toBe(stock);
    expect(mockRuler.built).toHaveLength(measured);

    // The same family at the same ratio, set the older way.
    setStockDrawingSupported(false);
    const older = layoutOf(9, V2, OLDER_RATIO);
    expect(older).not.toBe(stock);
    expect(older[0]).not.toHaveProperty('xScale');
    expect(older[0].fontSizeRatio).toBe(1);
    expect(layoutOf(9, V2, OLDER_RATIO)).toBe(older);

    // Neither took the other's place.
    setStockDrawingSupported(true);
    expect(layoutOf(9, V2, OLDER_RATIO)).toBe(stock);
  });

  it("keeps a page's layouts on the two prints' lines and on IndoPak's own apart", () => {
    setStockDrawingSupported(true);
    setPage(9, words(6, 6, 6, 6, 5, 5));
    const on1421 = layoutOf(9);

    // The pages are set on the 1441H print's lines (Madani 1441): the layout
    // of the 1421H print's lines is not theirs, though nothing cleared it.
    mockData.lineLayout = '1441';
    let measured = mockRuler.built.length;
    const on1441 = layoutOf(9);
    expect(on1441).not.toBe(on1421);
    expect(mockRuler.built.length).toBeGreaterThan(measured);
    expect(layoutOf(9)).toBe(on1441);

    // On IndoPak's own lines neither is theirs.
    mockData.lineLayout = 'indopak';
    measured = mockRuler.built.length;
    const onIndoPak = layoutOf(9);
    expect(onIndoPak).not.toBe(on1421);
    expect(onIndoPak).not.toBe(on1441);
    expect(mockRuler.built.length).toBeGreaterThan(measured);
    expect(layoutOf(9)).toBe(onIndoPak);

    // And back: the layouts of the two prints' lines were kept.
    mockData.lineLayout = '1441';
    expect(layoutOf(9)).toBe(on1441);
    mockData.lineLayout = '1421';
    expect(layoutOf(9)).toBe(on1421);
  });
});
