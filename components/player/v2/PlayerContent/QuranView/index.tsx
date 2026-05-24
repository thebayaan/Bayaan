import React, {useCallback, useRef, useEffect, useState, useMemo} from 'react';
import {
  View,
  StyleSheet,
  Pressable,
  useWindowDimensions,
  type LayoutChangeEvent,
} from 'react-native';
import {moderateScale, verticalScale} from '@/utils/scale';
import {useResponsive} from '@/hooks/useResponsive';
import {Ionicons} from '@expo/vector-icons';
import {useTheme} from '@/hooks/useTheme';
import {useReadingThemeColors} from '@/hooks/useReadingThemeColors';
import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {Surah} from '@/types/quran';
import {VerseItem} from './VerseItem';
import BasmalaHeader from './BasmalaHeader';
import SurahDivider, {computeDividerTotalHeight} from './SurahDivider';
import {
  FlashList,
  type FlashListRef,
  type ListRenderItemInfo,
} from '@shopify/flash-list';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import type {MushafArabicTextWeight} from '@/store/mushafSettingsStore';
import {useTajweedStore} from '@/store/tajweedStore';
import {mushafPreloadService} from '@/services/mushaf/MushafPreloadService';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import {useTimestampStore} from '@/store/timestampStore';
import {
  enhancedVersesBySurah,
  rebuildEnhancedVerses,
  type EnhancedVerse,
} from '@/utils/enhancedVerseData';
import {getTranslationName} from '@/utils/translationLookup';
import {useCurrentTrackRewayah} from '@/hooks/useCurrentTrackRewayah';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useReciterStore} from '@/store/reciterStore';
import {getSurahMetadataSync} from '@/services/dataService';

const surahData = require('@/data/surahData.json') as Surah[];

// Module-scope header — stable component identity prevents FlashList unmount/remount
interface QuranListHeaderProps {
  surahNumber: number;
  showBismillah: boolean;
  width: number;
  textColor: string;
  nameColor: string;
  showTajweed: boolean;
  fontMgr: SkTypefaceFontProvider | null;
  dkFontFamily: string;
  indexedTajweedData: IndexedTajweedData | null;
  arabicTextWeight: MushafArabicTextWeight;
  showAllahNameHighlight: boolean;
  allahNameHighlightColor: string;
}

const QuranListHeader = React.memo<QuranListHeaderProps>(
  ({
    surahNumber,
    showBismillah,
    width,
    textColor,
    nameColor,
    showTajweed,
    fontMgr,
    dkFontFamily,
    indexedTajweedData,
    arabicTextWeight,
    showAllahNameHighlight,
    allahNameHighlightColor,
  }) => (
    <>
      <SurahDivider
        width={width}
        surahNumber={surahNumber}
        textColor={textColor}
        nameColor={nameColor}
      />
      <BasmalaHeader
        visible={showBismillah}
        width={width}
        textColor={nameColor}
        showTajweed={showTajweed}
        fontMgr={fontMgr}
        dkFontFamily={dkFontFamily}
        indexedTajweedData={indexedTajweedData}
        arabicTextWeight={arabicTextWeight}
        showAllahNameHighlight={showAllahNameHighlight}
        allahNameHighlightColor={allahNameHighlightColor}
      />
    </>
  ),
);
QuranListHeader.displayName = 'QuranListHeader';

interface QuranViewProps {
  currentSurah: number;
  onVersePress: (verseKey: string) => void;
  showTranslation?: boolean;
  showTransliteration?: boolean;
  transliterationFontSize: number;
  translationFontSize: number;
  arabicFontSize: number;
  contentPaddingTop?: number;
  contentPaddingBottom?: number;
  /** When the player is in a tablet split layout, width of the left pane (defaults to window). */
  parentContentWidth?: number;
}

