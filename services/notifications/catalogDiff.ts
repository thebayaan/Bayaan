// @ai-generated
// Qariah (Sprint 48, S48.6): which recitations are new since the last catalog
// check.
//
// A snapshot is the set of recitation keys of a catalog (`RecitationKey`). The
// background check compares the keys of the catalog that it just read with the
// last snapshot, and keeps the new snapshot in MMKV.
import {createMMKV, type MMKV} from 'react-native-mmkv';
import type {Reciter, Rewayat, SurahMetadata} from '@/data/reciterData';
import type {KeyValueStorage, RecitationKey} from './types';

const ADDED_AT_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

/** One listed surah of one rewayah of one reciter. */
export interface RecitationEntry {
  key: RecitationKey;
  reciter: Reciter;
  rewayah: Rewayat;
  surah: number;
  /** Set only for a partial recording (`is_full === false` and a `range`). */
  range?: {from: number; to: number};
  /** The `added_at` (`YYYY-MM-DD`, UTC) of the first row, when it is valid. */
  addedAt?: string;
}

/** The key of one recitation (see `RecitationKey`). */
export function recitationKey(
  reciterId: string,
  rewayahId: string,
  surah: number,
  range?: {from: number; to: number},
): RecitationKey {
  return range
    ? `${reciterId}|${rewayahId}|${surah}|${range.from}|${range.to}`
    : `${reciterId}|${rewayahId}|${surah}||`;
}

/**
 * Each recitation of the catalog, in catalog order, each key once.
 *
 * Walks the LISTED surahs of each rewayah (`surah_list`; integers only, each
 * once) and takes the FIRST `surah_metadata` row of each surah for its range,
 * as `scripts/catalog-added-at.mjs` and the ops console do. A row alone (a
 * surah that is not listed) never makes a recitation.
 */
export function listRecitations(
  reciters: readonly Reciter[],
): RecitationEntry[] {
  const out: RecitationEntry[] = [];
  const seen = new Set<RecitationKey>();
  for (const reciter of reciters ?? []) {
    if (!reciter || typeof reciter.id !== 'string') continue;
    for (const rewayah of reciter.rewayat ?? []) {
      if (!rewayah || typeof rewayah.id !== 'string') continue;
      const firstRows = new Map<number, SurahMetadata>();
      for (const row of rewayah.surah_metadata ?? []) {
        if (row && Number.isInteger(row.surah) && !firstRows.has(row.surah)) {
          firstRows.set(row.surah, row);
        }
      }
      for (const surah of rewayah.surah_list ?? []) {
        if (typeof surah !== 'number' || !Number.isInteger(surah)) continue;
        const row = firstRows.get(surah);
        const range =
          row && row.is_full === false && row.range ? row.range : undefined;
        const key = recitationKey(reciter.id, rewayah.id, surah, range);
        if (seen.has(key)) continue;
        seen.add(key);
        out.push({
          key,
          reciter,
          rewayah,
          surah,
          ...(range ? {range: {from: range.from, to: range.to}} : {}),
          ...(typeof row?.added_at === 'string' &&
          ADDED_AT_PATTERN.test(row.added_at)
            ? {addedAt: row.added_at}
            : {}),
        });
      }
    }
  }
  return out;
}

/** The snapshot of a catalog: the key of each recitation. */
export function recitationKeysOf(
  reciters: readonly Reciter[],
): Set<RecitationKey> {
  return new Set(listRecitations(reciters).map(entry => entry.key));
}

export interface CatalogDiff {
  /** The keys of `next` that are not in `prev`, in the order of `next`. */
  newKeys: RecitationKey[];
  /**
   * No usable previous snapshot: the first check after an install or after the
   * upgrade to the first build with notifications. The caller records `next`
   * and announces nothing.
   */
  isFirstCheck: boolean;
}

