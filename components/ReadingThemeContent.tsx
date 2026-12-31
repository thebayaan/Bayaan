import React, {useMemo, useCallback, useState} from 'react';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {
  View,
  Text,
  StyleSheet,
  Pressable,
  ScrollView,
  ActivityIndicator,
  type ScrollViewProps,
} from 'react-native';
import {moderateScale, verticalScale} from '@/utils/scale';
import {NativeSegmentedControl} from '@/components/native/NativeSegmentedControl'; // @ai
import {
  Canvas,
  Paragraph,
  Group,
  Skia,
  BlendMode,
  TextDirection,
  TextAlign,
  type SkTypefaceFontProvider,
  type SkTypeface,
} from '@shopify/react-native-skia';
import {useTheme} from '@/hooks/useTheme';
import {Theme, ThemeMode} from '@/utils/themeUtils';
import Color from 'color';
// @ai-start
import {
  getDkFontFamily,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
// @ai-end
import {
  LIGHT_READING_THEMES,
  DARK_READING_THEMES,
  getReadingThemeById,
  type ReadingTheme,
} from '@/constants/readingThemes';
import {
  SURAH_DIVIDER_CHAR,
  getQCFSurahNameChar,
} from '@/constants/surahNameGlyphs';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService'; // @ai
import {rewayahBasmalaService} from '@/services/mushaf/RewayahBasmalaService'; // @ai
import {latinLetterSpacing} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import {useResponsive} from '@/hooks/useResponsive'; // @ai

const PREVIEW_BA = '\u0628';

// @ai-start
const SEGMENT_MODES: readonly ThemeMode[] = ['system', 'light', 'dark'];
// @ai-end
const MODE_TO_INDEX: Record<ThemeMode, number> = {
  system: 0,
  light: 1,
  dark: 2,
};

// Surah An-Nas verse keys for preview
const PREVIEW_SURAH = 114; // @ai
const PREVIEW_VERSE_KEYS = [
  '114:1',
  '114:2',
  '114:3',
  '114:4',
  '114:5',
  '114:6',
];

// Share-card style constants for mushaf preview (reference coordinate system)
const REF_CONTENT_WIDTH = 960;
const REF_VERSE_FONT_SIZE = 48;
const REF_BASMALLAH_RATIO = 0.85;
const REF_HEADER_NAME_RATIO = 0.4;
const REF_HEADER_BOTTOM_GAP = 30;
const REF_BASMALLAH_BOTTOM_GAP = 10;
const REF_VERSE_LINE_HEIGHT = 1.8;
const FONTSIZE = 1000;
const SPACEWIDTH = 100;

interface ReadingThemeContentProps {
  onBack: () => void;
  contentInsetAdjustmentBehavior?: ScrollViewProps['contentInsetAdjustmentBehavior'];
  /** A sheet passes its own ScrollView, or Android does not scroll. @ai */
  ScrollComponent?: React.ComponentType<ScrollViewProps>;
}

// @ai-start
export const ReadingThemeContent: React.FC<ReadingThemeContentProps> = ({
  onBack,
  contentInsetAdjustmentBehavior,
  ScrollComponent = ScrollView,
}) => {
  const {theme, themeMode, setThemeMode} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation('settings');
  const segmentLabels = useMemo(
    () => SEGMENT_MODES.map(mode => t(`readingTheme.${mode}`)),
    [t],
  );
  const {lightThemeId, darkThemeId, setReadingTheme, mushafRenderer} =
    useMushafSettingsStore();

  // The mode the app is drawn in right now, taken from the app's own theme.
  // Asking the device instead could disagree with it (in System mode it read
  // as light inside a dark app), and then the chips listed, and the one a
  // tap saved, belonged to the mode the mushaf was not using.
  const effectiveMode = theme.isDarkMode ? 'dark' : 'light';

  // Determine which chips to show
  const visibleThemes = useMemo(() => {
    return effectiveMode === 'dark'
      ? DARK_READING_THEMES
      : LIGHT_READING_THEMES;
  }, [effectiveMode]);

  // Which chip is selected
  const selectedThemeId = useMemo(() => {
    return effectiveMode === 'dark' ? darkThemeId : lightThemeId;
  }, [effectiveMode, lightThemeId, darkThemeId]);

  // Resolve the selected reading theme for preview
  const selectedReadingTheme = useMemo(
    () => getReadingThemeById(selectedThemeId),
    [selectedThemeId],
  );

  const handleThemeSelect = useCallback(
    (themeId: string) => {
      setReadingTheme(themeId);
      qfAction('theme_changed', {kind: 'reading', theme: themeId}); // @ai
    },
    [setReadingTheme],
  );

  // Position-based auto-pairing when the effective mode changes
  const autoPairAndSwitchMode = useCallback(
    (newMode: ThemeMode) => {
      // Going to System keeps the current look until the device's scheme
      // arrives (see themeStore), so there is no new mode to pair with yet.
      const newEffectiveMode = newMode === 'system' ? effectiveMode : newMode;

      if (newEffectiveMode !== effectiveMode) {
        // Find current position in the old mode's list
        const oldThemes =
          effectiveMode === 'dark' ? DARK_READING_THEMES : LIGHT_READING_THEMES;
        const currentId = effectiveMode === 'dark' ? darkThemeId : lightThemeId;
        const currentIndex = oldThemes.findIndex(
          option => option.id === currentId,
        );

        // Select same position in the new mode's list
        const newThemes =
          newEffectiveMode === 'dark'
            ? DARK_READING_THEMES
            : LIGHT_READING_THEMES;
        const targetIndex = Math.min(
          currentIndex >= 0 ? currentIndex : 0,
          newThemes.length - 1,
        );
        setReadingTheme(newThemes[targetIndex].id);
      }

      setThemeMode(newMode);
      qfAction('theme_changed', {kind: 'app', theme: newMode}); // @ai
    },
    [setThemeMode, setReadingTheme, effectiveMode, lightThemeId, darkThemeId],
  );

  // Segment changes the whole app's theme mode
  // @ai-start
  const handleSegmentChange = useCallback(
    (index: number) => {
      autoPairAndSwitchMode(SEGMENT_MODES[index]);
    },
    [autoPairAndSwitchMode],
  );
  // @ai-end

  // Skia font setup for the preview
  // @ai-start
  // The preview's verses are the Uthmani words (getVerseText): in Madani 1421
  // under IndoPak too, whose face draws the IndoPak text of the page only.
  const dkFontFamily = getDkFontFamily(
    mushafRenderer,
    digitalKhattDataService.rewayah,
  );
  // @ai-end
  const fontsReady =
    mushafPreloadService.initialized && digitalKhattDataService.initialized;
  const subscribedFontMgr = useMushafFontMgr();
  const fontMgr = fontsReady ? subscribedFontMgr : null;

  return (
    <ScrollComponent
      showsVerticalScrollIndicator={false}
      contentInsetAdjustmentBehavior={contentInsetAdjustmentBehavior}
      contentContainerStyle={styles.container}>
      {/* Miniature preview */}
      {fontsReady && selectedReadingTheme ? (
        <MiniaturePreview
          readingTheme={selectedReadingTheme}
          fontMgr={fontMgr}
          dkFontFamily={dkFontFamily}
        />
      ) : (
        <View style={styles.loadingPreview}>
          <ActivityIndicator
            size="small"
            color={Color(theme.colors.text).alpha(0.4).toString()}
          />
        </View>
      )}

      {/* Segmented control: System | Light | Dark */}
      <Text style={styles.disclosureText}>{t('readingTheme.disclosure')}</Text>
      <NativeSegmentedControl
        values={segmentLabels}
        selectedIndex={MODE_TO_INDEX[themeMode]}
        onChange={handleSegmentChange}
        style={styles.segmentedControl}
      />

      {/* @ai-start: theme tiles, each a small page in that theme's colours */}
      <View style={styles.tileGrid}>
        {visibleThemes.map(option => {
          const isSelected = option.id === selectedThemeId;
          return (
            <Pressable
              key={option.id}
              onPress={() => handleThemeSelect(option.id)}
              accessibilityRole="radio"
              accessibilityLabel={option.name}
              accessibilityState={{checked: isSelected}}
              style={styles.tile}>
              <View style={[styles.tileRing, isSelected && styles.tileRingOn]}>
                <View
                  style={[
                    styles.tilePage,
                    {backgroundColor: option.colors.background},
                  ]}>
                  <Text
                    style={[styles.tileLetter, {color: option.colors.text}]}>
                    {PREVIEW_BA}
                  </Text>
                  <View
                    style={[
                      styles.tileLine,
                      {
                        backgroundColor: Color(option.colors.text)
                          .alpha(0.35)
                          .toString(),
                      },
                    ]}
                  />
                  <View
                    style={[
                      styles.tileLine,
                      styles.tileLineShort,
                      {
                        backgroundColor: Color(option.colors.text)
                          .alpha(0.35)
                          .toString(),
                      },
                    ]}
                  />
                </View>
              </View>
              <Text
                style={[styles.tileLabel, isSelected && styles.tileLabelOn]}
                numberOfLines={1}>
                {option.name}
              </Text>
            </Pressable>
          );
        })}
      </View>
      {/* @ai-end */}
    </ScrollComponent>
  );
};
// @ai-end

// --- Miniature Preview ---

interface MiniaturePreviewProps {
  readingTheme: ReadingTheme;
  fontMgr: SkTypefaceFontProvider | null;
  dkFontFamily: string;
}

const MiniaturePreview: React.FC<MiniaturePreviewProps> = React.memo(
  ({readingTheme, fontMgr, dkFontFamily}) => {
    const {isTablet} = useResponsive();
    const [containerWidth, setContainerWidth] = useState(0);
    const handleLayout = useCallback(
      (e: {nativeEvent: {layout: {width: number}}}) => {
        setContainerWidth(e.nativeEvent.layout.width);
      },
      [],
    );

    const innerWidth = containerWidth - moderateScale(24);

    return (
      <View
        onLayout={handleLayout}
        style={[
          previewStyles.container,
          // The preview grows with its width, so the wider iPad sheet
          // needs more than the phone's fixed height to show it whole.
          isTablet ? {minHeight: PREVIEW_HEIGHT} : {height: PREVIEW_HEIGHT},
          {backgroundColor: readingTheme.colors.background},
        ]}>
        {containerWidth > 0 && fontMgr && (
          <MushafPreviewCanvas
            width={innerWidth}
            fontMgr={fontMgr}
            fontFamily={dkFontFamily}
            textColor={readingTheme.colors.text}
            dividerColor={readingTheme.colors.textSecondary}
          />
        )}
      </View>
    );
  },
);

// --- Mushaf Preview (share-card approach: single Canvas with divider + basmallah + verses) ---

interface MushafPreviewCanvasProps {
  width: number;
  fontMgr: SkTypefaceFontProvider;
  fontFamily: string;
  textColor: string;
  dividerColor: string;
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

// @ai-start
const MushafPreviewCanvas: React.FC<MushafPreviewCanvasProps> = React.memo(
  ({width, fontMgr, fontFamily, textColor, dividerColor}) => {
    const quranCommonTypeface = mushafPreloadService.quranCommonTypeface;

    const elements = useMemo(() => {
      const scale = width / REF_CONTENT_WIDTH;
      const verseFontSize = REF_VERSE_FONT_SIZE * scale;
      const basmallahFontSize = verseFontSize * REF_BASMALLAH_RATIO;
      const headerBottomGap = REF_HEADER_BOTTOM_GAP * scale;
      const basmallahBottomGap = REF_BASMALLAH_BOTTOM_GAP * scale;

      const color = Skia.Color(textColor);
      const divColor = Skia.Color(dividerColor);

      // --- Divider ---
      const dividerFontSize = quranCommonTypeface
        ? computeDividerFontSize(quranCommonTypeface, width)
        : verseFontSize * 1.8;
      const divBuilder = Skia.ParagraphBuilder.Make(
        {textAlign: TextAlign.Center},
        fontMgr,
      );
      divBuilder.pushStyle({
        color: divColor,
        fontFamilies: ['QuranCommon'],
        fontSize: dividerFontSize,
      });
      divBuilder.addText(SURAH_DIVIDER_CHAR);
      divBuilder.pop();
      const dividerParagraph = divBuilder.build();
      dividerParagraph.layout(width);
      const dividerHeight = dividerParagraph.getHeight();

      // --- QCF surah name (overlaid on divider) ---
      const qcfChar = getQCFSurahNameChar(114);
      const nameBuilder = Skia.ParagraphBuilder.Make(
        {textAlign: TextAlign.Center},
        fontMgr,
      );
      nameBuilder.pushStyle({
        color,
        fontFamilies: ['SurahNameQCF'],
        fontSize: dividerFontSize * REF_HEADER_NAME_RATIO,
      });
      nameBuilder.addText(qcfChar);
      nameBuilder.pop();
      const nameParagraph = nameBuilder.build();
      nameParagraph.layout(width);
      const nameHeight = nameParagraph.getHeight();

      // --- Basmallah ---
      const basmBuilder = Skia.ParagraphBuilder.Make(
        {textDirection: TextDirection.RTL, textAlign: TextAlign.Center},
        fontMgr,
      );
      basmBuilder.pushStyle({
        color,
        fontFamilies: [fontFamily],
        fontSize: basmallahFontSize,
        fontFeatures: [{name: 'basm', value: 1}],
      });
      // The basmala of the rewayah the preview verses below are read from
      // (the active DK words cache), as it opens An-Nas. @ai
      basmBuilder.addText(
        rewayahBasmalaService.getText(
          digitalKhattDataService.rewayah,
          PREVIEW_SURAH,
        ), // @ai
      );
      basmBuilder.pop();
      const basmallahParagraph = basmBuilder.build();
      basmallahParagraph.layout(width);
      const basmallahHeight = basmallahParagraph.getHeight();

      // --- Verse text (with aya spacing like share card) ---
      const verseTexts = PREVIEW_VERSE_KEYS.map(vk =>
        digitalKhattDataService.getVerseText(vk),
      );
      const allVerseText = verseTexts.join(' ');
      const fontScale = verseFontSize / FONTSIZE;
      const ayaLetterSpacing = SPACEWIDTH * fontScale;

      const textStyle = {
        color,
        fontFamilies: [fontFamily],
        fontSize: verseFontSize,
      };

      const verseBuilder = Skia.ParagraphBuilder.Make(
        {textDirection: TextDirection.RTL, textAlign: TextAlign.Center},
        fontMgr,
      );
      verseBuilder.pushStyle({
        ...textStyle,
        heightMultiplier: REF_VERSE_LINE_HEIGHT,
      });

      for (let i = 0; i < allVerseText.length; i++) {
        const char = allVerseText.charAt(i);
        if (char === ' ') {
          const prevCode = i > 0 ? allVerseText.charCodeAt(i - 1) : 0;
          const nextCode =
            i < allVerseText.length - 1 ? allVerseText.charCodeAt(i + 1) : 0;
          const isAyaSpace =
            (prevCode >= 0x0660 && prevCode <= 0x0669) || nextCode === 0x06dd;
          verseBuilder.pushStyle({
            ...textStyle,
            letterSpacing: latinLetterSpacing(
              isAyaSpace ? ayaLetterSpacing : 0,
            ),
          });
          verseBuilder.addText(' ');
          verseBuilder.pop();
        } else {
          verseBuilder.addText(char);
        }
      }

      verseBuilder.pop();
      const verseParagraph = verseBuilder.build();
      verseParagraph.layout(width);
      const verseHeight = verseParagraph.getHeight();

      // --- Compute total height ---
      const totalHeight =
        dividerHeight +
        headerBottomGap +
        basmallahHeight +
        basmallahBottomGap +
        verseHeight;

      return {
        dividerParagraph,
        dividerHeight,
        nameParagraph,
        nameHeight,
        basmallahParagraph,
        basmallahHeight,
        verseParagraph,
        verseHeight,
        headerBottomGap,
        basmallahBottomGap,
        totalHeight,
      };
    }, [
      width,
      fontMgr,
      fontFamily,
      textColor,
      dividerColor,
      quranCommonTypeface,
    ]);

    // QCF name recolor paint (hardcoded black SVG fills → SrcIn)
    const nameColorPaint = useMemo(() => {
      const paint = Skia.Paint();
      paint.setColorFilter(
        Skia.ColorFilter.MakeBlend(Skia.Color(textColor), BlendMode.SrcIn),
      );
      return paint;
    }, [textColor]);

    let y = 0;

    // Divider
    const dividerY = y;
    const nameY = y + (elements.dividerHeight - elements.nameHeight) / 2;
    y += elements.dividerHeight + elements.headerBottomGap;

    // Basmallah
    const basmallahY = y;
    y += elements.basmallahHeight + elements.basmallahBottomGap;

    // Verses
    const verseY = y;

    return (
      <Canvas
        pointerEvents="none"
        style={{width, height: elements.totalHeight}}>
        {/* Ornamental divider */}
        <Paragraph
          paragraph={elements.dividerParagraph}
          x={0}
          y={dividerY}
          width={width}
        />
        {/* QCF surah name overlaid */}
        <Group layer={nameColorPaint}>
          <Paragraph
            paragraph={elements.nameParagraph}
            x={0}
            y={nameY}
            width={width}
          />
        </Group>
        {/* Basmallah */}
        <Paragraph
          paragraph={elements.basmallahParagraph}
          x={0}
          y={basmallahY}
          width={width}
        />
        {/* Verse text with aya spacing */}
        <Paragraph
          paragraph={elements.verseParagraph}
          x={0}
          y={verseY}
          width={width}
        />
      </Canvas>
    );
  },
);
// @ai-end

const PREVIEW_HEIGHT = moderateScale(240);

const previewStyles = StyleSheet.create({
  container: {
    borderRadius: moderateScale(14),
    paddingVertical: moderateScale(10),
    paddingHorizontal: moderateScale(12),
    marginBottom: moderateScale(12),
    alignItems: 'center',
    justifyContent: 'center',
    overflow: 'hidden',
  },
});

const createStyles = (theme: Theme) =>
  StyleSheet.create({
    container: {
      paddingHorizontal: moderateScale(16),
      paddingBottom: moderateScale(40),
    },
    disclosureText: {
      textAlign: 'left', // @ai
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      marginBottom: moderateScale(8),
    },
    segmentedControl: {
      marginBottom: moderateScale(16),
      height: moderateScale(36),
    },
    loadingPreview: {
      height: PREVIEW_HEIGHT,
      borderRadius: moderateScale(14),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      alignItems: 'center',
      justifyContent: 'center',
      marginBottom: moderateScale(12),
    },
    // @ai-start
    tileGrid: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      rowGap: moderateScale(14),
      columnGap: moderateScale(10),
    },
    tile: {
      width: '31%',
      alignItems: 'center',
      gap: moderateScale(6),
    },
    tileRing: {
      width: '100%',
      aspectRatio: 1.15,
      borderRadius: moderateScale(20),
      borderWidth: 3,
      borderColor: 'transparent',
      padding: 2,
    },
    tileRingOn: {
      borderColor: theme.colors.text,
    },
    tilePage: {
      flex: 1,
      borderRadius: moderateScale(15),
      alignItems: 'center',
      justifyContent: 'center',
      gap: moderateScale(4),
      borderWidth: StyleSheet.hairlineWidth,
      borderColor: Color(theme.colors.text).alpha(0.15).toString(),
    },
    tileLetter: {
      fontFamily: 'ScheherazadeNew-Regular',
      fontSize: moderateScale(24),
      lineHeight: moderateScale(34),
    },
    tileLine: {
      width: '55%',
      height: moderateScale(3),
      borderRadius: moderateScale(2),
    },
    tileLineShort: {
      width: '35%',
    },
    tileLabel: {
      fontFamily: 'Manrope-Medium',
      fontSize: moderateScale(13),
      color: Color(theme.colors.text).alpha(0.55).toString(),
    },
    tileLabelOn: {
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    // @ai-end
  });
