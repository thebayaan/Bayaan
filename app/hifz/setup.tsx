// @ai-generated
import React, {useEffect} from 'react';
import {Alert, Text} from 'react-native';
import {useTranslation} from 'react-i18next';
import {
  HifzButton,
  HifzCard,
  HifzPage,
  HifzRow,
  HifzStepper,
  hifzStyles,
} from '@/components/hifz/HifzUi';
import {surahName} from '@/components/hifz/labels';
import {SURAHS} from '@/data/surahData';
import {useTheme} from '@/hooks/useTheme';
import {localizeDigits} from '@/i18n/format';
import {useHifzStore} from '@/store/hifzStore';

/** The last 37 surahs: Juz' 'Amma, where most memorisation starts. */
const JUZ_AMMA = Array.from({length: 37}, (_, i) => 78 + i);

export default function HifzSetupScreen(): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const {t} = useTranslation(['home', 'common']);
  const profile = useHifzStore(s => s.profile);
  const update = useHifzStore(s => s.updateProfile);
  const toggleSurah = useHifzStore(s => s.toggleSurah);
  const sabaq = profile.sabaq;
  const ayahCount = sabaq ? (SURAHS[sabaq.surah - 1]?.verses_count ?? 1) : 1;
  const stepLabels = {
    decreaseLabel: t('hifz.setup.less'),
    increaseLabel: t('hifz.setup.more'),
  };
  // Seeing the setup once is enough: the defaults stand until changed.
  useEffect(() => {
    if (!useHifzStore.getState().setUp) update({});
  }, [update]);
  const allAmma = JUZ_AMMA.every(s => profile.memorizedSurahs.includes(s));
  // Part of a surah counts as memorised only through `sabaq`, so leaving the
  // lesson is confirmed once some of it has been learnt.
  const leaveLesson = (leave: () => void) => {
    if (
      !sabaq ||
      sabaq.ayah === 1 ||
      profile.memorizedSurahs.includes(sabaq.surah)
    ) {
      leave();
      return;
    }
    Alert.alert(
      t('hifz.setup.discard.title'),
      t('hifz.setup.discard.body', {
        surah: surahName(sabaq.surah),
        ayah: localizeDigits(sabaq.ayah - 1),
      }),
      [
        {text: t('common:actions.cancel'), style: 'cancel'},
        {
          text: t('hifz.setup.discard.confirm'),
          style: 'destructive',
          onPress: leave,
        },
      ],
    );
  };

  return (
    <HifzPage>
      <Text style={styles.body}>{t('hifz.setup.intro')}</Text>

      <HifzCard title={t('hifz.setup.amounts')}>
        <HifzStepper
          label={t('hifz.setup.newAyat')}
          value={profile.newAyatPerDay}
          display={localizeDigits(profile.newAyatPerDay)}
          onChange={v => update({newAyatPerDay: v})}
          min={1}
          max={50}
          {...stepLabels}
        />
        <HifzStepper
          label={t('hifz.setup.manzilPages')}
          value={profile.manzilPagesPerDay}
          display={localizeDigits(profile.manzilPagesPerDay)}
          onChange={v => update({manzilPagesPerDay: v})}
          min={0}
          max={40}
          {...stepLabels}
        />
        <HifzStepper
          label={t('hifz.setup.goal')}
          value={profile.dailyGoalAyat}
          display={localizeDigits(profile.dailyGoalAyat)}
          onChange={v => update({dailyGoalAyat: v})}
          min={5}
          max={300}
          step={5}
          {...stepLabels}
        />
      </HifzCard>

      <HifzCard title={t('hifz.setup.learning')}>
        {sabaq ? (
          <>
            <HifzStepper
              label={t('hifz.setup.surah')}
              value={sabaq.surah}
              display={surahName(sabaq.surah)}
              onChange={surah =>
                leaveLesson(() => update({sabaq: {surah, ayah: 1}}))
              }
              min={1}
              max={114}
              {...stepLabels}
            />
            <HifzStepper
              label={t('hifz.setup.fromAyah')}
              value={sabaq.ayah}
              display={localizeDigits(sabaq.ayah)}
              onChange={ayah => update({sabaq: {surah: sabaq.surah, ayah}})}
              min={1}
              max={ayahCount}
              {...stepLabels}
            />
            <Text style={styles.body}>{t('hifz.setup.learningNote')}</Text>
            <HifzButton
              kind="secondary"
              label={t('hifz.setup.stopLearning')}
              onPress={() => leaveLesson(() => update({sabaq: null}))}
            />
          </>
        ) : (
          <>
            <Text style={styles.body}>{t('hifz.setup.notLearning')}</Text>
            <HifzButton
              label={t('hifz.setup.startLearning')}
              onPress={() => update({sabaq: {surah: 114, ayah: 1}})}
            />
          </>
        )}
      </HifzCard>

      <HifzCard title={t('hifz.setup.memorised')}>
        <Text style={styles.body}>{t('hifz.setup.memorisedNote')}</Text>
        <HifzButton
          kind="secondary"
          label={allAmma ? t('hifz.setup.clearAmma') : t('hifz.setup.markAmma')}
          onPress={() =>
            update({
              memorizedSurahs: allAmma
                ? profile.memorizedSurahs.filter(s => !JUZ_AMMA.includes(s))
                : [...new Set([...profile.memorizedSurahs, ...JUZ_AMMA])].sort(
                    (a, b) => a - b,
                  ),
            })
          }
        />
        {SURAHS.map(surah => (
          <HifzRow
            key={surah.id}
            label={`${localizeDigits(surah.id)}. ${surahName(surah.id)}`}
            selected={profile.memorizedSurahs.includes(surah.id)}
            onPress={() => toggleSurah(surah.id)}
          />
        ))}
      </HifzCard>
    </HifzPage>
  );
}
