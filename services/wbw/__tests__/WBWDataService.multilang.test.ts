// @ai-generated
/**
 * Multi-language WBWDataService unit tests:
 * - Bundled English (`en`) fast path (0 network calls)
 * - Arabic (`ar`) & unsupported locales stay untouched on bundled DB (0 network calls)
 * - On-demand per-surah Quran.com v4 fetch + local SQLite persistence (`wbw-cache-<lang>.db`)
 *   for verified languages (`ur`, `id`, `bn`, `tr`, `fa`, `hi`, `ta`)
 * - Cache hit within same surah AND across simulated app relaunch
 * - Pagination, concurrent fetch deduplication, serialized SQLite writes
 * - Offline / HTTP error / empty payload seamless fallback to bundled `wbw-en.db`
 * - Per-word U+FFFD sanitization + preservation of `WBW_TRANSLITERATION_FIXES`
 * - Optional hosted R2 full pack (`wbw-<lang>.db`) download & serving
 */

import fs from 'fs';
import path from 'path';
import Database from 'better-sqlite3';
import {
  closeOpenDatabases,
  databaseDir,
  registerAssetFile,
  resetDatabases,
} from '@/test-utils/mockExpoSqlite';
import {WBWDataService, WBW_QURAN_API_BASE} from '../WBWDataService';
import type {WbwOnDemandLanguageCode} from '../wbwLanguages';

jest.mock(
  'expo-sqlite',
  () => require('@/test-utils/mockExpoSqlite').expoSqliteModule,
);

let mockDocDir: string | null = null;
const mockDownloadImpl = jest.fn();

