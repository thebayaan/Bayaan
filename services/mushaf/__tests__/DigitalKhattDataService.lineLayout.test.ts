// @ai-generated
/**
 * Madani 1441 (dk_1441) sets the pages on the 1441H print's lines, and
 * IndoPak (dk_indopak) with Hafs on IndoPak's own 610 pages
 * (mushafLineLayout.ts). The real DigitalKhattDataService on the real words
 * and tables (read through node:sqlite, as in
 * DigitalKhattDataService.pageForWord.test.ts), with the real settings store:
 *
 * - choosing Madani 1441 serves the 1441H lines at once, under a new cache
 *   version and a data identity that names their tables; leaving it serves
 *   the 1421H lines under the identity they had;
 * - choosing IndoPak serves IndoPak's own pages at once, and announces them;
 *   their data identity names their tables, with IndoPak's own words added
 *   to it once they load (DigitalKhattDataService.indopak.test.ts); leaving
 *   it serves the 1421H lines under the identity they had;
 * - Madani 1421 (dk_v2) serves the 1421H lines with the one word the
 *   reference pages move (page 254), under an identity of their own;
 * - every other font serves the 1421H lines under the identity of before
 *   (MUSHAF_TABLES_SHA256), Mushaf 1440 included: its word map is of those
 *   lines;
 * - no verse, and no surah, changes page;
 * - every rewayah is served on the 1441H lines, and one committed as the
 *   font changes is served under the identity of the lines the pages are on;
 * - a launch with Madani 1441 saved serves the 1441H lines, whether the saved
 *   font arrives before the pages load or after;
 * - on IndoPak's own pages (lineLayoutWithIndoPakPages, what lineLayoutFor
 *   gives while INDOPAK_OWN_PAGES is true, switched on per case by
 *   mockLayouts.indopakPages), the pages served are numbered as IndoPak's,
 *   and as Madani's again after dk_v1; a commit that changes the lines
 *   (Hafs to Warsh under IndoPak) runs the layout listeners once, before
 *   the rewayah listeners.
 */
// The storage the settings store hydrates from. A read waits for
// `mockStorage.gate` while it is set. The store imported below hydrates
// before this object is set: that first read finds nothing saved.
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
// IndoPak's own pages, for the cases that set the flag (before their first
// store change; cleared after dk_v1 in their afterEach). The other cases get
// the real lineLayoutFor.
const mockLayouts = {indopakPages: false};
jest.mock('../mushafLineLayout', () => {
  const actual = jest.requireActual('../mushafLineLayout');
  return {
    ...actual,
    lineLayoutFor: (renderer: unknown, rewayah: unknown) =>
      (mockLayouts.indopakPages
        ? actual.lineLayoutWithIndoPakPages
        : actual.lineLayoutFor)(renderer, rewayah),
  };
});

