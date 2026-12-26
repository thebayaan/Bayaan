// @ai-generated
/**
 * The line layouts a DigitalKhatt page is set on, and how their pages are
 * numbered. There are four line layouts:
 *
 *  - '1421': the 1421H print's lines (mushafTables.generated.ts), for every
 *    font but Madani 1421, Madani 1441 and IndoPak with Hafs; Mushaf 1440's
 *    DigitalKhatt side included: its word map (qcfDkWordMap.ts) maps these
 *    lines onto the print's.
 *  - '1421r': the same lines with the breaks of the reference pages of Madani
 *    1421 where they differ (MADANI_1421_LINE_MOVES below: one word on page
 *    254), for Madani 1421.
 *  - '1441': the 1441H print's lines (mushafTables1441.generated.ts), the
 *    lines Mushaf 1440 draws, for Madani 1441.
 *  - 'indopak': IndoPak's own pages (mushafTablesIndoPak.generated.ts), for
 *    the IndoPak font with Hafs.
 *
 * There are two page editions. 'madani' numbers 604 pages: the 1421H and
 * 1441H prints begin and end every page on the same word, so a verse's page
 * and a surah's first page are the same on both; what differs is where the
 * lines of a page break (scripts/rewayah/gen-mushaf-tables-1441.mjs checks
 * this). 'indopak' numbers IndoPak's own 610 pages.
 *
 * lineLayoutFor gives the IndoPak font with Hafs IndoPak's own pages while
 * INDOPAK_OWN_PAGES is true, as it is; set to false, it gives it the 1421H
 * lines again.
 *
 * A module of its own that imports nothing at run time, so the data service
 * follows the font wherever a test stands in for the settings store or the
 * tables.
 */
import type {RewayahId} from '@/services/rewayah/RewayahIdentity';
import type {MushafRenderer} from '@/store/mushafSettingsStore';

export type MushafLineLayout = '1421' | '1421r' | '1441' | 'indopak';

/** Every line layout. */
export const MUSHAF_LINE_LAYOUTS: readonly MushafLineLayout[] = [
  '1421',
  '1421r',
  '1441',
  'indopak',
];

/**
 * Where the reference pages of Madani 1421 break a line otherwise than the
 * 1421H print: the last word of `line` of `page` starts the next line. On
 * page 254 the 1421H, the 1405H and the 1441H prints all end line 6 with
 * `بَعْدَ مَا` (13:37); the reference pages start line 7 with `مَا`.
 */
export const MADANI_1421_LINE_MOVES: readonly {page: number; line: number}[] = [
  {page: 254, line: 6},
];

/**
 * First eight hex digits of the sha256 of `${MUSHAF_TABLES_SHA256}+254:6`
 * (the 1421H tables and MADANI_1421_LINE_MOVES as page:line, joined by
 * commas): names the '1421r' lines in the data identity keys. mushafLineLayout.test.ts checks it.
 */
export const MADANI_1421_LINES_SHA8 = 'b9ea832a';

/** How the pages are numbered: 'madani' (604; the 1421H and 1441H prints put
 *  every verse and every surah on the same page) or 'indopak' (610). */
export type PageEdition = 'madani' | 'indopak';

export const EDITION_OF_LAYOUT: Readonly<
  Record<MushafLineLayout, PageEdition>
> = {'1421': 'madani', '1421r': 'madani', '1441': 'madani', indopak: 'indopak'};

export const PAGE_COUNT: Readonly<Record<PageEdition, number>> = {
  madani: 604,
  indopak: 610,
};

// IndoPak is set on its own 610 pages. false sets it on the 1421H lines
// again, as before; keep it for one release as the way back, then fold
// lineLayoutWithIndoPakPages into lineLayoutFor and drop the test mocks of it.
const INDOPAK_OWN_PAGES = true;

/** The line layout with IndoPak on its own pages: what lineLayoutFor gives
 *  while INDOPAK_OWN_PAGES is true. Tests of the 610 pages mock lineLayoutFor
 *  with it, so they keep the 610 pages whatever the flag. */
export function lineLayoutWithIndoPakPages(
  renderer: MushafRenderer | undefined,
  rewayah: RewayahId,
): MushafLineLayout {
  if (renderer === 'dk_1441') return '1441';
  if (renderer === 'dk_indopak' && rewayah === 'hafs') return 'indopak';
  // IndoPak with another rewayah is a commit the store follows by moving to
  // Madani 1421 (REWAYAH_FALLBACK_RENDERER): its lines from the commit on.
  if (renderer === 'dk_indopak') return '1421r';
  return renderer === 'dk_v2' ? '1421r' : '1421';
}

/** The lines the pages are set on under `renderer` while `rewayah` is the
 *  rewayah the data service has committed (DigitalKhattDataService.rewayah). */
export function lineLayoutFor(
  renderer: MushafRenderer | undefined,
  rewayah: RewayahId,
): MushafLineLayout {
  const layout = lineLayoutWithIndoPakPages(renderer, rewayah);
  return layout === 'indopak' && !INDOPAK_OWN_PAGES ? '1421' : layout;
}

/** The layouts a rewayah's pages can be set on: IndoPak's are Hafs only. */
export function lineLayoutsOf(rewayah: RewayahId): readonly MushafLineLayout[] {
  return rewayah === 'hafs'
    ? MUSHAF_LINE_LAYOUTS
    : MUSHAF_LINE_LAYOUTS.filter(l => l !== 'indopak');
}
