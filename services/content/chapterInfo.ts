import {keyFor} from './contentKeys';

// The first id is production's pin. Staging uses different ids for Arabic
// and Swahili. Only keys the manifest offers can be installed.
const editions: Record<string, number[]> = {
  en: [58],
  ar: [1028, 1123],
  ur: [61],
  ta: [62],
  ml: [63],
  it: [155],
  sw: [1029, 1124],
};

export function chapterKeys(language: string): string[] {
  const ids = editions[language] ?? [];
  return [...new Set([...ids, 58])].map(id =>
    keyFor('chapter_info', String(id)),
  );
}

export interface ChapterInfo {
  text: string;
  source: string;
  direction: 'rtl' | 'ltr';
}

export function bundledChapter(chapter: number): ChapterInfo | null {
  const text = require('@/data/surahInfo.json')[String(chapter)]?.text;
  return text
    ? {
        text,
        direction: 'ltr',
        source:
          "Sayyid Abul Ala Maududi - Tafhim al-Qur'an - The Meaning of the Quran (English)",
      }
    : null;
}
