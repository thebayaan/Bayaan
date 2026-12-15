/**
 * MushafLayoutCacheService: persisted page layouts are filed under the data
 * identity of the text they were computed from (DigitalKhattDataService's
 * `<rewayah>@<wordsSha8>.<layoutSha8>`), never read or written before the data
 * service has loaded, validated before they are persisted or served, and
 * pruned when a data update retires their identity. Schema v10+ drops every
 * v9 entry.
 * @ai A family set the stock way (dkStockLayout.ts) has its layouts under a
 * key of its own (schema v12), and their `xScale` is validated with the rest.
 * @ai The layouts of the IndoPak text are kept under its own identity, beside
 * Hafs's (schema v13).
 * @ai The stock layout's later rules are schema v14; the IndoPak basmala
 * without its end mark and Madani 1441's measured widths, v15.
 */
type MockGlobals = typeof globalThis & {
  __mmkvStores?: Map<string, Map<string, unknown>>;
  __dkState?: {
    identity: string | null;
    lineCount: number;
    current: Map<string, string>;
    indopak?: string; // @ai
  };
};
const globals = globalThis as MockGlobals;
// Shared with the mock factories below, which jest.isolateModules re-runs
// for every fresh copy of the service.
globals.__mmkvStores = globals.__mmkvStores ?? new Map();
globals.__dkState = globals.__dkState ?? {
  identity: null,
  lineCount: 3,
  current: new Map(),
};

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
        set: (key: string, value: unknown) => {
          data.set(key, value);
        },
        remove: (key: string) => data.delete(key),
        getAllKeys: () => [...data.keys()],
        clearAll: () => data.clear(),
      };
    },
  };
});

jest.mock('../DigitalKhattDataService', () => {
  const g = globalThis as MockGlobals;
  g.__dkState = g.__dkState ?? {
    identity: null,
    lineCount: 3,
    current: new Map(),
  };
  const state = g.__dkState;
  return {
    digitalKhattDataService: {
      getLayoutIdentityKey: () => state.identity,
      getPageLines: () => Array.from({length: state.lineCount}, () => ({})),
    },
    // @ai-start
    // The identity of a rewayah on the 1441H print's lines (Madani 1441) is
    // filed as `<rewayah>+1441`, and on IndoPak's own as `<rewayah>+indopak`.
    getRewayahDataIdentityKey: (rewayah: string, lineLayout = '1421') =>
      state.current.get(
        rewayah +
          {'1421': '', '1441': '+1441', indopak: '+indopak'}[
            lineLayout as '1421' | '1441' | 'indopak'
          ],
      ) ?? null,
    getIndoPakTextIdentityKey: () => {
      if (!state.indopak) throw new Error('No Hafs data bundled');
      return state.indopak;
    },
    // @ai-end
  };
});

// The real module pulls in Skia; only its Map-aware JSON helpers are used.
jest.mock('../JustificationService', () => ({
  replacer: (_key: string, value: unknown) =>
    value instanceof Map
      ? {dataType: 'Map', value: Array.from(value.entries())}
      : value,
  reviver: (_key: string, value: unknown) => {
    const tagged = value as {dataType?: string; value?: [unknown, unknown][]};
    return tagged && typeof tagged === 'object' && tagged.dataType === 'Map'
      ? new Map(tagged.value)
      : value;
  },
}));

type CacheModule = typeof import('../MushafLayoutCacheService');

const ID_A = 'warsh@aaaaaaaa.bbbbbbbb';
const ID_B = 'warsh@cccccccc.bbbbbbbb';

function store(): Map<string, unknown> {
  const stores = globals.__mmkvStores as Map<string, Map<string, unknown>>;
  if (!stores.has('mushaf-layouts')) stores.set('mushaf-layouts', new Map());
  return stores.get('mushaf-layouts') as Map<string, unknown>;
}

function dk() {
  return globals.__dkState as NonNullable<MockGlobals['__dkState']>;
}

function loadModule(): CacheModule {
  let mod: CacheModule | undefined;
  jest.isolateModules(() => {
    mod = require('../MushafLayoutCacheService') as CacheModule;
  });
  return mod as CacheModule;
}

// Same Map encoding as JustificationService.replacer.
function serialize(data: unknown): string {
  return JSON.stringify(data, (_key, value: unknown) =>
    value instanceof Map
      ? {dataType: 'Map', value: Array.from(value.entries())}
      : value,
  );
}

