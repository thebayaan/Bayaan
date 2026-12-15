// @ai-generated
/**
 * The numbers and text rules of the stock DigitalKhatt layout
 * (dkStockLayout.ts): the switch that turns it on for a font family, the
 * widths of the lines the layout centres, the space the stock text has after
 * a rub' el hizb mark, the index maps between a line text and its stock
 * text, and the spacing and lengthening rules measured on the reference
 * pages.
 */

import {
  INDOPAK_FAMILY,
  INDOPAK_MIN_LINE_PITCH,
  RLO,
  STOCK_BASMALA_SIZE,
  STOCK_LINE_UNITS,
  STOCK_DAMMATAN_GAP_KERN,
  STOCK_MIN_LINE_PITCH,
  followsRubElHizb,
  isInnerWordSpace,
  setStockDrawingSupported,
  stockFamilies,
  stockLineText,
  stockLineWidthRatio,
  stockMinLinePitch,
  stockNarrowedLengthenings,
  stockSpaceKern,
  toSourceIndex,
  toStockIndex,
  usesStockLayout,
} from '../dkStockLayout';
import type {MushafLineLayout} from '../mushafLineLayout';
import {loadPageLineRows} from '../mushafTables';
import {INDOPAK_LINE_WIDTHS} from '../mushafTablesIndoPak.generated';

type StockLayoutModule = typeof import('../dkStockLayout');

/** ARABIC START OF RUB EL HIZB. */
const MARK = '۞';

// The switch is state of the module: no test may leave it on.
afterEach(() => {
  setStockDrawingSupported(false);
});

describe('the constants', () => {
  it('are the reference numbers of a 15-line Madani page', () => {
    expect(STOCK_LINE_UNITS).toBe(16400);
    expect(STOCK_BASMALA_SIZE).toBe(0.9);
    expect(STOCK_MIN_LINE_PITCH).toBe(1.683);
  });

  it('RLO is the one RIGHT-TO-LEFT OVERRIDE character', () => {
    expect(RLO).toBe('\u202e');
    expect(RLO).toHaveLength(1);
  });
});

describe('the least line distance of a family', () => {
  it('is 1.8 em for the IndoPak family, whose marks reach further below a line', () => {
    expect(INDOPAK_MIN_LINE_PITCH).toBe(1.8);
    expect(stockMinLinePitch(INDOPAK_FAMILY)).toBe(INDOPAK_MIN_LINE_PITCH);
  });

  it('is 1.683 em for every other family', () => {
    for (const family of [
      'DigitalKhattV2',
      'DigitalKhattV1',
      'digitalkhattindopak',
      '',
      undefined,
    ]) {
      expect(stockMinLinePitch(family)).toBe(STOCK_MIN_LINE_PITCH);
    }
  });

  it('does not depend on the switch', () => {
    setStockDrawingSupported(true);
    expect(stockMinLinePitch(INDOPAK_FAMILY)).toBe(1.8);
    expect(stockMinLinePitch('DigitalKhattV2')).toBe(1.683);
  });
});

