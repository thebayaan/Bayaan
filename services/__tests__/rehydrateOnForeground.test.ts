// @ai-generated
// A store whose hydrating read failed must read its key again when the app
// comes back to the foreground, so it can hydrate and save again. And the list
// in services/persistedStores must name every persisted store. It is read as
// text: importing every store would load their native modules.

import fs from 'fs';
import path from 'path';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {AppState, type AppStateStatus} from 'react-native';
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage';
import {
  initForegroundRehydration,
  mergeEdit, // @ai Qariah (TECH_DEBT #192)
  rehydrateUnhydratedStores,
  teardownForegroundRehydration,
  type PersistedStore,
} from '../rehydrateOnForeground';

function fakeStore(hydrated: boolean, rehydrate = jest.fn()): PersistedStore {
  return {persist: {hasHydrated: () => hydrated, rehydrate}};
}

/**
 * Captures the AppState listener that initForegroundRehydration adds. The
 * jest-expo AppState is already a mock, so its calls are cleared here.
 */
function captureAppStateListener() {
  let listener: ((state: AppStateStatus) => void) | undefined;
  const addEventListener = jest
    .spyOn(AppState, 'addEventListener')
    .mockImplementation((_type, handler) => {
      listener = handler;
      return {remove: jest.fn()} as unknown as ReturnType<
        typeof AppState.addEventListener
      >;
    });
  addEventListener.mockClear();
  const emit = (state: AppStateStatus): void => {
    if (!listener) throw new Error('no AppState listener');
    listener(state);
  };
  return {addEventListener, emit};
}

async function settle(): Promise<void> {
  for (let i = 0; i < 5; i++) {
    await new Promise(resolve => setImmediate(resolve));
  }
}

afterEach(() => {
  teardownForegroundRehydration();
  jest.restoreAllMocks();
});

describe('rehydrateUnhydratedStores', () => {
  it('reads again only the stores that have not hydrated', () => {
    const hydrated = fakeStore(true);
    const failed = fakeStore(false);

    rehydrateUnhydratedStores([hydrated, failed]);

    expect(hydrated.persist.rehydrate).not.toHaveBeenCalled();
    expect(failed.persist.rehydrate).toHaveBeenCalledTimes(1);
  });

  it('does not start a second read while one is in flight', async () => {
    let finish!: () => void;
    const rehydrate = jest.fn(
      () => new Promise<void>(resolve => (finish = resolve)),
    );
    const store = fakeStore(false, rehydrate);

    rehydrateUnhydratedStores([store]);
    rehydrateUnhydratedStores([store]);
    expect(rehydrate).toHaveBeenCalledTimes(1);

    finish();
    await settle();
    rehydrateUnhydratedStores([store]);
    expect(rehydrate).toHaveBeenCalledTimes(2);
  });
});

describe('initForegroundRehydration', () => {
  it('reads again when the app comes to the foreground', () => {
    const {emit} = captureAppStateListener();
    const store = fakeStore(false);
    initForegroundRehydration([store]);

    emit('background');
    emit('inactive');
    expect(store.persist.rehydrate).not.toHaveBeenCalled();

    emit('active');
    expect(store.persist.rehydrate).toHaveBeenCalledTimes(1);
  });

  it('adds one listener however often it is called', () => {
    const {addEventListener} = captureAppStateListener();

    initForegroundRehydration([]);
    initForegroundRehydration([]);

    expect(addEventListener).toHaveBeenCalledTimes(1);
  });

  it('lets a store whose read failed hydrate and save again', async () => {
    const key = 'foreground-retry-store';
    const saved = {state: {count: 1}, version: 0};
    await AsyncStorage.setItem(key, JSON.stringify(saved));
    jest.spyOn(console, 'warn').mockImplementation(() => undefined);
    // The store's first read is its hydration.
    jest
      .mocked(AsyncStorage.getItem)
      .mockRejectedValueOnce(new Error('NSCocoaErrorDomain Code=257'));
    const {emit} = captureAppStateListener();

    const useCounter = create<{count: number}>()(
      persist(() => ({count: 0}), {name: key, storage: persistStorage()}),
    );
    await settle();
    expect(useCounter.persist.hasHydrated()).toBe(false);

    useCounter.setState({count: 5});
    await settle();
    expect(await AsyncStorage.getItem(key)).toBe(JSON.stringify(saved));

    initForegroundRehydration([useCounter]);
    emit('active');
    await settle();

    expect(useCounter.persist.hasHydrated()).toBe(true);
    expect(useCounter.getState().count).toBe(1);

    useCounter.setState({count: 2});
    await settle();
    expect(JSON.parse((await AsyncStorage.getItem(key)) as string)).toEqual({
      state: {count: 2},
      version: 0,
    });
  });
});

