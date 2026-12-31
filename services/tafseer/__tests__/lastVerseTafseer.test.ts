// @ai-start
jest.mock(
  'expo-sqlite',
  () => require('@/test-utils/mockExpoSqlite').expoSqliteModule,
);
import {resetDatabases} from '@/test-utils/mockExpoSqlite';
import {quranComTafsirProvider} from '../QuranComTafsirProvider';
import type {TafseerEdition} from '@/types/tafseer';

type Service = typeof import('../TafseerDbService').tafseerDbService;

function freshService(): Service {
  let service: Service | undefined;
  jest.isolateModules(() => {
    service = require('../TafseerDbService').tafseerDbService;
  });
  if (!service) throw new Error('service not loaded');
  return service;
}

function makeEdition(id: string): TafseerEdition {
  return {
    identifier: id,
    language: 'English',
    name: `Tafsir ${id}`,
    englishName: `Tafsir ${id}`,
    authorName: 'Author',
    format: 'text',
    type: 'tafsir',
    direction: 'ltr',
  };
}

beforeEach(async () => {
  await resetDatabases();
});

afterEach(() => {
  jest.restoreAllMocks();
});

describe('last-verse tafsir editions (170, 381, 817, 818)', () => {
  it.each(['170', '381', '817', '818'])(
    'repairs previously downloaded rows for edition %s by looking up the next own-text entry',
    async editionId => {
      const svc = freshService();
      await svc.initialize();

      // Simulate rows saved by the previous first-verse grouping behavior.
      await svc.saveTafseer(editionId, 'name', 'name', 'English', 'ltr', [
        {
          surahNumber: 2,
          ayahNumber: 2,
          verseKey: '2:2',
          text: 'text-2',
          groupVerseKey: '2:2',
          fromAyah: 2,
          toAyah: 4,
        },
        {
          surahNumber: 2,
          ayahNumber: 3,
          verseKey: '2:3',
          text: 'text-2',
          groupVerseKey: '2:2',
          fromAyah: 2,
          toAyah: 4,
        },
        {
          surahNumber: 2,
          ayahNumber: 4,
          verseKey: '2:4',
          text: 'text-2',
          groupVerseKey: '2:2',
          fromAyah: 2,
          toAyah: 4,
        },
        {
          surahNumber: 2,
          ayahNumber: 5,
          verseKey: '2:5',
          text: 'text-3-5',
          groupVerseKey: '2:5',
          fromAyah: 5,
          toAyah: 6,
        },
        {
          surahNumber: 2,
          ayahNumber: 6,
          verseKey: '2:6',
          text: 'text-3-5',
          groupVerseKey: '2:5',
          fromAyah: 5,
          toAyah: 6,
        },
        {
          surahNumber: 2,
          ayahNumber: 7,
          verseKey: '2:7',
          text: 'text-6-7',
          groupVerseKey: '2:7',
          fromAyah: 7,
          toAyah: 7,
        },
      ]);

      expect(await svc.getTafseerForVerse('2:1', editionId)).toEqual({
        text: 'text-2',
        fromAyah: 1,
        toAyah: 2,
        surahNumber: 2,
      });
      expect(await svc.getTafseerForVerse('2:3', editionId)).toEqual({
        text: 'text-3-5',
        fromAyah: 3,
        toAyah: 5,
        surahNumber: 2,
      });
      expect(await svc.getTafseerForVerse('2:4', editionId)).toEqual({
        text: 'text-3-5',
        fromAyah: 3,
        toAyah: 5,
        surahNumber: 2,
      });
      expect(await svc.getTafseerForVerse('2:5', editionId)).toEqual({
        text: 'text-3-5',
        fromAyah: 3,
        toAyah: 5,
        surahNumber: 2,
      });
      expect(await svc.getTafseerForVerse('2:6', editionId)).toEqual({
        text: 'text-6-7',
        fromAyah: 6,
        toAyah: 7,
        surahNumber: 2,
      });
      expect(await svc.getTafseerForVerse('2:7', editionId)).toEqual({
        text: 'text-6-7',
        fromAyah: 6,
        toAyah: 7,
        surahNumber: 2,
      });
      expect(await svc.getTafseerForVerse('2:8', editionId)).toBeNull();
    },
  );

  it('serves opening verses from the first own-text entry in the surah (e.g. 77:1-6)', async () => {
    const svc = freshService();
    await svc.initialize();

    await svc.saveTafseer('170', 'As-Sadi', 'As-Sadi', 'Russian', 'ltr', [
      {
        surahNumber: 77,
        ayahNumber: 6,
        verseKey: '77:6',
        text: 'oaths',
        groupVerseKey: '77:6',
        fromAyah: 6,
        toAyah: 6,
      },
    ]);

    for (let ayah = 1; ayah <= 6; ayah++) {
      expect(await svc.getTafseerForVerse(`77:${ayah}`, '170')).toEqual({
        text: 'oaths',
        fromAyah: 1,
        toAyah: 6,
        surahNumber: 77,
      });
    }
    expect(await svc.getTafseerForVerse('77:7', '170')).toBeNull();
  });

  it('ignores empty-text rows and treats null group_verse_key as own text', async () => {
    const svc = freshService();
    await svc.initialize();

    await svc.saveTafseer('817', 'Tazkirul', 'Tazkirul', 'English', 'ltr', [
      {
        surahNumber: 2,
        ayahNumber: 1,
        verseKey: '2:1',
        text: '',
        groupVerseKey: '2:1',
        fromAyah: 1,
        toAyah: 1,
      },
      {
        surahNumber: 2,
        ayahNumber: 2,
        verseKey: '2:2',
        text: 'passage-1-2',
      },
    ]);

    expect(await svc.getTafseerForVerse('2:1', '817')).toEqual({
      text: 'passage-1-2',
      fromAyah: 1,
      toAyah: 2,
      surahNumber: 2,
    });
  });

  it('groups empty entries with the following non-empty entry in QuranComTafsirProvider for edition 381', async () => {
    const fetchSpy = jest
      .spyOn(global, 'fetch')
      .mockImplementation(async input => {
        const url = String(input);
        const tafsirs = url.includes('/by_chapter/1?')
          ? [
              {resource_id: 381, verse_key: '1:1', text: ''},
              {resource_id: 381, verse_key: '1:2', text: null},
              {resource_id: 381, verse_key: '1:3', text: '<p>1-3</p>'},
              {resource_id: 381, verse_key: '1:4', text: '<p>4</p>'},
              {resource_id: 381, verse_key: '1:5', text: ''},
            ]
          : [];
        return {
          ok: true,
          status: 200,
          statusText: 'OK',
          json: async () => ({
            tafsirs,
            pagination: {
              per_page: 50,
              current_page: 1,
              next_page: null,
              total_pages: 1,
              total_records: tafsirs.length,
            },
          }),
        } as Response;
      });

    const result = await quranComTafsirProvider.fetchFullTafseer(
      '381',
      undefined,
      makeEdition('381'),
    );

    expect(fetchSpy).toHaveBeenCalledTimes(114);
    expect(result.verses).toEqual([
      {
        surahNumber: 1,
        ayahNumber: 1,
        verseKey: '1:1',
        text: '<p>1-3</p>',
        groupVerseKey: '1:3',
        fromAyah: 1,
        toAyah: 3,
      },
      {
        surahNumber: 1,
        ayahNumber: 2,
        verseKey: '1:2',
        text: '<p>1-3</p>',
        groupVerseKey: '1:3',
        fromAyah: 1,
        toAyah: 3,
      },
      {
        surahNumber: 1,
        ayahNumber: 3,
        verseKey: '1:3',
        text: '<p>1-3</p>',
        groupVerseKey: '1:3',
        fromAyah: 1,
        toAyah: 3,
      },
      {
        surahNumber: 1,
        ayahNumber: 4,
        verseKey: '1:4',
        text: '<p>4</p>',
        groupVerseKey: '1:4',
        fromAyah: 4,
        toAyah: 4,
      },
    ]);
  });

  it('keeps first-verse grouping in QuranComTafsirProvider for other editions', async () => {
    jest.spyOn(global, 'fetch').mockImplementation(async input => {
      const url = String(input);
      const tafsirs = url.includes('/by_chapter/1?')
        ? [
            {resource_id: 169, verse_key: '1:1', text: ''},
            {resource_id: 169, verse_key: '1:2', text: '<p>2-3</p>'},
            {resource_id: 169, verse_key: '1:3', text: null},
          ]
        : [];
      return {
        ok: true,
        status: 200,
        statusText: 'OK',
        json: async () => ({
          tafsirs,
          pagination: {
            per_page: 50,
            current_page: 1,
            next_page: null,
            total_pages: 1,
            total_records: tafsirs.length,
          },
        }),
      } as Response;
    });

    const result = await quranComTafsirProvider.fetchFullTafseer(
      '169',
      undefined,
      makeEdition('169'),
    );

    expect(result.verses).toEqual([
      {
        surahNumber: 1,
        ayahNumber: 2,
        verseKey: '1:2',
        text: '<p>2-3</p>',
        groupVerseKey: '1:2',
        fromAyah: 2,
        toAyah: 3,
      },
      {
        surahNumber: 1,
        ayahNumber: 3,
        verseKey: '1:3',
        text: '<p>2-3</p>',
        groupVerseKey: '1:2',
        fromAyah: 2,
        toAyah: 3,
      },
    ]);
  });
});
// @ai-end