function layout(lines = 3, spacing = 100) {
  return Array.from({length: lines}, () => ({
    fontFeatures: new Map([[0, [{name: 'cv01', value: 1}]]]),
    simpleSpacing: spacing,
    ayaSpacing: spacing,
    fontSizeRatio: 1,
  }));
}

// @ai-start
type StockModule = typeof import('../dkStockLayout');
type StockCacheModule = CacheModule & {stock: StockModule};

const V2 = 'DigitalKhattV2';

// The stock switch is state of dkStockLayout. Each copy of the service reads
// the dkStockLayout loaded with it; no test may leave one on.
const stockModules: StockModule[] = [];

/** A fresh copy of the service, with the copy of dkStockLayout it reads. */
function loadWithStock(): StockCacheModule {
  let mod: StockCacheModule | undefined;
  jest.isolateModules(() => {
    const stock = require('../dkStockLayout') as StockModule;
    mod = {
      ...(require('../MushafLayoutCacheService') as CacheModule),
      stock,
    };
  });
  const loaded = mod as StockCacheModule;
  stockModules.push(loaded.stock);
  return loaded;
}

/** A page as the stock layout justifies it: a full line, a narrowed one, and
 *  a line that is not justified. */
function stockLayout() {
  return [
    {
      fontFeatures: new Map([[3, [{name: 'cv01', value: 1}]]]),
      simpleSpacing: 187.5,
      ayaSpacing: 262.25,
      fontSizeRatio: 1,
      xScale: 1,
    },
    {
      fontFeatures: new Map<number, {name: string; value: number}[]>(),
      simpleSpacing: 100,
      ayaSpacing: 100,
      fontSizeRatio: 1,
      xScale: 0.9371428571428572,
    },
    {
      fontFeatures: new Map<number, {name: string; value: number}[]>(),
      simpleSpacing: 100,
      ayaSpacing: 100,
      fontSizeRatio: 1,
      xScale: 1,
    },
  ];
}
// @ai-end

let warnSpy: jest.SpyInstance;
let logSpy: jest.SpyInstance;

beforeEach(() => {
  store().clear();
  dk().identity = null;
  dk().lineCount = 3;
  dk().current = new Map([['warsh', ID_A]]);
  dk().indopak = undefined; // @ai
  warnSpy = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  logSpy = jest.spyOn(console, 'log').mockImplementation(() => undefined);
});

afterEach(() => {
  warnSpy.mockRestore();
  logSpy.mockRestore();
  // @ai-start
  for (const stock of stockModules) stock.setStockDrawingSupported(false);
  stockModules.length = 0;
  // @ai-end
});

