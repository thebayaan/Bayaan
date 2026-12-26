// @ai-generated
import {getCalendars} from 'expo-localization';
import {currentLanguage} from '@/i18n';
import {getIntlLocale} from '@/i18n/languages';
import {dateForMinutes} from './reminderPlan';

/** The phone's clock setting, so times read the way the status bar does. */
export function uses24HourClock(): boolean {
  try {
    return getCalendars()[0]?.uses24hourClock ?? false;
  } catch {
    return false;
  }
}

/** A reminder time in the app language: "8:00 PM", "20:00", "٨:٠٠ م". */
export function formatReminderTime(minutes: number): string {
  return dateForMinutes(minutes).toLocaleTimeString(
    getIntlLocale(currentLanguage),
    {hour: 'numeric', minute: '2-digit', hour12: !uses24HourClock()},
  );
}
