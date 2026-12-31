/**
 * MushafPlayerOptionsSheet - the Mushaf "Listen" sheet
 *
 * Reciter (hero), what to play (Page / Surah / Juz / Custom presets and the
 * range), repeat counters, speed and a floating Play button. "Custom" and
 * the range card open the verses page (mushaf-player/VersePicker).
 */

// @ai-start
import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react'; // @ai
import {View, StyleSheet, useWindowDimensions} from 'react-native';
import * as qfMushaf from '@/services/analytics/mushafActions'; // @ai
import {moderateScale as ms} from '@/utils/scale';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useResponsive} from '@/hooks/useResponsive'; // @ai
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {SheetProps} from 'react-native-actions-sheet';
import {SheetScrollView} from './SheetGestures'; // @ai
import {useReciterStore} from '@/store/reciterStore';
import ActionSheet from '@/components/sheets/AdaptiveActionSheet';
import {
  useMushafPlayerStore,
  AvailableReciter,
} from '@/store/mushafPlayerStore';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {getReciterDisplayName, localizeDigits} from '@/i18n/format';
import {getDisplayLabelFromName} from '@/services/rewayah/RewayahIdentity';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useRewayahVerseUnits} from '@/hooks/useRewayahVerseUnits';
import {
  pickerDefaults,
  pickerPendingStart,
  pickerSelection,
  rangePickerNumbering,
} from '@/utils/playbackRangePicker';
import {
  countVerses,
  detectPreset,
  isKeyInRange,
  orderedRange,
  pageOfKey,
  presetRange,
  surahIdOfKey,
  type RangeEnv,
  type RangePreset,
  type VerseRange,
} from '@/utils/playbackRangeSelection';
import {useMushafRangePickStore} from '@/store/mushafRangePickStore';
import {useServedPageEdition} from '@/hooks/useServedPageEdition';
import {juzOfPage} from '@/services/mushaf/pageEditions';
import {showSheet, hideSheet} from '@/components/sheets/sheetControl';
import {useNativeSheetId} from '@/components/native/nativeSheetContext';
import {getStyleLabel} from './sheetLabels';
import {useSheetBottomPadding} from './useSheetBottomPadding';
import {
  FloatingAction,
  FOOTER_SPACE,
  PresetTiles,
  RangeCard,
  ReciterHero,
  RepeatCounter,
  SectionTitle,
  SheetHeader,
  SpeedControl,
} from './mushaf-player/ListenParts';
import {VersePicker, type RangeTarget} from './mushaf-player/VersePicker';
import {
  endpointFigure,
  rangeLabel,
  surahNameOf,
} from './mushaf-player/rangeLabels';

const TABLET_MIN_WIDTH = 600;

/**
 * The reciter the sheet opens on when none was picked before: the app's
 * default reciter, in its first recitation the mushaf can follow.
 */
function defaultListenReciter(
  available: AvailableReciter[],
): AvailableReciter | null {
  const reciter = useReciterStore.getState().defaultReciter;
  for (const rewayat of reciter.rewayat ?? []) {
    const match = available.find(r => r.rewayatId === rewayat.id);
    if (match) return match;
  }
  return null;
}

function useRangeEnv(
  numbering: ReturnType<typeof rangePickerNumbering>,
): RangeEnv {
  const edition = useServedPageEdition();
  return useMemo(
    () => ({
      numbering,
      edition,
      hafsKeysOfPage: page =>
        mushafVerseMapService.getOrderedVerseKeysForPage(page),
      pageOfHafsKey: key => digitalKhattDataService.getPageForVerse(key),
    }),
    [numbering, edition],
  );
}

