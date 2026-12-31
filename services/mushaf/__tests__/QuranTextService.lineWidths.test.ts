// @ai-generated
/**
 * Line widths of the short lines on the last pages: each entry must name the
 * line the layout centres. 600:10 (`وَمَآ أَدْرَىٰكَ مَا هِيَهْ`) is the centred
 * line of page 600; the entry used to name 600:9, a full line.
 *
 * The widths are those of the lines the pages are set on
 * (DigitalKhattDataService.servedLineLayout): the 1441H print's lines
 * (Madani 1441) begin 600:10 one word later, so it is narrower there, and
 * IndoPak's own lines have the reference's widths, on either path and in
 * either family. A stand-in service without servedLineLayout reads as the
 * 1421H lines.
 */
import type {MushafLineLayout} from '../mushafLineLayout';

let mockServedLineLayout: MushafLineLayout | undefined = '1421';

jest.mock('../DigitalKhattDataService', () => {
  const line = (line_number: number, is_centered: 0 | 1) => ({
    page_number: 600,
    line_number,
    line_type: 'ayah',
    is_centered,
    first_word_id: 1,
    last_word_id: 2,
    surah_number: 101,
  });
  const lines = Array.from({length: 15}, (_, i) =>
    line(i + 1, i + 1 === 10 ? 1 : 0),
  );
  return {
    digitalKhattDataService: {
      getPageLines: () => lines,
      get servedLineLayout() {
        return mockServedLineLayout;
      },
    },
  };
});

import {setStockDrawingSupported} from '../dkStockLayout';
import {quranTextService} from '../QuranTextService';

afterEach(() => {
  mockServedLineLayout = '1421';
  setStockDrawingSupported(false);
});

describe('QuranTextService line widths', () => {
  it('narrows the line page 600 centres, not the full line before it', () => {
    // getLineInfo takes a 0-based line index.
    expect(quranTextService.getLineInfo(600, 9)).toMatchObject({
      lineWidthRatio: 0.84,
      isCentered: true,
    });
    expect(quranTextService.getLineInfo(600, 8)).toMatchObject({
      lineWidthRatio: 1,
      isCentered: false,
    });
  });

  it('narrows it to its own width on the 1441H print lines', () => {
    mockServedLineLayout = '1441';
    // Set as the 1421H line is set at 84%, less the verse-end mark that
    // opens the 1421H line.
    expect(quranTextService.getLineInfo(600, 9).lineWidthRatio).toBe(0.77);
    expect(quranTextService.getLineInfo(600, 8).lineWidthRatio).toBe(1);
    // The lines that keep their words keep their widths.
    expect(quranTextService.getLineInfo(602, 4).lineWidthRatio).toBe(0.61);
    expect(quranTextService.getLineInfo(604, 14).lineWidthRatio).toBe(0.54);
    // No width of their own on either print's lines: drawn at their natural
    // width.
    expect(quranTextService.getLineInfo(528, 8).lineWidthRatio).toBe(1);
    expect(quranTextService.getLineInfo(602, 10).lineWidthRatio).toBe(1);
  });

  it("gives a stock family the widths of the served print's lines", () => {
    setStockDrawingSupported(true);
    const width = (page: number, lineIndex: number) =>
      quranTextService.getLineInfo(page, lineIndex, 'DigitalKhattV2')
        .lineWidthRatio;
    expect([width(528, 8), width(600, 9), width(602, 10)]).toEqual([
      0.52, 0.71, 0.86,
    ]);
    expect(width(604, 14)).toBe(0.45);

    mockServedLineLayout = '1441';
    expect([width(528, 8), width(600, 9), width(602, 10)]).toEqual([
      0.45, 0.63, 0.73,
    ]);
    expect(width(604, 14)).toBe(0.43);
  });

  it("gives IndoPak's own lines their measured widths, in either family", () => {
    mockServedLineLayout = 'indopak';
    // 255:4: 0.77 in INDOPAK_LINE_WIDTHS, measured on the reference
    // renderings; no Madani table has it.
    const width = (fontFamily?: string) =>
      quranTextService.getLineInfo(255, 3, fontFamily).lineWidthRatio;
    setStockDrawingSupported(true);
    expect(width('DigitalKhattIndoPak')).toBe(0.77);
    expect(width('DigitalKhattV2')).toBe(0.77);
    // The older path reads the same widths.
    setStockDrawingSupported(false);
    expect(width('DigitalKhattIndoPak')).toBe(0.77);
    expect(width('DigitalKhattV2')).toBe(0.77);
    expect(width()).toBe(0.77);
    // The Madani widths are not read on them.
    expect(quranTextService.getLineInfo(600, 9).lineWidthRatio).toBe(1);

    mockServedLineLayout = '1421';
    expect(width()).toBe(1);
    setStockDrawingSupported(true);
    expect(width('DigitalKhattV2')).toBe(1);
  });

  it('reads a stand-in service without servedLineLayout as the 1421H lines', () => {
    mockServedLineLayout = undefined;
    expect(quranTextService.getLineInfo(600, 9).lineWidthRatio).toBe(0.84);
    expect(quranTextService.getLineInfo(604, 14).lineWidthRatio).toBe(0.54);
    setStockDrawingSupported(true);
    expect(
      quranTextService.getLineInfo(600, 9, 'DigitalKhattV2').lineWidthRatio,
    ).toBe(0.71);
  });
});
