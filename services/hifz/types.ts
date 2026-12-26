import {PAGE_COUNT as EDITION_PAGE_COUNT} from '@/services/mushaf/mushafLineLayout';

// @ai-generated
// The hifz coach's own facts: what the reader has memorised and how much they
// revise a day. Everything else (page strength, the plan, quizzes) is worked
// out from these and the recitation log.

export interface AyahRef {
  surah: number;
  ayah: number;
}

export interface HifzProfile {
  /** Whole surahs held from memory, in any order. */
  memorizedSurahs: readonly number[];
  /**
   * Where new memorisation stands: the next ayah to learn. Ayat before it in
   * its surah count as memorised. Null when the reader is only revising.
   */
  sabaq: AyahRef | null;
  /** New ayat a day (sabaq). */
  newAyatPerDay: number;
  /** Older pages revised a day (manzil). */
  manzilPagesPerDay: number;
  /** Ayat recited a day, the quiet daily goal. */
  dailyGoalAyat: number;
}

export const DEFAULT_HIFZ_PROFILE: HifzProfile = {
  memorizedSurahs: [],
  sabaq: null,
  newAyatPerDay: 5,
  manzilPagesPerDay: 5,
  dailyGoalAyat: 20,
};

/** How well a page is held, from the log. */
export type PageLevel = 'unseen' | 'weak' | 'fair' | 'strong';

export interface PageState {
  level: PageLevel;
  /** When the page is next due for revision (ms); 0 when never recited. */
  dueAt: number;
  /** The last take from memory that touched it, or null. */
  lastAt: number | null;
  /** Days between revisions the page has earned. */
  intervalDays: number;
}

/** The Quran facts the pure planners need, injected so they stay pure. */
export interface QuranIndex {
  /** Ayat in a surah. */
  ayahCount: (surah: number) => number;
  /** The mushaf page of an ayah (1 to 604), or undefined if unknown. */
  pageOf: (surah: number, ayah: number) => number | undefined;
  /** The ayat on a page, in order. */
  ayatOn: (page: number) => readonly AyahRef[];
}

export const PAGE_COUNT = EDITION_PAGE_COUNT.madani;

export function isMemorizedAyah(profile: HifzProfile, ref: AyahRef): boolean {
  if (profile.memorizedSurahs.includes(ref.surah)) return true;
  const sabaq = profile.sabaq;
  return !!sabaq && sabaq.surah === ref.surah && ref.ayah < sabaq.ayah;
}

/** A page counts as memorised when every ayah on it is. */
export function isMemorizedPage(
  profile: HifzProfile,
  page: number,
  index: QuranIndex,
): boolean {
  const ayat = index.ayatOn(page);
  return ayat.length > 0 && ayat.every(a => isMemorizedAyah(profile, a));
}

/** Every memorised page, in mushaf order. */
export function memorizedPages(
  profile: HifzProfile,
  index: QuranIndex,
): number[] {
  const pages: number[] = [];
  for (let p = 1; p <= PAGE_COUNT; p++) {
    if (isMemorizedPage(profile, p, index)) pages.push(p);
  }
  return pages;
}
