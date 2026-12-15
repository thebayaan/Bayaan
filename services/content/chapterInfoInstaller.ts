import * as SQLite from 'expo-sqlite';
import {withQfSyncTransaction} from '@/services/sync/qfSyncTransaction';
import type {
  ContentInstaller,
  ContentMeta,
  Manifest,
  QfSnapshot,
} from '@/types/content';
import {chapterKeys, type ChapterInfo} from './chapterInfo';
import {keyFor} from './contentKeys';

let opening: Promise<SQLite.SQLiteDatabase> | undefined;
async function open() {
  const db = await SQLite.openDatabaseAsync('chapter-info.db');
  try {
    await db.execAsync(`CREATE TABLE IF NOT EXISTS chapter_infos (
      resource_key TEXT NOT NULL, chapter_id INTEGER NOT NULL,
      text TEXT NOT NULL, source TEXT NOT NULL, direction TEXT NOT NULL,
      PRIMARY KEY (resource_key, chapter_id))`);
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

export async function installedChapter(chapter: number, language: string) {
  const db = await database();
  for (const key of chapterKeys(language)) {
    const row = await db.getFirstAsync<ChapterInfo>(
      'SELECT text, source, direction FROM chapter_infos WHERE resource_key = ? AND chapter_id = ?',
      [key, chapter],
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
      !row.text.trim() ||
      (row.source !== null && typeof row.source !== 'string')
    )
      throw new Error('invalid_chapter_info');
    const credit = row.source?.trim() || meta?.author || meta?.name || `#${id}`;
    // Even when the row only names the book, identify the English edition.
    const edition = id === 58 ? ' (English, Maududi 58)' : '';
    rows.set(chapter, {
      text: row.text,
      source: `${credit}${edition}, via Quran Foundation`,
      direction: meta?.direction ?? 'ltr',
    });
  }
  const gaps = id === 155 ? [29, 114] : id === 1124 ? [42, 43] : [];
  for (let chapter = 1; chapter <= 114; chapter++) {
    if (!rows.has(chapter) && !gaps.includes(chapter))
      throw new Error('incomplete_chapter_info');
  }
  return rows;
}

// A crash can commit the payload before content_local records the install.
// The engine cannot see that copy to purge it; reconcile on successful checks.
export async function purgeUnlistedChapters(manifest: Manifest) {
  if (manifest.paused) return;
  const active = new Set(
    manifest.resources
      .filter(
        entry => entry.kind === 'chapter_info' && entry.status === 'active',
      )
      .map(entry => entry.key),
  );
  const stored = await (
    await database()
  ).getAllAsync<{resource_key: string}>(
    'SELECT DISTINCT resource_key FROM chapter_infos',
  );
  for (const {resource_key} of stored) {
    if (!active.has(resource_key))
      await chapterInfoInstaller.remove(resource_key);
  }
}

const DELETE = 'DELETE FROM chapter_infos WHERE resource_key = ?';
export const chapterInfoInstaller: ContentInstaller = {
  kind: 'chapter_info',
  supportsSchemaVersion: version => version === 1,
  async install(key, envelope, meta) {
    const rows = parse(key, envelope.snapshot, meta);
    await withQfSyncTransaction(await database(), async txn => {
      await txn.runAsync(DELETE, [key]);
      for (const [chapter, row] of rows) {
        await txn.runAsync(
          'INSERT INTO chapter_infos (resource_key, chapter_id, text, source, direction) VALUES (?, ?, ?, ?, ?)',
          [key, chapter, row.text, row.source, row.direction],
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