// @ai-start Qariah (TECH_DEBT #192, issue #911): a recovery keeps the edits
// that the user made while the store was read-only.
describe('a recovered store keeps the edits made while read-only', () => {
  type Prefs = {count: number; name: string; theme: string};
  const saved = {
    state: {count: 1, name: 'saved', theme: 'dark'},
    version: 0,
  };

  async function failedStore(key: string) {
    await AsyncStorage.setItem(key, JSON.stringify(saved));
    jest.spyOn(console, 'warn').mockImplementation(() => undefined);
    jest
      .mocked(AsyncStorage.getItem)
      .mockRejectedValueOnce(new Error('NSCocoaErrorDomain Code=257'));
    const store = create<Prefs>()(
      persist(() => ({count: 0, name: 'default', theme: 'light'}), {
        name: key,
        storage: persistStorage(),
      }),
    );
    // The app starts the retry at boot, while the first read is in flight.
    const listener = captureAppStateListener();
    initForegroundRehydration([store]);
    await settle();
    expect(store.persist.hasHydrated()).toBe(false);
    return {store, ...listener};
  }

  function writesOf(key: string): unknown[] {
    return jest
      .mocked(AsyncStorage.setItem)
      .mock.calls.filter(([name]) => name === key)
      .map(([, value]) => JSON.parse(value as string));
  }

  it('keeps the edited key, takes the saved values of the others, and saves both in one write', async () => {
    const key = 'retry-keeps-edits';
    const {store, emit} = await failedStore(key);

    store.setState({count: 5});
    await settle();
    jest.mocked(AsyncStorage.setItem).mockClear();

    emit('active');
    await settle();

    expect(store.persist.hasHydrated()).toBe(true);
    expect(store.getState()).toEqual({count: 5, name: 'saved', theme: 'dark'});
    expect(writesOf(key)).toEqual([
      {state: {count: 5, name: 'saved', theme: 'dark'}, version: 0},
    ]);
  });

  it('keeps the edits across a second failed read', async () => {
    const key = 'retry-keeps-edits-twice';
    const {store, emit} = await failedStore(key);

    store.setState({name: 'edited'});
    jest
      .mocked(AsyncStorage.getItem)
      .mockRejectedValueOnce(new Error('NSCocoaErrorDomain Code=257'));
    emit('active');
    await settle();
    expect(store.persist.hasHydrated()).toBe(false);

    store.setState({theme: 'sepia'});
    emit('active');
    await settle();

    expect(store.getState()).toEqual({
      count: 1,
      name: 'edited',
      theme: 'sepia',
    });
    expect(JSON.parse((await AsyncStorage.getItem(key)) as string)).toEqual({
      state: {count: 1, name: 'edited', theme: 'sepia'},
      version: 0,
    });
  });

  it('writes nothing more when the user made no edit', async () => {
    const key = 'retry-no-edits';
    const {store, emit} = await failedStore(key);
    jest.mocked(AsyncStorage.setItem).mockClear();

    emit('active');
    await settle();

    expect(store.getState()).toEqual(saved.state);
    expect(writesOf(key)).toEqual([]);
  });

  it('adds a new favorite to the saved ones, and does not replace them', async () => {
    const key = 'retry-keeps-favorites';
    type Favs = {ids: string[]; byId: Record<string, {at: number}>};
    await AsyncStorage.setItem(
      key,
      JSON.stringify({
        state: {ids: ['a', 'b'], byId: {a: {at: 1}, b: {at: 2}}},
        version: 0,
      }),
    );
    jest.spyOn(console, 'warn').mockImplementation(() => undefined);
    jest
      .mocked(AsyncStorage.getItem)
      .mockRejectedValueOnce(new Error('NSCocoaErrorDomain Code=257'));
    const store = create<Favs>()(
      persist((): Favs => ({ids: [], byId: {}}), {
        name: key,
        storage: persistStorage(),
      }),
    );
    const {emit} = captureAppStateListener();
    initForegroundRehydration([store]);
    await settle();

    store.setState(s => ({
      ids: [...s.ids, 'c'],
      byId: {...s.byId, c: {at: 3}},
    }));
    emit('active');
    await settle();

    const want = {
      ids: ['a', 'b', 'c'],
      byId: {a: {at: 1}, b: {at: 2}, c: {at: 3}},
    };
    expect(store.getState()).toEqual(want);
    expect(JSON.parse((await AsyncStorage.getItem(key)) as string)).toEqual({
      state: want,
      version: 0,
    });
  });

  it('does not put back a key that the store does not save', async () => {
    const key = 'retry-skips-live-state';
    type Live = {count: number; downloading: string[]};
    await AsyncStorage.setItem(
      key,
      JSON.stringify({state: {count: 1}, version: 0}),
    );
    jest.spyOn(console, 'warn').mockImplementation(() => undefined);
    jest
      .mocked(AsyncStorage.getItem)
      .mockRejectedValueOnce(new Error('NSCocoaErrorDomain Code=257'));
    const store = create<Live>()(
      persist((): Live => ({count: 0, downloading: []}), {
        name: key,
        storage: persistStorage(),
        partialize: state => ({count: state.count}),
      }),
    );
    const {emit} = captureAppStateListener();
    initForegroundRehydration([store]);
    await settle();

    store.setState({count: 5, downloading: ['x']});
    // The download ends after the retry starts its read.
    emit('active');
    store.setState({downloading: []});
    await settle();

    expect(store.getState()).toEqual({count: 5, downloading: []});
  });

  it('records nothing for a store whose first read resolves', async () => {
    const key = 'first-read-ok';
    await AsyncStorage.setItem(key, JSON.stringify(saved));
    const store = create<Prefs>()(
      persist(() => ({count: 0, name: 'default', theme: 'light'}), {
        name: key,
        storage: persistStorage(),
      }),
    );
    const unsubscribe = jest.fn();
    const realSubscribe = store.subscribe;
    jest.spyOn(store, 'subscribe').mockImplementation(listener => {
      const stop = realSubscribe(listener);
      return () => {
        unsubscribe();
        stop();
      };
    });
    captureAppStateListener();
    initForegroundRehydration([store]);
    expect(store.subscribe).toHaveBeenCalledTimes(1);
    await settle();

    expect(store.persist.hasHydrated()).toBe(true);
    // The tracker stopped when the read resolved.
    expect(unsubscribe).toHaveBeenCalledTimes(1);
    expect(store.getState()).toEqual(saved.state);
  });
});
describe('mergeEdit', () => {
  it('takes the saved value of a key that the user did not change', () => {
    expect(mergeEdit(0, 0, 7)).toBe(7);
  });
  it('takes the user value of a changed scalar', () => {
    expect(mergeEdit('light', 'sepia', 'dark')).toBe('sepia');
  });
  it('applies the added and removed items of a list to the saved list', () => {
    expect(mergeEdit(['x'], ['y'], ['a', 'x', 'b'])).toEqual(['a', 'b', 'y']);
  });
  it('keeps the saved list of objects, so that no item is saved twice', () => {
    const saved = [{surahId: 2, count: 50}];
    expect(mergeEdit([], [{surahId: 2, count: 1}], saved)).toBe(saved);
  });
  it('keeps a saved map entry over one that grew from the defaults', () => {
    expect(mergeEdit({}, {s2: 1, s3: 1}, {s2: 50})).toEqual({s2: 50, s3: 1});
  });
  it('does not add an item twice', () => {
    expect(mergeEdit([], ['a'], ['a', 'b'])).toEqual(['a', 'b']);
  });
  it('applies the added, changed and removed entries of a map', () => {
    expect(mergeEdit({x: 1, y: 1}, {y: 2, z: 3}, {a: 0, x: 1, y: 1})).toEqual({
      a: 0,
      y: 2,
      z: 3,
    });
  });
});
// @ai-end

