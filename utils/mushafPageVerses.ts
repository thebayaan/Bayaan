import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {MushafLineLayout} from '@/services/mushaf/mushafLineLayout'; // @ai
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {enhancedVersesBySurah, type EnhancedVerse} from './enhancedVerseData';
import {LruMap} from './lruMap';

export const MAX_READING_PAGE_ITEMS_CACHE = 32;

const surahData = require('@/data/surahData.json') as Array<{
  id: number;
  name: string;
  bismillah_pre: boolean;
}>;

export type ReadingPageItem =
  | {type: 'surah_header'; surahNumber: number; showBismillah: boolean}
  | {type: 'verse'; verse: EnhancedVerse};

// Bounded LRU cache per page number so long reading sessions don't retain
// every visited page's assembled item list in memory.
const pageItemsCache = new LruMap<number, ReadingPageItem[]>(
  MAX_READING_PAGE_ITEMS_CACHE,
);
// @ai-start
// The verse arrays the cached items were taken from. Applying another
// translation (rebuildEnhancedVerses) replaces every surah's array; items
// cached before that hold the old translation and are dropped. Without this
// every page already visited kept the previous translation's text.
let cachedContent: EnhancedVerse[] | undefined;
// The line layout of the pages they were taken from: the surah headers follow
// the title lines, which the 1441H print's lines (Madani 1441) put on another
// page for 18 surahs (mushafLineLayout.ts).
let cachedLineLayout: MushafLineLayout | undefined;
// @ai-end

export function getReadingPageItems(pageNumber: number): ReadingPageItem[] {
  // @ai-start
  const lineLayout = digitalKhattDataService.servedLineLayout;
  if (
    cachedContent !== enhancedVersesBySurah[1] ||
    cachedLineLayout !== lineLayout
  ) {
    pageItemsCache.clear();
    cachedContent = enhancedVersesBySurah[1];
    cachedLineLayout = lineLayout;
  }
  // @ai-end
  const cached = pageItemsCache.get(pageNumber);
  if (cached) return cached;

  const items: ReadingPageItem[] = [];

  // Identify which surahs have a surah_name header on this page
  const lines = digitalKhattDataService.getPageLines(pageNumber);
  const surahHeadersOnPage = new Set<number>();
  for (const line of lines) {
    if (line.line_type === 'surah_name' && line.surah_number >= 1) {
      surahHeadersOnPage.add(line.surah_number);
    }
  }

  // Get ordered verse keys for this page
  const verseKeys =
    mushafVerseMapService.getOrderedVerseKeysForPage(pageNumber);

  let lastSurahNumber = 0;

  for (const verseKey of verseKeys) {
    const [surahStr, ayahStr] = verseKey.split(':');
    const surahNumber = parseInt(surahStr, 10);
    const ayahNumber = parseInt(ayahStr, 10);

    // Insert surah header when surah changes and this page has that surah's header line
    // @ai or when the surah's first verse is on this page. In 18
    // surahs (Al-Hajj, Al-Mu'minun, An-Nur...) the header line ends the page
    // before, so neither page showed the header and its basmala.
    if (
      surahNumber !== lastSurahNumber &&
      (surahHeadersOnPage.has(surahNumber) || ayahNumber === 1)
    ) {
      const surah = surahData.find(s => s.id === surahNumber);
      items.push({
        type: 'surah_header',
        surahNumber,
        showBismillah: surah?.bismillah_pre ?? false,
      });
    }
    lastSurahNumber = surahNumber;

    // Look up the enhanced verse data
    const surahVerses = enhancedVersesBySurah[surahNumber];
    if (surahVerses) {
      const verse = surahVerses.find(v => v.ayah_number === ayahNumber);
      if (verse) {
        items.push({type: 'verse', verse});
      }
    }
  }

  pageItemsCache.set(pageNumber, items);
  return items;
}