export const QuranView: React.FC<QuranViewProps> = ({
  currentSurah,
  onVersePress,
  showTranslation = false,
  showTransliteration = false,
  transliterationFontSize,
  translationFontSize,
  arabicFontSize,
  contentPaddingTop,
  contentPaddingBottom,
  parentContentWidth,
}) => {
  const {theme} = useTheme();
  const readingColors = useReadingThemeColors();
  const {width: screenWidth} = useWindowDimensions();
  const {isTablet} = useResponsive();
  const horizontalPad = moderateScale(20);
  const maxReadingColumn = isTablet ? 680 : Number.POSITIVE_INFINITY;
  const baseWidth = parentContentWidth ?? screenWidth;
  const contentWidth = Math.min(
    baseWidth - 2 * horizontalPad,
    maxReadingColumn,
  );
  const listRef = useRef<FlashListRef<EnhancedVerse>>(null);
  // Note: not wiring `useBottomSheetScrollableCreator()` here. The gorhom
  // wrapper intercepts imperative `scrollToIndex` calls when the sheet
  // state machine hasn't transitioned to EXTENDED/FILL_PARENT, which on
  // iOS Release causes partial-recitation seeks to silently no-op (track
  // lands at ayah 1 instead of the partial range start). The sheet is
  // already dismissable via the (x) button in the player header, so the
  // pan-down-to-close gesture is not required.
  const trackRewayah = useCurrentTrackRewayah();
  const surah = surahData.find(s => s.id === currentSurah);

  // Ayah timestamp tracking
  const currentVerseKey = useTimestampStore(s => s.currentAyah?.verseKey);
  const isLocked = useTimestampStore(s => s.isLocked);
  const setIsLocked = useTimestampStore(s => s.setIsLocked);

  // Granular mushaf settings selectors (avoid full-store subscription)
  const showTajweed = useMushafSettingsStore(s => s.showTajweed);
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const showAllahNameHighlight = useMushafSettingsStore(
    s => s.showAllahNameHighlight,
  );
  const allahNameHighlightColorSetting = useMushafSettingsStore(
    s => s.allahNameHighlightColor,
  );
  const selectedTranslationId = useMushafSettingsStore(
    s => s.selectedTranslationId,
  );
  const showWBW = useMushafSettingsStore(s => s.showWBW);
  const wbwShowTranslation = useMushafSettingsStore(s => s.wbwShowTranslation);
  const wbwShowTransliteration = useMushafSettingsStore(
    s => s.wbwShowTransliteration,
  );
  const translationName = getTranslationName(selectedTranslationId);
  const allahNameHighlightColor = useMemo(
    () =>
      getAllahNameHighlightColorHex(
        allahNameHighlightColorSetting,
        theme.isDarkMode,
      ),
    [allahNameHighlightColorSetting, theme.isDarkMode],
  );

  // Counter to force re-render when enhanced verses are rebuilt (async)
  const [, setRebuildCounter] = useState(0);

  // Measured ListHeaderComponent height (SurahDivider + BasmalaHeader). Used
  // as a negative `viewOffset` on every scrollToIndex so the target verse
  // lands fully below the header rather than partially behind it. FlashList
  // v2's `initialScrollIndex` + `scrollToIndex` compute their target offset
  // from item layouts only; without this compensation, the 5%/30%
  // viewPositions land inside the header band. Header height varies (Skia
  // font metrics + responsive width) so onLayout is preferred over a
  // constant. Stored in a ref so a measurement change doesn't itself
  // re-trigger the surah-change effect — the ref is read at scroll time.
  // Initial 0 → first paint may briefly under-shoot; the 2-rAF deferred
  // scrollToIndex below corrects it once onLayout has run.
  const headerHeightRef = useRef(0);
  const handleHeaderLayout = useCallback((e: LayoutChangeEvent) => {
    headerHeightRef.current = e.nativeEvent.layout.height;
  }, []);

  // DK Skia rendering: derive font family and fontMgr from mushafRenderer
  const isDK =
    (mushafRenderer === 'dk_v1' ||
      mushafRenderer === 'dk_v2' ||
      mushafRenderer === 'dk_indopak') &&
    mushafPreloadService.initialized &&
    digitalKhattDataService.initialized;
  const dkFontFamily =
    mushafRenderer === 'dk_indopak'
      ? 'DigitalKhattIndoPak'
      : mushafRenderer === 'dk_v1'
        ? 'DigitalKhattV1'
        : 'DigitalKhattV2';
  const fontMgr = isDK ? mushafPreloadService.fontMgr : null;

  // Tajweed data for DK Skia rendering (verse-level indexed)
  const indexedTajweedData = useTajweedStore(s => s.indexedTajweedData);

  // Only need the loader — VerseItem subscribes to its own annotation data
  const loadAnnotationsForSurah = useVerseAnnotationsStore(
    s => s.loadAnnotationsForSurah,
  );

  // Load annotations when surah changes
  useEffect(() => {
    loadAnnotationsForSurah(currentSurah);
  }, [currentSurah, loadAnnotationsForSurah]);

  // Rebuild enhanced verse data when translation changes
  useEffect(() => {
    rebuildEnhancedVerses(selectedTranslationId).then(rebuilt => {
      if (rebuilt) setRebuildCounter(c => c + 1);
    });
  }, [selectedTranslationId]);

  // Direct lookup from module-scope pre-built arrays — zero computation per surah change
  const verses = enhancedVersesBySurah[currentSurah] ?? [];

  // Reciter + rewaya of the currently-playing track — used to look up the
  // partial-recitation range (surah_metadata) so the initial scroll lands
  // on the partial's start ayah instead of always ayah 1. Granular
  // selectors avoid re-renders on every player tick.
  const trackReciterId = usePlayerStore(
    s => s.queue.tracks[s.queue.currentIndex]?.reciterId,
  );
  const trackRewayatId = usePlayerStore(
    s => s.queue.tracks[s.queue.currentIndex]?.rewayatId,
  );

  // Subscribe to catalog initialization so the partialStartIndex memo
  // recomputes once `RECITERS` populates. Without this, deep-link or
  // fast-tap cold-starts that mount QuranView before the R2 catalog has
  // loaded see `getSurahMetadataSync` return null → memo returns -1 →
  // partial seek never fires for the rest of the session. Codifies the
  // Sprint 20 standing rule. In Debug, Metro startup hides this race; in
  // Release the app boots fast enough for users to tap Continue Listening
  // before the catalog has hit the in-memory store.
  const reciterStoreInitialized = useReciterStore(s => s.isInitialized);

  // For partial recitations, the index of the range-start ayah in `verses`.
  // -1 when the track is full-surah, the rewaya is unknown, or the verse
  // isn't yet loaded. Drives both `initialScrollIndex` on FlashList (handles
  // the cold-mount case natively during layout pass) and the deferred
  // scrollToIndex in the surah-change effect below (handles in-app surah
  // switches where the FlashList stays mounted across re-renders).
  const partialStartIndex = useMemo(() => {
    if (!trackReciterId) return -1;
    const meta = getSurahMetadataSync(
      trackReciterId,
      trackRewayatId,
      currentSurah,
    );
    if (!meta || meta.is_full || !meta.range) return -1;
    const targetKey = `${currentSurah}:${meta.range.from}`;
    return verses.findIndex(v => v.verse_key === targetKey);
  }, [
    trackReciterId,
    trackRewayatId,
    currentSurah,
    verses,
    reciterStoreInitialized,
  ]);

  // Reset scroll position when currentSurah changes. For partial recitations,
  // defer scrollToIndex two animation frames so FlashList has time to
  // re-layout for the new `data`. `initialScrollIndex` (set below) handles
  // the cold-mount case natively; this effect handles in-app surah switches
  // where the FlashList stays mounted across re-renders.
  useEffect(() => {
    if (!listRef.current) return;
    setIsLocked(true);
    if (partialStartIndex >= 0) {
      requestAnimationFrame(() => {
        requestAnimationFrame(() => {
          if (!listRef.current) return;
          listRef.current.scrollToIndex({
            index: partialStartIndex,
            animated: false,
            viewPosition: 0.05,
            viewOffset: -headerHeightRef.current,
          });
        });
      });
    } else {
      listRef.current.scrollToOffset({offset: 0, animated: false});
    }
  }, [currentSurah, partialStartIndex, setIsLocked]);

  // Auto-scroll to active ayah (only when locked)
  useEffect(() => {
    if (!currentVerseKey || !isLocked || !listRef.current) return;

    const index = verses.findIndex(v => v.verse_key === currentVerseKey);
    if (index === -1) return;

    try {
      listRef.current.scrollToIndex({
        index,
        animated: true,
        viewPosition: 0.3,
        viewOffset: -headerHeightRef.current,
      });
    } catch {
      // Index may be out of range during recycling — ignore
    }
  }, [currentVerseKey, verses, isLocked]);

  // Render verse items — annotations handled inside VerseItem via per-key selectors
  const renderItem = useCallback(
    ({item}: ListRenderItemInfo<EnhancedVerse>) => (
      <VerseItem
        verse={item}
        onVersePress={onVersePress}
        textColor={readingColors.text}
        borderColor={theme.colors.border}
        showTranslation={showTranslation}
        showTransliteration={showTransliteration}
        showTajweed={showTajweed}
        arabicFontFamily={'Uthmani'}
        transliterationFontSize={transliterationFontSize}
        translationFontSize={translationFontSize}
        arabicFontSize={arabicFontSize}
        fontMgr={fontMgr}
        dkFontFamily={dkFontFamily}
        indexedTajweedData={indexedTajweedData}
        isActive={isLocked && item.verse_key === currentVerseKey}
        translationName={translationName}
        translationId={selectedTranslationId}
        showWBW={showWBW}
        wbwShowTranslation={wbwShowTranslation}
        wbwShowTransliteration={wbwShowTransliteration}
        rewayah={trackRewayah}
      />
    ),
    [
      onVersePress,
      readingColors.text,
      theme.colors.border,
      showTranslation,
      showTransliteration,
      showTajweed,
      transliterationFontSize,
      translationFontSize,
      arabicFontSize,
      fontMgr,
      dkFontFamily,
      indexedTajweedData,
      currentVerseKey,
      isLocked,
      translationName,
      selectedTranslationId,
      showWBW,
      wbwShowTranslation,
      wbwShowTransliteration,
      arabicTextWeight,
      showAllahNameHighlight,
      allahNameHighlightColor,
      trackRewayah,
    ],
  );

  // Key extractor for items
  const keyExtractor = useCallback((item: EnhancedVerse) => item.verse_key, []);

  const effectivePaddingTop = Math.max(
    0,
    (contentPaddingTop || 0) - computeDividerTotalHeight(contentWidth),
  );

  const effectivePaddingBottom =
    (contentPaddingBottom || 0) + verticalScale(60);

  if (!surah || !verses.length) {
    return null;
  }

  return (
    <View style={styles.container}>
      <FlashList
        ref={listRef}
        key={currentSurah}
        style={{width: contentWidth, height: '100%'}}
        data={verses}
        renderItem={renderItem}
        extraData={`${showWBW}-${wbwShowTranslation}-${wbwShowTransliteration}-${showTajweed}-${arabicFontSize}-${arabicTextWeight}-${showTranslation}-${showTransliteration}-${showAllahNameHighlight}-${allahNameHighlightColor}`}
        keyExtractor={keyExtractor}
        initialScrollIndex={
          partialStartIndex >= 0 ? partialStartIndex : undefined
        }
        ListHeaderComponent={
          <View onLayout={handleHeaderLayout}>
            <QuranListHeader
              surahNumber={currentSurah}
              showBismillah={!!surah?.bismillah_pre}
              width={contentWidth}
              textColor={readingColors.textSecondary}
              nameColor={readingColors.text}
              showTajweed={showTajweed}
              fontMgr={fontMgr}
              dkFontFamily={dkFontFamily}
              indexedTajweedData={indexedTajweedData}
              arabicTextWeight={arabicTextWeight}
              showAllahNameHighlight={showAllahNameHighlight}
              allahNameHighlightColor={allahNameHighlightColor}
            />
          </View>
        }
        contentContainerStyle={{
          paddingTop: effectivePaddingTop,
          paddingBottom: effectivePaddingBottom,
        }}
        showsVerticalScrollIndicator={false}
        bounces={true}
        overScrollMode="never"
        drawDistance={1500}
        onScrollBeginDrag={() => {
          if (currentVerseKey) {
            setIsLocked(false);
          }
        }}
      />
      {!isLocked && currentVerseKey && (
        <Pressable
          style={[styles.recenterButton, {backgroundColor: theme.colors.card}]}
          onPress={() => {
            setIsLocked(true);
            const index = verses.findIndex(
              v => v.verse_key === currentVerseKey,
            );
            if (index !== -1 && listRef.current) {
              listRef.current.scrollToIndex({
                index,
                animated: true,
                viewPosition: 0.3,
                viewOffset: -headerHeightRef.current,
              });
            }
          }}>
          <Ionicons name="locate-outline" size={20} color={theme.colors.text} />
        </Pressable>
      )}
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    width: '100%',
    height: '100%',
    backgroundColor: 'transparent',
    overflow: 'hidden',
    alignItems: 'center',
  },
  recenterButton: {
    position: 'absolute',
    bottom: verticalScale(16),
    right: moderateScale(16),
    width: moderateScale(40),
    height: moderateScale(40),
    borderRadius: moderateScale(20),
    alignItems: 'center',
    justifyContent: 'center',
    elevation: 4,
    shadowColor: '#000',
    shadowOffset: {width: 0, height: 2},
    shadowOpacity: 0.25,
    shadowRadius: 4,
  },
});
