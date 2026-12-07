/**
 * MushafLayoutCacheService: persisted page layouts are filed under the data
 * identity of the text they were computed from (DigitalKhattDataService's
 * `<rewayah>@<wordsSha8>.<layoutSha8>`), never read or written before the data
 * service has loaded, validated before they are persisted or served, and
 * pruned when a data update retires their identity. Schema v10+ drops every
 * v9 entry.
 * @ai A family set the stock way (dkStockLayout.ts) has its layouts under a
 * key of its own (schema v12, its later rules v13), and their `xScale` is validated with the rest.
 */
type MockGlobals = typeof globalThis & {
  __mmkvStores?: Map<string, Map<string, unknown>>;
  __dkState?: {
    identity: string | null;
    lineCount: number;
    current: Map<string, string>;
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
    // filed as `<rewayah>+1441`.
    getRewayahDataIdentityKey: (rewayah: string, lineLayout = '1421') =>
      state.current.get(lineLayout === '1441' ? `${rewayah}+1441` : rewayah) ??
      null,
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
  // The schema is 13 now: v12 brought a newer DigitalKhattV2 font file and
  // that family's stock layout, v13 the stock layout's later rules.
  it('clears every pre-v13 entry on the schema bump', () => {
    store().set('dk_schema_version', 9);
    store().set('dk:DigitalKhattV2:warsh:5', serialize(layout()));
    store().set('dk:DigitalKhattV2:hafs:1', serialize(layout()));
    loadModule();
    expect([...store().entries()]).toEqual([['dk_schema_version', 13]]);
  });

  it('clears the layouts of schema 12, set by the earlier stock rules', () => {
    store().set('dk_schema_version', 12);
    store().set(`dk:DigitalKhattV2+stock:${ID_A}:5`, serialize(stockLayout()));
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;

    expect([...store().entries()]).toEqual([['dk_schema_version', 13]]);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
  });

  it('clears the layouts of schema 11, justified with the older font file', () => {
    store().set('dk_schema_version', 11);
    // Current identity, a key this build still reads: only the schema is old.
    store().set(`dk:DigitalKhattV2:${ID_A}:5`, serialize(layout()));
    store().set(`dk:DigitalKhattV1:${ID_A}:5`, serialize(layout()));
    const {mushafLayoutCacheService} = loadModule();
    dk().identity = ID_A;

    expect([...store().entries()]).toEqual([['dk_schema_version', 13]]);
    expect(mushafLayoutCacheService.getPageLayout(5, V2)).toBeUndefined();
  });

  it('keeps the layouts of schema 13 across a launch', () => {
    dk().identity = ID_A;
    loadModule().mushafLayoutCacheService.setPageLayout(5, V2, layout());

    const next = loadModule();
    expect(store().get('dk_schema_version')).toBe(13);
    expect(next.mushafLayoutCacheService.getPageLayout(5, V2)).toHaveLength(3);
  });
  // @ai-end

  it('prunes layouts whose data identity this build no longer ships', () => {
    store().set('dk_schema_version', 13); // @ai the schema now (was 11)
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
    store().set('dk_schema_version', 13);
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
    expect(layoutFontKey('DigitalKhattV1')).toBe('DigitalKhattV1');
    expect(layoutFontKey('DigitalKhattIndoPak')).toBe('DigitalKhattIndoPak');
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
    store().set('dk_schema_version', 13);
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
