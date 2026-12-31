// Characterization of develop's startup sequence (spec Layer 1). Pins the
// registration order, the critical flags and the failure tolerance of the
// services that touch content databases, so the content-sync rewiring of the
// Translation DB and Tafseer DB block cannot change them unnoticed.
const mockCalls: string[] = [];
const mockFailing = new Set<string>();

function mockStep(name: string): () => Promise<void> {
  return async (): Promise<void> => {
    mockCalls.push(name);
    if (mockFailing.has(name)) throw new Error(`${name} failed`);
  };
}

function mockSyncStep(name: string): () => void {
  return (): void => {
    mockCalls.push(name);
  };
}

function mockStore(state: Record<string, unknown>): {
  getState: () => Record<string, unknown>;
} {
  return {getState: () => state};
}

jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {initialize: mockStep('analytics.initialize')},
}));
jest.mock('@/services/database/DatabaseService', () => ({
  databaseService: {initialize: mockStep('database.initialize')},
}));
jest.mock('@/services/adhkar/AdhkarService', () => ({
  adhkarService: {initialize: mockStep('adhkar.initialize')},
}));
jest.mock('@/services/playlist/PlaylistService', () => ({
  playlistService: {initialize: mockStep('playlist.initialize')},
}));
jest.mock('@/services/uploads/UploadsService', () => ({
  uploadsService: {
    initialize: mockStep('uploads.initialize'),
    maybeRunOrphanCleanup: mockStep('uploads.maybeRunOrphanCleanup'),
  },
}));
jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {initialize: mockStep('annotations.initialize')},
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialize: mockStep('mushafPreload.initialize')},
}));
jest.mock('@/services/mushaf/QulDataService', () => ({
  qulDataService: {initialize: mockStep('qul.initialize')},
}));
jest.mock('@/services/translation/TranslationDbService', () => ({
  translationDbService: {initialize: mockStep('translationDb.initialize')},
}));
// @ai-start
jest.mock('@/store/translationStore', () => ({
  useTranslationStore: mockStore({
    loadDownloadedMeta: mockStep('translationStore.loadDownloadedMeta'),
  }),
}));
jest.mock('@/services/translation/selectedTranslation', () => ({
  followSelectedTranslation: mockSyncStep(
    'selectedTranslation.followSelectedTranslation',
  ),
}));
// @ai-end
// The splash, which the root layout hides once the boot is done.
let mockHideSplash: () => void = () => undefined;
let mockSplashHidden: Promise<void> = Promise.resolve();
jest.mock('@/utils/splashHidden', () => ({
  whenSplashHidden: () => mockSplashHidden,
}));
jest.mock('@/services/tafseer/TafseerDbService', () => ({
  tafseerDbService: {
    initialize: mockStep('tafseerDb.initialize'),
  },
}));
jest.mock('@/store/tafseerStore', () => ({
  useTafseerStore: mockStore({
    loadDownloadedMeta: mockStep('tafseerStore.loadDownloadedMeta'),
  }),
}));
jest.mock('@/store/translationStore', () => ({
  useTranslationStore: mockStore({
    loadDownloadedMeta: mockStep('translationStore.loadDownloadedMeta'),
  }),
}));
jest.mock('@/services/wbw/wbwEditionController', () => ({
  startWbwEditionController: mockStep('wbw.initialize'), // @ai
}));
jest.mock('@/components/mushaf/BookmarkChips', () => ({
  warmBookmarkCache: mockStep('bookmarkChips.warmBookmarkCache'),
}));
jest.mock('@/services/timestamps/TimestampService', () => ({
  timestampService: {initialize: mockStep('timestamps.initialize')},
}));
jest.mock('@/services/mushaf/ThemeDataService', () => ({
  themeDataService: {init: mockSyncStep('themeData.init')},
}));
jest.mock('@/store/timestampStore', () => ({
  useTimestampStore: mockStore({
    loadFollowAlongRegistry: mockSyncStep(
      'timestampStore.loadFollowAlongRegistry',
    ),
  }),
}));
jest.mock('@/store/adhkarStore', () => ({
  useAdhkarStore: mockStore({
    loadCategories: mockStep('adhkarStore.loadCategories'),
  }),
}));
jest.mock('@/store/playlistsStore', () => ({
  usePlaylistsStore: mockStore({
    loadPlaylists: mockStep('playlistsStore.loadPlaylists'),
  }),
}));
jest.mock('@/store/uploadsStore', () => ({
  useUploadsStore: mockStore({
    loadRecitations: mockStep('uploadsStore.loadRecitations'),
    loadCustomReciters: mockStep('uploadsStore.loadCustomReciters'),
  }),
}));
jest.mock('@/store/reciterStore', () => ({useReciterStore: mockStore({})}));
jest.mock('@/store/ambientStore', () => ({useAmbientStore: mockStore({})}));
jest.mock('@/store/adhkarSettingsStore', () => ({
  useAdhkarSettingsStore: mockStore({}),
}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: mockStore({}),
}));
jest.mock('@/store/themeStore', () => ({useThemeStore: mockStore({})}));
jest.mock('@/store/playCountStore', () => ({
  usePlayCountStore: mockStore({}),
}));
jest.mock('@/services/player/store/lovedStore', () => ({
  useLovedStore: mockStore({}),
}));
jest.mock('@/services/player/store/recentlyPlayedStore', () => ({
  useRecentlyPlayedStore: mockStore({}),
}));
jest.mock('@/services/player/store/favoriteRecitersStore', () => ({
  useFavoriteRecitersStore: mockStore({}),
}));
jest.mock('expo-font', () => ({loadAsync: mockStep('fonts.loadAsync')}));
jest.mock('@/services/car', () => ({startCarIntegration: jest.fn()}));
jest.mock('@/services/reciterMergeMigration', () => ({
  applyReciterMergesToSavedData: mockStep('reciterMerges.apply'),
}));
jest.mock('@/services/removedReciterSweep', () => ({
  applyReciterRemovalsToSavedData: mockStep('reciterRemovals.apply'),
}));

