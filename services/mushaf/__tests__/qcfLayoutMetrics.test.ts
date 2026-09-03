/**
 * Regression guard for GH #364 — the QCF renderer rendered every page at the
 * module-level PORTRAIT constants, so a phone in landscape drew the page at
 * roughly half scale in the left half of the screen.
 *
 * The renderer is now driven by `getMushafLayout()`, exactly like the
 * DigitalKhatt renderer. These tests pin the two pure pieces that make that
 * work: the layout metrics themselves, and the width -> font-size derivation
 * that must NOT be cached per page.
 */
import {
  qcfFontSizeForContentWidth,
  QCF_FILL_RATIO,
  QCF_REF_FONT_SIZE,
} from '../qcfFontSizing';
import {
  getMushafLayout,
  calculateLineYPositions,
} from '../../../components/mushaf/constants';

// Pixel 3 — the project's reference physical device.
const PORTRAIT = {width: 392.7, height: 785.5};
const LANDSCAPE = {width: 785.5, height: 392.7};

describe('qcfFontSizeForContentWidth', () => {
  it('is linear in the content width', () => {
    const widestRef = 1234;
    const a = qcfFontSizeForContentWidth(widestRef, 400);
    const b = qcfFontSizeForContentWidth(widestRef, 800);
    expect(b).toBeCloseTo(a * 2, 6);
  });

  it('sizes the widest line to fill the content width', () => {
    const widestRef = 1000;
    const contentWidth = 500;
    const fontSize = qcfFontSizeForContentWidth(widestRef, contentWidth);
    // Width of the calibration line once rendered at `fontSize`.
    const renderedWidth = (widestRef * fontSize) / QCF_REF_FONT_SIZE;
    expect(renderedWidth).toBeCloseTo(contentWidth * QCF_FILL_RATIO, 6);
  });

  it('never divides by a zero or missing calibration width', () => {
    expect(qcfFontSizeForContentWidth(0, 500)).toBe(0);
    expect(qcfFontSizeForContentWidth(-1, 500)).toBe(0);
  });
});

describe('getMushafLayout — phone landscape vs portrait (GH #364)', () => {
  const portrait = getMushafLayout({...PORTRAIT, isTablet: false});
  const landscape = getMushafLayout({...LANDSCAPE, isTablet: false});

  it('reports a materially wider content box in landscape', () => {
    // The #364 symptom was QCF using the portrait width (~48% of landscape).
    expect(landscape.contentWidth).toBeGreaterThan(portrait.contentWidth * 1.9);
  });

  it('scales the QCF font size with the orientation', () => {
    const widestRef = 1000;
    const portraitSize = qcfFontSizeForContentWidth(
      widestRef,
      portrait.contentWidth,
    );
    const landscapeSize = qcfFontSizeForContentWidth(
      widestRef,
      landscape.contentWidth,
    );
    expect(landscapeSize).toBeGreaterThan(portraitSize * 1.9);
  });

  it('wraps the taller landscape page in a shorter scroll viewport', () => {
    // The page is taller than the screen; DKSpreadView scrolls it.
    expect(landscape.scrollContainerHeight).toBe(LANDSCAPE.height);
    expect(landscape.screenHeight).toBeGreaterThan(LANDSCAPE.height);
    expect(portrait.scrollContainerHeight).toBeUndefined();
  });
});

describe('calculateLineYPositions honours the passed metrics', () => {
  const lines = Array.from({length: 15}, () => ({line_type: 'ayah'}));

  it('spaces lines by the supplied base line height', () => {
    const positions = calculateLineYPositions(lines, 100, 1500, 100);
    expect(positions[0]).toBe(0);
    expect(positions[1]).toBe(100);
    expect(positions[14]).toBe(1400);
  });

  it('uses landscape metrics when they are supplied', () => {
    const landscape = getMushafLayout({...LANDSCAPE, isTablet: false});
    const positions = calculateLineYPositions(
      lines,
      100,
      landscape.contentHeight,
      landscape.baseLineHeight,
    );
    // Last line must sit inside the landscape content box, not the portrait one.
    expect(positions[14]).toBeCloseTo(landscape.baseLineHeight * 14, 6);
    expect(positions[14]).toBeLessThan(landscape.contentHeight);
  });
});
