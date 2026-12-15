// @ai-generated
/**
 * The rendering constants of the vertical scroll
 * (continuousRenderConstants.ts). Their text geometry (the margin, the line
 * width, the letter size, and the ratio a page is justified for) is
 * dkPageGeometry's: the older layout's numbers as they were, and for a family
 * set the stock way a line of 16,400 font units, its letters sized for the
 * distance between the lines the view draws: the family's least line distance
 * (stockMinLinePitch), 1.683 em, or 1.8 em for the IndoPak text.
 */

// The reference constants live beside the text service, which loads the data
// service; nothing here reads data.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {},
}));

import {getMushafLayout, type MushafLayoutMetrics} from '../../constants';
import {
  buildRenderConstants,
  type RenderConstants,
} from '../continuousRenderConstants';
import {FONTSIZE, MARGIN, PAGE_WIDTH} from '@/services/mushaf/QuranTextService';
import {
  INDOPAK_MIN_LINE_PITCH,
  STOCK_LINE_UNITS,
  STOCK_MIN_LINE_PITCH,
} from '@/services/mushaf/dkStockLayout';

// A phone; a compact phone, whose lines are closer to each other; a tablet in
// portrait, whose page is narrower than its window.
const PHONE = getMushafLayout({width: 393, height: 852, isTablet: false});
const COMPACT_PHONE = getMushafLayout({
  width: 375,
  height: 667,
  isTablet: false,
});
const TABLET = getMushafLayout({width: 820, height: 1180, isTablet: true});
const SCREENS: [string, MushafLayoutMetrics][] = [
  ['a phone', PHONE],
  ['a compact phone', COMPACT_PHONE],
  ['a tablet', TABLET],
];

/** The text geometry the vertical view had before the stock layout. */
function olderTextGeometry(contentWidth: number) {
  const renderScale = contentWidth / PAGE_WIDTH;
  const skiaMargin = MARGIN * renderScale;
  const lineWidth = contentWidth - 2 * skiaMargin;
  const skiaFontSize = FONTSIZE * renderScale * 0.9;
  return {
    renderScale,
    skiaMargin,
    lineWidth,
    skiaFontSize,
    fontSizeLineWidthRatio: skiaFontSize / lineWidth,
  };
}

/** Font units a line of these constants holds. */
const unitsOnLine = (render: RenderConstants) =>
  (render.lineWidth * FONTSIZE) / render.skiaFontSize;

/** The constants that are no text geometry. */
function besideTheText(render: RenderConstants) {
  const {screenWidth, contentWidth, pageOffsetX, baseLineHeight} = render;
  const {renderScale, canvasMarginX} = render;
  return {
    screenWidth,
    contentWidth,
    pageOffsetX,
    baseLineHeight,
    renderScale,
    canvasMarginX,
  };
}

describe('the older layout', () => {
  it.each(SCREENS)(
    'keeps its text geometry exactly on %s',
    (_screen, metrics) => {
      const older = olderTextGeometry(metrics.contentWidth);
      // To the last bit: the ratio is part of the key a page layout is kept
      // under.
      expect(buildRenderConstants(metrics)).toMatchObject(older);
      expect(buildRenderConstants(metrics, false)).toEqual(
        buildRenderConstants(metrics),
      );
    },
  );

  it('sets a line of 18,000 units between margins of 400 on a page of 17,000', () => {
    const render = buildRenderConstants({...PHONE, contentWidth: 340});

    expect(render.renderScale).toBeCloseTo(0.02, 12);
    expect(render.skiaMargin).toBeCloseTo(8, 12);
    expect(render.lineWidth).toBeCloseTo(324, 12);
    expect(render.skiaFontSize).toBeCloseTo(18, 12);
    expect(render.fontSizeLineWidthRatio).toBeCloseTo(18 / 324, 12);
    expect(unitsOnLine(render)).toBeCloseTo(18000, 6);
  });
});

