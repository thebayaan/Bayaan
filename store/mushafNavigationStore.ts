import {create} from 'zustand';

interface MushafNavigationState {
  targetPage: number | null;
  targetVerseKey: string | null;
  requestId: number;
  navigateToVerse: (verseKey: string, page: number) => void;
  // @ai Qariah (Sprint 47 Task 10, TECH_DEBT #281): a page with no verse to
  // select — a link to the open reader (hooks/useReaderLinkPage.ts).
  navigateToPage: (page: number) => void;
  clear: () => void;
}

export const useMushafNavigationStore = create<MushafNavigationState>(set => ({
  targetPage: null,
  targetVerseKey: null,
  requestId: 0,
  navigateToVerse: (verseKey, page) =>
    set(s => ({
      targetPage: page,
      targetVerseKey: verseKey,
      requestId: s.requestId + 1,
    })),
  // @ai-start
  navigateToPage: page =>
    set(s => ({
      targetPage: page,
      targetVerseKey: null,
      requestId: s.requestId + 1,
    })),
  // @ai-end
  clear: () => set({targetPage: null, targetVerseKey: null}),
}));
