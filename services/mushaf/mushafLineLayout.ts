// @ai-generated
/**
 * The line layouts a DigitalKhatt page is set on. Both have the same 604
 * pages, each beginning and ending on the same word, so a verse's page and a
 * surah's first page are the same in both; what differs is where the lines of
 * a page break (scripts/rewayah/gen-mushaf-tables-1441.mjs checks this).
 *
 *  - '1421': the 1421H print's lines (mushafTables.generated.ts), for every
 *    font but Madani 1441, Mushaf 1440's DigitalKhatt side included: its word
 *    map (qcfDkWordMap.ts) maps these lines onto the print's.
 *  - '1441': the 1441H print's lines (mushafTables1441.generated.ts), the
 *    lines Mushaf 1440 draws, for Madani 1441.
 *
 * A module of its own that imports nothing at run time, so the data service
 * follows the font wherever a test stands in for the settings store or the
 * tables.
 */
import type {MushafRenderer} from '@/store/mushafSettingsStore';

export type MushafLineLayout = '1421' | '1441';

/** Every line layout. */
export const MUSHAF_LINE_LAYOUTS: readonly MushafLineLayout[] = [
  '1421',
  '1441',
];

/** The line layout the pages of `renderer` are set on. */
export function lineLayoutForRenderer(
  renderer: MushafRenderer | undefined,
): MushafLineLayout {
  return renderer === 'dk_1441' ? '1441' : '1421';
}
