/**
 * Regression tests for GitHub #482: proves that per-page/per-line caches across
 * the Mushaf services remain strictly bounded across 60+ page turns, Skia
 * builders/data buffers are disposed promptly, and loading unannotated surahs
 * does not churn verseAnnotationsStore object references.
 */
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';

const mockSkiaState = {
  builders: [] as Array<{disposed: boolean}>,
  dataBuffers: [] as Array<{disposed: boolean}>,
};

jest.mock('@shopify/react-native-skia', () => {
  const makeBuilder = () => {
    const tracker = {disposed: false};
    mockSkiaState.builders.push(tracker);
    const builder: Record<string, jest.Mock> = {
      reset: jest.fn(() => builder),
      pushStyle: jest.fn(() => builder),
      addText: jest.fn(() => builder),
      pop: jest.fn(() => builder),
      build: jest.fn(() => ({
        layout: jest.fn(),
        getLongestLine: jest.fn(() => 200),
        dispose: jest.fn(),
      })),
      dispose: jest.fn(() => {
        tracker.disposed = true;
      }),
    };
    return builder;
  };
  return {
    Skia: {
      ParagraphBuilder: {Make: jest.fn(() => makeBuilder())},
      Data: {
        fromURI: jest.fn(async () => {
          const tracker = {disposed: false};
          mockSkiaState.dataBuffers.push(tracker);
          return {
            dispose: jest.fn(() => {
              tracker.disposed = true;
            }),
          };
        }),
        fromBytes: jest.fn(() => {
          const tracker = {disposed: false};
          mockSkiaState.dataBuffers.push(tracker);
          return {
            dispose: jest.fn(() => {
              tracker.disposed = true;
            }),
          };
        }),
      },
      Typeface: {
        MakeFreeTypeFaceFromData: jest.fn(() => ({family: 'mock-tf'})),
      },
    },
    TextAlign: {Left: 0, Right: 1, Center: 2},
    TextDirection: {RTL: 0, LTR: 1},
    TextHeightBehavior: {DisableAll: 3},
  };
});

jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///mock-docs/',
  getInfoAsync: jest.fn(async () => ({exists: true, size: 1024})),
  makeDirectoryAsync: jest.fn(async () => undefined),
  downloadAsync: jest.fn(async () => ({status: 200})),
  deleteAsync: jest.fn(async () => undefined),
  readDirectoryAsync: jest.fn(async () => []),
}));

jest.mock('expo-file-system', () => ({
  File: jest.fn().mockImplementation(() => ({
    bytes: jest.fn(async () => new Uint8Array([0, 1, 2, 3])),
  })),
}));

jest.mock('../QCFColorPalette', () => ({
  withQCFDarkPalette: (bytes: Uint8Array) => bytes,
  withoutQCFColor: (bytes: Uint8Array) => bytes,
}));

jest.mock('@/services/mushaf/MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {
    getPageLayout: () => undefined,
    setPageLayout: () => undefined,
  },
}));

const mockWordsByPageLine = new Map<
  string,
  Array<{
    word_index: number;
    surah_number: number;
    ayah_number: number;
    word_position_in_verse: number;
    text: string;
    is_verse_end: boolean;
  }>
>();

jest.mock('../DigitalKhattDataService', () => {
  let cacheVersion = 1;
  return {
    BASMALLAH_TEXT: 'بِسْمِ ٱللَّهِ',
    digitalKhattDataService: {
      initialized: true,
      rewayah: 'hafs',
      getCacheVersion: () => cacheVersion,
      bumpVersion: () => {
        cacheVersion += 1;
      },
      getPageLines: (page: number) =>
        Array.from({length: 15}, (_, i) => ({
          page_number: page,
          line_number: i + 1,
          line_type: 'ayah',
          is_centered: 0,
          first_word_id: page * 1000 + i * 10,
          last_word_id: page * 1000 + i * 10 + 1,
          surah_number: 0,
        })),
      getWordText: (wordId: number) => `كلمة${wordId}`,
      getWordInfo: (wordId: number) => {
        const page = Math.floor(wordId / 1000);
        const surah = ((page - 1) % 114) + 1;
        const line = Math.floor((wordId % 1000) / 10) + 1;
        const pos = (wordId % 10) + 1;
        return {
          word_index: wordId,
          surah_number: surah,
          ayah_number: line,
          verseKey: `${surah}:${line}`,
          word_position_in_verse: pos,
          text: `كلمة${wordId}`,
          is_verse_end: pos === 2,
        };
      },
      getLineText: (page: number, lineNumber: number) =>
        `كلمة${page} نص${lineNumber} آية`,
      getLineWords: (page: number, lineNumber: number) => {
        const key = `${page}:${lineNumber}`;
        let words = mockWordsByPageLine.get(key);
        if (!words) {
          const surah = ((page - 1) % 114) + 1;
          const ayah = lineNumber;
          words = [
            {
              word_index: page * 1000 + lineNumber * 10,
              surah_number: surah,
              ayah_number: ayah,
              word_position_in_verse: 1,
              text: `كلمة${page}`,
              is_verse_end: false,
            },
            {
              word_index: page * 1000 + lineNumber * 10 + 1,
              surah_number: surah,
              ayah_number: ayah,
              word_position_in_verse: 2,
              text: `نص${lineNumber}`,
              is_verse_end: true,
            },
          ];
          mockWordsByPageLine.set(key, words);
        }
        return words;
      },
      getVerseWords: (verseKey: string) => {
        const [s, a] = verseKey.split(':').map(Number);
        return [
          {
            word_index: s * 1000 + a,
            surah_number: s,
            ayah_number: a,
            word_position_in_verse: 1,
            text: 'كلمة',
            is_verse_end: true,
          },
        ];
      },
    },
  };
});