describe('the switch', () => {
  it('is off in a module that was just loaded, for every family', () => {
    let fresh: StockLayoutModule | undefined;
    jest.isolateModules(() => {
      fresh = require('../dkStockLayout') as StockLayoutModule;
    });
    expect(fresh?.usesStockLayout('DigitalKhattV2')).toBe(false);
    expect(fresh?.usesStockLayout('DigitalKhattV1')).toBe(false);
    expect(fresh?.usesStockLayout('DigitalKhattIndoPak')).toBe(false);
  });

  it('turns the stock layout on for the Madani 1421 and IndoPak families only', () => {
    setStockDrawingSupported(true);
    expect(usesStockLayout('DigitalKhattV2')).toBe(true);
    expect(usesStockLayout('DigitalKhattIndoPak')).toBe(true);
    for (const family of [
      'DigitalKhattV1',
      'DigitalKhatt',
      'digitalkhattv2',
      'digitalkhattindopak',
      '',
      undefined,
    ]) {
      expect(usesStockLayout(family)).toBe(false);
    }
  });

  it('turns it off again', () => {
    setStockDrawingSupported(true);
    setStockDrawingSupported(false);
    expect(usesStockLayout('DigitalKhattV2')).toBe(false);
    expect(usesStockLayout('DigitalKhattIndoPak')).toBe(false);
  });

  it('turns it on for the families named, of its own only', () => {
    setStockDrawingSupported(['DigitalKhattIndoPak', 'DigitalKhattV1']);
    expect(usesStockLayout('DigitalKhattIndoPak')).toBe(true);
    expect(usesStockLayout('DigitalKhattV2')).toBe(false);
    expect(usesStockLayout('DigitalKhattV1')).toBe(false);

    setStockDrawingSupported(['DigitalKhattV2']);
    expect(usesStockLayout('DigitalKhattV2')).toBe(true);
    expect(usesStockLayout('DigitalKhattIndoPak')).toBe(false);

    setStockDrawingSupported([]);
    expect(usesStockLayout('DigitalKhattV2')).toBe(false);
  });

  it('names its families whether it is on or off', () => {
    expect(stockFamilies()).toEqual(['DigitalKhattV2', 'DigitalKhattIndoPak']);
    setStockDrawingSupported(true);
    expect(stockFamilies()).toEqual(['DigitalKhattV2', 'DigitalKhattIndoPak']);
    expect(INDOPAK_FAMILY).toBe('DigitalKhattIndoPak');
  });
});