import {
  dataIdentityKey,
  DigitalKhattDataService,
  getIndoPakTextIdentityKey,
  getRewayahDataIdentity,
  getRewayahDataIdentityKey,
} from '../DigitalKhattDataService';
import {hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';
import {buildMushafLayout} from '../mushafLayout';
import {
  EDITION_OF_LAYOUT,
  MADANI_1421_LINES_SHA8,
  PAGE_COUNT,
  type MushafLineLayout,
} from '../mushafLineLayout';
import {
  MUSHAF_TABLES_1441_SHA256,
  MUSHAF_TABLES_INDOPAK_SHA256,
  MUSHAF_TABLES_SHA256,
} from '../rewayahDataManifest';
import {SURAHS} from '@/data/surahData';
import {
  useMushafSettingsStore,
  type MushafRenderer,
  type RewayahId,
} from '@/store/mushafSettingsStore';

jest.setTimeout(120_000);

const describeWithSqlite = hasNodeSqlite() ? describe : describe.skip;

const SHA8_1421 = MUSHAF_TABLES_SHA256.slice(0, 8);
const SHA8_1441 = MUSHAF_TABLES_1441_SHA256.slice(0, 8);
const SHA8_INDOPAK = MUSHAF_TABLES_INDOPAK_SHA256.slice(0, 8);
const VERSE_END = '۝';

// The rewayat with bundled text (DigitalKhattDataService.REWAYAH_DATA).
const REWAYAT: RewayahId[] = [
  'hafs',
  'shubah',
  'al-bazzi',
  'qunbul',
  'warsh',
  'qalun',
  'al-duri-abi-amr',
  'al-susi',
];

const VERSE_KEYS = SURAHS.flatMap(surah =>
  Array.from({length: surah.verses_count}, (_, i) => `${surah.id}:${i + 1}`),
);

const choose = (renderer: MushafRenderer) =>
  useMushafSettingsStore.getState().setMushafRenderer(renderer);

/** The line of a page whose 1-based number is `lineNumber`. */
function lineOf(
  service: DigitalKhattDataService,
  page: number,
  lineNumber: number,
) {
  const line = service
    .getPageLines(page)
    .find(row => row.line_number === lineNumber);
  if (!line) throw new Error(`no line ${page}:${lineNumber}`);
  return line;
}

/** Every page's lines, as the service serves them now, and the page after
 *  the last (none). */
function servedPages(service: DigitalKhattDataService) {
  return Array.from({length: service.getPageCount() + 1}, (_, i) =>
    service.getPageLines(i + 1),
  );
}

/** Every page of a layout's lines, and the page after its last (none). */
function expectedPages(layout: MushafLineLayout) {
  const pages = buildMushafLayout(layout).pageLines;
  return Array.from(
    {length: PAGE_COUNT[EDITION_OF_LAYOUT[layout]] + 1},
    (_, i) => pages.get(i + 1) ?? [],
  );
}

async function until(condition: () => boolean, what: string): Promise<void> {
  for (let tries = 0; tries < 2000 && !condition(); tries++) {
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  if (!condition()) throw new Error(`Timed out waiting for ${what}`);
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

describe('the data identity of a line layout', () => {
  it.each(REWAYAT)(
    '%s keeps its identity on the 1421H lines, and has another on the 1441H lines',
    rewayah => {
      const identity1421 = getRewayahDataIdentity(rewayah);
      if (!identity1421) throw new Error(`${rewayah} has no data identity`);
      expect(identity1421.layoutSha8).toBe(SHA8_1421);
      expect(getRewayahDataIdentity(rewayah, '1421')).toEqual(identity1421);
      expect(getRewayahDataIdentityKey(rewayah)).toBe(
        dataIdentityKey(identity1421),
      );

      // The same words (and basmala), the other tables.
      expect(getRewayahDataIdentity(rewayah, '1441')).toEqual({
        ...identity1421,
        layoutSha8: SHA8_1441,
      });
      expect(getRewayahDataIdentityKey(rewayah, '1441')).not.toBe(
        getRewayahDataIdentityKey(rewayah),
      );
    },
  );

  it("Hafs has a third on IndoPak's own lines: the same words, IndoPak's tables", () => {
    expect(getRewayahDataIdentity('hafs', 'indopak')).toEqual({
      ...getRewayahDataIdentity('hafs'),
      layoutSha8: SHA8_INDOPAK,
    });
    expect(
      (['1421', '1441', 'indopak'] as const).map(layout =>
        getRewayahDataIdentityKey('hafs', layout),
      ),
    ).toEqual([
      'hafs@d6f5ffbd.b332b2c8',
      'hafs@d6f5ffbd.9774529d',
      `hafs@d6f5ffbd.${SHA8_INDOPAK}`,
    ]);
  });

  it('names the two tables apart', () => {
    expect(SHA8_1441).not.toBe(SHA8_1421);
  });
});

describeWithSqlite('the pages follow the font', () => {
  let service: DigitalKhattDataService;
  beforeAll(async () => {
    const log = jest.spyOn(console, 'log').mockImplementation(() => undefined);
    useMushafSettingsStore.setState({rewayah: 'hafs'});
    choose('dk_v1');
    service = new DigitalKhattDataService();
    await service.initialize();
    log.mockRestore();
  });

  it('Madani 1405 serves the 1421H lines under the identity of before', () => {
    expect(service.servedLineLayout).toBe('1421');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('hafs'),
    );
    expect(service.getDataIdentity()?.layoutSha8).toBe(SHA8_1421);
    expect(servedPages(service)).toEqual(expectedPages('1421'));
    // An-Nisa's title ends page 76; page 77 opens with its basmala.
    expect(lineOf(service, 76, 15)).toMatchObject({
      line_type: 'surah_name',
      surah_number: 4,
    });
    expect(lineOf(service, 77, 1).line_type).toBe('basmallah');
  });

  it('choosing Madani 1441 serves the 1441H lines at once, and announces it', () => {
    const versionBefore = service.getCacheVersion();
    const identityBefore = service.getLayoutIdentityKey();
    const pagesOfVerses = VERSE_KEYS.map(key => service.getPageForVerse(key));
    const surahStartPages = service.getSurahStartPages();
    const pageToSurah = service.getPageToSurah();
    const events: string[] = [];
    const offLayout = service.onLineLayoutChange(layout =>
      events.push(
        `layout ${layout} at version ${service.getCacheVersion()}, ${service.getLayoutIdentityKey()}`,
      ),
    );
    const offCache = service.subscribeCacheChanges(() =>
      events.push(`cache at version ${service.getCacheVersion()}`),
    );

    choose('dk_1441');

    offLayout();
    offCache();
    const identity1441 = getRewayahDataIdentityKey('hafs', '1441');
    // The version is bumped and the identity names the 1441H tables before
    // any listener runs; the layout listeners run before cache subscribers.
    expect(events).toEqual([
      `layout 1441 at version ${versionBefore + 1}, ${identity1441}`,
      `cache at version ${versionBefore + 1}`,
    ]);
    expect(service.servedLineLayout).toBe('1441');
    expect(service.getLayoutIdentityKey()).toBe(identity1441);
    expect(service.getLayoutIdentityKey()).not.toBe(identityBefore);
    expect(service.getDataIdentity()?.layoutSha8).toBe(SHA8_1441);

    expect(servedPages(service)).toEqual(expectedPages('1441'));
    // Page 77 opens with an-Nisa's title, and page 76 ends with a verse.
    expect(lineOf(service, 77, 1)).toMatchObject({
      line_type: 'surah_name',
      surah_number: 4,
    });
    expect(service.getBasmalaSurah(lineOf(service, 77, 2))).toBe(4);
    expect(lineOf(service, 76, 15).line_type).toBe('ayah');

    // No verse and no surah changes page.
    expect(VERSE_KEYS.map(key => service.getPageForVerse(key))).toEqual(
      pagesOfVerses,
    );
    expect(service.getSurahStartPages()).toEqual(surahStartPages);
    expect(service.getPageToSurah()).toEqual(pageToSurah);
  });

  it('serves the 1441H text of a line that begins one word later', () => {
    const text1441 = service.getLineText(lineOf(service, 600, 10));
    choose('dk_v1');
    const text1421 = service.getLineText(lineOf(service, 600, 10));
    choose('dk_1441');

    // The 1421H line opens with the end mark of verse 9, which the 1441H
    // print sets at the end of the line before.
    expect(text1421.startsWith(VERSE_END)).toBe(true);
    expect(text1441.startsWith(VERSE_END)).toBe(false);
    expect(text1421.endsWith(` ${text1441}`)).toBe(true);
    expect(
      service
        .getLineText(lineOf(service, 600, 9))
        .endsWith(text1421.slice(0, text1421.indexOf(' '))),
    ).toBe(true);
  });

  it('leaving Madani 1441 serves the 1421H lines under the identity of before', () => {
    expect(service.servedLineLayout).toBe('1441');
    const versionBefore = service.getCacheVersion();

    choose('dk_v1');

    expect(service.getCacheVersion()).toBe(versionBefore + 1);
    expect(service.servedLineLayout).toBe('1421');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('hafs'),
    );
    expect(servedPages(service)).toEqual(expectedPages('1421'));
  });

  it.each(['dk_v1', 'qcf_v2'] as MushafRenderer[])(
    '%s changes nothing: the 1421H lines, the same identity, no announcement',
    renderer => {
      expect(service.servedLineLayout).toBe('1421');
      const versionBefore = service.getCacheVersion();
      const identityBefore = service.getLayoutIdentityKey();
      const announced = jest.fn();
      const off = service.onLineLayoutChange(announced);

      choose(renderer);

      off();
      expect(useMushafSettingsStore.getState().mushafRenderer).toBe(renderer);
      expect(announced).not.toHaveBeenCalled();
      expect(service.getCacheVersion()).toBe(versionBefore);
      expect(service.servedLineLayout).toBe('1421');
      expect(service.getLayoutIdentityKey()).toBe(identityBefore);
      expect(service.getLayoutIdentityKey()).toBe(
        `hafs@${service.getDataIdentity()?.wordsSha8}.${SHA8_1421}`,
      );
      expect(servedPages(service)).toEqual(expectedPages('1421'));
    },
  );

  it('IndoPak sets its own 610 pages and announces them; its text adds its words to their identity', async () => {
    expect(service.servedLineLayout).toBe('1421');
    const identity1421 = service.getLayoutIdentityKey();
    const announced = jest.fn();
    const off = service.onLineLayoutChange(announced);

    choose('dk_indopak');
    // At once: the layout never waits for the words.
    expect(service.servedLineLayout).toBe('indopak');
    expect(announced.mock.calls).toEqual([['indopak']]);
    await until(() => service.pageText === 'indopak', 'the IndoPak words');

    const indopakKey = service.getLayoutIdentityKey() ?? '';
    expect(indopakKey).toBe(getIndoPakTextIdentityKey());
    expect(
      indopakKey.startsWith(
        `${getRewayahDataIdentityKey('hafs', 'indopak')}.indopak-`,
      ),
    ).toBe(true);
    expect(indopakKey).toMatch(/\.indopak-[0-9a-f]{8}$/);
    expect(service.getPageCount()).toBe(610);
    expect(servedPages(service)).toEqual(expectedPages('indopak'));

    choose('dk_v1');
    off();
    expect(announced.mock.calls).toEqual([['indopak'], ['1421']]);
    expect(service.pageText).toBe('uthmani');
    expect(service.getLayoutIdentityKey()).toBe(identity1421);
    expect(servedPages(service)).toEqual(expectedPages('1421'));
  });
});

describeWithSqlite('Madani 1421 (dk_v2)', () => {
  let service: DigitalKhattDataService;
  beforeAll(async () => {
    const log = jest.spyOn(console, 'log').mockImplementation(() => undefined);
    useMushafSettingsStore.setState({rewayah: 'hafs'});
    choose('dk_v1');
    service = new DigitalKhattDataService();
    await service.initialize();
    log.mockRestore();
  });
  afterAll(() => choose('dk_v1'));

  it('serves the 1421H lines with the last word of 254:6 on 254:7, and announces it', () => {
    const versionBefore = service.getCacheVersion();
    const pagesBefore = servedPages(service);
    const pagesOfVerses = VERSE_KEYS.map(key => service.getPageForVerse(key));
    const line6 = service.getLineText(lineOf(service, 254, 6));
    const line7 = service.getLineText(lineOf(service, 254, 7));
    const announced = jest.fn();
    const off = service.onLineLayoutChange(announced);

    choose('dk_v2');

    off();
    expect(announced).toHaveBeenCalledWith('1421r');
    expect(service.getCacheVersion()).toBe(versionBefore + 1);
    expect(service.servedLineLayout).toBe('1421r');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('hafs', '1421r'),
    );
    expect(service.getDataIdentity()?.layoutSha8).toBe(MADANI_1421_LINES_SHA8);
    expect(MADANI_1421_LINES_SHA8).not.toBe(SHA8_1421);

    const pages = servedPages(service);
    expect(pages).toEqual(expectedPages('1421r'));
    // Only lines 6 and 7 of page 254 differ, by one word.
    pages.forEach((lines, i) => {
      if (i !== 253) expect(lines).toEqual(pagesBefore[i]);
    });
    const moved = line6.slice(line6.lastIndexOf(' ') + 1);
    expect(moved).toBe('مَا');
    expect(service.getLineText(lineOf(service, 254, 6))).toBe(
      line6.slice(0, line6.lastIndexOf(' ')),
    );
    expect(service.getLineText(lineOf(service, 254, 7))).toBe(
      `${moved} ${line7}`,
    );
    expect(VERSE_KEYS.map(key => service.getPageForVerse(key))).toEqual(
      pagesOfVerses,
    );
  });

  it('leaving it serves the 1421H lines under the identity of before', () => {
    choose('dk_v2');
    choose('dk_v1');
    expect(service.servedLineLayout).toBe('1421');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('hafs'),
    );
    expect(servedPages(service)).toEqual(expectedPages('1421'));
  });
});