describe('a family set the stock way', () => {
  it.each(SCREENS)(
    'holds 16,400 units a line on %s, in a column in the middle of the content',
    (_screen, metrics) => {
      const render = buildRenderConstants(metrics, true);

      expect(unitsOnLine(render)).toBeCloseTo(STOCK_LINE_UNITS, 6);
      // The ratio its pages are justified for, the same on every screen.
      expect(render.fontSizeLineWidthRatio).toBe(FONTSIZE / STOCK_LINE_UNITS);
      expect(2 * render.skiaMargin + render.lineWidth).toBeCloseTo(
        metrics.contentWidth,
        9,
      );
    },
  );

  it.each([
    ['a phone', PHONE],
    ['a tablet', TABLET],
  ])(
    'keeps the column of the older layout on %s, its letters larger by 18,000 / 16,400',
    (_screen, metrics) => {
      const older = buildRenderConstants(metrics);
      const render = buildRenderConstants(metrics, true);

      expect(render.skiaMargin).toBe(older.skiaMargin);
      expect(render.lineWidth).toBe(older.lineWidth);
      expect(render.skiaFontSize / older.skiaFontSize).toBeCloseTo(
        18000 / 16400,
        9,
      );
    },
  );

  it('sizes the letters for lines closer than 1.683 em, and narrows the column with them', () => {
    const older = buildRenderConstants(COMPACT_PHONE);
    const render = buildRenderConstants(COMPACT_PHONE, true);

    // The lines of this screen: (667 - 95 - 70) / 15 px apart, closer than a
    // tenth of the content width.
    expect(render.baseLineHeight).toBeCloseTo(502 / 15, 9);
    expect(render.baseLineHeight).toBeLessThan(0.1 * render.contentWidth);

    expect(render.skiaFontSize).toBeCloseTo(
      render.baseLineHeight / STOCK_MIN_LINE_PITCH,
      9,
    );
    // Between the older size and the size that fills the older column.
    expect(render.skiaFontSize).toBeGreaterThan(older.skiaFontSize);
    expect(render.skiaFontSize).toBeLessThan(
      (older.lineWidth * FONTSIZE) / STOCK_LINE_UNITS,
    );
    expect(render.lineWidth).toBeLessThan(older.lineWidth);
    expect(render.skiaMargin).toBeGreaterThan(older.skiaMargin);
  });

  it('never sets the letters under the size of the older layout', () => {
    // Lines 20 px apart: 1.683 em of a size far under the older one.
    const metrics = {...PHONE, baseLineHeight: 20};
    const older = buildRenderConstants(metrics);
    const render = buildRenderConstants(metrics, true);

    expect(render.baseLineHeight).toBe(20);
    expect(render.skiaFontSize).toBe(older.skiaFontSize);
    expect(unitsOnLine(render)).toBeCloseTo(STOCK_LINE_UNITS, 6);
  });

  it.each(SCREENS)(
    'changes the text geometry only, on %s',
    (_screen, metrics) => {
      expect(besideTheText(buildRenderConstants(metrics, true))).toEqual(
        besideTheText(buildRenderConstants(metrics)),
      );
    },
  );
});

describe('the IndoPak family, whose marks reach further below a line', () => {
  it('sizes its letters for 1.8 em between lines on a phone, where the Madani text keeps its full size', () => {
    const madani = buildRenderConstants(PHONE, true);
    const indoPak = buildRenderConstants(PHONE, true, INDOPAK_MIN_LINE_PITCH);

    // The lines of this screen: 37.7 px apart, 1.72 em of the full size.
    const pitch = madani.baseLineHeight / madani.skiaFontSize;
    expect(pitch).toBeGreaterThan(STOCK_MIN_LINE_PITCH);
    expect(pitch).toBeLessThan(INDOPAK_MIN_LINE_PITCH);
    expect(buildRenderConstants(PHONE, true, STOCK_MIN_LINE_PITCH)).toEqual(
      madani,
    );

    expect(indoPak.skiaFontSize).toBeCloseTo(
      indoPak.baseLineHeight / INDOPAK_MIN_LINE_PITCH,
      9,
    );
    expect(indoPak.skiaFontSize).toBeLessThan(madani.skiaFontSize);
    expect(indoPak.lineWidth).toBeLessThan(madani.lineWidth);
    expect(unitsOnLine(indoPak)).toBeCloseTo(STOCK_LINE_UNITS, 6);
    // The same ratio: one justification of a page serves both sizes.
    expect(indoPak.fontSizeLineWidthRatio).toBe(madani.fontSizeLineWidthRatio);
    expect(besideTheText(indoPak)).toEqual(besideTheText(madani));
  });

  it('keeps the size of the older layout as its floor, on a compact phone', () => {
    // 33.5 px between lines: 1.8 em of 18.6 px, under the older 19.4.
    const older = buildRenderConstants(COMPACT_PHONE);
    const indoPak = buildRenderConstants(
      COMPACT_PHONE,
      true,
      INDOPAK_MIN_LINE_PITCH,
    );

    expect(indoPak.baseLineHeight / INDOPAK_MIN_LINE_PITCH).toBeLessThan(
      older.skiaFontSize,
    );
    expect(indoPak.skiaFontSize).toBe(older.skiaFontSize);
  });

  it.each(SCREENS)(
    'leaves the older layout as it was, on %s',
    (_screen, metrics) => {
      expect(
        buildRenderConstants(metrics, false, INDOPAK_MIN_LINE_PITCH),
      ).toEqual(buildRenderConstants(metrics));
    },
  );
});
