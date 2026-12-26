// @ai-generated
/**
 * A user report (2026-11-29): the List view of the
 * Mushaf showed no surah header and no basmala for Al-Hajj, Al-Mu'minun,
 * An-Nur, Ash-Shu'ara and 14 other surahs. In the 15-line layout their
 * header line ends the page before (Al-Hajj: line 15 of page 331), and the
 * page items added a header only on the page that holds the header line.
 */
const mockLines: Record<
  number,
  Array<{line_type: string; surah_number: number}>
> = {
  // Page 331: the end of Al-Anbiya, then the header line of Al-Hajj.
  331: [
    {line_type: 'ayah', surah_number: 21},
    {line_type: 'surah_name', surah_number: 22},
  ],
  // Page 332: Al-Hajj from its first verse, with no header line.
  332: [{line_type: 'ayah', surah_number: 22}],
  // Page 333: Al-Hajj continues.
  333: [{line_type: 'ayah', surah_number: 22}],
  // Page 1: the header line and the first verse on one page.
  1: [
    {line_type: 'surah_name', surah_number: 1},
    {line_type: 'ayah', surah_number: 1},
  ],
};
const mockKeys: Record<number, string[]> = {
  331: ['21:111', '21:112'],
  332: ['22:1', '22:2'],
  333: ['22:3', '22:4'],
  1: ['1:1', '1:2'],
};

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getPageLines: (page: number) => mockLines[page] ?? [],
  },
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: (page: number) => mockKeys[page] ?? [],
  },
}));
jest.mock('@/utils/enhancedVerseData', () => {
  const verse = (key: string) => {
    const [s, a] = key.split(':').map(Number);
    return {verse_key: key, surah_number: s, ayah_number: a};
  };
  const bySurah: Record<number, unknown[]> = {
    1: ['1:1', '1:2'].map(verse),
    21: ['21:111', '21:112'].map(verse),
    22: ['22:1', '22:2', '22:3', '22:4'].map(verse),
  };
  return {enhancedVersesBySurah: bySurah};
});

import {getReadingPageItems} from '../mushafPageVerses';

const shape = (page: number) =>
  getReadingPageItems(page).map(item =>
    item.type === 'surah_header'
      ? `header:${item.surahNumber}:${item.showBismillah}`
      : item.verse.verse_key,
  );

it('opens a surah with its header and basmala when the header line ends the page before', () => {
  expect(shape(332)).toEqual(['header:22:true', '22:1', '22:2']);
});

it('adds no header to the page that ends with the header line only', () => {
  expect(shape(331)).toEqual(['21:111', '21:112']);
});

it('adds no header where a surah continues from the page before', () => {
  expect(shape(333)).toEqual(['22:3', '22:4']);
});

it('keeps the header where the header line and the first verse share the page', () => {
  expect(shape(1)).toEqual(['header:1:false', '1:1', '1:2']);
});
