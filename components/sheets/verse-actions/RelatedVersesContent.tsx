// @ai-generated
import React, {useCallback, useMemo, useState} from 'react';
import {
  ActivityIndicator,
  Pressable,
  Text,
  View,
  type LayoutChangeEvent,
} from 'react-native';
import {FlashList, type ListRenderItemInfo} from '@shopify/flash-list';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import {
  getHafsVerseText,
  readLoadedVerseTexts,
} from '@/components/share/rewayahVerseText';
import {useRewayahVerseTexts} from '@/components/share/useRewayahVerseTexts';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {SURAHS} from '@/data/surahData';
import {useHover} from '@/hooks/useHover';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime';
import {useRelatedVerses} from '@/hooks/useRelatedVerses';
import {useTheme} from '@/hooks/useTheme';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import type {VerseSpan} from '@/services/content/relatedVersesSnapshot';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {
  getDkFontFamily,
  useMushafSettingsStore,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {
  relatedVerseRef,
  relatedVerseRows,
  type RelatedVerseRow,
} from './relatedVerseRows';
import {SheetScrollView} from './sheetGestures';

/** Verses of a long range (a whole surah can be one) its card shows. */
const PREVIEW_VERSES = 3;
const CARD_PADDING = moderateScale(14);
const CARD_BORDER = 1;

interface RelatedVersesContentProps {
  /** The Hafs verse whose related verses are listed. */
  verseKey: string;
  /** The sheet's rewayah: every card shows its text. */
  rewayah: RewayahId;
  /** Opens a tapped verse (a Hafs key on `page`) in the mushaf. */
  onOpenVerse: (verseKey: string, page: number) => void;
}

function surahName(surah: number): string {
  const found = SURAHS[surah - 1];
  return found ? getSurahDisplayName(found) : '';
}

const RelatedVerseCard = React.memo(function RelatedVerseCard({
  span,
  rewayah,
  textReady,
  width,
  styles,
  onPress,
}: {
  span: VerseSpan;
  rewayah: RewayahId;
  textReady: boolean;
  /** Width of the card's text. */
  width: number;
  styles: Styles;
  onPress: (span: VerseSpan) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation('reader');
  const {hovered, hoverProps} = useHover();
  const fontMgr = useMushafFontMgr();
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColor = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const {surah, from, to} = span;
  const last = Math.min(to, from + PREVIEW_VERSES - 1);
  const preview = useMemo(() => {
    if (!textReady) return '';
    const keys: string[] = [];
    for (let ayah = from; ayah <= last; ayah++) keys.push(`${surah}:${ayah}`);
    // Ready without the rewayah's words only for Hafs, whose words could not
    // be loaded: its bundled text then serves.
    const texts =
      readLoadedVerseTexts(keys, rewayah) ??
      (rewayah === 'hafs' ? keys.map(getHafsVerseText) : []);
    return texts.filter(Boolean).join(' ');
  }, [textReady, surah, from, last, rewayah]);

  return (
    <Pressable
      accessibilityRole="button"
      onPress={() => onPress(span)}
      {...hoverProps}
      style={({pressed}) => [
        styles.card,
        (pressed || hovered) && styles.cardPressed,
      ]}>
      <Text style={styles.reference}>
        {/* The data is per Hafs verse: named so in another rewayah's sheet. */}
        {`${localizeDigits(relatedVerseRef(span, rewayah !== 'hafs'))} · ${surahName(surah)}`}
      </Text>
      {preview && fontMgr && width > 0 ? (
        <SkiaVerseText
          text={preview}
          fontMgr={fontMgr}
          fontFamily={getDkFontFamily(mushafRenderer, rewayah)}
          fontSize={moderateScale(16)}
          textColor={theme.colors.textSecondary}
          showTajweed={false}
          width={width}
          indexedTajweedData={null}
          arabicTextWeight={arabicTextWeight}
          showAllahNameHighlight={showAllahNameHighlight}
          allahNameHighlightColor={getAllahNameHighlightColorHex(
            allahNameHighlightColor,
            theme.isDarkMode,
          )}
        />
      ) : null}
      {preview && last < to ? (
        <Text style={styles.ellipsis}>{t('quranSearch.ellipsis')}</Text>
      ) : null}
    </Pressable>
  );
});

/** While another rewayah's text loads, or when it could not. */
function TextNotice({
  rewayah,
  loading,
  onRetry,
  styles,
}: {
  rewayah: RewayahId;
  loading: boolean;
  onRetry: () => void;
  styles: Styles;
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

/**
 * The verses Quran Foundation relates to a verse, by topic: the first 20 of
 * each heading, then "more". Read from the installed copy, so it works
 * offline. A FlashList on the verse sheet's list, as root search is: a topic
 * can hold hundreds of verses, each drawn with Skia.
 */
export const RelatedVersesContent: React.FC<RelatedVersesContentProps> = ({
  verseKey,
  rewayah,
  onOpenVerse,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const related = useRelatedVerses(verseKey);
  const [expanded, setExpanded] = useState<ReadonlySet<string>>(new Set());
  const [width, setWidth] = useState(0);
  // Readiness is per rewayah, so the sheet's own verse is enough to track it.
  const readinessKeys = useMemo(() => [verseKey], [verseKey]);
  const text = useRewayahVerseTexts(readinessKeys, rewayah);
  const textReady = text.status === 'ready';
  const retryText = text.retry;
  const handleRetry = useCallback(() => {
    // `retry` forgets the last failure; without it the mushaf's own rewayah
    // would only report that failure again.
    digitalKhattDataService
      .ensureRewayahLoaded(rewayah, {retry: true})
      .catch(() => undefined); // the notice stays
    retryText();
  }, [retryText, rewayah]);

  const listed = !!related && related.topics.length > 0;
  useQfContentTime(
    listed
      ? {name: 'related_verses_reading_time', props: {ayah_key: verseKey}}
      : null,
    useSheetFront(),
  );

  const rows = useMemo(
    () => (related ? relatedVerseRows(related, expanded) : []),
    [related, expanded],
  );

  const handleLayout = useCallback((event: LayoutChangeEvent) => {
    setWidth(Math.floor(event.nativeEvent.layout.width));
  }, []);

  const handleVersePress = useCallback(
    ({surah, from}: VerseSpan) => {
      const target = `${surah}:${from}`;
      const page = digitalKhattDataService.getPageForVerse(target);
      if (page) onOpenVerse(target, page);
    },
    [onOpenVerse],
  );

  const toggleSection = useCallback((section: string) => {
    setExpanded(previous => {
      const next = new Set(previous);
      if (!next.delete(section)) next.add(section);
      return next;
    });
  }, []);

  const renderItem = useCallback(
    ({item}: ListRenderItemInfo<RelatedVerseRow>) => {
      switch (item.type) {
        case 'topic':
          return (
            <Text accessibilityRole="header" style={styles.topic}>
              {item.name}
            </Text>
          );
        case 'heading':
          return (
            <Text accessibilityRole="header" style={styles.heading}>
              {item.name}
            </Text>
          );
        case 'verse':
          return (
            <RelatedVerseCard
              span={item.span}
              rewayah={rewayah}
              textReady={textReady}
              width={width - 2 * (CARD_PADDING + CARD_BORDER)}
              styles={styles}
              onPress={handleVersePress}
            />
          );
        case 'more':
          return (
            <Pressable
              accessibilityRole="button"
              onPress={() => toggleSection(item.section)}
              style={styles.more}>
              <Text style={styles.moreText}>
                {item.expanded
                  ? t('common:actions.showLess')
                  : t('relatedVerses.more', {count: item.hidden})}
              </Text>
            </Pressable>
          );
        case 'source':
          return (
            <Text style={styles.source}>
              {t('relatedVerses.source', {source: item.source})}
            </Text>
          );
      }
    },
    [styles, rewayah, textReady, width, handleVersePress, toggleSection, t],
  );

  if (!related) {
    return (
      <ActivityIndicator
        size="small"
        color={theme.colors.textSecondary}
        style={styles.loading}
      />
    );
  }
  if (!listed) {
    return <Text style={styles.empty}>{t('relatedVerses.empty')}</Text>;
  }
  return (
    <View style={styles.list} onLayout={handleLayout}>
      <FlashList
        data={rows}
        renderItem={renderItem}
        keyExtractor={item => item.key}
        getItemType={item => item.type}
        renderScrollComponent={SheetScrollView}
        showsVerticalScrollIndicator={false}
        ListHeaderComponent={
          textReady ? null : (
            <TextNotice
              rewayah={rewayah}
              loading={text.status === 'loading'}
              onRetry={handleRetry}
              styles={styles}
            />
          )
        }
      />
    </View>
  );
};

type Styles = ReturnType<typeof createStyles>;

const createStyles = (theme: Theme) => {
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
