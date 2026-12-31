import React, {useCallback, useEffect} from 'react';
import {
  ActivityIndicator,
  Alert,
  AppState,
  Linking,
  Pressable,
  Text,
  View,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {Ionicons} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {moderateScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {showToast} from '@/utils/toastUtils';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {
  isTakeActive,
  useRecitationTrackingStore,
  type RecitationTrackingStatus,
} from '@/store/recitationTrackingStore';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {
  clearRecitationSummary,
  peekRecitation,
  recitationModelNeedsDownload,
  scheduleUnload,
  setRecitationHidden,
  setRecitationHint,
  startRecitationTracking,
  stopRecitationTracking,
} from '@/services/recitation/RecitationTrackingService';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';
import type {SearchHint} from '@tilawa/core';
import {SURAHS} from '@/data/surahData';
import {useRecitationMarkAnnouncements} from './useRecitationMarkAnnouncements';
import {useRecitationModelUpdateStore} from '@/store/recitationModelUpdateStore';
import {showSheet} from '@/components/sheets/sheetControl'; // @ai

const LEAVE_MUSHAF_UNLOAD_MS = 60 * 1000;

function pageHint(page: number): SearchHint | null {
  const first = pageVerseKeys(page)[0];
  if (!first) return null;
  const [surah, ayah] = first.split(':').map(Number);
  return {surah, ayah};
}

function pageVerseKeys(page: number): readonly string[] {
  return mushafVerseMapService.getOrderedVerseKeysForPage(page);
}

/** First run: explain the feature before the mic prompt and the download. */
async function confirmIntro(): Promise<boolean> {
  const start = await showSheet('recitation-intro');
  return start === true;
}

/**
 * Keeps the recitation tracker pointed at the page on screen and stops it
 * when the mushaf closes. Lives in the screen body, not the header button,
 * since header buttons remount whenever the header options change.
 */
export function useRecitationFollowAlong(currentPage: number): void {
  const listening = useRecitationTrackingStore(s => isTakeActive(s.status));
  const hideText = useMushafSettingsStore(s => s.recitationHideText);
  const follower = useMushafSettingsStore(s => s.recitationEngine);
  useRecitationMarkAnnouncements();

  // Silently check the cloud recitation model manifest when opening the mushaf
  // or returning to the foreground (throttled to 6h TTL, no-op offline).
  useEffect(() => {
    if (!RECITATION_AVAILABLE || follower !== 'v1') return;
    void useRecitationModelUpdateStore.getState().checkForUpdate();
    const sub = AppState.addEventListener('change', state => {
      if (state === 'active') {
        void useRecitationModelUpdateStore.getState().checkForUpdate();
      }
    });
    return () => sub.remove();
  }, [follower]);

  useEffect(() => {
    if (listening) {
      setRecitationHint(pageHint(currentPage), pageVerseKeys(currentPage));
    }
  }, [listening, currentPage]);

  // Hiding the text mid-take starts checking from here; showing it stops.
  useEffect(() => {
    if (listening) setRecitationHidden(hideText);
  }, [listening, hideText]);

  // A memorisation take ended: show what is worth checking.
  const summary = useRecitationTrackingStore(s => s.summary);
  useEffect(() => {
    if (!summary) return;
    clearRecitationSummary();
    void showSheet('recitation-summary', {payload: {summary}});
  }, [summary]);

  useEffect(() => {
    return () => {
      // Leaving the mushaf: stop, and let the model go soon after unless the
      // reader comes straight back.
      void stopRecitationTracking('mushaf_closed').then(() =>
        scheduleUnload(LEAVE_MUSHAF_UNLOAD_MS),
      );
    };
  }, []);
}

export interface RecitationMic {
  /** The setting is on, so the bar shows the button. */
  enabled: boolean;
  status: RecitationTrackingStatus;
  /** Download progress, 0 to 1, while status is 'downloading'. */
  progress: number;
  busy: boolean;
  toggle: () => Promise<void>;
}

/**
 * Mic state and tap handling shared by the iOS 26 toolbar and the player
 * bar: starts follow-along on the page on screen (asking before the
 * one-time download), stops it when listening, and reports errors.
 */
export function useRecitationMic(currentPage: number): RecitationMic {
  // Tilawa recognises Hafs recitation and reports Hafs words, so the mic
  // only shows over Hafs text.
  const enabled = useMushafSettingsStore(
    s => RECITATION_AVAILABLE && s.rewayah === 'hafs',
  );
  const status = useRecitationTrackingStore(s => s.status);
  const progress = useRecitationTrackingStore(s => s.downloadProgress);
  const error = useRecitationTrackingStore(s => s.error);
  const errorKind = useRecitationTrackingStore(s => s.errorKind);
  const {t} = useTranslation('reader');

  useEffect(() => {
    if (status !== 'error' || !error) return;
    if (errorKind === 'permission') {
      Alert.alert(t('recitation.micOffTitle'), error, [
        {text: t('recitation.notNow'), style: 'cancel'},
        {
          text: t('recitation.openSettings'),
          onPress: () => void Linking.openSettings(),
        },
      ]);
    } else {
      showToast(t('recitation.stoppedTitle'), error, 'error');
    }
    void stopRecitationTracking();
  }, [status, error, errorKind, t]);

  const toggle = useCallback(async (): Promise<void> => {
    if (isTakeActive(status)) {
      await stopRecitationTracking();
      return;
    }
    if (status !== 'off') return;
    const follower = useMushafSettingsStore.getState().recitationEngine;
    if (
      (await recitationModelNeedsDownload(follower)) &&
      !(await confirmIntro())
    ) {
      return;
    }
    await startRecitationTracking(
      pageHint(currentPage),
      pageVerseKeys(currentPage),
    );
  }, [status, currentPage]);

  return {
    enabled,
    status,
    progress,
    busy: status === 'loading' || status === 'downloading',
    toggle,
  };
}

/**
 * What the mushaf bar says while recitation follow-along is active, or null
 * when it is off: "Getting ready…", "Finding your place…" or "Ya-Sin 36:4".
 * Shared by the player bar and the iOS 26 toolbar.
 */
export function useRecitationStatusText(): string | null {
  const {t} = useTranslation('reader');
  return useRecitationTrackingStore(s => {
    if (s.status === 'loading') return t('recitation.gettingReady');
    if (s.status === 'paused') return t('recitation.paused');
    if (s.status !== 'listening') return null;
    if (!s.locked || !s.verseKey) return t('recitation.findingPlace');
    const surah = SURAHS[Number(s.verseKey.split(':')[0]) - 1];
    return t('recitation.barLabel', {
      surah: surah ? getSurahDisplayName(surah) : '',
      verseKey: localizeDigits(s.verseKey),
    });
  });
}

/**
 * Hide and reveal: shows the next hidden word or ayah, starting from the top
 * of `page` when nothing has been revealed yet.
 */
export function peekOnPage(kind: 'word' | 'ayah', page: number): void {
  const start = pageHint(page);
  if (start) peekRecitation(kind, start);
}

/** The mic while it is listening, so it reads as live. iOS system red. */
export const LIVE_MIC_COLOR = '#FF3B30';

interface RecitationMicButtonProps {
  currentPage: number;
  style?: StyleProp<ViewStyle>;
}

export function RecitationMicButton({
  currentPage,
  style,
}: RecitationMicButtonProps): React.JSX.Element | null {
  const {theme} = useTheme();
  const {t} = useTranslation('reader');
  const {enabled, status, progress, busy, toggle} =
    useRecitationMic(currentPage);

  if (!enabled) return null;
  const live = status === 'listening';

  return (
    <Pressable
      style={[
        style,
        live && {backgroundColor: Color(LIVE_MIC_COLOR).alpha(0.15).toString()},
      ]}
      onPress={toggle}
      hitSlop={8}
      accessibilityRole="button"
      accessibilityLabel={
        isTakeActive(status)
          ? t('recitation.stopFollowAlong')
          : t('recitation.followMine')
      }>
      {busy ? (
        <View style={{flexDirection: 'row', alignItems: 'center', gap: 4}}>
          <ActivityIndicator size="small" color={theme.colors.text} />
          {status === 'downloading' && (
            <Text
              style={{
                fontSize: moderateScale(11),
                fontFamily: 'Manrope-Medium',
                color: theme.colors.textSecondary,
              }}>
              {localizeDigits(Math.round(progress * 100))}%
            </Text>
          )}
        </View>
      ) : (
        <Ionicons
          name={
            live
              ? 'mic'
              : status === 'paused'
                ? 'mic-off-outline'
                : 'mic-outline'
          }
          size={moderateScale(20)}
          color={live ? LIVE_MIC_COLOR : theme.colors.text}
        />
      )}
    </Pressable>
  );
}