export const MushafPlayerOptionsSheet = (
  props: SheetProps<'mushaf-player-options'>,
) => {
  const {theme} = useTheme();
  const styles = createStyles(theme);
  const {t} = useTranslation('sheets');
  const insets = useSafeAreaInsets();
  const inNativeSheet = useNativeSheetId() !== null;
  const {width: windowWidth, height: windowHeight} = useWindowDimensions();
  const isWide = windowWidth >= TABLET_MIN_WIDTH;

  const currentPage = props.payload?.currentPage ?? 1;
  // Store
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
  const playbackState = useMushafPlayerStore(s => s.playbackState);
  const currentUnitKeys = useMushafPlayerStore(s => s.currentUnitKeys);
  const currentVerseLabel = useMushafPlayerStore(s => s.currentVerseLabel);
  const storeRangeStart = useMushafPlayerStore(s => s.rangeStart);
  const storeRangeEnd = useMushafPlayerStore(s => s.rangeEnd);
  const storeRangeUnits = useMushafPlayerStore(s => s.rangeUnits);

  // The pickers offer the verses of the mushaf on screen, in its own
  // numbering once its verse units are ready (Hafs verses before that,
  // labelled as Hafs); a Hafs mushaf keeps Hafs keys.
  const mushafRewayah = useMushafSettingsStore(s => s.rewayah);
  const {units: mushafUnits} = useRewayahVerseUnits(
    mushafRewayah === 'hafs' ? null : mushafRewayah,
  );
  const numbering = useMemo(
    () => rangePickerNumbering(mushafRewayah, mushafUnits),
    [mushafRewayah, mushafUnits],
  );
  const env = useRangeEnv(numbering);

  const pageVerseKeys = useMemo(
    () => mushafVerseMapService.getOrderedVerseKeysForPage(currentPage),
    [currentPage],
  );
  const defaults = pickerDefaults(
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

  const initialRange = (): VerseRange => {
    const pending = pickerPendingStart(
      numbering,
      useMushafPlayerStore.getState(),
    );
    if (pending) {
      return orderedRange(
        pending,
        isKeyInRange(pending, defaults) ? defaults.end : pending,
      );
    }
    return {start: defaults.start, end: defaults.end};
  };

  // Local state, applied on Play (speed applies right away).
  const [range, setRange] = useState<VerseRange>(initialRange);
  const [preset, setPreset] = useState<RangePreset>(() =>
    detectPreset(env, range, currentPage),
  );
  const [selectedRewayatId, setSelectedRewayatId] = useState<string | null>(
    storeRewayatId,
  );
  const [selectedReciterName, setSelectedReciterName] = useState<string | null>(
    storeReciterName,
  );
  const [verseRepeat, setVerseRepeat] = useState(storeVerseRepeat);
  const [rangeRepeat, setRangeRepeat] = useState(storeRangeRepeat);
  const [view, setView] = useState<'main' | 'verses'>('main');
  const [target, setTarget] = useState<RangeTarget>('end');

  // The keys are in the pickers' numbering: when it changes (the mushaf's
  // verse units became ready while the sheet is open), start over from the
  // defaults in the new numbering.
  const numberingId = `${numbering.rewayah}@${numbering.units?.dataKey ?? ''}`;
  const [keysNumberingId, setKeysNumberingId] = useState(numberingId);
  useEffect(() => {
    if (numberingId === keysNumberingId) return;
    setKeysNumberingId(numberingId);
    const next = initialRange();
    setRange(next);
    setPreset(detectPreset(env, next, currentPage));
    // Only when the numbering changes.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [numberingId]);

  useEffect(() => {
    if (availableReciters.length === 0) {
      useMushafPlayerStore.getState().computeAvailableReciters();
    }
  }, [availableReciters.length]);

  // Nothing picked before: start on the default reciter.
  useEffect(() => {
    if (selectedRewayatId) return;
    const fallback = defaultListenReciter(availableReciters);
    if (!fallback) return;
    setSelectedRewayatId(fallback.rewayatId);
    setSelectedReciterName(fallback.reciterName);
  }, [availableReciters, selectedRewayatId]);

  const handleRateChange = useCallback((rate: number) => {
    qfMushaf.mushafSpeedChanged(useMushafPlayerStore.getState().rate, rate); // @ai
    useMushafPlayerStore.getState().setRate(rate);
  }, []);

  // Surah and juz presets follow the first verse of the range when it was
  // asked for (a verse's Play), else the page on screen.
  const anchorKey = useMemo(
    () =>
      pickerPendingStart(numbering, useMushafPlayerStore.getState()) ??
      (presetRange(env, 'page', currentPage, defaults.start)?.start ||
        defaults.start),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [numbering, env, currentPage],
  );

  const handlePreset = useCallback(
    (next: RangePreset) => {
      if (next === 'custom') {
        // Custom comes back to the last custom range played, not the page.
        const last = useMushafRangePickStore.getState().lastCustom;
        if (preset !== 'custom' && last && last.numbering === numberingId) {
          setRange(last.range);
        }
        setPreset('custom');
        setTarget('end');
        setView('verses');
        return;
      }
      const r = presetRange(env, next, currentPage, anchorKey);
      if (!r) return;
      setRange(r);
      setPreset(next);
    },
    [env, currentPage, anchorKey, preset, numberingId],
  );

  const handleRangeChange = useCallback(
    (next: VerseRange) => {
      setRange(next);
      setPreset(detectPreset(env, next, currentPage));
    },
    [env, currentPage],
  );

  // Reciter
  const handleOpenReciterPicker = useCallback(async () => {
    const reciter: AvailableReciter | undefined = await showSheet(
      'mushaf-reciter-picker',
      {payload: {selectedRewayatId}},
    );
    if (!reciter) return;
    setSelectedRewayatId(reciter.rewayatId);
    setSelectedReciterName(reciter.reciterName);
    // Keep the choice (across restarts too) unless audio is playing, where
    // it applies with "Restart with changes".
    const player = useMushafPlayerStore.getState();
    if (player.playbackState === 'idle') {
      player.setReciter(reciter.rewayatId, reciter.reciterName);
    }
  }, [selectedRewayatId]);

  const selectedReciter = availableReciters.find(
    r => r.rewayatId === selectedRewayatId,
  );
  const reciterLabel = selectedReciter
    ? getReciterDisplayName({
        id: selectedReciter.reciterId,
        name: selectedReciter.reciterName,
      })
    : selectedReciterName;
  const reciterDetail = selectedReciter
    ? [
        getDisplayLabelFromName(selectedReciter.rewayahName),
        getStyleLabel(selectedReciter.style),
      ]
        .filter(Boolean)
        .join(' · ')
    : '';

  // Playing
  const isActive = playbackState !== 'idle';
  const playingKey = currentUnitKeys[0] ?? null;
  const appliedRange = useMemo(
    () => ({start: defaults.start, end: defaults.end}),
    // The range Play applied last; it changes only with the store's range.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [storeRangeStart, storeRangeEnd, storeRangeUnits, numberingId],
  );
  const progress =
    isActive && playingKey && isKeyInRange(playingKey, appliedRange)
      ? countVerses(numbering, {start: appliedRange.start, end: playingKey}) /
        Math.max(1, countVerses(numbering, appliedRange))
      : null;

  // Labels
  const count = countVerses(numbering, range);
  const crosses = surahIdOfKey(range.start) !== surahIdOfKey(range.end);
  const startSurah = surahNameOf(surahIdOfKey(range.start));
  const startPage = pageOfKey(env, range.start) ?? currentPage;
  const subtitle = (() => {
    switch (preset) {
      case 'page':
        return t('mushafPlayer.rangeSubtitlePage', {
          surah: startSurah,
          page: localizeDigits(currentPage),
        });
      case 'surah':
        return t('mushafPlayer.rangeSubtitleSurah', {surah: startSurah});
      case 'juz':
        return t('mushafPlayer.rangeSubtitleJuz', {
          juz: localizeDigits(juzOfPage(startPage, env.edition)),
        });
      default:
        return crosses
          ? t('mushafPlayer.rangeSubtitleAcross', {
              from: startSurah,
              to: surahNameOf(surahIdOfKey(range.end)),
            })
          : t('mushafPlayer.rangeSubtitleCustom', {surah: startSurah});
    }
  })();
  const playTarget =
    preset === 'surah'
      ? startSurah
      : preset === 'juz'
        ? t('mushafPlayer.rangeSubtitleJuz', {
            juz: localizeDigits(juzOfPage(startPage, env.edition)),
          })
        : rangeLabel(range);

  const word = (n: number) =>
    n === 0
      ? t('mushafPlayer.timesLoop')
      : n === 1
        ? t('mushafPlayer.timesOnce')
        : n === 2
          ? t('mushafPlayer.timesTwice')
          : t('mushafPlayer.timesMany', {times: localizeDigits(n)});
  const repeatText =
    verseRepeat === 1 && rangeRepeat === 1
      ? t('mushafPlayer.repeatStraight')
      : verseRepeat === 0
        ? t('mushafPlayer.repeatEachLoop')
        : t('mushafPlayer.repeatSentence', {
            verse: word(verseRepeat),
            range: word(rangeRepeat),
          });

  // Play
  const canPlay = !!selectedRewayatId && !!selectedReciterName;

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

  const handlePlay = useCallback(() => {
    if (!selectedRewayatId || !selectedReciterName) return;
    // Verse units of the mushaf's rewayah, or Hafs verses as before.
    const selection = pickerSelection(numbering, range.start, range.end);
    if (!selection) return;
    if (preset === 'custom') {
      useMushafRangePickStore.getState().setLastCustom(range, numberingId);
    }

    startedRef.current = true; // @ai
    const store = useMushafPlayerStore.getState();
    // @ai-start
    if (store.rewayatId && store.rewayatId !== selectedRewayatId)
      qfMushaf.mushafReciterSelected(selectedRewayatId);
    if (verseRepeat !== 1 || rangeRepeat !== 1)
      qfMushaf.mushafRepeatSet(
        selectedRewayatId,
        range.start,
        range.end,
        verseRepeat,
        rangeRepeat,
      );
    // @ai-end
    store.stop();
    store.setReciter(selectedRewayatId, selectedReciterName);
    if (selection.kind === 'units') {
      store.setUnitRange(selection.first, selection.last);
    } else {
      store.setRange(selection.start, selection.end);
    }
    // Rate is bound to the store by the speed control.
    store.setVerseRepeatCount(verseRepeat);
    store.setRangeRepeatCount(rangeRepeat);
    // ...and they are what the sheet opens on next time. @ai
    store.saveRepeatCounts(verseRepeat, rangeRepeat);
    store.startPlayback(
      currentPage,
      selection.kind === 'units' ? selection.first : range.start,
    );
    hideSheet('mushaf-player-options');
  }, [
    selectedRewayatId,
    selectedReciterName,
    range,
    verseRepeat,
    rangeRepeat,
    currentPage,
    numbering,
    preset,
    numberingId,
  ]);

  // Native sheet: end the Play capsule where every sheet ends, at the home
  // indicator's inset and no further.
  const bottomInset = useSheetBottomPadding(insets.bottom + ms(12));
  const close = () => hideSheet('mushaf-player-options');

  const mainView = (
    // Off iPhone the sheet or card has a height limit: shrink inside it, so
    // the settings scroll and Play stays on screen.
    <View style={inNativeSheet ? styles.fill : styles.shrink}>
      {/* Pinned: the title and close stay put while the settings scroll. */}
      <SheetHeader title={t('mushafPlayer.listenTitle')} onClose={close} />
      <SheetScrollView
        style={[styles.scrollView, inNativeSheet && styles.scrollViewFill]}
        contentContainerStyle={[
          styles.container,
          {paddingBottom: FOOTER_SPACE + bottomInset},
        ]}
        showsVerticalScrollIndicator={false}>
        <View style={styles.sections}>
          <ReciterHero
            name={reciterLabel}
            detail={reciterDetail}
            imageUrl={selectedReciter?.imageUrl ?? null}
            nowPlaying={
              isActive && currentVerseLabel
                ? t('mushafPlayer.nowPlayingVerse', {
                    verse: localizeDigits(currentVerseLabel),
                  })
                : null
            }
            progress={progress}
            compact={isWide}
            onChange={handleOpenReciterPicker}
          />
          <View>
            <SectionTitle>{t('mushafPlayer.whatToPlay')}</SectionTitle>
            <PresetTiles
              value={preset}
              onChange={handlePreset}
              compact={isWide}
            />
            <RangeCard
              subtitle={subtitle}
              from={endpointFigure(range.start, crosses)}
              to={endpointFigure(range.end, crosses)}
              count={count}
              onPress={() => {
                setTarget('end');
                setView('verses');
              }}
            />
          </View>
          <View>
            <SectionTitle>{t('mushafPlayer.repeatTitle')}</SectionTitle>
            <View style={styles.counters}>
              <RepeatCounter
                label={t('mushafPlayer.eachVerse')}
                value={verseRepeat}
                onChange={setVerseRepeat}
              />
              <RepeatCounter
                label={t('mushafPlayer.wholeRange')}
                value={rangeRepeat}
                onChange={setRangeRepeat}
              />
            </View>
            <View style={styles.repeatText}>
              <SectionTitle>{repeatText}</SectionTitle>
            </View>
          </View>
          <SpeedControl rate={storeRate} onChange={handleRateChange} />
        </View>
      </SheetScrollView>
      <FloatingAction
        label={
          isActive
            ? t('mushafPlayer.restartWithChanges')
            : t('mushafPlayer.playRange', {label: playTarget})
        }
        icon={isActive ? 'refresh' : 'play'}
        note={isActive ? t('mushafPlayer.speedLive') : null}
        disabled={!canPlay}
        bottomInset={bottomInset}
        onPress={handlePlay}
      />
    </View>
  );

  // As tall as that, or as the iPad card and a phone's keyboard leave.
  const versesView = (
    <View
      style={
        inNativeSheet
          ? styles.fill
          : [styles.shrink, {height: Math.min(windowHeight * 0.85, ms(760))}]
      }>
      <VersePicker
        env={env}
        range={range}
        onChange={handleRangeChange}
        target={target}
        onTargetChange={setTarget}
        onBack={() => setView('main')}
        onDone={() => setView('main')}
        bottomInset={bottomInset}
      />
    </View>
  );

  return (
    <ActionSheet
      id={props.sheetId}
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      // The verse grid scrolls: no drag-to-dismiss while it is open.
      gestureEnabled={view === 'main'}
      onBeforeClose={handleBeforeClose /* @ai */}>
      {view === 'main' ? mainView : versesView}
    </ActionSheet>
  );
};

// @ai-end

const createStyles = (theme: Theme) =>
  StyleSheet.create({
    sheetContainer: {
      backgroundColor: theme.colors.background,
      borderTopLeftRadius: ms(28),
      borderTopRightRadius: ms(28),
      paddingTop: ms(4),
      maxHeight: '85%',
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
    fill: {flex: 1},
    shrink: {flexShrink: 1}, // @ai
    scrollView: {flexGrow: 0},
    scrollViewFill: {flexGrow: 1, flexShrink: 1},
    container: {},
    sections: {paddingHorizontal: ms(16), gap: ms(24), paddingTop: ms(4)},
    counters: {flexDirection: 'row', gap: ms(8)},
    repeatText: {marginTop: ms(10)},
  });
