// @ai-generated
import * as SQLite from 'expo-sqlite';
import {withQfSyncTransaction} from '@/services/sync/qfSyncTransaction';
import type {WbwWordText} from '@/services/content/wbwSnapshot';

// A synced word-by-word edition, keyed by its content key
// (qf:word_by_word_translations:59).
export interface WbwEdition {
  key: string;
  name: string;
  language: string;
  direction: string;
  wordCount: number;
}

interface EditionRow {
  edition_key: string;
  name: string;
  language: string;
  direction: string;
  word_count: number;
}

// 4 bind values a row: 800 a statement, under SQLite's default 999 limit.
const BATCH_SIZE = 200;

/**
 * The schema version (PRAGMA user_version). A change to the tables bumps it
 * and adds a step to migrate(), which runs each missing step in order, so an
 * installed edition survives an app update (the content registry, not this
 * file, records it as installed, and would not download it again).
 */
const SCHEMA_VERSION = 1;

async function migrate(db: SQLite.SQLiteDatabase): Promise<void> {
  const row = await db.getFirstAsync<{user_version: number}>(
    'PRAGMA user_version',
  );
  const version = row?.user_version ?? 0;
  if (version >= SCHEMA_VERSION) return;
  await withQfSyncTransaction(db, async txn => {
    if (version < 1) {
      await txn.runAsync(`
        CREATE TABLE IF NOT EXISTS wbw_synced_editions (
          edition_key TEXT PRIMARY KEY NOT NULL,
          name TEXT NOT NULL,
          language TEXT NOT NULL,
          direction TEXT NOT NULL DEFAULT 'ltr',
          word_count INTEGER NOT NULL,
          installed_at INTEGER NOT NULL
        )`);
      await txn.runAsync(`
        CREATE TABLE IF NOT EXISTS wbw_synced_words (
          edition_key TEXT NOT NULL,
          verse_key TEXT NOT NULL,
          position INTEGER NOT NULL,
          text TEXT NOT NULL,
          PRIMARY KEY (edition_key, verse_key, position)
        )`);
    }
    await txn.runAsync(`PRAGMA user_version = ${SCHEMA_VERSION}`);
  });
}

/**
 * The word-by-word meanings and transliterations installed by content sync
 * (wbw-content.db). The bundled wbw-en.db is never written: it stays the
 * offline and first-launch fallback, and these rows are laid over it.
 */
class WbwContentDbService {
  private db: SQLite.SQLiteDatabase | null = null;
  private opening: Promise<SQLite.SQLiteDatabase> | null = null;

  private ready(): Promise<SQLite.SQLiteDatabase> {
    if (this.db) return Promise.resolve(this.db);
    this.opening ??= (async () => {
      try {
        const db = await SQLite.openDatabaseAsync('wbw-content.db');
        await db.execAsync('PRAGMA journal_mode = WAL;');
        await migrate(db);
        this.db = db;
        return db;
      } catch (error) {
        this.opening = null;
        throw error;
      }
    })();
    return this.opening;
  }

  // Writes go through withQfSyncTransaction: an exclusive transaction on its
  // own connection, so a reader's query on the shared handle can neither
  // join it nor see half an edition (on web too, where expo-sqlite has no
  // exclusive transactions).
  async saveEdition(
    edition: Omit<WbwEdition, 'wordCount'>,
    words: WbwWordText[],
  ): Promise<void> {
    const db = await this.ready();
    await withQfSyncTransaction(db, async txn => {
      await txn.runAsync('DELETE FROM wbw_synced_words WHERE edition_key = ?', [
        edition.key,
      ]);
      for (let i = 0; i < words.length; i += BATCH_SIZE) {
        const batch = words.slice(i, i + BATCH_SIZE);
        await txn.runAsync(
          `INSERT INTO wbw_synced_words (edition_key, verse_key, position, text) VALUES ${batch
            .map(() => '(?, ?, ?, ?)')
            .join(', ')}`,
          batch.flatMap(word => [
            edition.key,
            word.verseKey,
            word.position,
            word.text,
          ]),
        );
      }
      await txn.runAsync(
        `INSERT OR REPLACE INTO wbw_synced_editions (edition_key, name, language, direction, word_count, installed_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
        [
          edition.key,
          edition.name,
          edition.language,
          edition.direction,
          words.length,
          Date.now(),
        ],
      );
    });
  }

  async deleteEdition(key: string): Promise<void> {
    const db = await this.ready();
    await withQfSyncTransaction(db, async txn => {
      await txn.runAsync('DELETE FROM wbw_synced_words WHERE edition_key = ?', [
        key,
      ]);
      await txn.runAsync(
        'DELETE FROM wbw_synced_editions WHERE edition_key = ?',
        [key],
      );
    });
  }

  async getEditions(): Promise<WbwEdition[]> {
    const db = await this.ready();
    const rows = await db.getAllAsync<EditionRow>(
      'SELECT edition_key, name, language, direction, word_count FROM wbw_synced_editions ORDER BY edition_key',
    );
    return rows.map(row => ({
      key: row.edition_key,
      name: row.name,
      language: row.language,
      direction: row.direction,
      wordCount: row.word_count,
    }));
  }

  // The edition's texts for one verse, by word position.
  async getVerseTexts(
    key: string,
    verseKey: string,
  ): Promise<Map<number, string>> {
    const db = await this.ready();
    const rows = await db.getAllAsync<{position: number; text: string}>(
      'SELECT position, text FROM wbw_synced_words WHERE edition_key = ? AND verse_key = ?',
      [key, verseKey],
    );
    return new Map(rows.map(row => [row.position, row.text]));
  }
}

export const wbwContentDbService = new WbwContentDbService();
