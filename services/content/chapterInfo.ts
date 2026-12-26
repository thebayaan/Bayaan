import type {ContentMeta, Manifest} from '@/types/content';
import {contentLanguageName} from './contentLanguage';

type Edition = {key: string; meta?: ContentMeta};

export function supportsChapters(manifest: Manifest): boolean {
  // Older manifests did not advertise accepted kinds. An actual chapter
  // entry proves support, but an empty response does not authorize removal.
  return (
    manifest.kinds?.includes('chapter_info') ??
    manifest.resources.some(entry => entry.kind === 'chapter_info')
  );
}

export function chapterOffers(manifest: Manifest) {
  return manifest.resources.filter(
    entry => entry.kind === 'chapter_info' && entry.status === 'active',
  );
}

export function chapterLanguageOrder(languages: readonly string[]) {
  const order = new Set(languages.map(contentLanguageName));
  order.add('English');
  return order;
}

// Install the first offered preference plus English.
export function chapterKeys(
  languages: readonly string[],
  offered: readonly Edition[],
): string[] {
  const result: string[] = [];
  for (const name of chapterLanguageOrder(languages)) {
    if (!name || (result.length && name !== 'English')) continue;
    const edition = offered.find(
      item => contentLanguageName(item.meta?.language) === name,
    );
    if (edition) result.push(edition.key);
  }
  return result;
}

export interface ChapterInfo {
  text: string;
  source: string;
  direction: 'rtl' | 'ltr';
  /** The text's language, as content names it, e.g. `English`. @ai */
  language?: string;
}

export function bundledChapter(chapter: number): ChapterInfo | null {
  const text = require('@/data/surahInfo.json')[String(chapter)]?.text;
  return text
    ? {
        text,
        direction: 'ltr',
        language: 'English', // @ai
        source:
          "Sayyid Abul Ala Maududi - Tafhim al-Qur'an - The Meaning of the Quran (English)",
      }
    : null;
}
