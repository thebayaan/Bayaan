import {
  isContentNotOffered,
  type ContentApi,
  type ManifestResult,
} from '../contentApi';
import {
  createMemoryContentRegistry,
  emptyRow, // @ai
  type ContentRegistry,
} from '../contentRegistry';
import {
  resetDatabases,
  openDatabaseAsync as mockOpenDatabase,
} from '@/test-utils/mockExpoSqlite';
import {kindForKey} from '../contentKeys'; // @ai
import type {ContentInstaller, ContentKind, Manifest} from '@/types/content';
import type {DownloadedTranslationMeta} from '@/types/translation';

type ContentSync = typeof import('../contentSync');

interface MockState {
  branding: {
    tafsirProvider?: string;
    translationProvider?: string;
    contentApiBase?: string;
  };
  api: jest.Mocked<ContentApi>;
  registry: ContentRegistry;
  installer: jest.Mocked<ContentInstaller>;
  translationInstaller: jest.Mocked<ContentInstaller>;
  wbwInstallers: Record<string, jest.Mocked<ContentInstaller>>; // @ai
  wbwTranslationId: string; // @ai
  // @ai-start
  wbwInUse: boolean;
  wbwUsed: boolean;
  wbwUsedListeners: (() => void)[];
  manifestChanged: jest.Mock;
  network: string;
  // @ai-end
  downloaded: jest.Mock<Promise<{identifier: string}[]>, []>;
  // translations.db rows, the selected edition and the removal notice
  translations: DownloadedTranslationMeta[];
  translationDb: {
    renameTranslation: jest.Mock;
    deleteTranslation: jest.Mock;
  };
  selectedTranslationId: string;
  removedNotice: jest.Mock;
  track: jest.Mock;
  notify: jest.Mock;
  listeners: ((status: string) => void)[];
  events: string[];
  now: number;
}

let mockState: MockState;

jest.mock('@/i18n/language', () => ({
  currentLanguage: 'en',
  getLanguagePreference: () => 'system',
}));
jest.mock('expo-localization', () => ({
  getLocales: () => [{languageCode: 'fr'}, {languageCode: 'it'}],
}));
jest.mock('expo-sqlite', () => ({
  openDatabaseAsync: (name: string) => mockOpenDatabase(name),
}));
afterEach(resetDatabases);
// Only AppState is replaced; everything else falls through to the real module.
jest.mock('react-native', () =>
  Object.create(jest.requireActual('react-native'), {
    AppState: {
      value: {
        addEventListener: (
          _event: string,
          handler: (status: string) => void,
        ) => {
          mockState.listeners.push(handler);
          return {
            remove: () => {
              mockState.listeners = mockState.listeners.filter(
                h => h !== handler,
              );
            },
          };
        },
      },
    },
  }),
);
jest.mock('@react-native-community/netinfo', () => ({
  __esModule: true,
  default: {fetch: async () => ({type: mockState.network})}, // @ai
}));
jest.mock('expo-crypto', () => ({
  CryptoDigestAlgorithm: {SHA256: 'SHA-256'},
  digestStringAsync: async () => 's',
}));
jest.mock('@/config/branding', () => ({
  __esModule: true,
  get default() {
    return mockState.branding;
  },
}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackContentEvent: (...args: unknown[]) => mockState.track(...args),
  },
}));
jest.mock('@/services/tafseer/TafseerDbService', () => ({
  tafseerDbService: {getDownloadedTafaseer: () => mockState.downloaded()},
}));
jest.mock('../contentNotices', () => ({
  showWithdrawalNotice: (notice: unknown) => mockState.notify(notice),
  showRemovedTranslationsNotice: (names: unknown) =>
    mockState.removedNotice(names),
}));
jest.mock('@/services/translation/TranslationDbService', () => ({
  translationDbService: {
    getDownloadedTranslations: async () => mockState.translations,
    renameTranslation: (...args: unknown[]) =>
      mockState.translationDb.renameTranslation(...args),
    deleteTranslation: (...args: unknown[]) =>
      mockState.translationDb.deleteTranslation(...args),
  },
}));
jest.mock('../tafsirInstaller', () => ({
  createTafsirInstaller: () => mockState.installer,
}));
jest.mock('../translationInstaller', () => ({
  createTranslationInstaller: () => mockState.translationInstaller,
}));
jest.mock('../wbwInstaller', () => ({
  createWbwInstaller: ({kind}: {kind: string}) => mockState.wbwInstallers[kind], // @ai
}));
jest.mock('../contentRegistry', () => ({
  ...jest.requireActual('../contentRegistry'),
  createSqliteContentRegistry: () => mockState.registry,
}));
jest.mock('../contentApi', () => ({
  ...jest.requireActual('../contentApi'),
  createContentApi: () => mockState.api,
}));

// The app state the engine reads, from mockState.
const host = {
  selectedTranslationId: () => mockState.selectedTranslationId,
  setSelectedTranslationId: (id: string) => {
    mockState.selectedTranslationId = id;
  },
  reloadTranslations: async () => undefined,
  // @ai-start
  // As wbwEditionController: mode on, or used this session.
  selectedWbwTranslationId: () => mockState.wbwTranslationId,
  reloadWordByWord: async () => undefined,
  wordByWordInUse: () => mockState.wbwInUse || mockState.wbwUsed,
  onWordByWordInUse: (listener: () => void) => {
    mockState.wbwUsedListeners.push(listener);
    return () => {
      mockState.wbwUsedListeners = mockState.wbwUsedListeners.filter(
        item => item !== listener,
      );
    };
  },
  manifestChanged: () => mockState.manifestChanged(),
  // @ai-end
};

const KEY = 'qf:tafsirs:169';
const DAY = 86_400_000;
const HOUR = 3_600_000;

function entry(
  key: string,
  status: 'active' | 'withdrawn' = 'active',
  bytes = 1000, // @ai
) {
  return {
    key,
    kind: kindForKey(key) ?? ('tafsir' as const), // @ai
    source: 'qf',
    version: 3,
    status,
    upstream_schema_version: 1,
    bytes, // @ai
    sha256: 's',
  };
}

