// @ai-generated
// The Mushaf data loads after the splash, so a widget snapshot can come before
// it. The Continue Reading line that the last published snapshot showed stays
// in the Mushaf session store, so the widget keeps it.
import type {WidgetSnapshot} from 'bayaan-widgets';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';

type Stores = Map<string, Map<string, unknown>>;
type MockGlobals = typeof globalThis & {__mmkvStores?: Stores};

// Shared by every module registry below, so a fresh registry reads what an
// earlier one wrote, the way a new process reads the same MMKV files.
jest.mock('react-native-mmkv', () => {
  const g = globalThis as MockGlobals;
  g.__mmkvStores = g.__mmkvStores ?? new Map();
  const stores = g.__mmkvStores;
  return {
    createMMKV: ({id}: {id: string}) => {
      if (!stores.has(id)) stores.set(id, new Map());
      const data = stores.get(id) as Map<string, unknown>;
      return {
        getString: (key: string) => {
          const value = data.get(key);
          return typeof value === 'string' ? value : undefined;
        },
        getNumber: (key: string) => {
          const value = data.get(key);
          return typeof value === 'number' ? value : undefined;
        },
        getBoolean: (key: string) => {
          const value = data.get(key);
          return typeof value === 'boolean' ? value : undefined;
        },
        set: (key: string, value: unknown) => data.set(key, value),
      };
    },
  };
});

const mockWrites: WidgetSnapshot[] = [];
const mockReloads: string[][] = [];
jest.mock('bayaan-widgets', () => ({
  ...jest.requireActual('bayaan-widgets'),
  writeSnapshot: (s: WidgetSnapshot) => mockWrites.push(s),
  reloadWidgets: (kinds: string[]) => mockReloads.push([...kinds]),
  hasArtwork: () => false,
  cacheArtwork: async () => false,
}));

const mockDk: {
  initialized: boolean;
  edition: PageEdition;
  map: Record<number, number>;
} = {initialized: true, edition: 'madani', map: {}};
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    get initialized() {
      return mockDk.initialized;
    },
    // The page edition the reader serves once the data has loaded.
    get servedPageEdition() {
      return mockDk.edition;
    },
    getVerseText: () => 'one two three four five six seven',
    // The surah the reader's header names on a page of the served edition.
    getPageToSurah: () => mockDk.map,
  },
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {getOrderedVerseKeysForPage: () => ['18:75']},
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {
    getState: () => ({
      queue: {tracks: [], currentIndex: 0},
      playback: {state: 'paused', position: 0, duration: 0, rate: 1},
    }),
  },
}));
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: {getState: () => ({recentTracks: []})},
}));
jest.mock('@/store/reciterStore', () => ({
  useReciterStore: {getState: () => ({defaultReciter: {id: ''}})},
}));
jest.mock('@/store/themeStore', () => ({
  useThemeStore: {getState: () => ({themeMode: 'system'})},
}));
jest.mock('@/store/adhkarStore', () => ({
  useAdhkarStore: {getState: () => ({dhikrCounts: {}})},
}));
jest.mock('@/store/adhkarSessionStore', () => ({
  useAdhkarSessionStore: {getState: () => ({session: null})},
}));
jest.mock('../enabledWidgets', () => ({
  isWidgetEnabled: () => false,
  enabledKinds: (kinds: string[]) => kinds,
}));
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: () => null,
}));
jest.mock('@/utils/artworkUtils', () => ({getReciterArtwork: () => ''}));
jest.mock('../handleWidgetCommand', () => ({
  handleWidgetCommand: async () => undefined,
}));
jest.mock('../live-activity/syncLiveActivity', () => ({
  noteSnapshotForLiveActivity: () => undefined,
}));

const LINE = 'one two three four five six';

type Modules = {
  sync: typeof import('../syncWidgets');
  collect: typeof import('../collectSnapshotInput');
  build: typeof import('../buildSnapshot');
};

