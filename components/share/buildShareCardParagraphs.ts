/**
 * Builds Skia paragraph objects for the share card — reused by both the
 * preview Canvas and the offscreen capture path.
 */
import {
  Skia,
  TextDirection,
  TextAlign,
  type SkTypefaceFontProvider,
  type SkParagraph,
  type SkTypeface,
} from '@shopify/react-native-skia';
import {
  SURAH_DIVIDER_CHAR,
  getQCFSurahNameChar,
} from '@/constants/surahNameGlyphs';
import {
  CARD_CONTENT_WIDTH,
  CARD_VERSE_FONT_SIZE,
  CARD_WATERMARK_FONT_SIZE,
  CARD_WATERMARK_ICON_SIZE,
  CARD_WATERMARK_GAP,
  CARD_VERSE_LINE_HEIGHT,
  CARD_TOP_PADDING,
  CARD_HEADER_BOTTOM_GAP,
  CARD_VERSE_BOTTOM_GAP,
  CARD_BOTTOM_PADDING,
  CARD_SURAH_GAP,
  CARD_HEADER_NAME_RATIO,
  CARD_BASMALLAH_FONT_RATIO,
  CARD_BASMALLAH_BOTTOM_GAP,
  LIGHT_COLORS,
  DARK_COLORS,
  type ShareCardColors,
} from './shareCardConstants';
import {rewayahBasmalaService} from '@/services/mushaf/RewayahBasmalaService'; // @ai
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
// @ai-start
import i18n from 'i18next';
// @ai-end
import type {RewayahId} from '@/store/mushafSettingsStore';
import branding from '@/config/branding';
// @ai-start
import {isRTL, latinLetterSpacing} from '@/utils/rtl';
import {currentLanguage} from '@/i18n/language';
import {
  getLanguageConfig,
  type AppLanguage,
  type Script,
} from '@/i18n/languages';
// @ai-end

// Preferred OS system UI families per non-Latin/non-Arabic script so Skia
// resolves native glyphs (e.g. Bengali, Devanagari, Tamil, Ethiopic, CJK) via
// Skia.FontMgr.System() without bundling multi-MB UI fonts.
const SCRIPT_SYSTEM_FONT_FAMILIES: Partial<Record<Script, readonly string[]>> =
  {
    Beng: ['Kohinoor Bangla', 'Bangla Sangam MN', 'Noto Sans Bengali'],
    Deva: [
      'Kohinoor Devanagari',
      'Devanagari Sangam MN',
      'Noto Sans Devanagari',
    ],
    Taml: ['Tamil Sangam MN', 'Noto Sans Tamil'],
    Mlym: ['Malayalam Sangam MN', 'Noto Sans Malayalam'],
    Ethi: ['Kefa', 'Noto Sans Ethiopic'],
    Hans: ['PingFang SC', 'Noto Sans CJK SC', 'Noto Sans SC'],
    Thai: ['Thonburi', 'Noto Sans Thai'],
    Thaa: ['Noto Sans Thaana', 'MV Boli'],
  };

const GENERIC_SYSTEM_FAMILIES = ['System', 'sans-serif'] as const;

const systemFamilyCache = new WeakMap<object, ReadonlySet<string>>();

function getInstalledSystemFamilies(): ReadonlySet<string> | null {
  try {
    const sysMgr = Skia.FontMgr?.System?.();
    if (!sysMgr || typeof sysMgr.countFamilies !== 'function') {
      return null;
    }
    const cached = systemFamilyCache.get(sysMgr);
    if (cached) return cached;
    const count = sysMgr.countFamilies();
    const names = new Set<string>();
    for (let i = 0; i < count; i++) {
      const family = sysMgr.getFamilyName(i);
      if (family) names.add(family);
    }
    systemFamilyCache.set(sysMgr, names);
    return names;
  } catch {
    return null;
  }
}

/**
 * Resolves the Skia `fontFamilies` fallback chain for share card UI labels
 * (rewayah disclosure + watermark). Keeps Manrope for Latin and IBM Plex Sans
 * Arabic for Arabic/Urdu while appending OS system fallback families via
 * `Skia.FontMgr.System()` so Bengali and other non-Latin/non-Arabic scripts
 * never render missing-glyph tofu.
 */
