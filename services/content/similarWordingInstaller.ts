// @ai-generated
import i18n from '@/i18n';
import {withQfSyncTransaction} from '@/services/sync/qfSyncTransaction';
import type {ContentInstaller} from '@/types/content';
import {keyFor} from './contentKeys';
import {createSqliteContentRegistry} from './contentRegistry';
import {contentDatabase, insertRows, slots} from './contentTables';
import {installedKeys} from './installedKeys';
import type {WordRange} from './mutashabihatSnapshot';
import {parseVerseKey} from './qfSnapshot';
import {parseSimilarWording} from './similarWordingSnapshot';

/** The one source today; every device installs it by itself. */
export const SIMILAR_WORDING_KEY = keyFor('similar_wording', '1');

const registry = createSqliteContentRegistry();

// Two rows a pair, one for each verse.
const database = contentDatabase('similar-wording.db', [
  `CREATE TABLE IF NOT EXISTS similar_wording (
    resource_key TEXT NOT NULL, pair_id INTEGER NOT NULL,
    surah INTEGER NOT NULL, ayah INTEGER NOT NULL,
    ranges TEXT NOT NULL, marks TEXT NOT NULL, source TEXT NOT NULL,
    PRIMARY KEY (resource_key, pair_id, surah, ayah))`,
  `CREATE INDEX IF NOT EXISTS similar_wording_verse
    ON similar_wording (surah, ayah)`,
]);

const listeners = new Set<() => void>();
export function onSimilarWordingChange(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/** A verse with almost the same wording as the verse that was asked for. */
export interface SimilarVerse {
  key: string;
  verseKey: string;
  /** The part of it that is alike. */
  ranges: WordRange[];
  /** Positions of the words in that part that differ; can be empty. */
  marks: number[];
}

export interface SimilarWording {
  pairs: SimilarVerse[];
  /** Who the pairs are from, to credit under them. */
  sources: string[];
}

interface PairRow {
  resource_key: string;
  pair_id: number;
  surah: number;
  ayah: number;
  ranges: string;
  marks: string;
  source: string;
}

/** Whether the verse (a Hafs key) is in an installed pair. */
export async function hasSimilarWording(verseKey: string): Promise<boolean> {
  const verse = parseVerseKey(verseKey);
  if (!verse) return false;
  const keys = await installedKeys(registry, 'similar_wording');
  if (!keys.length) return false;
  const row = await (
    await database()
  ).getFirstAsync(
    `SELECT 1 FROM similar_wording
     WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)}) LIMIT 1`,
    [verse.surah, verse.ayah, ...keys],
  );
  return row !== null;
}

/**
 * The verses with almost the same wording as a verse (a Hafs key), in the
 * order of the mushaf.
 */
export async function getSimilarWording(
  verseKey: string,
): Promise<SimilarWording> {
  const verse = parseVerseKey(verseKey);
  const keys = verse ? await installedKeys(registry, 'similar_wording') : [];
  if (!verse || !keys.length) return {pairs: [], sources: []};
  const rows = await (
    await database()
  ).getAllAsync<PairRow>(
    `SELECT resource_key, pair_id, surah, ayah, ranges, marks, source
     FROM similar_wording
     WHERE (resource_key, pair_id) IN (
       SELECT resource_key, pair_id FROM similar_wording
       WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)}))
     AND NOT (surah = ? AND ayah = ?)
     ORDER BY surah, ayah, resource_key, pair_id`,
    [verse.surah, verse.ayah, ...keys, verse.surah, verse.ayah],
  );
  return {
    pairs: rows.map(row => ({
      key: `${row.resource_key}:${row.pair_id}`,
      verseKey: `${row.surah}:${row.ayah}`,
      ranges: JSON.parse(row.ranges) as WordRange[],
      marks: JSON.parse(row.marks) as number[],
    })),
    sources: [...new Set(rows.map(row => row.source))],
  };
}

const DELETE_ROWS = 'DELETE FROM similar_wording WHERE resource_key = ?';

export const similarWordingInstaller: ContentInstaller = {
  kind: 'similar_wording',
  fallbackName: () => i18n.t('sheets:sharedPhrases.similarWording'),
  // A server from before similar wording lists none: it says nothing about
  // the installed copy.
  async retainIfAbsent(_key, manifest) {
    return !manifest.kinds?.includes('similar_wording');
  },
  supportsSchemaVersion: version => version === 1,
  async install(key, {snapshot}, meta) {
    if (
      snapshot.resource_group !== 'similar_wording' ||
      key !== keyFor('similar_wording', String(snapshot.resource_id))
    )
      throw new Error('similar_wording_mismatch');
    const source = meta?.attribution?.trim();
    if (!source) throw new Error('invalid_similar_wording_metadata');
    const pairs = parseSimilarWording(snapshot);
    await withQfSyncTransaction(await database(), async txn => {
      await txn.runAsync(DELETE_ROWS, [key]);
      await insertRows(
        txn,
        'similar_wording (resource_key, pair_id, surah, ayah, ranges, marks, source)',
        pairs.flatMap(({id, verses}) =>
          verses.map(({surah, ayah, ranges, marks}) => [
            key,
            id,
            surah,
            ayah,
            JSON.stringify(ranges),
            JSON.stringify(marks),
            source,
          ]),
        ),
      );
    });
    return {name: i18n.t('sheets:sharedPhrases.similarWording')};
  },
  onInstalled() {
    listeners.forEach(listener => listener());
  },
  async remove(key) {
    await withQfSyncTransaction(await database(), async txn => {
      await txn.runAsync(DELETE_ROWS, [key]);
    });
    listeners.forEach(listener => listener());
  },
  async onWithdrawn() {
    // Removal already refreshes the open sheet. There is no user selection.
  },
};
