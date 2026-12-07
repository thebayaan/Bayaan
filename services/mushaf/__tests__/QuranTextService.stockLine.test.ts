// @ai-generated
/**
 * QuranTextService and the stock layout (dkStockLayout.ts).
 *
 * A font family set the stock way has its own widths for the lines the
 * layout centres, and its lines are justified and drawn on their stock text:
 * the line text with a space after each rub' el hizb mark, that space being
 * of the verse-number kind. Every other family, and every family while the
 * switch is off, keeps the older widths and the line text as it is.
 */

interface MockLine {
  page_number: number;
  line_number: number;
  line_type: 'ayah' | 'surah_name' | 'basmallah';
  is_centered: 0 | 1;
  first_word_id: number;
  last_word_id: number;
  surah_number: number;
  text: string;
}

// Shared with the mock factories below (read lazily, after module init).
const mockData = {
  pages: new Map<number, MockLine[]>(),
  textReads: 0,
};
const mockLayouts = {clears: 0};

jest.mock('../DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getPageLines: (page: number) => mockData.pages.get(page) ?? [],
    getLineText: (line: MockLine) => {
      mockData.textReads += 1;
      return line.text;
    },
  },
}));
// clearCaches() drops the page layouts too; the real module loads Skia.
jest.mock('../JustificationService', () => ({
  JustService: {
    clearPageLayoutCache: () => {
      mockLayouts.clears += 1;
    },
  },
}));

import {quranTextService, SpaceType} from '../QuranTextService';
import {setStockDrawingSupported} from '../dkStockLayout';

const V2 = 'DigitalKhattV2';
/** ARABIC START OF RUB EL HIZB. */
const MARK = '۞';

/** A page of lines, numbered from 1 as the layout numbers them. */
function setPage(
  page: number,
  lines: (Partial<MockLine> & {text?: string})[],
): void {
  mockData.pages.set(
    page,
    lines.map((line, index) => ({
      page_number: page,
      line_number: index + 1,
      line_type: 'ayah',
      is_centered: 0,
      first_word_id: 1,
      last_word_id: 1,
      surah_number: 2,
      text: '',
      ...line,
    })),
  );
}

/** A page of 15 text lines, with the lines the layout centres. */
function setTextPage(page: number, centred: number[]): void {
  setPage(
    page,
    Array.from({length: 15}, (_, index) => ({
      is_centered: centred.includes(index + 1) ? (1 as const) : (0 as const),
      text: `سطر ${index + 1}`,
    })),
  );
}

const spacesOf = (text: string) =>
  [...text].flatMap((char, index) => (char === ' ' ? [index] : []));

beforeEach(() => {
  mockData.pages.clear();
  mockData.textReads = 0;
  quranTextService.clearCaches();
  mockLayouts.clears = 0;
});

// The switch is state of dkStockLayout: no test may leave it on.
afterEach(() => {
  setStockDrawingSupported(false);
});