describe('the widths of the centred lines', () => {
  // The ayah lines the 15-line layout centres (`is_centered` of
  // digital-khatt-15-lines.db, read 2026-12-02): "page:line", both 1-indexed.
  const CENTRED_LINES = [
    '1:2',
    '1:3',
    '1:4',
    '1:5',
    '1:6',
    '1:7',
    '1:8',
    '2:3',
    '2:4',
    '2:5',
    '2:6',
    '2:7',
    '2:8',
    '255:2',
    '528:9',
    '534:6',
    '545:6',
    '586:1',
    '593:2',
    '594:5',
    '600:10',
    '602:5',
    '602:11',
    '602:15',
    '603:10',
    '603:15',
    '604:4',
    '604:9',
    '604:14',
    '604:15',
  ];

  function tabledLines(): string[] {
    const tabled: string[] = [];
    for (let page = 1; page <= 604; page++) {
      for (let line = 1; line <= 15; line++) {
        if (stockLineWidthRatio(page, line) !== 1) {
          tabled.push(`${page}:${line}`);
        }
      }
    }
    return tabled;
  }

  it('has a width for each of the 30 lines the layout centres, and for no other', () => {
    expect(CENTRED_LINES).toHaveLength(30);
    expect(tabledLines()).toEqual(CENTRED_LINES);
  });

  it('gives each of them a share of the line, in hundredths', () => {
    for (const key of CENTRED_LINES) {
      const [page, line] = key.split(':').map(Number);
      const ratio = stockLineWidthRatio(page, line);
      expect(ratio).toBeGreaterThan(0);
      expect(ratio).toBeLessThan(1);
      expect(Math.abs(ratio * 100 - Math.round(ratio * 100))).toBeLessThan(
        1e-9,
      );
    }
  });

  it.each([
    [1, 2, 0.61],
    [1, 5, 0.9],
    [1, 8, 0.46],
    [2, 3, 0.84],
    [2, 8, 0.45],
    [255, 2, 0.74],
    [586, 1, 0.8],
    [600, 10, 0.71],
    [602, 11, 0.86],
    [604, 15, 0.45],
  ])('page %i line %i is %f of the line', (page, line, ratio) => {
    expect(stockLineWidthRatio(page, line)).toBe(ratio);
  });

  it('is keyed by the line number of the layout, which starts at 1', () => {
    // 600:10 is the line the layout centres; a 0-based index would name the
    // full line after it, or the one before it.
    expect(stockLineWidthRatio(600, 9)).toBe(1);
    expect(stockLineWidthRatio(600, 11)).toBe(1);
  });

  it('is 1 for every other line, and for a line no page has', () => {
    expect(stockLineWidthRatio(1, 1)).toBe(1);
    expect(stockLineWidthRatio(3, 1)).toBe(1);
    expect(stockLineWidthRatio(300, 8)).toBe(1);
    expect(stockLineWidthRatio(604, 16)).toBe(1);
    expect(stockLineWidthRatio(0, 0)).toBe(1);
    expect(stockLineWidthRatio(605, 2)).toBe(1);
  });

  it('does not depend on the switch', () => {
    setStockDrawingSupported(true);
    expect(stockLineWidthRatio(600, 10)).toBe(0.71);
    setStockDrawingSupported(false);
    expect(stockLineWidthRatio(600, 10)).toBe(0.71);
  });

  it('are those of the 1421H lines when the caller names them', () => {
    for (let page = 1; page <= 604; page++) {
      for (let line = 1; line <= 15; line++) {
        expect(stockLineWidthRatio(page, line, '1421')).toBe(
          stockLineWidthRatio(page, line),
        );
      }
    }
  });

  describe('on the lines of the 1441H print (Madani 1441)', () => {
    // The widths measured on the reference renderings of the 1441H pages.
    const MEASURED: [string, number][] = [
      ['255:2', 0.68],
      ['528:9', 0.45],
      ['534:6', 0.66],
      ['545:6', 0.66],
      ['586:1', 0.78],
      ['593:2', 0.74],
      ['594:5', 0.62],
      ['600:10', 0.63],
      ['602:5', 0.54],
      ['602:11', 0.73],
      ['602:15', 0.45],
      ['603:10', 0.57],
      ['603:15', 0.54],
      ['604:4', 0.48],
      ['604:9', 0.48],
      ['604:14', 0.58],
      ['604:15', 0.43],
    ];

    it('has a width for the same 30 lines, and for no other', () => {
      const tabled: string[] = [];
      for (let page = 1; page <= 604; page++) {
        for (let line = 1; line <= 15; line++) {
          if (stockLineWidthRatio(page, line, '1441') !== 1) {
            tabled.push(`${page}:${line}`);
          }
        }
      }
      expect(tabled).toEqual(CENTRED_LINES);
    });

    it('keeps the 1421H width of the 13 lines of pages 1 and 2', () => {
      const measured = new Set(MEASURED.map(([key]) => key));
      const kept = CENTRED_LINES.filter(key => !measured.has(key));
      expect(kept).toHaveLength(13);
      for (const key of kept) {
        const [page, line] = key.split(':').map(Number);
        expect(page).toBeLessThanOrEqual(2);
        expect({key, width: stockLineWidthRatio(page, line, '1441')}).toEqual({
          key,
          width: stockLineWidthRatio(page, line),
        });
      }
    });

    it('draws each of the other 17 at its measured width, narrower than the 1421H line', () => {
      expect(MEASURED).toHaveLength(17);
      for (const [key, width] of MEASURED) {
        const [page, line] = key.split(':').map(Number);
        expect({key, width: stockLineWidthRatio(page, line, '1441')}).toEqual({
          key,
          width,
        });
        expect(width).toBeLessThan(stockLineWidthRatio(page, line, '1421'));
      }
    });
  });
});

// Every width of the two Madani tables as they were before IndoPak's own
// lines were a line layout: 'indopak' leaves them as they are.
const MADANI_WIDTHS: Readonly<
  Record<'1421' | '1441', Readonly<Record<string, number>>>