describeWithSqlite('another rewayah on the 1441H lines', () => {
  it('loads and serves them, as under Madani 1405', async () => {
    useMushafSettingsStore.setState({rewayah: 'warsh'});
    choose('dk_1441');
    const service = new DigitalKhattDataService();
    await service.initialize();

    expect(service.rewayah).toBe('warsh');
    expect(service.servedLineLayout).toBe('1441');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('warsh', '1441'),
    );
    expect(lineOf(service, 77, 1).line_type).toBe('surah_name');
    for (const line of service.getPageLines(77)) {
      if (line.line_type === 'surah_name') continue;
      expect(service.getLineText(line)).not.toBe('');
    }

    choose('dk_v1');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('warsh'),
    );
    useMushafSettingsStore.setState({rewayah: 'hafs'});
  });

  it('commits a rewayah under the identity of the lines the pages are on when the font changes as it loads', async () => {
    useMushafSettingsStore.setState({rewayah: 'hafs'});
    choose('dk_v1');
    const service = new DigitalKhattDataService();
    await service.initialize();
    // Madani 1441 is chosen once Warsh's words are read, before they are
    // committed.
    const internals = service as unknown as {
      loadMainSnapshot(target: RewayahId): Promise<unknown>;
    };
    const load = internals.loadMainSnapshot.bind(service);
    jest
      .spyOn(internals, 'loadMainSnapshot')
      .mockImplementation(async target => {
        const snapshot = await load(target);
        choose('dk_1441');
        return snapshot;
      });

    await service.switchRewayah('warsh');

    expect(service.rewayah).toBe('warsh');
    expect(service.servedLineLayout).toBe('1441');
    expect(service.getLayoutIdentityKey()).toBe(
      getRewayahDataIdentityKey('warsh', '1441'),
    );
    choose('dk_v1');
  });
});