describe('getLineInfo', () => {
  beforeEach(() => {
    setTextPage(600, [10]);
    setTextPage(602, [5, 11, 15]);
    setTextPage(255, [2]);
    // Page 2: the surah name, the basmala, six centred lines of text.
    setPage(2, [
      {line_type: 'surah_name', is_centered: 1},
      {line_type: 'basmallah', is_centered: 1, text: 'بِسْمِ ٱللَّهِ'},
      ...Array.from({length: 6}, () => ({
        is_centered: 1 as const,
        text: 'ذَٰلِكَ ٱلْكِتَٰبُ',
      })),
    ]);
  });

  // getLineInfo takes a 0-based line index.
  const older = [
    [600, 9, 0.84],
    [600, 8, 1],
    [602, 4, 0.61],
    [602, 10, 1],
    [602, 14, 0.59],
    [255, 1, 1],
    [2, 1, 0.9 * 0.5],
    [2, 2, 0.9 * 0.7],
    [2, 7, 0.9 * 0.4],
  ] as const;

  it.each(older)(
    'without a family, page %i line index %i keeps its older width',
    (page, lineIndex, ratio) => {
      expect(quranTextService.getLineInfo(page, lineIndex).lineWidthRatio).toBe(
        ratio,
      );
      // Also while the stock layout is on for its family.
      setStockDrawingSupported(true);
      expect(quranTextService.getLineInfo(page, lineIndex).lineWidthRatio).toBe(
        ratio,
      );
    },
  );

  it.each(['DigitalKhattV1', 'DigitalKhatt'])(
    'the family %s keeps the older widths while the stock layout is on',
    family => {
      setStockDrawingSupported(true);
      for (const [page, lineIndex, ratio] of older) {
        expect(
          quranTextService.getLineInfo(page, lineIndex, family).lineWidthRatio,
        ).toBe(ratio);
      }
    },
  );

  it('the Madani 1421 and IndoPak families keep the older widths while the switch is off', () => {
    for (const family of [V2, 'DigitalKhattIndoPak']) {
      for (const [page, lineIndex, ratio] of older) {
        expect(
          quranTextService.getLineInfo(page, lineIndex, family).lineWidthRatio,
        ).toBe(ratio);
      }
    }
  });

  it.each([
    [600, 9, 0.71],
    [600, 8, 1],
    [602, 4, 0.6],
    [602, 10, 0.86],
    [602, 14, 0.49],
    [255, 1, 0.74],
    // The basmala of page 2 is no line of the stock table.
    [2, 1, 1],
    [2, 2, 0.84],
    [2, 7, 0.45],
  ])(
    'the Madani 1421 and IndoPak families set the stock way: page %i line index %i is %f',
    (page, lineIndex, ratio) => {
      setStockDrawingSupported(true);
      // The IndoPak text is set on the same lines, at the same widths.
      for (const family of [V2, 'DigitalKhattIndoPak']) {
        expect(
          quranTextService.getLineInfo(page, lineIndex, family).lineWidthRatio,
        ).toBe(ratio);
      }
    },
  );

  it('reads the width by the line number of the layout, not by the index', () => {
    // Three lines of page 600, which the layout numbers 9 to 11: the width
    // follows the number.
    mockData.pages.set(
      600,
      [9, 10, 11].map(line_number => ({
        page_number: 600,
        line_number,
        line_type: 'ayah' as const,
        is_centered: line_number === 10 ? (1 as const) : (0 as const),
        first_word_id: 1,
        last_word_id: 1,
        surah_number: 101,
        text: 'نص',
      })),
    );
    setStockDrawingSupported(true);
    expect(
      [0, 1, 2].map(
        index => quranTextService.getLineInfo(600, index, V2).lineWidthRatio,
      ),
    ).toEqual([1, 0.71, 1]);
  });

  it('changes nothing but the width', () => {
    const plain = [0, 1, 2].map(index =>
      quranTextService.getLineInfo(2, index),
    );
    setStockDrawingSupported(true);
    const stock = [0, 1, 2].map(index =>
      quranTextService.getLineInfo(2, index, V2),
    );
    expect(stock.map(info => info.lineType)).toEqual([1, 2, 0]);
    expect(stock.map(info => info.lineType)).toEqual(
      plain.map(info => info.lineType),
    );
    expect(stock.map(info => info.isCentered)).toEqual(
      plain.map(info => info.isCentered),
    );
  });

  it('gives a line past the end of the page the same default either way', () => {
    const none = {lineType: 0, lineWidthRatio: 1, isCentered: false};
    expect(quranTextService.getLineInfo(600, 15)).toEqual(none);
    setStockDrawingSupported(true);
    expect(quranTextService.getLineInfo(600, 15, V2)).toEqual(none);
    expect(quranTextService.getLineInfo(77, 0, V2)).toEqual(none);
  });
});