function ok(
  resources: Manifest['resources'],
  paused = false,
  kinds?: string[],
): ManifestResult {
  return {
    status: 'ok',
    manifest: {format: 1, generated_at: 'x', paused, resources, kinds},
    etag: null,
  };
}

function envelope(key: string): string {
  const chapterId =
    kindForKey(key) === 'chapter_info' ? Number(key.split(':')[2]) : undefined;
  return JSON.stringify({
    envelope: 1,
    key,
    version: 3,
    source: 'qf',
    fetched_at: 'x',
    snapshot: {
      resource_group: chapterId ? 'chapter_infos' : 'tafsirs',
      resource_id: chapterId ?? 1,
      resource_content_id: chapterId,
      schema_version: 1,
      records: chapterId ? [{chapter_id: 1, text: key}] : [],
    },
  });
}

interface Gate {
  wait: Promise<void>;
  open: () => void;
}

function gate(): Gate {
  let open = (): void => undefined;
  const wait = new Promise<void>(resolve => {
    open = resolve;
  });
  return {wait, open};
}

async function settle(): Promise<void> {
  for (let i = 0; i < 30; i++) {
    await new Promise<void>(resolve => setTimeout(resolve, 0));
  }
}

function load(): ContentSync {
  let loaded: ContentSync | undefined;
  jest.isolateModules(() => {
    loaded = require('../contentSync');
  });
  if (!loaded) throw new Error('contentSync not loaded');
  return loaded;
}

function foreground(status = 'active'): void {
  for (const listener of [...mockState.listeners]) listener(status);
}

const savedUrl = process.env.EXPO_PUBLIC_BAYAAN_API_URL;

beforeEach(() => {
  delete process.env.EXPO_PUBLIC_BAYAAN_API_URL;
  const events: string[] = [];
  mockState = {
    branding: {contentApiBase: 'https://api.test'},
    events,
    now: 1_000_000_000_000,
    listeners: [],
    registry: createMemoryContentRegistry(),
    track: jest.fn(),
    notify: jest.fn(),
    translations: [],
    translationDb: {
      renameTranslation: jest.fn(async () => undefined),
      deleteTranslation: jest.fn(async () => undefined),
    },
    selectedTranslationId: 'clear-quran',
    removedNotice: jest.fn(),
    downloaded: jest.fn(async () => {
      events.push('migrate');
      return [];
    }),
    installer: {
      kind: 'tafsir',
      supportsSchemaVersion: jest.fn((_version: number) => true),
      install: jest.fn().mockResolvedValue(undefined),
      remove: jest.fn().mockResolvedValue(undefined),
      onWithdrawn: jest.fn().mockResolvedValue(undefined),
    },
    translationInstaller: {
      kind: 'translation',
      supportsSchemaVersion: jest.fn((_version: number) => true),
      install: jest.fn().mockResolvedValue(undefined),
      remove: jest.fn().mockResolvedValue(undefined),
      onWithdrawn: jest.fn().mockResolvedValue(undefined),
    },
    // @ai-start
    wbwInstallers: Object.fromEntries(
      (['wbw_translation', 'wbw_transliteration'] as const).map(kind => [
        kind,
        {
          kind,
          supportsSchemaVersion: jest.fn((_version: number) => true),
          install: jest.fn().mockResolvedValue(undefined),
          remove: jest.fn().mockResolvedValue(undefined),
          onWithdrawn: jest.fn().mockResolvedValue(undefined),
        },
      ]),
    ),
    wbwTranslationId: '59',
    wbwInUse: true,
    wbwUsed: false,
    wbwUsedListeners: [],
    manifestChanged: jest.fn(),
    network: 'wifi',
    // @ai-end
    api: {
      fetchManifest: jest.fn(
        async (_kinds: ContentKind[], _etag: string | null) => {
          events.push('check');
          return ok([entry(KEY)]);
        },
      ),
      getDownloadTicket: jest.fn(async (key: string) => {
        events.push(`ticket:${key}`);
        return {url: key, version: 3, sha256: 's', bytes: 1, expires_at: 'x'};
      }),
      fetchText: jest.fn(async (url: string) => envelope(url)),
    },
  };
  jest.spyOn(Date, 'now').mockImplementation(() => mockState.now);
});

afterEach(() => {
  jest.restoreAllMocks();
  if (savedUrl === undefined) delete process.env.EXPO_PUBLIC_BAYAAN_API_URL;
  else process.env.EXPO_PUBLIC_BAYAAN_API_URL = savedUrl;
});

describe('isEngineManagingTafsir gate', () => {
  it('does nothing when a fork sets tafsirProvider', async () => {
    mockState.branding.tafsirProvider = 'fork';
    const sync = load();
    expect(sync.isEngineManagingTafsir()).toBe(false);
    await sync.initContentSync(host);
    expect(mockState.events).toEqual([]);
    expect(mockState.listeners).toHaveLength(0);
  });

  it('does nothing without an API base URL', async () => {
    mockState.branding = {};
    const sync = load();
    expect(sync.isEngineManagingTafsir()).toBe(false);
    await sync.initContentSync(host);
    expect(mockState.events).toEqual([]);
    expect(mockState.listeners).toHaveLength(0);
  });
});

