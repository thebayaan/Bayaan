// @ai-generated
import {DAY_MS, dayNumber, startOfDay} from './days';
import type {PageState} from './types';

// Spaced repetition from what the reader actually recited. A take from memory
// with nothing to check on a page (no shown flags, no peeks, no marked words)
// is clean. Each clean take on a new day doubles the interval: 1, 2, 4, 8, 16,
// 30 days. A take with anything to check resets it to 1. Self-ratings play no
// part.

export const MAX_INTERVAL_DAYS = 30;
/** Three clean days in a row (1, 2, 4) hold a page. */
export const STRONG_INTERVAL_DAYS = 4;

/** One take from memory that touched a page. */
export interface PageTake {
  at: number;
  clean: boolean;
}

export function pageStrength(
  takes: readonly PageTake[],
  now: number,
): PageState {
  if (takes.length === 0) {
    return {level: 'unseen', dueAt: 0, lastAt: null, intervalDays: 0};
  }
  const sorted = [...takes].sort((a, b) => a.at - b.at);
  let interval = 0;
  let lastCleanDay: number | null = null;
  for (const take of sorted) {
    const day = dayNumber(take.at);
    if (!take.clean) {
      interval = 1;
      // A clean take later the same day does not double straight away.
      lastCleanDay = day;
      continue;
    }
    if (lastCleanDay === day) continue;
    interval = interval === 0 ? 1 : Math.min(interval * 2, MAX_INTERVAL_DAYS);
    lastCleanDay = day;
  }
  const last = sorted[sorted.length - 1];
  const dueAt = startOfDay(last.at) + interval * DAY_MS;
  const overdueBy = now - dueAt;
  const level = !last.clean
    ? 'weak'
    : overdueBy > interval * DAY_MS
      ? 'weak'
      : interval >= STRONG_INTERVAL_DAYS
        ? 'strong'
        : 'fair';
  return {level, dueAt, lastAt: last.at, intervalDays: interval};
}
