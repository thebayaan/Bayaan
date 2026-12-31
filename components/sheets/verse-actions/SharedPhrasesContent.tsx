// @ai-generated
import React, {
  useCallback,
  useMemo,
  useState,
  useSyncExternalStore,
} from 'react';
import {
  ActivityIndicator,
  Pressable,
  Text,
  View,
  type LayoutChangeEvent,
} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {FlashList, type ListRenderItemInfo} from '@shopify/flash-list';
import {useTranslation} from 'react-i18next';
import {getHafsVerseText} from '@/components/share/rewayahVerseText';
import {useRewayahVerseTexts} from '@/components/share/useRewayahVerseTexts';
import {useHover} from '@/hooks/useHover';
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime';
import {useSharedPhrases} from '@/hooks/useSharedPhrases';
import {useTheme} from '@/hooks/useTheme';
import type {VersePhrase} from '@/services/content/mutashabihatInstaller';
import type {SimilarVerse} from '@/services/content/similarWordingInstaller';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {RewayahId} from '@/store/mushafSettingsStore';
import {moderateScale} from '@/utils/scale';
import {relatedVerseRef} from './relatedVerseRows';
import {sharedPhraseRows, type SharedPhraseRow} from './sharedPhraseRows';
import {
  differingWords,
  highlightedVerse,
  phraseWords,
} from './sharedPhraseText';
import {SheetScrollView} from './sheetGestures';
import {
  CARD_INSET,
  NESTED_INSET,
  TextNotice,
  VerseCard,
  VerseText,
  createVerseListStyles,
  verseLabel,
  type VerseListStyles,
} from './verseList';

interface SharedPhrasesContentProps {
  /** The Hafs verse whose phrases are listed. */
  verseKey: string;
  /** The sheet's rewayah: the phrases and verses show its text. */
  rewayah: RewayahId;
  /** Opens a tapped verse (a Hafs key on `page`) in the mushaf. */
  onOpenVerse: (verseKey: string, page: number) => void;
}

