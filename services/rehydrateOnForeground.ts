// @ai-generated
/**
 * Retries a failed store hydration each time the app comes back to the
 * foreground.
 *
 * utils/storage lets `persist` write a key only after a read of it resolved.
 * When the read rejects (iOS file protection before the first unlock, a full
 * disk), the store keeps its defaults and does not save. The cause often goes
 * away, so on each foreground every store that has not hydrated reads its key
 * again. When that read resolves, the saved state merges in and the store
 * saves again. The stores come from services/persistedStores.
 */
import {AppState, type AppStateStatus} from 'react-native';

/** The part of a store's `persist` API that the retry uses. */
export interface PersistedStore {
  persist: {
    hasHydrated: () => boolean;
    rehydrate: () => Promise<void> | void;
    // @ai-start Qariah (TECH_DEBT #192): keep the edits made while read-only.
    onFinishHydration?(listener: (state: unknown) => void): () => void;
    getOptions?(): {partialize?: (state: never) => unknown};
    // @ai-end
  };
  // @ai-start Qariah (TECH_DEBT #192): the zustand store API that the edit
  // tracker uses. Method syntax, so each typed store fits.
  getState?(): object;
  setState?(partial: never): void;
  subscribe?(listener: (state: unknown, prev: unknown) => void): () => void;
  // @ai-end
}

// @ai-start Qariah (TECH_DEBT #192): keep the edits made while read-only.
//
// When a read fails, the store keeps working in memory. A later read that
// resolves merges the saved state over memory, and an edit that the user made
// meanwhile (a new favorite, say) was lost. So, from the start of the retry
// until a read resolves, each top-level key that changes is recorded. Before a
// retry reads, the tracker takes the in-session values of those keys; after the
// read resolves, it sets them again, so that they win over the saved values
// and the next write saves them. A change made while the retry read is in
// flight (a few milliseconds) is not recorded, because the merge of the read
// changes the same state.
//
// A list or a map is not taken whole: the in-session value grew from the
// defaults, so it would replace ten saved favorites with the one added. For
// those, mergeEdit() applies only the user's changes to the saved value.
interface EditTracker {
  /** The state when the tracking started: the defaults, or the last read. */
  base: StateRecord;
  keys: Set<string>;
  reading: boolean;
  stop: () => void;
}

const trackers = new Map<PersistedStore, EditTracker>();

type StateRecord = Record<string, unknown>;

