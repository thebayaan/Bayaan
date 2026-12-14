// @ai-generated
import {useEffect, useState} from 'react';

import {currentLanguage} from '@/i18n/language';
import {
  cachedChapterInfo,
  loadChapterInfo,
  type ChapterInfo,
} from '@/services/chapterInfo/chapterInfo';

export interface ChapterInfoState {
  info: ChapterInfo | null;
  /** True until the best available introduction has been chosen. */
  loading: boolean;
}

/**
 * The introduction for one surah in the app language. Starts with the copy
 * kept on the device, if any, so a revisit shows text at once.
 */
export function useChapterInfo(
  chapterId: number | undefined,
  language: string = currentLanguage,
): ChapterInfoState {
  const [state, setState] = useState<ChapterInfoState>(() => ({
    info: chapterId ? cachedChapterInfo(chapterId, language) : null,
    loading: Boolean(chapterId),
  }));

  useEffect(() => {
    if (!chapterId) {
      setState({info: null, loading: false});
      return;
    }
    let active = true;
    setState(previous => ({
      info:
        previous.info?.chapterId === chapterId
          ? previous.info
          : cachedChapterInfo(chapterId, language),
      loading: true,
    }));
    loadChapterInfo(chapterId, language)
      .catch(() => null)
      .then(info => {
        if (active) setState({info, loading: false});
      });
    return () => {
      active = false;
    };
  }, [chapterId, language]);

  return state;
}