describe('PERSISTED_STORES', () => {
  const root = path.resolve(__dirname, '../..');
  const skipped = new Set(['node_modules', 'ios', 'android', 'assets']);
  // Persisted, but not retried: a late merge into the player store would
  // replace the queue that plays.
  const notRetried = new Set(['services/player/store/playerStore.ts']);
  // @ai Qariah: the guard module (services/storage) names `persist(` in its
  // comments; it makes no store.
  const notStores = new Set(['services/storage/hydrationGuardedStorage.ts']);

  function sourceFiles(dir: string): string[] {
    return fs.readdirSync(dir, {withFileTypes: true}).flatMap(entry => {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) {
        return entry.name.startsWith('.') ||
          entry.name === '__tests__' ||
          skipped.has(entry.name)
          ? []
          : sourceFiles(full);
      }
      return /\.tsx?$/.test(entry.name) && !/\.test\.tsx?$/.test(entry.name)
        ? [full]
        : [];
    });
  }

  /** Each module that creates a persisted store, relative to the repo root. */
  function persistedModules(): string[] {
    return sourceFiles(root)
      .filter(file => {
        const text = fs.readFileSync(file, 'utf8');
        return (
          /\bpersist\(/.test(text) && text.includes("from 'zustand/middleware'")
        );
      })
      .map(file => path.relative(root, file).split(path.sep).join('/'))
      .filter(file => !notStores.has(file)); // @ai Qariah
  }

  it('imports every module that creates a persisted store', () => {
    const list = fs.readFileSync(
      path.join(__dirname, '../persistedStores.ts'),
      'utf8',
    );
    const persisted = persistedModules();

    expect(persisted.length).toBeGreaterThan(10);
    const missing = persisted.filter(
      file =>
        !notRetried.has(file) &&
        !list.includes(`from '@/${file.replace(/\.tsx?$/, '')}'`),
    );
    expect(missing).toEqual([]);
  });

  it('gives every persisted store the guarded storage', () => {
    const unguarded = persistedModules().filter(
      file =>
        // @ai Qariah: guardedJSONStorage (services/storage) is the Qariah guard.
        !/storage: (persistStorage(<[^>]*>)?\(\)|guardedJSONStorage(<[^>]*>)?\()/.test(
          fs.readFileSync(path.join(root, file), 'utf8'),
        ),
    );
    expect(unguarded).toEqual([]);
  });

  it('leaves the player store out', () => {
    const list = fs.readFileSync(
      path.join(__dirname, '../persistedStores.ts'),
      'utf8',
    );
    expect(list).not.toContain("from '@/services/player/store/playerStore'");
  });
});
