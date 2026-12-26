import type {SkTypeface} from '@shopify/react-native-skia';

interface MockFont {
  typeface: unknown;
  size: number;
  disposed: boolean;
  getGlyphIDs: jest.Mock;
  getGlyphWidths: jest.Mock;
  getMetrics: jest.Mock;
  dispose: jest.Mock;
}

const createdFonts: MockFont[] = [];

jest.mock('@shopify/react-native-skia', () => ({
  Skia: {
    Font: (typeface: unknown, size: number) => {
      const font: MockFont = {
        typeface,
        size,
        disposed: false,
        getGlyphIDs: jest.fn(() => [1]),
        getGlyphWidths: jest.fn(() => [250]),
        getMetrics: jest.fn(() => ({ascent: -20, descent: 5})),
        dispose: jest.fn(() => {
          font.disposed = true;
        }),
      };
      createdFonts.push(font);
      return font;
    },
  },
}));

import {
  clearSharedSurahDividerFontCache,
  getSharedSurahDividerFont,
  getSharedSurahDividerFontCacheSize,
} from '../skiaDividerFontCache';

describe('skiaDividerFontCache', () => {
  beforeEach(() => {
    clearSharedSurahDividerFontCache();
    createdFonts.length = 0;
  });

  it('reuses one cached SkFont across page turns and immediately disposes the measurement font', () => {
    const typeface = {id: 'qc-1'} as unknown as SkTypeface;

    const first = getSharedSurahDividerFont(typeface, 300, 0.4);
    expect(first).not.toBeNull();
    // 1 reference font (size 100, immediately disposed) + 1 cached scaled font
    expect(createdFonts).toHaveLength(2);
    expect(createdFonts[0].size).toBe(100);
    expect(createdFonts[0].disposed).toBe(true);
    expect(createdFonts[1].disposed).toBe(false);
    expect(createdFonts[1].size).toBeCloseTo(120);

    // Simulate 60 page turns at the same line width
    for (let page = 1; page <= 60; page++) {
      const hit = getSharedSurahDividerFont(typeface, 300, 0.4);
      expect(hit?.dividerFont).toBe(first?.dividerFont);
      expect(hit?.nameFontSize).toBeCloseTo(120 * 0.4);
    }
    // Sharing across different name scales (e.g. Player SurahDivider 0.32)
    const playerHit = getSharedSurahDividerFont(typeface, 300, 0.32);
    expect(playerHit?.dividerFont).toBe(first?.dividerFont);
    expect(playerHit?.nameFontSize).toBeCloseTo(120 * 0.32);

    // Still only the original 2 fonts ever allocated
    expect(createdFonts).toHaveLength(2);
    expect(getSharedSurahDividerFontCacheSize()).toBe(1);
  });

  it('bounds cache size without disposing evicted SkFonts that mounted surfaces may still reference', () => {
    const typeface = {id: 'qc-2'} as unknown as SkTypeface;
    const allocatedCachedFonts: MockFont[] = [];

    for (let i = 0; i < 12; i++) {
      const entry = getSharedSurahDividerFont(typeface, 200 + i * 20, 0.4);
      expect(entry).not.toBeNull();
      if (entry) {
        allocatedCachedFonts.push(entry.dividerFont as unknown as MockFont);
      }
    }

    expect(getSharedSurahDividerFontCacheSize()).toBe(6);
    // All 12 temporary measurement fonts were synchronously disposed
    const refFonts = createdFonts.filter(f => f.size === 100);
    expect(refFonts).toHaveLength(12);
    expect(refFonts.every(f => f.disposed)).toBe(true);

    // Evicted cached fonts are NOT eagerly disposed (avoids use-after-dispose
    // when another mounted surface still holds a reference from useMemo).
    expect(allocatedCachedFonts.every(f => !f.disposed)).toBe(true);
  });

  it('separates entries for distinct typeface instances at the same width', () => {
    const tf1 = {id: 'tf1'} as unknown as SkTypeface;
    const tf2 = {id: 'tf2'} as unknown as SkTypeface;

    const a = getSharedSurahDividerFont(tf1, 300);
    const b = getSharedSurahDividerFont(tf2, 300);
    expect(a?.dividerFont).not.toBe(b?.dividerFont);
    expect(getSharedSurahDividerFontCacheSize()).toBe(2);
  });
});