> = {
  '1421': {
    '1:2': 0.61,
    '1:3': 0.81,
    '1:4': 0.9,
    '1:5': 0.9,
    '1:6': 0.9,
    '1:7': 0.77,
    '1:8': 0.46,
    '2:3': 0.84,
    '2:4': 0.9,
    '2:5': 0.9,
    '2:6': 0.9,
    '2:7': 0.79,
    '2:8': 0.45,
    '255:2': 0.74,
    '528:9': 0.52,
    '534:6': 0.7,
    '545:6': 0.72,
    '586:1': 0.8,
    '593:2': 0.77,
    '594:5': 0.65,
    '600:10': 0.71,
    '602:5': 0.6,
    '602:11': 0.86,
    '602:15': 0.49,
    '603:10': 0.58,
    '603:15': 0.56,
    '604:4': 0.52,
    '604:9': 0.51,
    '604:14': 0.6,
    '604:15': 0.45,
  },
  '1441': {
    '1:2': 0.61,
    '1:3': 0.81,
    '1:4': 0.9,
    '1:5': 0.9,
    '1:6': 0.9,
    '1:7': 0.77,
    '1:8': 0.46,
    '2:3': 0.84,
    '2:4': 0.9,
    '2:5': 0.9,
    '2:6': 0.9,
    '2:7': 0.79,
    '2:8': 0.45,
    '255:2': 0.74,
    '528:9': 0.48,
    '534:6': 0.7,
    '545:6': 0.72,
    '586:1': 0.8,
    '593:2': 0.77,
    '594:5': 0.65,
    '600:10': 0.64,
    '602:5': 0.6,
    '602:11': 0.79,
    '602:15': 0.49,
    '603:10': 0.58,
    '603:15': 0.56,
    '604:4': 0.52,
    '604:9': 0.51,
    '604:14': 0.6,
    '604:15': 0.45,
  },
};

describe('the widths of the Madani tables', () => {
  it.each(['1421', '1441'] as const)(
    'keep all 30 widths of the %s table',
    layout => {
      const table = MADANI_WIDTHS[layout];
      expect(Object.keys(table)).toHaveLength(30);
      const read = Object.fromEntries(
        Object.keys(table).map(key => {
          const [page, line] = key.split(':').map(Number);
          return [key, stockLineWidthRatio(page, line, layout)];
        }),
      );
      expect(read).toEqual(table);
    },
  );

  it('are the 1421H ones for a caller that names no line layout', () => {
    for (const key of Object.keys(MADANI_WIDTHS['1421'])) {
      const [page, line] = key.split(':').map(Number);
      expect({key, width: stockLineWidthRatio(page, line)}).toEqual({
        key,
        width: MADANI_WIDTHS['1421'][key],
      });
    }
  });
});

describe("the widths of IndoPak's own lines", () => {
  it.each([
    [1, 2, 0.56],
    [2, 2, 0.56],
    [255, 4, 0.9],
    [498, 7, 0.7],
    [610, 10, 0.7],
  ])('page %i line %i is %f of the line', (page, line, ratio) => {
    expect(stockLineWidthRatio(page, line, 'indopak')).toBe(ratio);
  });

  it('are 1 on a line with no width of its own: 467:2, which the DB centres, and 604:15', () => {
    expect(stockLineWidthRatio(467, 2, 'indopak')).toBe(1);
    expect(stockLineWidthRatio(604, 15, 'indopak')).toBe(1);
    expect(stockLineWidthRatio(604, 15, '1421')).toBe(0.45);
  });

  it('are those of INDOPAK_LINE_WIDTHS on its 56 lines, and 1 on every other line of the 610 pages', () => {
    const tabled: Record<string, number> = {};
    for (let page = 1; page <= 610; page++) {
      for (let line = 1; line <= 15; line++) {
        const width = stockLineWidthRatio(page, line, 'indopak');
        if (width !== 1) tabled[`${page}:${line}`] = width;
      }
    }
    expect(Object.keys(tabled)).toHaveLength(56);
    expect(tabled).toEqual(INDOPAK_LINE_WIDTHS);
  });

  it('give the lines the Madani tables name their IndoPak width or 1, never a Madani one', () => {
    for (const key of Object.keys(INDOPAK_LINE_WIDTHS)) {
      expect(INDOPAK_LINE_WIDTHS[key]).toBeLessThan(1);
    }
    const madani = Object.keys(MADANI_WIDTHS['1421']);
    const read = madani.map(key => {
      const [page, line] = key.split(':').map(Number);
      return {key, width: stockLineWidthRatio(page, line, 'indopak')};
    });
    expect(read).toEqual(
      madani.map(key => ({key, width: INDOPAK_LINE_WIDTHS[key] ?? 1})),
    );
    // 14 of the 30 have an IndoPak width (pages 1-2 and 602:15); the other
    // 16 have none on IndoPak's lines.
    expect(read.filter(({width}) => width === 1)).toHaveLength(16);
    expect(read.filter(({key}) => key in INDOPAK_LINE_WIDTHS)).toHaveLength(14);
  });
});

