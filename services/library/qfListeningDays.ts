// @ai-generated
import type {
  DailySurahListening,
  SurahPlayCount,
} from '@/services/car/snapshot/personalized';

/**
 * Play counts as they sync across devices: the `progress/listening` App State
 * document. It must match the BFF allowlist in bayaan-backend
 * `src/routes/v1/qfLibraryDocuments.ts`.
 *
 * What the user sees is "On repeat" (CarPlay and Android Auto): how many of
 * the last 30 days each surah got at least a minute of listening. So the
 * document holds exactly that, one bit per surah per day:
 *
 *   {d: 20436, v: [[18, 5], [36, 1]]}
 *
 * `d` is the newest day the document covers, as a local day number (days
 * since 1970-01-01 of the device's calendar date). Bit i of a surah's mask
 * means it was listened to on day `d - i`, so a mask holds 30 days and is at
 * most 2^30 - 1. Surahs with no day in the window are left out, which caps
 * the document at 114 pairs, about 2 KB, whatever the listening history.
 *
 * Devices merge by union: a day counts once however many devices played the
 * surah that day, so nothing is double counted, a retried or repeated write
 * changes nothing, and no per-device deltas are needed. Days older than the
 * window fall off as the newest day moves on.
 */

export const LISTENING_WINDOW_DAYS = 30;
/** A surah counts as played on a day once it got this much listening. */
export const MIN_DAY_LISTEN_MS = 60_000;
const FULL_MASK = 2 ** LISTENING_WINDOW_DAYS - 1;
const MAX_DAY_NUMBER = 100_000;
const DAY_MS = 86_400_000;

export interface ListeningDays {
  /** The newest day covered, as a local day number. */
  d: number;
  /** Surah number to its 30-day mask; never holds a zero mask. */
  v: ReadonlyMap<number, number>;
}

export interface ListeningDaysValue {
  d: number;
  v: [number, number][];
}

/** The local day number of a `YYYY-MM-DD` date, or null when malformed. */
export function dayNumber(date: string): number | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date);
  if (!match) return null;
  const [year, month, day] = match.slice(1).map(Number);
  const time = Date.UTC(year, month - 1, day);
  const back = new Date(time);
  if (back.getUTCMonth() !== month - 1 || back.getUTCDate() !== day) {
    return null;
  }
  const number = time / DAY_MS;
  return number >= 0 && number <= MAX_DAY_NUMBER ? number : null;
}

/** Local midnight of a day number, as the car's `lastPlayed`. */
export function dayStart(day: number): number {
  const date = new Date(day * DAY_MS);
  return new Date(
    date.getUTCFullYear(),
    date.getUTCMonth(),
    date.getUTCDate(),
  ).getTime();
}

function isSurah(value: unknown): value is number {
  return Number.isInteger(value) && Number(value) >= 1 && Number(value) <= 114;
}

/** A mask moved `days` newer; days that leave the window drop off. */
function shift(mask: number, days: number): number {
  if (days >= LISTENING_WINDOW_DAYS) return 0;
  // Only the low 30 bits are kept, so the 32-bit shift loses nothing kept.
  return (mask << days) & FULL_MASK;
}

export function emptyListeningDays(d: number): ListeningDays {
  return {d, v: new Map()};
}

/** This device's own listening days, from its daily history, ending `today`. */
export function listeningDaysFromDaily(
  days: readonly DailySurahListening[],
  today: number,
): ListeningDays {
  const v = new Map<number, number>();
  for (const day of days) {
    const number = dayNumber(day.date);
    if (number === null) continue;
    const offset = today - number;
    if (offset < 0 || offset >= LISTENING_WINDOW_DAYS) continue;
    for (const [id, ms] of Object.entries(day.surahs ?? {})) {
      const surah = Number(id);
      if (!isSurah(surah) || !(ms >= MIN_DAY_LISTEN_MS)) continue;
      v.set(surah, (v.get(surah) ?? 0) | (1 << offset));
    }
  }
  return {d: today, v};
}

