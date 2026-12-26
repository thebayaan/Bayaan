/**
 * MushafPlayerOptionsSheet - Comprehensive playback settings
 *
 * Consolidates reciter selection, verse range, speed, repeat counts,
 * quick-select shortcuts, and a "Play Audio" CTA into a single sheet.
 */

import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react'; // @ai
import {View, Text, Pressable, StyleSheet} from 'react-native';
import * as qfMushaf from '@/services/analytics/mushafActions'; // @ai
import {ScaledSheet, moderateScale as ms} from '@/utils/scale';
import {Ionicons} from '@expo/vector-icons';
import Animated, {
  useSharedValue,
  useAnimatedStyle,
  withTiming,
} from 'react-native-reanimated';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useResponsive} from '@/hooks/useResponsive'; // @ai
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {SheetProps, SheetManager} from 'react-native-actions-sheet';
import ActionSheet from '@/components/sheets/AdaptiveActionSheet';
import {
  SheetFooter,
  SheetNestedScrollView, // @ai
  SheetScrollView,
} from './SheetGestures';
import {
  useMushafPlayerStore,
  AvailableReciter,
} from '@/store/mushafPlayerStore';
import {SURAHS} from '@/data/surahData';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import Color from 'color';
// @ai-start
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {
  getReciterDisplayName,
  getSurahDisplayName,
  localizeDigits,
} from '@/i18n/format';
import {flipX} from '@/utils/rtl';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useRewayahVerseUnits} from '@/hooks/useRewayahVerseUnits';
import {
  pickerDefaults,
  pickerPendingStart,
  pickerSelection,
  pickerVerseCount,
  pickerVerseLabel,
  rangePickerNumbering,
} from '@/utils/playbackRangePicker';
// @ai-end

// ---------------------------------------------------------------------------
// Constants
// ---------------------------------------------------------------------------

const SPEEDS = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];

// @ai-start
const REPEAT_VALUES = [1, 2, 3, 0];
// @ai-end

// @ai-start
function getRepeatLabel(value: number): string {
  return value === 0
    ? i18n.t('sheets:repeat.loop')
    : i18n.t('sheets:repeat.times', {count: value});
}
// @ai-end

// @ai-start
// The dimmed area that stays free on a phone between the status bar and the
// sheet. A tap there closes the sheet, so it is a full touch target (48dp).
const DIMMED_STRIP = 48;
// The parts of the sheet around its scroll view, without the bottom insets:
// - the drag handle: 2.5 high, and react-native-actions-sheet adds 5 above
//   and 5 below;
// - the paddings of `sheetContainer` and `stickyFooter`, and the Play button.
const SHEET_FRAME_HEIGHT = 12.5 + ms(8) + ms(12) + ms(42) + ms(4);
// @ai-end

type AccordionSection = 'startVerse' | 'endVerse' | null; // @ai
type VersePick = 'surahList' | 'ayahGrid';

// ---------------------------------------------------------------------------
// Verse-key helpers
// ---------------------------------------------------------------------------
// Verse keys are in the pickers' numbering (@ai): the verses of the mushaf on
// screen (utils/playbackRangePicker.ts). Labels: pickerVerseLabel.

// Negative if a < b, zero if equal, positive if a > b. Used to keep the
// range from going backwards: a new start past the current end drags end
// forward; a new end before the current start drags start back.
function compareVerseKeys(a: string, b: string): number {
  const [aSurah, aAyah] = a.split(':').map(Number);
  const [bSurah, bAyah] = b.split(':').map(Number);
  return aSurah !== bSurah ? aSurah - bSurah : aAyah - bAyah;
}

// ---------------------------------------------------------------------------
// Accordion Chevron
// ---------------------------------------------------------------------------
const AnimatedChevron: React.FC<{expanded: boolean; color: string}> = ({
  expanded,
  color,
}) => {
  const rotation = useSharedValue(0);
  useEffect(() => {
    rotation.value = withTiming(expanded ? 180 : 0, {duration: 200});
  }, [expanded, rotation]);
  const animStyle = useAnimatedStyle(() => ({
    transform: [{rotate: `${rotation.value}deg`}],
  }));
  return (
    <Animated.View style={animStyle}>
      <Ionicons name="chevron-down" size={ms(16)} color={color} />
    </Animated.View>
  );
};