// JustService justifies a stock basmala only on a width the layout gives it.
describe('the basmala lines given a width', () => {
  it("are none of the Madani lines, and 2:2 of IndoPak's own", () => {
    const given = (layout: MushafLineLayout) =>
      loadPageLineRows(layout)
        .filter(
          row =>
            row.line_type === 'basmallah' &&
            stockLineWidthRatio(row.page_number, row.line_number, layout) !== 1,
        )
        .map(row => `${row.page_number}:${row.line_number}`);
    expect(given('1421')).toEqual([]);
    expect(given('1441')).toEqual([]);
    expect(given('indopak')).toEqual(['2:2']);
  });
});

describe('stockLineText', () => {
  it('leaves a line without the mark as it is', () => {
    const line = 'وَبَشِّرِ ٱلَّذِينَ ءَامَنُوا۟ ۝٢٥ وَعَمِلُوا۟';
    expect(stockLineText(line)).toEqual({text: line, insertedSpaces: []});
    expect(stockLineText('')).toEqual({text: '', insertedSpaces: []});
  });

  it('adds a space after a mark that opens the line, joined to its word', () => {
    // 17:1 in the words data: the mark and the word it opens are one word.
    const {text, insertedSpaces} = stockLineText(`${MARK}مَا نَنسَخْ مِنْ`);
    expect(text).toBe(`${MARK} مَا نَنسَخْ مِنْ`);
    expect(insertedSpaces).toEqual([1]);
  });

  it('adds a space after a mark inside the line', () => {
    // 5:4 ends like this: a verse number, then the mark joined to a word.
    const source = `خَٰلِدُونَ ۝٢٥ ${MARK}إِنَّ`;
    const {text, insertedSpaces} = stockLineText(source);
    const markAt = source.indexOf(MARK);
    expect(text).toBe(`خَٰلِدُونَ ۝٢٥ ${MARK} إِنَّ`);
    expect(insertedSpaces).toEqual([markAt + 1]);
    expect(text.charAt(insertedSpaces[0])).toBe(' ');
  });

  it('adds none where a space already follows the mark', () => {
    const source = `${MARK} مَا نَنسَخْ`;
    expect(stockLineText(source)).toEqual({text: source, insertedSpaces: []});
  });

  it('adds none after a mark that ends the text', () => {
    const source = `مَا نَنسَخْ ${MARK}`;
    expect(stockLineText(source)).toEqual({text: source, insertedSpaces: []});
    expect(stockLineText(MARK)).toEqual({text: MARK, insertedSpaces: []});
  });

  it('gives the index of every added space, in order', () => {
    const source = `${MARK}ab cd ${MARK}ef ${MARK} gh ${MARK}${MARK}ij`;
    const {text, insertedSpaces} = stockLineText(source);
    expect(text).toBe(`${MARK} ab cd ${MARK} ef ${MARK} gh ${MARK} ${MARK} ij`);
    // The third mark had its space already.
    expect(insertedSpaces).toEqual([1, 9, 19, 21]);
    for (const index of insertedSpaces) {
      expect(text.charAt(index)).toBe(' ');
      expect(text.charAt(index - 1)).toBe(MARK);
    }
    // Without the added spaces the text is the line text again.
    const added = new Set(insertedSpaces);
    expect([...text].filter((_, index) => !added.has(index)).join('')).toBe(
      source,
    );
  });

  it('adds no character but those spaces', () => {
    const source = `ab ${MARK}cd`;
    const {text, insertedSpaces} = stockLineText(source);
    expect(text).toHaveLength(source.length + insertedSpaces.length);
  });
});

