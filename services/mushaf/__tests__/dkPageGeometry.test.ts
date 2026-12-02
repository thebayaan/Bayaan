// @ai-generated
/**
 * Where the text column of a DigitalKhatt page sits and how large its letters
 * are (dkPageGeometry.ts).
 *
 * The older layout keeps its numbers to the last bit: its
 * `fontSizeLineWidthRatio` is part of the key every page layout is cached
 * under. The stock layout sets a line of STOCK_LINE_UNITS in the same column,
 * and sizes its letters (and the column) down where the page's lines are too
 * close to each other for them: closer than the family's least line distance
 * (stockMinLinePitch), 1.683 em, or 1.8 em for the IndoPak text.
 */

// The reference constants live beside the text service, which loads the data
// service; nothing here reads data.
jest.mock('../DigitalKhattDataService', () => ({digitalKhattDataService: {}}));

import {dkPageGeometry, type DkPageGeometry} from '../dkPageGeometry';
import {FONTSIZE, MARGIN, PAGE_WIDTH} from '../QuranTextService';
import {
  INDOPAK_MIN_LINE_PITCH,
  STOCK_LINE_UNITS,
  STOCK_MIN_LINE_PITCH,
} from '../dkStockLayout';

/** The expressions SkiaPage, the vertical view and the page icon each had. */
function olderGeometry(contentWidth: number): DkPageGeometry {
  const scale = contentWidth / PAGE_WIDTH;
  const margin = MARGIN * scale;
  const lineWidth = contentWidth - 2 * margin;
  const fontSize = FONTSIZE * scale * 0.9;
  return {
    scale,
    margin,
    lineWidth,
    fontSize,
    fontSizeLineWidthRatio: fontSize / lineWidth,
  };
}

/** Font units a line of this geometry holds. */
const unitsOnLine = (geometry: DkPageGeometry) =>
  (geometry.lineWidth * FONTSIZE) / geometry.fontSize;

// A phone, a small phone, a tablet column, the page icon, the reference page.
const WIDTHS = [384, 320, 390.4, 744, 1024, 61.32, 17000];

describe('the older layout', () => {
  it.each(WIDTHS)('keeps its numbers exactly at a width of %p', width => {
    expect(dkPageGeometry(width, false)).toEqual(olderGeometry(width));
  });

  it('is the reference page at 17,000 px: margins of 400, a line of 18,000 units', () => {
    const geometry = dkPageGeometry(17000, false);
    expect(geometry).toEqual({
      scale: 1,
      margin: 400,
      lineWidth: 16200,
      fontSize: 900,
      fontSizeLineWidthRatio: 900 / 16200,
    });
    expect(unitsOnLine(geometry)).toBeCloseTo(18000, 6);
  });

  it.each([0.1, 10, 36, 40, 1000])(
    'does not read a line pitch of %p',
    linePitch => {
      for (const width of WIDTHS) {
        expect(dkPageGeometry(width, false, linePitch)).toEqual(
          olderGeometry(width),
        );
      }
    },
  );
});