describe('initContentSync', () => {
  it('migrates, checks, then auto-installs, exactly once', async () => {
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.events).toEqual(['migrate', 'check', `ticket:${KEY}`]);
    expect((await mockState.registry.getState()).autoInstallDone).toBe(true);
    await sync.initContentSync(host);
    expect(mockState.events).toHaveLength(3);
    expect(mockState.listeners).toHaveLength(1);
  });

  it('ignores a concurrent second init', async () => {
    const sync = load();
    await Promise.all([sync.initContentSync(host), sync.initContentSync(host)]);
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(1);
    expect(mockState.listeners).toHaveLength(1);
  });

  it('skips the auto-install when the manifest lists 169 withdrawn or absent, or is paused', async () => {
    for (const result of [
      ok([entry(KEY, 'withdrawn')]),
      ok([entry('qf:tafsirs:16')]),
      ok([entry(KEY)], true),
    ]) {
      mockState.registry = createMemoryContentRegistry();
      mockState.api.fetchManifest.mockResolvedValueOnce(result);
      const sync = load();
      await sync.initContentSync(host);
      sync.teardownContentSync();
    }
    expect(mockState.api.getDownloadTicket).not.toHaveBeenCalled();
  });

  it('retries a failed migration every cycle and auto-installs only after it succeeds', async () => {
    mockState.downloaded.mockRejectedValueOnce(new Error('db_closed'));
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(1);
    expect(mockState.api.getDownloadTicket).not.toHaveBeenCalled();
    expect(mockState.track).toHaveBeenCalledWith('failed', {
      key: 'sync',
      version: 0,
      reason: 'db_closed',
    });
    expect((await mockState.registry.getState()).migratedAt).toBeNull();

    foreground();
    await settle();
    expect((await mockState.registry.getState()).migratedAt).not.toBeNull();
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(1);
  });

  it('a throwing auto-install is reported and the next cycle still checks and retries', async () => {
    const get = mockState.registry.get.bind(mockState.registry);
    let thrown = false;
    mockState.registry.get = async key => {
      if (key === KEY && !thrown) {
        thrown = true;
        throw new Error('registry_locked');
      }
      return get(key);
    };
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.track).toHaveBeenCalledWith('failed', {
      key: 'sync',
      version: 0,
      reason: 'registry_locked',
    });
    mockState.now += DAY;
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(2);
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(1);
  });

  it('a throwing check is reported and the auto-install still runs', async () => {
    mockState.api.fetchManifest.mockRejectedValueOnce(new Error('boom'));
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.track).toHaveBeenCalledWith('failed', {
      key: 'sync',
      version: 0,
      reason: 'boom',
    });
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(1);
  });

  it('does not subscribe when torn down during the first cycle', async () => {
    const g = gate();
    mockState.api.fetchManifest.mockImplementationOnce(async () => {
      await g.wait;
      return ok([entry(KEY)]);
    });
    const sync = load();
    const init = sync.initContentSync(host);
    await settle();
    sync.teardownContentSync();
    g.open();
    await init;
    expect(mockState.listeners).toHaveLength(0);
  });
});

describe('foreground cycles', () => {
  it('runs one cycle on active, none on other states, and no fetch within 24h', async () => {
    const sync = load();
    await sync.initContentSync(host);
    mockState.now += DAY;
    foreground('background');
    foreground('inactive');
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(1);
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(2);
    mockState.now += DAY - 1;
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(2);
  });

  it('never overlaps cycles', async () => {
    // The migration step runs (and fails) on every cycle until it succeeds,
    // so gating it measures how many cycles are in flight.
    const gates: Gate[] = [];
    let inFlight = 0;
    let maxInFlight = 0;
    mockState.downloaded.mockImplementation(async () => {
      inFlight++;
      maxInFlight = Math.max(maxInFlight, inFlight);
      const g = gate();
      gates.push(g);
      await g.wait;
      inFlight--;
      throw new Error('not_ready');
    });
    const sync = load();
    const init = sync.initContentSync(host);
    await settle();
    expect(gates).toHaveLength(1);
    gates[0].open();
    await init;
    foreground();
    foreground();
    foreground();
    for (let i = 1; i <= 3; i++) {
      await settle();
      expect(gates).toHaveLength(i + 1);
      gates[i].open();
    }
    await settle();
    expect(maxInFlight).toBe(1);
    expect(gates).toHaveLength(4);
  });

  it('throttles checks for an hour after a failed check', async () => {
    mockState.api.fetchManifest.mockResolvedValue({
      status: 'error',
      reason: 'down',
    });
    const sync = load();
    await sync.initContentSync(host);
    foreground();
    await settle();
    mockState.now += HOUR - 1;
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(1);
    mockState.now += 1;
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(2);
  });

  it('teardown removes the listener', async () => {
    const sync = load();
    await sync.initContentSync(host);
    sync.teardownContentSync();
    expect(mockState.listeners).toHaveLength(0);
  });
});

describe('user actions', () => {
  it('a removal queued during the in-flight auto-install wins for good', async () => {
    const g = gate();
    mockState.api.getDownloadTicket.mockImplementationOnce(async () => {
      await g.wait;
      return {url: KEY, version: 3, sha256: 's', bytes: 1, expires_at: 'x'};
    });
    const sync = load();
    const init = sync.initContentSync(host);
    await settle();
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(1);
    const removal = sync.removeContent(KEY);
    await settle();
    expect(mockState.installer.remove).not.toHaveBeenCalled();
    g.open();
    await Promise.all([init, removal]);
    expect(mockState.installer.remove).toHaveBeenCalledWith(KEY);
    expect(await mockState.registry.get(KEY)).toMatchObject({
      user_removed: true,
      version: 0,
    });
    for (let i = 0; i < 3; i++) {
      mockState.now += DAY;
      foreground();
      await settle();
    }
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(1);
  });

  it('installContent rethrows and the queue keeps going', async () => {
    const sync = load();
    await sync.initContentSync(host);
    mockState.api.getDownloadTicket.mockRejectedValueOnce(new Error('offline'));
    await expect(sync.installContent('qf:tafsirs:16')).rejects.toThrow(
      'offline',
    );
    await expect(sync.installContent('qf:tafsirs:16')).resolves.toBeUndefined();
    expect((await mockState.registry.get('qf:tafsirs:16'))?.version).toBe(3);
  });

  it('installContent rejects without deps and for unknown keys', async () => {
    const sync = load();
    await expect(sync.installContent(KEY)).rejects.toThrow(
      'content_sync_unavailable',
    );
    await sync.initContentSync(host);
    await expect(sync.installContent('qf:wbw:1')).rejects.toThrow(
      'unsupported_content_key',
    );
  });

  it('removeContent without deps records the marker and deletes the rows', async () => {
    const sync = load();
    await sync.initContentSync(host);
    sync.teardownContentSync();
    await sync.removeContent('qf:tafsirs:16');
    expect(mockState.installer.remove).toHaveBeenCalledWith('qf:tafsirs:16');
    expect(await mockState.registry.get('qf:tafsirs:16')).toMatchObject({
      user_removed: true,
    });
  });
});