describe('followsRubElHizb', () => {
  const text = `${MARK} ab ${MARK} cd ef`;

  it('is true for the space after a mark', () => {
    expect(followsRubElHizb(text, 1)).toBe(true);
    expect(followsRubElHizb(text, 6)).toBe(true);
  });

  it('is false for any other space', () => {
    expect(followsRubElHizb(text, 4)).toBe(false);
    expect(followsRubElHizb(text, 9)).toBe(false);
  });

  it('is false at the start of the text', () => {
    expect(followsRubElHizb(text, 0)).toBe(false);
    expect(followsRubElHizb(` ${MARK}`, 0)).toBe(false);
  });
});

describe('the index maps between a line text and its stock text', () => {
  const LINES: [name: string, source: string][] = [
    ['no mark', 'مَا نَنسَخْ ۝١٠٥ مِنْ ءَايَةٍ'],
    ['a mark that opens the line', `${MARK}مَا نَنسَخْ مِنْ ءَايَةٍ`],
    ['a mark inside the line', `خَٰلِدُونَ ۝٢٥ ${MARK}إِنَّ ٱللَّهَ`],
    ['two marks', `${MARK}مَا نَنسَخْ ۝١٠٥ ${MARK}مِنْ ءَايَةٍ`],
    ['two marks in a row', `ab ${MARK}${MARK}cd`],
    ['a mark that ends the line', `مَا نَنسَخْ ${MARK}`],
  ];

  describe.each(LINES)('on a line with %s', (_name, source) => {
    const {text, insertedSpaces} = stockLineText(source);

    it('toStockIndex finds every character of the line text in the stock text', () => {
      for (let index = 0; index < source.length; index++) {
        const stockIndex = toStockIndex(insertedSpaces, index);
        expect(text.charAt(stockIndex)).toBe(source.charAt(index));
      }
    });

    it('toSourceIndex takes every stock index back to its line text index', () => {
      for (let index = 0; index < source.length; index++) {
        expect(
          toSourceIndex(insertedSpaces, toStockIndex(insertedSpaces, index)),
        ).toBe(index);
      }
    });

    it('toStockIndex takes every stock index but an added space back to itself', () => {
      const added = new Set(insertedSpaces);
      for (let stockIndex = 0; stockIndex < text.length; stockIndex++) {
        if (added.has(stockIndex)) continue;
        expect(
          toStockIndex(
            insertedSpaces,
            toSourceIndex(insertedSpaces, stockIndex),
          ),
        ).toBe(stockIndex);
      }
    });

    it('an added space gives the mark before it', () => {
      for (const stockIndex of insertedSpaces) {
        const sourceIndex = toSourceIndex(insertedSpaces, stockIndex);
        expect(source.charAt(sourceIndex)).toBe(MARK);
        expect(sourceIndex).toBe(toSourceIndex(insertedSpaces, stockIndex - 1));
      }
    });

    it('both keep the order of the characters', () => {
      for (let index = 1; index < source.length; index++) {
        expect(toStockIndex(insertedSpaces, index)).toBeGreaterThan(
          toStockIndex(insertedSpaces, index - 1),
        );
      }
      for (let stockIndex = 1; stockIndex < text.length; stockIndex++) {
        expect(
          toSourceIndex(insertedSpaces, stockIndex),
        ).toBeGreaterThanOrEqual(toSourceIndex(insertedSpaces, stockIndex - 1));
      }
    });

    it('the end of the line text is the end of the stock text', () => {
      // A range ends one past its last character.
      expect(toStockIndex(insertedSpaces, source.length)).toBe(text.length);
      expect(toSourceIndex(insertedSpaces, text.length)).toBe(source.length);
    });
  });

  it('a line without a mark keeps every index', () => {
    for (const index of [0, 1, 7, 40]) {
      expect(toStockIndex([], index)).toBe(index);
      expect(toSourceIndex([], index)).toBe(index);
    }
  });

  it('shifts by one for each mark before the character', () => {
    // `${MARK}ab ${MARK}cd`: the marks sit at 0 and 4 of the line text.
    const {insertedSpaces} = stockLineText(`${MARK}ab ${MARK}cd`);
    expect(insertedSpaces).toEqual([1, 6]);
    expect(
      [0, 1, 2, 3, 4, 5, 6].map(i => toStockIndex(insertedSpaces, i)),
    ).toEqual([0, 2, 3, 4, 5, 7, 8]);
    expect(
      [0, 1, 2, 3, 4, 5, 6, 7, 8].map(i => toSourceIndex(insertedSpaces, i)),
    ).toEqual([0, 0, 1, 2, 3, 4, 4, 5, 6]);
  });
});

