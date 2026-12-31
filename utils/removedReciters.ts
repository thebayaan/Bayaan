// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';
import type {Reciter} from '@/data/reciterData';

/**
 * A reciter taken out of the app for good. The catalog drops it wherever it
 * comes from (the API, the cached copy, the bundled fallback), and anything
 * saved on the device that points at it is removed: favourites, loved tracks,
 * history, play counts, the queue, playlist items and downloaded files (see
 * services/removedReciterSweep).
 *
 * A reciter is matched by its slug, its name and its recitation ids. Its
 * reciter id is not listed: it is read from the cached catalog and from the
 * saved data itself, and kept under REMOVED_IDS_KEY once found.
 */
export interface RemovedReciter {
  slug: string;
  name: string;
  rewayatIds: readonly string[];
}

export const REMOVED_RECITERS: readonly RemovedReciter[] = [
  {
    slug: 'fatih-seferagic',
    name: 'Fatih Seferagic',
    rewayatIds: ['30253aae-29d1-405e-9c5d-8c67d9d2d3b6'],
  },
];

/** Where the reciter ids of removed reciters are kept once found. */
export const REMOVED_IDS_KEY = 'bayaan_removed_reciter_ids';
const CATALOG_KEY = 'bayaan_reciters';

const RECITER_ID_KEYS = ['reciterId', 'reciter_id', 'recitation_id'];
const REWAYAT_ID_KEYS = ['rewayatId', 'rewayat_id', 'rewayah_id'];

type Ids = ReadonlySet<string>;

interface Lookup {
  slugs: Set<string>;
  names: Set<string>;
  rewayatIds: Set<string>;
}

function lookupOf(removed: readonly RemovedReciter[]): Lookup {
  return {
    slugs: new Set(removed.map(r => r.slug)),
    names: new Set(removed.map(r => r.name)),
    rewayatIds: new Set(removed.flatMap(r => r.rewayatIds)),
  };
}

const DEFAULT_LOOKUP = lookupOf(REMOVED_RECITERS);

function isRecord(node: unknown): node is Record<string, unknown> {
  return !!node && typeof node === 'object' && !Array.isArray(node);
}

/** True for a catalog reciter that has been removed from the app. */
export function isRemovedReciter(
  reciter: Pick<Reciter, 'slug' | 'name' | 'rewayat'>,
  removed: readonly RemovedReciter[] = REMOVED_RECITERS,
): boolean {
  const lookup =
    removed === REMOVED_RECITERS ? DEFAULT_LOOKUP : lookupOf(removed);
  if (reciter.slug && lookup.slugs.has(reciter.slug)) return true;
  const rewayat = reciter.rewayat ?? [];
  return (
    rewayat.length > 0 && rewayat.every(rw => lookup.rewayatIds.has(rw.id))
  );
}

/**
 * The catalog without removed reciters, and without any removed recitation
 * that is listed under another reciter. Returns the same array when nothing
 * changes.
 */
export function dropRemovedReciters(
  reciters: Reciter[],
  removed: readonly RemovedReciter[] = REMOVED_RECITERS,
): Reciter[] {
  if (removed.length === 0) return reciters;
  const lookup = lookupOf(removed);
  let changed = false;
  const kept: Reciter[] = [];
  for (const reciter of reciters) {
    if (isRemovedReciter(reciter, removed)) {
      changed = true;
      continue;
    }
    const rewayat = reciter.rewayat ?? [];
    const keptRewayat = rewayat.filter(rw => !lookup.rewayatIds.has(rw.id));
    if (keptRewayat.length !== rewayat.length) {
      changed = true;
      kept.push({...reciter, rewayat: keptRewayat});
    } else {
      kept.push(reciter);
    }
  }
  return changed ? kept : reciters;
}

/**
 * Adds to `into` the reciter id of every removed reciter that `node` shows:
 * a reciter with a removed slug, a recitation with a removed id and its
 * reciter id, or a saved track with a removed recitation id.
 */
export function collectRemovedReciterIds(
  node: unknown,
  into: Set<string>,
  removed: readonly RemovedReciter[] = REMOVED_RECITERS,
): Set<string> {
  const lookup = lookupOf(removed);
  const visit = (value: unknown): void => {
    if (Array.isArray(value)) {
      value.forEach(visit);
      return;
    }
    if (!isRecord(value)) return;
    if (typeof value.id === 'string') {
      const slug = value.slug;
      if (typeof slug === 'string' && lookup.slugs.has(slug))
        into.add(value.id);
    }
    const rewayatId = REWAYAT_ID_KEYS.map(k => value[k]).find(
      v => typeof v === 'string',
    );
    const ownRewayat =
      typeof value.id === 'string' && lookup.rewayatIds.has(value.id);
    if (
      (typeof rewayatId === 'string' && lookup.rewayatIds.has(rewayatId)) ||
      ownRewayat
    ) {
      for (const key of RECITER_ID_KEYS) {
        const id = value[key];
        if (typeof id === 'string' && id.length > 0) into.add(id);
      }
    }
    Object.values(value).forEach(visit);
  };
  visit(node);
  return into;
}

