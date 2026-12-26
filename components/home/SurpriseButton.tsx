// @ai-generated
// "Let the Quran surprise you": the first thing under the clock on Home.
// One plain pill that plays a random recitation, as the shelves Home's
// surprise card does, and queues more after it.
import React, {useCallback} from 'react';
import {StyleSheet, Text} from 'react-native';
import {useTranslation} from 'react-i18next';
import * as Haptics from 'expo-haptics';
import {moderateScale} from '@/utils/scale';
import {getReciterDisplayName, getSurahDisplayName} from '@/i18n/format';
import {usePlayerActions} from '@/hooks/usePlayerActions';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {pickRandomRecitations} from '@/utils/randomRecitation';
import {createTracksForReciter} from '@/utils/track';
import {showToast} from '@/utils/toastUtils';
import {HOME_MARGIN, PressScale, ignoreHaptics, useHomeColors} from './homeKit';

/** Plays a random surah by a random reciter, then fourteen more. */
function useSurpriseMe(): () => void {
  const {t} = useTranslation('home');
  const {updateQueue, play} = usePlayerActions();
  const startNewChain = useRecentlyPlayedStore(s => s.startNewChain);
  return useCallback(async () => {
    try {
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(
        ignoreHaptics,
      );
      const picks = pickRandomRecitations(15);
      if (picks.length === 0) {
        showToast(t('randomHero.findFailed'), undefined, 'error');
        return;
      }
      const {reciter, surah, rewayatId} = picks[0];
      showToast(
        t('randomHero.playing', {
          surah: getSurahDisplayName(surah),
          reciter: getReciterDisplayName(reciter),
        }),
      );
      const batches = await Promise.all(
        picks.map(p =>
          createTracksForReciter(p.reciter, [p.surah], p.rewayatId),
        ),
      );
      await updateQueue(batches.flat(), 0);
      await play();
      await startNewChain(reciter, surah, 0, 0, rewayatId);
    } catch (error) {
      console.error('Surprise me: could not play', error);
      showToast(t('randomHero.playFailed'), undefined, 'error');
    }
  }, [t, updateQueue, play, startNewChain]);
}

export function SurpriseButton() {
  const {t} = useTranslation('home');
  const colors = useHomeColors();
  const surprise = useSurpriseMe();
  return (
    <PressScale
      onPress={surprise}
      scaleTo={0.98}
      accessibilityRole="button"
      style={[styles.pill, {backgroundColor: colors.card}]}>
      <Text style={[styles.label, {color: colors.text}]} numberOfLines={1}>
        {t('randomHero.letQuranSurprise')}
      </Text>
    </PressScale>
  );
}

const PILL = moderateScale(47);

const styles = StyleSheet.create({
  pill: {
    marginHorizontal: HOME_MARGIN,
    height: PILL,
    borderRadius: PILL / 2,
    borderCurve: 'continuous',
    paddingHorizontal: moderateScale(19),
    alignItems: 'center',
    justifyContent: 'center',
  },
  label: {
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(14.5),
  },
});
