// @ai-generated
import {useCallback, useMemo, useState} from 'react';
import {useFocusEffect} from 'expo-router';
import {pageStates} from '@/services/hifz/pageProgress';
import {todayPlan, type TodayPlan} from '@/services/hifz/plan';
import {quranIndex} from '@/services/hifz/quranIndex';
import {ayatToday, streakDays} from '@/services/hifz/streak';
import type {PageState} from '@/services/hifz/types';
import {recitationLogDatabase} from '@/services/recitation/RecitationLogDatabase';
import type {TakeRecord} from '@/services/recitation/take';
import {useHifzStore} from '@/store/hifzStore';

/** Takes older than this no longer shape the plan (the interval caps at 30 days). */
const LOG_WINDOW_MS = 400 * 24 * 60 * 60 * 1000;

export interface HifzOverview {
  loading: boolean;
  states: ReadonlyMap<number, PageState>;
  plan: TodayPlan;
  ayatToday: number;
  streak: number;
}

const EMPTY_PLAN: TodayPlan = {sabaq: null, sabqi: [], manzil: []};

/**
 * Page states, today's plan, today's ayat and the streak, from the
 * recitation log. Reads the log again each time the screen comes into view.
 */
export function useHifzOverview(): HifzOverview {
  const profile = useHifzStore(s => s.profile);
  const [log, setLog] = useState<{
    takes: readonly TakeRecord[];
    dismissed: ReadonlySet<string>;
    at: number;
  } | null>(null);

  useFocusEffect(
    useCallback(() => {
      let cancelled = false;
      const now = Date.now();
      Promise.all([
        recitationLogDatabase.takesSince(now - LOG_WINDOW_MS),
        recitationLogDatabase.dismissedKeys(),
      ])
        .then(([takes, dismissed]) => {
          if (!cancelled) setLog({takes, dismissed, at: now});
        })
        .catch(error => {
          console.warn('[hifz] could not read the recitation log', error);
          if (!cancelled) setLog({takes: [], dismissed: new Set(), at: now});
        });
      return () => {
        cancelled = true;
      };
    }, []),
  );

  return useMemo(() => {
    if (!log) {
      return {
        loading: true,
        states: new Map(),
        plan: EMPTY_PLAN,
        ayatToday: 0,
        streak: 0,
      };
    }
    const index = quranIndex();
    const states = pageStates(log.takes, index, log.dismissed, log.at);
    const activity = log.takes.map(take => ({
      at: take.startedAt,
      ayat: take.ayat.length,
    }));
    return {
      loading: false,
      states,
      plan: todayPlan(profile, states, index, log.at),
      ayatToday: ayatToday(activity, log.at),
      streak: streakDays(activity, log.at),
    };
  }, [log, profile]);
}
