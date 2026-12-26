// @ai-generated
import React, {useEffect, useRef} from 'react';
import {ActivityIndicator, Text, View} from 'react-native';
import {useTranslation} from 'react-i18next';
import {HifzButton, hifzStyles} from '@/components/hifz/HifzUi';
import {useTheme} from '@/hooks/useTheme';
import {localizeDigits} from '@/i18n/format';
import {
  finishPractice,
  startPractice,
  stopPractice,
} from '@/services/recitation/practice/PracticeService';
import type {
  PracticeOutcome,
  PracticeTarget,
  PracticeVerdict,
} from '@/services/recitation/practice/types';
import {usePracticeStore, type PracticeErrorCode} from '@/store/practiceStore';

// One voice answer: listen, then say what Bayaan heard. Shared by the quiz
// and the look-alike trainer. Never red, never a sound.

const VERDICT_KEYS = {
  clean: 'sheets:practice.verdict.clean',
  flagged: 'sheets:practice.verdict.flagged',
  partial: 'sheets:practice.verdict.partial',
  other: 'sheets:practice.verdict.other',
  nothing: 'sheets:practice.verdict.nothing',
} as const satisfies Record<PracticeOutcome, string>;

const ERROR_KEYS = {
  permission: 'sheets:whichAyah.errors.permission',
  download: 'sheets:whichAyah.errors.download',
  mic: 'sheets:whichAyah.errors.mic',
  interrupted: 'sheets:whichAyah.errors.interrupted',
  other: 'sheets:whichAyah.errors.other',
} as const satisfies Record<PracticeErrorCode, string>;

export function PracticePanel({
  target,
  onVerdict,
  verdictText,
}: {
  target: PracticeTarget;
  /** Called once for each finished take of this target. */
  onVerdict?: (verdict: PracticeVerdict) => void;
  /** Overrides the standard verdict line (the trainer says more). */
  verdictText?: (verdict: PracticeVerdict) => string;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const {t} = useTranslation(['home', 'sheets', 'common']);
  const status = usePracticeStore(s => s.status);
  const ownTarget = usePracticeStore(s => s.target) === target;
  const progress = usePracticeStore(s => s.downloadProgress);
  const verdict = usePracticeStore(s => s.verdict);
  const error = usePracticeStore(s => s.error);
  const reported = useRef<PracticeVerdict | null>(null);

  useEffect(() => {
    if (!ownTarget || status !== 'done' || !verdict) return;
    if (reported.current === verdict) return;
    reported.current = verdict;
    onVerdict?.(verdict);
  }, [ownTarget, status, verdict, onVerdict]);

  // Leaving the screen, or moving to another question, stops listening.
  useEffect(
    () => () => {
      void stopPractice();
    },
    [target],
  );

  const start = () => void startPractice(target);
  const active =
    ownTarget &&
    (status === 'downloading' ||
      status === 'loading' ||
      status === 'listening' ||
      status === 'paused');

  if (ownTarget && status === 'done' && verdict) {
    return (
      <View style={{gap: 8}}>
        <Text style={styles.strong}>
          {verdictText
            ? verdictText(verdict)
            : t(VERDICT_KEYS[verdict.outcome])}
        </Text>
        <HifzButton
          kind="secondary"
          label={t('common:actions.tryAgain')}
          onPress={start}
        />
      </View>
    );
  }
  if (ownTarget && status === 'error') {
    return (
      <View style={{gap: 8}}>
        <Text style={styles.body}>{t(ERROR_KEYS[error?.code ?? 'other'])}</Text>
        <HifzButton label={t('common:actions.tryAgain')} onPress={start} />
      </View>
    );
  }
  if (active) {
    return (
      <View style={{gap: 8, alignItems: 'center'}}>
        <ActivityIndicator color={theme.colors.text} />
        <Text style={styles.body}>
          {status === 'downloading'
            ? t('sheets:whichAyah.downloading', {
                percent: localizeDigits(Math.round(progress * 100)),
              })
            : status === 'paused'
              ? t('sheets:whichAyah.paused')
              : status === 'listening'
                ? t('sheets:whichAyah.listening')
                : t('sheets:whichAyah.loading')}
        </Text>
        <HifzButton
          kind="secondary"
          label={t('home:hifz.stopListening')}
          onPress={() => void finishPractice()}
        />
      </View>
    );
  }
  return <HifzButton label={t('home:hifz.startReciting')} onPress={start} />;
}
