// @ai-generated
import {SURAHS} from '@/data/surahData';
import {buildMushafLayout} from '@/services/mushaf/mushafLayout';
import {PAGE_COUNT, type AyahRef, type QuranIndex} from './types';

// The app's own 604-page layout (the one the Mushaf shows), as the pure hifz
// planners need it. An ayah belongs to the page of its first word. Built once,
// on first use, from bundled data: nothing waits for the Mushaf to load.

let memo: QuranIndex | null = null;

export function quranIndex(): QuranIndex {
  if (memo) return memo;
  const verseToPage = buildMushafLayout().verseToPage;
  const byPage: AyahRef[][] = Array.from({length: PAGE_COUNT}, () => []);
  for (const surah of SURAHS) {
    for (let ayah = 1; ayah <= surah.verses_count; ayah++) {
      const page = verseToPage.get(`${surah.id}:${ayah}`);
      if (page) byPage[page - 1].push({surah: surah.id, ayah});
    }
  }
  memo = {
    ayahCount: surah => SURAHS[surah - 1]?.verses_count ?? 0,
    pageOf: (surah, ayah) => verseToPage.get(`${surah}:${ayah}`),
    ayatOn: page => byPage[page - 1] ?? [],
  };
  return memo;
}