describe('getOfferedTafsirIds', () => {
  it('is null when no manifest has ever been loaded', async () => {
    const sync = load();
    expect(await sync.getOfferedTafsirIds()).toBeNull();
  });

  it('is null when the engine is not managing tafsir, even with a cached manifest', async () => {
    mockState.branding.tafsirProvider = 'fork';
    const cached = ok([entry(KEY)]);
    if (cached.status !== 'ok') throw new Error('unreachable');
    await mockState.registry.setState({manifest: cached.manifest});
    const sync = load();
    expect(await sync.getOfferedTafsirIds()).toBeNull();
  });

  it('offers only active tafsir keys of the cached manifest, before and after init', async () => {
    mockState.api.fetchManifest.mockResolvedValue(
      ok([
        entry(KEY),
        entry('qf:tafsirs:15', 'withdrawn'),
        entry('qf:translations:20'),
      ]),
    );
    const sync = load();
    expect(await sync.getOfferedTafsirIds()).toBeNull();
    await sync.initContentSync(host);
    expect(await sync.getOfferedTafsirIds()).toEqual(new Set(['169']));
    sync.teardownContentSync();
    expect(await sync.getOfferedTafsirIds()).toEqual(new Set(['169']));
  });
});

// @ai-start
describe('automatic Hafs installs', () => {
  const key = 'qf:quran_core:1';
  const install = jest.fn().mockResolvedValue(undefined);
  const remove = jest.fn().mockResolvedValue(undefined);
  let installed = false;
  const flag = process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED;
  beforeEach(() => {
    installed = false;
    install.mockClear();
    remove.mockClear();
    process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED = 'true';
    jest.doMock('../hafsText', () => ({
      HAFS_KEY: key,
      hafsInstaller: {
        cacheStatus: () =>
          installed || install.mock.calls.length > 0 ? 'installed' : 'missing',
        kind: 'hafs_text',
        supportsSchemaVersion: () => true,
        install,
        remove,
        onWithdrawn: jest.fn().mockResolvedValue(undefined),
      },
    }));
  });
  afterEach(() => {
    jest.dontMock('../hafsText');
    if (flag === undefined) delete process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED;
    else process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED = flag;
  });

  it('purges an interrupted install even without a registry row', async () => {
    installed = true;
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(key, 'withdrawn')]),
    );
    const sync = load();
    await sync.initContentSync(host);
    expect(remove).toHaveBeenCalledWith(key);
    expect(await mockState.registry.get(key)).toBeNull();
    sync.teardownContentSync();
  });

  it('keeps installed text on a 400 and silently handles a real withdrawal', async () => {
    installed = true;
    const row = {...emptyRow(key, 'hafs_text'), version: 3};
    await mockState.registry.upsert(row);
    mockState.api.fetchManifest
      .mockResolvedValueOnce({status: 'error', reason: 'http_400'})
      .mockResolvedValue(ok([entry(KEY), entry(key, 'withdrawn')]));
    const sync = load();
    await sync.initContentSync(host);
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(1);
    expect(await mockState.registry.get(key)).toEqual(row);
    expect(remove).not.toHaveBeenCalled();
    mockState.now += DAY;
    foreground();
    await settle();
    expect(remove).toHaveBeenCalledWith(key);
    expect(await mockState.registry.get(key)).toBeNull();
    expect(mockState.notify).not.toHaveBeenCalled();
    sync.teardownContentSync();
  });

  it('keeps the retry deadline when a registered cache is unreadable', async () => {
    const retry = {failures: 2, next_retry_at: mockState.now + HOUR};
    await mockState.registry.upsert({
      ...emptyRow(key, 'hafs_text'),
      version: 3,
      ...retry,
    });
    mockState.api.fetchManifest.mockResolvedValue(ok([entry(key)]));
    const sync = load();
    await sync.initContentSync(host);
    expect(await mockState.registry.get(key)).toMatchObject({
      version: 0,
      ...retry,
    });
    expect(install).not.toHaveBeenCalled();
    mockState.now += HOUR;
    foreground();
    await settle();
    expect(install).toHaveBeenCalledTimes(1);
    sync.teardownContentSync();
  });

  it('requests and installs the Hafs edition independently of word by word when enabled', async () => {
    mockState.api.fetchManifest.mockResolvedValue(ok([entry(key)]));
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.api.fetchManifest.mock.calls[0][0]).toContain('hafs_text');
    expect(install).toHaveBeenCalledTimes(1);
    expect(await mockState.registry.get(key)).toMatchObject({
      kind: 'hafs_text',
      version: 3,
    });
    sync.teardownContentSync();
  });
});
// @ai-end

it('auto-installs the Italian introductions and English fallback only when offered and allowed', async () => {
  const it = 'qf:chapter_infos:155';
  const en = 'qf:chapter_infos:58';
  const sync = load();
  mockState.api.fetchManifest.mockResolvedValue(
    ok([
      {...entry(it), meta: {language: 'italian', attribution: 'Italian'}},
      {...entry(en), meta: {language: 'english', attribution: 'English'}},
      {...entry('qf:chapter_infos:61'), meta: {language: 'urdu'}},
    ]),
  );
  await sync.initContentSync(host);
  expect(
    mockState.api.getDownloadTicket.mock.calls.map(call => call[0]),
  ).toEqual([it, en]);
  sync.teardownContentSync();
});

// @ai-start
it.each([
  ['related verses', 'qf:related_verses'],
  ['shared phrases', 'qf:mutashabihat'],
  ['similar wording', 'qf:similar_wording'],
])('auto-installs %s when the server offers them', async (_what, group) => {
  const key = `${group}:1`;
  const sync = load();
  mockState.api.fetchManifest.mockResolvedValue(
    ok([
      {...entry(key), meta: {attribution: 'Credit'}},
      // Another source is not installed by itself.
      {...entry(`${group}:2`), meta: {attribution: 'Other'}},
    ]),
  );
  await sync.initContentSync(host);
  expect(
    mockState.api.getDownloadTicket.mock.calls.map(call => call[0]),
  ).toEqual([key]);
  sync.teardownContentSync();
});
// @ai-end

