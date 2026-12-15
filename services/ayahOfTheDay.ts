// @ai-generated
// Ayah of the day: which ayah a date gets. The list is the one the widgets
// use (data/widgets/ayah-of-the-day.json, which their ayat.json is built
// from), picked with their day math, so Home and the widgets show the same
// ayah. When the backend serves the list (bayaan-backend, beside Bayaan
// Now), only dailyAyahList changes; Home keeps asking useAyahOfTheDay.
import {ayahOfTheDayIndex} from '@/modules/bayaan-widgets/src/dayMath';

export interface DailyAyah {
  /** "surah:ayah", such as "18:10". */
  verseKey: string;
  surahId: number;
  ayah: number;
}

const BUNDLED: readonly string[] = require('@/data/widgets/ayah-of-the-day.json');

/** The list the pick comes from: for now the one that ships with the app. */
export function dailyAyahList(): readonly string[] {
  return BUNDLED;
}

/** "18:10" as a surah and an ayah; null for anything else. */
export function parseVerseKey(key: string | undefined): DailyAyah | null {
  const match = /^(\d{1,3}):(\d{1,3})$/.exec(key ?? '');
  if (!match) return null;
  const surahId = Number(match[1]);
  const ayah = Number(match[2]);
  if (surahId < 1 || surahId > 114 || ayah < 1) return null;
  return {verseKey: `${surahId}:${ayah}`, surahId, ayah};
}

/** The ayah a list gives a local date, as the widgets pick it. */
export function pickDailyAyah(
  date: Date,
  list: readonly string[] = dailyAyahList(),
): DailyAyah | null {
  const index = ayahOfTheDayIndex(date, list.length);
  return index < 0 ? null : parseVerseKey(list[index]);
}
