// @ai-generated
/**
 * resolveTarget (hooks/useMushafOpenTarget.ts) gives the page a link, a push
 * or the restore opens, in the page edition served. A page with no edition
 * is a Madani page (page-edition decision 1, stock-layout.md). A page of the
 * other edition is converted to the one served: by the verse the link names,
 * else to the page that holds most of its words, and the verse that converted
 * it comes with the target (pageAnchor). A number that is no page of the link's
 * edition goes to the verse, the surah or page 1, as before.
 *
 * The data service here serves either edition, with the surah starts and
 * verse pages of the real page editions (pageEditions.ts, the generated
 * tables). convertPage is wrapped in jest.fn, calling through, so the tests
 * see each conversion.
 */
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {convertPage} from '@/services/mushaf/pageEditions';
import {resolveTarget} from '../useMushafOpenTarget';

const mockServing = {edition: 'madani' as PageEdition};

jest.mock('@/services/mushaf/pageEditions', () => {
  const actual = jest.requireActual<
    typeof import('@/services/mushaf/pageEditions')
  >('@/services/mushaf/pageEditions');
  return {...actual, convertPage: jest.fn(actual.convertPage)};
});

// Serves `mockServing.edition`: its surah starts and verse pages are those of
// the real page editions.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => {
  const editions = jest.requireActual('@/services/mushaf/pageEditions');
  const surahStarts = new Map<string, Record<number, number>>();
  const surahStartsOf = (edition: string) => {
    let starts = surahStarts.get(edition);
    if (!starts) {
      starts = {};
      for (let surah = 1; surah <= 114; surah++) {
        starts[surah] = editions.surahStartPage(surah, edition);
      }
      surahStarts.set(edition, starts);
    }
    return starts;
  };
  return {
    digitalKhattDataService: {
      get servedPageEdition() {
        return mockServing.edition;
      },
      getSurahStartPages: () => surahStartsOf(mockServing.edition),
      getPageForVerse: (key: string) =>
        editions.pageOfVerse(key, mockServing.edition),
      getPageForWord: (key: string) =>
        editions.pageOfVerse(key, mockServing.edition),
    },
  };
});
// The hook's data and the restore of a saved verse's rewayah are not under
// test: resolveTarget reads neither.
jest.mock('@/hooks/useMushafData', () => ({useMushafData: jest.fn()}));
jest.mock('@/services/verse-annotations/restoreSavedRewayah', () => ({
  restoreSavedRewayah: jest.fn(),
}));

const convert = convertPage as jest.MockedFunction<typeof convertPage>;

beforeEach(() => {
  mockServing.edition = 'madani';
  convert.mockClear();
});

describe('with IndoPak served', () => {
  beforeEach(() => {
    mockServing.edition = 'indopak';
  });

  it('opens a page of IndoPak as it is', () => {
    const target = resolveTarget({page: '610', edition: 'indopak'});
    expect(target).toEqual({page: 610, edition: 'indopak'});
    expect(Object.keys(target)).not.toContain('pageAnchor');
    expect(convert).not.toHaveBeenCalled();
  });

  it('refuses 610 with no edition, which is no Madani page: page 1, with no verse or surah to go to', () => {
    expect(resolveTarget({page: '610'})).toEqual({
      page: 1,
      edition: 'indopak',
    });
    expect(convert).not.toHaveBeenCalled();
  });

  it('converts a Madani page to the IndoPak page that holds most of it, kept by its verse', () => {
    expect(resolveTarget({page: '604'})).toEqual({
      page: 610,
      edition: 'indopak',
      pageAnchor: '113:1',
    });
    expect(convert).toHaveBeenCalledWith(604, 'madani', 'indopak', null);
  });

  it('converts a Madani page by the verse the link names', () => {
    // Madani 23 holds most of IndoPak 23, but 2:146 is on IndoPak 22.
    expect(resolveTarget({page: '23', surah: '2', ayah: '146'})).toEqual({
      page: 22,
      edition: 'indopak',
      pageAnchor: '2:146',
      verseKey: '2:146',
    });
    expect(convert).toHaveBeenCalledWith(23, 'madani', 'indopak', '2:146');
    expect(resolveTarget({page: '23'})).toMatchObject({
      page: 23,
      pageAnchor: '2:147',
    });
  });

  it("converts by a stored anchor's verse", () => {
    expect(resolveTarget({page: '23', anchor: '2:146:3'})).toEqual({
      page: 22,
      edition: 'indopak',
      pageAnchor: '2:146',
      anchor: '2:146:3',
    });
    expect(convert).toHaveBeenCalledWith(23, 'madani', 'indopak', '2:146');
  });

  // VerseActionsSheet and WhichAyahSheet push the page they show with its
  // verse and no edition: IndoPak 609 is no Madani page, and its verse is.
  it("opens a sheet's push past the Madani pages on its verse", () => {
    expect(resolveTarget({page: '609', surah: '109', ayah: '3'})).toEqual({
      page: 609,
      edition: 'indopak',
      verseKey: '109:3',
    });
    expect(convert).not.toHaveBeenCalled();
  });

  it("opens a surah link on the surah's IndoPak page and names the surah", () => {
    expect(resolveTarget({surah: '113'})).toEqual({
      page: 610,
      edition: 'indopak',
      surahId: 113,
    });
  });
});

describe('with a Madani page edition served', () => {
  it('converts an IndoPak page to the Madani page that holds most of it, kept by its verse', () => {
    expect(resolveTarget({page: '609', edition: 'indopak'})).toEqual({
      page: 603,
      edition: 'madani',
      pageAnchor: '109:3',
    });
    expect(convert).toHaveBeenCalledWith(609, 'indopak', 'madani', null);
  });

  // Most of Madani 29 is on IndoPak 28: the verse kept with the page is what
  // brings a later switch back to IndoPak 29 (MushafViewerEdition.test.tsx).
  it('converts IndoPak 29 to Madani 29, kept by 2:188', () => {
    expect(resolveTarget({page: '29', edition: 'indopak'})).toEqual({
      page: 29,
      edition: 'madani',
      pageAnchor: '2:188',
    });
    expect(convert).toHaveBeenCalledWith(29, 'indopak', 'madani', null);
  });

  it('converts by most of the page when the verse of the link names none', () => {
    expect(
      resolveTarget({page: '609', edition: 'indopak', surah: '2', ayah: '999'}),
    ).toMatchObject({page: 603, edition: 'madani', pageAnchor: '109:3'});
    expect(convert).toHaveBeenCalledWith(609, 'indopak', 'madani', '2:999');
  });

  it.each([['madani'], ['x']])(
    'opens page 23 with edition %s as Madani page 23, with nothing converted',
    edition => {
      const target = resolveTarget({page: '23', edition});
      expect(target).toEqual({page: 23, edition: 'madani'});
      expect(Object.keys(target)).not.toContain('pageAnchor');
      expect(convert).not.toHaveBeenCalled();
    },
  );

  it('opens a page with no edition as a Madani page, as before', () => {
    const target = resolveTarget({page: '23'});
    expect(target).toEqual({
      page: 23,
      edition: 'madani',
      verseKey: undefined,
      anchor: undefined,
      words: undefined,
    });
    expect(Object.keys(target)).not.toContain('pageAnchor');
    expect(convert).not.toHaveBeenCalled();
  });

  it('opens 609 with no edition on its verse, as before', () => {
    expect(resolveTarget({page: '609', surah: '2', ayah: '255'})).toEqual({
      page: 42,
      edition: 'madani',
      verseKey: '2:255',
    });
    expect(convert).not.toHaveBeenCalled();
  });
});
