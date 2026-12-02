// @ai-generated
/**
 * buildMushafLayout (mushafLayout.ts) on each line layout: every page has a
 * surah, the last surah running to the last page of the layout's lines, and
 * every surah starts once. The Madani lines number 604 pages and IndoPak's
 * own 610 (PAGE_COUNT, mushafLineLayout.ts). No DB needed.
 */
import {buildMushafLayout, type MushafLayout} from '../mushafLayout';

const pagesUpTo = (last: number) => Array.from({length: last}, (_, i) => i + 1);

/** The verses of a surah, from 1 to `count`. */
const verses = (surah: number, count: number) =>
  Array.from({length: count}, (_, i) => `${surah}:${i + 1}`);

/** The verses whose first word is on `page`. */
const versesOn = (layout: MushafLayout, page: number) =>
  [...layout.verseToPage]
    .filter(([, verse]) => verse === page)
    .map(([key]) => key);

describe('buildMushafLayout', () => {
  it.each(['1421', '1441'] as const)(
    'gives each of the 604 pages on the %s lines a surah, 114 on page 604, which holds 112:1 to 114:6',
    lineLayout => {
      const layout = buildMushafLayout(lineLayout);
      expect(Object.keys(layout.pageToSurah)).toHaveLength(604);
      expect(Object.keys(layout.pageToSurah).map(Number)).toEqual(
        pagesUpTo(604),
      );
      // 112, 113 and 114 all start on page 604: it has the last of them.
      expect(layout.pageToSurah[604]).toBe(114);
      expect(versesOn(layout, 604)).toEqual([
        ...verses(112, 4),
        ...verses(113, 5),
        ...verses(114, 6),
      ]);
      expect(Object.keys(layout.surahStartPages)).toHaveLength(114);
    },
  );

  it("gives each of IndoPak's own 610 pages a surah, 114 on page 610", () => {
    const layout = buildMushafLayout('indopak');
    expect(Object.keys(layout.pageToSurah).map(Number)).toEqual(pagesUpTo(610));
    // 113 and 114 both start on page 610: it has the last of them.
    expect(layout.surahStartPages[113]).toBe(610);
    expect(layout.surahStartPages[114]).toBe(610);
    expect(layout.pageToSurah[610]).toBe(114);
    expect(Object.keys(layout.surahStartPages)).toHaveLength(114);
  });
});