/**
 * Compares two snapshots. With no previous snapshot, or an empty one, nothing
 * is new: an empty snapshot is not a baseline (a failed catalog load gives
 * one), and a diff against it would announce the whole catalog.
 */
export function diffCatalog(
  prev: ReadonlySet<RecitationKey> | null,
  next: ReadonlySet<RecitationKey>,
): CatalogDiff {
  if (!prev || prev.size === 0) return {newKeys: [], isFirstCheck: true};
  const newKeys: RecitationKey[] = [];
  for (const key of next) {
    if (!prev.has(key)) newKeys.push(key);
  }
  return {newKeys, isFirstCheck: false};
}

// ---------------------------------------------------------------------------
// The snapshot store

export const CATALOG_SNAPSHOT_KEY = 'qariah-notif-catalog-snapshot';
/** The format of the stored value. A value in another format is no snapshot. */
const SNAPSHOT_FORMAT = 1;
const NOTIFICATIONS_MMKV_ID = 'qariah-notifications';

// Lazy and guarded, as in `services/diagnostics/bootSentinel.ts`: a module
// level `createMMKV(...)` can throw at import (the iOS Simulator has no App
// Group container), and this module must never throw into its caller.
let mmkv: MMKV | null | undefined; // undefined = not tried yet; null = failed
function notificationsMMKV(): MMKV | null {
  if (mmkv !== undefined) return mmkv;
  try {
    mmkv = createMMKV({id: NOTIFICATIONS_MMKV_ID});
  } catch {
    mmkv = null;
  }
  return mmkv;
}

/**
 * The MMKV instance of the notification engine (id `qariah-notifications`).
 * Each call is a no-op when MMKV did not open.
 */
export const notificationsStorage: KeyValueStorage = {
  getString: key => notificationsMMKV()?.getString(key),
  set: (key, value) => {
    notificationsMMKV()?.set(key, value);
  },
  remove: key => {
    notificationsMMKV()?.remove(key);
  },
};

export interface CatalogSnapshotStore {
  /** The last snapshot, or `null` when there is none or it cannot be read. */
  load(): Set<RecitationKey> | null;
  /** Keeps `keys`. An empty set is not kept (see `diffCatalog`). */
  save(keys: ReadonlySet<RecitationKey>): void;
  clear(): void;
}

/**
 * A failed read gives `null`, so the check is a first check and announces
 * nothing; a failed write keeps the previous snapshot. Neither throws. (On iOS,
 * MMKV cannot read before the first unlock after a reboot, the same as
 * AsyncStorage: the result is a missed notice, never a wrong one.)
 */
export function createCatalogSnapshotStore(
  storage: KeyValueStorage = notificationsStorage,
): CatalogSnapshotStore {
  return {
    load() {
      let raw: string | undefined;
      try {
        raw = storage.getString(CATALOG_SNAPSHOT_KEY);
      } catch {
        return null;
      }
      if (typeof raw !== 'string') return null;
      try {
        const parsed: unknown = JSON.parse(raw);
        if (
          typeof parsed !== 'object' ||
          parsed === null ||
          (parsed as {v?: unknown}).v !== SNAPSHOT_FORMAT ||
          !Array.isArray((parsed as {keys?: unknown}).keys)
        ) {
          return null;
        }
        const keys = (parsed as {keys: unknown[]}).keys.filter(
          (key): key is string => typeof key === 'string',
        );
        return new Set(keys);
      } catch {
        return null;
      }
    },
    save(keys) {
      if (keys.size === 0) return;
      try {
        storage.set(
          CATALOG_SNAPSHOT_KEY,
          JSON.stringify({v: SNAPSHOT_FORMAT, keys: [...keys]}),
        );
      } catch {
        // Keep the previous snapshot; the next check compares with it.
      }
    },
    clear() {
      try {
        storage.remove(CATALOG_SNAPSHOT_KEY);
      } catch {
        // Nothing to do.
      }
    },
  };
}
