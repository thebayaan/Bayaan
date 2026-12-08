// @ai-generated
import {dayNumber} from './days';

// A quiet, private streak: days with at least one recited ayah, with one
// grace day in any seven. No leaderboards, no lost-streak alarms.

export interface DayActivity {
  at: number;
  ayat: number;
}

/** Ayat recited on the day of `now`. */
export function ayatToday(takes: readonly DayActivity[], now: number): number {
  const today = dayNumber(now);
  return takes
    .filter(t => dayNumber(t.at) === today)
    .reduce((sum, t) => sum + t.ayat, 0);
}

/**
 * Days in the current run, today included if it has a take. One missed day
 * in a seven-day window is forgiven; two end the run. Today without a take
 * yet does not end it.
 */
export function streakDays(takes: readonly DayActivity[], now: number): number {
  const active = new Set(
    takes.filter(t => t.ayat > 0).map(t => dayNumber(t.at)),
  );
  if (active.size === 0) return 0;
  const today = dayNumber(now);
  let day = active.has(today) ? today : today - 1;
  let count = 0;
  const misses: number[] = [];
  for (;;) {
    if (active.has(day)) {
      count += 1;
    } else {
      // A miss within 7 days of another miss ends the run.
      if (misses.some(m => m - day < 7)) break;
      misses.push(day);
      // A run cannot start with forgiven days and nothing before them.
      if (![...active].some(d => d < day)) break;
    }
    day -= 1;
  }
  return count;
}