describeWithSqlite("on IndoPak's own pages", () => {
  /** A service on Hafs under Madani 1405, with IndoPak's own pages on. */
  async function hafsService(): Promise<DigitalKhattDataService> {
    mockLayouts.indopakPages = true;
    useMushafSettingsStore.setState({rewayah: 'hafs'});
    choose('dk_v1');
    const service = new DigitalKhattDataService();
    await service.initialize();
    return service;
  }

  afterEach(() => {
    // dk_v1 first: every service settles back on the 1421H lines.
    choose('dk_v1');
    mockLayouts.indopakPages = false;
    useMushafSettingsStore.setState({rewayah: 'hafs'});
  });

  it('servedPageEdition and getPageCount follow the layout', async () => {
    const service = await hafsService();
    expect(service.servedPageEdition).toBe('madani');
    expect(service.getPageCount()).toBe(604);

    choose('dk_indopak');

    expect(service.servedLineLayout).toBe('indopak');
    expect(service.servedPageEdition).toBe('indopak');
    expect(service.getPageCount()).toBe(610);
    expect(servedPages(service)).toEqual(expectedPages('indopak'));
    await until(() => service.pageText === 'indopak', 'the IndoPak words');

    choose('dk_v1');

    expect(service.servedLineLayout).toBe('1421');
    expect(service.servedPageEdition).toBe('madani');
    expect(service.getPageCount()).toBe(604);
    expect(servedPages(service)).toEqual(expectedPages('1421'));
  });

  it('a commit that changes the layout runs the layout listeners once, before the rewayah listeners', async () => {
    const service = await hafsService();
    choose('dk_indopak');
    await until(() => service.pageText === 'indopak', 'the IndoPak words');
    expect(service.servedLineLayout).toBe('indopak');
    const versionBefore = service.getCacheVersion();
    const events: string[] = [];
    const offLayout = service.onLineLayoutChange(layout =>
      events.push(`lines ${layout} at version ${service.getCacheVersion()}`),
    );
    const offRewayah = service.onRewayahChange(rewayah =>
      events.push(
        `text of ${rewayah} at version ${service.getCacheVersion()}, ${service.getLayoutIdentityKey()}`,
      ),
    );
    const offCache = service.subscribeCacheChanges(() =>
      events.push(`cache at version ${service.getCacheVersion()}`),
    );

    // Warsh is chosen with the font unchanged: the commit alone moves the
    // pages to the lines of the font the store falls back to, Madani
    // 1421's (IndoPak's own pages serve Hafs only).
    useMushafSettingsStore.setState({rewayah: 'warsh'});
    await service.switchRewayah('warsh');

    offLayout();
    offRewayah();
    offCache();
    expect(useMushafSettingsStore.getState().mushafRenderer).toBe('dk_indopak');
    expect(events).toEqual([
      `lines 1421r at version ${versionBefore + 1}`,
      `text of warsh at version ${versionBefore + 1}, ${getRewayahDataIdentityKey('warsh', '1421r')}`,
      `cache at version ${versionBefore + 1}`,
    ]);
    expect(service.rewayah).toBe('warsh');
    expect(service.servedLineLayout).toBe('1421r');
    expect(service.pageText).toBe('uthmani');
    expect(service.getPageCount()).toBe(604);
    expect(servedPages(service)).toEqual(expectedPages('1421r'));
  });
});

