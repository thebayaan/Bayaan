import {useEffect, useState} from 'react';
import {chapterLanguage} from '@/services/content/chapterLanguage';
import {bundledChapter, type ChapterInfo} from '@/services/content/chapterInfo';
import {
  installedChapter,
  onChapterChange,
} from '@/services/content/chapterInfoInstaller';

// Reading a sheet never starts an install. Show the bundle while SQLite opens.
export function useChapterInfo(
  chapter: number,
  language: string = chapterLanguage,
): ChapterInfo | null {
  const [result, setResult] = useState<{
    chapter: number;
    language: string;
    info: ChapterInfo | null;
  }>();
  useEffect(() => {
    let generation = 0;
    function refresh() {
      const request = ++generation;
      installedChapter(chapter, language)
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