describe('stockLineOf', () => {
  // The end of 5:4: a verse number, then the mark joined to the word it opens.
  const SOURCE = `خَٰلِدُونَ ۝٢٥ ${MARK}إِنَّ ٱللَّهَ`;

  it('sets a space after the mark and analyses that text', () => {
    const line = quranTextService.stockLineOf(SOURCE);
    const markAt = SOURCE.indexOf(MARK);

    expect(line.text).toBe(`خَٰلِدُونَ ۝٢٥ ${MARK} إِنَّ ٱللَّهَ`);
    expect(line.insertedSpaces).toEqual([markAt + 1]);
    // Five words: the mark is one of its own.
    expect(line.info.wordInfos.map(word => word.text)).toEqual([
      'خَٰلِدُونَ',
      '۝٢٥',
      MARK,
      'إِنَّ',
      'ٱللَّهَ',
    ]);
    // Word indexes are into the stock text.
    for (const word of line.info.wordInfos) {
      expect(line.text.slice(word.startIndex, word.endIndex + 1)).toBe(
        word.text,
      );
    }
  });

  it('counts the space after the mark as a verse-number kind of space', () => {
    const {text, info, insertedSpaces} = quranTextService.stockLineOf(SOURCE);
    const [beforeNumber, afterNumber, afterMark, betweenWords] = spacesOf(text);

    expect(afterMark).toBe(insertedSpaces[0]);
    expect(info.ayaSpaceIndexes).toEqual([
      beforeNumber,
      afterNumber,
      afterMark,
    ]);
    expect(info.simpleSpaceIndexes).toEqual([betweenWords]);
    expect(info.spaces.get(afterMark)).toBe(SpaceType.Aya);
    expect(info.spaces.get(betweenWords)).toBe(SpaceType.Simple);
    expect(info.spaces.size).toBe(4);
  });

  it('counts it so where the line text had the space already', () => {
    const source = `${MARK} مَا نَنسَخْ`;
    const {text, info, insertedSpaces} = quranTextService.stockLineOf(source);
    expect(text).toBe(source);
    expect(insertedSpaces).toEqual([]);
    expect(info.ayaSpaceIndexes).toEqual([1]);
    expect(info.simpleSpaceIndexes).toEqual([spacesOf(source)[1]]);
  });

  it('is the line text and its usual analysis on a line without the mark', () => {
    const source = 'وَبَشِّرِ ٱلَّذِينَ ا\u034fٔ\u034fَمَنُوا۟ ۝٢٥ وَعَمِلُوا۟';
    setPage(5, [{text: source}]);
    const line = quranTextService.stockLineOf(source);
    expect(line.text).toBe(source);
    expect(line.insertedSpaces).toEqual([]);
    expect(line.info).toEqual(quranTextService.analyzeText(5, 0));
  });

  it('keeps a standalone hamza in the subword before it, where the older analysis starts one at it', () => {
    const source = 'ٱلَّذِينَ ءَامَنُوا۟';
    setPage(5, [{text: source}]);
    const subwordsOf = (info: {
      wordInfos: {subwords: {baseText: string}[]}[];
    }) => info.wordInfos[1].subwords.map(subword => subword.baseText);
    expect(subwordsOf(quranTextService.stockLineOf(source).info)).toEqual([
      'ء',
      'ا',
      'منو',
      'ا',
      '',
    ]);
    expect(subwordsOf(quranTextService.analyzeText(5, 0))).toEqual([
      '',
      'ءا',
      'منو',
      'ا',
      '',
    ]);
  });

  it('keeps the space inside the word of 37:130 in its word, and counts no space there', () => {
    const source =
      'سَلَٰمٌ عَلَىٰٓ \u0627\u0655\u034f\u0650\u0644\u0652 يَاسِينَ ۝١٣٠';
    const {info} = quranTextService.stockLineOf(source);
    const inner = source.lastIndexOf(' ', source.indexOf('يَاسِينَ'));
    expect(info.wordInfos.map(word => word.text)).toEqual([
      'سَلَٰمٌ',
      'عَلَىٰٓ',
      '\u0627\u0655\u034f\u0650\u0644\u0652 يَاسِينَ',
      '۝١٣٠',
    ]);
    expect(info.spaces.has(inner)).toBe(false);
    expect(info.spaces.size).toBe(3);
  });

  it('names the narrower space before a verse number after a teh marbuta standing alone', () => {
    const source = 'وَرَحْمَةࣱ ۝٥٧ غَبَرَةࣱ ۝٤٠';
    const {info} = quranTextService.stockLineOf(source);
    const alone = source.lastIndexOf(' ', source.lastIndexOf('۝'));
    const joined = source.indexOf(' ');
    expect(info.spaceKerns).toEqual(new Map([[alone, 70]]));
    // Still a verse-number kind of space, which the justifier grows.
    expect(info.spaces.get(alone)).toBe(SpaceType.Aya);
    // The meem joins the teh marbuta of the first word: its space is as wide
    // as any other.
    expect(info.spaces.get(joined)).toBe(SpaceType.Aya);
  });

  it('names no narrower space on the line text of the older layout', () => {
    const source = 'غَبَرَةࣱ ۝٤٠';
    setPage(5, [{text: source}]);
    expect(quranTextService.analyzeText(5, 0).spaceKerns).toBeUndefined();
  });

  it('gives an empty text no words and no spaces', () => {
    expect(quranTextService.stockLineOf('')).toEqual({
      text: '',
      insertedSpaces: [],
      info: {
        ayaSpaceIndexes: [],
        simpleSpaceIndexes: [],
        wordInfos: [],
        spaces: new Map(),
      },
    });
  });

  it('builds a new line at each call, and reads no data', () => {
    const first = quranTextService.stockLineOf(SOURCE);
    const second = quranTextService.stockLineOf(SOURCE);
    expect(second).toEqual(first);
    expect(second).not.toBe(first);
    expect(mockData.textReads).toBe(0);
  });
});

