// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';
import {localAggregationStore} from '@/services/analytics/LocalAggregationStore';
import {databaseService} from '@/services/database/DatabaseService';
import {removeDownload} from '@/services/downloadService';
import {PERSISTED_STORES} from '@/services/persistedStores';
import type {DownloadedSurah} from '@/services/player/store/downloadStore';
import {uploadsDatabaseService} from '@/services/uploads/UploadsDatabaseService';
import {
  REMOVED_IDS_KEY,
  REMOVED_RECITERS,
  collectRemovedReciterIds,
  loadRemovedReciterIds,
  pruneRemovedReciterJson,
  saveRemovedReciterIds,
} from '@/utils/removedReciters';

// Records which removals have already been applied, so the sweep runs once
// per change to REMOVED_RECITERS and to the ids found for them.
const APPLIED_KEY = 'bayaan_reciter_removals_applied';
const DOWNLOADS_KEY = 'downloads-store';

// The catalog cache is filtered when it loads (dataService), not rewritten.
const SKIPPED_KEYS = new Set([
  APPLIED_KEY,
  REMOVED_IDS_KEY,
  'bayaan_reciters',
  'bayaan_reciter_servers',
]);

function downloadsIn(value: string | null): DownloadedSurah[] {
  if (!value) return [];
  try {
    const parsed = JSON.parse(value) as {state?: {downloads?: unknown}};
    const list = parsed?.state?.downloads;
    return Array.isArray(list) ? (list as DownloadedSurah[]) : [];
  } catch {
    return [];
  }
}

/**
 * Takes everything saved on the device off removed reciters (see
 * utils/removedReciters): deletes their downloaded files, drops them from
 * every AsyncStorage value (favourites, loved tracks, history, play counts,
 * the queue, download records), deletes their playlist items, untags uploads
 * and drops their listening time. Then the persisted stores read their keys
 * again, so the running app stops showing them too.
 */
export async function applyReciterRemovalsToSavedData(): Promise<void> {
  if (REMOVED_RECITERS.length === 0) return;

  const keys = (await AsyncStorage.getAllKeys()).filter(
    key => !SKIPPED_KEYS.has(key),
  );
  const entries = await AsyncStorage.multiGet(keys);

  // Reciter ids come from the cached catalog and from the saved data itself
  // (a favourite keeps the reciter's slug, a download its recitation id).
  const ids = new Set(await loadRemovedReciterIds());
  for (const [, value] of entries) {
    if (value === null) continue;
    try {
      collectRemovedReciterIds(JSON.parse(value), ids);
    } catch {
      // Not JSON: nothing to read.
    }
  }
  if (ids.size > 0) await saveRemovedReciterIds(ids);

  const rewayatIds = REMOVED_RECITERS.flatMap(r => r.rewayatIds);
  const signature = [
    ...REMOVED_RECITERS.map(r => r.slug),
    ...[...ids].sort(),
  ].join(',');
  if ((await AsyncStorage.getItem(APPLIED_KEY)) === signature) return;

  // Files first, while the download records still say where they are.
  const rawDownloads = entries.find(([key]) => key === DOWNLOADS_KEY)?.[1];
  const rids = new Set(rewayatIds);
  const doomed = downloadsIn(rawDownloads ?? null).filter(
    d => ids.has(d.reciterId) || rids.has(d.rewayatId),
  );
  for (const download of doomed) {
    try {
      await removeDownload(download);
    } catch (error) {
      console.warn('[removedReciterSweep] could not delete a download:', error);
    }
  }

  const changed: [string, string][] = [];
  for (const [key, value] of entries) {
    if (value === null) continue;
    const next = pruneRemovedReciterJson(value, ids);
    if (next !== value) changed.push([key, next]);
  }
  if (changed.length > 0) await AsyncStorage.multiSet(changed);

  await databaseService.deleteReciterItems([...ids], rewayatIds);
  await uploadsDatabaseService.initialize();
  await uploadsDatabaseService.clearReciterTag([...ids]);
  localAggregationStore.removeReciterIds([...ids]);

  if (changed.length > 0) {
    for (const store of PERSISTED_STORES) {
      try {
        await store.persist.rehydrate();
      } catch (error) {
        console.warn('[removedReciterSweep] rehydrate failed:', error);
      }
    }
  }

  await AsyncStorage.setItem(APPLIED_KEY, signature);
}