describeWithSqlite('a launch with Madani 1441 saved', () => {
  type Launch = {
    settings: typeof useMushafSettingsStore;
    dk: DigitalKhattDataService;
  };

  /** A cold start: fresh singletons reading what the last session saved. */
  function launch(renderer: MushafRenderer): Launch {
    mockStorage.disk.set(
      'mushaf-settings',
      JSON.stringify({
        state: {mushafRenderer: renderer, uthmaniFont: 'v2', rewayah: 'hafs'},
        version: 22,
      }),
    );
    jest.resetModules();
    return {
      settings: require('@/store/mushafSettingsStore').useMushafSettingsStore,
      dk: require('../DigitalKhattDataService').digitalKhattDataService,
    };
  }

  function hydrated(settings: typeof useMushafSettingsStore): Promise<void> {
    if (settings.persist.hasHydrated()) return Promise.resolve();
    return new Promise(resolve => {
      const off = settings.persist.onFinishHydration(() => {
        off();
        resolve();
      });
    });
  }

  it('serves the 1441H lines from the first page when the settings hydrate first', async () => {
    const app = launch('dk_1441');
    await hydrated(app.settings);
    expect(app.settings.getState().mushafRenderer).toBe('dk_1441');

    await app.dk.initialize();

    expect(app.dk.servedLineLayout).toBe('1441');
    expect(app.dk.getPageLines(77)[0]).toMatchObject({
      line_type: 'surah_name',
      surah_number: 4,
    });
    expect(app.dk.getLayoutIdentityKey()?.endsWith(`.${SHA8_1441}`)).toBe(true);
  });

  it('turns to the 1441H lines when the saved font arrives after the pages', async () => {
    let open!: () => void;
    mockStorage.gate = new Promise<void>(resolve => (open = resolve));
    const app = launch('dk_1441');
    await app.dk.initialize();
    // The defaults (Madani 1405): the 1421H lines.
    expect(app.settings.persist.hasHydrated()).toBe(false);
    expect(app.dk.getPageLines(77)[0].line_type).toBe('basmallah');
    const version = app.dk.getCacheVersion();
    const identity = app.dk.getLayoutIdentityKey();

    open();
    await hydrated(app.settings);

    expect(app.settings.getState().mushafRenderer).toBe('dk_1441');
    expect(app.dk.servedLineLayout).toBe('1441');
    expect(app.dk.getCacheVersion()).toBeGreaterThan(version);
    expect(app.dk.getLayoutIdentityKey()).not.toBe(identity);
    expect(app.dk.getPageLines(77)[0].line_type).toBe('surah_name');
  });

  it('serves the 1421H lines for a saved Mushaf 1440', async () => {
    const app = launch('qcf_v2');
    await hydrated(app.settings);
    await app.dk.initialize();

    expect(app.dk.servedLineLayout).toBe('1421');
    expect(app.dk.getPageLines(77)[0].line_type).toBe('basmallah');
    expect(app.dk.getLayoutIdentityKey()?.endsWith(`.${SHA8_1421}`)).toBe(true);
  });
});