export function getShareCardUiFontFamilies(
  language: AppLanguage = currentLanguage,
): string[] {
  const {uiFont, script} = getLanguageConfig(language);
  const bundled =
    uiFont === 'plexSansArabic'
      ? ['PlexSansArabicSemiBold', 'ManropeSemiBold']
      : ['ManropeSemiBold', 'PlexSansArabicSemiBold'];

  const scriptCandidates = SCRIPT_SYSTEM_FONT_FAMILIES[script] ?? [];
  const installed = getInstalledSystemFamilies();
  const matchedSystem = installed
    ? scriptCandidates.filter(name => installed.has(name))
    : [...scriptCandidates];

  const ordered = [
    ...bundled,
    ...matchedSystem,
    ...scriptCandidates,
    ...GENERIC_SYSTEM_FAMILIES,
  ];
  return [...new Set(ordered)];
}

// Reference coordinate system constants (from DigitalKhatt / QuranTextService)
const FONTSIZE = 1000;
const SPACEWIDTH = 100;

/** One visual section in the card (header + its verse text). */
interface SurahSection {
  surahNumber: number;
  verseKeys: string[];
  verseTexts: string[];
}

export interface ShareCardElements {
  /** Sections: each is a surah header + optional basmallah + verse text paragraph */
  sections: Array<{
    surahNumber: number;
    dividerParagraph: SkParagraph;
    dividerHeight: number;
    nameParagraph: SkParagraph;
    nameHeight: number;
    basmallahParagraph: SkParagraph | null;
    basmallahHeight: number;
    verseParagraph: SkParagraph;
    verseHeight: number;
  }>;
  watermarkParagraph: SkParagraph | null;
  watermarkHeight: number;
  watermarkTextWidth: number;
  watermarkIconSize: number;
  watermarkGap: number;
  /** Rendered only when rewayah !== 'hafs' — small label disclosing the
   *  reading on the share card so recipients can tell which text they're
   *  seeing. Rendered centered, above the watermark. */
  rewayahLabelParagraph: SkParagraph | null;
  rewayahLabelHeight: number;
  totalHeight: number;
  colors: ShareCardColors;
}

// @ai-start
/** Group verse keys (and their texts) by surah number, preserving order. */
function groupBySurah(
  verseKeys: readonly string[],
  verseTexts: readonly string[],
): SurahSection[] {
  const sections: SurahSection[] = [];
  let current: SurahSection | null = null;

  for (let i = 0; i < verseKeys.length; i++) {
    const vk = verseKeys[i];
    const [surahStr] = vk.split(':');
    const surahNumber = parseInt(surahStr, 10);
    const text = verseTexts[i] ?? '';
    // @ai-end

    if (!current || current.surahNumber !== surahNumber) {
      current = {surahNumber, verseKeys: [], verseTexts: []};
      sections.push(current);
    }
    current.verseKeys.push(vk);
    if (text) current.verseTexts.push(text);
  }
  return sections;
}

/** Compute the font size that makes the divider glyph span exactly `targetWidth`. */
function computeDividerFontSize(
  typeface: SkTypeface,
  targetWidth: number,
): number {
  const refSize = 100;
  const refFont = Skia.Font(typeface, refSize);
  const ids = refFont.getGlyphIDs(SURAH_DIVIDER_CHAR);
  const widths = refFont.getGlyphWidths(ids);
  const measuredW = widths[0] || 1;
  return (targetWidth / measuredW) * refSize;
}

/** Prepend U+06DD (Arabic End of Ayah) before trailing Arabic-Indic digits. */
function addVerseMarker(text: string): string {
  // If a U+06DD (end-of-ayah) is already adjacent to the trailing digits,
  // don't re-prefix. DK text concatenated from the words DB includes the
  // marker word (e.g. "...۝١"), and newer Quran JSON sources do too —
  // blindly prefixing would produce a double marker like "...۝۝١" which
  // renders as two empty circles with the number after them.
  if (/\u06DD\s*[\u0660-\u0669]+$/.test(text)) return text;
  return text.replace(/([\u0660-\u0669]+)$/, '\u06DD$1');
}

// @ai-start
/**
 * `verseTexts` holds one text per entry of `verseKeys`, already resolved for
 * `rewayah` (see components/share/rewayahVerseText.ts). The builder never
 * looks text up itself, so the card cannot show one rewayah's text under
 * another rewayah's label.
 */
