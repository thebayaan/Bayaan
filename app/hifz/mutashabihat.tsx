// @ai-generated
import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {ActivityIndicator, Text, View} from 'react-native';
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
  MIN_PAIR_SCORE,
  drillCounts,
  drillHeld,
  drillOrder,
  lookAlikePairs,
  type SimilarEntry,
} from '@/services/hifz/mutashabihat';
import {qulDataService} from '@/services/mushaf/QulDataService';
import type {
  PracticeTarget,
  PracticeVerdict,
} from '@/services/recitation/practice/types';
import {useHifzStore} from '@/store/hifzStore';

// Look-alike ayat (mutashabihat): see the ayah before one of a pair, then
// recite it from memory without sliding into its twin. Pairs come from the
// app's own similar-ayat data, kept when both ayat are memorised.

export default function HifzTrainerScreen(): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const {t} = useTranslation(['home', 'sheets']);
  const profile = useHifzStore(s => s.profile);
  const drills = useHifzStore(s => s.drills);
  const record = useHifzStore(s => s.recordDrill);
  const [entries, setEntries] = useState<SimilarEntry[] | null>(null);
  const [currentId, setCurrentId] = useState<string | null>(null);
  const [verdict, setVerdict] = useState<boolean | null>(null);

  useEffect(() => {
    let cancelled = false;
    qulDataService
      .initialize()
      .then(() => qulDataService.getAllSimilarAyahs(MIN_PAIR_SCORE))
      .then(rows => {
        if (!cancelled) setEntries(rows);
      })
      .catch(error => {
        console.warn('[hifz] could not read the similar ayat', error);
        if (!cancelled) setEntries([]);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  const pairs = useMemo(
    () => (entries ? lookAlikePairs(entries, profile) : []),
    [entries, profile],
  );
  const pair = useMemo(() => {
    const found = currentId ? pairs.find(p => p.id === currentId) : undefined;
    return found ?? drillOrder(pairs, drills)[0] ?? null;
    // The order changes with each result; the pair on screen does not.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pairs, currentId]);

  // Alternate which ayah of the pair is drilled.
  const drill = useMemo(() => {
    if (!pair) return null;
    const r = drills[pair.id];
    const flip = r ? (r.held + r.missed) % 2 === 1 : false;
    const target = flip ? pair.b : pair.a;
    const other = flip ? pair.a : pair.b;
    const [surah, ayah] = target.split(':').map(Number);
    const practice: PracticeTarget = {
      expected: {surah, ayah, ayahEnd: ayah},
      mode: 'correction',
    };
    return {target, other, surah, ayah, practice};
    // A new drill only when the pair changes, not after its own result.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pair]);

  const onVerdict = useCallback(
    (v: PracticeVerdict) => {
      if (!drill || !pair || !drillCounts(v)) return;
      const held = drillHeld(drill.target, drill.other, v);
      record(pair.id, held, Date.now());
      setVerdict(held);
    },
    [drill, pair, record],
  );

  const nextPair = () => {
    const order = drillOrder(pairs, useHifzStore.getState().drills);
    const nextOne = order.find(p => p.id !== pair?.id) ?? order[0];
    setVerdict(null);
    setCurrentId(nextOne?.id ?? null);
  };

  if (entries === null) {
    return (
      <HifzPage>
        <ActivityIndicator color={theme.colors.text} />
      </HifzPage>
    );
  }
  if (!pair || !drill) {
    return (
      <HifzPage>
        <HifzCard>
          <Text style={styles.body}>{t('hifz.trainer.empty')}</Text>
        </HifzCard>
      </HifzPage>
    );
  }

  const before = drill.ayah > 1 ? `${drill.surah}:${drill.ayah - 1}` : null;
  return (
    <HifzPage>
      <Text style={styles.body}>{t('hifz.trainer.intro')}</Text>
      <HifzCard>
        <Text style={styles.strong}>
          {before
            ? t('hifz.trainer.recite', {ref: verseLabel(drill.target)})
            : t('hifz.trainer.reciteOpening', {
                surah: surahName(drill.surah),
              })}
        </Text>
        {before ? (
          <>
            <Text style={styles.rowValue}>{t('hifz.trainer.comesAfter')}</Text>
            <HifzVerse verseKey={before} />
          </>
        ) : null}
        <PracticePanel
          target={drill.practice}
          onVerdict={onVerdict}
          verdictText={v => {
            if (!drillCounts(v)) {
              return v.outcome === 'nothing'
                ? t('sheets:practice.verdict.nothing')
                : t('sheets:whichAyah.stopped');
            }
            return drillHeld(drill.target, drill.other, v)
              ? t('hifz.trainer.held')
              : t('hifz.trainer.slipped');
          }}
        />
      </HifzCard>
      {verdict !== null ? (
        <HifzCard title={t('hifz.trainer.compare')}>
          {[drill.target, drill.other].map(key => (
            <View key={key} style={{gap: 4}}>
              <Text style={styles.rowValue}>{verseLabel(key)}</Text>
              <HifzVerse verseKey={key} />
            </View>
          ))}
        </HifzCard>
      ) : null}
      <HifzButton
        kind={verdict === null ? 'secondary' : 'primary'}
        label={t('hifz.trainer.next')}
        onPress={nextPair}
      />
      <Text style={styles.footnote}>{t('hifz.teacherNote')}</Text>
    </HifzPage>
  );
}
