import React, {
  useMemo,
  useState,
  useCallback,
  useSyncExternalStore, // @ai
} from 'react';
import {View, Text, StyleSheet} from 'react-native';
import {moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import Color from 'color';
import {SheetScrollView} from './sheetGestures';
import {WBWVerseView} from '@/components/player/v2/PlayerContent/QuranView/WBWVerseView';
// @ai-start
import {
  getDkFontFamily,
  useMushafSettingsStore,
  type RewayahId,
} from '@/store/mushafSettingsStore';
// @ai-end
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {useTajweedStore} from '@/store/tajweedStore';
import {
  selectionWordParts,
  wbwParts,
  type UnitStart,
  type WordStudyPart,
} from './verseUnitScreens'; // @ai
import {unitSelection} from '@/components/share/rewayahVerseSelection'; // @ai
import {dkPositionsForWbwWord} from '@/services/mushaf/wordReadingsFormat'; // @ai
import type {WordRef} from './wordStudy'; // @ai
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime'; // @ai

interface WBWContentProps {
  surahNumber: number;
  ayahNumber: number;
  // @ai-start
  /** Rewayah of the verse the sheet was opened for. Word-by-word data is
   *  Hafs-only, so this only drives the "shown in Hafs" notice. */
  rewayah?: RewayahId;
  /** Another rewayah's verse: one view per Hafs verse holding its words.
   *  Absent for Hafs (unchanged). */
  unitStart?: UnitStart;
  /** A long-press on a word studies it (Word Study, at its Hafs verse and
   *  word-by-word position). Absent: it lifts the word, as before. */
  onOpenWord?: (word: WordRef) => void;
  // @ai-end
  onBack: () => void;
}

// @ai-start
export const WBWContent: React.FC<WBWContentProps> = ({
  surahNumber,
  ayahNumber,
  rewayah, // @ai
  unitStart, // @ai
  onOpenWord, // @ai
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);

  const verseKey = `${surahNumber}:${ayahNumber}`;

  // Inherit mushaf font settings
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicFontSize = useMushafSettingsStore(s => s.arabicFontSize);
  const showTranslation = useMushafSettingsStore(s => s.wbwShowTranslation);
  const showTransliteration = useMushafSettingsStore(
    s => s.wbwShowTransliteration,
  );
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColorSetting = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const showTajweed = useMushafSettingsStore(s => s.showTajweed);
  const allahNameHighlightColor = useMemo(
    () =>
      getAllahNameHighlightColorHex(
        allahNameHighlightColorSetting,
        theme.isDarkMode,
      ),
    [allahNameHighlightColorSetting, theme.isDarkMode],
  );

  // @ai-start
  // The grid always draws Hafs words (word-by-word data is Hafs-aligned).
  const dkFontFamily = getDkFontFamily(mushafRenderer, 'hafs');

  // The Hafs words come from the data service's side cache when the mushaf
  // is on another rewayah. WBWVerseView memoizes them per verse, so remount
  // it once they arrive instead of leaving the grid empty. Readiness is the
  // service's load state, not a non-empty word list.
  const hafsWordsReady = useSyncExternalStore(
    digitalKhattDataService.subscribeCacheChanges,
    () => digitalKhattDataService.isRewayahReady('hafs'),
  );
  // @ai-end

  const isDK =
    mushafPreloadService.initialized && digitalKhattDataService.initialized;
  const subscribedFontMgr = useMushafFontMgr();
  const fontMgr = isDK ? subscribedFontMgr : null;

  const indexedTajweedData = useTajweedStore(s => s.indexedTajweedData);

  // @ai-start
  const parts = useMemo(
    () => wbwParts(verseKey, unitStart),
    [verseKey, unitStart],
  );

  // Track selected word (for tap highlight), per Hafs verse shown
  const [selectedWord, setSelectedWord] = useState<{
    verseKey: string;
    position: number;
  } | null>(null);

  // Another rewayah's verse holds only some words of a Hafs verse, while
  // the grid draws the whole Hafs verse: only the verse's own words open
  // Word Study (its selection is cut to them); the others are lifted.
  const studyRanges = useMemo(() => {
    if (!unitStart) return null;
    const studyParts = selectionWordParts(
      unitSelection(unitStart.model, [unitStart.unit]),
    );
    return new Map<string, WordStudyPart['wordRange']>(
      studyParts.map(p => [p.verseKey, p.wordRange]),
    );
  }, [unitStart]);

  const wordPressHandlers = useMemo(
    () =>
      new Map(
        parts.map(part => {
          const inStudy = (position: number) => {
            if (!studyRanges) return true;
            if (!studyRanges.has(part.verseKey)) return false;
            const range = studyRanges.get(part.verseKey);
            if (!range) return true;
            return dkPositionsForWbwWord(part.verseKey, position).some(
              p => p >= range.first && p <= range.last,
            );
          };
          return [
            part.verseKey,
            (position: number) =>
              onOpenWord && inStudy(position)
                ? onOpenWord({verseKey: part.verseKey, position})
                : setSelectedWord(prev =>
                    prev?.verseKey === part.verseKey &&
                    prev.position === position
                      ? null
                      : {verseKey: part.verseKey, position},
                  ),
          ] as const;
        }),
      ),
    [parts, onOpenWord, studyRanges],
  );
  // @ai-end

  // no-op handlers (not needed in sheet context)
  const noop = useCallback(() => undefined, []);

  // @ai-start
  // Reading time once the words can be drawn; the first Hafs verse shown.
  useQfContentTime(
    hafsWordsReady && parts.length > 0
      ? {name: 'wbw_reading_time', props: {ayah_key: parts[0].verseKey}}
      : null,
    useSheetFront(),
  );
  // @ai-end

  return (
    <SheetScrollView
      contentContainerStyle={styles.container}
      showsVerticalScrollIndicator={false}>
      {/* @ai-start */}
      {parts.map(part => (
        <React.Fragment key={part.verseKey}>
          {part.caption !== null && (
            <Text style={styles.partCaption}>{part.caption}</Text>
          )}
          <View style={styles.wbwWrapper}>
            <WBWVerseView
              key={`${part.verseKey}:${hafsWordsReady ? 'ready' : 'loading'}`}
              verseKey={part.verseKey}
              rewayah={rewayah}
              textColor={theme.colors.text}
              arabicFontSize={arabicFontSize}
              dkFontFamily={dkFontFamily}
              fontMgr={fontMgr}
              showTranslation={showTranslation}
              showTransliteration={showTransliteration}
              onWordPress={wordPressHandlers.get(part.verseKey) ?? noop}
              selectedWordPosition={
                selectedWord?.verseKey === part.verseKey
                  ? selectedWord.position
                  : null
              }
              showTajweed={showTajweed}
              indexedTajweedData={indexedTajweedData}
              arabicTextWeight={arabicTextWeight}
              showAllahNameHighlight={showAllahNameHighlight}
              allahNameHighlightColor={allahNameHighlightColor}
              onTap={noop}
            />
          </View>
        </React.Fragment>
      ))}
      {/* @ai-end */}
    </SheetScrollView>
  );
};
// @ai-end

const createStyles = (theme: Theme) =>
  StyleSheet.create({
    container: {
      paddingHorizontal: moderateScale(4),
      paddingTop: moderateScale(8),
      paddingBottom: moderateScale(20),
    },
    // @ai-start
    partCaption: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: 0.3,
      marginTop: verticalScale(6),
      marginBottom: verticalScale(6),
      marginLeft: moderateScale(4),
    },
    // @ai-end
    wbwWrapper: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      borderRadius: moderateScale(14),
      overflow: 'hidden',
      paddingHorizontal: moderateScale(10),
      paddingVertical: verticalScale(8),
    },
  });
