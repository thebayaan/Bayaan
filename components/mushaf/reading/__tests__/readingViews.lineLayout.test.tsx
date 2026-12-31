// @ai-generated
/**
 * The list view's page (ReadingPageView) follows the font's line layout
 * while it is on screen. Its surah headers come from the page's title lines,
 * and Madani 1441 sets the pages on the 1441H print's lines
 * (mushafLineLayout.ts), which move 18 surah titles to the surah's first
 * page: page 77 opens with an-Nisa's title, where the 1421H lines end page 76
 * with it. The page list (main.tsx) is keyed by the screen's width only, so a
 * page on screen is not mounted again when the reader changes font in the
 * settings sheet: its items must be taken again from the new lines.
 *
 * Both paths are covered: Hafs (getReadingPageItems) and another rewayah
 * (readingPageUnitItems). A rewayah's verse units are the same object on both
 * line layouts, so for it too only the line layout tells the page to take its
 * items again.
 *
 * On IndoPak's own pages (lineLayoutWithIndoPakPages, what lineLayoutFor
 * gives while INDOPAK_OWN_PAGES is true, switched on per case by
 * mockLayouts.indopakPages), a commit can change the lines with the font
 * unchanged in the store (Warsh, which those pages do not serve): the page
 * groups by the lines the data service serves.
 *
 * The real DigitalKhattDataService on the bundled DBs (node:sqlite, as in
 * DigitalKhattDataService.lineLayout.test.ts), the real settings store,
 * MushafVerseMapService and RewayahVerseUnitsService. The surah headers and
 * verse rows are counted, not drawn.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('expo-sqlite', () =>
  jest
    .requireActual('@/services/mushaf/__fixtures__/bundledDkSqlite')
    .bundledDkSqliteModule(),
);
jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///data/user/0/app.test/files/',
  readDirectoryAsync: async () => [],
  getInfoAsync: async () => ({exists: false}),
}));
// The settings store asks for the device language.
jest.mock('expo-localization', () => ({
  getLocales: () => [{languageCode: 'en'}],
}));
// IndoPak's own pages, for the case that sets the flag (before its first
// store change; cleared after dk_v2 in afterEach). The other cases get the
// real lineLayoutFor.
const mockLayouts = {indopakPages: false};
jest.mock('@/services/mushaf/mushafLineLayout', () => {
  const actual = jest.requireActual('@/services/mushaf/mushafLineLayout');
  return {
    ...actual,
    lineLayoutFor: (renderer: unknown, rewayah: unknown) =>
      (mockLayouts.indopakPages
        ? actual.lineLayoutWithIndoPakPages
        : actual.lineLayoutFor)(renderer, rewayah),
  };
});
jest.mock('@/components/player/v2/PlayerContent/QuranView/VerseItem', () => ({
  VerseItem: () => null,
}));
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/BasmalaHeader',
  () => ({__esModule: true, default: () => null}),
);
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SurahDivider',
  () => ({__esModule: true, default: () => null}),
);
jest.mock('@/components/mushaf/PageEdgeDecoration', () => ({
  __esModule: true,
  default: () => null,
  EDGE_BORDER_RADIUS: 40,
  EDGE_HORIZONTAL_INSET: 4,
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false}, isDarkMode: false}),
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => ({fake: 'fontMgr'}),
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: true},
}));
jest.mock('@/services/mushaf/ThemeDataService', () => ({
  themeDataService: {getThemeForVerse: () => undefined},
}));
jest.mock('@/utils/translationLookup', () => ({
  ...jest.requireActual('@/utils/translationLookup'),
  getTranslationName: () => 'Translation',
}));
// A Hafs verse object for every verse (no translation DB is read here).
jest.mock('@/utils/enhancedVerseData', () => {
  const {SURAHS} = jest.requireActual('@/data/surahData');
  const bySurah: Record<number, object[]> = {};
  for (const surah of SURAHS as {id: number; verses_count: number}[]) {
    bySurah[surah.id] = Array.from({length: surah.verses_count}, (_, i) => ({
      verse_key: `${surah.id}:${i + 1}`,
      surah_number: surah.id,
      ayah_number: i + 1,
      text: '',
    }));
  }
  return {enhancedVersesBySurah: bySurah};
});
jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      loadAnnotationsForSurah: () => undefined,
    })),
  };
});
jest.mock('@/store/tajweedStore', () => {
  const {create} = jest.requireActual('zustand');
  return {useTajweedStore: create(() => ({indexedTajweedData: null}))};
});
// mushafPlayerStore's playback dependencies (not exercised here)
jest.mock('expo-audio', () => ({createAudioPlayer: jest.fn()}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mushafWillPlay: jest.fn(), sourceDidStop: jest.fn()},
}));
jest.mock('@/data/reciterData', () => ({RECITERS: []}));
jest.mock('@/services/timestamps/TimestampService', () => ({
  timestampService: {getTimestampsForSurah: async () => null},
}));
jest.mock('@/services/timestamps/TimestampFetchService', () => ({
  timestampFetchService: {hasSurah: () => true, hasSource: () => true},
}));

import * as mushafPageVerses from '@/utils/mushafPageVerses';
import * as mushafVerseUnitRows from '../mushafVerseUnitRows';
import ReadingPageView from '../ReadingPageView';
import SurahDivider from '@/components/player/v2/PlayerContent/QuranView/SurahDivider';
import {VerseItem} from '@/components/player/v2/PlayerContent/QuranView/VerseItem';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {rewayahVerseUnitsService} from '@/services/mushaf/RewayahVerseUnitsService';
import {hasNodeSqlite} from '@/services/mushaf/__fixtures__/bundledDkSqlite';
import {
  useMushafSettingsStore,
  type MushafRenderer,
} from '@/store/mushafSettingsStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;
jest.setTimeout(120_000);

const describeWithSqlite = hasNodeSqlite() ? describe : describe.skip;

/** The first page of an-Nisa (surah 4), whose title the 1441H lines open. */
const PAGE = 77;

