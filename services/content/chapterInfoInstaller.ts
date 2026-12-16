import * as SQLite from 'expo-sqlite';
import {withQfSyncTransaction} from '@/services/sync/qfSyncTransaction';
import type {
  ContentInstaller,
  ContentMeta,
  Manifest,
  QfSnapshot,
} from '@/types/content';
import {
  chapterLanguageOrder,
  chapterOffers,
  type ChapterInfo,
} from './chapterInfo';
import {keyFor} from './contentKeys';
import {contentLanguageName} from './contentLanguage';

let opening: Promise<SQLite.SQLiteDatabase> | undefined;
async function open() {
  const db = await SQLite.openDatabaseAsync('chapter-info.db');
  try {
    const version = await db.getFirstAsync<{user_version: number}>(
      'PRAGMA user_version',
    );
    if (version && version.user_version < 2) {
      await withQfSyncTransaction(db, async txn => {
        if (version.user_version === 1) {
          await txn.runAsync(
            'ALTER TABLE chapter_infos ADD COLUMN language TEXT',
          );
        } else {
          await txn.runAsync(`CREATE TABLE chapter_infos (
            resource_key TEXT NOT NULL, chapter_id INTEGER NOT NULL,
            text TEXT NOT NULL, source TEXT NOT NULL, direction TEXT NOT NULL,
            language TEXT NOT NULL, PRIMARY KEY (resource_key, chapter_id))`);
        }
        await txn.runAsync('PRAGMA user_version = 2');
      });
    }
    return db;
  } catch (error) {
    await db.closeAsync();
    throw error;
  }
}
function database() {
  return (opening ??= open().catch(error => {
    opening = undefined;
    throw error;
  }));
}

const listeners = new Set<() => void>();
export function onChapterChange(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

// v1 stored no language. Only label a copy when the catalog identifies it.
export async function backfillChapterLanguages(manifest: Manifest | null) {
  if (!manifest) return;
  const db = await database();
  const missing = await db.getAllAsync<{resource_key: string}>(
    'SELECT DISTINCT resource_key FROM chapter_infos WHERE language IS NULL',
  );
  if (!missing.length) return;
  const offers = chapterOffers(manifest);
  for (const {resource_key} of missing) {
    const entry = offers.find(item => item.key === resource_key);
    const language = contentLanguageName(entry?.meta?.language);
    if (!language) continue;
    await db.runAsync(
      'UPDATE chapter_infos SET language = ? WHERE resource_key = ? AND language IS NULL',
      [language, resource_key],
    );
    listeners.forEach(listener => listener());
  }
}

export async function installedChapter(
  chapter: number,
  languages: readonly string[],
) {
  const db = await database();
  for (const language of chapterLanguageOrder(languages)) {
    if (!language) continue;
    const row = await db.getFirstAsync<ChapterInfo>(
      `SELECT text, source, direction FROM chapter_infos
       WHERE language = ? AND chapter_id = ? ORDER BY rowid DESC LIMIT 1`,
      [language, chapter],
    );
    if (row) return row;
  }
  return null;
}

function parse(key: string, snapshot: QfSnapshot, meta?: ContentMeta) {
  const id = snapshot.resource_id;
  if (
    snapshot.resource_group !== 'chapter_infos' ||
    key !== keyFor('chapter_info', String(id)) ||
    snapshot.resource_content_id !== id
  )
    throw new Error('chapter_edition_mismatch');
  const source = meta?.attribution?.trim();
  const language = contentLanguageName(meta?.language);
  if (!source || !language) throw new Error('invalid_chapter_metadata');
  const rows = new Map<number, ChapterInfo>();
  for (const row of snapshot.records) {
    const chapter = row.chapter_id;
    if (
      typeof chapter !== 'number' ||
      !Number.isInteger(chapter) ||
      chapter < 1 ||
      chapter > 114 ||
      rows.has(chapter) ||
      typeof row.text !== 'string' ||
      !row.text.trim()
    )
      throw new Error('invalid_chapter_info');
    rows.set(chapter, {
      text: row.text,
      source,
      direction: meta?.direction ?? 'ltr',
    });
  }
  if (!rows.size) throw new Error('invalid_chapter_info');
  return {rows, language};
}

// A crash can commit the payload before content_local records the install.
// The engine cannot see that copy to purge it; reconcile on successful checks.
export async function storedChapterKeys() {
  const stored = await (
    await database()
  ).getAllAsync<{resource_key: string}>(
    'SELECT DISTINCT resource_key FROM chapter_infos',
  );
  return stored.map(row => row.resource_key);
}

const DELETE = 'DELETE FROM chapter_infos WHERE resource_key = ?';
export const chapterInfoInstaller: ContentInstaller = {
  kind: 'chapter_info',
  retainIfAbsent: true,
  supportsSchemaVersion: version => version === 1,
  async install(key, envelope, meta) {
    const {rows, language} = parse(key, envelope.snapshot, meta);
    await withQfSyncTransaction(await database(), async txn => {
      await txn.runAsync(DELETE, [key]);
      for (const [chapter, row] of rows) {
        await txn.runAsync(
          'INSERT INTO chapter_infos (resource_key, chapter_id, text, source, direction, language) VALUES (?, ?, ?, ?, ?, ?)',
          [key, chapter, row.text, row.source, row.direction, language],
        );
      }
    });
    listeners.forEach(listener => listener());
    return {name: meta?.author || meta?.name || null};
  },
  async remove(key) {
    await (await database()).runAsync(DELETE, [key]);
    listeners.forEach(listener => listener());
  },
  async onWithdrawn() {
    // Removal already refreshes the open sheet. There is no user selection.
  },
};
