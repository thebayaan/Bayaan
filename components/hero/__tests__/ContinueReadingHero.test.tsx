// @ai-generated
/**
 * "Continue reading" names the surah the reader named, not the first surah
 * on the last-read page (which is the surah before, for every surah that
 * starts on a shared page: open Ya-Sin, go back, and the card said Fatir).
 * A page of IndoPak's own pages is named and opened as an IndoPak page.
 */
import React from 'react';
import {act, create, type ReactTestRenderer} from 'react-test-renderer';

let mockFocus: (() => void) | null = null;
jest.mock('expo-router', () => ({
  useFocusEffect: (effect: () => void) => {
    mockFocus = effect;
  },
}));
jest.mock('react-i18next', () => ({
  useTranslation: () => ({t: (key: string) => key}),
}));
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: false}),
}));
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: (select: (state: unknown) => unknown) =>
    select({recentTracks: []}),
}));
jest.mock('../ContinueListeningHero', () => ({
  ContinueListeningHero: () => null,
  findResumableIndex: () => -1,
}));
jest.mock('../HeroSection', () => ({
  HeroSection: ({mainHero}: {mainHero: React.ReactNode}) => mainHero,
}));
jest.mock('../SurahsHero', () => ({
  SurahHeroSection: () => null,
}));

type Edition = 'madani' | 'indopak';
let mockLastRead: {
  page: number | null;
  surahId: number | null;
  edition?: Edition;
} = {
  page: null,
  surahId: null,
};
jest.mock('@/services/mushaf/MushafSessionStore', () => ({
  mushafSessionStore: {
    getLastReadPage: () => mockLastRead.page,
    getLastReadEdition: () => mockLastRead.edition ?? 'madani',
    // As the store: the surah saved with the page, for the page's edition.
    getLastReadSurahId: (edition: Edition = 'madani') =>
      edition === (mockLastRead.edition ?? 'madani')
        ? mockLastRead.surahId
        : null,
  },
}));
// The reader's page -> surah map, once the data has loaded, and the page
// edition it numbers.
let mockPageToSurah: Record<number, number> | null = null;
let mockServed: Edition = 'madani';
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    get initialized() {
      return mockPageToSurah !== null;
    },
    get servedPageEdition() {
      return mockServed;
    },
    getPageToSurah: () => mockPageToSurah ?? {},
  },
}));
// The real page editions, with headerSurahOfPage watched (calling through):
// it builds the layout of an edition's pages on first use, which a Madani
// page never needs.
jest.mock('@/services/mushaf/pageEditions', () => {
  const actual = jest.requireActual<
    typeof import('@/services/mushaf/pageEditions')
  >('@/services/mushaf/pageEditions');
  return {...actual, headerSurahOfPage: jest.fn(actual.headerSurahOfPage)};
});

import {ContinueReadingHero} from '../ContinueReadingHero';
import {SurahHeroSection} from '../SurahsHero';
import {useQfSyncStore} from '@/store/qfSyncStore';
import {headerSurahOfPage} from '@/services/mushaf/pageEditions';

const headerSurah = headerSurahOfPage as jest.MockedFunction<
  typeof headerSurahOfPage
>;

const YA_SIN = 36;

function render(): ReactTestRenderer {
  let renderer!: ReactTestRenderer;
  act(() => {
    renderer = create(<ContinueReadingHero />);
  });
  return renderer;
}

const card = (renderer: ReactTestRenderer) =>
  renderer.root.findByType(SurahHeroSection).props as {
    surah: {id: number};
    title: string;
    resumePage?: number;
    resumeEdition?: Edition;
  };

beforeEach(() => {
  mockFocus = null;
  mockLastRead = {page: null, surahId: null};
  mockPageToSurah = null;
  useQfSyncStore.getState().resetForTesting();
  mockServed = 'madani';
  headerSurah.mockClear();
});

