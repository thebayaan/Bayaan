// @ai-generated
/**
 * The SQLite side that installers of Content Sync tables have in common (see
 * tableInstaller.ts).
 */
import * as SQLite from 'expo-sqlite';
import {
  withQfSyncTransaction,
  type QfSyncSqliteExecutor,
} from '@/services/sync/qfSyncTransaction';

// SQLite allows 999 bind values a statement: up to 9 a row.
const BATCH_SIZE = 100;

/** Where rows go, as `table (columns)`, and their values. */
export type TableRows = readonly [
  into: string,
  rows: readonly (string | number | null)[][],
];

/**
 * Opens a database once, when it is first asked for, and makes its tables
 * with `schema` (CREATE ... IF NOT EXISTS) if they are not there yet.
 */
export function contentDatabase(
  file: string,
  schema: readonly string[],
): () => Promise<SQLite.SQLiteDatabase> {
  async function open(): Promise<SQLite.SQLiteDatabase> {
    const db = await SQLite.openDatabaseAsync(file);
    try {
      const version = await db.getFirstAsync<{user_version: number}>(
        'PRAGMA user_version',
      );
      if (version?.user_version === 0) {
        await withQfSyncTransaction(db, async txn => {
          for (const statement of schema) await txn.runAsync(statement);
          await txn.runAsync('PRAGMA user_version = 1');
        });
      }
      return db;
    } catch (error) {
      await db.closeAsync();
      throw error;
    }
  }
  let opening: Promise<SQLite.SQLiteDatabase> | undefined;
  return () =>
    (opening ??= open().catch(error => {
      opening = undefined;
      throw error;
    }));
}

/** `?` for each value, to list them in a statement. */
export function slots(values: readonly unknown[]): string {
  return values.map(() => '?').join(', ');
}

export async function insertRows(
  txn: QfSyncSqliteExecutor,
  [into, rows]: TableRows,
): Promise<void> {
  for (let i = 0; i < rows.length; i += BATCH_SIZE) {
    const batch = rows.slice(i, i + BATCH_SIZE);
    await txn.runAsync(
      `INSERT INTO ${into} VALUES ${batch
        .map(row => `(${slots(row)})`)
        .join(', ')}`,
      batch.flat(),
    );
  }
}