describe('stockSpaceKern', () => {
  /** ARABIC END OF AYAH. */
  const END = '\u06dd';
  /** ARABIC OPEN DAMMATAN. */
  const OPEN_DAMMATAN = '\u08f1';
  const spaceOf = (text: string) => text.indexOf(' ');

  it('narrows the space before a verse number after a teh marbuta standing alone under an open dammatan', () => {
    // 80:40, page 585: the reh before the teh marbuta does not join it.
    const text = `غَبَرَة${OPEN_DAMMATAN} ${END}٤٠`;
    expect(stockSpaceKern(text, spaceOf(text))).toBe(STOCK_DAMMATAN_GAP_KERN);
    expect(STOCK_DAMMATAN_GAP_KERN).toBe(70);
  });

  it('narrows it after a hamza standing alone, and under a damma with a small high meem', () => {
    const hamza = `سَوَا\u034f\u0653ء${OPEN_DAMMATAN} ${END}٦`;
    const meem = `غَبَرَةُ\u06e2 ${END}٤٠`;
    expect(stockSpaceKern(hamza, spaceOf(hamza))).toBe(70);
    expect(stockSpaceKern(meem, spaceOf(meem))).toBe(70);
  });

  it('leaves it where the letter before joins the teh marbuta', () => {
    const text = `رَحْمَة${OPEN_DAMMATAN} ${END}٧`;
    expect(stockSpaceKern(text, spaceOf(text))).toBe(0);
  });

  it('leaves it under another mark, or before anything but a verse number', () => {
    const damma = `غَبَرَةُ ${END}٤٠`;
    const word = `غَبَرَة${OPEN_DAMMATAN} تَرْهَقُهَا`;
    expect(stockSpaceKern(damma, spaceOf(damma))).toBe(0);
    expect(stockSpaceKern(word, spaceOf(word))).toBe(0);
  });

  it('is 0 for a character that is not a space', () => {
    const text = `غَبَرَة${OPEN_DAMMATAN} ${END}٤٠`;
    expect(stockSpaceKern(text, 0)).toBe(0);
    expect(stockSpaceKern(text, text.indexOf(END))).toBe(0);
  });
});

describe('isInnerWordSpace', () => {
  // 37:130 as the Hafs text writes it, page 451.
  const ILYASIN =
    'سَلَٰمٌ عَلَىٰٓ \u0627\u0655\u034f\u0650\u0644\u0652 يَاسِينَ';
  const inner = ILYASIN.lastIndexOf(' ');

  it('is true for the space inside the word of 37:130', () => {
    expect(isInnerWordSpace(ILYASIN, inner)).toBe(true);
    // The form with a hamza below written as one letter too.
    const precomposed = '\u0625\u0650\u0644\u0652 يَاسِينَ';
    expect(isInnerWordSpace(precomposed, 4)).toBe(true);
  });

  it('is false for every other space of the line', () => {
    const others = [...ILYASIN].flatMap((char, index) =>
      char === ' ' && index !== inner ? [index] : [],
    );
    expect(others).toHaveLength(2);
    for (const index of others) {
      expect(isInnerWordSpace(ILYASIN, index)).toBe(false);
    }
  });

  it('is false where the rewayah reads two words', () => {
    const text = 'ءَالِ يَاسِينَ';
    expect(isInnerWordSpace(text, text.indexOf(' '))).toBe(false);
  });

  it('is false before any word but the second part', () => {
    const text = '\u0627\u0655\u034f\u0650\u0644\u0652 مُوسَىٰ';
    expect(isInnerWordSpace(text, text.indexOf(' '))).toBe(false);
  });
});

