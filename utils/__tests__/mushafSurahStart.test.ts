// @ai-generated
import {SURAHS} from '@/data/surahData';
import {
  askedSurahStartFor,
  midPageSurahStartKey,
  setAskedSurahStart,
  startsMidPage,
  type SurahPageLookup,
} from '../mushafSurahStart';

// The Madani pages of each surah (surahData `pages`, "start-end"): the last
// verse of a surah is on its end page.
const range = (id: number) => SURAHS[id - 1].pages.split('-').map(Number);
const madani: SurahPageLookup = {
  getSurahStartPages: () =>
    Object.fromEntries(SURAHS.map(s => [s.id, range(s.id)[0]])),
  getPageForVerse: key => {
    const [surah, ayah] = key.split(':').map(Number);
    const s = SURAHS[surah - 1];
    return ayah === s.verses_count ? range(surah)[1] : undefined;
  },
};

describe('startsMidPage', () => {
  it('is true for a surah below another on its page', () => {
    // Page 603: Al-Kafirun, An-Nasr, Al-Masad (the report of 2026-11-24).
    expect(startsMidPage(110, madani)).toBe(true);
    expect(startsMidPage(111, madani)).toBe(true);
    // Page 591: At-Tariq ends, Al-A'la starts.
    expect(startsMidPage(87, madani)).toBe(true);
  });

  it('is false for a surah that opens its page', () => {
    expect(startsMidPage(1, madani)).toBe(false);
    expect(startsMidPage(2, madani)).toBe(false);
    expect(startsMidPage(3, madani)).toBe(false);
    expect(startsMidPage(109, madani)).toBe(false);
  });

  it('is false for an id out of range', () => {
    expect(startsMidPage(0, madani)).toBe(false);
    expect(startsMidPage(115, madani)).toBe(false);
    expect(startsMidPage(NaN, madani)).toBe(false);
  });

  it('uses the start pages when the verse index has no answer', () => {
    const noVerses: SurahPageLookup = {
      ...madani,
      getPageForVerse: () => undefined,
    };
    // Al-Kafirun and An-Nasr both start on 603.
    expect(startsMidPage(110, noVerses)).toBe(true);
    expect(startsMidPage(109, noVerses)).toBe(false);
  });
});

describe('midPageSurahStartKey', () => {
  it('names the first verse of a mid-page surah only', () => {
    expect(midPageSurahStartKey(111, madani)).toBe('111:1');
    expect(midPageSurahStartKey(109, madani)).toBeUndefined();
  });
});

describe('askedSurahStartFor', () => {
  afterEach(() => setAskedSurahStart(null));

  it('gives the asked verse on its page only', () => {
    setAskedSurahStart({page: 603, verseKey: '111:1'});
    expect(askedSurahStartFor(603)).toBe('111:1');
    expect(askedSurahStartFor(604)).toBeUndefined();
  });

  it('gives nothing once cleared', () => {
    setAskedSurahStart({page: 603, verseKey: '111:1'});
    setAskedSurahStart(null);
    expect(askedSurahStartFor(603)).toBeUndefined();
  });
});
