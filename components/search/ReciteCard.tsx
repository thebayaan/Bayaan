// @ai-generated
import React, {useEffect, useMemo, useState} from 'react';
import {Keyboard, Pressable, Text, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import Color from 'color';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {SURAHS} from '@/data/surahData';
import {
  paletteForSurah,
  SurahGradientMesh,
} from '@/components/hero/SurahGradientMesh';
import {PANEL_RADIUS} from '@/components/collection/CollectionPanel';
import {MicrophoneIcon} from '@/components/Icons';
import {WaveDecoration} from '@/components/recite/ReciteWaveform';
import {showSheet} from '@/components/sheets/sheetControl';
import {
  getLastRecitedAyah,
  subscribeRecentSearches,
} from '@/components/search/recentSearchStore';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';

/** The Recite card's artwork: Al-Baqarah's mesh, blue and violet. */
const RECITE_PALETTE = paletteForSurah(2);
/** Strong enough to read as artwork across a wide card. */
const MESH_INTENSITY = 4.5;

/** Opens Which ayah? (Recite to search). */
export function openReciteToSearch() {
  Keyboard.dismiss();
  showSheet('which-ayah');
}

/** "Al-Mulk 67:1" for a Hafs key. */
function ayahLabel(key: string): string | null {
  const [surahId, ayah] = key.split(':').map(Number);
  const surah = SURAHS[surahId - 1];
  if (!surah || !ayah) return null;
  return `${getSurahDisplayName(surah)} ${localizeDigits(`${surahId}:${ayah}`)}`;
}

/** The ayah Recite to search placed last, kept up to date. */
function useLastRecited(): string | null {
  const [key, setKey] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    const read = () =>
      void getLastRecitedAyah().then(next => {
        if (live) setKey(next);
      });
    read();
    const off = subscribeRecentSearches(read);
    return () => {
      live = false;
      off();
    };
  }, []);
  return key;
}

/**
 * Recite to search as artwork: a card with its own mesh (colour in this
 * app comes from artwork), a waveform, the microphone as a solid button,
 * and the ayah found last time. Compact, while the field is focused, it is
 * a slim strip with the same art.
 */
export function ReciteTile({compact = false}: {compact?: boolean}) {
  const {theme} = useTheme();
  const {t} = useTranslation('home');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const lastKey = useLastRecited();
  if (!RECITATION_AVAILABLE) return null;
  const last = lastKey ? ayahLabel(lastKey) : null;
  const mesh = (
    <SurahGradientMesh
      palette={RECITE_PALETTE}
      isDark={theme.isDarkMode}
      viewBoxWidth={360}
      viewBoxHeight={compact ? 60 : 190}
      intensity={MESH_INTENSITY}
    />
  );
  const waveColor = Color(theme.colors.text).alpha(0.5).string();
  if (compact) {
    return (
      <Pressable
        onPress={openReciteToSearch}
        accessibilityRole="button"
        accessibilityLabel={t('search.reciteToSearch')}
        accessibilityHint={t('search.reciteToSearchHint')}
        style={({pressed}) => [
          styles.card,
          styles.compact,
          pressed && styles.pressed,
        ]}>
        {mesh}
        <View style={[styles.mic, styles.micSmall]}>
          <MicrophoneIcon
            color={theme.colors.background}
            size={moderateScale(16)}
          />
        </View>
        <Text style={[styles.title, styles.titleSmall]} numberOfLines={1}>
          {t('search.reciteToSearch')}
        </Text>
        <View style={styles.compactWave}>
          <WaveDecoration
            bars={14}
            height={moderateScale(22)}
            color={waveColor}
            seed={5}
          />
        </View>
      </Pressable>
    );
  }
  return (
    <Pressable
      onPress={openReciteToSearch}
      accessibilityRole="button"
      accessibilityLabel={t('search.reciteToSearch')}
      accessibilityHint={t('search.reciteToSearchHint')}
      style={({pressed}) => [styles.card, pressed && styles.pressed]}>
      {mesh}
      <View style={styles.top}>
        <View style={styles.flex}>
          <Text style={styles.kicker}>{t('search.reciteKicker')}</Text>
          <Text style={styles.title}>{t('search.reciteToSearch')}</Text>
          <Text style={styles.hint} numberOfLines={2}>
            {t('search.reciteToSearchHint')}
          </Text>
        </View>
        <View style={styles.mic}>
          <MicrophoneIcon
            color={theme.colors.background}
            size={moderateScale(22)}
          />
        </View>
      </View>
      <View style={styles.wave}>
        <WaveDecoration
          bars={40}
          height={moderateScale(36)}
          color={waveColor}
        />
      </View>
      {last ? (
        <Text style={styles.last} numberOfLines={1}>
          {t('search.lastFound', {ayah: last})}
        </Text>
      ) : null}
    </Pressable>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    card: {
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      overflow: 'hidden',
      padding: '16@ms',
      backgroundColor: Color(theme.colors.text)
        .alpha(theme.isDarkMode ? 0.06 : 0.035)
        .string(),
    },
    compact: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '12@ms',
      paddingVertical: '12@ms',
    },
    pressed: {opacity: 0.85},
    top: {
      flexDirection: 'row',
      alignItems: 'flex-start',
      gap: '12@ms',
    },
    flex: {flex: 1},
    kicker: {
      fontFamily: 'Manrope-ExtraBold',
      fontSize: '11@ms',
      letterSpacing: 1.2,
      color: theme.colors.text,
      opacity: 0.6,
      textAlign: 'left',
    },
    title: {
      fontFamily: 'Manrope-ExtraBold',
      fontSize: '21@ms',
      color: theme.colors.text,
      marginTop: '2@ms',
      textAlign: 'left',
    },
    titleSmall: {
      flex: 1,
      fontFamily: 'Manrope-Bold',
      fontSize: '15@ms',
      marginTop: 0,
    },
    hint: {
      fontFamily: 'Manrope-Medium',
      fontSize: '14@ms',
      color: theme.colors.text,
      opacity: 0.72,
      marginTop: '3@ms',
      textAlign: 'left',
    },
    mic: {
      width: '52@ms',
      height: '52@ms',
      borderRadius: '26@ms',
      backgroundColor: theme.colors.text,
      alignItems: 'center',
      justifyContent: 'center',
    },
    micSmall: {
      width: '34@ms',
      height: '34@ms',
      borderRadius: '17@ms',
    },
    wave: {marginTop: '12@ms', marginBottom: '6@ms'},
    compactWave: {width: '70@ms'},
    last: {
      fontFamily: 'Manrope-SemiBold',
      fontSize: '12.5@ms',
      color: theme.colors.text,
      opacity: 0.65,
      textAlign: 'left',
    },
  });
