// @ai-generated
interface CapturedStyle {
  fontFamilies?: string[];
  locale?: string;
  fontStyle?: {weight?: number};
}

interface CapturedParagraph {
  text: string;
  paragraphStyle: Record<string, unknown>;
  styles: CapturedStyle[];
  layout: () => void;
  getHeight: () => number;
  getLongestLine: () => number;
}

const mockSystemFamilies = ['Kohinoor Bangla', 'System', 'Helvetica Neue'];

jest.mock('@shopify/react-native-skia', () => ({
  Skia: {
    Color: (c: string) => c,
    FontMgr: {
      System: () => ({
        countFamilies: () => mockSystemFamilies.length,
        getFamilyName: (index: number) => mockSystemFamilies[index] ?? '',
      }),
    },
    ParagraphBuilder: {
      Make: (paragraphStyle: Record<string, unknown> = {}) => {
        let text = '';
        const styles: CapturedStyle[] = [];
        return {
          pushStyle: (style: CapturedStyle) => {
            styles.push(style);
          },
          pop: () => undefined,
          addText: (t: string) => {
            text += t;
          },
          build: (): CapturedParagraph => ({
            text,
            paragraphStyle,
            styles,
            layout: () => undefined,
            getHeight: () => 12,
            getLongestLine: () => 40,
          }),
        };
      },
    },
  },
  TextDirection: {RTL: 0, LTR: 1},
  TextAlign: {Center: 0, Left: 1},
}));

import {
  buildShareCardParagraphs,
  getShareCardUiFontFamilies,
} from '../buildShareCardParagraphs';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';

describe('share card multilingual font fallback', () => {
  it('includes OS system font fallback families for Bengali via Skia.FontMgr.System()', () => {
    const families = getShareCardUiFontFamilies('bn');
    expect(families).toContain('ManropeSemiBold');
    expect(families).toContain('PlexSansArabicSemiBold');
    expect(families).toContain('Kohinoor Bangla');
    expect(families).toContain('Noto Sans Bengali');
    expect(families).toContain('System');
    expect(families).toContain('sans-serif');
    // Installed OS Bengali family precedes generic fallbacks.
    expect(families.indexOf('Kohinoor Bangla')).toBeLessThan(
      families.indexOf('System'),
    );
  });

  it('prefers PlexSansArabicSemiBold ahead of ManropeSemiBold for Arabic and Urdu', () => {
    for (const lang of ['ar', 'ur'] as const) {
      const families = getShareCardUiFontFamilies(lang);
      expect(families[0]).toBe('PlexSansArabicSemiBold');
      expect(families[1]).toBe('ManropeSemiBold');
      expect(families).toContain('System');
    }
  });

  it('passes system fallback fontFamilies and locale on watermark & rewayah label paragraphs', () => {
    const elements = buildShareCardParagraphs(
      ['2:1'],
      ['نص'],
      300,
      {} as SkTypefaceFontProvider,
      false,
      true,
      null,
      'DigitalKhattV2',
      false,
      'warsh',
    );

    const rewayahPara =
      elements.rewayahLabelParagraph as unknown as CapturedParagraph;
    const wmPara = elements.watermarkParagraph as unknown as CapturedParagraph;

    expect(rewayahPara.styles[0]?.fontFamilies).toEqual(
      expect.arrayContaining([
        'ManropeSemiBold',
        'PlexSansArabicSemiBold',
        'System',
        'sans-serif',
      ]),
    );
    expect(rewayahPara.styles[0]?.locale).toBe('en');

    expect(wmPara.styles[0]?.fontFamilies).toEqual(
      expect.arrayContaining([
        'ManropeSemiBold',
        'PlexSansArabicSemiBold',
        'System',
        'sans-serif',
      ]),
    );
    expect(wmPara.styles[0]?.locale).toBe('en');
  });
});
