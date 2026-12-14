import React, {memo, useCallback, useEffect, useMemo, useState} from 'react';
import {
  StyleSheet,
  Pressable,
  Text,
  View,
  type AccessibilityActionEvent, // @ai
  type LayoutChangeEvent,
} from 'react-native';
import {moderateScale, verticalScale} from '@/utils/scale';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';
import {Verse} from '@/types/quran';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import FormattedTextRenderer from '@/components/utils/FormattedText';
import {Feather, Ionicons} from '@expo/vector-icons';
import {useTajweedStore} from '@/store/tajweedStore';
import {
  selectUnitAnnotations, // @ai
  useVerseAnnotationsStore,
} from '@/store/verseAnnotationsStore';
import {useVerseSelectionStore} from '@/store/verseSelectionStore';
import {HIGHLIGHT_COLORS} from '@/types/verse-annotations'; // @ai
import {SheetManager} from 'react-native-actions-sheet';
import {mediumHaptics} from '@/utils/haptics';
import {tajweedColors} from '@/constants/tajweedColors';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import type {RewayahWordsStatus} from '@/hooks/useRewayahWords'; // @ai
import SkiaVerseText from './SkiaVerseText';
import {WBWVerseView} from './WBWVerseView';
// @ai-start
import {
  unitVerseActionsPayload,
  unnumberedWordStudyPayload,
  type VerseUnitRow,
} from './verseUnitRows';
import {
  UnitRowTranslations,
  UnitRowWordByWord,
  VerseRowReflections,
  type UnitRowWord,
} from './VerseUnitRowContent';
import {
  openReflectionAction,
  ReflectionLinkContext,
  type ReflectionLink,
  type RegisterReflectionLink,
} from '@/components/mushaf/reflectionLinkAction';
// @ai-end
import {
  getEffectiveTranslationId,
  getFootnoteText,
  getRenderedTranslationName,
} from '@/utils/translationLookup';
// @ai-start
import {useTranslation} from 'react-i18next';
import {localizeDigits} from '@/i18n/format';
import {isRTL} from '@/utils/rtl';
import {useTranslationStore} from '@/store/translationStore';
// @ai-end

// Type for processed word data from store
interface ProcessedTajweedWord {
  word_index: number;
  location: string;
  segments: {
    text: string;
    rule: string | null;
  }[];
}

// Interface for footnote data
interface FootnoteData {
  id: string;
  number: string;
  content?: string;
}

// @ai-start
// Text of a left-to-right script (the transliteration, an English
// translation) starts at the physical left, text of a right-to-left one at
// the right. React Native swaps textAlign left and right in an RTL layout,
// so in the Arabic UI 'left' set English text against the right edge.
const PHYSICAL_LEFT = isRTL ? 'right' : 'left';
const PHYSICAL_RIGHT = isRTL ? 'left' : 'right';
// @ai-end

// Shown in place of the Arabic line when the rewayah's words fail to load. @ai
const TEXT_UNAVAILABLE_MESSAGE = "Verse text couldn't be loaded.";

interface VerseItemProps {
  verse: Verse & {translation?: string; transliteration?: string};
  onVersePress: (verseKey: string) => void;
  textColor: string;
  borderColor: string;
  showTranslation?: boolean;
  showTransliteration?: boolean;
  showTajweed: boolean;
  arabicFontFamily: 'Uthmani';
  transliterationFontSize: number;
  translationFontSize: number;
  arabicFontSize: number;
  fontMgr: SkTypefaceFontProvider | null;
  dkFontFamily: string;
  /** Font of the word-by-word grid, which always shows Hafs words (defaults
   *  to dkFontFamily). @ai */
  wbwFontFamily?: string;
  indexedTajweedData: IndexedTajweedData | null;
  isActive?: boolean;
  translationName?: string;
  translationId?: string;
  source?: 'player' | 'mushaf';
  showWBW?: boolean;
  wbwShowTranslation?: boolean;
  wbwShowTransliteration?: boolean;
  /** Rewayah the Arabic text is rendered in. Player context: passes the
   *  currently-playing track's rewayah. Mushaf context: can be omitted to
   *  follow the active mushaf rewayah automatically. */
  rewayah?: import('@/store/mushafSettingsStore').RewayahId;
  // @ai-start
  /**
   * Decision 3: the row is this rewayah verse (or the unnumbered Fatiha
   * basmala) from buildVerseUnitRows; pass the same object as `verse`. Its
   * label, text, selection, bookmark / note dots and verse-actions payload
   * follow the rewayah's own verse, and its translation, notes and word by
   * word come per Hafs verse it holds. The basmala row has no number and no
   * verse actions; a word of its grid opens Word Study alone. Omitted: a
   * Hafs verse row, exactly as before.
   */
  unitRow?: VerseUnitRow;
  /**
   * Shown as selected whatever the verse selection store holds: the mushaf's
   * list modes pass the verse the reader was taken to (a search result, a
   * bookmark, a link), which the mushaf's own selection store holds.
   */
  selected?: boolean;
  // @ai-end
}

