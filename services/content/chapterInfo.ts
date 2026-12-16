import type {ContentMeta, LocalContentRow, Manifest} from '@/types/content';
import {contentLanguageName} from './contentLanguage';

type Edition = {key: string; meta?: ContentMeta};

// Local read candidates only. They are never server offers or download targets.
export interface CachedManifest extends Manifest {
  chapterFallbacks?: Edition[];
}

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

export function languageOf(entry: Edition) {
  return contentLanguageName(entry.meta?.language);
}

// A pin can disappear from the catalog before its replacement downloads.
// Carry its language across checks and restarts, but never a withdrawal.
export function chapterFallbacks(
  previous: CachedManifest,
  next: Manifest,
  rows: LocalContentRow[],
): Edition[] {
  const installed = new Set(
    rows
      .filter(
        row =>
          row.kind === 'chapter_info' && row.version > 0 && !row.user_removed,
      )
      .map(row => row.key),
  );
  const languages = new Set(chapterOffers(next).map(languageOf));
  const supported = supportsChapters(next);
  return [...chapterOffers(previous), ...(previous.chapterFallbacks ?? [])]
    .filter(
      entry =>
        installed.has(entry.key) &&
        !next.resources.some(item => item.key === entry.key) &&
        (!supported || next.paused || languages.has(languageOf(entry))),
    )
    .map(({key, meta}) => ({key, meta: {language: meta?.language}}));
}

// Install the first offered preference plus English. For reads, try every
// copy in preference order before falling back to English.
export function chapterKeys(
  languages: readonly string[],
  offered: readonly Edition[],
  mode: 'install' | 'read' = 'install',
): string[] {
  const byLanguage = new Map<string, string[]>();
  for (const item of offered) {
    const name = languageOf(item);
    if (!name) continue;
    const keys = byLanguage.get(name) ?? [];
    keys.push(item.key);
    byLanguage.set(name, keys);
  }
  const order = new Set(languages.map(contentLanguageName));
  order.add('English');
  const result: string[] = [];
  for (const name of order) {
    const keys = name && byLanguage.get(name);
    if (!keys) continue;
    if (mode === 'read') result.push(...keys);
    else if (!result.length || name === 'English') result.push(keys[0]);
  }
  return result;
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