// ---------------------------------------------------------------------------
// FadedScrollList — fixed-height scrollable area with bottom fade
// ---------------------------------------------------------------------------
const ACCORDION_MAX_HEIGHT = ms(240);

// A list that scrolls inside the sheet's own scroll view. Its touches never
// drag the sheet, so it scrolls in either direction.
const AccordionScrollList: React.FC<{children: React.ReactNode}> = ({
  children,
}) => (
  <SheetNestedScrollView // @ai
    style={{maxHeight: ACCORDION_MAX_HEIGHT}}
    showsVerticalScrollIndicator={false}>
    {children}
  </SheetNestedScrollView>
);

// ---------------------------------------------------------------------------
// Component
// ---------------------------------------------------------------------------

// @ai-start
export const MushafPlayerOptionsSheet = (
  props: SheetProps<'mushaf-player-options'>,
) => {
  const {theme} = useTheme();
  const styles = createStyles(theme);
  const {t} = useTranslation('sheets');
  const insets = useSafeAreaInsets();
  // @ai-start
  // react-native-actions-sheet replaces a `maxHeight` of the container with
  // the window height minus the top inset. With a range picker open, the sheet
  // then reached the status bar and left no dimmed area to tap. So the limit
  // is on the scroll view. The bottom inset counts twice: the library and the
  // footer each add it. The iPad card limits its own height.
  const {height: windowHeight, isTablet} = useResponsive();
  const scrollMaxHeight = isTablet
    ? undefined
    : windowHeight -
      insets.top -
      2 * insets.bottom -
      SHEET_FRAME_HEIGHT -
      DIMMED_STRIP;
  // @ai-end

  const currentPage = props.payload?.currentPage ?? 1;

  // Store selectors
  const storeRewayatId = useMushafPlayerStore(s => s.rewayatId);
  const storeReciterName = useMushafPlayerStore(s => s.reciterName);
  const storeRate = useMushafPlayerStore(s => s.rate);
  // @ai-start
  // The counts last chosen here, not those of the playback going on: a
  // verse's one-off Repeat used to leave "Loop" selected for every later
  // Play.
  const storeVerseRepeat = useMushafPlayerStore(s => s.savedVerseRepeatCount);
  const storeRangeRepeat = useMushafPlayerStore(s => s.savedRangeRepeatCount);
  // @ai-end
  const availableReciters = useMushafPlayerStore(s => s.availableReciters);

  // Compute defaults for this page, falling back to store range if available
  const storeRangeStart = useMushafPlayerStore(s => s.rangeStart);
  const storeRangeEnd = useMushafPlayerStore(s => s.rangeEnd);
  const pageVerseKeys = useMemo(
    () => mushafVerseMapService.getOrderedVerseKeysForPage(currentPage),
    [currentPage],
  );
  // @ai-start
  // The pickers offer the verses of the mushaf on screen, in its own
  // numbering once its verse units are ready (Hafs verses before that,
  // labelled as Hafs); a Hafs mushaf keeps its Hafs pickers.
  const mushafRewayah = useMushafSettingsStore(s => s.rewayah);
  const {units: mushafUnits} = useRewayahVerseUnits(
    mushafRewayah === 'hafs' ? null : mushafRewayah,
  );
  const numbering = useMemo(
    () => rangePickerNumbering(mushafRewayah, mushafUnits),
    [mushafRewayah, mushafUnits],
  );
  const storeRangeUnits = useMushafPlayerStore(s => s.rangeUnits);
  const {start: defaultStart, end: defaultEnd} = pickerDefaults(
    numbering,
    {
      rangeStart: storeRangeStart,
      rangeEnd: storeRangeEnd,
      rangeUnits: storeRangeUnits,
      pendingStartUnit: null,
      pendingStartVerseKey: null,
    },
    pageVerseKeys,
  );
  // @ai-end

  // Local state — applied only on "Play Audio"
  const [startVerseKey, setStartVerseKey] = useState(defaultStart);
  const [endVerseKey, setEndVerseKey] = useState(defaultEnd);
  const [selectedRewayatId, setSelectedRewayatId] = useState<string | null>(
    storeRewayatId,
  );
  const [selectedReciterName, setSelectedReciterName] = useState<string | null>(
    storeReciterName,
  );
  // Speed binds directly to the store via `storeRate` below — no local
  // mirror. The previous useState(storeRate) latched at mount, which
  // raced AsyncStorage rehydration: chip showed 1x regardless of the
  // persisted value, and Play wrote that stale 1x back to the store.
  const [verseRepeat, setVerseRepeat] = useState(storeVerseRepeat);
  const [rangeRepeat, setRangeRepeat] = useState(storeRangeRepeat);

  // Accordion
  const [expandedSection, setExpandedSection] =
    useState<AccordionSection>(null);

  // Verse picker sub-state
  const [startPickStep, setStartPickStep] = useState<VersePick>('surahList');
  const [endPickStep, setEndPickStep] = useState<VersePick>('surahList');
  const [startPickSurah, setStartPickSurah] = useState<number | null>(null);
  const [endPickSurah, setEndPickSurah] = useState<number | null>(null);

  // Pre-populate from pending start verse if set
  // @ai-start
  // The keys are in the pickers' numbering: when it changes (the mushaf's
  // verse units became ready while the sheet is open), start over from the
  // defaults in the new numbering.
  const numberingId = `${numbering.rewayah}@${numbering.units?.dataKey ?? ''}`;
  const [keysNumberingId, setKeysNumberingId] = useState(numberingId);
  useEffect(() => {
    if (numberingId !== keysNumberingId) {
      setKeysNumberingId(numberingId);
      setStartVerseKey(defaultStart);
      setEndVerseKey(defaultEnd);
    }
    const pending = pickerPendingStart(
      numbering,
      useMushafPlayerStore.getState(),
    );
    if (pending) {
      setStartVerseKey(pending);
    }
    // Only on mount and when the numbering changes.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [numberingId]);
  // @ai-end

  // Compute reciters on mount
  useEffect(() => {
    if (availableReciters.length === 0) {
      useMushafPlayerStore.getState().computeAvailableReciters();
    }
  }, [availableReciters.length]);

  // Apply rate change immediately. Reactive `storeRate` selector above
  // reflects this in the chip on the next render.
  const handleRateChange = useCallback((newRate: number) => {
    qfMushaf.mushafSpeedChanged(useMushafPlayerStore.getState().rate, newRate); // @ai
    useMushafPlayerStore.getState().setRate(newRate);
  }, []);

  const toggleSection = useCallback(
    (section: AccordionSection) => {
      setExpandedSection(prev => {
        if (prev === section) return null;
        // Pre-select the already-chosen surah so the picker opens to the ayah grid
        if (section === 'startVerse') {
          const [s] = startVerseKey.split(':').map(Number);
          if (s >= 1 && s <= 114) {
            setStartPickSurah(s);
            setStartPickStep('ayahGrid');
          } else {
            setStartPickStep('surahList');
            setStartPickSurah(null);
          }
        }
        if (section === 'endVerse') {
          const [s] = endVerseKey.split(':').map(Number);
          if (s >= 1 && s <= 114) {
            setEndPickSurah(s);
            setEndPickStep('ayahGrid');
          } else {
            setEndPickStep('surahList');
            setEndPickSurah(null);
          }
        }
        return section;
      });
    },
    [startVerseKey, endVerseKey],
  );

  // Handle surah selection in verse picker
  const handleStartSurahPick = useCallback((surahId: number) => {
    setStartPickSurah(surahId);
    setStartPickStep('ayahGrid');
  }, []);

  const handleEndSurahPick = useCallback((surahId: number) => {
    setEndPickSurah(surahId);
    setEndPickStep('ayahGrid');
  }, []);

  const handleStartAyahPick = useCallback(
    (ayah: number) => {
      if (!startPickSurah) return;
      const picked = `${startPickSurah}:${ayah}`;
      setStartVerseKey(picked);
      // Drag end forward if the new start went past it.
      if (compareVerseKeys(picked, endVerseKey) > 0) {
        setEndVerseKey(picked);
      }
      setExpandedSection(null);
    },
    [startPickSurah, endVerseKey],
  );

  const handleEndAyahPick = useCallback(
    (ayah: number) => {
      if (!endPickSurah) return;
      const picked = `${endPickSurah}:${ayah}`;
      setEndVerseKey(picked);
      // Drag start back if the new end came before it.
      if (compareVerseKeys(picked, startVerseKey) < 0) {
        setStartVerseKey(picked);
      }
      setExpandedSection(null);
    },
    [endPickSurah, startVerseKey],
  );

  // Reciter selection
  // @ai-start
  const handleOpenReciterPicker = useCallback(async () => {
    setExpandedSection(null);
    const reciter: AvailableReciter | undefined = await SheetManager.show(
      'mushaf-reciter-picker',
      {payload: {selectedRewayatId}},
    );
    if (!reciter) return;
    setSelectedRewayatId(reciter.rewayatId);
    setSelectedReciterName(reciter.reciterName);
  }, [selectedRewayatId]);

  const selectedReciter = availableReciters.find(
    r => r.rewayatId === selectedRewayatId,
  );
  const selectedReciterLabel = selectedReciter
    ? getReciterDisplayName({
        id: selectedReciter.reciterId,
        name: selectedReciter.reciterName,
      })
    : selectedReciterName;
  // @ai-end

  // Play Audio
  const canPlay = !!selectedRewayatId;

  // @ai-start
  // Closed without Play: forget the verse the sheet was opened for (Play on a
  // verse before a reciter was chosen). Left in the store, it became the
  // start of the next Play on any page. A range still set while nothing
  // plays belongs to a start that failed and is given up here too.
  const startedRef = useRef(false);
  const handleBeforeClose = useCallback(() => {
    if (startedRef.current) return;
    const store = useMushafPlayerStore.getState();
    store.setPendingStart(null);
    if (store.playbackState === 'idle') store.clearRange();
  }, []);
  // @ai-end

  const handlePlayAudio = useCallback(() => {
    if (!selectedRewayatId || !selectedReciterName) return;

    // Verse units of the mushaf's rewayah, or Hafs verses as before (@ai).
    const selection = pickerSelection(numbering, startVerseKey, endVerseKey);
    if (!selection) return;

    startedRef.current = true; // @ai
    const store = useMushafPlayerStore.getState();
    // @ai-start
    if (store.rewayatId && store.rewayatId !== selectedRewayatId)
      qfMushaf.mushafReciterSelected(selectedRewayatId);
    if (verseRepeat !== 1 || rangeRepeat !== 1)
      qfMushaf.mushafRepeatSet(
        selectedRewayatId,
        startVerseKey,
        endVerseKey,
        verseRepeat,
        rangeRepeat,
      );
    // @ai-end
    store.stop();

    // Apply settings
    store.setReciter(selectedRewayatId, selectedReciterName);

    // @ai-start
    if (selection.kind === 'units') {
      store.setUnitRange(selection.first, selection.last);
    } else {
      store.setRange(selection.start, selection.end);
    }
    // @ai-end

    // rate is bound directly to the store via the speed chips; no need to
    // commit it here (and committing a stale local copy was the bug).
    store.setVerseRepeatCount(verseRepeat);
    store.setRangeRepeatCount(rangeRepeat);
    // ...and they are what the sheet opens on next time. @ai
    store.saveRepeatCounts(verseRepeat, rangeRepeat); // @ai

    store.startPlayback(
      currentPage,
      selection.kind === 'units' ? selection.first : startVerseKey,
    ); // @ai
    SheetManager.hide('mushaf-player-options');
  }, [
    selectedRewayatId,
    selectedReciterName,
    startVerseKey,
    endVerseKey,
    verseRepeat,
    rangeRepeat,
    currentPage,
    numbering, // @ai
  ]);

  // ---------------------------------------------------------------------------
  // Render helpers
  // ---------------------------------------------------------------------------

  const renderSurahList = (onSelect: (surahId: number) => void) => (
    <View>
      {SURAHS.map(item => (
        <Pressable
          key={item.id}
          style={({pressed}) => [
            styles.pickerRow,
            pressed && styles.pickerRowPressed,
          ]}
          onPress={() => onSelect(item.id)}>
          <Text style={styles.pickerRowNumber}>{localizeDigits(item.id)}</Text>
          <Text style={styles.pickerRowText}>{getSurahDisplayName(item)}</Text>
          <Ionicons
            name="chevron-forward"
            size={ms(14)}
            color={theme.colors.textSecondary}
            style={flipX}
          />
        </Pressable>
      ))}
    </View>
  );

  const renderAyahGrid = (
    surahId: number,
    onSelect: (ayah: number) => void,
    onBack: () => void,
  ) => {
    const versesCount = pickerVerseCount(numbering, surahId); // @ai
    const ayahs = Array.from({length: versesCount}, (_, i) => i + 1);
    return (
      <View>
        <Pressable style={styles.pickerBackRow} onPress={onBack}>
          <Ionicons
            name="chevron-back"
            size={ms(16)}
            color={theme.colors.text}
            style={flipX}
          />
          <Text style={styles.pickerBackText}>
            {getSurahDisplayName(SURAHS[surahId - 1])}
          </Text>
        </Pressable>
        <View style={styles.ayahGrid}>
          {ayahs.map(a => (
            <Pressable
              key={a}
              style={({pressed}) => [
                styles.ayahChip,
                pressed && styles.ayahChipPressed,
              ]}
              onPress={() => onSelect(a)}>
              <Text style={styles.ayahChipText}>{localizeDigits(a)}</Text>
            </Pressable>
          ))}
        </View>
      </View>
    );
  };

  return (
    <ActionSheet
      id={props.sheetId}
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      // Also on while a range picker is open (@ai): the picker's list is in a
      // SheetNoDrag, so a scroll of the list does not move the sheet. On iOS,
      // a swipe down at the top of the list does, as in the other sheets.
      gestureEnabled={true}
      onBeforeClose={handleBeforeClose /* @ai */}>
      <SheetScrollView
        style={[styles.scrollView, {maxHeight: scrollMaxHeight}] /* @ai */}
        contentContainerStyle={styles.container}
        showsVerticalScrollIndicator={false}>
        {/* Title */}
        <Text style={styles.title}>{t('mushafPlayer.title')}</Text>

        {/* ============================================================== */}
        {/* Select Range                                                   */}
        {/* ============================================================== */}
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>
            {t('mushafPlayer.selectRange')}
          </Text>

          {/* Starting Verse */}
          <Pressable
            style={({pressed}) => [
              styles.dropdownRow,
              pressed && styles.dropdownRowPressed,
            ]}
            onPress={() => toggleSection('startVerse')}>
            <Text style={styles.dropdownLabel}>
              {t('mushafPlayer.startingVerse')}
            </Text>
            <Text style={styles.dropdownValue} numberOfLines={1}>
              {
                localizeDigits(
                  pickerVerseLabel(
                    numbering,
                    startVerseKey,
                    getSurahDisplayName,
                    i18n.t('content:rewayah.short.hafs'),
                  ),
                ) /* @ai */
              }
            </Text>
            <AnimatedChevron
              expanded={expandedSection === 'startVerse'}
              color={theme.colors.textSecondary}
            />
          </Pressable>
          {expandedSection === 'startVerse' && (
            <View style={styles.accordionContent}>
              <AccordionScrollList>
                {startPickStep === 'surahList'
                  ? renderSurahList(handleStartSurahPick)
                  : startPickSurah
                    ? renderAyahGrid(startPickSurah, handleStartAyahPick, () =>
                        setStartPickStep('surahList'),
                      )
                    : null}
              </AccordionScrollList>
            </View>
          )}

          {/* Ending Verse */}
          <Pressable
            style={({pressed}) => [
              styles.dropdownRow,
              pressed && styles.dropdownRowPressed,
            ]}
            onPress={() => toggleSection('endVerse')}>
            <Text style={styles.dropdownLabel}>
              {t('mushafPlayer.endingVerse')}
            </Text>
            <Text style={styles.dropdownValue} numberOfLines={1}>
              {
                localizeDigits(
                  pickerVerseLabel(
                    numbering,
                    endVerseKey,
                    getSurahDisplayName,
                    i18n.t('content:rewayah.short.hafs'),
                  ),
                ) /* @ai */
              }
            </Text>
            <AnimatedChevron
              expanded={expandedSection === 'endVerse'}
              color={theme.colors.textSecondary}
            />
          </Pressable>
          {expandedSection === 'endVerse' && (
            <View style={styles.accordionContent}>
              <AccordionScrollList>
                {endPickStep === 'surahList'
                  ? renderSurahList(handleEndSurahPick)
                  : endPickSurah
                    ? renderAyahGrid(endPickSurah, handleEndAyahPick, () =>
                        setEndPickStep('surahList'),
                      )
                    : null}
              </AccordionScrollList>
            </View>
          )}
        </View>

        {/* ============================================================== */}
        {/* Reciter                                                        */}
        {/* ============================================================== */}
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>{t('mushafPlayer.reciter')}</Text>
          <Pressable
            style={({pressed}) => [
              styles.dropdownRow,
              pressed && styles.dropdownRowPressed,
            ]}
            onPress={handleOpenReciterPicker}>
            {/* @ai-start */}
            <Text
              style={[styles.dropdownValue, {textAlign: 'left'}]}
              numberOfLines={1}>
              {selectedReciterLabel || t('selectReciter.title')}
            </Text>
            <Ionicons
              name="chevron-forward"
              size={ms(16)}
              color={theme.colors.textSecondary}
              style={flipX}
            />
            {/* @ai-end */}
          </Pressable>
        </View>

        {/* ============================================================== */}
        {/* Play speed                                                     */}
        {/* ============================================================== */}
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>{t('repeat.playSpeed')}</Text>
          <View style={styles.chipRowFlex}>
            {SPEEDS.map(speed => {
              const isActive = storeRate === speed;
              return (
                <Pressable
                  key={speed}
                  style={[styles.chipFlex, isActive && styles.chipActive]}
                  onPress={() => handleRateChange(speed)}>
                  <Text
                    style={[
                      styles.chipText,
                      isActive && styles.chipTextActive,
                    ]}>
                    {t('playbackSpeed.speed', {speed})}
                  </Text>
                </Pressable>
              );
            })}
          </View>
        </View>

        {/* ============================================================== */}
        {/* Play each verse                                                */}
        {/* ============================================================== */}
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>{t('repeat.eachVerse')}</Text>
          <View style={styles.chipRowFlex}>
            {REPEAT_VALUES.map(value => {
              const isActive = verseRepeat === value;
              return (
                <Pressable
                  key={value}
                  style={[styles.chipFlex, isActive && styles.chipActive]}
                  onPress={() => setVerseRepeat(value)}>
                  <Text
                    style={[
                      styles.chipText,
                      isActive && styles.chipTextActive,
                    ]}>
                    {getRepeatLabel(value)}
                  </Text>
                </Pressable>
              );
            })}
          </View>
        </View>

        {/* ============================================================== */}
        {/* Play the range                                                 */}
        {/* ============================================================== */}
        <View style={styles.section}>
          <Text style={styles.sectionLabel}>{t('repeat.range')}</Text>
          <View style={styles.chipRowFlex}>
            {REPEAT_VALUES.map(value => {
              const isActive = rangeRepeat === value;
              return (
                <Pressable
                  key={value}
                  style={[styles.chipFlex, isActive && styles.chipActive]}
                  onPress={() => setRangeRepeat(value)}>
                  <Text
                    style={[
                      styles.chipText,
                      isActive && styles.chipTextActive,
                    ]}>
                    {getRepeatLabel(value)}
                  </Text>
                </Pressable>
              );
            })}
          </View>
        </View>
      </SheetScrollView>

      {/* Sticky Play Audio CTA — pinned outside scroll. A tap on it never
          drags the sheet. */}
      <SheetFooter
        style={[styles.stickyFooter, {paddingBottom: insets.bottom + ms(4)}]}>
        <Pressable
          style={[styles.playButton, !canPlay && styles.playButtonDisabled]}
          onPress={handlePlayAudio}
          disabled={!canPlay}>
          <Ionicons
            name="play"
            size={ms(16)}
            color={
              canPlay
                ? theme.colors.text
                : Color(theme.colors.text).alpha(0.25).toString()
            }
          />
          <Text
            style={[
              styles.playButtonText,
              !canPlay && styles.playButtonTextDisabled,
            ]}>
            {t('mushafPlayer.play')}
          </Text>
        </Pressable>
      </SheetFooter>
    </ActionSheet>
  );
};
// @ai-end

// ---------------------------------------------------------------------------
// Styles
// ---------------------------------------------------------------------------

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    sheetContainer: {
      backgroundColor: theme.colors.background,
      borderTopLeftRadius: ms(20),
      borderTopRightRadius: ms(20),
      paddingTop: ms(8),
      borderTopWidth: StyleSheet.hairlineWidth,
      borderLeftWidth: StyleSheet.hairlineWidth,
      borderRightWidth: StyleSheet.hairlineWidth,
      borderColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    indicator: {
      backgroundColor: Color(theme.colors.text).alpha(0.3).toString(),
      width: ms(40),
      height: 2.5,
    },
    scrollView: {
      flexGrow: 0,
    },
    container: {
      paddingHorizontal: ms(20),
      paddingTop: ms(12),
    },

    // Title
    title: {
      fontSize: ms(20),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
      marginBottom: ms(20),
    },

    // Sections
    section: {
      marginBottom: ms(20),
    },
    sectionLabel: {
      fontSize: ms(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      marginBottom: ms(10),
    },

    // Dropdown rows
    dropdownRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: ms(14),
      paddingHorizontal: ms(16),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      borderRadius: ms(12),
      marginBottom: ms(8),
    },
    dropdownRowPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.1).toString(),
    },
    dropdownLabel: {
      fontSize: ms(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      marginRight: ms(8),
    },
    dropdownValue: {
      flex: 1,
      fontSize: ms(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'right',
      marginRight: ms(8),
    },

    // Accordion content
    accordionContent: {
      backgroundColor: Color(theme.colors.text).alpha(0.03).toString(),
      borderRadius: ms(12),
      marginBottom: ms(8),
      overflow: 'hidden',
    },

    // Verse picker rows
    pickerRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: ms(12),
      paddingHorizontal: ms(16),
    },
    pickerRowPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    pickerRowNumber: {
      width: ms(32),
      fontSize: ms(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    pickerRowText: {
      flex: 1,
      fontSize: ms(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },

    // Verse picker back button + ayah grid
    pickerBackRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: ms(10),
      paddingHorizontal: ms(12),
      gap: ms(4),
    },
    pickerBackText: {
      fontSize: ms(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    ayahGrid: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      paddingHorizontal: ms(12),
      paddingBottom: ms(12),
      gap: ms(8),
    },
    ayahChip: {
      width: ms(36),
      height: ms(36),
      borderRadius: ms(8),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      justifyContent: 'center',
      alignItems: 'center',
    },
    ayahChipPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.12).toString(),
    },
    ayahChipText: {
      fontSize: ms(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },

    // Chips (wrap)
    chipRow: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      gap: ms(8),
    },
    chip: {
      paddingVertical: ms(8),
      paddingHorizontal: ms(16),
      borderRadius: ms(20),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    chipActive: {
      backgroundColor: Color(theme.colors.text).alpha(0.15).toString(),
    },
    chipText: {
      fontSize: ms(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
    },
    chipTextActive: {
      color: theme.colors.text,
    },

    // Chips (flex: 1 row)
    chipRowFlex: {
      flexDirection: 'row',
      gap: ms(8),
    },
    chipFlex: {
      flex: 1,
      paddingVertical: ms(8),
      borderRadius: ms(20),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      alignItems: 'center',
    },

    // Sticky footer
    stickyFooter: {
      paddingHorizontal: ms(20),
      paddingTop: ms(12),
      borderTopWidth: StyleSheet.hairlineWidth,
      borderTopColor: Color(theme.colors.text).alpha(0.1).toString(),
    },

    // Play Audio button
    playButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      alignSelf: 'center',
      height: ms(42),
      paddingHorizontal: ms(40),
      borderRadius: ms(14),
      backgroundColor: Color(theme.colors.text).alpha(0.1).toString(),
      gap: ms(8),
    },
    playButtonDisabled: {
      backgroundColor: Color(theme.colors.text).alpha(0.05).toString(),
    },
    playButtonText: {
      fontSize: ms(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    playButtonTextDisabled: {
      color: Color(theme.colors.text).alpha(0.25).toString(),
    },
  });