/**
 * Pre-render optimized tajweed segment
 * This component is memoized to prevent re-renders when parent re-renders
 */
const TajweedSegment = memo(({text, color}: {text: string; color: string}) => (
  <Text style={{color}}>{text}</Text>
));
TajweedSegment.displayName = 'TajweedSegment';

// @ai-start
export const VerseItem = memo<VerseItemProps>(
  ({
    verse,
    onVersePress,
    textColor,
    borderColor,
    showTranslation,
    showTransliteration,
    showTajweed,
    arabicFontFamily,
    transliterationFontSize,
    translationFontSize,
    arabicFontSize,
    fontMgr,
    dkFontFamily,
    wbwFontFamily, // @ai
    indexedTajweedData,
    isActive,
    translationName,
    translationId,
    source,
    showWBW,
    wbwShowTranslation,
    wbwShowTransliteration,
    rewayah,
    unitRow, // @ai
    selected, // @ai
  }) => {
    const {theme} = useTheme();
    const {t} = useTranslation(['player', 'common']);
    const verseKey = verse.verse_key;
    const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
    const mushafRewayah = useMushafSettingsStore(s => s.rewayah);
    // @ai-start
    // The QPC fallback below can only show Hafs text. In a non-Hafs context
    // (a rewayah track in the player, a rewayah mushaf's verse list) it is
    // never shown, not even for the first frame before the row is measured:
    // a neutral placeholder holds the place until DigitalKhatt draws the
    // rewayah's own text.
    const isHafsText =
      (unitRow?.rewayah ?? rewayah ?? mushafRewayah) === 'hafs';
    // A verse row of a rewayah: keys and numbers are that rewayah's
    // (verseKey is its unit key); null `unit` is the unnumbered basmala.
    const textRewayah = unitRow?.rewayah ?? rewayah;
    const isUnnumbered = unitRow !== undefined && unitRow.unit === null;
    // @ai-end
    const showAllahNameHighlight = useMushafSettingsStore(
      s => s.showAllahNameHighlight,
    );
    const allahNameHighlightColorSetting = useMushafSettingsStore(
      s => s.allahNameHighlightColor,
    );
    const allahNameHighlightColor = useMemo(
      () =>
        getAllahNameHighlightColorHex(
          allahNameHighlightColorSetting,
          theme.isDarkMode,
        ),
      [allahNameHighlightColorSetting, theme.isDarkMode],
    );

    // Per-verse-key annotation selectors — Zustand skips re-render when
    // THIS verse's specific value didn't change
    // @ai-start
    // A selected key means something only in its numbering: a Hafs verse row
    // matches a Hafs selection, a rewayah verse row one of its own rewayah.
    const selectionRewayah = unitRow ? unitRow.rewayah : 'hafs';
    const isSelectedHere = useVerseSelectionStore(
      useCallback(
        s =>
          s.selectedVerseKey === verseKey &&
          (s.selectedRewayah ?? 'hafs') === selectionRewayah,
        [verseKey, selectionRewayah],
      ),
    );
    const isSelected = isSelectedHere || !!selected;
    // @ai-end
    const selectVerse = useVerseSelectionStore(s => s.selectVerse);

    // @ai — a rewayah verse row is marked by every stored row that maps to
    // its verse in its rewayah (contract section 3: rows keep the rewayah
    // they were saved in, so a Hafs row of a split Hafs verse marks both
    // parts). selectUnitAnnotations is memoized per units and rows.
    const isBookmarked = useVerseAnnotationsStore(
      useCallback(
        s =>
          unitRow
            ? unitRow.unit !== null &&
              selectUnitAnnotations(s, unitRow.units).bookmarkedUnitKeys.has(
                unitRow.unit.key,
              )
            : s.bookmarkedVerseKeys.has(verseKey),
        [verseKey, unitRow],
      ),
    );
    const hasNote = useVerseAnnotationsStore(
      useCallback(
        s =>
          unitRow
            ? unitRow.unit !== null &&
              selectUnitAnnotations(s, unitRow.units).notedUnitKeys.has(
                unitRow.unit.key,
              )
            : s.notedVerseKeys.has(verseKey),
        [verseKey, unitRow],
      ),
    );
    // @ai-start
    // The verse's colour highlight. The rows showed bookmark and note marks
    // but never the colour, so a highlight picked in the verse sheet left
    // no trace in the list (the sheet then offered "Remove highlight").
    const highlightColor = useVerseAnnotationsStore(
      useCallback(
        s =>
          unitRow
            ? unitRow.unit !== null
              ? selectUnitAnnotations(s, unitRow.units).highlightColors[
                  unitRow.unit.key
                ]
              : undefined
            : s.highlights[verseKey],
        [verseKey, unitRow],
      ),
    );
    // @ai-end
    // Fetch tajweed data directly from store — granular selector means only
    // the ~10 visible VerseItems re-render when tajweed finishes loading
    const processedTajweedAyahData = useTajweedStore(
      s => s.indexedTajweedData?.[verseKey],
    );

    const isQPCSelected = true;

    const [activeFootnote, setActiveFootnote] = useState<FootnoteData | null>(
      null,
    );

    // Width for Skia canvas (measured via onLayout)
    const [arabicContainerWidth, setArabicContainerWidth] = useState(0);
    const handleArabicLayout = useCallback((e: LayoutChangeEvent) => {
      const w = e.nativeEvent.layout.width;
      setArabicContainerWidth(prev => (Math.abs(prev - w) > 1 ? w : prev));
    }, []);

    // Track which WBW word is highlighted (cleared when sheet closes)
    const [selectedWordPosition, setSelectedWordPosition] = useState<
      number | null
    >(null);
    // @ai — the same for a verse row's grids (one per Hafs verse it holds)
    const [selectedUnitWord, setSelectedUnitWord] =
      useState<UnitRowWord | null>(null);

    // @ai-start
    // RFC-018: VoiceOver reads this row as one element, so the inline
    // reflection's link cannot be reached inside it; the row offers it as a
    // custom action instead (reflectionLinkAction.ts), one per ayah card: a
    // merged rewayah row holds a card for each Hafs verse it owns.
    const [reflectionLinks, setReflectionLinks] = useState<
      ReadonlyMap<string, ReflectionLink>
    >(() => new Map());
    const registerReflectionLink = useCallback<RegisterReflectionLink>(link => {
      setReflectionLinks(current =>
        new Map(current).set(openReflectionAction(link.verseKey), link),
      );
      return () =>
        setReflectionLinks(current => {
          const name = openReflectionAction(link.verseKey);
          if (current.get(name) !== link) return current;
          const next = new Map(current);
          next.delete(name);
          return next;
        });
    }, []);
    const reflectionActions = useMemo(() => {
      if (reflectionLinks.size === 0) return undefined;
      // Several cards: name the ayah, so the actions can be told apart.
      const several = reflectionLinks.size > 1;
      return [...reflectionLinks].map(([name, link]) => ({
        name,
        label: several
          ? `${link.label} (${link.verseKey
              .split(':')
              .map(part => localizeDigits(part))
              .join(':')})`
          : link.label,
      }));
    }, [reflectionLinks]);
    const handleAccessibilityAction = useCallback(
      (event: AccessibilityActionEvent) => {
        reflectionLinks.get(event.nativeEvent.actionName)?.open();
      },
      [reflectionLinks],
    );
    // @ai-end

    // Reset footnote and word highlight when cell is recycled by FlashList
    useEffect(() => {
      setActiveFootnote(null);
      setSelectedWordPosition(null);
      setSelectedUnitWord(null); // @ai
    }, [verseKey]);

    // Batch all Color() derivations — only recomputed on theme or highlight change
    const derivedColors = useMemo(
      () => ({
        bg: Color(textColor).alpha(0.08).toString(),
        footnoteBg: Color(textColor).alpha(0.1).toString(),
        selectedBg: Color(textColor).alpha(0.06).toString(),
        optionsIcon: Color(textColor).alpha(0.5).toString(),
        translationSource: Color(textColor).alpha(0.6).toString(),
        activeBg: Color(textColor).alpha(0.12).toString(),
      }),
      [textColor],
    );

    // Handle footnote press: the footnote body of the edition actually shown
    // (the bundled Clear Quran has none; its markers are stripped). Footnote
    // ids are unique within an edition, so a verse row's Hafs verses share
    // this handler. @ai
    const toggleFootnote = useCallback(
      (footnoteId: string, footnoteNumber: string) => {
        // If tapping the same footnote again, close it
        if (activeFootnote && activeFootnote.id === footnoteId) {
          setActiveFootnote(null);
          return;
        }

        setActiveFootnote({
          id: footnoteId,
          number: footnoteNumber,
          content:
            getFootnoteText(
              getEffectiveTranslationId(translationId),
              footnoteId,
            ) ?? t('verse.footnoteDataUnavailable'),
        });
      },
      [activeFootnote, translationId, t], // @ai
    );

    const translationSourceName =
      translationName ?? getRenderedTranslationName(translationId);

    // Close the footnote display
    const closeFootnote = useCallback(() => {
      setActiveFootnote(null);
    }, []);

    // @ai-start
    // A verse row of a rewayah acts on the rewayah's own verse: it selects
    // the unit (in its rewayah's numbering) and opens the verse actions with
    // the unit (contract 4.1). The unnumbered Fatiha basmala is no verse
    // there: nothing to select, no actions.
    // With a word of its grid, the sheet opens on Word Study at that word
    // (a Hafs verse and word-by-word position); the promise settles when the
    // sheet closes. Null when there is no verse to act on.
    const openUnitActions = useCallback(
      (withHaptics: boolean, word?: UnitRowWord) => {
        if (!unitRow?.unit) return null;
        const payload = unitVerseActionsPayload(unitRow, source ?? 'player');
        if (!payload) return null;
        if (withHaptics) mediumHaptics();
        selectVerse(
          unitRow.unit.key,
          unitRow.unit.surah,
          unitRow.unit.ayah,
          unitRow.rewayah,
        );
        return SheetManager.show('verse-actions', {
          payload: word
            ? {
                ...payload,
                initialScreen: 'words' as const,
                word: {verseKey: word.hafsKey, position: word.position},
              }
            : payload,
        });
      },
      [unitRow, source, selectVerse],
    );
    // @ai-end

    // @ai-start
    // The verse-actions payload of a Hafs verse row: one builder, so the
    // long-press, options and word payloads stay the same.
    const hafsVerseActionsPayload = useCallback(
      () => ({
        verseKey,
        surahNumber: verse.surah_number,
        ayahNumber: verse.ayah_number,
        // arabicText omitted — the sheet reads from DK so it always
        // matches the current rewayah instead of the static Hafs
        // text on this VerseItem prop.
        translation: verse.translation || '',
        transliteration: verse.transliteration || '',
        source: source ?? 'player',
        rewayah,
      }),
      [verseKey, verse, source, rewayah],
    );
    // @ai-end

    // Long press → open verse actions sheet
    const handleLongPress = useCallback(() => {
      // @ai-start
      if (unitRow) {
        openUnitActions(true);
        return;
      }
      // @ai-end
      mediumHaptics();
      selectVerse(verseKey, verse.surah_number, verse.ayah_number);
      SheetManager.show('verse-actions', {
        payload: hafsVerseActionsPayload(), // @ai
      });
    }, [
      verseKey,
      verse,
      selectVerse,
      hafsVerseActionsPayload, // @ai
      unitRow,
      openUnitActions,
    ]); // @ai

    // Options button → same as long press
    const handleOptionsPress = useCallback(() => {
      // @ai-start
      if (unitRow) {
        openUnitActions(false);
        return;
      }
      // @ai-end
      selectVerse(verseKey, verse.surah_number, verse.ayah_number);
      SheetManager.show('verse-actions', {
        payload: hafsVerseActionsPayload(), // @ai
      });
    }, [
      verseKey,
      verse,
      selectVerse,
      hafsVerseActionsPayload, // @ai
      unitRow,
      openUnitActions,
    ]); // @ai

    // @ai-start
    // A word of the word-by-word grid: the verse is selected and its sheet
    // opens on Word Study at that word; the word stays lifted until the
    // sheet closes.
    const handleWordPress = useCallback(
      (position: number) => {
        setSelectedWordPosition(position);
        selectVerse(verseKey, verse.surah_number, verse.ayah_number);
        SheetManager.show('verse-actions', {
          payload: {
            ...hafsVerseActionsPayload(),
            initialScreen: 'words',
            word: {verseKey, position},
          },
        }).then(() => {
          setSelectedWordPosition(null);
        });
      },
      [verseKey, verse, selectVerse, hafsVerseActionsPayload],
    );

    // A verse row's word-by-word word: Word Study of the rewayah verse, at
    // the word of its HAFS verse (word by word is Hafs data, keyed by Hafs
    // verse and word position). A word of the unnumbered basmala, which is
    // no verse here: Word Study alone at that word (Hafs 1:1's words, shown
    // for the row's rewayah as its verses' are), with no verse selected.
    // The word stays lifted until the sheet closes.
    const handleUnitWordPress = useCallback(
      (word: UnitRowWord) => {
        const basmala =
          unitRow && !unitRow.unit
            ? unnumberedWordStudyPayload(unitRow, word, source ?? 'player')
            : null;
        const shown = basmala
          ? SheetManager.show('verse-actions', {payload: basmala})
          : openUnitActions(false, word);
        if (!shown) return;
        setSelectedUnitWord(word);
        shown.then(() => {
          setSelectedUnitWord(null);
        });
      },
      [unitRow, source, openUnitActions],
    );
    // @ai-end

    const handlePress = useCallback(() => {
      onVersePress(verseKey);
    }, [onVersePress, verseKey]);

    // --- Build Tajweed Nodes (Only if QPC and data available) ---
    const tajweedNodes = useMemo(() => {
      if (!isQPCSelected || !processedTajweedAyahData) return null;
      return (processedTajweedAyahData as ProcessedTajweedWord[]).flatMap(
        (wordData, wordIndex) => {
          const segments = wordData.segments.map((segment, segIndex) => {
            // Apply color based on showTajweed state from store
            const color =
              showTajweed && segment.rule
                ? tajweedColors[segment.rule] || textColor // Tajweed color or default
                : textColor; // Default color if tajweed off or no rule
            return (
              <TajweedSegment
                key={`${wordData.location}-${wordIndex}-${segIndex}`}
                text={segment.text}
                color={color}
              />
            );
          });
          // Add space between words
          if (
            wordIndex <
            (processedTajweedAyahData as ProcessedTajweedWord[]).length - 1
          ) {
            segments.push(<Text key={`${wordData.location}-space`}> </Text>);
          }
          return segments;
        },
      );
    }, [isQPCSelected, processedTajweedAyahData, showTajweed, textColor]);
    // --- End Building Nodes ---

    // Memoize container style — avoids Pressable function-form re-evaluation every frame
    const containerStyle = useMemo(
      () => [
        styles.container,
        {
          borderBottomColor: borderColor,
          // @ai-start
          // The colour highlight: below the follow-along and selection
          // tints, as on the pages. Spread so an unhighlighted row's style
          // is exactly as before.
          ...(highlightColor
            ? {
                backgroundColor: HIGHLIGHT_COLORS[highlightColor],
                borderRadius: moderateScale(8),
              }
            : null),
          // @ai-end
        },
        isActive && {
          backgroundColor: derivedColors.activeBg,
          borderRadius: moderateScale(8),
        },
        isSelected && {
          backgroundColor: derivedColors.selectedBg,
          borderRadius: moderateScale(8),
        },
      ],
      [
        borderColor,
        highlightColor, // @ai
        isActive,
        derivedColors.activeBg,
        isSelected,
        derivedColors.selectedBg,
      ],
    );

    // Memoize inline text styles — only change on theme/settings switch, never during scroll
    const arabicStyle = useMemo(
      () => [
        styles.arabicText,
        {
          color: textColor,
          fontSize: moderateScale(arabicFontSize),
          fontFamily: arabicFontFamily,
        },
      ],
      [textColor, arabicFontSize, arabicFontFamily],
    );

    const arabicStyleNoColor = useMemo(
      () => [
        styles.arabicText,
        {
          fontSize: moderateScale(arabicFontSize),
          fontFamily: arabicFontFamily,
        },
      ],
      [arabicFontSize, arabicFontFamily],
    );

    const transliterationStyle = useMemo(
      () => [
        styles.transliterationText,
        {color: textColor, fontSize: moderateScale(transliterationFontSize)},
      ],
      [textColor, transliterationFontSize],
    );

    // @ai-start
    // A downloaded translation in a right-to-left script (Urdu, Persian...)
    // is set from the right; the bundled ones are English.
    const translationIsRTL = useTranslationStore(
      useCallback(
        s =>
          translationId !== undefined &&
          s.downloadedMeta.some(
            m => m.identifier === translationId && m.direction === 'rtl',
          ),
        [translationId],
      ),
    );
    const translationStyle = useMemo(
      () =>
        translationIsRTL
          ? [
              styles.translationText,
              {color: textColor, fontSize: moderateScale(translationFontSize)},
              styles.rtlTranslationText,
            ]
          : [
              styles.translationText,
              {color: textColor, fontSize: moderateScale(translationFontSize)},
            ],
      [textColor, translationFontSize, translationIsRTL],
    );

    const translationSourceStyle = useMemo(
      () =>
        translationIsRTL
          ? [
              styles.translationSource,
              {color: derivedColors.translationSource},
              styles.rtlTranslationSource,
            ]
          : [
              styles.translationSource,
              {color: derivedColors.translationSource},
            ],
      [derivedColors.translationSource, translationIsRTL],
    );
    // @ai-end

    // @ai — notes under a verse row's Hafs content (a translation the
    // rewayah divides between verses, the transliteration's Hafs disclosure)
    const unitNoteStyle = useMemo(
      () => [styles.unitNote, {color: derivedColors.translationSource}],
      [derivedColors.translationSource],
    );

    // @ai-start
    // Neutral stand-in for the Arabic line while the rewayah's own text
    // cannot be drawn yet (fonts loading, row not measured, words loading):
    // about one line high, no text. If the words fail to load, say so rather
    // than show nothing (or another rewayah's text).
    const placeholderStyle = useMemo(
      () => ({height: Math.round(moderateScale(arabicFontSize) * 1.9)}),
      [arabicFontSize],
    );
    const renderTextPlaceholder = useCallback(
      (status: RewayahWordsStatus) =>
        status === 'error' || status === 'unavailable' ? (
          <Text
            style={[
              styles.textUnavailable,
              {color: derivedColors.translationSource},
            ]}>
            {TEXT_UNAVAILABLE_MESSAGE}
          </Text>
        ) : (
          <View
            style={placeholderStyle}
            accessibilityLabel="Loading verse text"
            testID="verse-text-placeholder"
          />
        ),
      [placeholderStyle, derivedColors.translationSource],
    );
    // @ai-end

    return (
      <Pressable
        style={containerStyle}
        onPress={handlePress}
        onLongPress={handleLongPress}
        accessibilityActions={reflectionActions} // @ai
        onAccessibilityAction={handleAccessibilityAction}>
        {/* @ai — the unnumbered basmala row: no number, no actions */}
        {isUnnumbered ? null : (
          <View style={styles.verseInfoContainer}>
            <View style={styles.verseInfoRow}>
              <View
                style={[
                  styles.verseInfoPill,
                  {backgroundColor: derivedColors.bg},
                ]}>
                {/* @ai — a verse row's surah_number / ayah_number are its
                 *  rewayah's own numbers: the pill reads '1:6' of Warsh. */}
                <Text style={[styles.verseInfo, {color: textColor}]}>
                  {localizeDigits(verse.surah_number)}:
                  {localizeDigits(verse.ayah_number)}
                </Text>
              </View>
              {isBookmarked && (
                <Feather
                  name="bookmark"
                  size={moderateScale(12)}
                  color={textColor}
                  style={styles.annotationIcon}
                />
              )}
              {hasNote && (
                <Feather
                  name="file-text"
                  size={moderateScale(12)}
                  color={textColor}
                  style={styles.annotationIcon}
                />
              )}
              <Pressable
                onPress={handleOptionsPress}
                hitSlop={8}
                style={styles.optionsButton}>
                <Feather
                  name="more-horizontal"
                  size={moderateScale(18)}
                  color={derivedColors.optionsIcon}
                />
              </Pressable>
            </View>
          </View>
        )}
        {/* ---> Arabic Text Rendering <-- */}
        {showWBW && unitRow ? (
          // @ai — a verse row: one Hafs grid per Hafs verse it holds, each
          // cut to the row's own words
          <UnitRowWordByWord
            row={unitRow}
            textColor={textColor}
            arabicFontSize={arabicFontSize}
            dkFontFamily={wbwFontFamily ?? dkFontFamily}
            fontMgr={fontMgr}
            showTranslation={wbwShowTranslation ?? true}
            showTransliteration={wbwShowTransliteration ?? false}
            selectedWord={selectedUnitWord}
            onWordPress={handleUnitWordPress}
            showTajweed={showTajweed}
            indexedTajweedData={indexedTajweedData}
            onTap={handlePress}
            onLongPress={handleLongPress}
            arabicTextWeight={arabicTextWeight}
            showAllahNameHighlight={showAllahNameHighlight}
            allahNameHighlightColor={allahNameHighlightColor}
          />
        ) : showWBW ? (
          <WBWVerseView
            verseKey={verseKey}
            textColor={textColor}
            arabicFontSize={arabicFontSize}
            dkFontFamily={wbwFontFamily ?? dkFontFamily} // @ai
            fontMgr={fontMgr}
            showTranslation={wbwShowTranslation ?? true}
            showTransliteration={wbwShowTransliteration ?? false}
            onWordPress={handleWordPress}
            selectedWordPosition={selectedWordPosition}
            showTajweed={showTajweed}
            indexedTajweedData={indexedTajweedData}
            onTap={handlePress}
            onLongPress={handleLongPress}
            arabicTextWeight={arabicTextWeight}
            showAllahNameHighlight={showAllahNameHighlight}
            allahNameHighlightColor={allahNameHighlightColor}
            rewayah={rewayah}
          />
        ) : (
          <View onLayout={handleArabicLayout}>
            {fontMgr && arabicContainerWidth > 0 ? (
              // DK Skia Rendering (Uthmani with Digital Khatt font)
              <SkiaVerseText
                // @ai — a verse row draws exactly its own slots (`words`);
                // its key only names a Hafs verse when the row is Hafs.
                verseKey={unitRow ? unitRow.unit?.key : verseKey}
                fontMgr={fontMgr}
                fontFamily={dkFontFamily}
                fontSize={moderateScale(arabicFontSize)}
                textColor={textColor}
                showTajweed={showTajweed}
                width={arabicContainerWidth}
                indexedTajweedData={indexedTajweedData}
                arabicTextWeight={arabicTextWeight}
                showAllahNameHighlight={showAllahNameHighlight}
                allahNameHighlightColor={allahNameHighlightColor}
                rewayah={textRewayah} // @ai
                words={unitRow?.words} // @ai
                renderPlaceholder={
                  isHafsText ? undefined : renderTextPlaceholder // @ai
                }
              />
            ) : !isHafsText ? (
              // @ai — never Hafs text in a non-Hafs context
              renderTextPlaceholder('loading')
            ) : isQPCSelected && tajweedNodes ? (
              // QPC Rendering: Always use generated tajweedNodes
              <Text style={arabicStyleNoColor}>{tajweedNodes}</Text>
            ) : (
              // Fallback (e.g., data is loading/missing)
              <Text style={arabicStyle}>
                {verse.text || t('common:status.loading')}
              </Text>
            )}
          </View>
        )}
        {/* ---> End Conditional Rendering <--- */}
        {/* RFC-018 — inline community-reflections slot, directly under the
         *  Arabic line. Default-noop for Bayaan (no
         *  branding.ayahCommunityReflectionsComponent wired → returns null).
         *  Mounted unconditionally here, which means it appears in ALL THREE
         *  VerseItem callers (player QuranView, ContinuousListView,
         *  ReadingPageView) — intentional: a fork's reflections surface in
         *  every verse-list context. The noop + the toggle/provider gates
         *  inside the component keep it free for forks that don't opt in. */}
        {/* @ai — the card hands its link to this row (a11y action) */}
        <ReflectionLinkContext.Provider value={registerReflectionLink}>
          <VerseRowReflections // @ai — a verse row: per Hafs verse it owns
            unitRow={unitRow} // @ai
            surahNumber={verse.surah_number}
            ayahNumber={verse.ayah_number}
            rowKey={verseKey} // @ai — the list's key, for its visibility
          />
        </ReflectionLinkContext.Provider>
        {/* @ai — the transliteration spells the Hafs reading: never under a
         *  rewayah's text, where it would read as that rewayah's. */}
        {showTransliteration && isHafsText && verse.transliteration && (
          <FormattedTextRenderer
            text={verse.transliteration}
            baseStyle={transliterationStyle}
          />
        )}
        {showTranslation && verse.translation && (
          <View>
            <FormattedTextRenderer
              text={verse.translation}
              baseStyle={translationStyle}
              onFootnotePress={toggleFootnote}
            />

            {/* Display Translation Source */}
            {verse.translation && (
              <Text style={translationSourceStyle}>
                {translationSourceName}
              </Text>
            )}
          </View>
        )}
        {unitRow ? (
          // @ai — a verse row carries no transliteration / translation of
          // its own ('', so the two blocks above render nothing): the
          // translation of each Hafs verse it owns and the shared-translation
          // notes come here (verseUnitRows.ts, contract 4.6).
          <UnitRowTranslations
            row={unitRow}
            showTranslation={!!showTranslation}
            showTransliteration={!!showTransliteration}
            translationStyle={translationStyle}
            transliterationStyle={transliterationStyle}
            translationSourceStyle={translationSourceStyle}
            noteStyle={unitNoteStyle}
            translationName={translationSourceName}
            onFootnotePress={toggleFootnote}
          />
        ) : null}

        {/* Footnote Display */}
        {activeFootnote && (
          <View
            style={[
              styles.footnoteContainer,
              {backgroundColor: derivedColors.footnoteBg},
            ]}>
            <View style={styles.footnoteHeader}>
              <Text style={[styles.footnoteTitle, {color: textColor}]}>
                {t('verse.footnote')}
              </Text>
              <Pressable
                onPress={closeFootnote}
                style={({pressed}) => [
                  styles.closeButton,
                  {opacity: pressed ? 0.7 : 1},
                ]}>
                <Ionicons name="close" size={20} color={textColor} />
              </Pressable>
            </View>
            <Text style={[styles.footnoteContent, {color: textColor}]}>
              {activeFootnote.content}
            </Text>
          </View>
        )}
      </Pressable>
    );
  },
);
// @ai-end

