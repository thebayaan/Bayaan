// @ai-generated
// The verse data every reading surface shares is rebuilt when the selected
// translation is applied. The rebuild is now asked for by the app (startup,
// every change of the setting) as well as by the player, so:
//  - every rebuild is counted, for the screens that hold verse objects;
//  - the latest request wins, whatever order the database reads finish in;
//  - the Mushaf list view's page cache is dropped with the old arrays (it
//    kept the previous translation's text on every page already visited),
//    and when the pages change lines (Madani 1441 sets them on the 1441H
//    print's, where 18 surah titles stand on another page).

const mockGetAllVerses = jest.fn();
jest.mock('@/services/translation/TranslationDbService', () => ({
  translationDbService: {
    getAllVerses: (...args: unknown[]) => mockGetAllVerses(...args),
  },
}));
const mockLines = {layout: '1421' as '1421' | '1441'};
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    // The 1441H print's lines open page 77 with an-Nisa's title; the 1421H
    // lines end page 76 with it.
    getPageLines: (page: number) =>
      page === 77 && mockLines.layout === '1441'
        ? [{line_type: 'surah_name', surah_number: 4}]
        : [],
    get servedLineLayout() {
      return mockLines.layout;
    },
  },
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: (page: number) =>
      page === 1 ? ['1:1', '1:2'] : page === 77 ? ['4:1', '4:2'] : [],
  },
}));

interface Isolated {
  rebuildEnhancedVerses: typeof import('../enhancedVerseData').rebuildEnhancedVerses;
  enhancedVersesBySurah: typeof import('../enhancedVerseData').enhancedVersesBySurah;
  getEnhancedVersesVersion: typeof import('../enhancedVersesVersion').getEnhancedVersesVersion;
  getReadingPageItems: typeof import('../mushafPageVerses').getReadingPageItems;
  getTranslationTextRaw: typeof import('../translationLookup').getTranslationTextRaw;
}

function loadIsolated(): Isolated {
  let loaded: Isolated | undefined;
  jest.isolateModules(() => {
    loaded = {
      rebuildEnhancedVerses: require('../enhancedVerseData')
        .rebuildEnhancedVerses,
      enhancedVersesBySurah: require('../enhancedVerseData')
        .enhancedVersesBySurah,
      getEnhancedVersesVersion: require('../enhancedVersesVersion')
        .getEnhancedVersesVersion,
      getReadingPageItems: require('../mushafPageVerses').getReadingPageItems,
      getTranslationTextRaw: require('../translationLookup')
        .getTranslationTextRaw,
    };
  });
  if (!loaded) throw new Error('modules not loaded');
  return loaded;
}

/** A database read that finishes when the test says so. */
function deferredRead(): {
  promise: Promise<Record<string, string>>;
  resolve: (map: Record<string, string>) => void;
} {
  let resolve: (map: Record<string, string>) => void = () => undefined;
  const promise = new Promise<Record<string, string>>(r => {
    resolve = r;
  });
  return {promise, resolve};
}

const firstVerse = (m: Isolated): string | undefined =>
  m.enhancedVersesBySurah[1][0].translation;

beforeEach(() => {
  mockGetAllVerses.mockReset();
  mockLines.layout = '1421';
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});

afterEach(() => {
  jest.restoreAllMocks();
});