type Initializer = typeof import('../AppInitializer').appInitializer;

function freshInitializer(): Initializer {
  let initializer: Initializer | undefined;
  jest.isolateModules(() => {
    initializer = require('../AppInitializer').appInitializer;
  });
  if (!initializer) throw new Error('AppInitializer not loaded');
  return initializer;
}

function indexOf(step: string): number {
  const i = mockCalls.indexOf(step);
  if (i < 0) throw new Error(`step not called: ${step}`);
  return i;
}

/** The root layout hides the splash; what waited for it runs. */
async function hideSplash(): Promise<void> {
  mockHideSplash();
  await mockSplashHidden;
  await Promise.resolve();
}

// Develop's registrations after the priority sort (stable for equal
// priorities, so registration order breaks ties).
const REGISTRATIONS = [
  {name: 'Analytics', priority: 0, critical: false},
  {name: 'Database', priority: 1, critical: true},
  {name: 'Playlist Service', priority: 2, critical: true},
  {name: 'Playlists Data', priority: 3, critical: false},
  {name: 'Store Hydration', priority: 3, critical: false},
  {name: 'Adhkar Service', priority: 4, critical: false},
  {name: 'Adhkar Store Data', priority: 6, critical: false},
  {name: 'Uploads Service', priority: 6, critical: false},
  {name: 'Verse Annotations', priority: 7, critical: false},
  // Added by QF user sync (#320): opens the sync tables after annotations.
  {name: 'QF Sync Storage', priority: 8, critical: false},
  {name: 'Timestamps', priority: 9, critical: false},
  {name: 'Theme Data', priority: 10, critical: false},
  {name: 'Arabic Fonts', priority: 10, critical: false},
  {name: 'QUL Data', priority: 10, critical: false},
  {name: 'Translation DB', priority: 10, critical: false},
  {name: 'Tafseer DB', priority: 10, critical: false},
  {name: 'WBW Data', priority: 10, critical: false},
];

// The first step each non-critical service runs, in registration order.
const NON_CRITICAL_FIRST_STEPS = [
  'analytics.initialize',
  'reciterMerges.apply',
  'adhkar.initialize',
  'adhkarStore.loadCategories',
  'uploads.initialize',
  'annotations.initialize',
  'timestamps.initialize',
  'themeData.init',
  'fonts.loadAsync',
  'qul.initialize',
  'translationDb.initialize',
  'tafseerDb.initialize',
  'wbw.initialize',
];

beforeEach(() => {
  mockCalls.length = 0;
  mockFailing.clear();
  mockSplashHidden = new Promise<void>(resolve => {
    mockHideSplash = resolve;
  });
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  jest.spyOn(console, 'error').mockImplementation(() => undefined);
});

afterEach(() => {
  jest.restoreAllMocks();
});

