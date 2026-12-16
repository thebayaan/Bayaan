import type {ContentMeta} from '@/types/content';

// Both installation and offline reads use the first active edition per language.
export function chapterKeys(
  language: string,
  offered: readonly {key: string; meta?: ContentMeta}[],
): string[] {
  const keys: string[] = [];
  for (const code of new Set([language, 'en'])) {
    const entry = offered.find(item => item.meta?.language === code);
    if (entry) keys.push(entry.key);
  }
  return keys;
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
