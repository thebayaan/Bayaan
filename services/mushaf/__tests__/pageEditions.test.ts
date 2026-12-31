// @ai-generated
/**
 * pageEditions.ts: the pages of the Madani (604) and IndoPak (610) editions,
 * and how a page of one is found in the other, on the real generated tables
 * (no DB, no data service). buildMushafLayout is wrapped in jest.fn, calling
 * through, so the tests can tell which calls build a layout; they count builds
 * in a module registry of their own, as the module keeps what it builds.
 */
import {buildMushafLayout} from '../mushafLayout';
import {
  PAGE_COUNT,
  type MushafLineLayout,
  type PageEdition,
} from '../mushafLineLayout';
import {loadVerseIndex} from '../mushafTables';
import {
  convertPage,
  firstVerseOfPage,
  headerSurahOfPage,
  INDOPAK_JUZ_START_VERSES,
  isPage,
  JUZ_START_VERSES,
  juzOfPage,
  juzStartPage,
  mostWordsPage,
  pageCount,
  pageOfVerse,
  surahStartPage,
} from '../pageEditions';
import {verseIndexOfWord} from '../wordStore';
import {getJuzForPage, JUZ_START_PAGES} from '@/utils/quranPages';

jest.mock('../mushafLayout', () => {
  const actual =
    jest.requireActual<typeof import('../mushafLayout')>('../mushafLayout');
  return {...actual, buildMushafLayout: jest.fn(actual.buildMushafLayout)};
});

type PageEditionsModule = typeof import('../pageEditions');
type MushafLayoutModule = typeof import('../mushafLayout');

const EDITIONS: readonly PageEdition[] = ['madani', 'indopak'];
const OTHER: Readonly<Record<PageEdition, PageEdition>> = {
  madani: 'indopak',
  indopak: 'madani',
};
// The lines each edition's pages are built from (pageEditions.ts).
const LINES: Readonly<Record<PageEdition, MushafLineLayout>> = {
  madani: '1421',
  indopak: 'indopak',
};

/** Pages 1 to the edition's last. */
const pagesOf = (edition: PageEdition) =>
  Array.from({length: PAGE_COUNT[edition]}, (_, i) => i + 1);

/** Each page's ayah words, in order, from the layout of the edition's lines. */
function wordsOfEachPage(edition: PageEdition): Map<number, number[]> {
  const words = new Map<number, number[]>();
  for (const [page, lines] of buildMushafLayout(LINES[edition]).pageLines) {
    const onPage: number[] = [];
    for (const line of lines) {
      if (line.line_type !== 'ayah') continue;
      for (let word = line.first_word_id; word <= line.last_word_id; word++) {
        onPage.push(word);
      }
    }
    words.set(page, onPage);
  }
  return words;
}

/** The page of each word, by word id. */
function pageOfEachWord(edition: PageEdition): number[] {
  const pages: number[] = [];
  for (const [page, words] of wordsOfEachPage(edition)) {
    for (const word of words) pages[word] = page;
  }
  return pages;
}

type Switch = (page: number, from: PageEdition, to: PageEdition) => number;

/** The page ten edition switches from `page` of `from` end on, each switch
 *  made by `step`: back in `from`. */
function tenSwitches(page: number, from: PageEdition, step: Switch): number {
  let at = page;
  let edition = from;
  for (let i = 0; i < 10; i++) {
    at = step(at, edition, OTHER[edition]);
    edition = OTHER[edition];
  }
  return at;
}

/** The same, keeping the anchor the first switch gives. */
function tenSwitchesWithAnchor(page: number, from: PageEdition): number {
  let at: {page: number; anchor: string | null} = {page, anchor: null};
  let edition = from;
  for (let i = 0; i < 10; i++) {
    at = convertPage(at.page, edition, OTHER[edition], at.anchor);
    edition = OTHER[edition];
  }
  return at.page;
}

// [page, page of the other edition, anchor]: the page holding most of the
// page's words, and the first verse of the page whose first word is on it.
const MADANI_TO_INDOPAK: [number, number, string][] = [
  [1, 1, '1:1'],
  [2, 2, '2:1'],
  [3, 3, '2:6'],
  [23, 23, '2:147'],
  [262, 262, '15:2'],
  [293, 292, '17:105'],
  [582, 586, '78:1'],
  [600, 606, '100:9'],
  [604, 610, '113:1'],
];
const INDOPAK_TO_MADANI: [number, number, string][] = [
  [3, 3, '2:6'],
  [293, 294, '18:5'],
  [582, 579, '76:6'],
  [586, 582, '78:1'],
  [600, 594, '90:1'],
  [604, 598, '96:18'],
  [605, 599, '98:7'],
  [609, 603, '109:3'],
  [610, 604, '113:1'],
];

