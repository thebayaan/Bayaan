// @ai-generated
/**
 * Golden test suite for the single shared Quran reference parser
 * (`utils/search/references.ts`), covering every form promised by the Search
 * tab, Mushaf search, VersePicker, and Collection bookmarks/notes
 * (search-guidelines §2.1 S5, §3.2; RFC-024 §1).
 */
import {
  HAFS_SHOWN,
  isQuranReferenceQuery,
  matchesVerseReference,
  parseQuranReference,
} from '../references';
import {fixtureUnits} from '@/services/verse-annotations/__fixtures__/verseUnitsTestData';
import type {ShownVerses} from '@/components/mushaf/mushafSearchVerses';

describe('parseQuranReference', () => {
  it('parses colon verse references, whitespace, and Arabic-Indic digits', () => {
    for (const q of ['2:255', '2 : 255', '٢:٢٥٥', '  2:255  ']) {
      const refs = parseQuranReference(q);
      expect(refs).toHaveLength(1);
      expect(refs[0]).toMatchObject({kind: 'verse', surah: 2, ayah: 255});
    }
  });

  it('parses space-separated surah + ayah ("2 255")', () => {
    const refs = parseQuranReference('2 255');
    expect(refs).toHaveLength(1);
    expect(refs[0]).toMatchObject({kind: 'verse', surah: 2, ayah: 255});
  });

  it('parses same-surah and cross-surah ranges with hyphen, en-dash, or Arabic-Indic digits', () => {
    expect(parseQuranReference('2:255-257')[0]).toMatchObject({
      kind: 'range',
      startSurah: 2,
      startAyah: 255,
      endSurah: 2,
      endAyah: 257,
    });
    expect(parseQuranReference('٢:٢٥٥ – ٢٥٧')[0]).toMatchObject({
      kind: 'range',
      startSurah: 2,
      startAyah: 255,
      endSurah: 2,
      endAyah: 257,
    });
    expect(parseQuranReference('2:280-3:5')[0]).toMatchObject({
      kind: 'range',
      startSurah: 2,
      startAyah: 280,
      endSurah: 3,
      endAyah: 5,
    });
    expect(parseQuranReference('18 1-10')[0]).toMatchObject({
      kind: 'range',
      startSurah: 18,
      startAyah: 1,
      endSurah: 18,
      endAyah: 10,
    });
  });

  it('normalizes reversed ranges (start > end)', () => {
    expect(parseQuranReference('2:257-255')[0]).toMatchObject({
      kind: 'range',
      startSurah: 2,
      startAyah: 255,
      endSurah: 2,
      endAyah: 257,
    });
  });

  it('parses surah name + verse and surah name + range (English and Arabic)', () => {
    expect(parseQuranReference('kahf 10')[0]).toMatchObject({
      kind: 'verse',
      surah: 18,
      ayah: 10,
    });
    expect(parseQuranReference('mulk 1-10')[0]).toMatchObject({
      kind: 'range',
      startSurah: 67,
      startAyah: 1,
      endSurah: 67,
      endAyah: 10,
    });
    expect(parseQuranReference('baqarah 255')[0]).toMatchObject({
      kind: 'verse',
      surah: 2,
      ayah: 255,
    });
    expect(parseQuranReference('البقرة 255')[0]).toMatchObject({
      kind: 'verse',
      surah: 2,
      ayah: 255,
    });
  });

  it('does not confuse "surah 36" with a verse reference', () => {
    expect(parseQuranReference('surah 36', {includeSurahNames: false})).toEqual(
      [],
    );
    const withSurah = parseQuranReference('surah 36', {
      includeSurahNames: true,
    });
    expect(withSurah[0]).toMatchObject({
      kind: 'surah',
      surah: {id: 36},
      byNumber: true,
    });
  });

  it('parses named verses (Ayat al-Kursi in Latin and Arabic)', () => {
    for (const q of [
      'kursi',
      'ayat al-kursi',
      'ayatul kursi',
      'الكرسي',
      'آية الكرسي',
    ]) {
      const refs = parseQuranReference(q);
      expect(refs).toHaveLength(1);
      expect(refs[0]).toMatchObject({
        kind: 'verse',
        surah: 2,
        ayah: 255,
        named: true,
      });
    }
  });

  it('parses page forms (page, pg, p, p50, Arabic)', () => {
    for (const [q, page] of [
      ['page 42', 42],
      ['pg 42', 42],
      ['p 50', 50],
      ['p50', 50],
      ['صفحة 42', 42],
      ['ص 42', 42],
    ] as const) {
      expect(parseQuranReference(q)).toEqual([{kind: 'page', page}]);
    }
    expect(parseQuranReference('page 0')).toEqual([]);
    expect(parseQuranReference('page 605')).toEqual([]);
  });

  it('parses juz forms, named juz, and bare juz-list', () => {
    for (const [q, juz] of [
      ['juz 30', 30],
      ['jz 30', 30],
      ['j 30', 30],
      ['j30', 30],
      ['الجزء 30', 30],
      ['amma', 30],
      ['juz amma', 30],
      ['عم', 30],
      ['tabarak', 29],
      ['تبارك', 29],
    ] as const) {
      expect(parseQuranReference(q)[0]).toMatchObject({kind: 'juz', juz});
    }
    expect(parseQuranReference('juz')).toEqual([{kind: 'juz-list'}]);
    expect(parseQuranReference('juz', {includeJuzList: false})).toEqual([]);
    expect(parseQuranReference('juz 31')).toEqual([]);
  });

  it('respects plain-number and surah-name opt-in flags', () => {
    const plain = parseQuranReference('18', {includePlainNumber: true});
    expect(plain.map(r => r.kind)).toEqual(['surah', 'juz', 'page']);

    expect(
      parseQuranReference('18', {
        includePlainNumber: false,
        includeSurahNames: false,
      }),
    ).toEqual([]);

    expect(parseQuranReference('yaseen', {includeSurahNames: false})).toEqual(
      [],
    );
    const named = parseQuranReference('yaseen', {includeSurahNames: true});
    expect(named[0]).toMatchObject({kind: 'surah', surah: {id: 36}});
  });

  it('rejects out-of-range surah/ayah references in Hafs and supports Warsh verse units', () => {
    expect(parseQuranReference('115:1')).toEqual([]);
    expect(parseQuranReference('2:287')).toEqual([]);
    expect(parseQuranReference('106:5', {shown: HAFS_SHOWN})).toEqual([]);

    const warsh: ShownVerses = {rewayah: 'warsh', units: fixtureUnits('warsh')};
    const warshRefs = parseQuranReference('106:5', {shown: warsh});
    expect(warshRefs).toHaveLength(1);
    expect(warshRefs[0]).toMatchObject({
      kind: 'verse',
      surah: 106,
      ayah: 5,
      target: {rewayah: 'warsh', verseKey: '106:5', anchor: '106:4:5'},
    });
  });

  it('identifies explicit Quran references via isQuranReferenceQuery', () => {
    expect(isQuranReferenceQuery('2:255')).toBe(true);
    expect(isQuranReferenceQuery('p50')).toBe(true);
    expect(isQuranReferenceQuery('juz 30')).toBe(true);
    expect(isQuranReferenceQuery('kursi')).toBe(true);
    expect(isQuranReferenceQuery('kahf 10')).toBe(true);
    expect(isQuranReferenceQuery('husary')).toBe(false);
    expect(isQuranReferenceQuery('36')).toBe(false);
  });

  it('matches saved verses with partial prefixes and full references', () => {
    expect(matchesVerseReference('2:', 2, 255)).toBe(true);
    expect(matchesVerseReference('2:25', 2, 255)).toBe(true);
    expect(matchesVerseReference('2:255', 2, 255)).toBe(true);
    expect(matchesVerseReference('٢:٢٥٥', 2, 255)).toBe(true);
    expect(matchesVerseReference('2 255', 2, 255)).toBe(true);
    expect(matchesVerseReference('kursi', 2, 255)).toBe(true);
    expect(matchesVerseReference('2:250-260', 2, 255)).toBe(true);
    expect(matchesVerseReference('2:250-260', 2, 261)).toBe(false);
    expect(matchesVerseReference('kahf 10', 18, 10)).toBe(true);
    expect(matchesVerseReference('kahf 10', 18, 11)).toBe(false);
  });
});