describe('the stock layout, where the lines leave the letters room', () => {
  it.each(WIDTHS)(
    'sets 16,400 units on the line of the same column at a width of %p',
    width => {
      const older = olderGeometry(width);
      const stock = dkPageGeometry(width, true);
      expect(stock.scale).toBe(older.scale);
      expect(stock.margin).toBe(older.margin);
      expect(stock.lineWidth).toBe(older.lineWidth);
      expect(stock.fontSize * 16.4).toBeCloseTo(stock.lineWidth, 9);
      expect(unitsOnLine(stock)).toBeCloseTo(STOCK_LINE_UNITS, 6);
    },
  );

  it('draws the letters larger by 18,000 / 16,400', () => {
    for (const width of WIDTHS) {
      expect(
        dkPageGeometry(width, true).fontSize / olderGeometry(width).fontSize,
      ).toBeCloseTo(18000 / 16400, 12);
    }
  });

  it('names one ratio for every screen: the font size over 16,400 units', () => {
    for (const width of WIDTHS) {
      for (const linePitch of [undefined, 1, width * 0.08, width]) {
        expect(
          dkPageGeometry(width, true, linePitch).fontSizeLineWidthRatio,
        ).toBe(FONTSIZE / STOCK_LINE_UNITS);
      }
    }
    expect(FONTSIZE / STOCK_LINE_UNITS).toBe(1000 / 16400);
  });

  it.each([undefined, 0, -12, NaN])(
    'takes a line pitch of %p as none given',
    linePitch => {
      expect(dkPageGeometry(384, true, linePitch)).toEqual(
        dkPageGeometry(384, true),
      );
    },
  );

  it('keeps the full size while the pitch is 1.683 em of it or more', () => {
    const full = dkPageGeometry(384, true);
    // 40 px between lines (a phone's paged view) is 1.79 em.
    expect(40 / full.fontSize).toBeGreaterThan(STOCK_MIN_LINE_PITCH);
    expect(dkPageGeometry(384, true, 40)).toEqual(full);
    expect(dkPageGeometry(384, true, 400)).toEqual(full);
    expect(
      dkPageGeometry(384, true, full.fontSize * STOCK_MIN_LINE_PITCH + 0.01),
    ).toEqual(full);
  });
});

describe('the stock layout, where the lines are closer than 1.683 em', () => {
  // 384 px wide: the older letters are 20.33 px, the full stock ones 22.31.
  const WIDTH = 384;
  const older = olderGeometry(WIDTH);
  const full = dkPageGeometry(WIDTH, true);

  it('sizes the letters for the pitch: 1.683 em between lines', () => {
    const pitched = dkPageGeometry(WIDTH, true, 36);
    expect(pitched.fontSize).toBeCloseTo(36 / 1.683, 9);
    expect(36 / pitched.fontSize).toBeCloseTo(STOCK_MIN_LINE_PITCH, 9);
    expect(pitched.fontSize).toBeLessThan(full.fontSize);
    expect(pitched.fontSize).toBeGreaterThan(older.fontSize);
  });

  it('narrows the column with them: the line still holds 16,400 units', () => {
    const pitched = dkPageGeometry(WIDTH, true, 36);
    expect(unitsOnLine(pitched)).toBeCloseTo(STOCK_LINE_UNITS, 6);
    expect(pitched.lineWidth).toBeCloseTo(pitched.fontSize * 16.4, 9);
    expect(pitched.lineWidth).toBeLessThan(full.lineWidth);
  });

  it('keeps the narrowed column in the middle of the content', () => {
    const pitched = dkPageGeometry(WIDTH, true, 36);
    expect(pitched.margin * 2 + pitched.lineWidth).toBeCloseTo(WIDTH, 9);
    expect(pitched.margin).toBeGreaterThan(full.margin);
    // `scale` stays the px of a unit of the 17,000-unit page.
    expect(pitched.scale).toBe(older.scale);
  });

  it('never sets the letters under the size of the older layout', () => {
    // 30 px between lines would ask for 17.8 px letters.
    expect(30 / STOCK_MIN_LINE_PITCH).toBeLessThan(older.fontSize);
    for (const linePitch of [30, 12, 0.5]) {
      const pitched = dkPageGeometry(WIDTH, true, linePitch);
      expect(pitched.fontSize).toBe(older.fontSize);
      expect(unitsOnLine(pitched)).toBeCloseTo(STOCK_LINE_UNITS, 6);
      expect(pitched.margin * 2 + pitched.lineWidth).toBeCloseTo(WIDTH, 9);
    }
  });

  it('at the older size, the line is 16,400 / 18,000 of the older line', () => {
    const pitched = dkPageGeometry(WIDTH, true, 30);
    expect(pitched.lineWidth / older.lineWidth).toBeCloseTo(16400 / 18000, 12);
  });

  it('goes from the older size to the full size as the pitch grows, never past either', () => {
    let previous = 0;
    for (let linePitch = 20; linePitch <= 50; linePitch += 0.5) {
      const {fontSize, lineWidth, margin} = dkPageGeometry(
        WIDTH,
        true,
        linePitch,
      );
      expect(fontSize).toBeGreaterThanOrEqual(previous);
      expect(fontSize).toBeGreaterThanOrEqual(older.fontSize);
      expect(fontSize).toBeLessThanOrEqual(full.fontSize);
      expect(lineWidth).toBeLessThanOrEqual(full.lineWidth);
      expect(margin).toBeGreaterThanOrEqual(full.margin);
      previous = fontSize;
    }
    expect(previous).toBe(full.fontSize);
  });

  it('has no jump where the pitch stops limiting the size', () => {
    const limit = full.fontSize * STOCK_MIN_LINE_PITCH;
    const below = dkPageGeometry(WIDTH, true, limit - 1e-6);
    expect(below.fontSize).toBeCloseTo(full.fontSize, 5);
    expect(below.lineWidth).toBeCloseTo(full.lineWidth, 4);
    expect(below.margin).toBeCloseTo(full.margin, 4);
  });
});

