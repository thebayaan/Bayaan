// @ai-generated
/**
 * Shared constants across every search surface (search-guidelines §2.2, §3.1).
 */

/** Debounce for async search work (Quran text, roots, themes). */
export const SEARCH_DEBOUNCE_MS = 250;

/** Maximum saved recent searches per surface. */
export const MAX_RECENTS = 10;

import {PAGE_COUNT} from '@/services/mushaf/mushafLineLayout';

/** Total pages in the standard Madani (15-line) Mushaf. */
export const MUSHAF_PAGE_COUNT = PAGE_COUNT.madani;

/** Standard Madani mushaf start page for each of the 30 juz (1-indexed). */
export const JUZ_START_PAGES: readonly number[] = [
  1, 22, 42, 62, 82, 102, 121, 142, 162, 182, 201, 222, 242, 262, 282, 302, 322,
  342, 362, 382, 402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
];

/** Returns the 1-based juz (1–30) that contains `page` (1–604). */
export function juzForPage(page: number): number {
  for (let i = JUZ_START_PAGES.length - 1; i >= 0; i--) {
    if (page >= JUZ_START_PAGES[i]) return i + 1;
  }
  return 1;
}
