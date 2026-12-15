// @ai-generated
/**
 * IndoPak's own lines (line layout 'indopak', 610 pages): lineLayoutFor is
 * mocked with lineLayoutWithIndoPakPages, the line layout it gives while
 * INDOPAK_OWN_PAGES is true, so these cases keep the 610 pages whatever the
 * flag. The real DigitalKhattDataService over the bundled DBs
 * (bundledDkSqlite: node:sqlite, Node >= 22.13; skipped without it), with
 * the real settings store, a fresh app for each case:
 *
 * - a switch to IndoPak sets the pages on its 610 at once, and the pages
 *   wait there for the IndoPak words (isPageTextPending): no frame draws the
 *   Uthmani words on those lines while the words load;
 * - a commit of a rewayah IndoPak's pages do not serve takes the 1421H lines
 *   inside the commit, before any store subscriber sees its store change,
 *   announces them once, layout listeners first, and closes the IndoPak
 *   words;
 * - IndoPak to Madani 1441 is one update, and closes the IndoPak words;
 * - a failed load or a failed read ends the wait: the Uthmani words, still
 *   on IndoPak's lines, without tajweed;
 * - the Madani fonts among themselves change nothing;
 * - before initialize() nothing opens the IndoPak words, and what the pages
 *   serve, read the first time, is no change;
 * - a launch, and a reset, wait on IndoPak's lines too.
 */
// The storage the settings store hydrates from. A read waits for
// `mockStorage.gate` while it is set.
const mockStorage = {
  disk: new Map<string, string>(),
  gate: null as Promise<void> | null,
};
jest.mock('@react-native-async-storage/async-storage', () => ({
  getItem: async (key: string) => {
    if (mockStorage?.gate) await mockStorage.gate;
    return mockStorage?.disk.get(key) ?? null;
  },
  setItem: async (key: string, value: string) => {
    mockStorage.disk.set(key, value);
  },
  removeItem: async (key: string) => {
    mockStorage.disk.delete(key);
  },
}));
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
// The settings store asks for the device language; the real module loads all
// of expo, which cannot be loaded a second time after jest.resetModules().
jest.mock('expo-localization', () => ({
  getLocales: () => [{languageCode: 'en'}],
}));
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
// IndoPak's own pages, for every case of this file.
jest.mock('../mushafLineLayout', () => {
  const actual = jest.requireActual('../mushafLineLayout');
  return {...actual, lineLayoutFor: actual.lineLayoutWithIndoPakPages};
});