jest.mock('@/store/mushafSettingsStore', () => {
  const state = {rewayah: 'hafs' as string};
  return {
    useMushafSettingsStore: {
      getState: () => state,
      setRewayah: (rewayah: string) => {
        state.rewayah = rewayah;
      },
    },
  };
});

const mockAnnotationsDb = {
  bookmarksBySurah: new Map<number, unknown[]>(),
  notesBySurah: new Map<number, unknown[]>(),
  highlightsBySurah: new Map<number, unknown[]>(),
};

jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {
    getAnnotationsForSurah: jest.fn(async (surah: number) => ({
      bookmarks: mockAnnotationsDb.bookmarksBySurah.get(surah) ?? [],
      notes: mockAnnotationsDb.notesBySurah.get(surah) ?? [],
      highlights: mockAnnotationsDb.highlightsBySurah.get(surah) ?? [],
    })),
  },
}));

import {
  MAX_QURAN_TEXT_CACHE_ENTRIES,
  quranTextService,
} from '../QuranTextService';
import {
  MAX_VERSE_MAP_LINE_ENTRIES,
  MAX_VERSE_MAP_PAGE_ENTRIES,
  mushafVerseMapService,
} from '../MushafVerseMapService';
import {
  MAX_VERSE_TAJWEED_CACHE_ENTRIES,
  clearVerseTajweedCache,
  getVerseTajweedMap,
} from '../DigitalKhattVerseTajweedService';
import {JustService} from '../JustificationService';
import {qcfFontLoader} from '../QCFFontLoader';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';