describe('chapter edition changes', () => {
  const old = 'qf:chapter_infos:155';
  const next = 'qf:chapter_infos:855';
  const en = 'qf:chapter_infos:58';
  const italian = {
    ...entry(old),
    meta: {language: 'italian', attribution: 'Italian'},
  };
  const english = {
    ...entry(en),
    meta: {language: 'english', attribution: 'English'},
  };
  const replacement = {
    ...entry(next, 'active', 6_000_000),
    meta: {...italian.meta, language: 'it'},
  };

  it('keeps the previous edition readable until a foreground on Wi-Fi installs the new pin', async () => {
    const sync = load();
    mockState.api.fetchManifest
      .mockResolvedValueOnce(ok([italian, english]))
      .mockResolvedValue(ok([replacement, english], false, ['chapter_info']));
    await sync.initContentSync(host);
    mockState.network = 'cellular';
    mockState.now += DAY;
    foreground();
    await settle();
    expect((await mockState.registry.getState()).manifest?.resources).toEqual([
      replacement,
      english,
    ]);
    expect((await mockState.registry.get(old))?.version).toBe(3);
    expect(await mockState.registry.get(next)).toBeNull();
    expect(mockState.notify).not.toHaveBeenCalled();
    mockState.network = 'wifi';
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(2);
    expect((await mockState.registry.get(next))?.version).toBe(3);
    expect(await mockState.registry.get(old)).toBeNull();
    sync.teardownContentSync();
  });

  it('keeps both old editions until both replacements install', async () => {
    const sync = load();
    const newEnglish = {
      ...entry('qf:chapter_infos:858'),
      meta: english.meta,
    };
    mockState.api.fetchManifest
      .mockResolvedValueOnce(ok([italian, english]))
      .mockResolvedValueOnce(ok([replacement, newEnglish]));
    await sync.initContentSync(host);
    mockState.api.getDownloadTicket.mockRejectedValueOnce(new Error('offline'));
    mockState.now += DAY;
    foreground();
    await settle();
    expect((await mockState.registry.get(next))?.version).toBe(0);
    expect((await mockState.registry.get(old))?.version).toBe(3);
    expect((await mockState.registry.get(newEnglish.key))?.version).toBe(3);
    expect((await mockState.registry.get(en))?.version).toBe(3);
    mockState.now += HOUR;
    foreground();
    await settle();
    expect((await mockState.registry.get(next))?.version).toBe(3);
    expect(await mockState.registry.get(old)).toBeNull();
    expect(await mockState.registry.get(en)).toBeNull();
    sync.teardownContentSync();
  });

  it('uses the cache on failed and throttled checks without deleting the old pin on a download failure', async () => {
    const sync = load();
    mockState.api.fetchManifest
      .mockResolvedValueOnce(ok([italian]))
      .mockResolvedValueOnce(ok([replacement], false, ['chapter_info']))
      .mockResolvedValueOnce({status: 'error', reason: 'network'});
    await sync.initContentSync(host);
    mockState.api.getDownloadTicket.mockRejectedValueOnce(new Error('offline'));
    mockState.now += DAY;
    foreground();
    await settle();
    expect((await mockState.registry.get(next))?.version).toBe(0);
    expect((await mockState.registry.get(old))?.version).toBe(3);
    mockState.now += DAY;
    mockState.network = 'cellular';
    foreground();
    await settle();
    expect((await mockState.registry.get(old))?.version).toBe(3);
    mockState.network = 'wifi';
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(3);
    expect((await mockState.registry.get(next))?.version).toBe(3);
    expect(await mockState.registry.get(old)).toBeNull();
    sync.teardownContentSync();
  });

  it.each([{kinds: undefined}, {kinds: ['tafsir']}])(
    'does not purge when chapter support is unknown or missing (%j)',
    async ({kinds}) => {
      const sync = load();
      mockState.api.fetchManifest
        .mockResolvedValueOnce(ok([italian]))
        .mockResolvedValueOnce(ok([], false, kinds));
      await sync.initContentSync(host);
      mockState.now += DAY;
      foreground();
      await settle();
      expect((await mockState.registry.get(old))?.version).toBe(3);
      expect(mockState.notify).not.toHaveBeenCalled();
      sync.teardownContentSync();
    },
  );

  it('purges an absent edition when the server accepted the kind', async () => {
    const sync = load();
    mockState.api.fetchManifest
      .mockResolvedValueOnce(ok([italian]))
      .mockResolvedValueOnce(ok([], false, ['chapter_info']));
    await sync.initContentSync(host);
    mockState.now += DAY;
    foreground();
    await settle();
    expect(await mockState.registry.get(old)).toBeNull();
    expect(mockState.notify).toHaveBeenCalledWith({
      key: old,
      name: 'Surah introduction',
    });
    sync.teardownContentSync();
  });

  it('withdraws a missing language even while a wanted download is pending', async () => {
    const sync = load();
    mockState.api.fetchManifest
      .mockResolvedValueOnce(ok([italian, english]))
      .mockResolvedValueOnce(ok([replacement]));
    await sync.initContentSync(host);
    mockState.network = 'cellular';
    mockState.now += DAY;
    foreground();
    await settle();
    expect(await mockState.registry.get(next)).toBeNull();
    expect((await mockState.registry.get(old))?.version).toBe(3);
    expect(await mockState.registry.get(en)).toBeNull();
    expect(mockState.notify.mock.calls).toEqual([
      [expect.objectContaining({key: en})],
    ]);
    expect(mockState.track).toHaveBeenCalledWith('withdrawn', {
      key: en,
      version: 3,
      reason: 'absent',
    });
    sync.teardownContentSync();
  });

  it('still honors explicit withdrawal during a pin change', async () => {
    const sync = load();
    mockState.api.fetchManifest
      .mockResolvedValueOnce(ok([italian]))
      .mockResolvedValueOnce(
        ok([entry(old, 'withdrawn'), replacement], false, ['chapter_info']),
      );
    await sync.initContentSync(host);
    mockState.network = 'cellular';
    mockState.now += DAY;
    foreground();
    await settle();
    expect(await mockState.registry.get(old)).toBeNull();
    expect(await mockState.registry.get(next)).toBeNull();
    expect(mockState.notify).toHaveBeenCalledWith(
      expect.objectContaining({key: old}),
    );
    sync.teardownContentSync();
  });
});