describe('MushafLayoutCacheService', () => {
  it('neither reads nor writes before the data service has loaded', () => {
    const {mushafLayoutCacheService} = loadModule();
    mushafLayoutCacheService.setPageLayout(5, 'DigitalKhattV2', layout());
    expect([...store().keys()]).toEqual(['dk_schema_version']);
    expect(
      mushafLayoutCacheService.getPageLayout(5, 'DigitalKhattV2'),
    ).toBeUndefined();
  });

  it('files each layout under the identity of the text it was computed from', () => {
    const {mushafLayoutCacheService, layoutCacheKey} = loadModule();
    dk().identity = ID_A;
    mushafLayoutCacheService.setPageLayout(5, 'DigitalKhattV2', layout());
    expect(store().has(layoutCacheKey('DigitalKhattV2', ID_A, 5))).toBe(true);
    expect(layoutCacheKey('DigitalKhattV2', ID_A, 5)).toBe(
      `dk:DigitalKhattV2:${ID_A}:5`,
    );

    const hit = mushafLayoutCacheService.getPageLayout(5, 'DigitalKhattV2');
    expect(hit).toHaveLength(3);
    expect(hit?.[0].fontFeatures).toBeInstanceOf(Map);

    // Different text (a corrected DB, or another rewayah): miss.
    dk().identity = ID_B;
    expect(
      mushafLayoutCacheService.getPageLayout(5, 'DigitalKhattV2'),
    ).toBeUndefined();
    // Another font: miss.
    dk().identity = ID_A;
    expect(
      mushafLayoutCacheService.getPageLayout(5, 'DigitalKhattV1'),
    ).toBeUndefined();
    expect(
      mushafLayoutCacheService.getPageLayout(5, 'DigitalKhattV2'),
    ).toHaveLength(3);
  });

  it('refuses to persist unusable layouts', () => {
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;
    const infinite = layout(3, Infinity); // justification of an empty line
    mushafLayoutCacheService.setPageLayout(1, 'F', infinite);
    mushafLayoutCacheService.setPageLayout(2, 'F', layout(2)); // page has 3
    mushafLayoutCacheService.setPageLayout(3, 'F', []);
    const nanFeature = layout();
    nanFeature[1].fontFeatures = new Map([[4, [{name: 'cv01', value: NaN}]]]);
    mushafLayoutCacheService.setPageLayout(4, 'F', nanFeature);
    expect([...store().keys()]).toEqual(['dk_schema_version']);
  });

  it('drops a stored entry that is unusable instead of serving it', () => {
    const {mushafLayoutCacheService, layoutCacheKey} = loadModule();
    dk().identity = ID_A;
    const key = layoutCacheKey('F', ID_A, 7);
    store().set(
      key,
      JSON.stringify([
        {fontFeatures: {dataType: 'Map', value: []}, simpleSpacing: null},
      ]),
    );
    expect(mushafLayoutCacheService.getPageLayout(7, 'F')).toBeUndefined();
    expect(store().has(key)).toBe(false);
    store().set(key, '{not json');
    expect(mushafLayoutCacheService.getPageLayout(7, 'F')).toBeUndefined();
    expect(store().has(key)).toBe(false);
  });

  // @ai-start
  // The schema is 15 now: v13 brought the IndoPak text, set the stock way
  // with its own rules, v14 the stock layout's later rules, v15 the IndoPak
  // basmala without its end mark and Madani 1441's measured widths. This
  // expected 14 before (13, 12 and 11 before that).
  it('clears every pre-v15 entry on the schema bump', () => {
    store().set('dk_schema_version', 9);
    store().set('dk:DigitalKhattV2:warsh:5', serialize(layout()));
    store().set('dk:DigitalKhattV2:hafs:1', serialize(layout()));
    loadModule();
    expect([...store().entries()]).toEqual([['dk_schema_version', 15]]);
  });

  it('clears the layouts of schema 14, set before the IndoPak basmala and the 1441 widths changed', () => {
    store().set('dk_schema_version', 14);
    store().set(`dk:DigitalKhattV2+stock:${ID_A}:5`, serialize(stockLayout()));
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;

    expect([...store().entries()]).toEqual([['dk_schema_version', 15]]);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
  });

  it('clears the layouts of schema 13, set by the earlier stock rules', () => {
    store().set('dk_schema_version', 13);
    store().set(`dk:DigitalKhattV2+stock:${ID_A}:5`, serialize(stockLayout()));
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;

    expect([...store().entries()]).toEqual([['dk_schema_version', 15]]);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
  });

  it('clears the layouts of schema 12, whose IndoPak layouts are of the Uthmani text', () => {
    store().set('dk_schema_version', 12);
    // Current identity, a key this build still reads: only the schema is old.
    store().set(`dk:DigitalKhattV2:${ID_A}:5`, serialize(layout()));
    store().set(`dk:DigitalKhattIndoPak:${ID_A}:5`, serialize(layout()));
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;

    expect([...store().entries()]).toEqual([['dk_schema_version', 15]]);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
  });

  it('keeps the layouts of schema 15 across a launch', () => {
    dk().identity = ID_A;
    loadModule().mushafLayoutCacheService.setPageLayout(5, V2, layout());

    const next = loadModule();
    expect(store().get('dk_schema_version')).toBe(15);
    expect(next.mushafLayoutCacheService.getPageLayout(5, V2)).toHaveLength(3);
  });

  it('keeps the layouts of the IndoPak text under its own identity, beside the Uthmani ones', () => {
    store().set('dk_schema_version', 15);
    const hafs = 'hafs@aaaaaaaa.bbbbbbbb';
    dk().current.set('hafs', hafs);
    dk().indopak = `${hafs}.indopak-dddddddd`;
    const uthmani = `dk:DigitalKhattV2+stock:${hafs}:5`;
    const indopak = `dk:DigitalKhattIndoPak+stock:${hafs}.indopak-dddddddd:5`;
    store().set(uthmani, serialize(layout()));
    store().set(indopak, serialize(layout()));
    // An older IndoPak text, and an older Hafs one.
    store().set(`dk:DigitalKhattIndoPak+stock:${hafs}.indopak-eeeeeeee:5`, 'x');
    store().set('dk:DigitalKhattV2+stock:hafs@cccccccc.bbbbbbbb:5', 'x');

    expect(loadModule().mushafLayoutCacheService.pruneStaleEntries()).toBe(2);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', uthmani, indopak].sort(),
    );
  });

  it('prunes the layouts of the IndoPak text where this build has no Hafs data', () => {
    store().set('dk_schema_version', 15);
    const indopak =
      'dk:DigitalKhattIndoPak+stock:hafs@aaaaaaaa.bbbbbbbb.indopak-dddddddd:5';
    store().set(indopak, 'x');

    expect(loadModule().mushafLayoutCacheService.pruneStaleEntries()).toBe(1);
    expect([...store().keys()]).toEqual(['dk_schema_version']);
  });
  // @ai-end

  it('prunes layouts whose data identity this build no longer ships', () => {
    store().set('dk_schema_version', 15); // @ai the schema now (was 14)
    const keep = `dk:F:${ID_A}:5`;
    store().set(keep, serialize(layout()));
    store().set(`dk:F:${ID_B}:5`, 'x'); // older Warsh data version
    store().set('dk:F:zzz@11111111.22222222:1', 'x'); // unknown rewayah
    store().set('dk:malformed', 'x');
    store().set('unrelated', 'x');
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;
    // Pruning runs once, on first use.
    expect(mushafLayoutCacheService.getPageLayout(5, 'F')).toHaveLength(3);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', keep, 'unrelated'].sort(),
    );
    expect(mushafLayoutCacheService.pruneStaleEntries()).toBe(0);
  });

  // @ai-start
  it('keeps the layouts of both line layouts of a rewayah, Madani 1441 and the rest', () => {
    store().set('dk_schema_version', 15);
    const ID_A_1441 = 'warsh@aaaaaaaa.dddddddd';
    dk().current.set('warsh+1441', ID_A_1441);
    const keep1421 = `dk:F:${ID_A}:5`;
    const keep1441 = `dk:F:${ID_A_1441}:5`;
    store().set(keep1421, serialize(layout()));
    store().set(keep1441, serialize(layout()));
    // Older Warsh data on the 1441H lines.
    store().set('dk:F:warsh@cccccccc.dddddddd:5', 'x');
    const {mushafLayoutCacheService} = loadModule();

    // Madani 1441: its page is filed under the identity of the 1441H lines.
    dk().identity = ID_A_1441;
    expect(mushafLayoutCacheService.getPageLayout(5, 'F')).toHaveLength(3);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', keep1421, keep1441].sort(),
    );
    // Back on the 1421H lines, their page is still there.
    dk().identity = ID_A;
    expect(mushafLayoutCacheService.getPageLayout(5, 'F')).toHaveLength(3);
    expect(mushafLayoutCacheService.pruneStaleEntries()).toBe(0);
  });

  it('keeps the layouts of Hafs on both line layouts and of the IndoPak text', () => {
    store().set('dk_schema_version', 15);
    const hafs = 'hafs@aaaaaaaa.bbbbbbbb';
    const hafs1441 = 'hafs@aaaaaaaa.dddddddd';
    dk().current.set('hafs', hafs);
    dk().current.set('hafs+1441', hafs1441);
    dk().indopak = `${hafs}.indopak-eeeeeeee`;
    const keep = [
      `dk:DigitalKhattV2+stock:${hafs}:5`,
      `dk:DigitalKhattV2+stock:${hafs1441}:5`,
      `dk:DigitalKhattIndoPak+stock:${hafs}.indopak-eeeeeeee:5`,
    ];
    for (const key of keep) store().set(key, serialize(layout()));
    // With INDOPAK_OWN_PAGES false, the IndoPak text is set on the 1421H
    // lines: its text on the 1441H lines is no identity of that build.
    store().set(
      `dk:DigitalKhattIndoPak+stock:${hafs1441}.indopak-eeeeeeee:5`,
      'x',
    );

    expect(loadModule().mushafLayoutCacheService.pruneStaleEntries()).toBe(1);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', ...keep].sort(),
    );
  });

  it("keeps the layouts of Hafs on IndoPak's own lines, in the Uthmani text and in the IndoPak one", () => {
    store().set('dk_schema_version', 15);
    const hafs = 'hafs@aaaaaaaa.bbbbbbbb';
    const hafsIndoPak = 'hafs@aaaaaaaa.ffffffff';
    dk().current.set('hafs', hafs);
    dk().current.set('hafs+indopak', hafsIndoPak);
    // IndoPak's own pages are served: the IndoPak text is set on them.
    dk().indopak = `${hafsIndoPak}.indopak-eeeeeeee`;
    const keep = [
      `dk:DigitalKhattV2+stock:${hafs}:5`,
      `dk:DigitalKhattV2+stock:${hafsIndoPak}:5`,
      `dk:DigitalKhattIndoPak+stock:${hafsIndoPak}.indopak-eeeeeeee:5`,
    ];
    for (const key of keep) store().set(key, serialize(layout()));
    // The IndoPak text on the 1421H lines, filed before its own pages were
    // served: no identity of this build then.
    store().set(`dk:DigitalKhattIndoPak+stock:${hafs}.indopak-eeeeeeee:5`, 'x');

    expect(loadModule().mushafLayoutCacheService.pruneStaleEntries()).toBe(1);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', ...keep].sort(),
    );
  });

  it("drops the layouts of another rewayah on IndoPak's own lines: none of its pages is set on them", () => {
    store().set('dk_schema_version', 15);
    // An identity the data service would give Warsh on those lines, if asked.
    const warshIndoPak = 'warsh@aaaaaaaa.ffffffff';
    dk().current.set('warsh+indopak', warshIndoPak);
    const keep = `dk:F:${ID_A}:5`;
    store().set(keep, serialize(layout()));
    store().set(`dk:F:${warshIndoPak}:5`, serialize(layout()));

    expect(loadModule().mushafLayoutCacheService.pruneStaleEntries()).toBe(1);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', keep].sort(),
    );
  });
  // @ai-end

  it('isUsablePageLayout checks structure, finiteness and line count', () => {
    const {isUsablePageLayout} = loadModule();
    expect(isUsablePageLayout(layout())).toBe(true);
    expect(isUsablePageLayout(layout(), 3)).toBe(true);
    expect(isUsablePageLayout(layout(), 4)).toBe(false);
    expect(isUsablePageLayout([])).toBe(false);
    expect(isUsablePageLayout(null)).toBe(false);
    expect(isUsablePageLayout([{...layout()[0], ayaSpacing: -Infinity}])).toBe(
      false,
    );
    expect(isUsablePageLayout([{...layout()[0], fontFeatures: {}}])).toBe(
      false,
    );
  });
});

