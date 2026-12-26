// @ai-generated
// Ayah of the day: which ayah a date gets. The list is the one the widgets
// use (data/widgets/ayah-of-the-day.json, which their ayat.json is built
// from), picked with their day math, so Home and the widgets show the same
// ayah. The backend's Bayaan Now feed (bayaan-backend, GET /v1/bayaan-now)
// carries the same shape as ayah_of_the_day: when the app reads it, only
// dailyAyahSource changes, and Home keeps asking useAyahOfTheDay.
import {ayahOfTheDayIndex} from '@/modules/bayaan-widgets/src/dayMath';

export interface DailyAyah {
  /** "surah:ayah", such as "18:10". */
  verseKey: string;
  surahId: number;
  ayah: number;
}

/** The backend's ayah_of_the_day: ordered verse keys, and dates pinned to a key. */
export interface DailyAyahSource {
  keys: readonly string[];
  pinned?: readonly {date: string; key: string}[];
}

const BUNDLED: DailyAyahSource = {
  keys: require('@/data/widgets/ayah-of-the-day.json'),
};

/** Where the pick comes from: for now the list that ships with the app. */
export function dailyAyahSource(): DailyAyahSource {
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

/** A local date as "YYYY-MM-DD", the way the feed pins one. */
function localDateKey(date: Date): string {
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `${date.getFullYear()}-${month}-${day}`;
}

/** The ayah a local date gets: a pinned one, else the widgets' pick. */
export function pickDailyAyah(
  date: Date,
  source: DailyAyahSource = dailyAyahSource(),
): DailyAyah | null {
  const today = localDateKey(date);
  const pinned = source.pinned?.find(pin => pin.date === today);
  if (pinned) {
    const ayah = parseVerseKey(pinned.key);
    if (ayah) return ayah;
  }
  const index = ayahOfTheDayIndex(date, source.keys.length);
  return index < 0 ? null : parseVerseKey(source.keys[index]);
}