describe('the stock layout of a family that asks for more room between lines', () => {
  // The IndoPak text, 1.8 em (stockMinLinePitch). 384 px wide: the older
  // letters are 20.33 px, the full stock ones 22.31.
  const WIDTH = 384;
  const older = olderGeometry(WIDTH);
  const full = dkPageGeometry(WIDTH, true);
  const indoPak = (linePitch?: number) =>
    dkPageGeometry(WIDTH, true, linePitch, INDOPAK_MIN_LINE_PITCH);

  it('takes 1.683 em when no family distance is given', () => {
    for (const linePitch of [undefined, 30, 36, 38, 40, 400]) {
      expect(dkPageGeometry(WIDTH, true, linePitch)).toEqual(
        dkPageGeometry(WIDTH, true, linePitch, STOCK_MIN_LINE_PITCH),
      );
    }
  });

  it('sizes the letters for 1.8 em between lines where 1.683 em leaves them their full size', () => {
    // 38 px between lines: 1.70 em of the full size.
    expect(38 / full.fontSize).toBeGreaterThan(STOCK_MIN_LINE_PITCH);
    expect(38 / full.fontSize).toBeLessThan(INDOPAK_MIN_LINE_PITCH);
    expect(dkPageGeometry(WIDTH, true, 38)).toEqual(full);

    const pitched = indoPak(38);
    expect(pitched.fontSize).toBeCloseTo(38 / 1.8, 9);
    expect(pitched.fontSize).toBeLessThan(full.fontSize);
    expect(pitched.fontSize).toBeGreaterThan(older.fontSize);
    // The column narrows with them, in the middle of the content; the line
    // holds 16,400 units, for the same ratio.
    expect(unitsOnLine(pitched)).toBeCloseTo(STOCK_LINE_UNITS, 6);
    expect(pitched.lineWidth).toBeLessThan(full.lineWidth);
    expect(pitched.margin * 2 + pitched.lineWidth).toBeCloseTo(WIDTH, 9);
    expect(pitched.fontSizeLineWidthRatio).toBe(full.fontSizeLineWidthRatio);
  });

  it('keeps the full size where the lines are 1.8 em apart or more', () => {
    expect(indoPak()).toEqual(full);
    expect(indoPak(full.fontSize * INDOPAK_MIN_LINE_PITCH + 0.01)).toEqual(
      full,
    );
    expect(indoPak(400)).toEqual(full);
  });

  it('never sets the letters under the size of the older layout', () => {
    // 36 px between lines: 1.8 em of 20 px, under the older 20.33.
    expect(36 / INDOPAK_MIN_LINE_PITCH).toBeLessThan(older.fontSize);
    for (const linePitch of [36, 30, 0.5]) {
      expect(indoPak(linePitch).fontSize).toBe(older.fontSize);
    }
  });

  it('leaves the older layout as it was', () => {
    for (const width of WIDTHS) {
      expect(dkPageGeometry(width, false, 38, INDOPAK_MIN_LINE_PITCH)).toEqual(
        olderGeometry(width),
      );
    }
  });
});