/** A phrase as this verse writes it, and how many verses have it. */
const PhraseCard = React.memo(function PhraseCard({
  phrase,
  verseKey,
  expanded,
  rewayah,
  wordsReady,
  width,
  styles,
  onPress,
}: {
  phrase: VersePhrase;
  verseKey: string;
  expanded: boolean;
  rewayah: RewayahId;
  wordsReady: boolean;
  width: number;
  styles: VerseListStyles;
  onPress: (key: string) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation('sheets');
  const {hovered, hoverProps} = useHover();
  const words = useMemo(() => {
    if (!wordsReady) return '';
    const verse = digitalKhattDataService.getVerseWords(verseKey, rewayah);
    return phraseWords(verse, verseKey, phrase.ranges[0]);
  }, [wordsReady, verseKey, rewayah, phrase]);
  const found = t('sharedPhrases.foundIn', {count: phrase.verseCount});
  return (
    <Pressable
      accessibilityRole="button"
      // The words are drawn, so a screen reader cannot find them itself.
      accessibilityLabel={words ? `${words}\n${found}` : found}
      accessibilityState={{expanded}}
      onPress={() => onPress(phrase.key)}
      {...hoverProps}
      style={({pressed}) => [
        styles.card,
        (pressed || hovered) && styles.cardPressed,
      ]}>
      <VerseText
        text={words}
        rewayah={rewayah}
        width={width - CARD_INSET}
        fontSize={moderateScale(18)}
        color={theme.colors.text}
      />
      <View style={styles.phraseFooter}>
        <Text style={styles.phraseCount}>{found}</Text>
        <Feather
          name={expanded ? 'chevron-up' : 'chevron-down'}
          size={moderateScale(16)}
          color={theme.colors.textSecondary}
        />
      </View>
    </Pressable>
  );
});

/**
 * Another verse with the words of the phrase tinted, set in under the phrase;
 * or a similar verse with its similar part tinted and the words in it that
 * differ marked.
 */
const OtherVerseCard = React.memo(function OtherVerseCard({
  verse,
  askedKey,
  rewayah,
  wordsReady,
  textReady,
  width,
  styles,
  onPress,
}: {
  verse: VersePhrase['verses'][number] | SimilarVerse;
  /** The verse whose screen this is. */
  askedKey: string;
  rewayah: RewayahId;
  wordsReady: boolean;
  textReady: boolean;
  width: number;
  styles: VerseListStyles;
  onPress: (verseKey: string) => void;
}) {
  const {verseKey} = verse;
  const similar = 'differences' in verse;
  const {text, highlights, marked} = useMemo(() => {
    if (wordsReady) {
      const wordsOf = (key: string) =>
        digitalKhattDataService.getVerseWords(key, rewayah);
      const words = wordsOf(verseKey);
      return highlightedVerse(
        words,
        verseKey,
        verse.ranges,
        'differences' in verse
          ? differingWords(verse, words, askedKey, wordsOf(askedKey))
          : undefined,
      );
    }
    // Ready without words only for Hafs, whose words could not be loaded. Its
    // bundled text then serves, untinted: it can split words differently.
    return {
      text: textReady && rewayah === 'hafs' ? getHafsVerseText(verseKey) : '',
      highlights: undefined,
      marked: undefined,
    };
  }, [wordsReady, textReady, verse, verseKey, askedKey, rewayah]);
  const [surah, ayah] = verseKey.split(':').map(Number);
  return (
    <View style={!similar && styles.nested}>
      <VerseCard
        // The data is per Hafs verse: named so in another rewayah's sheet.
        label={verseLabel(
          relatedVerseRef({surah, from: ayah, to: ayah}, rewayah !== 'hafs'),
          surah,
        )}
        text={text}
        rewayah={rewayah}
        width={similar ? width : width - NESTED_INSET}
        highlights={highlights}
        marked={marked}
        styles={styles}
        onPress={() => onPress(verseKey)}
      />
    </View>
  );
});

/**
 * The phrases of a verse that other verses have word for word (Quran
 * Foundation's mutashabihat), the rarest first; a phrase opens the list of
 * those verses. Under them, the verses that are almost the same, with the words
 * that differ marked. Read from the installed copies, so it works offline. A
 * FlashList on the verse sheet's list, as Related Verses is: every verse is
 * drawn with Skia.
 */
export const SharedPhrasesContent: React.FC<SharedPhrasesContentProps> = ({
  verseKey,
  rewayah,
  onOpenVerse,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('sheets');
  const styles = useMemo(() => createVerseListStyles(theme), [theme]);
  const shared = useSharedPhrases(verseKey);
  const [toggled, setToggled] = useState<ReadonlySet<string>>(new Set());
  const [width, setWidth] = useState(0);
  // Readiness is per rewayah, so the sheet's own verse is enough to track it.
  const readinessKeys = useMemo(() => [verseKey], [verseKey]);
  const text = useRewayahVerseTexts(readinessKeys, rewayah);
  const textReady = text.status === 'ready';
  // The text is ready without the words when those of Hafs could not be
  // loaded. A phrase is found by its words, so the list says so.
  const wordsReady = useSyncExternalStore(
    digitalKhattDataService.subscribeCacheChanges,
    () => digitalKhattDataService.isRewayahReady(rewayah),
  );
  const retryText = text.retry;
  const handleRetry = useCallback(() => {
    // `retry` forgets the last failure; without it the mushaf's own rewayah
    // would only report that failure again.
    digitalKhattDataService
      .ensureRewayahLoaded(rewayah, {retry: true})
      .catch(() => undefined); // the notice stays
    retryText();
  }, [retryText, rewayah]);

  const listed = !!shared && shared.phrases.length + shared.pairs.length > 0;
  useQfContentTime(
    listed
      ? {name: 'shared_phrases_reading_time', props: {ayah_key: verseKey}}
      : null,
    useSheetFront(),
  );

  const rows = useMemo(
    () => (shared ? sharedPhraseRows(shared, toggled) : []),
    [shared, toggled],
  );

  const handleLayout = useCallback((event: LayoutChangeEvent) => {
    setWidth(Math.floor(event.nativeEvent.layout.width));
  }, []);

  const handleVersePress = useCallback(
    (target: string) => {
      const page = digitalKhattDataService.getPageForVerse(target);
      if (page) onOpenVerse(target, page);
    },
    [onOpenVerse],
  );

  const togglePhrase = useCallback((phrase: string) => {
    setToggled(previous => {
      const next = new Set(previous);
      if (!next.delete(phrase)) next.add(phrase);
      return next;
    });
  }, []);

  const renderItem = useCallback(
    ({item}: ListRenderItemInfo<SharedPhraseRow>) => {
      switch (item.type) {
        case 'phrase':
          return (
            <PhraseCard
              phrase={item.phrase}
              verseKey={verseKey}
              expanded={item.expanded}
              rewayah={rewayah}
              wordsReady={wordsReady}
              width={width}
              styles={styles}
              onPress={togglePhrase}
            />
          );
        case 'verse':
        case 'similar':
          return (
            <OtherVerseCard
              verse={item.verse}
              askedKey={verseKey}
              rewayah={rewayah}
              wordsReady={wordsReady}
              textReady={textReady}
              width={width}
              styles={styles}
              onPress={handleVersePress}
            />
          );
        case 'similarHeading':
          return (
            <Text style={styles.topic} accessibilityRole="header">
              {t('sharedPhrases.similarWording')}
            </Text>
          );
        case 'source':
          return (
            <Text style={styles.source}>
              {t('relatedVerses.source', {source: item.source})}
            </Text>
          );
      }
    },
    [
      verseKey,
      rewayah,
      wordsReady,
      textReady,
      width,
      styles,
      togglePhrase,
      handleVersePress,
      t,
    ],
  );

  if (!shared) {
    return (
      <ActivityIndicator
        size="small"
        color={theme.colors.textSecondary}
        style={styles.loading}
      />
    );
  }
  if (!listed) {
    return <Text style={styles.empty}>{t('sharedPhrases.empty')}</Text>;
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
          wordsReady ? null : (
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