VerseItem.displayName = 'VerseItem';

// @ai-start
const styles = StyleSheet.create({
  container: {
    paddingVertical: verticalScale(12),
    paddingHorizontal: moderateScale(8),
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderRadius: moderateScale(8),
  },
  optionsButton: {
    marginLeft: 'auto',
    padding: moderateScale(4),
  },
  verseInfoContainer: {
    marginBottom: verticalScale(6),
  },
  verseInfoRow: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(4),
  },
  verseInfoPill: {
    paddingHorizontal: moderateScale(4),
    paddingVertical: moderateScale(3),
    borderRadius: moderateScale(6),
  },
  annotationIcon: {
    opacity: 0.7,
  },
  verseInfo: {
    fontSize: moderateScale(12),
    fontFamily: 'Manrope-Medium',
  },
  arabicText: {
    fontSize: moderateScale(24),
    // RN swaps left/right alignment in RTL; keep Quran text physically right.
    textAlign: isRTL ? 'left' : 'right',
    writingDirection: 'rtl',
  },
  // @ai-start
  textUnavailable: {
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(12),
    marginVertical: verticalScale(6),
  },
  unitNote: {
    fontSize: moderateScale(11),
    fontFamily: 'Manrope-Regular',
    marginTop: verticalScale(4),
    textAlign: 'left',
  },
  // @ai-end
  transliterationText: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-Regular',
    marginTop: verticalScale(8),
    textAlign: PHYSICAL_LEFT, // @ai — always Latin
    ...(isRTL ? {writingDirection: 'ltr'} : null), // @ai — iOS punctuation
  },
  translationText: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-Regular',
    marginTop: verticalScale(8),
    textAlign: PHYSICAL_LEFT, // @ai — see rtlTranslationText
    ...(isRTL ? {writingDirection: 'ltr'} : null), // @ai — iOS punctuation
  },
  // @ai-start
  rtlTranslationText: {
    textAlign: PHYSICAL_RIGHT,
    writingDirection: 'rtl',
  },
  rtlTranslationSource: {
    textAlign: PHYSICAL_RIGHT,
  },
  // @ai-end
  translationSource: {
    fontSize: moderateScale(11),
    fontFamily: 'Manrope-Regular',
    marginTop: verticalScale(2),
    marginBottom: verticalScale(4),
    textAlign: PHYSICAL_LEFT, // @ai — under its translation
    fontStyle: 'italic',
  },
  footnoteContainer: {
    marginTop: verticalScale(8),
    borderRadius: moderateScale(8),
    padding: moderateScale(12),
  },
  footnoteHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    marginBottom: verticalScale(8),
  },
  footnoteTitle: {
    fontSize: moderateScale(16),
    fontFamily: 'Manrope-Bold',
  },
  closeButton: {
    padding: moderateScale(4),
  },
  footnoteContent: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-Regular',
    lineHeight: moderateScale(20),
  },
});
// @ai-end