describe('ContinueReadingHero', () => {
  it('names the surah saved with the last-read page', () => {
    // Page 604 starts three surahs; the reader was opened for Al-Ikhlas.
    mockLastRead = {page: 604, surahId: 112};
    mockPageToSurah = {604: 114};
    const props = card(render());
    expect(props.surah.id).toBe(112);
    expect(props.title).toBe('hero.continueReading');
    expect(props.resumePage).toBe(604);
  });

  it('names the surah the reader shows for a page saved alone', () => {
    // Page 440 ends Fatir and starts Ya-Sin; the reader header says Ya-Sin.
    mockLastRead = {page: 440, surahId: null};
    mockPageToSurah = {440: YA_SIN};
    expect(card(render()).surah.id).toBe(YA_SIN);
  });

  it('names the same surah before the mushaf data has loaded', () => {
    mockLastRead = {page: 440, surahId: null};
    expect(card(render()).surah.id).toBe(YA_SIN);
  });

  it('re-reads the page and its surah when the tab regains focus', () => {
    mockLastRead = {page: 30, surahId: 2};
    const renderer = render();
    expect(card(renderer).surah.id).toBe(2);
    mockLastRead = {page: 440, surahId: YA_SIN};
    act(() => mockFocus?.());
    expect(card(renderer).surah.id).toBe(YA_SIN);
    expect(card(renderer).resumePage).toBe(440);
  });

  it('opens a Madani page as a Madani page', () => {
    mockLastRead = {page: 440, surahId: YA_SIN};
    expect(card(render()).resumeEdition).toBe('madani');
  });

  it("names the surah an IndoPak page's header names, and opens that IndoPak page", () => {
    // IndoPak 609 starts An-Nasr, Al-Masad and Al-Ikhlas; no page 609 is
    // Madani, so the bundled surah list cannot name it.
    mockLastRead = {page: 609, surahId: null, edition: 'indopak'};
    const props = card(render());
    expect(props.surah.id).toBe(112);
    expect(props.title).toBe('hero.continueReading');
    expect(props.resumePage).toBe(609);
    expect(props.resumeEdition).toBe('indopak');
  });

  it("names an IndoPak page's surah while the reader serves Madani pages", () => {
    mockLastRead = {page: 609, surahId: null, edition: 'indopak'};
    mockPageToSurah = {604: 114};
    expect(card(render()).surah.id).toBe(112);
  });

  it("names an IndoPak page's surah at launch, IndoPak served but the data not loaded yet", () => {
    // The reader's map is empty until the data loads, so it names no page.
    mockLastRead = {page: 609, surahId: null, edition: 'indopak'};
    mockServed = 'indopak';
    const props = card(render());
    expect(props.surah.id).toBe(112);
    expect(props.title).toBe('hero.continueReading');
  });

  it('names the surah saved with an IndoPak page', () => {
    // IndoPak 610 starts Al-Falaq and An-Nas; the reader was on Al-Falaq.
    mockLastRead = {page: 610, surahId: 113, edition: 'indopak'};
    const props = card(render());
    expect(props.surah.id).toBe(113);
    expect(props.resumeEdition).toBe('indopak');
  });

  it("names a Madani page's surah from the Madani pages while IndoPak is served", () => {
    // The reader's map numbers IndoPak pages: its 604 heads Al-Bayyinah.
    mockLastRead = {page: 604, surahId: null};
    mockServed = 'indopak';
    mockPageToSurah = {604: 98};
    const props = card(render());
    expect(props.surah.id).toBe(114);
    expect(props.resumeEdition).toBe('madani');
  });

  it('names a Madani page without building the layout of a page edition', () => {
    // The data still loading, then IndoPak served: the bundled surah list
    // names the page.
    mockLastRead = {page: 440, surahId: null};
    expect(card(render()).surah.id).toBe(YA_SIN);
    mockLastRead = {page: 604, surahId: null};
    mockServed = 'indopak';
    mockPageToSurah = {604: 98};
    expect(card(render()).surah.id).toBe(114);
    expect(headerSurah).not.toHaveBeenCalled();
    // An IndoPak page, Madani served, is named by its own header.
    mockLastRead = {page: 609, surahId: null, edition: 'indopak'};
    mockServed = 'madani';
    mockPageToSurah = {604: 114};
    expect(card(render()).surah.id).toBe(112);
    expect(headerSurah).toHaveBeenCalledWith(609, 'indopak');
  });

  it('re-reads the edition with the page when the tab regains focus', () => {
    mockLastRead = {page: 30, surahId: 2};
    const renderer = render();
    expect(card(renderer).resumeEdition).toBe('madani');
    mockLastRead = {page: 610, surahId: 113, edition: 'indopak'};
    act(() => mockFocus?.());
    expect(card(renderer)).toMatchObject({
      surah: {id: 113},
      resumePage: 610,
      resumeEdition: 'indopak',
    });
  });

  it('shows the surah of the day when nothing was read', () => {
    const props = card(render());
    expect(props.title).toBe('hero.surahOfTheDay');
    expect(props.resumePage).toBeUndefined();
  });
});

describe('ContinueReadingHero with QF sync', () => {
  it('refreshes a mounted card after pulled progress is applied', () => {
    mockLastRead = {page: 8, surahId: null};
    const renderer = render();
    expect(card(renderer).resumePage).toBe(8);
    mockLastRead = {page: 293, surahId: null};
    act(() => useQfSyncStore.getState().refreshData());
    expect(card(renderer).resumePage).toBe(293);
  });

  it('renders an account switch from the new account page', () => {
    mockLastRead = {page: 42, surahId: null};
    const renderer = render();
    mockLastRead = {page: 99, surahId: null};
    act(() =>
      useQfSyncStore.setState(state => ({
        activeAccountId: 'account-b',
        scopeRevision: state.scopeRevision + 1,
      })),
    );
    expect(card(renderer).resumePage).toBe(99);
  });
});
