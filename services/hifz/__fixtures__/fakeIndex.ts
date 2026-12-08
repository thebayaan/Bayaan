// @ai-generated
import type {AyahRef, QuranIndex} from '../types';

/**
 * A small made-up mushaf for tests: `counts[s - 1]` ayat in surah s, laid out
 * `perPage` ayat to a page, each surah starting on a new page. Unlisted surahs
 * have no ayat.
 */
export function fakeIndex(counts: readonly number[], perPage = 5): QuranIndex {
  const pages: AyahRef[][] = [];
  const pageOf = new Map<string, number>();
  counts.forEach((count, i) => {
    const surah = i + 1;
    for (let ayah = 1; ayah <= count; ayah++) {
      if (ayah === 1 || pages[pages.length - 1].length >= perPage) {
        pages.push([]);
      }
      pages[pages.length - 1].push({surah, ayah});
      pageOf.set(`${surah}:${ayah}`, pages.length);
    }
  });
  return {
    ayahCount: surah => counts[surah - 1] ?? 0,
    pageOf: (surah, ayah) => pageOf.get(`${surah}:${ayah}`),
    ayatOn: page => pages[page - 1] ?? [],
  };
}
