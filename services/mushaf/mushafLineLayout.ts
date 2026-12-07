// @ai-generated
/**
 * The line layouts a DigitalKhatt page is set on. All have the same 604
 * pages, each beginning and ending on the same word, so a verse's page and a
 * surah's first page are the same in all; what differs is where the lines of
 * a page break (scripts/rewayah/gen-mushaf-tables-1441.mjs checks this for
 * the 1441H lines).
 *
 *  - '1421': the 1421H print's lines (mushafTables.generated.ts), for every
 *    font but Madani 1421 and Madani 1441, Mushaf 1440's DigitalKhatt side
 *    included: its word map (qcfDkWordMap.ts) maps these lines onto the
 *    print's.
 *  - '1421r': the same lines with the breaks of the reference pages of Madani
 *    1421 where they differ (MADANI_1421_LINE_MOVES below: one word on page
 *    254), for Madani 1421.
 *  - '1441': the 1441H print's lines (mushafTables1441.generated.ts), the
 *    lines Mushaf 1440 draws, for Madani 1441.
 *
 * A module of its own that imports nothing at run time, so the data service
 * follows the font wherever a test stands in for the settings store or the
 * tables.
 */
import type {MushafRenderer} from '@/store/mushafSettingsStore';

export type MushafLineLayout = '1421' | '1421r' | '1441';

/** Every line layout. */
export const MUSHAF_LINE_LAYOUTS: readonly MushafLineLayout[] = [
  '1421',
  '1421r',
  '1441',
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
 * commas): names the
 * '1421r' lines in the data identity keys. mushafLineLayout.test.ts checks it.
 */
export const MADANI_1421_LINES_SHA8 = 'b9ea832a';

/** The line layout the pages of `renderer` are set on. */
export function lineLayoutForRenderer(
  renderer: MushafRenderer | undefined,
): MushafLineLayout {
  if (renderer === 'dk_1441') return '1441';
  return renderer === 'dk_v2' ? '1421r' : '1421';
}