// A fresh module registry: a new process with the same MMKV files, whose
// last-read page (of the edition, Madani when none) was saved before, with
// the surah the reader named on it when one is given.
function newProcess(
  lastReadPage: number,
  edition?: PageEdition,
  namedSurah?: number,
): Modules {
  let mods: Modules | null = null;
  jest.isolateModules(() => {
    const {mushafSessionStore} =
      require('@/services/mushaf/MushafSessionStore') as typeof import('@/services/mushaf/MushafSessionStore');
    if (namedSurah === undefined) {
      mushafSessionStore.setLastReadPage(lastReadPage, edition);
    } else {
      mushafSessionStore.setLastRead(lastReadPage, namedSurah, edition);
    }
    mods = {
      sync: require('../syncWidgets'),
      collect: require('../collectSnapshotInput'),
      build: require('../buildSnapshot'),
    };
  });
  if (!mods) throw new Error('modules failed to load');
  return mods;
}

// The line kept for a page of an edition, as a new process reads it.
function keptLine(page: number, edition: PageEdition): string {
  let line = '';
  jest.isolateModules(() => {
    const {mushafSessionStore} =
      require('@/services/mushaf/MushafSessionStore') as typeof import('@/services/mushaf/MushafSessionStore');
    line = mushafSessionStore.getLastOpeningText(page, edition);
  });
  return line;
}

function storeContents(): string {
  const stores = (globalThis as MockGlobals).__mmkvStores ?? new Map();
  return JSON.stringify([...stores].map(([id, m]) => [id, [...m]]));
}

// A cold start after a session that published the card with the data
// loaded: the new process takes a snapshot before the data loads, then one
// after. Returns the card the first session published, the card of the cold
// start, and whether the load rewrote the snapshot and what it reloaded.
function coldStart(lastReadPage: number, edition: PageEdition) {
  newProcess(lastReadPage, edition).sync.flushWidgetSnapshot();
  const published = mockWrites[mockWrites.length - 1].lastRead;
  mockDk.initialized = false;
  const {sync} = newProcess(lastReadPage, edition);
  sync.flushWidgetSnapshot();
  const cold = mockWrites[mockWrites.length - 1].lastRead;
  const writes = mockWrites.length;
  mockReloads.length = 0;
  mockDk.initialized = true;
  sync.flushWidgetSnapshot();
  return {
    published,
    cold,
    rewritten: mockWrites.length > writes,
    reloaded: mockReloads.flat(),
  };
}

beforeEach(() => {
  (globalThis as MockGlobals).__mmkvStores?.clear();
  mockWrites.length = 0;
  mockReloads.length = 0;
  mockDk.initialized = true;
  mockDk.edition = 'madani';
  mockDk.map = {295: 18, 296: 18};
});

it('keeps the line when a snapshot comes before the Mushaf data loads', () => {
  newProcess(295).sync.flushWidgetSnapshot();
  expect(mockWrites[0].lastRead?.openingText).toBe(LINE);

  mockDk.initialized = false;
  newProcess(295).sync.flushWidgetSnapshot();
  expect(mockWrites).toHaveLength(2);
  expect(mockWrites[1].lastRead).toEqual(mockWrites[0].lastRead);
});

it('shows no line for a page whose line was not published', () => {
  newProcess(295).sync.flushWidgetSnapshot();
  mockDk.initialized = false;
  newProcess(296).sync.flushWidgetSnapshot();
  expect(mockWrites[1].lastRead?.page).toBe(296);
  expect(mockWrites[1].lastRead?.openingText).toBe('');
});

it('a snapshot that is only built writes nothing', () => {
  const {collect, build} = newProcess(295);
  const before = storeContents();
  const snapshot = build.buildSnapshot(
    collect.collectSnapshotInput(new Date()),
  );
  expect(snapshot.lastRead?.openingText).toBe(LINE);
  expect(storeContents()).toBe(before);
});

