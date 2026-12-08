// @ai-generated
import React, {useCallback, useMemo, useState} from 'react';
import {Pressable, Text, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {
  HifzButton,
  HifzCard,
  HifzPage,
  hifzStyles,
} from '@/components/hifz/HifzUi';
import {HifzVerse} from '@/components/hifz/HifzVerse';
import {surahName, verseLabel} from '@/components/hifz/labels';
import {PracticePanel} from '@/components/hifz/PracticePanel';
import {useTheme} from '@/hooks/useTheme';
import {
  availableKinds,
  makeQuestion,
  type QuizKind,
} from '@/services/hifz/quiz';
import {quranIndex} from '@/services/hifz/quranIndex';
import {seededRandom} from '@/services/hifz/random';
import {useHifzStore} from '@/store/hifzStore';

// Tests a teacher would give, answered by voice from the memorised surahs.
// Bayaan only checks what it is reliable at: the right ayah, in order.

export default function HifzQuizScreen(): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const {t} = useTranslation('home');
  const profile = useHifzStore(s => s.profile);
  const kinds = useMemo(() => availableKinds(profile, quranIndex()), [profile]);
  const [chosen, setChosen] = useState<QuizKind | null>(null);
  const kind = chosen && kinds.includes(chosen) ? chosen : (kinds[0] ?? null);
  const [seed, setSeed] = useState(() => Date.now() % 2147483647);
  const [revealed, setRevealed] = useState(false);

  const question = useMemo(
    () =>
      kind
        ? makeQuestion(kind, profile, quranIndex(), seededRandom(seed))
        : null,
    [kind, profile, seed],
  );
  const next = useCallback(() => {
    setRevealed(false);
    setSeed(s => (s * 48271) % 2147483647 || 1);
  }, []);

  if (!kind || !question) {
    return (
      <HifzPage>
        <HifzCard>
          <Text style={styles.body}>{t('hifz.quiz.empty')}</Text>
        </HifzCard>
      </HifzPage>
    );
  }

  const [promptSurah] = question.prompt.verseKey.split(':').map(Number);
  return (
    <HifzPage>
      <View style={styles.chips}>
        {kinds.map(k => (
          <Pressable
            key={k}
            onPress={() => {
              setChosen(k);
              next();
            }}
            style={[styles.chip, k === kind && styles.chipSelected]}
            accessibilityRole="button"
            accessibilityState={{selected: k === kind}}>
            <Text
              style={[styles.chipText, k === kind && styles.chipTextSelected]}>
              {t(`hifz.quiz.kinds.${k}`)}
            </Text>
          </Pressable>
        ))}
      </View>

      <HifzCard>
        <Text style={styles.strong}>{t(`hifz.quiz.ask.${kind}`)}</Text>
        {kind !== 'whichSurah' ? (
          <Text style={styles.rowValue}>
            {verseLabel(question.prompt.verseKey)}
          </Text>
        ) : null}
        <HifzVerse
          verseKey={question.prompt.verseKey}
          words={question.prompt.words}
        />
        <PracticePanel target={question.target} />
      </HifzCard>

      <HifzCard>
        {revealed ? (
          <>
            <Text style={styles.strong}>
              {kind === 'whichSurah'
                ? t('hifz.quiz.answerSurah', {surah: surahName(promptSurah)})
                : t('hifz.quiz.answer')}
            </Text>
            {question.answer.map(key => (
              <View key={key} style={{gap: 4}}>
                <Text style={styles.rowValue}>{verseLabel(key)}</Text>
                <HifzVerse verseKey={key} />
              </View>
            ))}
          </>
        ) : (
          <HifzButton
            kind="secondary"
            label={t('hifz.quiz.showAnswer')}
            onPress={() => setRevealed(true)}
          />
        )}
        <HifzButton label={t('hifz.quiz.next')} onPress={next} />
      </HifzCard>
      <Text style={styles.footnote}>{t('hifz.teacherNote')}</Text>
    </HifzPage>
  );
}
