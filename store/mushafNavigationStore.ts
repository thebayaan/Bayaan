import {create} from 'zustand';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout'; // @ai

interface MushafNavigationState {
  targetPage: number | null;
  targetVerseKey: string | null;
  // The surah a link asked for: the header names it on a page that two
  // surahs share, as at mount. @ai
  targetSurahId: number | null;
  // @ai-start
  // The page edition of targetPage; null for a Madani page (page-edition
  // decision 1, stock-layout.md).
  // @ai-end
  targetEdition: PageEdition | null; // @ai
  requestId: number;
  // @ai-start
  /**
   * How many mushaf readers (MushafViewer) are mounted. Only a reader
   * carries out a request made with `navigateTo`. With none open (the
   * verse sheet was opened from the audio player), a request did nothing
   * and then replayed the next time a reader opened: ask `isReaderOpen`
   * first and open the reader's route instead.
   */
  readerCount: number;
  /** A reader mounted; returns what to call when it unmounts. */
  readerOpened: () => () => void;
  // Turn the open reader to `page`, select `verseKey` there, if any, and name
  // `surahId` in the header, if any (Similar Verses, a recitation mark, a
  // link to the open reader). `edition` is the page edition of `page`; none
  // for a Madani page. The reader converts it to the edition it shows.
  navigateTo: (request: {
    page: number;
    verseKey?: string;
    surahId?: number;
    edition?: PageEdition;
  }) => void;
  // @ai-end
  clear: () => void;
}

export const useMushafNavigationStore = create<MushafNavigationState>(set => ({
  targetPage: null,
  targetVerseKey: null,
  targetSurahId: null, // @ai
  targetEdition: null, // @ai
  requestId: 0,
  // @ai-start
  readerCount: 0,
  readerOpened: () => {
    set(s => ({readerCount: s.readerCount + 1}));
    let closed = false;
    return () => {
      if (closed) return;
      closed = true;
      set(s => ({readerCount: Math.max(0, s.readerCount - 1)}));
    };
  },
  navigateTo: ({page, verseKey, surahId, edition}) =>
    set(s => ({
      targetPage: page,
      targetVerseKey: verseKey ?? null,
      targetSurahId: surahId ?? null,
      targetEdition: edition ?? null,
      requestId: s.requestId + 1,
    })),
  // @ai-end
  // @ai-start
  clear: () =>
    set({
      targetPage: null,
      targetVerseKey: null,
      targetSurahId: null,
      targetEdition: null,
    }),
  // @ai-end
}));

// @ai-start
/** Whether a mushaf reader is mounted to carry out a navigation request. */
export function isReaderOpen(): boolean {
  return useMushafNavigationStore.getState().readerCount > 0;
}
// @ai-end