jest.mock('expo-file-system/legacy', () => {
  const mockFs = jest.requireActual('fs') as typeof import('fs');
  return {
    get documentDirectory() {
      return mockDocDir;
    },
    getInfoAsync: jest.fn(async (filePath: string) => {
      const localPath = filePath.replace(/^file:\/\//, '');
      if (!mockFs.existsSync(localPath)) return {exists: false};
      const stat = mockFs.statSync(localPath);
      return {exists: true, size: stat.size};
    }),
    makeDirectoryAsync: jest.fn(async (dirPath: string) => {
      const localPath = dirPath.replace(/^file:\/\//, '');
      mockFs.mkdirSync(localPath, {recursive: true});
    }),
    downloadAsync: jest.fn((url: string, target: string) =>
      mockDownloadImpl(url, target),
    ),
    moveAsync: jest.fn(async ({from, to}: {from: string; to: string}) => {
      mockFs.renameSync(
        from.replace(/^file:\/\//, ''),
        to.replace(/^file:\/\//, ''),
      );
    }),
    deleteAsync: jest.fn(async (target: string) => {
      const localPath = target.replace(/^file:\/\//, '');
      if (mockFs.existsSync(localPath)) mockFs.unlinkSync(localPath);
    }),
  };
});

const WBW_EN_DB = path.join(__dirname, '../../../data/wbw/wbw-en.db');
const originalFetch = global.fetch;

function makeChapterPayload(
  verses: Array<{
    verseKey: string;
    translations: string[];
  }>,
  totalPages = 1,
) {
  return {
    verses: verses.map(v => ({
      verse_key: v.verseKey,
      words: [
        ...v.translations.map((text, idx) => ({
          position: idx + 1,
          char_type_name: 'word',
          translation: {text},
        })),
        // Verse-end marker — must always be skipped
        {
          position: v.translations.length + 1,
          char_type_name: 'end',
          translation: {text: 'END'},
        },
      ],
    })),
    pagination: {total_pages: totalPages},
  };
}

function mockFetchJson(
  responder: (url: string) => {ok?: boolean; status?: number; body?: unknown},
): jest.Mock {
  const fn = jest.fn(async (url: string) => {
    const res = responder(String(url));
    const ok = res.ok ?? true;
    const status = res.status ?? (ok ? 200 : 500);
    return {
      ok,
      status,
      json: async () => res.body,
    };
  });
  global.fetch = fn as unknown as typeof fetch;
  return fn;
}

let service: WBWDataService;

beforeEach(async () => {
  await resetDatabases();
  mockDocDir = null;
  mockDownloadImpl.mockReset();

  registerAssetFile(require('../../../data/wbw/wbw-en.db'), WBW_EN_DB);
  service = new WBWDataService();
  await service.initialize();
});

afterEach(async () => {
  await service.resetForTesting();
  global.fetch = originalFetch;
  await resetDatabases();
});

describe('WBWDataService multi-language support', () => {
  it('en uses bundled wbw-en.db fast path with zero network fetches', async () => {
    const fetchMock = mockFetchJson(() => ({body: {}}));
    service.setLanguageOverride('en');

    const words = await service.getVerseWords('1:1');
    expect(words).toHaveLength(4);
    expect(words[0].translation).toBe('In (the) name');
    expect(words[0].translationLanguage).toBe('en');
    expect(service.isVerseLocalized('1:1')).toBe(true);
    expect(service.getVerseLanguage('1:1')).toBe('en');
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('ar stays completely untouched on bundled wbw-en.db with zero fetches and no cache DB', async () => {
    const fetchMock = mockFetchJson(() => ({body: {}}));
    service.setLanguageOverride('ar');

    expect(service.getActiveLanguage()).toBe('en');
    expect(service.isVerseLocalized('1:1')).toBe(true);
    const words = await service.getVerseWords('1:1');
    expect(words).toHaveLength(4);
    expect(words[0].translation).toBe('In (the) name');
    expect(words[0].translationLanguage).toBe('en');
    expect(fetchMock).not.toHaveBeenCalled();
    expect(fs.existsSync(path.join(databaseDir(), 'wbw-cache-ar.db'))).toBe(
      false,
    );
  });

  it.each(['fr', 'ru', 'de', 'ms', 'es', 'bs', 'nl', 'sw', 'ha', 'uz', 'ml'])(
    'unsupported shipped locale "%s" stays on bundled fast path with zero fetches',
    async locale => {
      const fetchMock = mockFetchJson(() => ({body: {}}));
      service.setLanguageOverride(locale);

      expect(service.getActiveLanguage()).toBe('en');
      const words = await service.getVerseWords('1:1');
      expect(words[0].translation).toBe('In (the) name');
      expect(words[0].translationLanguage).toBe('en');
      expect(fetchMock).not.toHaveBeenCalled();
    },
  );

  it.each<[WbwOnDemandLanguageCode, string[], string[]]>([
    [
      'ur',
      [
        'ساتھ نام',
        'اللہ کے',
        'جو بے حد مہربان ہے',
        'بار بار رحم فرمانے والا ہے',
      ],
      ['سب تعریف', 'اللہ کے لیے ہے', 'جو رب ہے', 'تمام جہانوں کا'],
    ],
    [
      'id',
      ['dengan nama', 'Allah', 'Maha Pengasih', 'Maha Penyayang'],
      ['pujian', 'bagi Allah', 'Tuhan', 'alam semesta'],
    ],
    [
      'bn',
      ['নামে', 'আল্লাহ (র)', 'পরম করুণাময়', 'অসীম দয়ালু'],
      ['সকল প্রশংসা', 'আল্লাহ্‌রই জন্য', '(যিনি) রব', 'সারা জগতের'],
    ],
    [
      'tr',
      ['adıyla', "Allah'ın", 'Rahman', 'Rahim'],
      ['hamdolsun', "Allah'a", 'Rabbi', 'Alemlerin'],
    ],
    [
      'fa',
      ['به نام', 'خداوند', 'بخشنده', 'مهربان'],
      ['ستايش', 'براي خداوند', 'پروردگار', 'جهانيان'],
    ],
    [
      'hi',
      ['साथ नाम', 'अल्लाह के', 'जो बहुत मेहरबान', 'निहायत रहम करने वाला है'],
      ['सब तारीफ़', 'अल्लाह के लिए है', 'जो रब है', 'तमाम जहानों का'],
    ],
    [
      'ta',
      ['பெயரால்', 'அல்லாஹ்வின்', 'பேரருளாளன்', 'பேரன்பாளன்'],
      ['எல்லாப் புகழும்', 'அல்லாஹ்விற்கே', 'இறைவன்', 'அகிலத்தார்களின்'],
    ],
  ])(
    'fetches, persists to wbw-cache-%s.db, serves same-surah cache hits, and survives relaunch offline',
    async (lang, v1Glosses, v2Glosses) => {
      const fetchMock = mockFetchJson(url => {
        expect(url).toBe(
          `${WBW_QURAN_API_BASE}/verses/by_chapter/1?language=${lang}&words=true&per_page=50&page=1&word_fields=text_uthmani`,
        );
        return {
          body: makeChapterPayload([
            {verseKey: '1:1', translations: v1Glosses},
            {verseKey: '1:2', translations: v2Glosses},
          ]),
        };
      });

      const listener = jest.fn();
      const unsub = service.subscribeCacheChanges(listener);
      service.setLanguageOverride(lang);

      // First verse of chapter 1 triggers exactly 1 fetch
      const v1 = await service.getVerseWords('1:1');
      expect(fetchMock).toHaveBeenCalledTimes(1);
      expect(v1.map(w => w.translation)).toEqual(v1Glosses);
      expect(v1.every(w => w.translationLanguage === lang)).toBe(true);
      expect(v1[0].textUthmani).toBeTruthy();
      expect(v1[0].transliteration).toBeTruthy();
      expect(service.isVerseLocalized('1:1')).toBe(true);
      expect(service.getVerseLanguage('1:1')).toBe(lang);
      expect(listener).toHaveBeenCalled();

      // Second verse in same chapter hits SQLite cache — 0 additional fetches
      const v2 = await service.getVerseWords('1:2');
      expect(fetchMock).toHaveBeenCalledTimes(1);
      expect(v2.map(w => w.translation)).toEqual(v2Glosses);
      expect(v2.every(w => w.translationLanguage === lang)).toBe(true);

      // Sync cache lookup returns localized glosses immediately
      expect(
        service.getVerseWordsCached('1:1')?.map(w => w.translation),
      ).toEqual(v1Glosses);
      unsub();

      // Simulate app relaunch while offline: close handles, new service instance
      await closeOpenDatabases();
      const offlineFetch = jest.fn(async () => {
        throw new Error('Network unreachable');
      });
      global.fetch = offlineFetch as unknown as typeof fetch;

      const relaunched = new WBWDataService();
      await relaunched.initialize();
      relaunched.setLanguageOverride(lang);

      const persistedV1 = await relaunched.getVerseWords('1:1');
      const persistedV2 = await relaunched.getVerseWords('1:2');
      expect(persistedV1.map(w => w.translation)).toEqual(v1Glosses);
      expect(persistedV2.map(w => w.translation)).toEqual(v2Glosses);
      expect(offlineFetch).not.toHaveBeenCalled();
      await relaunched.resetForTesting();
    },
  );

  it('deduplicates concurrent surah fetches and handles multi-page chapters while keeping transliteration fixes', async () => {
    const fetchMock = mockFetchJson(url => {
      if (url.includes('by_chapter/2') && url.includes('page=1')) {
        return {
          body: makeChapterPayload(
            [
              {
                verseKey: '2:1',
                translations: ['الم'],
              },
            ],
            2,
          ),
        };
      }
      if (url.includes('by_chapter/2') && url.includes('page=2')) {
        return {
          body: makeChapterPayload(
            [
              {
                verseKey: '2:57',
                translations: Array.from(
                  {length: 19},
                  (_, i) => `اردو-${i + 1}`,
                ),
              },
            ],
            2,
          ),
        };
      }
      throw new Error(`Unexpected URL: ${url}`);
    });

    service.setLanguageOverride('ur');

    // Concurrent requests for two verses in chapter 2 -> only 1 paginated fetch (2 pages total)
    const [v1, v57] = await Promise.all([
      service.getVerseWords('2:1'),
      service.getVerseWords('2:57'),
    ]);

    expect(fetchMock).toHaveBeenCalledTimes(2);
    expect(v1[0].translation).toBe('الم');
    expect(v57[9].translation).toBe('اردو-10');
    // WBW_TRANSLITERATION_FIXES['2:57:10'] must survive localization overlay!
    expect(v57[9].transliteration).toBe('ṭayyibāti');
  });

  it('serializes concurrent SQLite cache writes for two different surahs without transaction errors', async () => {
    mockFetchJson(url => {
      if (url.includes('by_chapter/112')) {
        return {
          body: makeChapterPayload([
            {
              verseKey: '112:1',
              translations: ['کہہ دیجیے', 'وہ', 'اللہ', 'ایک ہے'],
            },
          ]),
        };
      }
      if (url.includes('by_chapter/114')) {
        return {
          body: makeChapterPayload([
            {
              verseKey: '114:1',
              translations: [
                'کہہ دیجیے',
                'میں پناہ مانگتا ہوں',
                'رب کی',
                'لوگوں کے',
              ],
            },
          ]),
        };
      }
      throw new Error(`Unexpected URL: ${url}`);
    });

    service.setLanguageOverride('ur');
    const [s112, s114] = await Promise.all([
      service.getVerseWords('112:1'),
      service.getVerseWords('114:1'),
    ]);

    expect(s112[0].translation).toBe('کہہ دیجیے');
    expect(s114[0].translation).toBe('کہہ دیجیے');
  });

  it('falls back seamlessly to bundled wbw-en.db when offline and recovers on forceRetry', async () => {
    const warnSpy = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    const offlineFetch = jest.fn(async () => {
      throw new Error('Offline');
    });
    global.fetch = offlineFetch as unknown as typeof fetch;

    service.setLanguageOverride('ur');

    const fallback = await service.getVerseWords('1:1');
    expect(fallback).toHaveLength(4);
    expect(fallback[0].translation).toBe('In (the) name');
    expect(fallback[0].translationLanguage).toBe('en');
    expect(service.isVerseLocalized('1:1')).toBe(false);
    expect(service.getVerseLanguage('1:1')).toBe('en');
    expect(offlineFetch).toHaveBeenCalledTimes(1);

    // Cooldown prevents hammering network immediately on next verse in same chapter
    const fallback2 = await service.getVerseWords('1:2');
    expect(fallback2[0].translation).toBe('All praises and thanks');
    expect(offlineFetch).toHaveBeenCalledTimes(1);

    // Once online again, forceRetry fetches & persists cleanly
    mockFetchJson(() => ({
      body: makeChapterPayload([
        {
          verseKey: '1:1',
          translations: [
            'ساتھ نام',
            'اللہ کے',
            'جو بے حد مہربان ہے',
            'بار بار رحم فرمانے والا ہے',
          ],
        },
      ]),
    }));

    const loaded = await service.ensureChapterLoaded(1, 'ur', {
      forceRetry: true,
    });
    expect(loaded).toBe(true);
    const recovered = await service.getVerseWords('1:1');
    expect(recovered[0].translation).toBe('ساتھ نام');
    expect(recovered[0].translationLanguage).toBe('ur');
    warnSpy.mockRestore();
  });

  it('sanitizes U+FFFD and empty per-word glosses by falling back per word to bundled English', async () => {
    mockFetchJson(() => ({
      body: makeChapterPayload([
        {
          verseKey: '1:1',
          translations: [
            'ساتھ نام',
            'bad\uFFFDtext',
            '',
            'بار بار رحم فرمانے والا ہے',
          ],
        },
      ]),
    }));

    service.setLanguageOverride('ur');
    const words = await service.getVerseWords('1:1');
    expect(words[0].translation).toBe('ساتھ نام');
    expect(words[0].translationLanguage).toBe('ur');
    // Damaged or missing individual words fall back to bundled English
    expect(words[1].translation).toBe('(of) Allah');
    expect(words[1].translationLanguage).toBe('en');
    expect(words[2].translation).toBe('the Most Gracious');
    expect(words[2].translationLanguage).toBe('en');
    expect(words[3].translation).toBe('بار بار رحم فرمانے والا ہے');
    expect(words[3].translationLanguage).toBe('ur');
  });

  it('getVerseWordsLocal never triggers network fetches and returns bundled fallback until cached', async () => {
    const fetchMock = mockFetchJson(() => ({
      body: makeChapterPayload([
        {
          verseKey: '1:1',
          translations: [
            'dengan nama',
            'Allah',
            'Maha Pengasih',
            'Maha Penyayang',
          ],
        },
      ]),
    }));

    service.setLanguageOverride('id');
    const localBefore = await service.getVerseWordsLocal('1:1');
    expect(fetchMock).not.toHaveBeenCalled();
    expect(localBefore[0].translation).toBe('In (the) name');
    expect(localBefore[0].translationLanguage).toBe('en');

    await service.ensureChapterLoaded(1, 'id');
    const localAfter = await service.getVerseWordsLocal('1:1');
    expect(localAfter[0].translation).toBe('dengan nama');
    expect(localAfter[0].translationLanguage).toBe('id');
  });

  it('supports optional hosted R2 full language packs (wbw-<lang>.db) with zero Quran.com API fetches', async () => {
    const fetchMock = mockFetchJson(() => ({body: {}}));
    // Point mock FileSystem.documentDirectory so `${docDir}SQLite/` IS mockExpoSqlite's databaseDir()
    const dbRoot = databaseDir();
    const fakeDoc = path.dirname(dbRoot);
    const sqliteLink = path.join(fakeDoc, 'SQLite');
    if (fs.existsSync(sqliteLink))
      fs.rmSync(sqliteLink, {recursive: true, force: true});
    fs.symlinkSync(dbRoot, sqliteLink);
    mockDocDir = `file://${fakeDoc}/`;

    service.configureRemoteBaseUrl('https://cdn.thebayaan.com/wbw/');
    expect(service.getRemotePackUrl('ur')).toBe(
      'https://cdn.thebayaan.com/wbw/wbw-ur.db',
    );

    mockDownloadImpl.mockImplementation(
      async (_url: string, target: string) => {
        const localTarget = target.replace(/^file:\/\//, '');
        const packDb = new Database(localTarget);
        packDb.exec(`
        CREATE TABLE words (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          verse_key TEXT NOT NULL,
          position INTEGER NOT NULL,
          text_uthmani TEXT,
          text_indopak TEXT,
          translation TEXT NOT NULL,
          transliteration TEXT,
          audio_url TEXT
        );
      `);
        const insert = packDb.prepare(
          'INSERT INTO words (verse_key, position, translation) VALUES (?, ?, ?)',
        );
        insert.run('1:1', 1, 'ساتھ نام (R2)');
        insert.run('1:1', 2, 'اللہ کے (R2)');
        insert.run('1:1', 3, 'نہایت مہربان (R2)');
        insert.run('1:1', 4, 'رحم والا (R2)');
        packDb.close();
        return {status: 200, uri: target};
      },
    );

    const listener = jest.fn();
    service.subscribeCacheChanges(listener);
    service.setLanguageOverride('ur');

    const ok = await service.downloadLanguagePack('ur');
    expect(ok).toBe(true);
    expect(mockDownloadImpl).toHaveBeenCalledWith(
      'https://cdn.thebayaan.com/wbw/wbw-ur.db',
      expect.stringContaining('wbw-ur.db.tmp'),
    );
    expect(listener).toHaveBeenCalled();

    const words = await service.getVerseWords('1:1');
    expect(words[0].translation).toBe('ساتھ نام (R2)');
    expect(words[0].translationLanguage).toBe('ur');
    expect(fetchMock).not.toHaveBeenCalled();

    if (fs.existsSync(sqliteLink)) fs.unlinkSync(sqliteLink);
  });
});
