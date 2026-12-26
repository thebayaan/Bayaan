// @ai-generated
/**
 * Quran Foundation mushaf_page_changed: how the reader's page changed. A
 * jump (go to a page, surah or verse, a search result, a bookmark or
 * recent-read chip) marks the change that follows within 2 s; a page turn
 * of the reader's audio marks it as no action; any other change is a turn
 * to the next or previous page. Opening the reader sends none.
 *
 * The verse-by-verse auto-scroll asks for every ayah during playback, and
 * most stay on the page: only one bound for another page marks a turn, so
 * the person's own page changes during playback still count.
 */
import {qfAyahKey} from './qfAction';
import type {QfEventProps} from './qfEventCatalog';

export const PAGE_CHANGE_MARK_MS = 2000;

export interface QfMushafPageChangeDeps {
  track(props: QfEventProps['mushaf_page_changed']): void;
  surahForPage(page: number): number;
  /** The page a Hafs `surah:ayah` key starts on, if known. */
  pageForVerse(verseKey: string): number | null | undefined;
  now(): number;
}

export interface QfMushafPageChange {
  /** A jump or an automatic page turn is about to change the page. */
  mark(kind: 'jump' | 'auto'): void;
  /** The audio scrolls the verse-by-verse reader to this verse. */
  autoScrollToVerse(verseKey: string): void;
  /** The reader now shows this page. */
  pageChanged(page: number): void;
}

export function createQfMushafPageChange(
  deps: QfMushafPageChangeDeps,
): QfMushafPageChange {
  let lastPage: number | null = null;
  let pending: {kind: 'jump' | 'auto'; at: number} | null = null;

  function mark(kind: 'jump' | 'auto'): void {
    pending = {kind, at: deps.now()};
  }

  return {
    mark,

    autoScrollToVerse(verseKey) {
      const page = deps.pageForVerse(qfAyahKey(verseKey));
      if (page && page !== lastPage) mark('auto');
      // Staying on the page: an earlier turn's mark must not outlive it.
      else if (pending?.kind === 'auto') pending = null;
    },

    pageChanged(page) {
      const previous = lastPage;
      lastPage = page;
      const marked = pending;
      pending = null;
      if (previous === null || previous === page) return;
      const recent =
        marked && deps.now() - marked.at < PAGE_CHANGE_MARK_MS ? marked : null;
      if (recent?.kind === 'auto') return;
      deps.track({
        page_number: page,
        surah_number: deps.surahForPage(page),
        method: recent ? 'jump' : page > previous ? 'next' : 'previous',
      });
    },
  };
}