describe('translations', () => {
  const TRANSLATION_KEY = 'qf:translations:20';

  it('requests the manifest for both kinds, or tafsir only when a fork keeps its provider', async () => {
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.api.fetchManifest.mock.calls[0][0]).toEqual([
      'tafsir',
      'translation',
      'wbw_translation', // @ai
      'wbw_transliteration', // @ai
      'chapter_info',
      'related_verses', // @ai
      'mutashabihat', // @ai
      'similar_wording', // @ai
    ]);
    sync.teardownContentSync();

    mockState.branding.translationProvider = 'fork';
    mockState.registry = createMemoryContentRegistry();
    mockState.api.fetchManifest.mockClear();
    const forked = load();
    expect(forked.isEngineManagingTranslations()).toBe(false);
    await forked.initContentSync(host);
    expect(mockState.api.fetchManifest.mock.calls[0][0]).toEqual([
      'tafsir',
      'wbw_translation', // @ai
      'wbw_transliteration', // @ai
      'chapter_info',
      'related_verses', // @ai
      'mutashabihat', // @ai
      'similar_wording', // @ai
    ]);
  });

  it('never auto-installs an offered translation the reader did not select', async () => {
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry(TRANSLATION_KEY)]),
    );
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.translationInstaller.install).not.toHaveBeenCalled();
    expect(await mockState.registry.get(TRANSLATION_KEY)).toBeNull();
  });

  it('installContent installs a translation key with the translation installer', async () => {
    const sync = load();
    await sync.initContentSync(host);
    await sync.installContent(TRANSLATION_KEY);
    expect(mockState.translationInstaller.install).toHaveBeenCalledWith(
      TRANSLATION_KEY,
      expect.objectContaining({key: TRANSLATION_KEY}),
      undefined,
    );
    expect(await mockState.registry.get(TRANSLATION_KEY)).toMatchObject({
      kind: 'translation',
      version: 3,
    });
  });

  it('removeContent before initContentSync is refused: the installers need the host', async () => {
    const sync = load();
    await expect(sync.removeContent('qf:tafsirs:16')).rejects.toThrow(
      'content_sync_unavailable',
    );
    expect(mockState.installer.remove).not.toHaveBeenCalled();
    expect(await mockState.registry.get('qf:tafsirs:16')).toBeNull();
  });

  it('installContent rejects a translation key when a fork keeps its provider', async () => {
    mockState.branding.translationProvider = 'fork';
    const sync = load();
    await sync.initContentSync(host);
    await expect(sync.installContent(TRANSLATION_KEY)).rejects.toThrow(
      'unsupported_content_key',
    );
  });

  it('removeContent without deps removes a translation with its installer', async () => {
    const sync = load();
    await sync.initContentSync(host);
    sync.teardownContentSync();
    await sync.removeContent(TRANSLATION_KEY);
    expect(mockState.translationInstaller.remove).toHaveBeenCalledWith(
      TRANSLATION_KEY,
    );
    expect(await mockState.registry.get(TRANSLATION_KEY)).toMatchObject({
      kind: 'translation',
      user_removed: true,
    });
  });

  it('getOfferedContent(translation) is null without a manifest or when a fork keeps its provider', async () => {
    expect(await load().getOfferedContent('translation')).toBeNull();
    const cached = ok([entry(TRANSLATION_KEY)]);
    if (cached.status !== 'ok') throw new Error('unreachable');
    await mockState.registry.setState({manifest: cached.manifest});
    mockState.branding.translationProvider = 'fork';
    expect(await load().getOfferedContent('translation')).toBeNull();
  });

  it('getOfferedContent(translation) lists the active translations with meta and bytes', async () => {
    const meta = {name: 'Saheeh International', language: 'english'};
    mockState.api.fetchManifest.mockResolvedValue(
      ok([
        entry(KEY),
        {...entry(TRANSLATION_KEY), meta},
        entry('qf:translations:19', 'withdrawn'),
      ]),
    );
    const sync = load();
    await sync.initContentSync(host);
    expect(await sync.getOfferedContent('translation')).toEqual([
      {key: TRANSLATION_KEY, id: '20', meta, bytes: 1000},
    ]);
  });
});

describe('translations migration (spec 4.7)', () => {
  function meta(identifier: string, englishName: string) {
    return {
      identifier,
      name: englishName,
      englishName,
      language: 'en',
      direction: 'ltr' as const,
      downloadedAt: 1,
      verseCount: 6236,
    };
  }

  it('renames a matched edition before the check, which then replaces it', async () => {
    mockState.translations = [meta('en.pickthall', 'Pickthall')];
    // The settings persist migration already moved the selection.
    mockState.selectedTranslationId = '19';
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry('qf:translations:19')]),
    );
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.translationDb.renameTranslation).toHaveBeenCalledWith(
      'en.pickthall',
      '19',
    );
    // Replaced once by the check; the legacy copy settles the selection.
    expect(
      mockState.api.getDownloadTicket.mock.calls.filter(
        ([key]) => key === 'qf:translations:19',
      ),
    ).toHaveLength(1);
    expect(await mockState.registry.get('qf:translations:19')).toMatchObject({
      legacy: false,
      version: 3,
    });
    expect(mockState.track).not.toHaveBeenCalledWith(
      'failed',
      expect.anything(),
    );
  });

  it('runs once: a later cycle leaves the translations alone', async () => {
    mockState.translations = [meta('en.itani', 'Itani')];
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.removedNotice).toHaveBeenCalledWith(['Itani']);
    expect(
      (await mockState.registry.getState()).translationsMigratedAt,
    ).not.toBeNull();
    mockState.now += DAY;
    foreground();
    await settle();
    expect(mockState.translationDb.deleteTranslation).toHaveBeenCalledTimes(1);
    expect(mockState.removedNotice).toHaveBeenCalledTimes(1);
  });

  it('a fork keeping its provider migrates nothing', async () => {
    mockState.branding.translationProvider = 'fork';
    mockState.translations = [meta('en.pickthall', 'Pickthall')];
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.translationDb.renameTranslation).not.toHaveBeenCalled();
    expect(mockState.translationDb.deleteTranslation).not.toHaveBeenCalled();
    expect(
      (await mockState.registry.getState()).translationsMigratedAt,
    ).toBeNull();
  });

  it('getOfferedTranslations ignores a manifest cached before translations were requested', async () => {
    const cached = ok([entry('qf:translations:20')]);
    if (cached.status !== 'ok') throw new Error('unreachable');
    await mockState.registry.setState({
      manifest: cached.manifest,
      manifestKinds: 'tafsir',
    });
    expect(await load().getOfferedContent('translation')).toBeNull();
    await mockState.registry.setState({manifestKinds: 'tafsir,translation'});
    expect(await load().getOfferedContent('translation')).toEqual([
      {
        key: 'qf:translations:20',
        id: '20',
        meta: undefined,
        bytes: 1000,
      },
    ]);
  });
});

