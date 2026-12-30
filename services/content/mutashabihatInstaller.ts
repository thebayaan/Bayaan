// @ai-generated
import * as SQLite from 'expo-sqlite';
import i18n from '@/i18n';
import {
  withQfSyncTransaction,
  type QfSyncSqliteExecutor,
} from '@/services/sync/qfSyncTransaction';
import type {ContentInstaller} from '@/types/content';
import {keyFor} from './contentKeys';
import {createSqliteContentRegistry} from './contentRegistry';
import {installedKeys} from './installedKeys';
import {parseMutashabihat, type WordRange} from './mutashabihatSnapshot';
import {parseVerseKey} from './qfSnapshot';

/** The one source today; every device installs it by itself. */
export const MUTASHABIHAT_KEY = keyFor('mutashabihat', '1');

// 5 bind values a row at most: 500 a statement, under SQLite's 999 limit.
const BATCH_SIZE = 100;

const registry = createSqliteContentRegistry();
let opening: Promise<SQLite.SQLiteDatabase> | undefined;

async function open(): Promise<SQLite.SQLiteDatabase> {
  const db = await SQLite.openDatabaseAsync('mutashabihat.db');
  try {
    const version = await db.getFirstAsync<{user_version: number}>(
      'PRAGMA user_version',
    );
    if (version?.user_version === 0) {
      await withQfSyncTransaction(db, async txn => {
        await txn.runAsync(`CREATE TABLE IF NOT EXISTS shared_phrases (
          resource_key TEXT NOT NULL, id INTEGER NOT NULL,
          verse_count INTEGER NOT NULL, source TEXT NOT NULL,
          PRIMARY KEY (resource_key, id))`);
        await txn.runAsync(`CREATE TABLE IF NOT EXISTS shared_phrase_verses (
          resource_key TEXT NOT NULL, phrase_id INTEGER NOT NULL,
          surah INTEGER NOT NULL, ayah INTEGER NOT NULL,
          ranges TEXT NOT NULL,
          PRIMARY KEY (resource_key, phrase_id, surah, ayah))`);
        await txn.runAsync(`CREATE INDEX IF NOT EXISTS shared_phrase_verses_verse
          ON shared_phrase_verses (surah, ayah)`);
        await txn.runAsync('PRAGMA user_version = 1');
      });
    }
    return db;
  } catch (error) {
    await db.closeAsync();
    throw error;
  }
}

function database(): Promise<SQLite.SQLiteDatabase> {
  return (opening ??= open().catch(error => {
    opening = undefined;
    throw error;
  }));
}