describe('page counts', () => {
  it('number 604 Madani pages and 610 IndoPak pages', () => {
    expect(pageCount('madani')).toBe(604);
    expect(pageCount('indopak')).toBe(610);
    for (const edition of EDITIONS) {
      expect(pageCount(edition)).toBe(PAGE_COUNT[edition]);
    }
  });

  it('tell a page of the edition from a number that is not one', () => {
    for (const edition of EDITIONS) {
      expect(isPage(1, edition)).toBe(true);
      expect(isPage(pageCount(edition), edition)).toBe(true);
      const notPages = [
        0,
        -1,
        1.5,
        pageCount(edition) + 1,
        Number.NaN,
        Number.POSITIVE_INFINITY,
      ];
      for (const page of notPages) {
        expect(isPage(page, edition)).toBe(false);
      }
    }
    // Pages 605 to 610 are IndoPak's only.
    expect(isPage(605, 'madani')).toBe(false);
    expect(isPage(605, 'indopak')).toBe(true);
  });
});

describe('verses, surahs and the header', () => {
  it('put each verse on its page of the edition', () => {
    for (const edition of EDITIONS) {
      expect(pageOfVerse('1:1', edition)).toBe(1);
      expect(pageOfVerse('2:255', edition)).toBe(42);
      for (const key of ['2:999', '115:1', '', 'x']) {
        expect(pageOfVerse(key, edition)).toBeUndefined();
      }
    }
    expect(pageOfVerse('114:6', 'madani')).toBe(604);
    expect(pageOfVerse('114:6', 'indopak')).toBe(610);
  });

  it('give the first verse of a page: 2:146 on Madani page 23, 2:147 on IndoPak page 23', () => {
    expect(firstVerseOfPage(23, 'madani')).toBe('2:146');
    expect(firstVerseOfPage(23, 'indopak')).toBe('2:147');
    expect(firstVerseOfPage(604, 'madani')).toBe('112:1');
    expect(firstVerseOfPage(610, 'indopak')).toBe('113:1');
    expect(firstVerseOfPage(605, 'madani')).toBeUndefined();
    expect(firstVerseOfPage(0, 'indopak')).toBeUndefined();
  });

  it.each(EDITIONS)(
    'start each %s page with a verse on it whose verse before is on the page before',
    edition => {
      const index = loadVerseIndex();
      const wrong: string[] = [];
      for (const page of pagesOf(edition)) {
        const verse = firstVerseOfPage(page, edition) ?? '';
        // undefined for 1:1, the first verse.
        const before = index.keys[(index.byKey.get(verse) ?? 0) - 1];
        const beforeOn =
          before === undefined ? 0 : pageOfVerse(before, edition);
        if (pageOfVerse(verse, edition) !== page || beforeOn !== page - 1) {
          wrong.push(`${page}: ${verse}`);
        }
      }
      expect(wrong).toEqual([]);
    },
  );

  it('start each surah on the page of its first verse; surahs 99 to 114 on IndoPak pages 605 to 610', () => {
    for (const edition of EDITIONS) {
      for (let surah = 1; surah <= 114; surah++) {
        expect(surahStartPage(surah, edition)).toBe(
          pageOfVerse(`${surah}:1`, edition),
        );
      }
      expect(surahStartPage(0, edition)).toBeUndefined();
      expect(surahStartPage(115, edition)).toBeUndefined();
    }
    for (let surah = 99; surah <= 114; surah++) {
      expect(surahStartPage(surah, 'indopak')).toBeGreaterThanOrEqual(605);
      expect(surahStartPage(surah, 'indopak')).toBeLessThanOrEqual(610);
    }
  });

  it('name in the header the last surah to start on or before the page', () => {
    const madani = buildMushafLayout('1421');
    for (const page of pagesOf('madani')) {
      expect(headerSurahOfPage(page, 'madani')).toBe(madani.pageToSurah[page]);
    }
    const wrong: string[] = [];
    for (const page of pagesOf('indopak')) {
      let last = 0;
      for (let surah = 1; surah <= 114; surah++) {
        const start = surahStartPage(surah, 'indopak');
        if (start !== undefined && start <= page) last = surah;
      }
      const named = headerSurahOfPage(page, 'indopak');
      if (named !== last) wrong.push(`${page}: ${named}, not ${last}`);
    }
    expect(wrong).toEqual([]);
    // 112 to 114 start on Madani page 604, and 113 and 114 on IndoPak's 610.
    expect(headerSurahOfPage(604, 'madani')).toBe(114);
    expect(headerSurahOfPage(610, 'indopak')).toBe(114);
    expect(headerSurahOfPage(605, 'madani')).toBeUndefined();
    expect(headerSurahOfPage(611, 'indopak')).toBeUndefined();
  });

  it('put 1,401 of the 6,236 verses on another page number, and start 59 of the 114 surahs on the same one', () => {
    const {keys} = loadVerseIndex();
    expect(keys).toHaveLength(6236);
    const moved = keys.filter(
      key => pageOfVerse(key, 'madani') !== pageOfVerse(key, 'indopak'),
    );
    expect(moved).toHaveLength(1401);
    let same = 0;
    for (let surah = 1; surah <= 114; surah++) {
      if (
        surahStartPage(surah, 'madani') === surahStartPage(surah, 'indopak')
      ) {
        same += 1;
      }
    }
    expect(same).toBe(59);
  });
});

