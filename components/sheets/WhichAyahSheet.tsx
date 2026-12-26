import React, {useCallback, useEffect, useRef, useState} from 'react';
import {
  ActivityIndicator,
  Animated,
  Easing,
  Linking,
  Pressable,
  StyleSheet,
  Text,
  View,
  useWindowDimensions,
} from 'react-native';
import {type SheetProps} from 'react-native-actions-sheet';
import {router} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import ActionSheet, {
  useSheetWidth,
} from '@/components/sheets/AdaptiveActionSheet';
import {SheetFooter, SheetScrollView} from './SheetGestures';
import SkiaVerseText from '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText';
import {SURAHS} from '@/data/surahData';
import {useTheme} from '@/hooks/useTheme';
import {useMushafFontMgr} from '@/hooks/useMushafFontMgr';
import {RECITATION_DOWNLOAD_MB} from '@/constants/recitation';
import {formatNumber, getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {recitationModelNeedsDownload} from '@/services/recitation/engineHost';
import {
  startAyahIdentify,
  stopAyahIdentify,
} from '@/services/recitation/identify/AyahIdentifyService';
import {
  useAyahIdentifyStore,
  type AyahCandidate,
  type IdentifiedAyah,
  type IdentifyErrorCode,
} from '@/store/ayahIdentifyStore';
import {
  getDkFontFamily,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {hideSheet, showSheet} from '@/components/sheets/sheetControl'; // @ai
import {useSheetBottomPadding} from '@/components/sheets/useSheetBottomPadding'; // @ai
// @ai-start
import {rememberRecitedAyah} from '@/components/search/recentSearchStore';
import {flipX} from '@/utils/rtl';
import {SurahCover} from '@/components/collection/CollectionArt';
import {
  PANEL_ART_RADIUS,
  PANEL_RADIUS,
  usePanelColor,
} from '@/components/collection/CollectionPanel';
import {LiveWaveform} from '@/components/recite/ReciteWaveform';
import {useRewayahWords} from '@/hooks/useRewayahWords';
// @ai-end

// Which ayah?: listens and names the ayah being recited, by the reader or
// anyone nearby, then offers to open or play it. Opened from "Recite to
// search" in the search tab. Recognition is Hafs only and on the phone.

// @ai-start
/** Ayat heard this session listed under the found one. */
const HEARD_ROWS = 5;
/** Words of a possible ayah shown in its row. */
const CANDIDATE_WORDS = 7;
// @ai-end

/** Places worded the same shown as chips; the rest as "+N". */
const TWIN_CHIPS = 3;
/** Long ayat (2:282) scroll inside this share of the screen height, so the
 *  buttons below stay on screen. */
const AYAH_MAX_HEIGHT_SHARE = 0.35;
const SHEET_PADDING = 20;
const StyleSheetHairline = StyleSheet.hairlineWidth; // @ai

const ERROR_KEYS = {
  permission: 'whichAyah.errors.permission',
  download: 'whichAyah.errors.download',
  mic: 'whichAyah.errors.mic',
  interrupted: 'whichAyah.errors.interrupted',
  other: 'whichAyah.errors.other',
} as const satisfies Record<IdentifyErrorCode, string>;

function keyOf(ayah: IdentifiedAyah): string {
  return `${ayah.surah}:${ayah.ayah}`;
}

function parseKey(key: string): IdentifiedAyah {
  const [surah, ayah] = key.split(':').map(Number);
  return {surah, ayah};
}

export const WhichAyahSheet = (
  props: SheetProps<'which-ayah'>,
): React.JSX.Element => {
  const {theme} = useTheme();
  const styles = createStyles(theme);
  // @ai: a native sheet ends at the home indicator's inset.
  const sheetBottomPadding = useSheetBottomPadding(moderateScale(40));
  const {t} = useTranslation(['sheets', 'common']);
  // null while checking whether the model is on the phone.
  const [askFirst, setAskFirst] = useState<boolean | null>(null);

  useEffect(() => {
    let cancelled = false;
    void recitationModelNeedsDownload().then(needsDownload => {
      if (cancelled) return;
      setAskFirst(needsDownload);
      if (!needsDownload) void startAyahIdentify();
    });
    return () => {
      cancelled = true;
      void stopAyahIdentify();
    };
  }, []);

  // @ai-start
  // Every ayah placed while the sheet is open, newest first: the
  // recitation is followed from ayah to ayah, and each one goes into the
  // recent searches with a microphone badge.
  const [heard, setHeard] = useState<string[]>([]);
  const heardRef = useRef<string[]>([]);
  useEffect(() => {
    const note = (state: ReturnType<typeof useAyahIdentifyStore.getState>) => {
      const ayah = state.current ?? state.match;
      if (state.status !== 'found' || !ayah) return;
      const key = keyOf(ayah);
      if (heardRef.current.includes(key)) return;
      heardRef.current = [key, ...heardRef.current];
      setHeard(heardRef.current);
      void rememberRecitedAyah(key);
    };
    note(useAyahIdentifyStore.getState());
    return useAyahIdentifyStore.subscribe(note);
  }, []);
  // @ai-end

  const begin = useCallback(() => {
    setAskFirst(false);
    void startAyahIdentify();
  }, []);

  // Not placed: back to the search field to type a few words. @ai
  const typeInstead = useCallback(() => {
    void stopAyahIdentify();
    void hideSheet('which-ayah');
  }, []);

  const openAt = useCallback(
    async (ayah: IdentifiedAyah, play: boolean) => {
      const key = keyOf(ayah);
      const page = digitalKhattDataService.getPageForVerse(key);
      await stopAyahIdentify();
      await hideSheet('which-ayah');
      router.push({
        pathname: '/mushaf',
        params: {
          surah: String(ayah.surah),
          ayah: String(ayah.ayah),
          ...(page ? {page: String(page)} : {}),
        },
      });
      if (!play || !page) return;
      const player = useMushafPlayerStore.getState();
      if (!player.rewayatId) {
        // No mushaf reciter yet: ask for one, then play from this ayah, as
        // the verse sheet's Play does.
        useMushafPlayerStore.setState({
          currentPage: page,
          pendingStartVerseKey: key,
        });
        showSheet('mushaf-player-options', {
          payload: {currentPage: page},
        });
        return;
      }
      // As the verse sheet's Play: from this ayah to the end of the surah.
      const lastAyah = SURAHS[ayah.surah - 1]?.verses_count ?? ayah.ayah;
      player.setRange(
        {surah: ayah.surah, ayah: ayah.ayah},
        {surah: ayah.surah, ayah: lastAyah},
      );
      player.setVerseRepeatCount(1);
      player.setRangeRepeatCount(1);
      await player.startPlayback(page, key);
    },
    [props.sheetId],
  );

  return (
    <ActionSheet
      id={props.sheetId}
      tabletPresentation="card"
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      gestureEnabled={true}>
      <View style={styles.headerContainer}>
        <Text style={styles.headerTitle}>{t('whichAyah.title')}</Text>
      </View>
      <View style={[styles.container, {paddingBottom: sheetBottomPadding}]}>
        {askFirst === true ? (
          <Intro
            styles={styles}
            theme={theme}
            onStart={begin}
            onNotNow={() => void hideSheet('which-ayah')}
          />
        ) : (
          <IdentifyBody
            styles={styles}
            theme={theme}
            onOpen={openAt}
            onRetry={begin}
            heard={heard}
            onTypeInstead={typeInstead}
            onCancel={() => void hideSheet('which-ayah')}
          />
        )}
      </View>
    </ActionSheet>
  );
};

type Styles = ReturnType<typeof createStyles>;

function Intro({
  styles,
  theme,
  onStart,
  onNotNow,
}: {
  styles: Styles;
  theme: Theme;
  onStart: () => void;
  onNotNow: () => void;
}): React.JSX.Element {
  const {t} = useTranslation('sheets');
  const points = [
    {icon: 'lock', text: t('whichAyah.intro.onDevice')},
    {
      icon: 'download',
      text: t('whichAyah.intro.download', {
        size: formatNumber(RECITATION_DOWNLOAD_MB),
      }),
    },
    {icon: 'info', text: t('whichAyah.intro.hafs')},
  ] as const;
  return (
    <>
      {points.map(point => (
        <View key={point.icon} style={styles.point}>
          <Feather
            name={point.icon}
            size={moderateScale(18)}
            color={theme.colors.text}
          />
          <Text style={styles.pointText}>{point.text}</Text>
        </View>
      ))}
      <PrimaryButton
        styles={styles}
        theme={theme}
        label={t('whichAyah.intro.start')}
        onPress={onStart}
      />
      <SecondaryButton
        styles={styles}
        label={t('whichAyah.intro.notNow')}
        onPress={onNotNow}
      />
    </>
  );
}

function IdentifyBody({
  styles,
  theme,
  onOpen,
  onRetry,
  heard,
  onTypeInstead,
  onCancel,
}: {
  styles: Styles;
  theme: Theme;
  onOpen: (ayah: IdentifiedAyah, play: boolean) => Promise<void>;
  onRetry: () => void;
  heard: string[]; // @ai
  onTypeInstead: () => void; // @ai
  onCancel: () => void; // @ai
}): React.JSX.Element {
  const {t} = useTranslation(['sheets', 'common']);
  const status = useAyahIdentifyStore(s => s.status);
  const progress = useAyahIdentifyStore(s => s.downloadProgress);
  const error = useAyahIdentifyStore(s => s.error);
  const heardWords = useAyahIdentifyStore(s => s.heardWords); // @ai

  switch (status) {
    case 'found':
      return (
        <FoundAyah
          styles={styles}
          theme={theme}
          onOpen={onOpen}
          onRetry={onRetry}
          heard={heard}
        />
      );
    case 'downloading':
      return (
        <Waiting
          styles={styles}
          theme={theme}
          text={t('whichAyah.downloading', {
            percent: localizeDigits(Math.round(progress * 100)),
          })}
        />
      );
    case 'listening':
    case 'paused':
      // @ai: the waveform, the words as they are heard, the possible ayat.
      return (
        <ListeningView
          styles={styles}
          theme={theme}
          paused={status === 'paused'}
          words={heardWords}
          onOpen={onOpen}
          onCancel={onCancel}
        />
      );
    case 'stopped':
      return (
        <>
          <Text style={styles.statusText}>{t('whichAyah.stopped')}</Text>
          <PrimaryButton
            styles={styles}
            theme={theme}
            label={t('whichAyah.listenAgain')}
            onPress={onRetry}
          />
        </>
      );
    case 'notFound':
      return (
        <>
          {/* @ai-start */}
          <View style={styles.listening}>
            <View style={styles.notPlacedIcon}>
              <Feather
                name="help-circle"
                size={moderateScale(26)}
                color={theme.colors.text}
              />
            </View>
            <Text style={styles.statusText}>{t('whichAyah.notFound')}</Text>
            <Text style={styles.hintText}>{t('whichAyah.notFoundHint')}</Text>
          </View>
          <PrimaryButton
            styles={styles}
            theme={theme}
            label={t('whichAyah.listenAgain')}
            onPress={onRetry}
          />
          <SecondaryButton
            styles={styles}
            label={t('whichAyah.typeInstead')}
            onPress={onTypeInstead}
          />
          {/* @ai-end */}
        </>
      );
    case 'error':
      return (
        <>
          <Text style={styles.statusText}>
            {t(ERROR_KEYS[error?.code ?? 'other'])}
          </Text>
          {error?.code === 'permission' ? (
            <PrimaryButton
              styles={styles}
              theme={theme}
              label={t('whichAyah.openSettings')}
              onPress={() => void Linking.openSettings()}
            />
          ) : (
            <PrimaryButton
              styles={styles}
              theme={theme}
              label={t('common:actions.tryAgain')}
              onPress={onRetry}
            />
          )}
        </>
      );
    default:
      // idle (about to start) and loading
      return (
        <Waiting styles={styles} theme={theme} text={t('whichAyah.loading')} />
      );
  }
}

function FoundAyah({
  styles,
  theme,
  onOpen,
  onRetry,
  heard,
}: {
  styles: Styles;
  theme: Theme;
  onOpen: (ayah: IdentifiedAyah, play: boolean) => Promise<void>;
  onRetry: () => void;
  heard: string[]; // @ai
}): React.JSX.Element | null {
  const {t} = useTranslation(['sheets', 'common']);
  const current = useAyahIdentifyStore(s => s.current ?? s.match);
  const twins = useAyahIdentifyStore(s => s.twins);
  const micOn = useAyahIdentifyStore(s => s.micOn);
  const heardWords = useAyahIdentifyStore(s => s.heardWords); // @ai
  const candidates = useAyahIdentifyStore(s => s.candidates); // @ai
  const hafsMushaf = useMushafSettingsStore(s => s.rewayah === 'hafs');
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const fontMgr = useMushafFontMgr();
  const panel = usePanelColor(); // @ai
  const sheetWidth = useSheetWidth();
  const {height: windowHeight} = useWindowDimensions();
  if (!current) return null;
  const surah = SURAHS[current.surah - 1];
  const textWidth = sheetWidth - moderateScale(SHEET_PADDING) * 2;
  // @ai: the ayat placed before this one, newest first.
  const earlier = heard.filter(k => k !== keyOf(current)).slice(0, HEARD_ROWS);
  // @ai: what else the engine thought it could be.
  const others = candidates.filter(
    c => keyOf(c) !== keyOf(current) && !twins.includes(keyOf(c)),
  );

  return (
    <>
      {/* @ai-start */}
      <View style={styles.foundBadge}>
        <Feather
          name="check"
          size={moderateScale(14)}
          color={theme.colors.text}
        />
        <Text style={styles.foundBadgeText}>{t('whichAyah.found')}</Text>
      </View>
      {/* @ai-end */}
      {/* @ai: the surah's cover beside its name and the ayah. */}
      <View style={styles.foundHead}>
        <SurahCover
          surahId={current.surah}
          size={moderateScale(64)}
          radius={PANEL_ART_RADIUS}
        />
        <View style={styles.flex}>
          <Text style={styles.foundTitle} numberOfLines={1}>
            {surah ? getSurahDisplayName(surah) : ''}
          </Text>
          <Text style={styles.foundRef}>{localizeDigits(keyOf(current))}</Text>
        </View>
      </View>
      {fontMgr && textWidth > 0 ? (
        <SheetScrollView
          style={{maxHeight: Math.round(windowHeight * AYAH_MAX_HEIGHT_SHARE)}}
          showsVerticalScrollIndicator={true}>
          <SkiaVerseText
            verseKey={keyOf(current)}
            rewayah="hafs"
            fontMgr={fontMgr}
            fontFamily={getDkFontFamily(mushafRenderer, 'hafs')}
            fontSize={moderateScale(22)}
            textColor={theme.colors.text}
            showTajweed={false}
            width={textWidth}
            indexedTajweedData={null}
            arabicTextWeight={arabicTextWeight}
            textAlign="center"
          />
        </SheetScrollView>
      ) : null}
      {twins.length > 0 && (
        <View style={styles.twins}>
          <Text style={styles.hintText}>{t('whichAyah.twinsTitle')}</Text>
          <View style={styles.chips}>
            {twins.slice(0, TWIN_CHIPS).map(key => (
              <Pressable
                key={key}
                style={styles.chip}
                onPress={() => void onOpen(parseKey(key), false)}
                accessibilityRole="button">
                <Text style={styles.chipText}>{localizeDigits(key)}</Text>
              </Pressable>
            ))}
            {twins.length > TWIN_CHIPS && (
              <View style={styles.chip}>
                <Text style={styles.chipText}>
                  {t('whichAyah.twinsMore', {
                    n: localizeDigits(twins.length - TWIN_CHIPS),
                  })}
                </Text>
              </View>
            )}
          </View>
        </View>
      )}
      <PrimaryButton
        styles={styles}
        theme={theme}
        label={t('whichAyah.openMushaf')}
        onPress={() => onOpen(current, false)}
      />
      {hafsMushaf && (
        <SecondaryButton
          styles={styles}
          label={t('verseActions.playFromHere')}
          onPress={() => onOpen(current, true)}
        />
      )}
      {micOn ? (
        // @ai: still listening, the recitation is followed ayah to ayah.
        <View style={styles.followingBox}>
          <View style={styles.followingHead}>
            <ActivityIndicator
              size="small"
              color={theme.colors.textSecondary}
            />
            <Text style={styles.hintText}>{t('whichAyah.following')}</Text>
          </View>
          <WavePanel styles={styles} theme={theme} height={36} />
          {heardWords.length > 0 && (
            <LiveWords styles={styles} words={heardWords} compact />
          )}
        </View>
      ) : (
        <SecondaryButton
          styles={styles}
          label={t('whichAyah.listenAgain')}
          onPress={onRetry}
        />
      )}
      {/* @ai-start */}
      <CandidateList
        styles={styles}
        theme={theme}
        title={t('whichAyah.otherAyahs')}
        candidates={others}
        onOpen={onOpen}
        best={false}
      />
      {earlier.length > 0 && (
        <View style={styles.heard}>
          <Text style={styles.heardTitle}>{t('whichAyah.heardTitle')}</Text>
          <SheetFooter style={[styles.heardPanel, {backgroundColor: panel}]}>
            {earlier.map((key, i) => {
              const ayah = parseKey(key);
              const s = SURAHS[ayah.surah - 1];
              return (
                <Pressable
                  key={key}
                  onPress={() => void onOpen(ayah, false)}
                  accessibilityRole="button"
                  style={[styles.heardRow, i > 0 && styles.heardRowLine]}>
                  <SurahCover
                    surahId={ayah.surah}
                    size={moderateScale(36)}
                    radius={PANEL_ART_RADIUS}
                  />
                  <Text style={styles.heardText} numberOfLines={1}>
                    {t('whichAyah.ayahHeading', {
                      surah: s ? getSurahDisplayName(s) : '',
                      ayah: localizeDigits(ayah.ayah),
                    })}
                  </Text>
                  <Feather
                    name="chevron-right"
                    size={moderateScale(16)}
                    color={theme.colors.textSecondary}
                    style={flipX}
                  />
                </Pressable>
              );
            })}
          </SheetFooter>
        </View>
      )}
      {/* @ai-end */}
    </>
  );
}

// @ai-start
/**
 * The recitation as it is heard: the last few words in Arabic, right to
 * left, the newest one full strength and the older ones fading out.
 */
function LiveWords({
  styles,
  words,
  compact = false,
}: {
  styles: Styles;
  words: readonly string[];
  compact?: boolean;
}): React.JSX.Element {
  const n = words.length;
  return (
    <Text
      style={[styles.liveWords, compact && styles.liveWordsCompact]}
      numberOfLines={compact ? 1 : 2}
      accessibilityLiveRegion="polite">
      {words.map((word, i) => (
        <Text
          key={`${i}-${word}`}
          style={[
            i === n - 1 && styles.liveWordNew,
            {opacity: Math.max(0.3, 1 - (n - 1 - i) * 0.1)},
          ]}>
          {i > 0 ? ' ' : ''}
          {word}
        </Text>
      ))}
    </Text>
  );
}

/**
 * The Recite orb, in the sheet's own button colours: a ring breathes out
 * while the microphone listens and rests while paused.
 */
function ListeningOrb({
  styles,
  paused,
  size = moderateScale(84),
}: {
  styles: Styles;
  paused: boolean;
  size?: number;
}): React.JSX.Element {
  const {theme} = useTheme();
  const pulse = useRef(new Animated.Value(0)).current;
  useEffect(() => {
    if (paused) {
      pulse.setValue(0);
      return;
    }
    const loop = Animated.loop(
      Animated.timing(pulse, {
        toValue: 1,
        duration: 1600,
        easing: Easing.out(Easing.quad),
        useNativeDriver: true,
      }),
    );
    loop.start();
    return () => loop.stop();
  }, [paused, pulse]);
  const ring = {
    opacity: pulse.interpolate({inputRange: [0, 1], outputRange: [0.45, 0]}),
    transform: [
      {
        scale: pulse.interpolate({
          inputRange: [0, 1],
          // A small orb breathes less, so its halo stays inside the sheet.
          outputRange: [1, size < moderateScale(60) ? 1.3 : 1.7],
        }),
      },
    ],
  };
  return (
    <View style={{width: size, height: size}}>
      <Animated.View
        style={[
          styles.orbRing,
          {width: size, height: size, borderRadius: size / 2},
          ring,
        ]}
      />
      <View
        style={[
          styles.orb,
          {width: size, height: size, borderRadius: size / 2},
        ]}>
        <Feather
          name={paused ? 'pause' : 'mic'}
          size={Math.round(size * 0.38)}
          color={theme.colors.background}
        />
      </View>
    </View>
  );
}
// @ai-end

// @ai-start
/** Seconds since the component mounted, as m:ss; stops while paused. */
function useElapsed(paused: boolean): string {
  const [seconds, setSeconds] = useState(0);
  useEffect(() => {
    if (paused) return;
    const timer = setInterval(() => setSeconds(s => s + 1), 1000);
    return () => clearInterval(timer);
  }, [paused]);
  const m = Math.floor(seconds / 60);
  const ss = String(seconds % 60).padStart(2, '0');
  return localizeDigits(`${m}:${ss}`);
}

/** The live waveform on a panel. */
function WavePanel({
  styles,
  theme,
  height,
}: {
  styles: Styles;
  theme: Theme;
  height: number;
}): React.JSX.Element {
  const panel = usePanelColor();
  return (
    <View style={[styles.wavePanel, {backgroundColor: panel}]}>
      <LiveWaveform height={moderateScale(height)} color={theme.colors.text} />
    </View>
  );
}

/**
 * While listening: a small breathing orb with the status and a timer, the
 * live waveform, the words heard so far, and the ayat it could be.
 */
function ListeningView({
  styles,
  theme,
  paused,
  words,
  onOpen,
  onCancel,
}: {
  styles: Styles;
  theme: Theme;
  paused: boolean;
  words: readonly string[];
  onOpen: (ayah: IdentifiedAyah, play: boolean) => Promise<void>;
  onCancel: () => void;
}): React.JSX.Element {
  const {t} = useTranslation(['sheets', 'common']);
  const elapsed = useElapsed(paused);
  const candidates = useAyahIdentifyStore(s => s.candidates);
  return (
    <>
      <View style={styles.listenHead}>
        <ListeningOrb
          styles={styles}
          paused={paused}
          size={moderateScale(44)}
        />
        <View style={styles.flex}>
          <Text style={styles.listenTitle}>
            {paused ? t('whichAyah.paused') : t('whichAyah.listening')}
          </Text>
          {!paused && (
            <Text style={styles.listenHint} numberOfLines={2}>
              {t('whichAyah.listeningHint')}
            </Text>
          )}
        </View>
        <Text style={styles.timer}>{elapsed}</Text>
      </View>
      <WavePanel styles={styles} theme={theme} height={64} />
      {words.length > 0 && (
        <View style={styles.heardSoFar}>
          <Text style={styles.hintText}>{t('whichAyah.heardSoFar')}</Text>
          <LiveWords styles={styles} words={words} />
        </View>
      )}
      <CandidateList
        styles={styles}
        theme={theme}
        title={t('whichAyah.possibleAyahs')}
        candidates={candidates}
        onOpen={onOpen}
        best
      />
      <SecondaryButton
        styles={styles}
        label={t('common:actions.cancel')}
        onPress={onCancel}
      />
    </>
  );
}

/** The ayat the engine thinks it could be, with how sure it is. */
function CandidateList({
  styles,
  theme,
  title,
  candidates,
  onOpen,
  best,
}: {
  styles: Styles;
  theme: Theme;
  title: string;
  candidates: readonly AyahCandidate[];
  onOpen: (ayah: IdentifiedAyah, play: boolean) => Promise<void>;
  /** Tag the first row as the best match. */
  best: boolean;
}): React.JSX.Element | null {
  const {t} = useTranslation('sheets');
  const panel = usePanelColor();
  if (candidates.length === 0) return null;
  return (
    <View style={styles.heard}>
      <Text style={styles.heardTitle}>{title}</Text>
      <SheetFooter style={[styles.heardPanel, {backgroundColor: panel}]}>
        {candidates.map((c, i) => {
          const surah = SURAHS[c.surah - 1];
          const ref =
            c.ayahEnd !== null
              ? `${c.surah}:${c.ayah}–${c.ayahEnd}`
              : `${c.surah}:${c.ayah}`;
          const top = best && i === 0;
          return (
            <Pressable
              key={keyOf(c)}
              onPress={() => void onOpen(c, false)}
              accessibilityRole="button"
              style={[styles.candidateRow, i > 0 && styles.heardRowLine]}>
              <SurahCover
                surahId={c.surah}
                size={moderateScale(44)}
                radius={PANEL_ART_RADIUS}
              />
              <View style={styles.flex}>
                <View style={styles.candidateHead}>
                  <Text style={styles.candidateName} numberOfLines={1}>
                    {surah ? getSurahDisplayName(surah) : ''}
                  </Text>
                  <Text style={styles.candidateRef}>{localizeDigits(ref)}</Text>
                  {top && (
                    <View style={styles.bestTag}>
                      <Text
                        style={[
                          styles.bestTagText,
                          {color: theme.colors.background},
                        ]}>
                        {t('whichAyah.bestMatch')}
                      </Text>
                    </View>
                  )}
                </View>
                <CandidateText verseKey={keyOf(c)} strong={top} />
                <View style={styles.meter}>
                  <View
                    style={[
                      styles.meterFill,
                      {
                        width: `${Math.round(c.confidence * 100)}%`,
                        opacity: top ? 0.85 : 0.35,
                      },
                    ]}
                  />
                </View>
              </View>
            </Pressable>
          );
        })}
      </SheetFooter>
    </View>
  );
}

/** The first words of an ayah in the mushaf font, on one line. */
function CandidateText({
  verseKey,
  strong,
}: {
  verseKey: string;
  strong: boolean;
}): React.JSX.Element {
  const {theme} = useTheme();
  const {words, status} = useRewayahWords(verseKey, 'hafs');
  const fontMgr = useMushafFontMgr();
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const [width, setWidth] = useState(0);
  const shown = words.slice(0, CANDIDATE_WORDS);
  return (
    <View
      style={{minHeight: moderateScale(26)}}
      onLayout={e => {
        const next = Math.floor(e.nativeEvent.layout.width);
        setWidth(prev => (prev === next ? prev : next));
      }}>
      {status === 'ready' && shown.length > 0 && fontMgr && width > 0 ? (
        <SkiaVerseText
          verseKey={verseKey}
          rewayah="hafs"
          words={shown}
          fontMgr={fontMgr}
          fontFamily={getDkFontFamily(mushafRenderer, 'hafs')}
          fontSize={moderateScale(16)}
          textColor={strong ? theme.colors.text : theme.colors.textSecondary}
          showTajweed={false}
          indexedTajweedData={null}
          arabicTextWeight={arabicTextWeight}
          width={width}
        />
      ) : null}
    </View>
  );
}
// @ai-end

function Waiting({
  styles,
  theme,
  text,
}: {
  styles: Styles;
  theme: Theme;
  text: string;
}): React.JSX.Element {
  return (
    <View style={styles.listening}>
      <ActivityIndicator size="small" color={theme.colors.text} />
      <Text style={styles.statusText}>{text}</Text>
    </View>
  );
}

// The sheet's buttons sit in a SheetFooter: a tap that wobbles never turns
// into a drag of the sheet.
function PrimaryButton({
  styles,
  theme,
  label,
  onPress,
}: {
  styles: Styles;
  theme: Theme;
  label: string;
  onPress: () => void;
}): React.JSX.Element {
  return (
    <SheetFooter>
      <Pressable
        style={[styles.primaryButton, {backgroundColor: theme.colors.text}]}
        onPress={onPress}
        accessibilityRole="button">
        <Text
          style={[styles.primaryButtonText, {color: theme.colors.background}]}>
          {label}
        </Text>
      </Pressable>
    </SheetFooter>
  );
}

function SecondaryButton({
  styles,
  label,
  onPress,
}: {
  styles: Styles;
  label: string;
  onPress: () => void;
}): React.JSX.Element {
  return (
    <SheetFooter>
      <Pressable
        style={styles.secondaryButton}
        onPress={onPress}
        accessibilityRole="button">
        <Text style={styles.secondaryButtonText}>{label}</Text>
      </Pressable>
    </SheetFooter>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    sheetContainer: {
      backgroundColor: theme.colors.background,
      borderTopLeftRadius: moderateScale(20),
      borderTopRightRadius: moderateScale(20),
      paddingTop: moderateScale(8),
    },
    indicator: {
      backgroundColor: Color(theme.colors.text).alpha(0.3).toString(),
      width: moderateScale(40),
      height: 2.5,
    },
    headerContainer: {
      alignItems: 'center',
      paddingVertical: moderateScale(16),
      borderBottomWidth: 1,
      borderBottomColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    headerTitle: {
      fontSize: moderateScale(18),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
    },
    container: {
      paddingHorizontal: moderateScale(SHEET_PADDING),
      paddingTop: moderateScale(20),
      paddingBottom: moderateScale(40),
      gap: moderateScale(14),
    },
    point: {
      flexDirection: 'row',
      alignItems: 'flex-start',
      gap: moderateScale(12),
    },
    pointText: {
      flex: 1,
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      lineHeight: moderateScale(20),
    },
    listening: {
      alignItems: 'center',
      gap: moderateScale(10),
      paddingVertical: moderateScale(16),
    },
    // @ai-start
    orbWrap: {
      width: moderateScale(120),
      height: moderateScale(120),
      alignItems: 'center',
      justifyContent: 'center',
    },
    orbRing: {
      position: 'absolute',
      width: moderateScale(84),
      height: moderateScale(84),
      borderRadius: moderateScale(42),
      backgroundColor: theme.colors.text,
    },
    orb: {
      backgroundColor: theme.colors.text,
      width: moderateScale(84),
      height: moderateScale(84),
      borderRadius: moderateScale(42),
      alignItems: 'center',
      justifyContent: 'center',
    },
    liveWords: {
      writingDirection: 'rtl',
      textAlign: 'center',
      fontSize: moderateScale(22),
      lineHeight: moderateScale(36),
      color: theme.colors.text,
      paddingHorizontal: moderateScale(8),
    },
    liveWordNew: {
      fontWeight: '700',
    },
    liveWordsCompact: {
      fontSize: moderateScale(18),
      lineHeight: moderateScale(30),
    },
    flex: {flex: 1},
    listenHead: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(12),
    },
    listenTitle: {
      fontSize: moderateScale(20),
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.text,
      textAlign: 'left',
    },
    listenHint: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      textAlign: 'left',
      marginTop: moderateScale(2),
    },
    timer: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      fontVariant: ['tabular-nums'],
    },
    wavePanel: {
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(14),
    },
    heardSoFar: {
      alignItems: 'center',
      gap: moderateScale(2),
    },
    foundHead: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(14),
    },
    foundTitle: {
      fontSize: moderateScale(20),
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.text,
      textAlign: 'left',
    },
    foundRef: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      textAlign: 'left',
      marginTop: moderateScale(2),
    },
    followingBox: {
      gap: moderateScale(10),
    },
    followingHead: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      gap: moderateScale(8),
    },
    candidateRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(12),
      paddingHorizontal: moderateScale(16),
      paddingVertical: moderateScale(12),
    },
    candidateHead: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
    },
    candidateName: {
      flexShrink: 1,
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
    },
    candidateRef: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    bestTag: {
      marginStart: 'auto',
      paddingHorizontal: moderateScale(8),
      paddingVertical: moderateScale(2),
      borderRadius: moderateScale(10),
      backgroundColor: theme.colors.text,
    },
    bestTagText: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Bold',
    },
    meter: {
      height: 4,
      borderRadius: 2,
      marginTop: moderateScale(6),
      overflow: 'hidden',
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    meterFill: {
      height: '100%',
      borderRadius: 2,
      backgroundColor: theme.colors.text,
    },
    notPlacedIcon: {
      width: moderateScale(64),
      height: moderateScale(64),
      borderRadius: moderateScale(32),
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    foundBadge: {
      alignSelf: 'center',
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
      paddingHorizontal: moderateScale(10),
      paddingVertical: moderateScale(4),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    foundBadgeText: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    heard: {
      gap: moderateScale(8),
      marginTop: moderateScale(4),
    },
    heardTitle: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      marginHorizontal: moderateScale(16),
    },
    heardPanel: {
      borderRadius: moderateScale(24),
      borderCurve: 'continuous',
      backgroundColor: Color(theme.colors.text).alpha(0.05).toString(),
      overflow: 'hidden',
    },
    heardRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(10),
      paddingHorizontal: moderateScale(16),
      paddingVertical: moderateScale(12),
    },
    heardRowLine: {
      borderTopWidth: StyleSheetHairline,
      borderTopColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    heardText: {
      flex: 1,
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
    },
    // @ai-end
    statusText: {
      fontSize: moderateScale(16),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'center',
    },
    hintText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    ayahHeading: {
      fontSize: moderateScale(16),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'center',
    },
    twins: {
      gap: moderateScale(8),
      alignItems: 'center',
    },
    chips: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      justifyContent: 'center',
      gap: moderateScale(8),
    },
    chip: {
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(6),
      borderRadius: moderateScale(14),
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    chipText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
    },
    following: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      gap: moderateScale(8),
    },
    primaryButton: {
      marginTop: moderateScale(4),
      paddingVertical: moderateScale(14),
      borderRadius: moderateScale(12),
      alignItems: 'center',
    },
    primaryButtonText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
    },
    secondaryButton: {
      paddingVertical: moderateScale(8),
      alignItems: 'center',
    },
    secondaryButtonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
  });
