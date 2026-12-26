// @ai-generated
import {localAggregationStore} from '@/services/analytics/LocalAggregationStore';
import type {DailySurahListening} from '@/services/car/snapshot/personalized';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useAccountListeningStore} from './accountListeningStore';
import {
  dayNumber,
  LISTENING_WINDOW_DAYS,
  listeningDaysAt,
  listeningDaysFromDaily,
  type ListeningDays,
} from './qfListeningDays';

/**
 * Play counts on this device: its own daily listening history (the MMKV
 * LocalAggregationStore, written as audio plays), joined with the signed-in
 * account's days from its other devices.
 */

function localDateKey(day: Date): string {
  const month = String(day.getMonth() + 1).padStart(2, '0');
  const date = String(day.getDate()).padStart(2, '0');
  return `${day.getFullYear()}-${month}-${date}`;
}

/** One day of history, or null when it is missing or unreadable. */
function readDailyAggregate(date: string): DailySurahListening | null {
  try {
    const aggregate = localAggregationStore.getDailyAggregate(date);
    if (!aggregate?.surahs || typeof aggregate.surahs !== 'object') return null;
    return {date: aggregate.date, surahs: aggregate.surahs};
  } catch {
    // A corrupt day must not stop every later read.
    return null;
  }
}

/** The window's days of on-device listening, newest first. */
export function recentDailyListening(now: Date): DailySurahListening[] {
  const days: DailySurahListening[] = [];
  for (let offset = 0; offset < LISTENING_WINDOW_DAYS; offset++) {
    const day = new Date(
      now.getFullYear(),
      now.getMonth(),
      now.getDate() - offset,
    );
    const aggregate = readDailyAggregate(localDateKey(day));
    if (aggregate) days.push(aggregate);
  }
  return days;
}

export function todayDayNumber(now: Date = new Date()): number {
  return dayNumber(localDateKey(now)) ?? 0;
}

/** This device's own listening days over the window ending `today`. */
export function readLocalListeningDays(today: number): ListeningDays {
  const now = new Date();
  return listeningDaysFromDaily(recentDailyListening(now), today);
}

/**
 * What "On repeat" counts: this device's days and the signed-in account's,
 * over the window ending today, so a document dated ahead can't push this
 * device's days out. Another account's days are never counted.
 */
export function listeningDaysForDisplay(now: Date): ListeningDays {
  const today = todayDayNumber(now);
  const auth = useBayaanAuthStore.getState();
  const shown = useAccountListeningStore.getState();
  const account =
    auth.status === 'authenticated' &&
    shown.accountId !== null &&
    shown.accountId === auth.profile?.accountId
      ? shown.days
      : null;
  return listeningDaysAt(
    today,
    listeningDaysFromDaily(recentDailyListening(now), today),
    ...(account ? [account] : []),
  );
}
