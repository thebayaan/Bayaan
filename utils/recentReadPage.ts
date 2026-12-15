// @ai-generated
/**
 * The page a Recent reads entry names in a page edition. An entry keeps the
 * edition its page numbers (RecentRead.edition; none for a Madani page). In
 * the other edition its page is converted without an anchor, by the page that
 * holds most of its words (convertPage), so it can name a page one off from
 * the one last shown there.
 *
 * Not an export of the settings store, which uses it: test files that mock
 * '@/store/mushafSettingsStore' with a factory would drop it.
 */
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {convertPage} from '@/services/mushaf/pageEditions';
import type {RecentRead} from '@/store/mushafSettingsStore';

/** The page of `edition` that `read` names: its own page when it is of that
 *  edition (nothing is converted), else its page converted. */
export function recentReadPageIn(
  read: Pick<RecentRead, 'page' | 'edition'>,
  edition: PageEdition,
): number {
  const from = read.edition ?? 'madani';
  return from === edition
    ? read.page
    : convertPage(read.page, from, edition).page;
}