const listeners = new Set<() => void>();
export function onMutashabihatChange(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/** A phrase of the verse that was asked for. */
export interface VersePhrase {
  key: string;
  /** Where the phrase is in that verse. */
  ranges: WordRange[];
  /** How many verses have the phrase, that verse included. */
  verseCount: number;
  /** The other verses that have it, in the order of the mushaf. */
  verses: {verseKey: string; ranges: WordRange[]}[];
}

export interface SharedPhrases {
  phrases: VersePhrase[];
  /** Who the phrases are from, to credit under them. */
  sources: string[];
}

interface PhraseRow {
  resource_key: string;
  id: number;
  verse_count: number;
  source: string;
}

interface VerseRow {
  resource_key: string;
  phrase_id: number;
  surah: number;
  ayah: number;
  ranges: string;
}

// `?` for each key, to list them in a statement.
function slots(keys: readonly string[]): string {
  return keys.map(() => '?').join(', ');
}

/** Whether the verse (a Hafs key) has an installed phrase to show. */
export async function hasSharedPhrases(verseKey: string): Promise<boolean> {
  const verse = parseVerseKey(verseKey);
  if (!verse) return false;
  const keys = await installedKeys(registry, 'mutashabihat');
  if (!keys.length) return false;
  const row = await (
    await database()
  ).getFirstAsync(
    `SELECT 1 FROM shared_phrase_verses
     WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)}) LIMIT 1`,
    [verse.surah, verse.ayah, ...keys],
  );
  return row !== null;
}

/**
 * The phrases of a verse (a Hafs key) that other verses have word for word,
 * the rarest first, each with those verses.
 */
export async function getSharedPhrases(
  verseKey: string,
): Promise<SharedPhrases> {
  const verse = parseVerseKey(verseKey);
  const keys = verse ? await installedKeys(registry, 'mutashabihat') : [];
  if (!verse || !keys.length) return {phrases: [], sources: []};
  const db = await database();
  const ofVerse = `SELECT resource_key, phrase_id FROM shared_phrase_verses
    WHERE surah = ? AND ayah = ? AND resource_key IN (${slots(keys)})`;
  const params = [verse.surah, verse.ayah, ...keys];
  const rows = await db.getAllAsync<PhraseRow>(
    `SELECT resource_key, id, verse_count, source FROM shared_phrases
     WHERE (resource_key, id) IN (${ofVerse})
     ORDER BY verse_count, resource_key, id`,
    params,
  );
  const verses = await db.getAllAsync<VerseRow>(
    `SELECT resource_key, phrase_id, surah, ayah, ranges
     FROM shared_phrase_verses WHERE (resource_key, phrase_id) IN (${ofVerse})
     ORDER BY surah, ayah`,
    params,
  );
  const phrases = new Map<string, VersePhrase>();
  for (const row of rows) {
    const key = `${row.resource_key}:${row.id}`;
    phrases.set(key, {
      key,
      ranges: [],
      verseCount: row.verse_count,
      verses: [],
    });
  }
  for (const row of verses) {
    const phrase = phrases.get(`${row.resource_key}:${row.phrase_id}`);
    if (!phrase) continue;
    const ranges = JSON.parse(row.ranges) as WordRange[];
    if (row.surah === verse.surah && row.ayah === verse.ayah)
      phrase.ranges = ranges;
    else phrase.verses.push({verseKey: `${row.surah}:${row.ayah}`, ranges});
  }
  return {
    phrases: [...phrases.values()],
    sources: [...new Set(rows.map(row => row.source))],
  };
}

async function insertRows(
  txn: QfSyncSqliteExecutor,
  into: string,
  rows: (string | number)[][],
): Promise<void> {
  for (let i = 0; i < rows.length; i += BATCH_SIZE) {
    const batch = rows.slice(i, i + BATCH_SIZE);
    await txn.runAsync(
      `INSERT INTO ${into} VALUES ${batch
        .map(row => `(${row.map(() => '?').join(', ')})`)
        .join(', ')}`,
      batch.flat(),
    );
  }
}

async function deleteRows(
  txn: QfSyncSqliteExecutor,
  key: string,
): Promise<void> {
  await txn.runAsync('DELETE FROM shared_phrases WHERE resource_key = ?', [
    key,
  ]);
  await txn.runAsync(
    'DELETE FROM shared_phrase_verses WHERE resource_key = ?',
    [key],
  );
}

export const mutashabihatInstaller: ContentInstaller = {
  kind: 'mutashabihat',
  fallbackName: () => i18n.t('sheets:verseActions.sharedPhrases'),
  // A server from before shared phrases lists none: it says nothing about
  // the installed copy.
  async retainIfAbsent(_key, manifest) {
    return !manifest.kinds?.includes('mutashabihat');
  },
  supportsSchemaVersion: version => version === 1,
  async install(key, {snapshot}, meta) {
    if (
      snapshot.resource_group !== 'mutashabihat' ||
      key !== keyFor('mutashabihat', String(snapshot.resource_id))
    )
      throw new Error('mutashabihat_mismatch');
    const source = meta?.attribution?.trim();
    if (!source) throw new Error('invalid_mutashabihat_metadata');
    const phrases = parseMutashabihat(snapshot);
    await withQfSyncTransaction(await database(), async txn => {
      await deleteRows(txn, key);
      await insertRows(
        txn,
        'shared_phrases (resource_key, id, verse_count, source)',
        phrases.map(({id, verses}) => [key, id, verses.length, source]),
      );
      await insertRows(
        txn,
        'shared_phrase_verses (resource_key, phrase_id, surah, ayah, ranges)',
        phrases.flatMap(({id, verses}) =>
          verses.map(({surah, ayah, ranges}) => [
            key,
            id,
            surah,
            ayah,
            JSON.stringify(ranges),
          ]),
        ),
      );
    });
    return {name: i18n.t('sheets:verseActions.sharedPhrases')};
  },
  onInstalled() {
    listeners.forEach(listener => listener());
  },
  async remove(key) {
    await withQfSyncTransaction(await database(), txn => deleteRows(txn, key));
    listeners.forEach(listener => listener());
  },
  async onWithdrawn() {
    // Removal already refreshes the open sheet. There is no user selection.
  },
};
