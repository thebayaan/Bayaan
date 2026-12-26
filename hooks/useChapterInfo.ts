import {useEffect, useState} from 'react';
import {chapterLanguages} from '@/services/content/chapterLanguage';
import {managedKinds} from '@/services/content/contentScope';
import {bundledChapter, type ChapterInfo} from '@/services/content/chapterInfo';
import {
  installedChapter,
  onChapterChange,
} from '@/services/content/chapterInfoInstaller';

// Reading a sheet never starts an install. Show the bundle while SQLite opens.
export function useChapterInfo(
  chapter: number,
  language?: string,
): ChapterInfo | null {
  const [result, setResult] = useState<{
    chapter: number;
    language?: string;
    info: ChapterInfo | null;
  }>();
  useEffect(() => {
    if (!managedKinds().includes('chapter_info')) return;
    let generation = 0;
    function refresh() {
      const request = ++generation;
      installedChapter(chapter, language ? [language] : chapterLanguages)
        .catch(() => null)
        .then(info => {
          if (generation === request) setResult({chapter, language, info});
        });
    }
    const unsubscribe = onChapterChange(refresh);
    refresh();
    return () => {
      generation++;
      unsubscribe();
    };
  }, [chapter, language]);
  return (
    (result?.chapter === chapter && result.language === language
      ? result.info
      : null) ?? bundledChapter(chapter)
  );
}