export function buildShareCardParagraphs(
  verseKeys: readonly string[],
  verseTexts: readonly string[],
  // @ai-end
  contentWidth: number,
  fontMgr: SkTypefaceFontProvider,
  isDarkMode: boolean,
  showWatermark: boolean,
  quranCommonTypeface: SkTypeface | null,
  fontFamily: string,
  showBasmallah: boolean,
  rewayah?: RewayahId,
): ShareCardElements {
  const colors = isDarkMode ? DARK_COLORS : LIGHT_COLORS;
  const scale = contentWidth / CARD_CONTENT_WIDTH;
  const verseFontSize = CARD_VERSE_FONT_SIZE * scale;
  const watermarkFontSize = CARD_WATERMARK_FONT_SIZE * scale;
  const topPadding = CARD_TOP_PADDING * scale;
  const headerBottomGap = CARD_HEADER_BOTTOM_GAP * scale;
  const verseBottomGap = CARD_VERSE_BOTTOM_GAP * scale;
  const bottomPadding = CARD_BOTTOM_PADDING * scale;
  const surahGap = CARD_SURAH_GAP * scale;
  const basmallahBottomGap = CARD_BASMALLAH_BOTTOM_GAP * scale;

  const groups = groupBySurah(verseKeys, verseTexts); // @ai

  // Build sections
  const sections = groups.map(group => {
    // Divider paragraph (ornamental frame scaled to exact content width)
    const dividerFontSize = quranCommonTypeface
      ? computeDividerFontSize(quranCommonTypeface, contentWidth)
      : verseFontSize * 1.8;
    const divBuilder = Skia.ParagraphBuilder.Make(
      {textAlign: TextAlign.Center},
      fontMgr,
    );
    divBuilder.pushStyle({
      color: Skia.Color(colors.divider),
      fontFamilies: ['QuranCommon'],
      fontSize: dividerFontSize,
    });
    divBuilder.addText(SURAH_DIVIDER_CHAR);
    divBuilder.pop();
    const dividerParagraph = divBuilder.build();
    dividerParagraph.layout(contentWidth);
    const dividerHeight = dividerParagraph.getHeight();

    // QCF surah name paragraph (overlaid on divider)
    const qcfChar = getQCFSurahNameChar(group.surahNumber);
    const nameBuilder = Skia.ParagraphBuilder.Make(
      {textAlign: TextAlign.Center},
      fontMgr,
    );
    nameBuilder.pushStyle({
      color: Skia.Color(colors.text),
      fontFamilies: ['SurahNameQCF'],
      fontSize: dividerFontSize * CARD_HEADER_NAME_RATIO,
    });
    nameBuilder.addText(qcfChar);
    nameBuilder.pop();
    const nameParagraph = nameBuilder.build();
    nameParagraph.layout(contentWidth);
    const nameHeight = nameParagraph.getHeight();

    // Basmallah paragraph (between divider and verse text)
    // Skip for Al-Fatiha (verse 1 IS the basmallah) and At-Tawbah (no basmallah)
    let basmallahParagraph: SkParagraph | null = null;
    let basmallahHeight = 0;
    const skipBasmallah = group.surahNumber === 1 || group.surahNumber === 9;
    // @ai-start
    // The basmala of the card's rewayah, as it opens this surah (contract
    // C6); '' (no basmala drawn) when that rewayah has no basmala data.
    const basmallahText = rewayahBasmalaService.getText(
      rewayah ?? 'hafs',
      group.surahNumber,
    );
    // @ai-end
    if (showBasmallah && !skipBasmallah && basmallahText) {
      const basmallahFontSize = verseFontSize * CARD_BASMALLAH_FONT_RATIO;
      const basmBuilder = Skia.ParagraphBuilder.Make(
        {textDirection: TextDirection.RTL, textAlign: TextAlign.Center},
        fontMgr,
      );
      basmBuilder.pushStyle({
        color: Skia.Color(colors.text),
        fontFamilies: [fontFamily],
        fontSize: basmallahFontSize,
        fontFeatures: [{name: 'basm', value: 1}],
      });
      basmBuilder.addText(basmallahText); // @ai
      basmBuilder.pop();
      basmallahParagraph = basmBuilder.build();
      basmallahParagraph.layout(contentWidth);
      basmallahHeight = basmallahParagraph.getHeight();
    }

    // Verse text paragraph
    const verseBuilder = Skia.ParagraphBuilder.Make(
      {textDirection: TextDirection.RTL, textAlign: TextAlign.Center},
      fontMgr,
    );

    const color = Skia.Color(colors.text);
    const textStyle = {
      color,
      fontFamilies: [fontFamily],
      fontSize: verseFontSize,
    };

    const allVerseText = group.verseTexts.map(addVerseMarker).join(' ');
    const fontScale = verseFontSize / FONTSIZE;
    const ayaLetterSpacing = SPACEWIDTH * fontScale;

    // Base push: includes heightMultiplier for line spacing (only here).
    verseBuilder.pushStyle({
      ...textStyle,
      heightMultiplier: CARD_VERSE_LINE_HEIGHT,
    });

    for (let i = 0; i < allVerseText.length; i++) {
      const char = allVerseText.charAt(i);

      if (char === ' ') {
        // Classify space — aya space: adjacent to Arabic-Indic digit or ۝
        const prevCode = i > 0 ? allVerseText.charCodeAt(i - 1) : 0;
        const nextCode =
          i < allVerseText.length - 1 ? allVerseText.charCodeAt(i + 1) : 0;
        const isAyaSpace =
          (prevCode >= 0x0660 && prevCode <= 0x0669) || nextCode === 0x06dd;

        if (isAyaSpace) {
          verseBuilder.pushStyle({
            ...textStyle,
            letterSpacing: latinLetterSpacing(ayaLetterSpacing),
          });
        } else {
          verseBuilder.pushStyle({...textStyle, letterSpacing: 0});
        }
        verseBuilder.addText(' ');
        verseBuilder.pop();
      } else {
        verseBuilder.addText(char);
      }
    }

    verseBuilder.pop(); // pop base style
    const verseParagraph = verseBuilder.build();
    verseParagraph.layout(contentWidth);
    const verseHeight = verseParagraph.getHeight();

    return {
      surahNumber: group.surahNumber,
      dividerParagraph,
      dividerHeight,
      nameParagraph,
      nameHeight,
      basmallahParagraph,
      basmallahHeight,
      verseParagraph,
      verseHeight,
    };
  });

  const uiFontFamilies = getShareCardUiFontFamilies(currentLanguage);
  const uiParagraphDirection = isRTL
    ? {textDirection: TextDirection.RTL}
    : undefined;

  // Rewayah disclosure label (only when non-Hafs). Rendered centered, above
  // the watermark, so the share card makes the reading explicit.
  let rewayahLabelParagraph: SkParagraph | null = null;
  let rewayahLabelHeight = 0;
  if (rewayah && rewayah !== 'hafs') {
    const labelBuilder = Skia.ParagraphBuilder.Make(
      {...uiParagraphDirection, textAlign: TextAlign.Center},
      fontMgr,
    );
    labelBuilder.pushStyle({
      color: Skia.Color(colors.secondary),
      fontFamilies: uiFontFamilies,
      fontSize: watermarkFontSize,
      fontStyle: {weight: 600},
      locale: currentLanguage,
    });
    labelBuilder.addText(getRewayahShortLabel(rewayah));
    labelBuilder.pop();
    rewayahLabelParagraph = labelBuilder.build();
    rewayahLabelParagraph.layout(contentWidth);
    rewayahLabelHeight = rewayahLabelParagraph.getHeight();
  }

  // Watermark: logo + "made with {appName}" (left-aligned, manually centered in canvas)
  let watermarkParagraph: SkParagraph | null = null;
  let watermarkHeight = 0;
  let watermarkTextWidth = 0;
  const watermarkIconSize = CARD_WATERMARK_ICON_SIZE * scale;
  const watermarkGap = CARD_WATERMARK_GAP * scale;
  if (showWatermark) {
    const wmBuilder = Skia.ParagraphBuilder.Make(
      {...uiParagraphDirection, textAlign: TextAlign.Left},
      fontMgr,
    );
    wmBuilder.pushStyle({
      color: Skia.Color(colors.secondary),
      fontFamilies: uiFontFamilies,
      fontSize: watermarkFontSize,
      fontStyle: {weight: 600},
      locale: currentLanguage,
    });
    wmBuilder.addText(
      i18n.t('reader:shareCard.madeWith', {appName: branding.appName}),
    );
    wmBuilder.pop();
    watermarkParagraph = wmBuilder.build();
    watermarkParagraph.layout(contentWidth);
    watermarkTextWidth = watermarkParagraph.getLongestLine();
    const textHeight = watermarkParagraph.getHeight();
    watermarkHeight = Math.max(watermarkIconSize, textHeight);
  }

  // Compute total height
  let totalHeight = topPadding;
  sections.forEach((section, i) => {
    if (i > 0) totalHeight += surahGap;
    totalHeight += section.dividerHeight + headerBottomGap;
    if (section.basmallahParagraph) {
      totalHeight += section.basmallahHeight + basmallahBottomGap;
    }
    totalHeight += section.verseHeight + verseBottomGap;
  });
  if (rewayahLabelParagraph) totalHeight += rewayahLabelHeight;
  if (watermarkParagraph) totalHeight += watermarkHeight;
  totalHeight += bottomPadding;

  return {
    sections,
    watermarkParagraph,
    watermarkHeight,
    watermarkTextWidth,
    watermarkIconSize,
    watermarkGap,
    rewayahLabelParagraph,
    rewayahLabelHeight,
    totalHeight,
    colors,
  };
}
// @ai-end
