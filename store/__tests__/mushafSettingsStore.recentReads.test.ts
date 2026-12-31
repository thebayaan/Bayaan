// @ai-generated
// Recent reads are chains: turning pages moves the active chain (the first
// entry), a jump starts a new one and leaves the place being read behind
// as its own chip.
import {useMushafSettingsStore} from '../mushafSettingsStore';
import {recentReadPageIn} from '@/utils/recentReadPage';

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

const chips = (): string[] =>
  useMushafSettingsStore
    .getState()
    .recentPages.map(read => `${read.surahId}@${read.page}`);

const {updateActiveChain, startNewChain, resumeChain} =
  useMushafSettingsStore.getState();

beforeEach(() => {
  useMushafSettingsStore.setState({recentPages: []});
});

describe('recent reads chains', () => {
  it('moves the active chain as pages turn', () => {
    updateActiveChain(2, 29);
    updateActiveChain(2, 30);
    expect(chips()).toEqual(['2@30']);
  });

  it('keeps the place being read when a jump starts a new chain', () => {
    updateActiveChain(2, 30);
    // What opening Ya-Sin from the Surahs tab now does on mount, before
    // the pager reports its first page.
    startNewChain(36, 440);
    updateActiveChain(36, 440);
    updateActiveChain(36, 441);
    expect(chips()).toEqual(['36@441', '2@30']);
  });

  it('starts no chain on the page the active chain is already on', () => {
    updateActiveChain(2, 30);
    // "Continue reading" reopens page 30; a verse jump on the page being
    // read used to add a second "page 30" chip.
    startNewChain(2, 30);
    startNewChain(2, 30);
    expect(chips()).toEqual(['2@30']);
  });

  it('brings an older chain on that page to the front, not a twin', () => {
    updateActiveChain(2, 30);
    startNewChain(36, 440);
    startNewChain(18, 293);
    startNewChain(2, 30);
    expect(chips()).toEqual(['2@30', '18@293', '36@440']);
  });

  it('keeps the ten most recent chains', () => {
    for (let page = 1; page <= 12; page++) startNewChain(2, page + 1);
    expect(chips()).toHaveLength(10);
    expect(chips()[0]).toBe('2@13');
  });

  it('resumes an older chain by moving it to the front', () => {
    updateActiveChain(2, 30);
    startNewChain(36, 440);
    resumeChain(1);
    expect(chips()).toEqual(['2@30', '36@440']);
  });
});

// A page number names a page of one edition: many verses are on another
// page number in IndoPak's 610 pages than in the 604 Madani pages. An entry
// keeps the edition of its page, and a jump compares its page with each
// entry's page converted to the jump's edition (utils/recentReadPage.ts, on
// the real tables): IndoPak 610 holds most of Madani 604's words, and Madani
// 604 most of IndoPak 610's.
describe('recent reads in two page editions', () => {
  const NOW = 1700000000000;

  beforeEach(() => {
    jest.spyOn(Date, 'now').mockReturnValue(NOW);
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  const reads = () => useMushafSettingsStore.getState().recentPages;

  it('moves the active chain into the edition of the page it turns to', () => {
    updateActiveChain(2, 30);
    updateActiveChain(112, 609, 'indopak');
    expect(reads()).toStrictEqual([
      {surahId: 112, page: 609, timestamp: NOW, edition: 'indopak'},
    ]);
    // Back on a Madani page, the head is a Madani entry again: no edition
    // is left over from the IndoPak page.
    updateActiveChain(114, 604, 'madani');
    expect(reads()).toStrictEqual([{surahId: 114, page: 604, timestamp: NOW}]);
    expect(JSON.stringify(reads())).toBe(
      `[{"surahId":114,"page":604,"timestamp":${NOW}}]`,
    );
  });

  it('starts no chain on the page the active chain is on in the other edition', () => {
    updateActiveChain(113, 610, 'indopak');
    const before = reads();
    startNewChain(113, 604, 'madani');
    expect(reads()).toBe(before);
    expect(reads()).toStrictEqual([
      {surahId: 113, page: 610, timestamp: NOW, edition: 'indopak'},
    ]);

    useMushafSettingsStore.setState({recentPages: []});
    updateActiveChain(114, 604);
    const madani = reads();
    startNewChain(113, 610, 'indopak');
    expect(reads()).toBe(madani);
  });

  it('compares an entry of the other edition by its converted page, not its number', () => {
    // Madani page 29 holds most of IndoPak page 28's words, so Madani page
    // 28 is another place.
    expect(recentReadPageIn({page: 28, edition: 'indopak'}, 'madani')).toBe(29);
    updateActiveChain(2, 28, 'indopak');
    startNewChain(2, 28, 'madani');
    expect(reads()).toStrictEqual([
      {surahId: 2, page: 28, timestamp: NOW},
      {surahId: 2, page: 28, timestamp: NOW, edition: 'indopak'},
    ]);
  });

  it('starts a chain on an IndoPak page with its edition', () => {
    updateActiveChain(2, 30);
    startNewChain(112, 609, 'indopak');
    expect(reads()).toStrictEqual([
      {surahId: 112, page: 609, timestamp: NOW, edition: 'indopak'},
      {surahId: 2, page: 30, timestamp: NOW},
    ]);
  });

  it('brings an older chain on that page back to the front in the edition of the jump', () => {
    updateActiveChain(113, 610, 'indopak');
    startNewChain(2, 30);
    startNewChain(113, 604);
    expect(reads()).toStrictEqual([
      {surahId: 113, page: 604, timestamp: NOW},
      {surahId: 2, page: 30, timestamp: NOW},
    ]);
  });

  it('saves Madani entries with the three keys they always had', () => {
    updateActiveChain(2, 29);
    updateActiveChain(2, 30);
    startNewChain(36, 440);
    startNewChain(18, 293, 'madani');
    updateActiveChain(18, 294, 'madani');
    resumeChain(2);
    expect(reads()).toStrictEqual([
      {surahId: 2, page: 30, timestamp: NOW},
      {surahId: 18, page: 294, timestamp: NOW},
      {surahId: 36, page: 440, timestamp: NOW},
    ]);
    // What the store saves, byte for byte as before page editions.
    expect(JSON.stringify(reads())).toBe(
      `[{"surahId":2,"page":30,"timestamp":${NOW}},` +
        `{"surahId":18,"page":294,"timestamp":${NOW}},` +
        `{"surahId":36,"page":440,"timestamp":${NOW}}]`,
    );
  });

  it('resumes an IndoPak chain with its edition', () => {
    updateActiveChain(112, 609, 'indopak');
    startNewChain(2, 30);
    resumeChain(1);
    expect(reads()).toStrictEqual([
      {surahId: 112, page: 609, timestamp: NOW, edition: 'indopak'},
      {surahId: 2, page: 30, timestamp: NOW},
    ]);
  });
});
