// @ai-generated
import React from 'react';
import {ActivityIndicator, Text} from 'react-native';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import {
  HifzButton,
  HifzCard,
  HifzPage,
  HifzRow,
  PageChips,
  hifzStyles,
} from '@/components/hifz/HifzUi';
import {surahName} from '@/components/hifz/labels';
import {useHifzOverview} from '@/hooks/useHifzOverview';
import {useTheme} from '@/hooks/useTheme';
import {localizeDigits} from '@/i18n/format';
import {openPageFromMemory} from '@/services/hifz/openPage';
import {quranIndex} from '@/services/hifz/quranIndex';
import {useHifzStore} from '@/store/hifzStore';

// Today's revision: the new lesson (sabaq), the pages just before it (sabqi)
// and older pages that are due (manzil). Each opens the Mushaf with the text
// hidden; reciting from memory there is what moves the plan along.

export default function HifzTodayScreen(): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const {t} = useTranslation('home');
  const router = useRouter();
  const setUp = useHifzStore(s => s.setUp);
  const goal = useHifzStore(s => s.profile.dailyGoalAyat);
  const completeSabaq = useHifzStore(s => s.completeSabaq);
  const overview = useHifzOverview();
  const {plan} = overview;
  const open = (page: number) => openPageFromMemory(router, page);
  const pageLabel = (page: number) =>
    t('hifz.page', {page: localizeDigits(page)});

  if (!setUp) {
    return (
      <HifzPage>
        <HifzCard title={t('hifz.intro.title')}>
          <Text style={styles.body}>{t('hifz.intro.body')}</Text>
          <HifzButton
            label={t('hifz.intro.setUp')}
            onPress={() => router.push('/hifz/setup')}
          />
        </HifzCard>
        <Text style={styles.footnote}>{t('hifz.teacherNote')}</Text>
      </HifzPage>
    );
  }

  const sabaq = plan.sabaq;
  return (
    <HifzPage>
      <Text style={styles.strong}>
        {t('hifz.today.goal', {
          done: localizeDigits(overview.ayatToday),
          goal: localizeDigits(goal),
        })}
      </Text>
      {overview.streak > 0 ? (
        <Text style={styles.body}>
          {t('hifz.today.streak', {days: localizeDigits(overview.streak)})}
        </Text>
      ) : null}
      {overview.loading ? (
        <ActivityIndicator color={theme.colors.text} />
      ) : null}

      <HifzCard title={t('hifz.today.sabaq')}>
        {sabaq ? (
          <>
            <Text style={styles.body}>
              {sabaq.ayahEnd === sabaq.ayah
                ? t('hifz.rangeOne', {
                    surah: surahName(sabaq.surah),
                    ayah: localizeDigits(sabaq.ayah),
                  })
                : t('hifz.range', {
                    surah: surahName(sabaq.surah),
                    from: localizeDigits(sabaq.ayah),
                    to: localizeDigits(sabaq.ayahEnd),
                  })}
            </Text>
            {sabaq.page !== null ? (
              <HifzButton
                label={t('hifz.today.openLesson')}
                onPress={() => openPageFromMemory(router, sabaq.page!, sabaq)}
              />
            ) : null}
            <HifzButton
              kind="secondary"
              label={t('hifz.today.learnt')}
              onPress={() =>
                completeSabaq(
                  sabaq.ayahEnd,
                  quranIndex().ayahCount(sabaq.surah),
                )
              }
            />
          </>
        ) : (
          <Text style={styles.body}>{t('hifz.today.noSabaq')}</Text>
        )}
      </HifzCard>

      <HifzCard title={t('hifz.today.sabqi')}>
        {plan.sabqi.length > 0 ? (
          <PageChips pages={plan.sabqi} label={pageLabel} onOpen={open} />
        ) : (
          <Text style={styles.body}>{t('hifz.today.noSabqi')}</Text>
        )}
      </HifzCard>

      <HifzCard title={t('hifz.today.manzil')}>
        {plan.manzil.length > 0 ? (
          <PageChips pages={plan.manzil} label={pageLabel} onOpen={open} />
        ) : (
          <Text style={styles.body}>{t('hifz.today.noManzil')}</Text>
        )}
      </HifzCard>

      <Text style={styles.body}>{t('hifz.today.how')}</Text>

      <HifzCard>
        <HifzRow
          label={t('hifz.heatmap.title')}
          onPress={() => router.push('/hifz/heatmap')}
        />
        <HifzRow
          label={t('hifz.quiz.title')}
          onPress={() => router.push('/hifz/quiz')}
        />
        <HifzRow
          label={t('hifz.trainer.title')}
          onPress={() => router.push('/hifz/mutashabihat')}
        />
        <HifzRow
          label={t('hifz.history.title')}
          onPress={() => router.push('/hifz/history')}
        />
        <HifzRow
          label={t('hifz.setup.title')}
          onPress={() => router.push('/hifz/setup')}
        />
      </HifzCard>
      <Text style={styles.footnote}>{t('hifz.teacherNote')}</Text>
    </HifzPage>
  );
}
