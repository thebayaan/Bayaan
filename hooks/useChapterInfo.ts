// @ai-generated
import {useEffect, useState} from 'react';

import {currentLanguage} from '@/i18n/language';
import {
  initialChapterInfo,
  loadChapterInfo,
  safeBundledChapterInfo,
  type ChapterInfo,
} from '@/services/chapterInfo/chapterInfo';

export interface ChapterInfoState {
  info: ChapterInfo | null;
  /** True until the best available introduction has been chosen. */
  loading: boolean;
}

/**
 * The introduction for one surah in the app language. Shows text at once:
 * the copy kept on the device, else the bundled English text, which the
 * Quran Foundation text replaces when it arrives.
 */
export function useChapterInfo(
  chapterId: number | undefined,
  language: string = currentLanguage,
): ChapterInfoState {
  const [state, setState] = useState<ChapterInfoState>(() => ({
    info: chapterId ? initialChapterInfo(chapterId, language) : null,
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
          : initialChapterInfo(chapterId, language),
      loading: true,
    }));
    loadChapterInfo(chapterId, language)
      // Even an unexpected failure (e.g. storage) still shows the bundled text.
      .catch(() => safeBundledChapterInfo(chapterId))
      .then(info => {
        if (active) setState({info, loading: false});
      });
    return () => {
      active = false;
    };
  }, [chapterId, language]);

  return state;
}