let renderer: TestRenderer.ReactTestRenderer | null = null;

function renderPage(page: number): void {
  act(() => {
    renderer = TestRenderer.create(
      <ReadingPageView
        pageNumber={page}
        textColor="#111111"
        surahLabel=""
        juzLabel=""
        pageLabel=""
        labelColor="#666666"
        borderColor="#cccccc"
        cardColor="#ffffff"
        bgColor="#ffffff"
        isBookLayout={false}
        pageSize={{width: 390, height: 844}}
      />,
    );
  });
}

function mountedPage(): TestRenderer.ReactTestInstance {
  if (!renderer) throw new Error('no page is mounted');
  return renderer.root;
}

/** The surahs whose headers the page shows now. */
const headers = (): number[] =>
  mountedPage()
    .findAll(node => node.type === (SurahDivider as never))
    .map(node => node.props.surahNumber as number);

/** How many verse rows the page shows now. */
const rowCount = (): number =>
  mountedPage().findAll(node => node.type === (VerseItem as never)).length;

/** Verse keys shown on the page in order. */
const verseKeys = (): string[] =>
  mountedPage()
    .findAll(node => node.type === (VerseItem as never))
    .map(node => (node.props.verse as {verse_key: string}).verse_key);

/** The reader picks a font in the settings sheet, with the page on screen. */
const choose = (mushafRenderer: MushafRenderer) =>
  act(() => {
    useMushafSettingsStore.getState().setMushafRenderer(mushafRenderer);
  });

