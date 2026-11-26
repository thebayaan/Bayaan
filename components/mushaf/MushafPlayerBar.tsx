/**
 * MushafPlayerBar - Dual-mode bottom bar for mushaf audio playback
 *
 * Idle state:   [Search] ---- [Play] ---- [...]
 * Active state: [Stop]  ---- [Prev] [Play/Pause] [Next] ---- [...]
 *                           Surah Name S:A (centered below)
 *
 * The verse reference comes from the store's currentVerseLabel, which is in
 * the numbering of the mushaf on screen (a Warsh reciter in a Warsh mushaf
 * shows Warsh numbers). Surahs whose timing numbering is unknown show no
 * verse and disable previous / next ayah; when such a surah was asked to
 * start at a later verse, a notice says it plays from the beginning. @ai
 */

import React, {useCallback, useEffect} from 'react'; // @ai
import {
  View,
  Text,
  Pressable,
  StyleSheet,
  ActivityIndicator,
} from 'react-native';
import {Feather, Ionicons} from '@expo/vector-icons';
import {moderateScale} from '@/utils/scale';
import {SheetManager} from 'react-native-actions-sheet';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {
  formatPlaybackInfo, // @ai
  getPlayerBarNotice, // @ai
  useMushafPlayerStore,
} from '@/store/mushafPlayerStore';
import {mushafAudioService} from '@/services/audio/MushafAudioService';
import {SURAHS} from '@/data/surahData';
import {PlayIcon, PauseIcon} from '@/components/Icons';
// @ai-start
import {playbackNoticeText, playbackErrorText} from '@/i18n/playback';
import {useTranslation} from 'react-i18next';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {forceLTR} from '@/utils/rtl';
import {showToast} from '@/utils/toastUtils'; // @ai
import {
  peekOnPage,
  RecitationMicButton,
  useRecitationStatusText,
} from './RecitationMicButton';
import {stopRecitationTracking} from '@/services/recitation/RecitationTrackingService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';

// @ai-start
// Qariah (UX critique 2026-11-11): 44 pt hit areas, with no visible change.
// mushafHitSlop.ts says how each one grows and why no two overlap.
import {playerBarHitSlops} from './mushafHitSlop';
import {askedSurahStartFor} from '@/utils/mushafSurahStart'; // @ai
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService'; // @ai
import {timestampFetchService} from '@/services/timestamps/TimestampFetchService'; // @ai
const HIT_SLOP = playerBarHitSlops(moderateScale);
// @ai-end

// @ai-start
const surahNameOf = (surah: number): string =>
  surah >= 1 && surah <= 114 ? getSurahDisplayName(SURAHS[surah - 1]) : '';
// @ai-end

interface MushafPlayerBarProps {
  currentPage: number;
  onSearch?: () => void;
}