describe('rebuildEnhancedVerses', () => {
  it('counts a rebuild, and nothing when the translation is already applied', async () => {
    const m = loadIsolated();
    const before = m.getEnhancedVersesVersion();
    // Clear Quran, the one bundled translation, is applied at load.
    expect(firstVerse(m)).toBe(
      'In the Name of Allah—the Most Compassionate, Most Merciful.',
    );
    expect(await m.rebuildEnhancedVerses('clear-quran')).toBe(false);
    expect(m.getEnhancedVersesVersion()).toBe(before);

    mockGetAllVerses.mockResolvedValue({'1:1': 'urdu 1:1'});
    expect(await m.rebuildEnhancedVerses('ur.jalandhry')).toBe(true);
    expect(m.getEnhancedVersesVersion()).toBe(before + 1);

    expect(await m.rebuildEnhancedVerses('clear-quran')).toBe(true);
    expect(m.getEnhancedVersesVersion()).toBe(before + 2);
    expect(await m.rebuildEnhancedVerses('clear-quran')).toBe(false);
    expect(m.getEnhancedVersesVersion()).toBe(before + 2);
  });

  it('counts a downloaded translation once it has been read', async () => {
    const m = loadIsolated();
    const before = m.getEnhancedVersesVersion();
    const read = deferredRead();
    mockGetAllVerses.mockReturnValue(read.promise);
    const pending = m.rebuildEnhancedVerses('ur.jalandhry');
    expect(m.getEnhancedVersesVersion()).toBe(before);
    read.resolve({'1:1': 'urdu 1:1'});
    expect(await pending).toBe(true);
    expect(m.getEnhancedVersesVersion()).toBe(before + 1);
    expect(firstVerse(m)).toBe('urdu 1:1');
    expect(m.getTranslationTextRaw('1:1', 'ur.jalandhry')).toBe('urdu 1:1');
  });

  it('a slow read that finishes late does not put an older choice back', async () => {
    const m = loadIsolated();
    const read = deferredRead();
    mockGetAllVerses
      .mockReturnValueOnce(read.promise)
      .mockResolvedValueOnce({'1:1': 'french 1:1'});
    // The reader picks a downloaded translation, then another before the
    // first one has been read.
    const slow = m.rebuildEnhancedVerses('ur.jalandhry');
    expect(await m.rebuildEnhancedVerses('fr.hamidullah')).toBe(true);
    const version = m.getEnhancedVersesVersion();

    read.resolve({'1:1': 'urdu 1:1'});
    expect(await slow).toBe(false);
    expect(firstVerse(m)).toBe('french 1:1');
    expect(m.getEnhancedVersesVersion()).toBe(version);
    expect(m.getTranslationTextRaw('1:1', 'ur.jalandhry')).toBe('');
  });

  it('going back to the applied translation cancels a read in progress', async () => {
    const m = loadIsolated();
    const applied = firstVerse(m);
    const read = deferredRead();
    mockGetAllVerses.mockReturnValue(read.promise);
    const slow = m.rebuildEnhancedVerses('ur.jalandhry');
    expect(await m.rebuildEnhancedVerses('clear-quran')).toBe(false);
    read.resolve({'1:1': 'urdu 1:1'});
    expect(await slow).toBe(false);
    expect(firstVerse(m)).toBe(applied);
  });

  it('two requests for the translation being read share one read', async () => {
    const m = loadIsolated();
    const read = deferredRead();
    mockGetAllVerses.mockReturnValue(read.promise);
    const first = m.rebuildEnhancedVerses('ur.jalandhry');
    const second = m.rebuildEnhancedVerses('ur.jalandhry');
    read.resolve({'1:1': 'urdu 1:1'});
    expect(await first).toBe(true);
    expect(await second).toBe(true);
    expect(mockGetAllVerses).toHaveBeenCalledTimes(1);
    expect(firstVerse(m)).toBe('urdu 1:1');
  });

  it('picking a translation again after choosing another reads it afresh', async () => {
    const m = loadIsolated();
    const firstRead = deferredRead();
    const secondRead = deferredRead();
    mockGetAllVerses
      .mockReturnValueOnce(firstRead.promise)
      .mockReturnValueOnce(secondRead.promise);
    const first = m.rebuildEnhancedVerses('ur.jalandhry');
    await m.rebuildEnhancedVerses('clear-quran');
    // The first read is still running and has been superseded: joining it
    // would leave Clear Quran on screen under the Urdu translation's name.
    const second = m.rebuildEnhancedVerses('ur.jalandhry');
    firstRead.resolve({'1:1': 'urdu 1:1'});
    secondRead.resolve({'1:1': 'urdu 1:1'});
    expect(await first).toBe(false);
    expect(await second).toBe(true);
    expect(firstVerse(m)).toBe('urdu 1:1');
  });
});

describe('getReadingPageItems', () => {
  it('gives a page its verses in the translation applied since it was last read', async () => {
    const m = loadIsolated();
    const translationOf = (): (string | undefined)[] =>
      m
        .getReadingPageItems(1)
        .map(item => (item.type === 'verse' ? item.verse.translation : null))
        .filter((text): text is string => text !== null);

    expect(translationOf()).toEqual([
      'In the Name of Allah—the Most Compassionate, Most Merciful.',
      'All praise is for Allah—Lord of all worlds,',
    ]);
    // Unchanged data: the same cached items.
    expect(m.getReadingPageItems(1)).toBe(m.getReadingPageItems(1));

    mockGetAllVerses.mockResolvedValue({'1:1': 'urdu 1:1', '1:2': 'urdu 1:2'});
    await m.rebuildEnhancedVerses('ur.jalandhry');
    expect(translationOf()).toEqual(['urdu 1:1', 'urdu 1:2']);
  });

  it('recomputes cached page items when the served line layout switches', () => {
    const m = loadIsolated();
    const headers = (): number[] =>
      m
        .getReadingPageItems(77)
        .flatMap(item =>
          item.type === 'surah_header' ? [item.surahNumber] : [],
        );

    // List view always places Surah 4's header above 4:1 on page 77 in both
    // 1421 and 1441 layouts; switching servedLineLayout still invalidates the
    // cached ReadingPageItem[] array.
    expect(headers()).toEqual([4]);
    const on1421 = m.getReadingPageItems(77);
    // Madani 1441.
    mockLines.layout = '1441';
    const on1441 = m.getReadingPageItems(77);
    expect(headers()).toEqual([4]);
    expect(on1441).not.toBe(on1421);
    // Back on the 1421H lines: recomputes fresh items matching 1421.
    mockLines.layout = '1421';
    expect(headers()).toEqual([4]);
    expect(m.getReadingPageItems(77)).toEqual(on1421);
  });
});