describe('juz', () => {
  it('defines 30 distinct valid start verses in ascending Quran order matching SURAH_TO_JUZ', () => {
    const quran = require('@/data/quran.json') as Record<
      string,
      {id: number; verse_key: string; surah_number: number; ayah_number: number}
    >;
    const {SURAH_TO_JUZ} = require('@/data/juzData') as {
      SURAH_TO_JUZ: Record<number, number>;
    };
    const byKey = new Map(Object.values(quran).map(v => [v.verse_key, v]));
    expect(JUZ_START_VERSES).toHaveLength(30);
    let prevId = 0;
    JUZ_START_VERSES.forEach((key, j) => {
      const verse = byKey.get(key);
      expect(verse).toBeDefined();
      expect(verse!.id).toBeGreaterThan(prevId);
      prevId = verse!.id;
      if (verse!.ayah_number === 1) {
        expect(SURAH_TO_JUZ[verse!.surah_number]).toBe(j + 1);
      }
    });
  });

  it('keep the Madani table, which the start verses give too', () => {
    expect(JUZ_START_VERSES.map(verse => pageOfVerse(verse, 'madani'))).toEqual(
      [...JUZ_START_PAGES],
    );
    JUZ_START_PAGES.forEach((page, j) => {
      expect(juzStartPage(j + 1, 'madani')).toBe(page);
    });
    const wrong = pagesOf('madani').filter(
      page => juzOfPage(page, 'madani') !== getJuzForPage(page),
    );
    expect(wrong).toEqual([]);
  });

  it('start the IndoPak juz on the verses of its own paras, each at the top of a page', () => {
    // IndoPak's pages follow the South Asian division, which starts seven
    // juz on other verses than the Madani pages do.
    expect(
      INDOPAK_JUZ_START_VERSES.flatMap((verse, j) =>
        verse === JUZ_START_VERSES[j] ? [] : [`${j + 1} ${verse}`],
      ),
    ).toEqual([
      '4 3:92',
      '7 5:83',
      '11 9:94',
      '14 15:2',
      '20 27:60',
      '21 29:45',
      '23 36:22',
    ]);
    const starts = [
      1, 22, 42, 62, 82, 102, 122, 142, 162, 182, 202, 222, 242, 262, 282, 302,
      322, 342, 362, 382, 402, 422, 442, 462, 482, 502, 522, 542, 562, 586,
    ];
    expect(
      INDOPAK_JUZ_START_VERSES.map((_, j) => juzStartPage(j + 1, 'indopak')),
    ).toEqual(starts);
    // Each opens its page, and every juz but the first and the last two
    // takes 20 pages.
    expect(starts.map(page => firstVerseOfPage(page, 'indopak'))).toEqual([
      ...INDOPAK_JUZ_START_VERSES,
    ]);
    expect(
      starts.map(
        (page, j) => (starts[j + 1] ?? pageCount('indopak') + 1) - page,
      ),
    ).toEqual([21, ...Array.from({length: 27}, () => 20), 24, 25]);
    // Three start on another page number than in the Madani edition.
    expect(
      starts.flatMap((page, j) =>
        page === JUZ_START_PAGES[j] ? [] : [[j + 1, JUZ_START_PAGES[j], page]],
      ),
    ).toEqual([
      [7, 121, 122],
      [11, 201, 202],
      [30, 582, 586],
    ]);
    // Each juz runs from its first page to the page before the next one's.
    starts.forEach((page, j) => {
      expect(juzOfPage(page, 'indopak')).toBe(j + 1);
      if (j > 0) expect(juzOfPage(page - 1, 'indopak')).toBe(j);
    });
    // The Madani start verses of juz 7, 11, 14 and 20 are on the page before
    // the IndoPak juz starts, which is still in the juz before.
    const early = [7, 11, 14, 20].map(juz =>
      pageOfVerse(JUZ_START_VERSES[juz - 1], 'indopak'),
    );
    expect(early).toEqual([121, 201, 261, 381]);
    expect(early.map(page => juzOfPage(page ?? 0, 'indopak'))).toEqual([
      6, 10, 13, 19,
    ]);
    for (const page of [582, 583, 584, 585]) {
      expect(juzOfPage(page, 'indopak')).toBe(29);
    }
    expect(juzOfPage(586, 'indopak')).toBe(30);
    expect(juzOfPage(610, 'indopak')).toBe(30);
    // At least juz 1; juz 30 past the last page.
    expect(juzOfPage(0, 'indopak')).toBe(1);
    expect(juzOfPage(611, 'indopak')).toBe(30);
  });

  it('start no juz but 1 to 30', () => {
    for (const edition of EDITIONS) {
      for (const juz of [0, 31, -1, 1.5, Number.NaN]) {
        expect(juzStartPage(juz, edition)).toBeUndefined();
      }
    }
  });
});