describe('the selected translation installs once', () => {
  const SAHEEH = 'qf:translations:20';

  function offering(...resources: Manifest['resources']): void {
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), ...resources]),
    );
  }

  async function cycleAgain(): Promise<void> {
    mockState.now += DAY;
    foreground();
    await settle();
  }

  it('the saheeh upgrade path ends with QF 20 installed, and no reinstall', async () => {
    // "saheeh" was remapped to "20" by the settings persist migration.
    mockState.selectedTranslationId = '20';
    offering(entry(SAHEEH));
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.translationInstaller.install).toHaveBeenCalledWith(
      SAHEEH,
      expect.anything(),
      undefined,
    );
    expect(await mockState.registry.get(SAHEEH)).toMatchObject({
      version: 3,
      legacy: false,
    });
    await cycleAgain();
    expect(mockState.translationInstaller.install).toHaveBeenCalledTimes(1);
  });

  it('installs a selected QF id from another device that has no copy here', async () => {
    mockState.selectedTranslationId = '131';
    offering(entry('qf:translations:131'));
    await load().initContentSync(host);
    expect(await mockState.registry.get('qf:translations:131')).toMatchObject({
      version: 3,
    });
  });

  it.each([
    ['withdrawn', () => offering(entry(SAHEEH, 'withdrawn'))],
    ['absent', () => offering()],
    [
      'paused',
      () =>
        mockState.api.fetchManifest.mockResolvedValue(
          ok([entry(KEY), entry(SAHEEH)], true),
        ),
    ],
  ])('does not install while the manifest lists it %s', async (_, arrange) => {
    mockState.selectedTranslationId = '20';
    arrange();
    await load().initContentSync(host);
    expect(mockState.translationInstaller.install).not.toHaveBeenCalled();
    expect(await mockState.registry.get(SAHEEH)).toBeNull();
  });

  it('never reinstalls an edition the user removed', async () => {
    offering(entry(SAHEEH));
    const sync = load();
    await sync.initContentSync(host);
    await sync.removeContent(SAHEEH);
    mockState.selectedTranslationId = '20';
    await cycleAgain();
    expect(mockState.translationInstaller.install).not.toHaveBeenCalled();
    expect((await mockState.registry.get(SAHEEH))?.user_removed).toBe(true);
  });

  it('retries a failed install after its backoff, not before', async () => {
    mockState.selectedTranslationId = '20';
    offering(entry(SAHEEH));
    mockState.api.getDownloadTicket.mockRejectedValueOnce(new Error('offline'));
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.translationInstaller.install).not.toHaveBeenCalled();
    // A foreground within the backoff does not try again.
    mockState.now += HOUR / 2;
    foreground();
    await settle();
    const tickets = () =>
      mockState.api.getDownloadTicket.mock.calls.filter(
        ([key]) => key === SAHEEH,
      ).length;
    expect(tickets()).toBe(1);
    await cycleAgain();
    expect(mockState.translationInstaller.install).toHaveBeenCalledTimes(1);
    expect((await mockState.registry.get(SAHEEH))?.version).toBe(3);
  });

  it('installs nothing for the bundled edition', async () => {
    offering(entry(SAHEEH));
    await load().initContentSync(host);
    expect(mockState.translationInstaller.install).not.toHaveBeenCalled();
  });
});

describe('a refused download ticket', () => {
  it('reaches the caller as not offered, distinct from a network failure', async () => {
    const sync = load();
    await sync.initContentSync(host);
    mockState.api.getDownloadTicket.mockRejectedValueOnce(
      new Error('download_ticket_404'),
    );
    const refused = await sync
      .installContent('qf:tafsirs:15')
      .catch((error: unknown) => error);
    expect(isContentNotOffered(refused)).toBe(true);
    mockState.api.getDownloadTicket.mockRejectedValueOnce(new Error('network'));
    const offline = await sync
      .installContent('qf:tafsirs:15')
      .catch((error: unknown) => error);
    expect(isContentNotOffered(offline)).toBe(false);
  });
});

describe('installs in flight', () => {
  it('a user install of the key the auto-install is fetching joins it (one download)', async () => {
    const g = gate();
    mockState.api.getDownloadTicket.mockImplementationOnce(async () => {
      await g.wait;
      return {url: KEY, version: 3, sha256: 's', bytes: 1, expires_at: 'x'};
    });
    const sync = load();
    const init = sync.initContentSync(host);
    await settle();
    const user = sync.installContent(KEY);
    await settle();
    g.open();
    await Promise.all([init, user]);
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(1);
    expect(mockState.installer.install).toHaveBeenCalledTimes(1);
  });

  it('a user install after a failed auto-install downloads and reports errors', async () => {
    mockState.api.getDownloadTicket.mockRejectedValueOnce(new Error('offline'));
    const sync = load();
    await sync.initContentSync(host);
    await expect(sync.installContent(KEY)).resolves.toBeUndefined();
    expect(mockState.api.getDownloadTicket).toHaveBeenCalledTimes(2);
  });
});

