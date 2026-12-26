// @ai-generated
import type {ReminderPreferences} from '@/store/remindersStore';

export type ReminderKind = 'daily' | 'kahf';

export interface PlannedReminder {
  kind: ReminderKind;
  /** Stable per local day, so a re-plan replaces rather than duplicates. */
  identifier: string;
  date: Date;
}

/** Every identifier this app schedules starts with this. */
export const REMINDER_ID_PREFIX = 'bayaan-reminder:';

/**
 * Days of daily reminders scheduled ahead. They are one-off notifications,
 * not a repeating one, so a day already read can be left out. iOS keeps at
 * most 64 pending notifications per app: 30 daily and 5 Fridays fit.
 * Re-planned every time the app opens or goes to the background, so the
 * window only runs out after a month without opening the app.
 */
export const DAILY_DAYS_AHEAD = 30;
export const FRIDAYS_AHEAD = 5;
const FRIDAY = 5;

function atMinutes(day: Date, minutes: number): Date {
  return new Date(
    day.getFullYear(),
    day.getMonth(),
    day.getDate(),
    Math.floor(minutes / 60),
    minutes % 60,
  );
}

function addDays(day: Date, days: number): Date {
  return new Date(day.getFullYear(), day.getMonth(), day.getDate() + days);
}

function dayStamp(day: Date): string {
  const month = String(day.getMonth() + 1).padStart(2, '0');
  const date = String(day.getDate()).padStart(2, '0');
  return `${day.getFullYear()}-${month}-${date}`;
}

/**
 * The reminders to have scheduled from `now`, in local time.
 *
 * `readToday`: the person has already read or listened today, so today's
 * daily reminder is left out. The Friday reminder is about one surah, so it
 * stays.
 */
export function planReminders(
  preferences: ReminderPreferences,
  now: Date,
  readToday: boolean,
): PlannedReminder[] {
  const planned: PlannedReminder[] = [];
  const today = addDays(now, 0);
  if (preferences.dailyEnabled) {
    for (let offset = 0; offset < DAILY_DAYS_AHEAD; offset++) {
      if (offset === 0 && readToday) continue;
      const day = addDays(today, offset);
      const date = atMinutes(day, preferences.dailyMinutes);
      if (date <= now) continue;
      planned.push({
        kind: 'daily',
        identifier: `${REMINDER_ID_PREFIX}daily:${dayStamp(day)}`,
        date,
      });
    }
  }
  if (preferences.kahfEnabled) {
    const untilFriday = (FRIDAY - today.getDay() + 7) % 7;
    let fridays = 0;
    // One week more than needed, for a Friday whose time has passed today.
    for (
      let week = 0;
      fridays < FRIDAYS_AHEAD && week <= FRIDAYS_AHEAD;
      week++
    ) {
      const day = addDays(today, untilFriday + week * 7);
      const date = atMinutes(day, preferences.kahfMinutes);
      if (date <= now) continue;
      planned.push({
        kind: 'kahf',
        identifier: `${REMINDER_ID_PREFIX}kahf:${dayStamp(day)}`,
        date,
      });
      fridays++;
    }
  }
  return planned;
}

export function isReminderKind(value: unknown): value is ReminderKind {
  return value === 'daily' || value === 'kahf';
}

/** "20:00" style, for comparing and for tests. */
export function formatMinutes(minutes: number): string {
  return `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(
    minutes % 60,
  ).padStart(2, '0')}`;
}

/** A Date today at `minutes`, for time pickers. */
export function dateForMinutes(minutes: number, base = new Date()): Date {
  return atMinutes(base, minutes);
}

export function minutesOfDate(date: Date): number {
  return date.getHours() * 60 + date.getMinutes();
}
