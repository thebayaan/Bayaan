// @ai-generated
import React, {useCallback, useMemo, useState} from 'react';
import {
  ActivityIndicator,
  Pressable,
  Text,
  View,
  type LayoutChangeEvent,
} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {
  FlashList,
  type ListRenderItemInfo,
  type ViewToken,
} from '@shopify/flash-list';
import {useTranslation} from 'react-i18next';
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
import {
  listOnScreen,
  sharedPhraseRows,
  type SharedPhraseRow,
} from './sharedPhraseRows';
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
import {pageOfVerse, useVerseListText} from './verseListText';

interface SharedPhrasesContentProps {
  /** The Hafs verse whose phrases are listed. */
  verseKey: string;
  /** The sheet's rewayah: the phrases and verses show its text. */
  rewayah: RewayahId;
  /** Opens a tapped verse (a Hafs key on `page`) in the mushaf. */
  onOpenVerse: (verseKey: string, page: number) => void;
}

/** How many verses name a phrase while its words cannot be shown. */
const NAMING_VERSES = 2;

/** "8:3 · Al-Anfal", or "Hafs 8:3 · Al-Anfal" in another rewayah's sheet. */
function hafsVerseLabel(verseKey: string, hafsReference: boolean): string {
  const [surah, ayah] = verseKey.split(':').map(Number);
  return verseLabel(
    relatedVerseRef({surah, from: ayah, to: ayah}, hafsReference),
    surah,
  );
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
  // Without its words, a phrase is named by the other verses that have it:
  // "Found in 3 verses" alone would not tell two phrases apart.
  const references = useMemo(() => {
    const names = phrase.verses
      .slice(0, NAMING_VERSES)
      .map(({verseKey: key}, index) =>
        hafsVerseLabel(key, index === 0 && rewayah !== 'hafs'),
      );
    const more = phrase.verses.length - names.length;
    if (more) names.push(t('relatedVerses.more', {count: more}));
    return names.join(t('wordReadings.listSeparator'));
  }, [phrase, rewayah, t]);
  const found = t('sharedPhrases.foundIn', {count: phrase.verseCount});
  return (
    <Pressable
      accessibilityRole="button"
      // The words are drawn, so a screen reader cannot find them itself.
      accessibilityLabel={`${words || references}\n${found}`}
      accessibilityState={{expanded}}
      onPress={() => onPress(phrase.key)}
      {...hoverProps}
      style={({pressed}) => [
        styles.card,
        (pressed || hovered) && styles.cardPressed,
      ]}>
      {words ? (
        <VerseText
          text={words}
          rewayah={rewayah}
          width={width - CARD_INSET}
          fontSize={moderateScale(18)}
          color={theme.colors.text}
        />
      ) : (
        <Text style={styles.reference}>{references}</Text>
      )}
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
  type,
  verse,
  askedKey,
  rewayah,
  wordsReady,
  width,
  styles,
  onPress,
}: (
  | {type: 'verse'; verse: VersePhrase['verses'][number]}
  | {type: 'similar'; verse: SimilarVerse}
) & {
  /** The verse whose screen this is. */
  askedKey: string;
  rewayah: RewayahId;
  wordsReady: boolean;
  width: number;
  styles: VerseListStyles;
  onPress: (verseKey: string) => void;
}) {
  const {verseKey} = verse;
  const {text, highlights, marked} = useMemo(() => {
    if (!wordsReady) {
      return {text: '', highlights: undefined, marked: undefined};
    }
    const wordsOf = (key: string) =>
      digitalKhattDataService.getVerseWords(key, rewayah);
    const words = wordsOf(verseKey);
    return highlightedVerse(
      words,
      verseKey,
      verse.ranges,
      type === 'similar'
        ? differingWords(verse, words, askedKey, wordsOf(askedKey))
        : undefined,
    );
  }, [wordsReady, type, verse, verseKey, askedKey, rewayah]);
  return (
    <View style={type === 'verse' && styles.nested}>
      <VerseCard
        // The data is per Hafs verse: named so in another rewayah's sheet.
        label={hafsVerseLabel(verseKey, rewayah !== 'hafs')}
        text={text}
        rewayah={rewayah}
        width={type === 'verse' ? width - NESTED_INSET : width}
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
  const text = useVerseListText(verseKey, rewayah);
  const wordsReady = text.status === 'ready';

  const rows = useMemo(
    () => (shared ? sharedPhraseRows(shared, toggled) : []),
    [shared, toggled],
  );

  // Indexes, not rows: opening a phrase changes the rows at the same places.
  const [visible, setVisible] = useState<readonly number[]>([]);
  const handleViewable = useCallback(
    ({viewableItems}: {viewableItems: ViewToken<SharedPhraseRow>[]}) =>
      setVisible(viewableItems.flatMap(({index}) => index ?? [])),
    [],
  );
  const listed = !!shared && shared.phrases.length + shared.pairs.length > 0;
  useQfContentTime(
    listed
      ? {
          name: 'shared_phrases_reading_time',
          props: {ayah_key: verseKey, list: listOnScreen(rows, visible)},
        }
      : null,
    useSheetFront(),
  );

  const handleLayout = useCallback((event: LayoutChangeEvent) => {
    setWidth(Math.floor(event.nativeEvent.layout.width));
  }, []);

  const handleVersePress = useCallback(
    (target: string) => {
      const page = pageOfVerse(target);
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
      const card = {
        askedKey: verseKey,
        rewayah,
        wordsReady,
        width,
        styles,
        onPress: handleVersePress,
      };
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
          return <OtherVerseCard type="verse" verse={item.verse} {...card} />;
        case 'similar':
          return <OtherVerseCard type="similar" verse={item.verse} {...card} />;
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
        onViewableItemsChanged={handleViewable}
        renderScrollComponent={SheetScrollView}
        showsVerticalScrollIndicator={false}
        ListHeaderComponent={
          wordsReady ? null : (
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
