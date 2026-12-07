// @ai-generated
import {quranIndex} from '../quranIndex';
import {PAGE_COUNT} from '../types';

describe('quranIndex', () => {
  const index = quranIndex();

  it('places every ayah on a page, in mushaf order', () => {
    let count = 0;
    let last = {surah: 0, ayah: 0};
    for (let page = 1; page <= PAGE_COUNT; page++) {
      for (const a of index.ayatOn(page)) {
        const after =
          a.surah > last.surah ||
          (a.surah === last.surah && a.ayah > last.ayah);
        expect(after).toBe(true);
        expect(index.pageOf(a.surah, a.ayah)).toBe(page);
        last = a;
        count++;
      }
    }
    expect(count).toBe(6236);
  });

  it('knows the familiar pages', () => {
    expect(index.pageOf(1, 1)).toBe(1);
    expect(index.pageOf(2, 1)).toBe(2);
    expect(index.pageOf(2, 255)).toBe(42);
    expect(index.ayatOn(PAGE_COUNT).at(-1)).toEqual({surah: 114, ayah: 6});
    expect(index.ayahCount(2)).toBe(286);
  });
});
