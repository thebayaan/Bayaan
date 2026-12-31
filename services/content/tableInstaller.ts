// @ai-generated
import type {SQLiteDatabase} from 'expo-sqlite';
import {deleteDatabaseQuietly} from '@/services/sqlite/bundledDb';
import {
  withQfSyncTransaction,
  type QfSyncSqliteExecutor,
} from '@/services/sync/qfSyncTransaction';
import type {ContentInstaller, ContentKind, QfSnapshot} from '@/types/content';
import {keyFor} from './contentKeys';
import {createSqliteContentRegistry} from './contentRegistry';
import {contentDatabase, insertRows, type TableRows} from './contentTables';
import {installedKeys} from './installedKeys';

/** A kind that every device installs by itself, into tables of its own. */
interface TableContent<T> {
  kind: ContentKind;
  /** The database file. No other kind uses it. */
  file: string;
  /** The statements that make the tables (see contentDatabase). */
  schema: readonly string[];
  /** The tables. Each has a `resource_key` column. */
  tables: readonly string[];
  /** The name that a withdrawal notice gives it. */
  name: () => string;
  /** Throws on content that must not replace the installed copy. */
  parse: (snapshot: QfSnapshot) => T;
  /** `source` is who to credit. */
  rows: (content: T, key: string, source: string) => readonly TableRows[];
  /** Databases of older app versions, deleted once this is installed. */
  replaces?: readonly string[];
}

interface InstalledTables {
  installer: ContentInstaller;
  database: () => Promise<SQLiteDatabase>;
  /** The installed copies that a reader may show. */
  keys: () => Promise<string[]>;
  /** Calls `listener` after each install and removal. */
  onChange: (listener: () => void) => () => void;
}

export function createTableInstaller<T>({
  kind,
  file,
  schema,
  tables,
  name,
  parse,
  rows,
  replaces = [],
}: TableContent<T>): InstalledTables {
  const registry = createSqliteContentRegistry();
  const database = contentDatabase(file, schema);
  const listeners = new Set<() => void>();
  const changed = () => listeners.forEach(listener => listener());

  async function deleteRows(
    txn: QfSyncSqliteExecutor,
    key: string,
  ): Promise<void> {
    for (const table of tables)
      await txn.runAsync(`DELETE FROM ${table} WHERE resource_key = ?`, [key]);
  }

  return {
    database,
    keys: () => installedKeys(registry, kind),
    onChange(listener) {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    installer: {
      kind,
      fallbackName: name,
      // A server from before this kind lists none: it says nothing about the
      // installed copy.
      async retainIfAbsent(_key, manifest) {
        return !manifest.kinds?.includes(kind);
      },
      supportsSchemaVersion: version => version === 1,
      async install(key, {snapshot}, meta) {
        if (
          snapshot.resource_group !== kind ||
          key !== keyFor(kind, String(snapshot.resource_id))
        )
          throw new Error(`${kind}_mismatch`);
        const source = meta?.attribution?.trim();
        if (!source) throw new Error(`invalid_${kind}_metadata`);
        const content = rows(parse(snapshot), key, source);
        await withQfSyncTransaction(await database(), async txn => {
          await deleteRows(txn, key);
          for (const table of content) await insertRows(txn, table);
        });
        return {name: name()};
      },
      onInstalled() {
        changed();
        // One that is missing or cannot be deleted stays as it is.
        replaces.forEach(deleteDatabaseQuietly);
      },
      async remove(key) {
        await withQfSyncTransaction(await database(), txn =>
          deleteRows(txn, key),
        );
        changed();
      },
      async onWithdrawn() {
        // Removal already refreshes the open sheet. There is no user selection.
      },
    },
  };
}
