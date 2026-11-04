import React, {useState, useCallback, useEffect, useMemo} from 'react';
import {View, StyleSheet, LayoutChangeEvent} from 'react-native';
import {GlassView} from 'expo-glass-effect';
import {USE_GLASS, useGlassColorScheme} from '@/hooks/useGlassProps';
import {FrostedView} from '@/components/FrostedView';
import Animated, {
  runOnJS,
  useSharedValue,
  useAnimatedStyle,
  withTiming,
} from 'react-native-reanimated';
import {Gesture, GestureDetector} from 'react-native-gesture-handler';
import {
  useBottomSheetGestureHandlers,
  useBottomSheetInternal,
} from '@gorhom/bottom-sheet';
import {QueueList} from './QueueList';
import {QuranView} from './QuranView';
import {TrackInfo} from './TrackInfo';
import {PlaybackControls} from './PlaybackControls';
import {ControlButtons} from './ControlButtons';
import {UploadPlaceholder} from './UploadPlaceholder';
// @ai Qariah (Lite mode, step 1): the player shows the verse text on request.
import {LitePlayerTextCard} from '@/components/lite/LitePlayerTextCard';
import {isLiteMode} from '@/services/lite/liteMode';
import {startMushafDataLoad} from '@/services/lite/startMushafDataLoad';
import {Header} from './Header';
import {moderateScale} from 'react-native-size-matters';
import {usePlayerActions} from '@/hooks/usePlayerActions';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {selectForegroundQueue} from '@/services/player/store/foregroundPlayerState'; // @ai Qariah: no new views in the background
import {useVerseSelectionStore} from '@/store/verseSelectionStore';
import {useTheme} from '@/hooks/useTheme';
import {useReadingThemeColors} from '@/hooks/useReadingThemeColors';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import Color from 'color';
import {useTimestampLoader} from '@/hooks/useTimestampLoader';
import {useAyahTracker} from '@/hooks/useAyahTracker';
import {useTimestampStore} from '@/store/timestampStore';
import {findAyahTimestamp} from '@/utils/timestampUtils';
import {useRewayatFollowAlong} from '@/hooks/useFollowAlong';
import {getTrackArtistDisplay} from '@/i18n/format'; // Qariah: queue title

interface PlayerContentProps {
  onSpeedPress: () => void;
  onSleepTimerPress: () => void;
  onMushafLayoutPress: () => void;
  onAmbientPress?: () => void;
  onOptionsPress: () => void;
  onFollowAlongPress: () => void;
}

const ANIMATION_DURATION = 300;
const DEFAULT_HEADER_HEIGHT = 100;
const DEFAULT_CONTROLS_HEIGHT = 250;
// @ai TECH_DEBT #295: the controls overlay's offset from the bottom edge.
const CONTROLS_BOTTOM_OFFSET = moderateScale(20);