// @ai-start
describe('the layouts of a family set the stock way', () => {
  it('layoutFontKey names the stock layout of a family apart from its older one', () => {
    const {layoutFontKey, stock} = loadWithStock();
    // Off until the fonts are loaded and checked.
    expect(layoutFontKey(V2)).toBe('DigitalKhattV2');

    stock.setStockDrawingSupported(true);
    expect(layoutFontKey(V2)).toBe('DigitalKhattV2+stock');
    // Only a family of the stock layout.
    expect(layoutFontKey('DigitalKhattIndoPak')).toBe(
      'DigitalKhattIndoPak+stock',
    );
    expect(layoutFontKey('DigitalKhattV1')).toBe('DigitalKhattV1');
    expect(layoutFontKey('F')).toBe('F');

    stock.setStockDrawingSupported(false);
    expect(layoutFontKey(V2)).toBe('DigitalKhattV2');
  });

  it('files a stock layout under its own key and serves it whole', () => {
    const {mushafLayoutCacheService, stock} = loadWithStock();
    dk().identity = ID_A;
    stock.setStockDrawingSupported(true);

    mushafLayoutCacheService.setPageLayout(5, V2, stockLayout());

    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', `dk:DigitalKhattV2+stock:${ID_A}:5`].sort(),
    );
    // The narrowing and the features come back as they went in.
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toEqual(
      stockLayout(),
    );
  });

  it('files another family as before while the stock layout is on', () => {
    const {mushafLayoutCacheService, stock} = loadWithStock();
    dk().identity = ID_A;
    stock.setStockDrawingSupported(true);

    mushafLayoutCacheService.setPageLayout(5, 'DigitalKhattV1', layout());

    expect(store().has(`dk:DigitalKhattV1:${ID_A}:5`)).toBe(true);
    expect(
      mushafLayoutCacheService.getPageLayout(5, 'DigitalKhattV1'),
    ).toHaveLength(3);
  });

  it('never serves the older layout of the family as its stock one, and keeps it', () => {
    // A launch whose Skia did not pass the check stored the older layout.
    dk().identity = ID_A;
    loadWithStock().mushafLayoutCacheService.setPageLayout(5, V2, layout());
    const olderKey = `dk:DigitalKhattV2:${ID_A}:5`;
    expect(store().has(olderKey)).toBe(true);

    // The next launch draws the family the stock way.
    const {mushafLayoutCacheService, stock} = loadWithStock();
    stock.setStockDrawingSupported(true);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
    expect(store().has(olderKey)).toBe(true);

    mushafLayoutCacheService.setPageLayout(5, V2, stockLayout());
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toEqual(
      stockLayout(),
    );
    expect(store().get(olderKey)).toBe(serialize(layout()));
  });

  it('never serves the stock layout of the family as its older one', () => {
    dk().identity = ID_A;
    const first = loadWithStock();
    first.stock.setStockDrawingSupported(true);
    first.mushafLayoutCacheService.setPageLayout(5, V2, stockLayout());

    // A launch that keeps the older layout: its switch stays off.
    const {mushafLayoutCacheService, stock} = loadWithStock();
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
    expect(store().has(`dk:DigitalKhattV2+stock:${ID_A}:5`)).toBe(true);

    // The key follows the switch as it is at each call.
    stock.setStockDrawingSupported(true);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toEqual(
      stockLayout(),
    );
  });

  it('prunes stock layouts by their data identity like any other', () => {
    store().set('dk_schema_version', 15);
    const keep = `dk:DigitalKhattV2+stock:${ID_A}:5`;
    store().set(keep, serialize(stockLayout()));
    store().set(`dk:DigitalKhattV2+stock:${ID_B}:5`, 'x'); // older Warsh data
    store().set(`dk:DigitalKhattV2:${ID_B}:5`, 'x');
    const {mushafLayoutCacheService, stock} = loadWithStock();
    dk().identity = ID_A;
    stock.setStockDrawingSupported(true);

    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toHaveLength(3);
    expect([...store().keys()].sort()).toEqual(
      ['dk_schema_version', keep].sort(),
    );
  });

  it('isUsablePageLayout takes a narrowing that is a positive finite number, or none', () => {
    const {isUsablePageLayout} = loadModule();
    const line = layout()[0];

    expect(isUsablePageLayout(stockLayout())).toBe(true);
    expect(isUsablePageLayout(stockLayout(), 3)).toBe(true);
    for (const xScale of [1, 0.93, 0.45, undefined]) {
      expect(isUsablePageLayout([{...line, xScale}])).toBe(true);
    }
    for (const xScale of [0, -0.5, NaN, Infinity, -Infinity, null, '1']) {
      expect(isUsablePageLayout([{...line, xScale}])).toBe(false);
    }
    // One bad line spoils its page.
    const page = stockLayout();
    page[2].xScale = 0;
    expect(isUsablePageLayout(page)).toBe(false);
  });

  it.each([NaN, 0, Infinity])(
    'refuses to persist a layout narrowed by %p',
    xScale => {
      const {mushafLayoutCacheService, stock} = loadWithStock();
      dk().identity = ID_A;
      stock.setStockDrawingSupported(true);
      const page = stockLayout();
      page[1].xScale = xScale;

      mushafLayoutCacheService.setPageLayout(5, V2, page);

      expect([...store().keys()]).toEqual(['dk_schema_version']);
      expect(warnSpy).toHaveBeenCalledTimes(1);
    },
  );

  it('drops a stored layout whose narrowing is no number instead of serving it', () => {
    const {mushafLayoutCacheService, stock} = loadWithStock();
    dk().identity = ID_A;
    stock.setStockDrawingSupported(true);
    const key = `dk:DigitalKhattV2+stock:${ID_A}:7`;
    const page = stockLayout();
    // What JSON makes of a narrowing that was not finite.
    page[1].xScale = NaN;
    store().set(key, serialize(page));
    expect(store().get(key)).toContain('"xScale":null');

    expect(mushafLayoutCacheService.getPageLayout(7, V2)).toBeUndefined();
    expect(store().has(key)).toBe(false);
  });
});
// @ai-end