// @ai-start
export const MushafPlayerBar: React.FC<MushafPlayerBarProps> = ({
  currentPage,
  onSearch,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['reader', 'common']);

  const playbackState = useMushafPlayerStore(s => s.playbackState);
  const currentSurah = useMushafPlayerStore(s => s.currentSurah);
  const currentVerseLabel = useMushafPlayerStore(s => s.currentVerseLabel);
  const numberingMode = useMushafPlayerStore(s => s.numberingMode); // @ai
  const verseTrackingUnavailable = numberingMode === 'disabled'; // @ai
  const timestampError = useMushafPlayerStore(s => s.timestampError);
  const recitationText = useRecitationStatusText();
  const hideText = useMushafSettingsStore(s => s.recitationHideText);
  const toggleHideText = useMushafSettingsStore(
    s => s.toggleRecitationHideText,
  );
  const isIdle = playbackState === 'idle';
  const isLoading = playbackState === 'loading';
  const isPlaying = playbackState === 'playing';

  const surahName =
    currentSurah >= 1 && currentSurah <= 114
      ? getSurahDisplayName(SURAHS[currentSurah - 1])
      : '';

  // @ai-start
  // Refusals and "Verse tracking unavailable" are shown inline below; a
  // requested start verse that was skipped (the surah plays from its
  // beginning without verse tracking) needs a notice.
  useEffect(
    () =>
      useMushafPlayerStore.subscribe((state, prev) => {
        const notice = getPlayerBarNotice(
          prev,
          state,
          surahNameOf,
          playbackNoticeText(),
        );
        if (notice) showToast(notice.title, notice.message, notice.preset);
      }),
    [],
  );
  // @ai-end

  const handlePlayPress = useCallback(() => {
    const store = useMushafPlayerStore.getState();
    // @ai-start
    // Qariah: a surah asked for mid-page starts at its first verse. A reciter
    // with no timings for the surah that Play starts in cannot play it, so
    // the options open instead (they say why) of a "Timestamps unavailable"
    // error after the press.
    const askedStart = askedSurahStartFor(currentPage);
    const startKey =
      askedStart ??
      mushafVerseMapService.getOrderedVerseKeysForPage(currentPage)[0];
    const startSurah = startKey ? Number(startKey.split(':')[0]) : 0;
    const chosenRange =
      store.rangeStart || store.rangeUnits || store.pendingStartVerseKey;
    const covered =
      !store.rewayatId ||
      !startSurah ||
      chosenRange ||
      timestampFetchService.hasSurah(store.rewayatId, startSurah);
    // @ai-end
    if (store.rewayatId && covered) {
      // Reset repeat settings so previous loop mode doesn't carry over
      store.setVerseRepeatCount(1);
      store.setRangeRepeatCount(1);
      useMushafPlayerStore.setState({currentPage});
      // A range or a pending start the reader chose still wins. @ai
      store.startPlayback(currentPage, chosenRange ? undefined : askedStart);
    } else {
      useMushafPlayerStore.setState({currentPage});
      SheetManager.show('mushaf-player-options', {
        payload: {currentPage, startVerseKey: askedStart}, // @ai
      });
    }
  }, [currentPage]);

  const handlePlayPause = useCallback(() => {
    if (isPlaying) {
      mushafAudioService.pause();
      useMushafPlayerStore.getState().setPlaybackState('paused');
    } else {
      mushafAudioService.play();
      useMushafPlayerStore.getState().setPlaybackState('playing');
    }
  }, [isPlaying]);

  const handleStop = useCallback(() => {
    useMushafPlayerStore.getState().stop();
  }, []);

  const handlePrevAyah = useCallback(() => {
    mushafAudioService.seekToPreviousAyah();
  }, []);

  const handleNextAyah = useCallback(() => {
    mushafAudioService.seekToNextAyah();
  }, []);

  const handleOptions = useCallback(() => {
    useMushafPlayerStore.setState({currentPage});
    SheetManager.show('mushaf-player-options', {
      // @ai Qariah: a surah asked for mid-page starts at its first verse.
      payload: {currentPage, startVerseKey: askedSurahStartFor(currentPage)},
    });
  }, [currentPage]);

  const handleChangeReciter = useCallback(() => {
    useMushafPlayerStore.setState({timestampError: null, currentPage});
    SheetManager.show('mushaf-player-options', {
      // @ai Qariah: a surah asked for mid-page starts at its first verse.
      payload: {currentPage, startVerseKey: askedSurahStartFor(currentPage)},
    });
  }, [currentPage]);

  // Hide and reveal: show the next hidden word or ayah.
  // Icons point left: the next word or ayah in Arabic is to the left.
  function renderPeekButton(
    label: string,
    kind: 'word' | 'ayah',
  ): React.JSX.Element {
    return (
      <Pressable
        style={[
          styles.micButtonRect,
          {backgroundColor: Color(theme.colors.text).alpha(0.1).toString()},
        ]}
        onPress={() => peekOnPage(kind, currentPage)}
        accessibilityRole="button"
        accessibilityLabel={label}>
        <Feather
          name={kind === 'word' ? 'chevron-left' : 'chevrons-left'}
          size={moderateScale(20)}
          color={theme.colors.text}
        />
      </Pressable>
    );
  }

  // ── Reciting: [Stop], peek icons when hiding, live mic, [eye] ──
  if (recitationText !== null) {
    return (
      <View style={styles.activeContainer}>
        <View style={styles.activeRow}>
          <Pressable
            style={styles.edgeButton}
            onPress={() => void stopRecitationTracking()}
            accessibilityRole="button"
            accessibilityLabel={t('recitation.stopFollowing')}>
            <Ionicons
              name="stop"
              size={moderateScale(20)}
              color={theme.colors.text}
            />
          </Pressable>
          <View style={styles.controlsCenter}>
            {hideText && renderPeekButton(t('recitation.nextAyah'), 'ayah')}
            {hideText && renderPeekButton(t('recitation.nextWord'), 'word')}
            <RecitationMicButton
              currentPage={currentPage}
              style={[
                styles.micButtonRect,
                {
                  backgroundColor: Color(theme.colors.text)
                    .alpha(0.1)
                    .toString(),
                },
              ]}
            />
          </View>
          <Pressable
            style={styles.edgeButton}
            onPress={toggleHideText}
            accessibilityRole="button"
            accessibilityLabel={
              hideText
                ? t('recitation.showTheText')
                : t('recitation.hideTheText')
            }
            accessibilityState={{selected: hideText}}>
            <Feather
              name={hideText ? 'eye-off' : 'eye'}
              size={moderateScale(20)}
              color={theme.colors.text}
            />
          </Pressable>
        </View>
        <Text
          style={[styles.verseInfo, {color: theme.colors.textSecondary}]}
          numberOfLines={1}>
          {recitationText}
        </Text>
      </View>
    );
  }

  // ── Error state: show message + change reciter button ────
  if (isIdle && timestampError) {
    return (
      <View style={styles.errorContainer}>
        <Text
          style={[
            styles.errorText,
            {color: Color(theme.colors.text).alpha(0.7).toString()},
          ]}
          numberOfLines={1}>
          {playbackErrorText(timestampError)}
        </Text>
        <Pressable
          style={[
            styles.changeReciterButton,
            {backgroundColor: Color(theme.colors.text).alpha(0.08).toString()},
          ]}
          onPress={handleChangeReciter}
          // @ai: the button is about 33 pt tall (12 pt text, 8 pt padding);
          // 6 pt above and below give a 44 pt hit area with no visible change
          // (UX critique 2026-11-11, rule T1). Nothing else in the error row
          // takes a tap, so the slop overlaps no other control.
          hitSlop={{top: moderateScale(6), bottom: moderateScale(6)}}
          accessibilityRole="button"
          accessibilityLabel={t('playerBar.changeReciter')}>
          <Text style={[styles.changeReciterText, {color: theme.colors.text}]}>
            {t('playerBar.changeReciterButton')}
          </Text>
        </Pressable>
      </View>
    );
  }

  // ── Idle state: [Search] — spacer — [Play] — spacer — [Options] ────
  if (isIdle) {
    return (
      <View style={styles.idleRow}>
        <Pressable
          style={styles.edgeButton}
          onPress={onSearch}
          hitSlop={HIT_SLOP.idleEdge} // @ai Qariah
          accessibilityRole="button"
          accessibilityLabel={t('common:actions.search')}>
          <Feather
            name="search"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
        </Pressable>

        <View style={styles.controlsCenter}>
          <Pressable
            style={[
              styles.playButtonRect,
              {backgroundColor: Color(theme.colors.text).alpha(0.1).toString()},
            ]}
            onPress={handlePlayPress}
            hitSlop={HIT_SLOP.idlePlay} // @ai Qariah
            accessibilityRole="button"
            accessibilityLabel={t('common:actions.play')}>
            <PlayIcon color={theme.colors.text} size={moderateScale(16)} />
          </Pressable>
          <RecitationMicButton
            currentPage={currentPage}
            style={[
              styles.micButtonRect,
              {backgroundColor: Color(theme.colors.text).alpha(0.1).toString()},
            ]}
          />
        </View>

        <Pressable
          style={styles.edgeButton}
          onPress={handleOptions}
          hitSlop={HIT_SLOP.idleEdge} // @ai Qariah
          accessibilityRole="button"
          accessibilityLabel={t('playerBar.playbackOptions')}>
          <Ionicons
            name="ellipsis-horizontal"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
        </Pressable>
      </View>
    );
  }

  // ── Active state (playing / paused / loading) ───────────────────────
  // Same text as the iOS 26 toolbar (formatPlaybackInfo).
  const infoText = localizeDigits(
    formatPlaybackInfo(
      surahName,
      {
        currentVerseLabel,
        numberingMode,
      },
      t('playback.trackingUnavailable'),
    ),
  ); // @ai
  const verseNavDisabled = verseTrackingUnavailable;
  const chevronColor = verseNavDisabled
    ? Color(theme.colors.text).alpha(0.3).toString()
    : theme.colors.text;

  return (
    <View style={styles.activeContainer}>
      {/* Row 1: [Stop] ---- [Prev] [Play/Pause] [Next] ---- [Options] */}
      <View style={styles.activeRow}>
        <Pressable
          style={styles.edgeButton}
          onPress={handleStop}
          hitSlop={HIT_SLOP.activeEdge} // @ai Qariah
          accessibilityRole="button"
          accessibilityLabel={t('toolbar.stop')}>
          <Ionicons
            name="stop"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
        </Pressable>

        <View style={[styles.controlsCenter, forceLTR]}>
          <Pressable
            style={styles.chevronButton}
            onPress={handlePrevAyah}
            hitSlop={HIT_SLOP.chevron} // @ai Qariah
            disabled={verseNavDisabled}
            accessibilityRole="button"
            accessibilityLabel={t('playerBar.previousAyah')}
            accessibilityState={{disabled: verseNavDisabled}}>
            <Feather
              name="chevrons-left"
              size={moderateScale(22)}
              color={chevronColor}
            />
          </Pressable>

          <Pressable
            style={styles.playPauseButton}
            onPress={handlePlayPause}
            hitSlop={HIT_SLOP.playPause} // @ai Qariah
            disabled={isLoading}
            accessibilityRole="button"
            accessibilityLabel={
              isPlaying ? t('common:actions.pause') : t('common:actions.play')
            }>
            {isLoading ? (
              <ActivityIndicator size="small" color={theme.colors.text} />
            ) : isPlaying ? (
              <PauseIcon color={theme.colors.text} size={moderateScale(22)} />
            ) : (
              <View style={styles.playIconOffset}>
                <PlayIcon color={theme.colors.text} size={moderateScale(22)} />
              </View>
            )}
          </Pressable>

          <Pressable
            style={styles.chevronButton}
            onPress={handleNextAyah}
            hitSlop={HIT_SLOP.chevron} // @ai Qariah
            disabled={verseNavDisabled}
            accessibilityRole="button"
            accessibilityLabel={t('playerBar.nextAyah')}
            accessibilityState={{disabled: verseNavDisabled}}>
            <Feather
              name="chevrons-right"
              size={moderateScale(22)}
              color={chevronColor}
            />
          </Pressable>
        </View>

        <Pressable
          style={styles.edgeButton}
          onPress={handleOptions}
          hitSlop={HIT_SLOP.activeEdge} // @ai Qariah
          accessibilityRole="button"
          accessibilityLabel={t('playerBar.playbackOptions')}>
          <Ionicons
            name="ellipsis-horizontal"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
        </Pressable>
      </View>

      {/* Row 2: verse info */}
      {/* @ai Qariah: the verse line takes no touch, so the hit areas of the
       * buttons above it can grow over it (mushafHitSlop.ts). */}
      <View pointerEvents="none" testID="mushaf-bar-verse-line">
        <Text
          style={[styles.verseInfo, {color: theme.colors.textSecondary}]}
          numberOfLines={1}>
          {infoText}
        </Text>
      </View>
    </View>
  );
};
// @ai-end

