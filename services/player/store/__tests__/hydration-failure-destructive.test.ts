/**
 * Regression guard for GitHub #329 / Sentry QARIAHV2-20 — a FAILED hydrating
 * read must never lead to the store's defaults being written over the user's
 * real data.
 *
 * `favoriteRecitersStore` is the store under test because it is one of the two
 * landing sites for the v1 -> v2 migration (the other is `lovedStore`), so a
 * silent overwrite here destroys data the migration just successfully restored.
 * The guard itself is shared by all 16 persisted stores
 * (`services/storage/hydrationGuardedStorage.ts`), so this covers the class.
 *
 * Before the fix, "overwrites seeded data after a failed read" FAILED: zustand's
 * persist middleware calls `setItem()` on every `set()` with no hydration check,
 * and a rejected read leaves the store at its defaults.
 *
 * The fresh-install case is tested alongside deliberately: gating writes on a
 * successful read would be far worse than the bug it fixes if it also blocked
 * first-run persistence. `AsyncStorage.getItem` RESOLVES with `null` for an
 * absent key, so that path must stay fully writable.
 *
 * @ai Authored with AI assistance.
 */

import type {Reciter} from '@/data/reciterData';

const STORAGE_KEY = 'player-favorite-reciters-storage';

/**
 * The exact iOS data-protection failure seen in production (QARIAHV2-20).
 * `mock`-prefixed so jest permits the module factory below to reference it.
 */
const mockReadError = Object.assign(
  new Error(
    'Failed to read storage file.Error Domain=NSCocoaErrorDomain Code=257 ' +
      '"The file “manifest.json” couldn’t be opened because you don’t have ' +
      'permission to view it."',
  ),
  {code: '257', domain: 'NSCocoaErrorDomain'},
);

// `mock`-prefixed names: jest hoists `jest.mock()` above the file body and only
// permits a factory to close over out-of-scope bindings named this way. Safe
// here because nothing requires the mocked module until `loadStore()` runs.
let mockDisk: Record<string, string> = {};
let mockFailReads = false;

jest.mock('@react-native-async-storage/async-storage', () => ({
  __esModule: true,
  default: {
    getItem: jest.fn(async (key: string) => {
      if (mockFailReads) throw mockReadError;
      return Object.prototype.hasOwnProperty.call(mockDisk, key)
        ? mockDisk[key]
        : null;
    }),
    setItem: jest.fn(async (key: string, value: string) => {
      mockDisk[key] = value;
    }),
    removeItem: jest.fn(async (key: string) => {
      delete mockDisk[key];
    }),
  },
}));

// The favourites store fires an auth-gated QF sync side-effect; irrelevant here
// and it would drag the user-state SQLite layer into the test.
jest.mock('@/services/userState', () => ({
  enqueueFavoritesSync: jest.fn(),
  enqueueReadingSessionSync: jest.fn(),
  enqueuePreferenceSync: jest.fn(),
}));

jest.mock('@sentry/react-native', () => ({
  captureMessage: jest.fn(),
  addBreadcrumb: jest.fn(),
}));

function seedDisk(ids: string[]): void {
  mockDisk[STORAGE_KEY] = JSON.stringify({
    state: {
      favoriteReciterIds: ids,
      favoriteReciters: Object.fromEntries(
        ids.map(id => [id, {id, name: id, favoritedAt: 1}]),
      ),
    },
    version: 0,
  });
}

function persistedIds(): string[] {
  const raw = mockDisk[STORAGE_KEY];
  if (!raw) return [];
  return JSON.parse(raw).state.favoriteReciterIds;
}

/** Fresh module registry per test — persist hydrates once, at module load. */
function loadStore() {
  let store: typeof import('../favoriteRecitersStore').useFavoriteRecitersStore;
  jest.isolateModules(() => {
    store = require('../favoriteRecitersStore').useFavoriteRecitersStore;
  });
  // @ts-expect-error assigned synchronously inside isolateModules
  return store;
}

/** Let the hydration promise chain (and any queued write) settle. */
async function settle(): Promise<void> {
  for (let i = 0; i < 5; i++) {
    await new Promise(resolve => setImmediate(resolve));
  }
}