describe('mostWordsPage', () => {
  it('gives the page with the most words, and the lower page on a tie', () => {
    expect(
      mostWordsPage(
        new Map([
          [5, 10],
          [4, 10],
        ]),
      ),
    ).toBe(4);
    expect(
      mostWordsPage(
        new Map([
          [4, 10],
          [5, 10],
        ]),
      ),
    ).toBe(4);
    expect(
      mostWordsPage(
        new Map([
          [7, 3],
          [8, 9],
          [9, 2],
        ]),
      ),
    ).toBe(8);
    expect(mostWordsPage(new Map([[9, 1]]))).toBe(9);
    expect(mostWordsPage(new Map())).toBe(0);
  });
});

describe('convertPage', () => {
  it.each(MADANI_TO_INDOPAK)(
    'takes Madani page %i to IndoPak page %i, anchored on %s, and back',
    (page, indopak, anchor) => {
      expect(convertPage(page, 'madani', 'indopak')).toEqual({
        page: indopak,
        anchor,
      });
      expect(convertPage(indopak, 'indopak', 'madani', anchor)).toEqual({
        page,
        anchor,
      });
    },
  );

  it.each(INDOPAK_TO_MADANI)(
    'takes IndoPak page %i to Madani page %i, anchored on %s, and back',
    (page, madani, anchor) => {
      expect(convertPage(page, 'indopak', 'madani')).toEqual({
        page: madani,
        anchor,
      });
      expect(convertPage(madani, 'madani', 'indopak', anchor)).toEqual({
        page,
        anchor,
      });
    },
  );

  it.each(EDITIONS)(
    'takes every %s page to the page holding most of its words, never a tie, anchored on the first verse of the page there',
    from => {
      const index = loadVerseIndex();
      const target = pageOfEachWord(OTHER[from]);
      const words = wordsOfEachPage(from);
      const wrong: string[] = [];
      let ties = 0;
      for (const page of pagesOf(from)) {
        const onPage = words.get(page) ?? [];
        const counts = new Map<number, number>();
        for (const word of onPage) {
          counts.set(target[word], (counts.get(target[word]) ?? 0) + 1);
        }
        const most = Math.max(...counts.values());
        const best = [...counts]
          .filter(([, count]) => count === most)
          .map(([other]) => other);
        if (best.length !== 1) ties += 1;
        // The first of the page's words on that page starts a verse.
        const first = onPage.find(word => target[word] === best[0]) ?? 0;
        const verse = verseIndexOfWord(index, first);
        const anchor = index.first[verse] === first ? index.keys[verse] : null;
        const got = convertPage(page, from, OTHER[from]);
        if (got.page !== best[0] || got.anchor !== anchor || !anchor) {
          wrong.push(
            `${page}: ${JSON.stringify(got)}, not ${best[0]} ${anchor}`,
          );
        }
      }
      expect(wrong).toEqual([]);
      expect(ties).toBe(0);
    },
  );

  it.each([
    ['madani', 557, 604],
    ['indopak', 557, 610],
  ] as const)(
    'brings every %s page back with its anchor, and keeps the page number on %i of %i',
    (from, kept, pages) => {
      const lost: number[] = [];
      let same = 0;
      for (const page of pagesOf(from)) {
        const there = convertPage(page, from, OTHER[from]);
        const back = convertPage(there.page, OTHER[from], from, there.anchor);
        if (back.page !== page || back.anchor !== there.anchor) lost.push(page);
        if (there.page === page) same += 1;
      }
      expect(pagesOf(from)).toHaveLength(pages);
      expect(lost).toEqual([]);
      expect(same).toBe(kept);
    },
  );

  // Why the reader keeps the anchor until a page turn: without it, switching
  // back and forth moves the reader off the page. Converting by most of the
  // page moves few pages; re-deriving the verse as each page's first verse
  // moves many.
  it.each([
    ['madani', [28, 78, 290, 500], 245],
    ['indopak', [29, 78, 295, 500, 566, 571, 578, 582, 589, 598], 251],
  ] as const)(
    'ends ten switches from a page of the %s edition on another page without the anchor, and never with it',
    (from, byMostOfPage, byFirstVerse) => {
      const mostOfPage: Switch = (page, a, b) => convertPage(page, a, b).page;
      const firstVerse: Switch = (page, a, b) =>
        pageOfVerse(firstVerseOfPage(page, a) ?? '', b) ?? 0;
      const moved = (step: Switch) =>
        pagesOf(from).filter(page => tenSwitches(page, from, step) !== page);
      expect(moved(mostOfPage)).toEqual(byMostOfPage);
      expect(moved(firstVerse)).toHaveLength(byFirstVerse);
      expect(
        pagesOf(from).filter(
          page => tenSwitchesWithAnchor(page, from) !== page,
        ),
      ).toEqual([]);
    },
  );

  it('lets an anchor that names a verse win, even over a page the source edition does not have', () => {
    expect(convertPage(609, 'madani', 'indopak', '109:3')).toEqual({
      page: 609,
      anchor: '109:3',
    });
    expect(convertPage(5, 'madani', 'indopak', '2:255')).toEqual({
      page: 42,
      anchor: '2:255',
    });
  });

  it('takes an anchor that names no verse as no anchor', () => {
    const plain = convertPage(23, 'madani', 'indopak');
    expect(plain).toEqual({page: 23, anchor: '2:147'});
    expect(convertPage(23, 'madani', 'indopak', '2:999')).toEqual(plain);
    for (const anchor of ['', null, undefined]) {
      expect(convertPage(23, 'madani', 'indopak', anchor)).toEqual(plain);
    }
    // Also for a number that is no page of the source edition.
    for (const page of [605, 700]) {
      expect(convertPage(page, 'madani', 'indopak', '2:999')).toEqual(
        convertPage(page, 'madani', 'indopak'),
      );
    }
  });

  it('moves a number that is no page of the source edition into the pages of the other, with no anchor', () => {
    expect(convertPage(700, 'madani', 'indopak')).toEqual({
      page: 610,
      anchor: null,
    });
    expect(convertPage(0, 'indopak', 'madani')).toEqual({
      page: 1,
      anchor: null,
    });
    expect(convertPage(Number.NaN, 'madani', 'indopak')).toEqual({
      page: 1,
      anchor: null,
    });
    expect(convertPage(611, 'indopak', 'madani')).toEqual({
      page: 604,
      anchor: null,
    });
    expect(convertPage(605, 'madani', 'indopak')).toEqual({
      page: 605,
      anchor: null,
    });
    expect(convertPage(2.7, 'madani', 'indopak')).toEqual({
      page: 2,
      anchor: null,
    });
    expect(convertPage(-3, 'madani', 'indopak')).toEqual({
      page: 1,
      anchor: null,
    });
    expect(convertPage(Number.POSITIVE_INFINITY, 'madani', 'indopak')).toEqual({
      page: 1,
      anchor: null,
    });
  });

  it('gives the page and the anchor as they are within one edition', () => {
    expect(convertPage(5, 'madani', 'madani')).toEqual({page: 5, anchor: null});
    expect(convertPage(5, 'indopak', 'indopak', '2:30')).toEqual({
      page: 5,
      anchor: '2:30',
    });
  });
});

