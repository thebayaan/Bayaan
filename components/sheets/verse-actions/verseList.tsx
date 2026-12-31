// @ai-generated
/**
 * What the verse sheet's lists of verses (Related Verses, Shared Phrases)
 * have in common: a verse's card, its text, and the notice while that loads.
 */
import React from 'react';
import {ActivityIndicator, Pressable, Text, View} from 'react-native';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {SURAHS} from '@/data/surahData';
import {useHover} from '@/hooks/useHover';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {useTheme} from '@/hooks/useTheme';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {
  getDkFontFamily,
  useMushafSettingsStore,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

const CARD_PADDING = moderateScale(14);
const CARD_BORDER = 1;
/** What a card's padding and border take of its width. */
export const CARD_INSET = 2 * (CARD_PADDING + CARD_BORDER);
/** How far a phrase's verses are set in under it. */
export const NESTED_INSET = moderateScale(12);

/** "2:40 · Al-Baqarah" from a verse's reference in the app's digits. */
export function verseLabel(reference: string, surah: number): string {
  const found = SURAHS[surah - 1];
  return `${localizeDigits(reference)} · ${
    found ? getSurahDisplayName(found) : ''
  }`;
}

/** Quran text as the reader has set it, once the fonts and `width` are there. */
export function VerseText({
  text,
  rewayah,
  width,
  fontSize,
  color,
  highlights,
  marked,
}: {
  text: string;
  rewayah: RewayahId;
  width: number;
  fontSize: number;
  color: string;
  /** Characters of `text` to tint, first and last. */
  highlights?: readonly {start: number; end: number}[];
  /** Characters of those to mark: a stronger tint, and a line under them. */
  marked?: readonly {start: number; end: number}[];
}) {
  const {theme} = useTheme();
  const fontMgr = useMushafFontMgr();
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColor = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  if (!text || !fontMgr || width <= 0) return null;
  // A marked word is tinted twice. With half of the tint each time it ends as
  // strong as a phrase, and its text stays as easy to read.
  const tint = (theme.isDarkMode ? 0.22 : 0.25) / (marked ? 2 : 1);
  return (
    <SkiaVerseText
      text={text}
      fontMgr={fontMgr}
      fontFamily={getDkFontFamily(mushafRenderer, rewayah)}
      fontSize={fontSize}
      textColor={color}
      showTajweed={false}
      width={width}
      indexedTajweedData={null}
      arabicTextWeight={arabicTextWeight}
      showAllahNameHighlight={showAllahNameHighlight}
      allahNameHighlightColor={getAllahNameHighlightColorHex(
        allahNameHighlightColor,
        theme.isDarkMode,
      )}
      highlightRanges={highlights}
      markRanges={marked}
      highlightColor={
        highlights && Color(theme.colors.text).alpha(tint).toString()
      }
    />
  );
}

/** A verse (or a few) under its reference, which opens it when tapped. */
export function VerseCard({
  label,
  text,
  rewayah,
  width,
  highlights,
  marked,
  cut = false,
  styles,
  onPress,
}: {
  label: string;
  /** Empty until the rewayah's text has loaded. */
  text: string;
  rewayah: RewayahId;
  /** Width of the card. */
  width: number;
  highlights?: readonly {start: number; end: number}[];
  marked?: readonly {start: number; end: number}[];
  /** More verses follow those in `text`. */
  cut?: boolean;
  styles: VerseListStyles;
  onPress: () => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation('reader');
  const {hovered, hoverProps} = useHover();
  return (
    <Pressable
      accessibilityRole="button"
      onPress={onPress}
      {...hoverProps}
      style={({pressed}) => [
        styles.card,
        (pressed || hovered) && styles.cardPressed,
      ]}>
      <Text style={styles.reference}>{label}</Text>
      <VerseText
        text={text}
        rewayah={rewayah}
        width={width - CARD_INSET}
        fontSize={moderateScale(16)}
        color={theme.colors.textSecondary}
        highlights={highlights}
        marked={marked}
      />
      {text && cut ? (
        <Text style={styles.ellipsis}>{t('quranSearch.ellipsis')}</Text>
      ) : null}
    </Pressable>
  );
}

/** While another rewayah's text loads, or when it could not. */
export function TextNotice({
  rewayah,
  loading,
  onRetry,
  styles,
}: {
  rewayah: RewayahId;
  loading: boolean;
  onRetry: () => void;
  styles: VerseListStyles;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const label = getRewayahShortLabel(rewayah);
  return (
    <View style={styles.notice}>
      {loading ? (
        <>
          <ActivityIndicator size="small" color={theme.colors.textSecondary} />
          <Text style={styles.noticeText}>
            {t('verseActions.loadingText', {rewayah: label})}
          </Text>
        </>
      ) : (
        <>
          <Text style={styles.noticeText}>
            {t('verseActions.loadFailed', {rewayah: label})}
          </Text>
          <Pressable
            onPress={onRetry}
            accessibilityRole="button"
            hitSlop={8}
            style={({pressed}) => [
              styles.retryButton,
              pressed && styles.retryButtonPressed,
            ]}>
            <Text style={styles.retryButtonText}>
              {t('common:actions.tryAgain')}
            </Text>
          </Pressable>
        </>
      )}
    </View>
  );
}

export type VerseListStyles = ReturnType<typeof createVerseListStyles>;

export const createVerseListStyles = (theme: Theme) => {
  const tint = (alpha: number) =>
    Color(theme.colors.text).alpha(alpha).toString();
  return ScaledSheet.create({
    list: {
      flex: 1,
    },
    loading: {
      marginVertical: verticalScale(40),
    },
    topic: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      marginTop: moderateScale(8),
      marginBottom: moderateScale(8),
      marginHorizontal: moderateScale(2),
    },
    heading: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      marginBottom: moderateScale(8),
      marginHorizontal: moderateScale(2),
    },
    card: {
      backgroundColor: tint(0.04),
      borderRadius: moderateScale(12),
      borderWidth: CARD_BORDER,
      borderColor: tint(0.06),
      padding: CARD_PADDING,
      marginBottom: moderateScale(8),
    },
    cardPressed: {
      backgroundColor: tint(0.08),
    },
    nested: {
      marginStart: NESTED_INSET,
    },
    phraseFooter: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      marginTop: moderateScale(6),
    },
    phraseCount: {
      flexShrink: 1,
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    reference: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      marginBottom: moderateScale(6),
    },
    ellipsis: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    more: {
      minHeight: 44,
      justifyContent: 'center',
      marginBottom: moderateScale(8),
    },
    moreText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    source: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      marginTop: moderateScale(8),
      marginBottom: moderateScale(16),
    },
    empty: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      textAlign: 'center',
      marginTop: verticalScale(30),
    },
    notice: {
      alignItems: 'center',
      gap: moderateScale(8),
      paddingVertical: moderateScale(12),
      marginBottom: verticalScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: tint(0.04),
    },
    noticeText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    retryButton: {
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: tint(0.08),
    },
    retryButtonPressed: {
      opacity: 0.7,
    },
    retryButtonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
  });
};