it('keeps the line of an IndoPak page for a snapshot before the data loads', () => {
  mockDk.edition = 'indopak';
  newProcess(609, 'indopak').sync.flushWidgetSnapshot();
  expect(mockWrites[0].lastRead).toMatchObject({
    page: 603,
    edition: 'indopak',
    editionPage: 609,
    pageCount: 610,
    openingText: LINE,
  });
  // Kept for the page the widget showed: IndoPak's 609, not Madani's 603.
  expect(keptLine(609, 'indopak')).toBe(LINE);
  expect(keptLine(603, 'madani')).toBe('');

  // Before the data loads, the served edition is not settled (here it reads
  // Madani): the page is shown in the edition of the card published last,
  // here as it was read, with the line kept for it.
  mockDk.initialized = false;
  mockDk.edition = 'madani';
  newProcess(609, 'indopak').sync.flushWidgetSnapshot();
  expect(mockWrites).toHaveLength(2);
  expect(mockWrites[1].lastRead).toEqual(mockWrites[0].lastRead);
});

it('shows an IndoPak page on its Madani page when Madani is served', () => {
  newProcess(609, 'indopak').sync.flushWidgetSnapshot();
  const lastRead = mockWrites[0].lastRead;
  expect(lastRead?.page).toBe(603);
  expect(lastRead?.openingText).toBe(LINE);
  // A Madani page has none of the edition fields.
  expect(Object.keys(lastRead ?? {})).toEqual([
    'page',
    'surahId',
    'surahName',
    'juz',
    'openingText',
  ]);
  expect(keptLine(603, 'madani')).toBe(LINE);
  expect(keptLine(609, 'indopak')).toBe('');
});

it('shows the card again before the data loads when IndoPak was read and Madani is served', () => {
  // A font switch in Settings, and the reader not opened since. Madani 603
  // holds most of IndoPak 609, and its header names Al-Masad, the last of
  // the three surahs that start on it.
  mockDk.map = {603: 111};
  const {published, cold, rewritten, reloaded} = coldStart(609, 'indopak');
  expect(published).toEqual({
    page: 603,
    surahId: 111,
    surahName: 'Al-Masad',
    juz: 30,
    openingText: LINE,
  });
  expect(cold).toEqual(published);
  expect(rewritten).toBe(false);
  expect(reloaded).not.toContain('ContinueReading');
});

it('shows the card again before the data loads when Madani was read and IndoPak is served', () => {
  mockDk.edition = 'indopak';
  const {published, cold, rewritten, reloaded} = coldStart(300, 'madani');
  expect(published).toMatchObject({
    page: 300,
    edition: 'indopak',
    editionPage: 300,
    openingText: LINE,
  });
  expect(cold).toEqual(published);
  expect(rewritten).toBe(false);
  expect(reloaded).not.toContain('ContinueReading');
});

it('names the surah the reader named on an IndoPak page, before and after the data loads', () => {
  // Al-Masad starts on IndoPak 609, whose header names Al-Ikhlas, the last
  // surah to start on it.
  mockDk.edition = 'indopak';
  mockDk.map = {609: 112};
  newProcess(609, 'indopak', 111).sync.flushWidgetSnapshot();
  mockDk.initialized = false;
  newProcess(609, 'indopak', 111).sync.flushWidgetSnapshot();
  expect(mockWrites.map(s => s.lastRead?.surahId)).toEqual([111, 111]);
});

it('does not name a Madani page with the surah named on the IndoPak page of its number', () => {
  // The reader named Al-Hijr on IndoPak 261, where it starts. Madani 261
  // holds most of that page and is still Ibrahim's: Al-Hijr starts on
  // Madani 262.
  mockDk.map = {261: 14};
  newProcess(261, 'indopak', 15).sync.flushWidgetSnapshot();
  const lastRead = mockWrites[0].lastRead;
  expect([lastRead?.page, lastRead?.surahId]).toEqual([261, 14]);
});

it('reads the served text and map only for pages of the edition served', () => {
  // Madani is served: its text and map number Madani pages, and tell nothing
  // of the IndoPak page of the same number.
  const input = newProcess(295).collect.collectSnapshotInput(new Date());
  expect(input.openingTextForPage(295, 'madani')).toBe(LINE);
  expect(input.surahIdForPage?.(295, 'madani')).toBe(18);
  expect(input.openingTextForPage(295, 'indopak')).toBe('');
  expect(input.surahIdForPage?.(295, 'indopak')).toBeNull();
});
