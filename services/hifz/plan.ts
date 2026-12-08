// @ai-generated
import {DAY_MS, startOfDay} from './days';
import {
  memorizedPages,
  type HifzProfile,
  type PageState,
  type QuranIndex,
} from './types';

// Today's revision in the traditional three parts. Sabaq: the new lesson.
// Sabqi: the pages just before it, still settling. Manzil: older memorised
// pages, the most overdue first. Pure: the log arrives as page states.

/** Pages before the sabaq kept in sabqi. */
export const SABQI_PAGES = 5;

export interface SabaqLesson {
  surah: number;
  ayah: number;
  ayahEnd: number;
  page: number | null;
}

export interface TodayPlan {
  sabaq: SabaqLesson | null;
  sabqi: number[];
  manzil: number[];
}

export function sabaqLesson(
  profile: HifzProfile,
  index: QuranIndex,
): SabaqLesson | null {
  const point = profile.sabaq;
  if (!point) return null;
  const count = index.ayahCount(point.surah);
  if (count === 0 || point.ayah > count) return null;
  const ayahEnd = Math.min(
    point.ayah + Math.max(1, profile.newAyatPerDay) - 1,
    count,
  );
  return {
    surah: point.surah,
    ayah: point.ayah,
    ayahEnd,
    page: index.pageOf(point.surah, point.ayah) ?? null,
  };
}

export function todayPlan(
  profile: HifzProfile,
  states: ReadonlyMap<number, PageState>,
  index: QuranIndex,
  now: number,
): TodayPlan {
  const sabaq = sabaqLesson(profile, index);
  const memorized = memorizedPages(profile, index);
  const sabqi =
    sabaq?.page != null
      ? memorized.filter(p => p < sabaq.page!).slice(-SABQI_PAGES)
      : [];
  const taken = new Set<number>(sabqi);
  if (sabaq?.page != null) taken.add(sabaq.page);
  const endOfToday = startOfDay(now) + DAY_MS;
  const manzil = memorized
    .filter(p => !taken.has(p))
    .map(p => ({page: p, dueAt: states.get(p)?.dueAt ?? 0}))
    .filter(p => p.dueAt < endOfToday)
    .sort((a, b) => a.dueAt - b.dueAt || a.page - b.page)
    .slice(0, Math.max(0, profile.manzilPagesPerDay))
    .map(p => p.page)
    .sort((a, b) => a - b);
  return {sabaq, sabqi, manzil};
}