import type {MushafRenderer} from '@/store/mushafSettingsStore';
import type {IndexedTajweedData} from '@/utils/tajweedLoader';
import {hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';
import {MUSHAF_TABLES_INDOPAK_SHA256} from '../rewayahDataManifest';

jest.setTimeout(120_000);

const describeWithSqlite = hasNodeSqlite() ? describe : describe.skip;

const SHA8_INDOPAK = MUSHAF_TABLES_INDOPAK_SHA256.slice(0, 8);
/** Hafs on IndoPak's own lines, with the Uthmani words. */
const HAFS_ON_INDOPAK_LINES = `hafs@d6f5ffbd.${SHA8_INDOPAK}`;

type ServiceModule = typeof import('../DigitalKhattDataService');
type Service = ServiceModule['digitalKhattDataService'];
type Store =
  typeof import('@/store/mushafSettingsStore').useMushafSettingsStore;

/** A fresh app: a new module registry, its settings store and its service. */
interface App {
  dk: Service;
  service: ServiceModule;
  store: Store;
  selection: typeof import('@/components/sheets/rewayahSelection');
  isTajweedEnabled: typeof import('@/components/mushaf/skia/pageOverlays').isTajweedEnabled;
  getLineTajweedMap: typeof import('../TajweedMappingService').getLineTajweedMap;
  getLineWordSpans: typeof import('../lineWordSpans').getLineWordSpans;
}

function hydrated(store: Store): Promise<void> {
  if (store.persist.hasHydrated()) return Promise.resolve();
  return new Promise(resolve => {
    const off = store.persist.onFinishHydration(() => {
      off();
      resolve();
    });
  });
}

/**
 * A cold start. With `saved`, the settings the last session saved (read when
 * the store hydrates); without, Hafs under Madani 1421 once hydrated.
 * `beforeService` runs before the service module loads: a store subscriber
 * it adds runs before the service's own at each store change.
 */
async function launch(
  saved?: MushafRenderer,
  beforeService?: (store: Store) => void,
): Promise<App> {
  mockStorage.disk.clear();
  if (saved) {
    mockStorage.disk.set(
      'mushaf-settings',
      JSON.stringify({
        state: {mushafRenderer: saved, uthmaniFont: 'v2', rewayah: 'hafs'},
        version: 22,
      }),
    );
  }
  jest.resetModules();
  const store: Store =
    require('@/store/mushafSettingsStore').useMushafSettingsStore;
  if (!mockStorage.gate) {
    await hydrated(store);
    if (!saved) {
      store.setState({
        rewayah: 'hafs',
        mushafRenderer: 'dk_v1',
        uthmaniFont: 'v1',
      });
    }
  }
  beforeService?.(store);
  const service: ServiceModule = require('../DigitalKhattDataService');
  return {
    dk: service.digitalKhattDataService,
    service,
    store,
    selection: require('@/components/sheets/rewayahSelection'),
    isTajweedEnabled: require('@/components/mushaf/skia/pageOverlays')
      .isTajweedEnabled,
    getLineTajweedMap: require('../TajweedMappingService').getLineTajweedMap,
    getLineWordSpans: require('../lineWordSpans').getLineWordSpans,
  };
}

const choose = (app: App, renderer: MushafRenderer) =>
  app.store.getState().setMushafRenderer(renderer);

async function until(condition: () => boolean, what: string): Promise<void> {
  for (let tries = 0; tries < 5000 && !condition(); tries++) {
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  if (!condition()) throw new Error(`Timed out waiting for ${what}`);
}

/** What the service announces, in order, and how often it notifies. */
function watch(dk: Service) {
  const events: string[] = [];
  let notifications = 0;
  const offs = [
    dk.onLineLayoutChange(layout => events.push(`lines ${layout}`)),
    dk.onRewayahChange(rewayah => events.push(`text of ${rewayah}`)),
    dk.subscribeCacheChanges(() => {
      notifications += 1;
      events.push(
        `notify: ${dk.pageText} on ${dk.servedLineLayout}${
          dk.isPageTextPending ? ', pending' : ''
        }`,
      );
    }),
  ];
  return {
    events,
    notifications: () => notifications,
    off: () => offs.forEach(off => off()),
  };
}

/**
 * Holds the service's next open of the IndoPak words until `release` (the
 * real open then runs) or `fail`. `calls` counts every open.
 */
function holdOpen(dk: Service) {
  const internals = dk as unknown as {
    openIndoPakStore(): Promise<unknown>;
  };
  const open = internals.openIndoPakStore.bind(dk);
  let release: () => void = () => undefined;
  let fail: (error: unknown) => void = () => undefined;
  const spy = jest.spyOn(internals, 'openIndoPakStore').mockImplementationOnce(
    () =>
      new Promise((resolve, reject) => {
        release = () => {
          open().then(resolve, reject);
        };
        fail = reject;
      }),
  );
  return {
    release: () => release(),
    fail: (error: unknown) => fail(error),
    calls: () => spy.mock.calls.length,
  };
}

/**
 * Tajweed data for each verse of a line, with no word of the line in it:
 * each word takes the rules its letters give, so the map is not empty where
 * tajweed is painted.
 */
function tajweedData(
  app: App,
  page: number,
  lineIndex: number,
): IndexedTajweedData {
  const line = app.dk.getPageLines(page)[lineIndex];
  return Object.fromEntries(
    app
      .getLineWordSpans(line, app.dk)
      .map(span => [
        span.info.verseKey,
        [{location: `${span.info.verseKey}:99`, segments: []}],
      ]),
  ) as unknown as IndexedTajweedData;
}

let consoleSpies: jest.SpyInstance[] = [];
beforeEach(() => {
  consoleSpies = [
    jest.spyOn(console, 'log').mockImplementation(() => undefined),
    jest.spyOn(console, 'warn').mockImplementation(() => undefined),
  ];
});
afterEach(() => {
  for (const spy of consoleSpies) spy.mockRestore();
  mockStorage.gate = null;
  mockStorage.disk.clear();
});

describeWithSqlite("IndoPak's own lines", () => {
  it('a switch to IndoPak sets its 610 pages at once, and the pages wait there for the IndoPak words', async () => {
    const app = await launch();
    await app.dk.initialize();
    expect(app.dk.servedLineLayout).toBe('1421');
    const version = app.dk.getCacheVersion();
    const hold = holdOpen(app.dk);
    const watcher = watch(app.dk);

    choose(app, 'dk_indopak');

    // One notification, at once: the lines changed, the text did not.
    expect(watcher.events).toEqual([
      'lines indopak',
      'notify: uthmani on indopak, pending',
    ]);
    expect(hold.calls()).toBe(1);
    expect(app.dk.getCacheVersion()).toBe(version + 1);
    expect(app.dk.servedLineLayout).toBe('indopak');
    expect(app.dk.servedPageEdition).toBe('indopak');
    expect(app.dk.getPageCount()).toBe(610);
    expect(app.dk.getPageLines(610)).toHaveLength(10);
    expect(app.dk.pageText).toBe('uthmani');
    expect(app.dk.isPageTextPending).toBe(true);
    expect(app.dk.getLayoutIdentityKey()).toBe(HAFS_ON_INDOPAK_LINES);
    expect(app.dk.getLayoutIdentityKey()).toBe(
      app.service.getRewayahDataIdentityKey('hafs', 'indopak'),
    );

    // The words load: one more notification, for the text.
    watcher.events.length = 0;
    hold.release();
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    expect(watcher.events).toEqual([
      'text of hafs',
      'notify: indopak on indopak',
    ]);
    expect(app.dk.isPageTextPending).toBe(false);
    expect(app.dk.getCacheVersion()).toBe(version + 2);
    expect(app.dk.getLayoutIdentityKey()).toBe(
      app.service.getIndoPakTextIdentityKey(),
    );
    expect(app.service.getIndoPakTextIdentityKey()).toMatch(
      new RegExp(`^${HAFS_ON_INDOPAK_LINES}\\.indopak-[0-9a-f]{8}$`),
    );
    watcher.off();
  });

  it('a Warsh commit takes the 1421H lines inside the commit, and announces them once, layout listeners first', async () => {
    const app = await launch();
    await app.dk.initialize();
    choose(app, 'dk_indopak');
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    const watcher = watch(app.dk);
    // What a store subscriber sees at each store change, and how many cache
    // notifications there were by then.
    const seen: unknown[][] = [];
    const offStore = app.store.subscribe(state =>
      seen.push([
        state.mushafRenderer,
        app.dk.servedLineLayout,
        app.dk.pageText,
        app.dk.getLayoutIdentityKey(),
        watcher.notifications(),
      ]),
    );

    await expect(app.selection.selectMushafRewayah('warsh')).resolves.toEqual({
      kind: 'switched',
      rewayah: 'warsh',
    });

    offStore();
    watcher.off();
    // The store follows the commit (Warsh under Madani 1421): at its write
    // inside the commit, its subscribers see Warsh's words on Madani 1421's
    // lines, before any notification. (The selection writes the same values
    // again once the switch is done.)
    const warsh = [
      'dk_v2',
      '1421r',
      'uthmani',
      app.service.getRewayahDataIdentityKey('warsh', '1421r'),
    ];
    expect(seen[0]).toEqual([...warsh, 0]);
    for (const entry of seen) expect(entry.slice(0, 4)).toEqual(warsh);
    expect(watcher.notifications()).toBe(1);
    expect(watcher.events).toEqual([
      'lines 1421r',
      'text of warsh',
      'notify: uthmani on 1421r',
    ]);
    expect(app.store.getState()).toMatchObject({
      rewayah: 'warsh',
      mushafRenderer: 'dk_v2',
    });
    expect(app.dk.getPageCount()).toBe(604);
    expect(app.dk.getPageLines(605)).toEqual([]);
    expect(app.dk.isPageTextPending).toBe(false);
  });

  it('a Warsh commit by the service itself is settled before any store subscriber sees it, and closes the IndoPak words', async () => {
    // At each store change, what a subscriber added before the service's own
    // subscription sees: the store's renderer and what the service serves.
    const seen: unknown[][] = [];
    let dk: Service | null = null;
    const app = await launch(undefined, store => {
      store.subscribe(state => {
        if (!dk?.initialized) return;
        seen.push([
          state.mushafRenderer,
          dk.servedLineLayout,
          dk.pageText,
          dk.getLayoutIdentityKey(),
        ]);
      });
    });
    dk = app.dk;
    await app.dk.initialize();
    choose(app, 'dk_indopak');
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    seen.length = 0;

    await app.dk.switchRewayah('warsh');

    // One store change, the commit's own (Warsh under Madani 1421). Before
    // it, the commit had set Warsh's words on Madani 1421's lines (swapMain).
    expect(seen).toEqual([
      [
        'dk_v2',
        '1421r',
        'uthmani',
        app.service.getRewayahDataIdentityKey('warsh', '1421r'),
      ],
    ]);
    // With no other store change, the commit itself closed the IndoPak
    // words.
    expect((app.dk as unknown as {indopak: unknown}).indopak).toBeNull();
  });

  it('IndoPak to Madani 1441 is one update, and closes the IndoPak words', async () => {
    const app = await launch();
    await app.dk.initialize();
    choose(app, 'dk_indopak');
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    const watcher = watch(app.dk);

    choose(app, 'dk_1441');

    expect(watcher.events).toEqual([
      'lines 1441',
      'text of hafs',
      'notify: uthmani on 1441',
    ]);
    expect(app.dk.getLayoutIdentityKey()).toBe('hafs@d6f5ffbd.9774529d');
    expect(app.dk.getPageCount()).toBe(604);
    const internals = app.dk as unknown as {indopak: unknown};
    await until(() => internals.indopak === null, 'the IndoPak words closed');
    watcher.off();
  });

  it('a failed load ends the wait once: the Uthmani words on its lines, no tajweed, no retry until IndoPak is chosen again', async () => {
    const app = await launch();
    await app.dk.initialize();
    const hold = holdOpen(app.dk);
    choose(app, 'dk_indopak');
    expect(app.dk.isPageTextPending).toBe(true);
    const watcher = watch(app.dk);

    hold.fail(new Error('database disk image is malformed'));
    await until(() => !app.dk.isPageTextPending, 'the failed load');

    expect(watcher.events).toEqual(['notify: uthmani on indopak']);
    expect(app.dk.pageText).toBe('uthmani');
    expect(app.dk.servedLineLayout).toBe('indopak');
    expect(app.dk.getPageCount()).toBe(610);
    expect(app.dk.getLayoutIdentityKey()).toBe(HAFS_ON_INDOPAK_LINES);
    const data = tajweedData(app, 2, 2);
    expect(Object.keys(data).length).toBeGreaterThan(0);
    expect(app.isTajweedEnabled(true, 'hafs')).toBe(false);
    expect(app.getLineTajweedMap(2, 2, data)).toBeNull();

    // Another store change does not open the words again.
    app.store.setState({showTajweed: true});
    await new Promise(resolve => setTimeout(resolve, 10));
    expect(hold.calls()).toBe(1);
    expect(watcher.notifications()).toBe(1);

    // Choosing IndoPak again does.
    choose(app, 'dk_v2');
    choose(app, 'dk_indopak');
    expect(hold.calls()).toBe(2);
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    expect(app.dk.isPageTextPending).toBe(false);
    watcher.off();
  });

  it('a failed read of the IndoPak words ends with the Uthmani words on its lines, in one notification', async () => {
    const app = await launch();
    await app.dk.initialize();
    choose(app, 'dk_indopak');
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    const store = (
      app.dk as unknown as {
        indopak: {db: {getFirstSync(): unknown}};
      }
    ).indopak;
    jest.spyOn(store.db, 'getFirstSync').mockImplementation(() => {
      throw new Error('disk I/O error');
    });
    const watcher = watch(app.dk);

    // A word no read has reached yet: its chunk read fails.
    expect(app.dk.getWordText(1)).toBe('');
    // Settled after the read (it may run inside a render).
    expect(watcher.notifications()).toBe(0);
    await until(() => app.dk.pageText === 'uthmani', 'the failed read');

    expect(watcher.events).toEqual([
      'text of hafs',
      'notify: uthmani on indopak',
    ]);
    expect(app.dk.isPageTextPending).toBe(false);
    expect(app.dk.servedLineLayout).toBe('indopak');
    expect(app.dk.getLayoutIdentityKey()).toBe(HAFS_ON_INDOPAK_LINES);
    watcher.off();
  });

  // Madani 1421 (dk_v2) has lines of its own: a switch to it or from it is a
  // change of line layout (DigitalKhattDataService.lineLayout.test.ts).
  it.each(['dk_v1', 'qcf_v2'] as MushafRenderer[])(
    '%s, among the fonts on the 1421H lines, changes nothing',
    async renderer => {
      const app = await launch();
      await app.dk.initialize();
      choose(app, renderer === 'dk_v1' ? 'qcf_v2' : 'dk_v1');
      const version = app.dk.getCacheVersion();
      const watcher = watch(app.dk);

      choose(app, renderer);

      watcher.off();
      expect(app.store.getState().mushafRenderer).toBe(renderer);
      expect(watcher.events).toEqual([]);
      expect(app.dk.getCacheVersion()).toBe(version);
      expect(app.dk.servedLineLayout).toBe('1421');
      expect(app.dk.isPageTextPending).toBe(false);
    },
  );

  it('a renderer set as hydration sets it, after the pages loaded, takes the steps of a switch', async () => {
    const app = await launch();
    await app.dk.initialize();
    const hold = holdOpen(app.dk);
    const watcher = watch(app.dk);

    app.store.setState({mushafRenderer: 'dk_indopak'});

    expect(watcher.events).toEqual([
      'lines indopak',
      'notify: uthmani on indopak, pending',
    ]);
    watcher.events.length = 0;
    hold.release();
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    expect(watcher.events).toEqual([
      'text of hafs',
      'notify: indopak on indopak',
    ]);
    watcher.off();
  });

  it('a store change before initialize() opens nothing: the IndoPak words open once, with the first load', async () => {
    const app = await launch();
    const hold = holdOpen(app.dk);

    choose(app, 'dk_indopak');

    expect(hold.calls()).toBe(0);
    const init = app.dk.initialize();
    // The first load opens them, before its commit (loadMainSnapshot).
    await until(() => hold.calls() > 0, 'the open of the IndoPak words');
    hold.release();
    await init;
    expect(hold.calls()).toBe(1);
    expect(app.dk.pageText).toBe('indopak');
  });

  describe('a launch with IndoPak saved', () => {
    /** At every notification: no Uthmani words drawn on IndoPak's lines. */
    function guard(app: App): string[] {
      const violations: string[] = [];
      app.dk.subscribeCacheChanges(() => {
        if (
          app.dk.servedLineLayout === 'indopak' &&
          app.dk.pageText === 'uthmani' &&
          !app.dk.isPageTextPending &&
          app.dk.getLayoutIdentityKey() !== null
        ) {
          violations.push(`version ${app.dk.getCacheVersion()}`);
        }
      });
      return violations;
    }

    it('serves its lines and its words from the first page when the settings hydrate first', async () => {
      const app = await launch('dk_indopak');
      expect(app.store.getState().mushafRenderer).toBe('dk_indopak');
      const violations = guard(app);
      const watcher = watch(app.dk);

      await app.dk.initialize();

      // One notification, the first commit's: the IndoPak words, loaded
      // before it. Setting the lines for the first time is no change.
      expect(watcher.events).toEqual([
        'text of hafs',
        'notify: indopak on indopak',
      ]);
      expect(app.dk.servedLineLayout).toBe('indopak');
      expect(app.dk.pageText).toBe('indopak');
      expect(app.dk.isPageTextPending).toBe(false);
      expect(app.dk.getLayoutIdentityKey()).toBe(
        app.service.getIndoPakTextIdentityKey(),
      );
      expect(violations).toEqual([]);
      watcher.off();
    });

    it('a first read before initialize() is no change: a store change then announces nothing', async () => {
      const app = await launch('dk_indopak');
      const watcher = watch(app.dk);

      // The first read: IndoPak's lines, waiting for the IndoPak words.
      expect(app.dk.isPageTextPending).toBe(true);
      expect(app.dk.servedLineLayout).toBe('indopak');
      // A store change that changes nothing the pages serve.
      app.store.setState({showTajweed: !app.store.getState().showTajweed});

      expect(watcher.events).toEqual([]);
      expect(app.dk.getCacheVersion()).toBe(0);
      watcher.off();
    });

    it('waits on its lines when the saved settings arrive after the pages', async () => {
      let open!: () => void;
      mockStorage.gate = new Promise<void>(resolve => (open = resolve));
      const app = await launch('dk_indopak');
      const violations = guard(app);
      await app.dk.initialize();
      // The defaults (Madani 1405): the 1421H lines.
      expect(app.dk.servedLineLayout).toBe('1421');
      const watcher = watch(app.dk);

      open();
      await hydrated(app.store);
      expect(app.dk.servedLineLayout).toBe('indopak');
      await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');

      expect(watcher.events).toEqual([
        'lines indopak',
        'notify: uthmani on indopak, pending',
        'text of hafs',
        'notify: indopak on indopak',
      ]);
      expect(violations).toEqual([]);
      watcher.off();
    });
  });

  it('a reset while the pages wait leaves them waiting, in one notification', async () => {
    const app = await launch();
    await app.dk.initialize();
    const hold = holdOpen(app.dk);
    choose(app, 'dk_indopak');
    expect(app.dk.isPageTextPending).toBe(true);
    const watcher = watch(app.dk);

    const reset = app.dk.resetDatabases();
    // The open finishes and closes what it opened (the reset's epoch).
    hold.release();
    await reset;

    expect(watcher.events).toEqual(['notify: uthmani on indopak, pending']);
    expect(app.dk.initialized).toBe(false);
    expect(app.dk.isPageTextPending).toBe(true);
    expect((app.dk as unknown as {indopak: unknown}).indopak).toBeNull();
    watcher.off();
  });

  it('a reset from the IndoPak words sets the pages waiting again, in one notification', async () => {
    const app = await launch();
    await app.dk.initialize();
    choose(app, 'dk_indopak');
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    const watcher = watch(app.dk);

    await app.dk.resetDatabases();

    expect(watcher.events).toEqual(['notify: uthmani on indopak, pending']);
    expect(app.dk.isPageTextPending).toBe(true);
    // The reset announced the wait: a store change after it, and the load of
    // the IndoPak words it starts, announce nothing more.
    app.store.setState({showTajweed: !app.store.getState().showTajweed});
    const internals = app.dk as unknown as {indopak: unknown};
    await until(() => internals.indopak !== null, 'the IndoPak words');
    expect(watcher.events).toEqual(['notify: uthmani on indopak, pending']);
    expect(app.dk.isPageTextPending).toBe(true);
    watcher.off();
  });

  it('paints no tajweed while the pages wait, nor on the IndoPak words, and paints it again on the 1421H lines', async () => {
    const app = await launch();
    await app.dk.initialize();
    // On the 1421H lines, the line's words take their rules.
    expect(app.isTajweedEnabled(true, 'hafs')).toBe(true);
    expect(
      app.getLineTajweedMap(2, 2, tajweedData(app, 2, 2))?.size,
    ).toBeGreaterThan(0);
    const hold = holdOpen(app.dk);

    choose(app, 'dk_indopak');

    expect(app.dk.isPageTextPending).toBe(true);
    expect(app.dk.pageText).toBe('uthmani');
    const data = tajweedData(app, 2, 2);
    expect(Object.keys(data).length).toBeGreaterThan(0);
    expect(app.isTajweedEnabled(true, 'hafs')).toBe(false);
    expect(app.getLineTajweedMap(2, 2, data)).toBeNull();

    hold.release();
    await until(() => app.dk.pageText === 'indopak', 'the IndoPak words');
    expect(app.isTajweedEnabled(true, 'hafs')).toBe(false);
    expect(app.getLineTajweedMap(2, 2, data)).toBeNull();

    choose(app, 'dk_v2');
    expect(app.isTajweedEnabled(true, 'hafs')).toBe(true);
    expect(
      app.getLineTajweedMap(2, 2, tajweedData(app, 2, 2))?.size,
    ).toBeGreaterThan(0);
  });
});