describe('Mushaf cache bounds and resource disposal (#482)', () => {
  beforeEach(() => {
    mockSkiaState.builders.length = 0;
    mockSkiaState.dataBuffers.length = 0;
    quranTextService.clearCaches();
    mushafVerseMapService.clear();
    JustService.clearPageLayoutCache();
    clearVerseTajweedCache();
    mockAnnotationsDb.bookmarksBySurah.clear();
    mockAnnotationsDb.notesBySurah.clear();
    mockAnnotationsDb.highlightsBySurah.clear();
  });

  it('bounds QuranTextService line caches across 60 page turns (900 lines)', () => {
    for (let page = 1; page <= 60; page++) {
      for (let line = 0; line < 15; line++) {
        quranTextService.getLineText(page, line);
        quranTextService.analyzeText(page, line);
      }
    }

    const svc = quranTextService as unknown as {
      lineTextCache: {size: number};
      lineTextInfoCache: {size: number};
    };
    expect(svc.lineTextCache.size).toBe(MAX_QURAN_TEXT_CACHE_ENTRIES);
    expect(svc.lineTextInfoCache.size).toBe(MAX_QURAN_TEXT_CACHE_ENTRIES);
  });

  it('bounds MushafVerseMapService line and page caches across 100 page turns', () => {
    for (let page = 1; page <= 100; page++) {
      mushafVerseMapService.getOrderedVerseKeysForPage(page);
      for (let line = 0; line < 15; line++) {
        mushafVerseMapService.getVerseSegments(page, line);
      }
    }

    const svc = mushafVerseMapService as unknown as {
      cache: {size: number};
      orderedVerseKeysCache: {size: number};
    };
    expect(svc.cache.size).toBe(MAX_VERSE_MAP_LINE_ENTRIES);
    expect(svc.orderedVerseKeysCache.size).toBe(MAX_VERSE_MAP_PAGE_ENTRIES);
  });

  it('bounds DigitalKhattVerseTajweedService cache across 400 verses', () => {
    const emptyTajweed = {};
    for (let i = 1; i <= 400; i++) {
      getVerseTajweedMap(`2:${i}`, emptyTajweed);
    }
    // Verify cache did not grow past MAX_VERSE_TAJWEED_CACHE_ENTRIES:
    // the earliest verse (2:1) was evicted, so a new call recomputes cleanly.
    const spy = jest.spyOn(
      require('../DigitalKhattDataService').digitalKhattDataService,
      'getVerseWords',
    );
    // Recent verse (2:400) is a cache hit -> no getVerseWords call
    getVerseTajweedMap('2:400', emptyTajweed);
    expect(spy).not.toHaveBeenCalled();
    // Evicted earliest verse (2:1) is a cache miss -> calls getVerseWords
    getVerseTajweedMap('2:1', emptyTajweed);
    expect(spy).toHaveBeenCalledTimes(1);
    expect(MAX_VERSE_TAJWEED_CACHE_ENTRIES).toBe(256);
    spy.mockRestore();
  });

  it('disposes ParagraphBuilder in JustService.getPageLayout and bounds layout partitions', () => {
    const fontMgr = {} as SkTypefaceFontProvider;

    // Simulate 8 distinct font-size/width ratio partitions (rotation/split-view churn)
    for (let p = 1; p <= 8; p++) {
      const ratio = 0.05 + p * 0.001;
      JustService.getPageLayout(p, ratio, fontMgr, 'DigitalKhattV2');
    }

    // Every ParagraphBuilder created by getPageLayout was disposed in finally
    expect(mockSkiaState.builders).toHaveLength(8);
    expect(mockSkiaState.builders.every(b => b.disposed)).toBe(true);

    // Oldest partitions (> 4) were evicted from in-memory cache while newest 4 remain
    expect(
      JustService.getCachedPageLayout(0.051, 1, 'DigitalKhattV2'),
    ).toBeUndefined();
    expect(
      JustService.getCachedPageLayout(0.058, 8, 'DigitalKhattV2'),
    ).toBeDefined();
  });

  it('disposes Skia.Data immediately after creating a QCF typeface', async () => {
    await qcfFontLoader.ensure(1, 'v4');
    await qcfFontLoader.ensure(2, 'v4-dark');

    expect(mockSkiaState.dataBuffers).toHaveLength(2);
    expect(mockSkiaState.dataBuffers.every(buf => buf.disposed)).toBe(true);
  });

  it('preserves verseAnnotationsStore references when loading unannotated surahs', async () => {
    useVerseAnnotationsStore.setState({
      loadedSurahs: new Set<number>(),
      bookmarkedVerseKeys: new Set<string>(),
      bookmarkRows: {},
      notedVerseKeys: new Set<string>(),
      noteRows: {},
      highlights: {},
      highlightRows: {},
    });

    const before = useVerseAnnotationsStore.getState();

    // Load 10 unannotated surahs as the user turns pages
    for (let surah = 1; surah <= 10; surah++) {
      await useVerseAnnotationsStore
        .getState()
        .loadAnnotationsForSurahs([surah]);
    }

    const afterUnannotated = useVerseAnnotationsStore.getState();
    // Every collection reference stays identical -> zero wasted SkiaPage re-renders
    expect(afterUnannotated.bookmarkedVerseKeys).toBe(
      before.bookmarkedVerseKeys,
    );
    expect(afterUnannotated.bookmarkRows).toBe(before.bookmarkRows);
    expect(afterUnannotated.notedVerseKeys).toBe(before.notedVerseKeys);
    expect(afterUnannotated.noteRows).toBe(before.noteRows);
    expect(afterUnannotated.highlights).toBe(before.highlights);
    expect(afterUnannotated.highlightRows).toBe(before.highlightRows);
    expect(afterUnannotated.loadedSurahs.size).toBe(10);

    // Loading a surah with a bookmark updates ONLY bookmarks, leaving notes & highlights intact
    mockAnnotationsDb.bookmarksBySurah.set(11, [
      {
        id: 'bm-1',
        verseKey: '11:1',
        surahNumber: 11,
        ayahNumber: 1,
        rewayah: 'hafs',
        createdAt: 1,
      },
    ]);
    await useVerseAnnotationsStore.getState().loadAnnotationsForSurahs([11]);
    const afterBookmark = useVerseAnnotationsStore.getState();
    expect(afterBookmark.bookmarkedVerseKeys.has('11:1')).toBe(true);
    expect(afterBookmark.notedVerseKeys).toBe(before.notedVerseKeys);
    expect(afterBookmark.highlights).toBe(before.highlights);
  });
});