const styles = StyleSheet.create({
  errorContainer: {
    flexDirection: 'row',
    alignItems: 'center',
    height: moderateScale(52),
    paddingHorizontal: moderateScale(12),
    gap: moderateScale(10),
  },
  errorText: {
    flex: 1,
    fontSize: moderateScale(11.5),
    fontFamily: 'Manrope-Regular',
  },
  changeReciterButton: {
    paddingHorizontal: moderateScale(14),
    paddingVertical: moderateScale(8),
    borderRadius: moderateScale(10),
  },
  changeReciterText: {
    fontSize: moderateScale(12),
    fontFamily: 'Manrope-SemiBold',
  },
  idleRow: {
    flexDirection: 'row',
    alignItems: 'center',
    height: moderateScale(52),
    paddingHorizontal: moderateScale(8),
  },
  playButtonRect: {
    width: moderateScale(42),
    height: moderateScale(42),
    justifyContent: 'center',
    alignItems: 'center',
    borderRadius: moderateScale(12),
    paddingLeft: moderateScale(3),
  },
  micButtonRect: {
    width: moderateScale(42),
    height: moderateScale(42),
    justifyContent: 'center',
    alignItems: 'center',
    borderRadius: moderateScale(12),
  },
  edgeButton: {
    width: moderateScale(36),
    height: moderateScale(36),
    justifyContent: 'center',
    alignItems: 'center',
  },
  playPauseButton: {
    width: moderateScale(38),
    height: moderateScale(38),
    justifyContent: 'center',
    alignItems: 'center',
  },
  playIconOffset: {
    marginLeft: moderateScale(3),
  },
  chevronButton: {
    paddingVertical: moderateScale(8),
    paddingHorizontal: moderateScale(12),
  },
  activeContainer: {
    height: moderateScale(52),
    paddingHorizontal: moderateScale(8),
    justifyContent: 'center',
  },
  activeRow: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  controlsCenter: {
    flex: 1,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: moderateScale(8),
  },
  verseInfo: {
    fontSize: moderateScale(11),
    fontFamily: 'Manrope-Medium',
    textAlign: 'center',
    marginTop: moderateScale(1),
  },
});