describe('unmanaged downloads', () => {
  it('adopts saved rows whose registry write was lost, then purges them on withdrawal', async () => {
    const sync = load();
    await sync.initContentSync(host);
    expect((await mockState.registry.getState()).migratedAt).not.toBeNull();

    // tafaseer.db has tafsir 16, but the registry write never happened.
    mockState.downloaded.mockResolvedValue([
      {identifier: '16', name: 'Tafsir Muyassar'} as never,
    ]);
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry('qf:tafsirs:16', 'withdrawn')]),
    );
    mockState.now += DAY;
    foreground();
    await settle();
    expect(mockState.installer.remove).toHaveBeenCalledWith('qf:tafsirs:16');
    expect(mockState.notify).toHaveBeenCalledWith({
      key: 'qf:tafsirs:16',
      name: 'Tafsir Muyassar',
    });
  });
});

describe('isOnWifi', () => {
  it('maps wifi and ethernet to true, anything else to false', () => {
    const sync = load();
    expect(sync.isOnWifi({type: 'wifi'})).toBe(true);
    expect(sync.isOnWifi({type: 'ethernet'})).toBe(true);
    expect(sync.isOnWifi({type: 'cellular'})).toBe(false);
    expect(sync.isOnWifi({type: 'none'})).toBe(false);
  });
});

// @ai-start
describe('word by word', () => {
  const ENGLISH = 'qf:word_by_word_translations:59';
  const URDU = 'qf:word_by_word_translations:104';
  const TRANSLITERATION = 'qf:word_by_word_transliterations:60';

  it('in word-by-word mode installs the transliteration, never the bundled English', async () => {
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry(ENGLISH), entry(URDU), entry(TRANSLITERATION)]),
    );
    const sync = load();
    await sync.initContentSync(host);
    expect(
      mockState.wbwInstallers.wbw_translation.install,
    ).not.toHaveBeenCalled();
    expect(
      mockState.wbwInstallers.wbw_transliteration.install,
    ).toHaveBeenCalledWith(
      TRANSLITERATION,
      expect.objectContaining({key: TRANSLITERATION}),
      undefined,
    );
    expect(await mockState.registry.get(ENGLISH)).toBeNull();
    expect(await mockState.registry.get(URDU)).toBeNull();
  });

  it('installs an edition chosen on another device on the next cycle', async () => {
    mockState.wbwTranslationId = '104';
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry(ENGLISH), entry(URDU)]),
    );
    const sync = load();
    await sync.initContentSync(host);
    const meanings = mockState.wbwInstallers.wbw_translation;
    expect(meanings.install).toHaveBeenCalledTimes(1);
    expect(meanings.install.mock.calls[0][0]).toBe(URDU);
    expect(
      mockState.wbwInstallers.wbw_transliteration.install,
    ).not.toHaveBeenCalled();
  });

  it('tells the picker about a new manifest, but not about a 304', async () => {
    const sync = load();
    await sync.initContentSync(host);
    expect(mockState.manifestChanged).toHaveBeenCalledTimes(1);
    mockState.api.fetchManifest.mockResolvedValue({status: 'not_modified'});
    mockState.now += DAY;
    foreground();
    await settle();
    expect(mockState.api.fetchManifest).toHaveBeenCalledTimes(2);
    expect(mockState.manifestChanged).toHaveBeenCalledTimes(1);
  });

  it('waits until the reader uses word by word', async () => {
    mockState.wbwInUse = false;
    mockState.wbwTranslationId = '104';
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry(URDU), entry(TRANSLITERATION)]),
    );
    const sync = load();
    await sync.initContentSync(host);
    const meanings = mockState.wbwInstallers.wbw_translation;
    const transliteration = mockState.wbwInstallers.wbw_transliteration;
    expect(meanings.install).not.toHaveBeenCalled();
    expect(transliteration.install).not.toHaveBeenCalled();

    // Word Study opened: installs without waiting for the next foreground.
    mockState.wbwUsed = true;
    mockState.wbwUsedListeners.forEach(listener => listener());
    await settle();
    expect(meanings.install.mock.calls[0][0]).toBe(URDU);
    expect(transliteration.install.mock.calls[0][0]).toBe(TRANSLITERATION);

    sync.teardownContentSync();
    expect(mockState.wbwUsedListeners).toHaveLength(0);
  });

  it('a large edition waits for Wi-Fi', async () => {
    mockState.network = 'cellular';
    mockState.api.fetchManifest.mockResolvedValue(
      ok([
        entry(KEY),
        entry(TRANSLITERATION, 'active', 6_000_000),
        entry(URDU, 'active', 70_000),
      ]),
    );
    mockState.wbwTranslationId = '104';
    const sync = load();
    await sync.initContentSync(host);
    expect(
      mockState.wbwInstallers.wbw_transliteration.install,
    ).not.toHaveBeenCalled();
    expect(
      mockState.wbwInstallers.wbw_translation.install.mock.calls[0][0],
    ).toBe(URDU);

    mockState.network = 'wifi';
    mockState.wbwUsedListeners.forEach(listener => listener());
    await settle();
    expect(
      mockState.wbwInstallers.wbw_transliteration.install.mock.calls[0][0],
    ).toBe(TRANSLITERATION);
  });

  it('installs nothing the manifest does not offer, or when a fork keeps its tafsir', async () => {
    const sync = load();
    await sync.initContentSync(host);
    expect(
      mockState.wbwInstallers.wbw_translation.install,
    ).not.toHaveBeenCalled();
    sync.teardownContentSync();

    mockState.branding.tafsirProvider = 'fork';
    const forked = load();
    expect(forked.isEngineManagingWordByWord()).toBe(false);
    expect(await forked.getOfferedContent('wbw_translation')).toBeNull();
  });

  it('getOfferedContent lists the offered meanings editions', async () => {
    mockState.api.fetchManifest.mockResolvedValue(
      ok([entry(KEY), entry(ENGLISH), entry(URDU), entry(TRANSLITERATION)]),
    );
    const sync = load();
    await sync.initContentSync(host);
    const offered = await sync.getOfferedContent('wbw_translation');
    expect(offered?.map(item => item.id)).toEqual(['59', '104']);
  });
});
// @ai-end