function makeMatchers(ids: Ids, lookup: Lookup) {
  const isRemovedRef = (text: string): boolean => {
    if (ids.has(text) || lookup.rewayatIds.has(text)) return true;
    if (lookup.slugs.has(text) || lookup.names.has(text)) return true;
    for (const id of ids) {
      if (text.startsWith(`${id}-`) || text.startsWith(`${id}:`)) return true;
    }
    for (const rid of lookup.rewayatIds) {
      if (text.endsWith(`:${rid}`) || text.endsWith(`-${rid}`)) return true;
    }
    return false;
  };

  const refersToRemoved = (node: unknown): boolean => {
    if (typeof node === 'string') return isRemovedRef(node);
    if (!isRecord(node)) return false;
    if (typeof node.slug === 'string' && lookup.slugs.has(node.slug))
      return true;
    if (typeof node.id === 'string' && ids.has(node.id)) return true;
    for (const key of RECITER_ID_KEYS) {
      const v = node[key];
      if (typeof v === 'string' && ids.has(v)) return true;
    }
    for (const key of REWAYAT_ID_KEYS) {
      const v = node[key];
      if (typeof v === 'string' && lookup.rewayatIds.has(v)) return true;
    }
    return isRecord(node.reciter) && refersToRemoved(node.reciter);
  };

  return {isRemovedRef, refersToRemoved};
}

/**
 * Removes every reference to a removed reciter inside a saved value: list
 * items and object entries that are, or point at, the reciter (its id, slug,
 * name or recitation ids, and ids built from them such as
 * "<id>:<surah>" or "<id>:<surah>:<rewayat>"), wherever they are nested.
 * An object entry is dropped whole, so a store falls back to its default for
 * it. Returns the same value when nothing changes.
 */
export function pruneRemovedReciterRefs<T>(
  value: T,
  ids: Ids,
  removed: readonly RemovedReciter[] = REMOVED_RECITERS,
): T {
  const {isRemovedRef, refersToRemoved} = makeMatchers(ids, lookupOf(removed));

  const walk = (node: unknown): unknown => {
    if (Array.isArray(node)) {
      let changed = false;
      const kept: unknown[] = [];
      for (const item of node) {
        if (refersToRemoved(item)) {
          changed = true;
          continue;
        }
        const next = walk(item);
        if (next !== item) changed = true;
        kept.push(next);
      }
      return changed ? kept : node;
    }
    if (isRecord(node)) {
      let changed = false;
      const next: Record<string, unknown> = {};
      for (const [key, child] of Object.entries(node)) {
        if (isRemovedRef(key) || refersToRemoved(child)) {
          changed = true;
          continue;
        }
        const nextChild = walk(child);
        if (nextChild !== child) changed = true;
        next[key] = nextChild;
      }
      return changed ? next : node;
    }
    return node;
  };

  return walk(value) as T;
}

/**
 * `pruneRemovedReciterRefs` for a stored JSON string. Returns the same string
 * when it mentions no removed reciter or is not JSON.
 */
export function pruneRemovedReciterJson(
  text: string,
  ids: Ids,
  removed: readonly RemovedReciter[] = REMOVED_RECITERS,
): string {
  const lookup = lookupOf(removed);
  const needles = [
    ...ids,
    ...lookup.rewayatIds,
    ...[...lookup.slugs].map(s => `"${s}"`),
    ...[...lookup.names].map(n => `"${n}"`),
  ];
  if (!needles.some(n => text.includes(n))) return text;
  try {
    const parsed: unknown = JSON.parse(text);
    const next = pruneRemovedReciterRefs(parsed, ids, removed);
    return next === parsed ? text : JSON.stringify(next);
  } catch {
    return text;
  }
}

let idsPromise: Promise<ReadonlySet<string>> | null = null;

/**
 * The reciter ids of removed reciters: the ones kept from an earlier launch,
 * and any the cached catalog still shows. Read once per launch.
 */
export function loadRemovedReciterIds(): Promise<ReadonlySet<string>> {
  if (REMOVED_RECITERS.length === 0) return Promise.resolve(new Set());
  if (!idsPromise) {
    idsPromise = (async () => {
      const ids = new Set<string>();
      const saved = await AsyncStorage.getItem(REMOVED_IDS_KEY);
      if (saved) {
        const list: unknown = JSON.parse(saved);
        if (Array.isArray(list)) {
          for (const id of list) if (typeof id === 'string') ids.add(id);
        }
      }
      const before = ids.size;
      const catalog = await AsyncStorage.getItem(CATALOG_KEY);
      if (catalog) {
        try {
          collectRemovedReciterIds(JSON.parse(catalog), ids);
        } catch {
          // A cache that is not JSON shows nothing.
        }
      }
      if (ids.size > before) await saveRemovedReciterIds(ids);
      return ids;
    })().catch(error => {
      idsPromise = null;
      console.warn('[removedReciters] could not read removed ids:', error);
      return new Set<string>();
    });
  }
  return idsPromise;
}

/** Keeps the ids found, so they are known after the catalog drops them. */
export async function saveRemovedReciterIds(ids: Ids): Promise<void> {
  await AsyncStorage.setItem(REMOVED_IDS_KEY, JSON.stringify([...ids]));
  idsPromise = Promise.resolve(new Set(ids));
}

/** For tests: forget the ids read this launch. */
export function resetRemovedReciterIdsForTests(): void {
  idsPromise = null;
}