describe('stockNarrowedLengthenings', () => {
  const at = (text: string, char: string) => text.indexOf(char);

  it('lengthens a tah after a joining letter with a dagger alef, one cv02 step per full 5% of narrowing', () => {
    const text = 'بِٱلْبَٰطِلِ';
    const tah = at(text, 'ط');
    expect(stockNarrowedLengthenings(text, 0.924)).toEqual(
      new Map([[tah, {name: 'cv02', value: 1}]]),
    );
    expect(stockNarrowedLengthenings(text, 0.879)).toEqual(
      new Map([[tah, {name: 'cv02', value: 2}]]),
    );
  });

  it('lengthens a zah the same way', () => {
    const text = 'ٱلْمَظَٰظِ';
    expect(
      stockNarrowedLengthenings(text, 0.9).get(text.lastIndexOf('ظ')),
    ).toEqual({name: 'cv02', value: 2});
  });

  it('lengthens nothing on a line narrowed by less than 5%, or not narrowed', () => {
    for (const xScale of [0.965, 0.99, 1, 1.2]) {
      expect(stockNarrowedLengthenings('بِٱلْبَٰطِلِ', xScale).size).toBe(0);
    }
  });

  it('lengthens a sad or dad after one by one cv01 step, below 0.92 only', () => {
    const sad = 'ٱلنَّٰصِحِينَ';
    const dad = 'خَٰضِعِينَ';
    expect(stockNarrowedLengthenings(sad, 0.889)).toEqual(
      new Map([[at(sad, 'ص'), {name: 'cv01', value: 1}]]),
    );
    expect(stockNarrowedLengthenings(dad, 0.909)).toEqual(
      new Map([[at(dad, 'ض'), {name: 'cv01', value: 1}]]),
    );
    expect(stockNarrowedLengthenings(sad, 0.936).size).toBe(0);
  });

  it('lengthens the alef after a hamza on a tatweel that follows the dagger alef and maddah, below 0.93 only', () => {
    const adam = 'يَٰٓـٔ\u034fَادَمُ';
    expect(stockNarrowedLengthenings(adam, 0.899)).toEqual(
      new Map([[adam.indexOf('ا'), {name: 'cv02', value: 1}]]),
    );
    expect(stockNarrowedLengthenings(adam, 0.946).size).toBe(0);
    // Without the dagger alef the tatweel is an ordinary one.
    expect(stockNarrowedLengthenings('بِـٔ\u034fَايَٰتِنَا', 0.85).size).toBe(
      0,
    );
  });

  it('lengthens nothing after a letter that does not join, or across a space', () => {
    // The reh does not reach the letter after it.
    expect(stockNarrowedLengthenings('صِرَٰطَ', 0.88).size).toBe(0);
    expect(stockNarrowedLengthenings('ٱلْخَرَّٰصُونَ', 0.88).size).toBe(0);
    expect(stockNarrowedLengthenings('بَٰ طِلِ', 0.88).size).toBe(0);
  });

  it('lengthens no other letter after a dagger alef', () => {
    expect(stockNarrowedLengthenings('خَٰلِدِينَ ٱلْإِنسَٰنُ', 0.8).size).toBe(
      0,
    );
  });

  it('lengthens each such letter of the line', () => {
    const text = 'بَٰطِلࣰا لِّلشَّيَٰطِينِ ٱلنَّٰصِحِينَ';
    const result = stockNarrowedLengthenings(text, 0.9);
    expect([...result.keys()]).toEqual([
      text.indexOf('ط'),
      text.lastIndexOf('ط'),
      text.indexOf('ص'),
    ]);
  });
});