function isRecord(value: unknown): value is StateRecord {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function sameValue(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch {
    return false;
  }
}

/**
 * The value of one key after a recovery: the user's change (from `base` to
 * `mine`) applied to the saved value (`saved`). Exported for test.
 *
 * - A scalar takes the user's value.
 * - A list of strings or numbers (ids) takes the user's added and removed
 *   items. A list of objects keeps the saved value: with no identity for an
 *   item, a merge can save a duplicate (two play counts for one surah).
 * - A map takes the user's removed entries, the entries that the saved map
 *   does not have, and the changes to entries that existed before. An entry
 *   that the user added and the saved map also has keeps the saved value: the
 *   in-session value grew from the defaults (one play, not fifty).
 */
export function mergeEdit(
  base: unknown,
  mine: unknown,
  saved: unknown,
): unknown {
  if (sameValue(mine, base)) return saved;
  if (Array.isArray(base) && Array.isArray(mine) && Array.isArray(saved)) {
    const isId = (item: unknown) =>
      typeof item === 'string' || typeof item === 'number';
    if (![...base, ...mine, ...saved].every(isId)) return saved;
    const removed = base.filter(item => !mine.includes(item));
    const added = mine.filter(item => !base.includes(item));
    return [
      ...saved.filter(item => !removed.includes(item)),
      ...added.filter(item => !saved.includes(item)),
    ];
  }
  if (isRecord(base) && isRecord(mine) && isRecord(saved)) {
    const out: StateRecord = {...saved};
    for (const key of new Set([...Object.keys(base), ...Object.keys(mine)])) {
      if (sameValue(mine[key], base[key])) continue;
      if (!(key in mine)) delete out[key];
      else if (key in base || !(key in saved)) out[key] = mine[key];
    }
    return out;
  }
  return mine;
}

function trackEdits(store: PersistedStore): void {
  const {subscribe, getState, setState} = store;
  const onFinish = store.persist.onFinishHydration;
  if (
    trackers.has(store) ||
    store.persist.hasHydrated() ||
    !subscribe ||
    !getState ||
    !setState ||
    !onFinish
  ) {
    return;
  }
  const tracker: EditTracker = {
    base: {...(getState.call(store) as StateRecord)},
    keys: new Set(),
    reading: false,
    stop: () => undefined,
  };
  const stopEdits = subscribe.call(store, ((
    state: StateRecord,
    prev: StateRecord,
  ) => {
    if (tracker.reading) return;
    for (const key of Object.keys(state)) {
      if (state[key] !== prev[key]) tracker.keys.add(key);
    }
  }) as never);
  // A read that resolves ends the tracking; a retry takes its values first.
  const stopFinish = onFinish.call(store.persist, (() =>
    tracker.stop()) as never);
  tracker.stop = () => {
    stopEdits();
    stopFinish();
    trackers.delete(store);
  };
  trackers.set(store, tracker);
}

/**
 * The user's edits, taken before a retry reads: a function that, after the
 * read resolves, gives the state to set. Null when there is no edit.
 */
function takeEdits(store: PersistedStore): (() => StateRecord) | null {
  const tracker = trackers.get(store);
  const {getState} = store;
  if (!tracker || !getState || tracker.keys.size === 0) return null;
  const before = getState.call(store) as StateRecord;
  // Only the keys that the store saves: a key that `partialize` leaves out
  // (a download in flight, a sync status) is live state, not an edit.
  const partialize = store.persist.getOptions?.().partialize;
  const savedShape = partialize
    ? (partialize.call(null, before as never) as StateRecord)
    : before;
  const keys = [...tracker.keys].filter(
    key => isRecord(savedShape) && key in savedShape,
  );
  if (keys.length === 0) return null;
  const {base} = tracker;
  return () => {
    const saved = getState.call(store) as StateRecord;
    const next: StateRecord = {};
    for (const key of keys) {
      next[key] = mergeEdit(base[key], before[key], saved[key]);
    }
    return next;
  };
}
// @ai-end

// Stores with a retry in flight, so a quick second foreground does not start
// another read of the same key.
const rehydrating = new Set<PersistedStore>();

/** Reads the key again for each store that has not hydrated. */
export function rehydrateUnhydratedStores(
  stores: readonly PersistedStore[],
): void {
  for (const store of stores) {
    if (store.persist.hasHydrated() || rehydrating.has(store)) {
      continue;
    }
    rehydrating.add(store);
    // @ai-start Qariah (TECH_DEBT #192)
    trackEdits(store);
    const edits = takeEdits(store);
    const tracker = trackers.get(store);
    if (tracker) tracker.reading = true;
    const done = () => {
      rehydrating.delete(store);
      if (store.persist.hasHydrated()) {
        // The read resolved: the user's edits win over the saved values, and
        // this set saves them.
        trackers.get(store)?.stop();
        if (edits && store.setState) store.setState(edits() as never);
      } else if (tracker) {
        tracker.reading = false;
      }
    };
    // @ai-end
    // persist catches a failed read itself; `done` runs either way.
    Promise.resolve(store.persist.rehydrate()).then(done, done);
  }
}

let stateSubscription: {remove: () => void} | null = null;

/**
 * Retries a failed hydration of these stores each time the app comes back to
 * the foreground. A second call does nothing until the teardown.
 */
export function initForegroundRehydration(
  stores: readonly PersistedStore[],
): void {
  if (stateSubscription) {
    return;
  }
  // @ai Qariah (TECH_DEBT #192): record the edits of each store that has not
  // hydrated yet. A read that resolves ends the tracking.
  stores.forEach(trackEdits);
  stateSubscription = AppState.addEventListener(
    'change',
    (state: AppStateStatus) => {
      if (state === 'active') {
        rehydrateUnhydratedStores(stores);
      }
    },
  );
}

export function teardownForegroundRehydration(): void {
  stateSubscription?.remove();
  stateSubscription = null;
  rehydrating.clear();
  // @ai Qariah (TECH_DEBT #192)
  [...trackers.values()].forEach(tracker => tracker.stop());
}