describe('what it builds and imports', () => {
  it('builds no layout for the page counts, the Madani juz or one edition, and each layout once', () => {
    jest.isolateModules(() => {
      // A pageEditions with nothing built yet. The mocked mushafLayout is the
      // one the tests above called, so its calls so far are cleared.
      const layout = require('../mushafLayout') as MushafLayoutModule;
      const pages = require('../pageEditions') as PageEditionsModule;
      const builds = jest.mocked(layout.buildMushafLayout);
      builds.mockClear();

      expect(pages.convertPage(5, 'madani', 'madani')).toEqual({
        page: 5,
        anchor: null,
      });
      expect(pages.convertPage(5, 'indopak', 'indopak', '2:30')).toEqual({
        page: 5,
        anchor: '2:30',
      });
      for (const edition of EDITIONS) {
        expect(pages.pageCount(edition)).toBe(PAGE_COUNT[edition]);
        expect(pages.isPage(23, edition)).toBe(true);
      }
      for (const page of pagesOf('madani')) pages.juzOfPage(page, 'madani');
      for (let juz = 1; juz <= 30; juz++) pages.juzStartPage(juz, 'madani');
      expect(pages.juzOfPage(586, 'madani')).toBe(30);
      expect(pages.juzStartPage(30, 'madani')).toBe(582);
      expect(builds).not.toHaveBeenCalled();

      // A verse's page builds the edition's layout, once.
      expect(pages.pageOfVerse('2:255', 'madani')).toBe(42);
      expect(pages.firstVerseOfPage(23, 'madani')).toBe('2:146');
      expect(builds.mock.calls).toEqual([['1421']]);
      expect(pages.convertPage(23, 'madani', 'indopak')).toEqual({
        page: 23,
        anchor: '2:147',
      });
      expect(pages.convertPage(3, 'indopak', 'madani')).toEqual({
        page: 3,
        anchor: '2:6',
      });
      expect(pages.juzOfPage(586, 'indopak')).toBe(30);
      expect(builds.mock.calls).toEqual([['1421'], ['indopak']]);
    });
  });

  it('imports no data service, no settings store and no React', () => {
    jest.isolateModules(() => {
      // The real mushafLayout and what it imports, loaded here: the mock
      // above was made outside this registry, so Jest would hand it back
      // without loading them.
      jest.dontMock('../mushafLayout');
      jest.doMock('../DigitalKhattDataService', () => {
        throw new Error('imported the data service');
      });
      jest.doMock('@/store/mushafSettingsStore', () => {
        throw new Error('imported the settings store');
      });
      jest.doMock('react', () => {
        throw new Error('imported React');
      });
      jest.doMock('react-native', () => {
        throw new Error('imported React Native');
      });
      try {
        const pages = require('../pageEditions') as PageEditionsModule;
        expect(pages.convertPage(23, 'madani', 'indopak')).toEqual({
          page: 23,
          anchor: '2:147',
        });
        const layout = require('../mushafLayout') as MushafLayoutModule;
        expect(jest.isMockFunction(layout.buildMushafLayout)).toBe(false);
        // Each would have thrown on import.
        expect(() => require('../DigitalKhattDataService')).toThrow(
          'imported the data service',
        );
        expect(() => require('@/store/mushafSettingsStore')).toThrow(
          'imported the settings store',
        );
        expect(() => require('react')).toThrow('imported React');
        expect(() => require('react-native')).toThrow('imported React Native');
      } finally {
        jest.dontMock('../DigitalKhattDataService');
        jest.dontMock('@/store/mushafSettingsStore');
        jest.dontMock('react');
        jest.dontMock('react-native');
        // Back to the mock above.
        jest.doMock('../mushafLayout');
      }
    });
  });
});