const gamma = {id: 'reciter-gamma', name: 'Gamma'} as unknown as Reciter;

describe('persisted store hydration failure', () => {
  let warnSpy: jest.SpyInstance;

  beforeEach(() => {
    mockDisk = {};
    mockFailReads = false;
    // The guard warns in __DEV__ on every suppressed write; silence it here and
    // assert on it instead of letting it flood the runner output.
    warnSpy = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  });

  afterEach(() => {
    warnSpy.mockRestore();
  });

  it('does not overwrite stored favourites when the hydrating read fails', async () => {
    seedDisk(['reciter-alpha', 'reciter-beta']);
    mockFailReads = true;

    const useFavoriteRecitersStore = loadStore();
    await settle();

    // The read failed, so the store is sitting at its defaults and zustand
    // knows it never hydrated. This is the destructive precondition.
    expect(useFavoriteRecitersStore.getState().favoriteReciterIds).toEqual([]);
    expect(useFavoriteRecitersStore.persist.hasHydrated()).toBe(false);

    // One ordinary write — the kind any tap on a heart icon produces.
    useFavoriteRecitersStore.getState().addFavoriteReciter(gamma);
    await settle();

    // THE ASSERTION: alpha and beta must survive. Before the fix this read
    // ['reciter-gamma'] — the user's favourites permanently gone, with no
    // crash and no user-visible error.
    expect(persistedIds()).toEqual(['reciter-alpha', 'reciter-beta']);
    expect(warnSpy).toHaveBeenCalledWith(
      expect.stringContaining('refusing to write before a successful read'),
    );
  });

  it('still persists on a fresh install, where the read resolves with null', async () => {
    // No seed: an absent key RESOLVES with null. That is a SUCCESSFUL read and
    // must not be confused with a failure, or first-run users would never be
    // able to save anything.
    const useFavoriteRecitersStore = loadStore();
    await settle();

    expect(useFavoriteRecitersStore.persist.hasHydrated()).toBe(true);

    useFavoriteRecitersStore.getState().addFavoriteReciter(gamma);
    await settle();

    expect(persistedIds()).toEqual(['reciter-gamma']);
    expect(warnSpy).not.toHaveBeenCalled();
  });

  it('restores and appends normally when the read succeeds', async () => {
    seedDisk(['reciter-alpha', 'reciter-beta']);

    const useFavoriteRecitersStore = loadStore();
    await settle();

    expect(useFavoriteRecitersStore.getState().favoriteReciterIds).toEqual([
      'reciter-alpha',
      'reciter-beta',
    ]);

    useFavoriteRecitersStore.getState().addFavoriteReciter(gamma);
    await settle();

    expect(persistedIds()).toEqual([
      'reciter-alpha',
      'reciter-beta',
      'reciter-gamma',
    ]);
  });

  it('still self-heals a corrupt blob — an unparseable value is not an unreadable one', async () => {
    // The guard sits beneath the JSON layer on purpose. A read that RESOLVES
    // with garbage opened the gate; the stored value is already lost, and
    // overwriting it is the only recovery. If this ever starts failing, the
    // guard has been lifted above `createJSONStorage` and one corrupt blob now
    // locks its store read-only on every launch, forever.
    mockDisk[STORAGE_KEY] = '{not json';

    const useFavoriteRecitersStore = loadStore();
    await settle();

    expect(useFavoriteRecitersStore.persist.hasHydrated()).toBe(false);

    useFavoriteRecitersStore.getState().addFavoriteReciter(gamma);
    await settle();

    expect(persistedIds()).toEqual(['reciter-gamma']);
  });

  it('keeps refusing writes for the rest of the process after a failed read', async () => {
    // A recovered read is out of scope for this fix (see #329) — what matters
    // is that the refusal does not lapse and let a later write through.
    seedDisk(['reciter-alpha']);
    mockFailReads = true;

    const useFavoriteRecitersStore = loadStore();
    await settle();

    mockFailReads = false; // storage becomes readable again mid-process
    useFavoriteRecitersStore.getState().addFavoriteReciter(gamma);
    await settle();

    expect(persistedIds()).toEqual(['reciter-alpha']);
  });
});
