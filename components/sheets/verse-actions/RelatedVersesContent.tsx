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
import {useTranslation} from 'react-i18next';
import {
  getHafsVerseText,
  readLoadedVerseTexts,
} from '@/components/share/rewayahVerseText';
import {useRewayahVerseTexts} from '@/components/share/useRewayahVerseTexts';
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime';
import {useRelatedVerses} from '@/hooks/useRelatedVerses';
import {useTheme} from '@/hooks/useTheme';
import type {VerseSpan} from '@/services/content/relatedVersesSnapshot';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {RewayahId} from '@/store/mushafSettingsStore';
import {
  relatedVerseRef,
  relatedVerseRows,
  type RelatedVerseRow,
} from './relatedVerseRows';
import {SheetScrollView} from './sheetGestures';
import {
  TextNotice,
  VerseCard,
  createVerseListStyles,
  verseLabel,
  type VerseListStyles,
} from './verseList';

/** Verses of a long range (a whole surah can be one) its card shows. */
const PREVIEW_VERSES = 3;

interface RelatedVersesContentProps {
  /** The Hafs verse whose related verses are listed. */
  verseKey: string;
  /** The sheet's rewayah: every card shows its text. */
  rewayah: RewayahId;
  /** Opens a tapped verse (a Hafs key on `page`) in the mushaf. */
  onOpenVerse: (verseKey: string, page: number) => void;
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
  width: number;
  styles: VerseListStyles;
  onPress: (span: VerseSpan) => void;
}) {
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
    <VerseCard
      // The data is per Hafs verse: named so in another rewayah's sheet.
      label={verseLabel(relatedVerseRef(span, rewayah !== 'hafs'), surah)}
      text={preview}
      rewayah={rewayah}
      width={width}
      cut={last < to}
      styles={styles}
      onPress={() => onPress(span)}
    />
  );
});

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
  const styles = useMemo(() => createVerseListStyles(theme), [theme]);
  const related = useRelatedVerses(verseKey);
  const [expanded, setExpanded] = useState<ReadonlySet<string>>(new Set());
  const [width, setWidth] = useState(0);
  // Readiness is per rewayah, so the sheet's own verse is enough to track it.
  const readinessKeys = useMemo(() => [verseKey], [verseKey]);
  const text = useRewayahVerseTexts(readinessKeys, rewayah);
  const textReady = text.status === 'ready';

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
              width={width}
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
              onRetry={text.retry}
              styles={styles}
            />
          )
        }
      />
    </View>
  );
};