describe('analyzeText, the analysis of the line text', () => {
  it('keeps the space after a mark an ordinary space', () => {
    // The stock rule is for the stock text only.
    const source = `${MARK} مَا نَنسَخْ ۝١٠٦ مِنْ`;
    setPage(17, [{text: source}]);
    const [afterMark, betweenWords, beforeNumber, afterNumber] =
      spacesOf(source);

    setStockDrawingSupported(true);
    const info = quranTextService.analyzeText(17, 0);
    expect(info.simpleSpaceIndexes).toEqual([afterMark, betweenWords]);
    expect(info.ayaSpaceIndexes).toEqual([beforeNumber, afterNumber]);
  });

  it('is not replaced by the stock line of the same page and line', () => {
    const source = `${MARK}مَا نَنسَخْ`;
    setPage(17, [{text: source}]);

    const stock = quranTextService.getStockLine(17, 0);
    const info = quranTextService.analyzeText(17, 0);
    expect(stock.info.wordInfos).toHaveLength(3);
    expect(info.wordInfos.map(word => word.text)).toEqual([
      `${MARK}مَا`,
      'نَنسَخْ',
    ]);
    // And the other way round.
    expect(quranTextService.getStockLine(17, 0)).toBe(stock);
    expect(quranTextService.getLineText(17, 0)).toBe(source);
  });
});

describe('getStockLine', () => {
  const SOURCE = `${MARK}مَا نَنسَخْ مِنْ ءَايَةٍ`;

  beforeEach(() => {
    setPage(17, [{text: SOURCE}, {text: 'أَلَمْ تَعْلَمْ'}]);
    setPage(18, [{text: 'وَدَّ كَثِيرࣱ'}]);
  });

  it('is the stock line of the line text', () => {
    expect(quranTextService.getStockLine(17, 0)).toEqual(
      quranTextService.stockLineOf(SOURCE),
    );
    expect(quranTextService.getStockLine(17, 0).text).toBe(
      `${MARK} مَا نَنسَخْ مِنْ ءَايَةٍ`,
    );
  });

  it('keeps a line once built: the same object, with one read of its text', () => {
    const line = quranTextService.getStockLine(17, 0);
    expect(quranTextService.getStockLine(17, 0)).toBe(line);
    expect(quranTextService.getStockLine(17, 0)).toBe(line);
    expect(mockData.textReads).toBe(1);
  });

  it('keeps each page and line apart', () => {
    const first = quranTextService.getStockLine(17, 0);
    expect(quranTextService.getStockLine(17, 1).text).toBe('أَلَمْ تَعْلَمْ');
    expect(quranTextService.getStockLine(18, 0).text).toBe('وَدَّ كَثِيرࣱ');
    expect(quranTextService.getStockLine(17, 0)).toBe(first);
  });

  it('does not depend on the switch or on a family', () => {
    const off = quranTextService.getStockLine(17, 0);
    setStockDrawingSupported(true);
    expect(quranTextService.getStockLine(17, 0)).toBe(off);
  });

  it('is built again from the text served after clearCaches', () => {
    const before = quranTextService.getStockLine(17, 0);
    // Another rewayah's text for the same line.
    setPage(17, [{text: `${MARK}مَا نُنسِخْ مِنْ ءَايَةٍ`}]);
    expect(quranTextService.getStockLine(17, 0)).toBe(before);

    quranTextService.clearCaches();

    const after = quranTextService.getStockLine(17, 0);
    expect(after).not.toBe(before);
    expect(after.text).toBe(`${MARK} مَا نُنسِخْ مِنْ ءَايَةٍ`);
    // clearCaches still drops the page layouts with the line caches.
    expect(mockLayouts.clears).toBe(1);
  });

  it('gives a line past the end of the page an empty stock line', () => {
    const line = quranTextService.getStockLine(17, 9);
    expect(line.text).toBe('');
    expect(line.insertedSpaces).toEqual([]);
    expect(line.info.wordInfos).toEqual([]);
  });
});