describe('AppInitializer startup (characterization, develop behavior)', () => {
  it('registers services in this priority order with these critical flags', () => {
    const services = freshInitializer().getServices();
    expect(
      services.map(s => ({
        name: s.name,
        priority: s.priority,
        critical: s.critical,
      })),
    ).toEqual(REGISTRATIONS);
  });

  it('runs critical services first in order, then starts every non-critical service', async () => {
    const initializer = freshInitializer();
    await initializer.initialize();
    expect(initializer.isInitialized()).toBe(true);
    expect(mockCalls.slice(0, 2)).toEqual([
      'database.initialize',
      'playlist.initialize',
    ]);
    // Non-critical services start in parallel: their first steps run
    // synchronously in registration order before any of them awaits.
    expect(mockCalls.slice(2, 2 + NON_CRITICAL_FIRST_STEPS.length)).toEqual(
      NON_CRITICAL_FIRST_STEPS,
    );
  });

  // Changed by content-sync Task 8: bundled Ibn Kathir removed (QF terms); tafsir now arrives via Content Sync.
  it('runs the Tafseer DB steps in order: open, store meta (no bundled import)', async () => {
    await freshInitializer().initialize();
    const open = indexOf('tafseerDb.initialize');
    const meta = indexOf('tafseerStore.loadDownloadedMeta');
    expect(open).toBeLessThan(meta);
    expect(mockCalls).not.toContain('tafseerDb.importBundledIbnKathir');
  });

  // @ai-start
  // The downloaded translations (and their names) and the selected
  // translation used to be loaded only by the Translations screen and the
  // audio player. After a restart a downloaded translation showed as its raw
  // id, and the Mushaf list view showed Saheeh under the selected name.
  it('runs the Translation DB steps in order: open, store meta, follow the selection', async () => {
    await freshInitializer().initialize();
    await hideSplash();
    const open = indexOf('translationDb.initialize');
    const meta = indexOf('translationStore.loadDownloadedMeta');
    const follow = indexOf('selectedTranslation.followSelectedTranslation');
    expect(open).toBeLessThan(meta);
    expect(meta).toBeLessThan(follow);
  });
  // @ai-end

  // Following the selection builds the verse data (the Quran and
  // transliteration JSON, 6,236 verse objects) on the JS thread. Inside
  // initialize(), which the splash waits for, it held the splash on every
  // launch, also the ones that never show a verse.
  it('follows the selected translation only once the splash is hidden', async () => {
    await freshInitializer().initialize();
    expect(mockCalls).not.toContain(
      'selectedTranslation.followSelectedTranslation',
    );
    await hideSplash();
    expect(
      mockCalls.filter(
        c => c === 'selectedTranslation.followSelectedTranslation',
      ),
    ).toHaveLength(1);
  });

  it('runs every content-touching step exactly once', async () => {
    await freshInitializer().initialize();
    await hideSplash();
    for (const step of [
      'translationDb.initialize',
      'translationStore.loadDownloadedMeta', // @ai
      'selectedTranslation.followSelectedTranslation', // @ai
      'tafseerDb.initialize',
      'tafseerStore.loadDownloadedMeta',
      'annotations.initialize',
      'database.initialize',
      'uploads.initialize',
      'adhkar.initialize',
    ]) {
      expect(mockCalls.filter(c => c === step)).toHaveLength(1);
    }
  });

  // Changed by content-sync Task 8: bundled Ibn Kathir removed (QF terms); tafsir now arrives via Content Sync.
  it('completes startup when the Tafseer DB fails to open, skipping its later steps', async () => {
    mockFailing.add('tafseerDb.initialize');
    const initializer = freshInitializer();
    await expect(initializer.initialize()).resolves.toBeUndefined();
    expect(initializer.isInitialized()).toBe(true);
    expect(mockCalls).not.toContain('tafseerStore.loadDownloadedMeta');
    expect(mockCalls).toContain('translationDb.initialize');
    expect(mockCalls).toContain('annotations.initialize');
    expect(mockCalls).toContain('wbw.initialize');
    expect(console.warn).toHaveBeenCalledWith(
      '[AppInitializer] Non-critical service Tafseer DB failed, continuing...',
      expect.any(Error),
    );
  });

  it('moves saved data off merged reciters before loading playlists, and still loads them if that fails', async () => {
    await freshInitializer().initialize();
    expect(indexOf('reciterMerges.apply')).toBeLessThan(
      indexOf('playlistsStore.loadPlaylists'),
    );

    mockCalls.length = 0;
    mockFailing.add('reciterMerges.apply');
    await freshInitializer().initialize();
    expect(mockCalls).toContain('playlistsStore.loadPlaylists');
  });

  // @ai-start
  it('removes saved data of removed reciters after merges and before loading playlists, and still loads them if that fails', async () => {
    await freshInitializer().initialize();
    expect(indexOf('reciterMerges.apply')).toBeLessThan(
      indexOf('reciterRemovals.apply'),
    );
    expect(indexOf('reciterRemovals.apply')).toBeLessThan(
      indexOf('playlistsStore.loadPlaylists'),
    );

    mockCalls.length = 0;
    mockFailing.add('reciterRemovals.apply');
    await freshInitializer().initialize();
    expect(mockCalls).toContain('playlistsStore.loadPlaylists');
  });
  // @ai-end

  it('completes startup when the Translation DB fails to open', async () => {
    mockFailing.add('translationDb.initialize');
    const initializer = freshInitializer();
    await initializer.initialize();
    await hideSplash();
    expect(initializer.isInitialized()).toBe(true);
    expect(mockCalls).toContain('tafseerStore.loadDownloadedMeta');
    // @ai-start
    // Nothing downloaded can be listed, but a bundled translation (Clear
    // Quran) needs no database and is still applied.
    expect(mockCalls).not.toContain('translationStore.loadDownloadedMeta');
    expect(mockCalls).toContain(
      'selectedTranslation.followSelectedTranslation',
    );
    expect(console.warn).toHaveBeenCalledWith(
      '[AppInitializer] Non-critical service Translation DB failed, continuing...',
      expect.any(Error),
    );
    // @ai-end
  });

  it('aborts startup when a critical service fails, before any non-critical service runs', async () => {
    mockFailing.add('database.initialize');
    const initializer = freshInitializer();
    await expect(initializer.initialize()).rejects.toThrow(
      'database.initialize failed',
    );
    expect(initializer.isInitialized()).toBe(false);
    expect(mockCalls).toEqual(['database.initialize']);
  });
});
