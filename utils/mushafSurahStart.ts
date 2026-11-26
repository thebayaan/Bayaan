// @ai-generated
// Qariah: a surah that starts below the top of its page.
//
// Page 603 holds Al-Kafirun, An-Nasr and Al-Masad. A reader sent to Al-Masad
// opens page 603, so the first verse on screen is 109:1, and the reader takes
// it for a different surah. When the surah does not open its page, the reader
// starts at the surah's first verse (the List views), flashes it, and Play
// starts there. A surah that opens its page keeps the page behaviour.
import {SURAHS} from '@/data/surahData';

/** The page lookups this module needs (DigitalKhattDataService has them). */
export type SurahPageLookup = {
  getSurahStartPages(): Record<number, number>;
  getPageForVerse(verseKey: string): number | undefined;
};

/**
 * True when surah `surahId` starts on the page where the surah before it
 * ends, so the page opens with another surah.
 */
export function startsMidPage(surahId: number, dk: SurahPageLookup): boolean {
  if (!Number.isInteger(surahId) || surahId <= 1 || surahId > 114) {
    return false;
  }
  const startPage = dk.getSurahStartPages()[surahId];
  if (!startPage) return false;
  const previous = SURAHS[surahId - 2];
  const lastPage = dk.getPageForVerse(
    `${previous.id}:${previous.verses_count}`,
  );
  if (lastPage !== undefined) return lastPage === startPage;
  // No verse index for the previous surah: the start page decides.
  return dk.getSurahStartPages()[previous.id] === startPage;
}

/** The first verse of a surah that starts mid-page, else undefined. */
export function midPageSurahStartKey(
  surahId: number,
  dk: SurahPageLookup,
): string | undefined {
  return startsMidPage(surahId, dk) ? `${surahId}:1` : undefined;
}

// The surah the open reader was sent to, while it shows that surah's page.
// The Mushaf screen sets it; Play and the player options read it when they
// are pressed (no render depends on it).
let askedStart: {page: number; verseKey: string} | null = null;

export function setAskedSurahStart(
  value: {page: number; verseKey: string} | null,
): void {
  askedStart = value;
}

/** The verse that Play starts at on `page`, when the reader asked for one. */
export function askedSurahStartFor(page: number): string | undefined {
  return askedStart && askedStart.page === page
    ? askedStart.verseKey
    : undefined;
}
