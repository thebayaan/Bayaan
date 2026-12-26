// @ai-generated
import React, {useCallback, useState} from 'react';
import {ActivityIndicator, Text} from 'react-native';
import {useFocusEffect} from 'expo-router';
import {SheetManager} from 'react-native-actions-sheet';
import {useTranslation} from 'react-i18next';
import {
  HifzCard,
  HifzPage,
  HifzRow,
  hifzStyles,
} from '@/components/hifz/HifzUi';
import {useHifzOverview} from '@/hooks/useHifzOverview';
import {useTheme} from '@/hooks/useTheme';
import {localizeDigits} from '@/i18n/format';
import {currentLanguage} from '@/i18n/language';
import {getIntlLocale} from '@/i18n/languages';
import {summaryOfTake} from '@/services/hifz/history';
import {
  recitationLogDatabase,
  type TakeSummary,
} from '@/services/recitation/RecitationLogDatabase';
import {useHifzStore} from '@/store/hifzStore';

// Recent takes, newest first. A take opens its after-take summary again.
// The streak and the daily goal are quiet text: no badges, no alarms.

const LIMIT = 100;

function formatWhen(at: number): string {
  return localizeDigits(
    new Date(at).toLocaleString(getIntlLocale(currentLanguage), {
      month: 'short',
      day: 'numeric',
      hour: 'numeric',
      minute: '2-digit',
    }),
  );
}

export default function HifzHistoryScreen(): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const {t} = useTranslation('home');
  const goal = useHifzStore(s => s.profile.dailyGoalAyat);
  const overview = useHifzOverview();
  const [takes, setTakes] = useState<TakeSummary[] | null>(null);

  useFocusEffect(
    useCallback(() => {
      let cancelled = false;
      recitationLogDatabase
        .recentTakes(LIMIT)
        .then(rows => {
          if (!cancelled) setTakes(rows);
        })
        .catch(error => {
          console.warn('[hifz] could not read the history', error);
          if (!cancelled) setTakes([]);
        });
      return () => {
        cancelled = true;
      };
    }, []),
  );

  const openTake = async (id: string) => {
    const [take, dismissed] = await Promise.all([
      recitationLogDatabase.getTake(id),
      recitationLogDatabase.dismissedKeys(),
    ]);
    if (!take) return;
    void SheetManager.show('recitation-summary', {
      payload: {summary: summaryOfTake(take, dismissed)},
    });
  };

  const kindLabel = (take: TakeSummary) =>
    take.purpose === 'practice'
      ? t('hifz.history.practice')
      : take.hidden
        ? t('hifz.history.fromMemory')
        : t('hifz.history.reading');

  return (
    <HifzPage>
      <Text style={styles.strong}>
        {t('hifz.today.goal', {
          done: localizeDigits(overview.ayatToday),
          goal: localizeDigits(goal),
        })}
      </Text>
      <Text style={styles.body}>
        {t('hifz.today.streak', {days: localizeDigits(overview.streak)})}
      </Text>
      <Text style={styles.body}>{t('hifz.history.streakNote')}</Text>
      <HifzCard>
        {takes === null ? (
          <ActivityIndicator color={theme.colors.text} />
        ) : takes.length === 0 ? (
          <Text style={styles.body}>{t('hifz.history.empty')}</Text>
        ) : (
          takes.map(take => (
            <HifzRow
              key={take.id}
              label={`${formatWhen(take.startedAt)} · ${kindLabel(take)}`}
              value={
                take.flagCount > 0
                  ? t('hifz.history.ayatAndChecks', {
                      ayat: localizeDigits(take.ayatCount),
                      checks: localizeDigits(take.flagCount),
                    })
                  : t('hifz.history.ayat', {
                      ayat: localizeDigits(take.ayatCount),
                    })
              }
              onPress={() => void openTake(take.id)}
            />
          ))
        )}
      </HifzCard>
      <Text style={styles.footnote}>{t('hifz.history.privacy')}</Text>
    </HifzPage>
  );
}