// @ai-start
const PlayerContent: React.FC<PlayerContentProps> = ({
  onSpeedPress,
  onSleepTimerPress,
  onMushafLayoutPress,
  onAmbientPress,
  onOptionsPress,
  onFollowAlongPress,
}) => {
  const {theme} = useTheme();
  const readingColors = useReadingThemeColors();
  const glassColorScheme = useGlassColorScheme();
  const [showQueue, setShowQueue] = useState(false);
  // @ai Qariah (Lite mode): false until the listener asks for the verse text.
  const [liteTextShown, setLiteTextShown] = useState(false);
  const {
    updateQueue,
    removeFromQueue,
    play,
    seekTo,
    toggleImmersive,
    setImmersive,
  } = usePlayerActions();

  // Mount ayah timestamp hooks
  useTimestampLoader();
  useAyahTracker();
  const queue = usePlayerStore(selectForegroundQueue);
  const isImmersive = usePlayerStore(s => s.isImmersive);
  const insets = useSafeAreaInsets();

  // Use the bottom-sheet handle gesture so overlay pans close the sheet
  // regardless of the FlashList scroll offset
  const {handlePanGestureHandler} = useBottomSheetGestureHandlers();
  const {animatedPosition, animatedLayoutState} = useBottomSheetInternal();

  // Safety sync: when a gesture drags the sheet exactly to the closed
  // position, gorhom's animateToPosition early-returns (no animation needed)
  // so onChange never fires and sheetMode stays stale. This callback ensures
  // the store is synced after every gesture.
  const {setSheetMode} = usePlayerActions();
  const syncSheetModeIfClosed = useCallback(() => {
    const {sheetMode} = usePlayerStore.getState();
    if (sheetMode !== 'hidden') {
      setSheetMode('hidden');
    }
  }, [setSheetMode]);

  const sheetDragGesture = useMemo(
    () =>
      Gesture.Pan()
        .onStart(handlePanGestureHandler.handleOnStart)
        .onChange(handlePanGestureHandler.handleOnChange)
        .onEnd(handlePanGestureHandler.handleOnEnd)
        .onFinalize(event => {
          'worklet';
          handlePanGestureHandler.handleOnFinalize(event);

          // If position is at/near closed detent, force-sync sheetMode.
          // This catches the edge case where handleOnEnd returns early
          // without starting an animation (destination === current position).
          const containerHeight = animatedLayoutState.get().containerHeight;
          if (
            containerHeight > 0 &&
            animatedPosition.value >= containerHeight - 1
          ) {
            runOnJS(syncSheetModeIfClosed)();
          }
        })
        .shouldCancelWhenOutside(false)
        // @ai Qariah (#380): only a vertical drag moves the sheet; a side-to-side drag stays with the progress bar.
        .activeOffsetY([-10, 10])
        .failOffsetX([-10, 10])
        .runOnJS(false),
    [
      handlePanGestureHandler,
      animatedPosition,
      animatedLayoutState,
      syncSheetModeIfClosed,
    ],
  );

  // Overlay height measurement
  const [headerHeight, setHeaderHeight] = useState(DEFAULT_HEADER_HEIGHT);
  const [controlsHeight, setControlsHeight] = useState(DEFAULT_CONTROLS_HEIGHT);

  // Granular mushaf settings selectors (avoid full-store subscription)
  const showTranslation = useMushafSettingsStore(s => s.showTranslation);
  const showTransliteration = useMushafSettingsStore(
    s => s.showTransliteration,
  );
  const arabicFontSize = useMushafSettingsStore(s => s.arabicFontSize);
  const translationFontSize = useMushafSettingsStore(
    s => s.translationFontSize,
  );
  const transliterationFontSize = useMushafSettingsStore(
    s => s.transliterationFontSize,
  );

  // Reanimated shared value for overlay opacity
  const overlayOpacity = useSharedValue(1);

  // Animate overlay opacity when immersive state changes
  useEffect(() => {
    overlayOpacity.value = withTiming(isImmersive ? 0 : 1, {
      duration: ANIMATION_DURATION,
    });
  }, [isImmersive, overlayOpacity]);

  const overlayAnimatedStyle = useAnimatedStyle(() => ({
    opacity: overlayOpacity.value,
  }));

  // Exit immersive when queue opens
  useEffect(() => {
    if (showQueue) {
      setImmersive(false);
    }
  }, [showQueue, setImmersive]);

  const handleQueuePress = useCallback(() => {
    setShowQueue(prev => !prev);
  }, []);

  const handleQueueItemPress = useCallback(
    async (index: number) => {
      try {
        await updateQueue(queue.tracks, index);
        await play();
      } catch (error) {
        console.error('Error skipping to track:', error);
      }
    },
    [queue.tracks, updateQueue, play],
  );

  const handleRemoveQueueItem = useCallback(
    async (index: number) => {
      try {
        await removeFromQueue([index]);
      } catch (error) {
        console.error('Error removing track:', error);
      }
    },
    [removeFromQueue],
  );

  const seekToAyah = useCallback(
    (verseKey: string) => {
      const [, ayahStr] = verseKey.split(':');
      const ayahNumber = parseInt(ayahStr, 10);

      const timestamps = useTimestampStore.getState().currentSurahTimestamps;
      if (!timestamps) return;

      const ts = findAyahTimestamp(timestamps, ayahNumber);
      if (!ts) return;

      seekTo(ts.timestampFrom / 1000); // ms → seconds
      useTimestampStore.getState().setCurrentAyah({
        surahNumber: ts.surahNumber,
        ayahNumber: ts.ayahNumber,
        verseKey,
        timestampFrom: ts.timestampFrom,
        timestampTo: ts.timestampTo,
      });
    },
    [seekTo],
  );

  // Keep seekToAyah available for future UI interaction
  void seekToAyah;

  const handleVersePress = useCallback(() => {
    toggleImmersive();
  }, [toggleImmersive]);

  const handleHeaderLayout = useCallback((e: LayoutChangeEvent) => {
    setHeaderHeight(e.nativeEvent.layout.height);
  }, []);

  const handleControlsLayout = useCallback((e: LayoutChangeEvent) => {
    setControlsHeight(e.nativeEvent.layout.height);
  }, []);

  const currentTrack = queue?.tracks?.[queue?.currentIndex ?? -1];
  const currentSurah = currentTrack?.surahId
    ? parseInt(currentTrack.surahId, 10)
    : undefined;
  const isUntaggedUpload = currentTrack?.isUserUpload && !currentTrack?.surahId;

  // Follow Along state
  const followAlongAvailable = useRewayatFollowAlong(currentTrack?.rewayatId);
  const followAlongEnabled = useTimestampStore(s => s.followAlongEnabled);
  const isLocked = useTimestampStore(s => s.isLocked);

  // Clear verse selection when surah changes
  useEffect(() => {
    useVerseSelectionStore.getState().clearSelection();
  }, [currentSurah]);

  return (
    <View style={styles.container}>
      {/* QuranView / QueueList fills the entire area */}
      <View
        style={[
          StyleSheet.absoluteFill,
          {backgroundColor: readingColors.background},
        ]}>
        {showQueue ? (
          <View style={styles.fullArea}>
            {/* @ai B2: queueTitle passes reciter name so user knows queue source */}
            <QueueList
              onQueueItemPress={handleQueueItemPress}
              onRemoveQueueItem={handleRemoveQueueItem}
              queueTitle={
                currentTrack ? getTrackArtistDisplay(currentTrack) : undefined
              }
              // @ai TECH_DEBT #295: the space under the top bar and under the controls.
              contentPaddingTop={insets.top + moderateScale(4) + headerHeight}
              contentPaddingBottom={CONTROLS_BOTTOM_OFFSET + controlsHeight}
            />
          </View>
        ) : (
          <View style={styles.fullArea}>
            {isUntaggedUpload ? (
              <UploadPlaceholder currentTrack={currentTrack} />
            ) : isLiteMode() && !liteTextShown ? (
              // @ai Qariah (Lite mode): the text loads the Mushaf data first.
              <LitePlayerTextCard
                surah={currentSurah ?? 1}
                reciter={
                  currentTrack ? getTrackArtistDisplay(currentTrack) : undefined
                }
                textColor={readingColors.text}
                accentColor={theme.colors.text}
                contentPaddingTop={insets.top + moderateScale(4) + headerHeight}
                contentPaddingBottom={controlsHeight}
                onShowText={() => {
                  setLiteTextShown(true);
                  startMushafDataLoad();
                }}
              />
            ) : (
              <QuranView
                currentSurah={currentSurah ?? 1}
                onVersePress={handleVersePress}
                showTranslation={showTranslation}
                showTransliteration={showTransliteration}
                transliterationFontSize={transliterationFontSize}
                translationFontSize={translationFontSize}
                arabicFontSize={arabicFontSize}
                contentPaddingTop={insets.top + moderateScale(4) + headerHeight}
                contentPaddingBottom={controlsHeight}
              />
            )}
          </View>
        )}
      </View>

      {/* Header overlay — floating glass card */}
      <GestureDetector gesture={sheetDragGesture}>
        <Animated.View
          style={[
            styles.headerOverlay,
            overlayAnimatedStyle,
            {
              top: insets.top + moderateScale(4),
              borderColor: Color(theme.colors.text).alpha(0.1).toString(),
            },
          ]}
          pointerEvents={isImmersive ? 'none' : 'auto'}
          onLayout={handleHeaderLayout}>
          {/* Glass/blur background */}
          {USE_GLASS ? (
            <GlassView
              style={StyleSheet.absoluteFill}
              glassEffectStyle="regular"
              colorScheme={glassColorScheme}
            />
          ) : (
            <FrostedView style={StyleSheet.absoluteFill} />
          )}
          <Header onOptionsPress={onOptionsPress} />
        </Animated.View>
      </GestureDetector>

      {/* Controls overlay — floating glass card */}
      <GestureDetector gesture={sheetDragGesture}>
        <Animated.View
          style={[
            styles.controlsOverlay,
            overlayAnimatedStyle,
            {
              borderColor: Color(theme.colors.text).alpha(0.1).toString(),
            },
          ]}
          pointerEvents={isImmersive ? 'none' : 'auto'}
          onLayout={handleControlsLayout}>
          {/* Glass/blur background */}
          {USE_GLASS ? (
            <GlassView
              style={StyleSheet.absoluteFill}
              glassEffectStyle="regular"
              colorScheme={glassColorScheme}
            />
          ) : (
            <FrostedView style={StyleSheet.absoluteFill} />
          )}
          <TrackInfo />
          <PlaybackControls />
          <ControlButtons
            onSpeedPress={onSpeedPress}
            onSleepTimerPress={onSleepTimerPress}
            onQueuePress={handleQueuePress}
            showQueue={showQueue}
            onMushafLayoutPress={onMushafLayoutPress}
            onAmbientPress={onAmbientPress}
            onFollowAlongPress={onFollowAlongPress}
            followAlongActive={
              followAlongAvailable && followAlongEnabled && isLocked
            }
            followAlongAvailable={followAlongAvailable}
          />
        </Animated.View>
      </GestureDetector>
    </View>
  );
};
// @ai-end

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: 'transparent',
  },
  fullArea: {
    flex: 1,
    paddingHorizontal: moderateScale(8),
  },
  headerOverlay: {
    position: 'absolute',
    top: moderateScale(20),
    left: moderateScale(16),
    right: moderateScale(16),
    alignItems: 'center',
    borderRadius: moderateScale(38),
    borderCurve: 'continuous',
    borderWidth: StyleSheet.hairlineWidth,
    overflow: 'hidden',
  },
  controlsOverlay: {
    position: 'absolute',
    bottom: CONTROLS_BOTTOM_OFFSET, // @ai TECH_DEBT #295
    left: moderateScale(16),
    right: moderateScale(16),
    borderRadius: moderateScale(38),
    borderCurve: 'continuous',
    borderWidth: StyleSheet.hairlineWidth,
    overflow: 'hidden',
    paddingHorizontal: moderateScale(14),
    paddingTop: moderateScale(14),
  },
});

export default PlayerContent;