/** Every day either side has, over the window ending at the newer `d`. */
export function mergeListeningDays(
  left: ListeningDays,
  right: ListeningDays | null,
): ListeningDays {
  if (!right) return left;
  const d = Math.max(left.d, right.d);
  const v = new Map<number, number>();
  for (const side of [left, right]) {
    for (const [surah, mask] of side.v) {
      const moved = shift(mask, d - side.d);
      if (moved) v.set(surah, (v.get(surah) ?? 0) | moved);
    }
  }
  return {d, v};
}

/** Each listened day as an absolute `[surah, day number]` pair. */
function* listenedDays(days: ListeningDays): Generator<[number, number]> {
  for (const [surah, mask] of days.v) {
    for (let back = 0; back < LISTENING_WINDOW_DAYS; back++) {
      if (mask & (1 << back)) yield [surah, days.d - back];
    }
  }
}

/**
 * Every listened day of the sources that falls in the window ending at `d`.
 * Days are matched by their absolute day number, whatever each source's date.
 */
export function listeningDaysAt(
  d: number,
  ...sources: ListeningDays[]
): ListeningDays {
  const v = new Map<number, number>();
  for (const source of sources) {
    for (const [surah, day] of listenedDays(source)) {
      const back = d - day;
      if (back < 0 || back >= LISTENING_WINDOW_DAYS) continue;
      v.set(surah, (v.get(surah) ?? 0) | (1 << back));
    }
  }
  return {d, v};
}

/** Days `since` and later only (an account's share of device history). */
export function listeningDaysSince(
  days: ListeningDays,
  since: number,
): ListeningDays {
  const keep = days.d - since + 1;
  if (keep >= LISTENING_WINDOW_DAYS) return days;
  if (keep <= 0) return emptyListeningDays(days.d);
  const window = 2 ** keep - 1;
  const v = new Map<number, number>();
  for (const [surah, mask] of days.v) {
    if (mask & window) v.set(surah, mask & window);
  }
  return {d: days.d, v};
}

/**
 * The same absolute listened days, even when the documents were written on
 * different days.
 */
export function sameListeningDays(
  left: ListeningDays,
  right: ListeningDays | null,
): boolean {
  const key = ([surah, day]: [number, number]) => `${surah}:${day}`;
  const a = new Set([...listenedDays(left)].map(key));
  const b = new Set(right ? [...listenedDays(right)].map(key) : []);
  return a.size === b.size && [...a].every(item => b.has(item));
}

export function encodeListeningDays(days: ListeningDays): ListeningDaysValue {
  return {
    d: days.d,
    v: [...days.v].filter(([, mask]) => mask > 0).sort((a, b) => a[0] - b[0]),
  };
}

/** The days of a document value, or undefined when this version can't read it. */
export function decodeListeningDays(value: unknown): ListeningDays | undefined {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return undefined;
  }
  const record = value as Record<string, unknown>;
  const keys = Object.keys(record);
  if (keys.length !== 2 || !keys.includes('d') || !keys.includes('v')) {
    return undefined;
  }
  const {d, v} = record;
  if (
    !Number.isSafeInteger(d) ||
    (d as number) < 0 ||
    (d as number) > MAX_DAY_NUMBER ||
    !Array.isArray(v) ||
    v.length > 114
  ) {
    return undefined;
  }
  const masks = new Map<number, number>();
  for (const entry of v) {
    if (
      !Array.isArray(entry) ||
      entry.length !== 2 ||
      !isSurah(entry[0]) ||
      !Number.isSafeInteger(entry[1]) ||
      entry[1] < 1 ||
      entry[1] > FULL_MASK ||
      masks.has(entry[0])
    ) {
      return undefined;
    }
    masks.set(entry[0], entry[1]);
  }
  return {d: d as number, v: masks};
}

/** "On repeat" play counts: days played in the window, and the latest. */
export function playCountsFromListeningDays(
  days: ListeningDays,
): SurahPlayCount[] {
  const counts: SurahPlayCount[] = [];
  for (const [surah, mask] of days.v) {
    let count = 0;
    let newest = -1;
    for (let bit = 0; bit < LISTENING_WINDOW_DAYS; bit++) {
      if (!(mask & (1 << bit))) continue;
      count += 1;
      if (newest < 0) newest = bit;
    }
    if (count > 0) {
      counts.push({
        surahId: surah,
        count,
        lastPlayed: dayStart(days.d - newest),
      });
    }
  }
  return counts.sort((a, b) => a.surahId - b.surahId);
}