async function until(condition: () => boolean, what: string): Promise<void> {
  for (let tries = 0; tries < 2000 && !condition(); tries++) {
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  if (!condition()) throw new Error(`Timed out waiting for ${what}`);
}

let consoleSpies: jest.SpyInstance[] = [];
beforeAll(() => {
  consoleSpies = [
    jest.spyOn(console, 'log').mockImplementation(() => undefined),
    jest.spyOn(console, 'warn').mockImplementation(() => undefined),
  ];
});
afterAll(() => {
  for (const spy of consoleSpies) spy.mockRestore();
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
  // The next test starts on Madani 1421, whatever font this one ended on.
  useMushafSettingsStore.getState().setMushafRenderer('dk_v2');
  mockLayouts.indopakPages = false;
});

describeWithSqlite('a page on screen while the reader changes font', () => {
  beforeAll(async () => {
    useMushafSettingsStore.setState({rewayah: 'hafs'});
    useMushafSettingsStore.getState().setMushafRenderer('dk_v2');
    await digitalKhattDataService.initialize();
  });

  it('Hafs: recomputes page items when switching between Madani 1421 and 1441 while keeping an-Nisa header', () => {
    const spy = jest.spyOn(mushafPageVerses, 'getReadingPageItems');
    renderPage(PAGE);
    expect(digitalKhattDataService.servedLineLayout).toBe('1421r');
    expect(headers()).toEqual([4]);
    const rows = rowCount();
    expect(rows).toBeGreaterThan(0);
    const initialCalls = spy.mock.calls.length;

    choose('dk_1441');
    expect(digitalKhattDataService.servedLineLayout).toBe('1441');
    expect(spy.mock.calls.length).toBeGreaterThan(initialCalls);
    expect(headers()).toEqual([4]);
    // The same verses: both prints' pages begin and end on the same words.
    expect(rowCount()).toBe(rows);
    const after1441Calls = spy.mock.calls.length;

    choose('dk_v2');
    expect(digitalKhattDataService.servedLineLayout).toBe('1421r');
    expect(spy.mock.calls.length).toBeGreaterThan(after1441Calls);
    expect(headers()).toEqual([4]);
    expect(rowCount()).toBe(rows);
    spy.mockRestore();
  });

  it('Hafs: a page mounted under Madani 1441 shows the header and recomputes on Madani 1421', () => {
    const spy = jest.spyOn(mushafPageVerses, 'getReadingPageItems');
    choose('dk_1441');
    renderPage(PAGE);
    expect(headers()).toEqual([4]);
    const callsOn1441 = spy.mock.calls.length;
    choose('dk_v2');
    expect(digitalKhattDataService.servedLineLayout).toBe('1421r');
    expect(spy.mock.calls.length).toBeGreaterThan(callsOn1441);
    expect(headers()).toEqual([4]);
    spy.mockRestore();
  });

  it('Warsh: recomputes verse unit items when switching between Madani 1421 and 1441 while keeping an-Nisa header', async () => {
    const spy = jest.spyOn(mushafVerseUnitRows, 'readingPageUnitItems');
    useMushafSettingsStore.setState({rewayah: 'warsh'});
    await digitalKhattDataService.switchRewayah('warsh');
    expect(digitalKhattDataService.rewayah).toBe('warsh');
    const units = await rewayahVerseUnitsService.request('warsh');
    expect(units).not.toBeNull();

    renderPage(PAGE);
    // The verse units are ready: the page shows Warsh's verse rows.
    const rows = rowCount();
    expect(rows).toBeGreaterThan(0);
    expect(headers()).toEqual([4]);
    const initialCalls = spy.mock.calls.length;

    choose('dk_1441');
    expect(digitalKhattDataService.servedLineLayout).toBe('1441');
    // The verse units do not change with the lines, yet items recompute.
    expect(rewayahVerseUnitsService.peek('warsh')).toBe(units);
    expect(spy.mock.calls.length).toBeGreaterThan(initialCalls);
    expect(headers()).toEqual([4]);
    expect(rowCount()).toBe(rows);
    const after1441Calls = spy.mock.calls.length;

    choose('dk_v2');
    expect(digitalKhattDataService.servedLineLayout).toBe('1421r');
    expect(spy.mock.calls.length).toBeGreaterThan(after1441Calls);
    expect(headers()).toEqual([4]);
    expect(rowCount()).toBe(rows);
    spy.mockRestore();
  });
});

describeWithSqlite("a page on IndoPak's own lines", () => {
  beforeAll(async () => {
    await digitalKhattDataService.initialize();
  });

  it("groups by the service's lines after a commit that changes them, with the renderer unchanged in the selector", async () => {
    mockLayouts.indopakPages = true;
    useMushafSettingsStore.setState({rewayah: 'hafs'});
    await digitalKhattDataService.switchRewayah('hafs');
    // Warsh's verse rows are ready before its commit.
    expect(await rewayahVerseUnitsService.request('warsh')).not.toBeNull();
    choose('dk_indopak');
    await until(
      () => digitalKhattDataService.pageText === 'indopak',
      'the IndoPak words',
    );

    renderPage(PAGE);
    expect(digitalKhattDataService.servedLineLayout).toBe('indopak');
    const indopakKeys = verseKeys();
    expect(indopakKeys.length).toBeGreaterThan(0);

    // Warsh, with IndoPak left in the store: the commit moves the pages to
    // Madani 1421's lines, the fallback font's (IndoPak's own pages serve
    // Hafs only).
    await act(async () => {
      useMushafSettingsStore.setState({rewayah: 'warsh'});
      await digitalKhattDataService.switchRewayah('warsh');
    });

    expect(useMushafSettingsStore.getState().mushafRenderer).toBe('dk_indopak');
    expect(digitalKhattDataService.rewayah).toBe('warsh');
    expect(digitalKhattDataService.servedLineLayout).toBe('1421r');
    expect(headers()).toEqual([4]);
    expect(verseKeys()).not.toEqual(indopakKeys);
    expect(rowCount()).toBeGreaterThan(0);
  });
});
