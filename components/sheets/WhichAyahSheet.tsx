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
import {LinearGradient} from 'expo-linear-gradient';
import {rememberRecitedAyah} from '@/components/search/recentSearchStore';
import {flipX} from '@/utils/rtl';
// @ai-end

// Which ayah?: listens and names the ayah being recited, by the reader or
// anyone nearby, then offers to open or play it. Opened from "Recite to
// search" in the search tab. Recognition is Hafs only and on the phone.

// @ai-start
/** The Recite to search violet, as its tile in the Search tab. */
const RECITE_COLORS = ['#8b7bff', '#5645a1'] as const;
/** Ayat heard this session listed under the found one. */
const HEARD_ROWS = 5;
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
}: {
  styles: Styles;
  theme: Theme;
  onOpen: (ayah: IdentifiedAyah, play: boolean) => Promise<void>;
  onRetry: () => void;
  heard: string[]; // @ai
  onTypeInstead: () => void; // @ai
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
      return (
        <View style={styles.listening}>
          {/* @ai: the Recite orb, breathing while it listens. */}
          <ListeningOrb styles={styles} paused={status === 'paused'} />
          <Text style={styles.statusText}>
            {status === 'paused'
              ? t('whichAyah.paused')
              : t('whichAyah.listening')}
          </Text>
          {/* @ai: the words as they are heard, else the hint. */}
          {status === 'listening' &&
            (heardWords.length > 0 ? (
              <LiveWords styles={styles} words={heardWords} />
            ) : (
              <Text style={styles.hintText}>
                {t('whichAyah.listeningHint')}
              </Text>
            ))}
        </View>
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
  const hafsMushaf = useMushafSettingsStore(s => s.rewayah === 'hafs');
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const arabicTextWeight = useMushafSettingsStore(s => s.arabicTextWeight);
  const fontMgr = useMushafFontMgr();
  const sheetWidth = useSheetWidth();
  const {height: windowHeight} = useWindowDimensions();
  if (!current) return null;
  const surah = SURAHS[current.surah - 1];
  const textWidth = sheetWidth - moderateScale(SHEET_PADDING) * 2;
  // @ai: the ayat placed before this one, newest first.
  const earlier = heard.filter(k => k !== keyOf(current)).slice(0, HEARD_ROWS);

  return (
    <>
      {/* @ai-start */}
      <View style={styles.foundBadge}>
        <Feather name="check" size={moderateScale(14)} color="#fff" />
        <Text style={styles.foundBadgeText}>{t('whichAyah.found')}</Text>
      </View>
      {/* @ai-end */}
      <Text style={styles.ayahHeading}>
        {t('whichAyah.ayahHeading', {
          surah: surah ? getSurahDisplayName(surah) : '',
          ayah: localizeDigits(current.ayah),
        })}
      </Text>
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
        <View style={styles.following}>
          <ActivityIndicator size="small" color={theme.colors.textSecondary} />
          <Text style={styles.hintText}>{t('whichAyah.following')}</Text>
        </View>
      ) : (
        <SecondaryButton
          styles={styles}
          label={t('whichAyah.listenAgain')}
          onPress={onRetry}
        />
      )}
      {/* @ai-start */}
      {earlier.length > 0 && (
        <View style={styles.heard}>
          <Text style={styles.heardTitle}>{t('whichAyah.heardTitle')}</Text>
          <SheetFooter style={styles.heardPanel}>
            {earlier.map((key, i) => {
              const ayah = parseKey(key);
              const s = SURAHS[ayah.surah - 1];
              return (
                <Pressable
                  key={key}
                  onPress={() => void onOpen(ayah, false)}
                  accessibilityRole="button"
                  style={[styles.heardRow, i > 0 && styles.heardRowLine]}>
                  <Feather
                    name="mic"
                    size={moderateScale(14)}
                    color={RECITE_COLORS[1]}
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
}: {
  styles: Styles;
  words: readonly string[];
}): React.JSX.Element {
  const n = words.length;
  return (
    <Text
      style={styles.liveWords}
      numberOfLines={2}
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
 * The Recite orb: the Search tab's violet, with a ring that breathes out
 * while the microphone listens and rests while paused.
 */
function ListeningOrb({
  styles,
  paused,
}: {
  styles: Styles;
  paused: boolean;
}): React.JSX.Element {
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
      {scale: pulse.interpolate({inputRange: [0, 1], outputRange: [1, 1.7]})},
    ],
  };
  return (
    <View style={styles.orbWrap}>
      <Animated.View style={[styles.orbRing, ring]} />
      <LinearGradient colors={RECITE_COLORS} style={styles.orb}>
        <Feather
          name={paused ? 'pause' : 'mic'}
          size={moderateScale(30)}
          color="#fff"
        />
      </LinearGradient>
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
      backgroundColor: RECITE_COLORS[0],
    },
    orb: {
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
      color: RECITE_COLORS[0],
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
      backgroundColor: RECITE_COLORS[1],
    },
    foundBadgeText: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: '#fff',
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
