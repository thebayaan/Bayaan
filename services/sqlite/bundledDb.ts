// @ai-generated
/**
 * Shared runtime delivery for bundled SQLite databases: content-addressed
 * on-device copies, stale-copy cleanup before import, partial-copy removal on
 * error, once-per-session MD5 integrity checks, and single-retry re-import on
 * corruption. Shared by DigitalKhattDataService and IrabDataService.
 */
import * as SQLite from 'expo-sqlite';
import * as FileSystem from 'expo-file-system/legacy';
import {
  contentAddressedDbName,
  DB_EXTENSION,
  dbBaseName,
  selectStaleDbFiles,
  SHA8_LENGTH,
} from './bundledDbNames';

export {
  contentAddressedDbName,
  DB_EXTENSION,
  dbBaseName,
  selectStaleDbFiles,
  SHA8_LENGTH,
};

/**
 * File URI of expo-sqlite's default database directory (expo-file-system
 * wants a file:// URI; expo-sqlite reports a plain path). Both point at
 * <Documents>/SQLite on iOS and <filesDir>/SQLite on Android.
 */
export function sqliteDirectoryUri(): string | null {
  const dir: unknown = SQLite.defaultDatabaseDirectory;
  if (typeof dir === 'string' && dir.length > 0) {
    const uri = dir.startsWith('file://')
      ? dir
      : `file://${dir.split('/').map(encodeURIComponent).join('/')}`;
    return uri.endsWith('/') ? uri : `${uri}/`;
  }
  const documents = FileSystem.documentDirectory;
  return documents ? `${documents}SQLite/` : null;
}

export async function deleteDatabaseQuietly(name: string): Promise<void> {
  try {
    await SQLite.deleteDatabaseAsync(name);
  } catch {
    // Missing (nothing to delete) or still open (SQLite refuses; leave it).
  }
}

/**
 * Deletes an empty/damaged copy, frees space via `beforeImport` (stale-copy
 * sweep), and imports the bundled asset. If the import throws (e.g. ENOSPC),
 * removes any partial file left behind before rethrowing.
 */
export async function importBundledDbAsset(
  name: string,
  assetId: number,
  beforeImport?: () => Promise<void>,
): Promise<void> {
  await deleteDatabaseQuietly(name);
  if (beforeImport) await beforeImport();
  try {
    await SQLite.importDatabaseFromAssetAsync(name, {assetId});
  } catch (error) {
    // A copy that ran out of space leaves a partial file behind; it must not
    // fill the disk until the next launch.
    await deleteDatabaseQuietly(name);
    throw error;
  }
}

/**
 * Checks an on-device copy's bytes against the bundled asset's md5 once per
 * session. The native import is a plain file copy (not atomic on Android), so
 * an app killed mid-copy can leave a file that still opens with truncated
 * pages. A mismatch on a copy from an earlier launch throws so the caller
 * deletes and re-imports it; a mismatch on a freshly imported copy warns and
 * continues (pointing at platform md5 quirks rather than a cut-short copy).
 * Skipped when no md5 is configured or reported.
 */
export async function verifyBundledDbMd5(options: {
  name: string;
  assetLabel: string;
  expectedMd5: string | undefined;
  freshImport: boolean;
  verifiedCopies?: Set<string>;
  logTag?: string;
}): Promise<void> {
  const {
    name,
    assetLabel,
    expectedMd5,
    freshImport,
    verifiedCopies,
    logTag = 'BundledDb',
  } = options;
  if (verifiedCopies?.has(name)) return;
  const dir = sqliteDirectoryUri();
  if (!expectedMd5 || !dir) return;
  let md5: string | undefined;
  try {
    const info = await FileSystem.getInfoAsync(
      `${dir}${encodeURIComponent(name)}`,
      {md5: true},
    );
    md5 = info.exists ? info.md5?.toLowerCase() : undefined;
  } catch (error) {
    console.warn(`[${logTag}] Could not check ${name}:`, error);
    return;
  }
  if (!md5) return;
  if (md5 !== expectedMd5 && !freshImport) {
    throw new Error(`${name} does not match ${assetLabel} (md5 ${md5})`);
  }
  if (md5 !== expectedMd5) {
    console.warn(
      `[${logTag}] ${name} was just imported but its md5 ${md5} is not ${expectedMd5}; reading it anyway`,
    );
  }
  verifiedCopies?.add(name);
}

/**
 * Removes stale on-device copies for every base in `currentNameByBase` (old
 * content-addressed hashes, unversioned copies, retired bases mapped to `''`,
 * and their `-wal`/`-shm`/`-journal` sidecars) plus any explicit legacy file
 * names (best-effort fallback when directory listing is unavailable).
 */
export async function sweepStaleDbCopies(options: {
  currentNameByBase: ReadonlyMap<string, string>;
  keep?: ReadonlySet<string>;
  explicitLegacyNames?: readonly string[];
  logTag?: string;
}): Promise<void> {
  const {
    currentNameByBase,
    keep = new Set<string>(),
    explicitLegacyNames = [],
    logTag = 'BundledDb',
  } = options;
  const targets = new Set<string>();
  for (const legacy of explicitLegacyNames) {
    if (!keep.has(legacy)) targets.add(legacy);
  }
  try {
    const dir = sqliteDirectoryUri();
    if (dir) {
      const listing = await FileSystem.readDirectoryAsync(dir);
      for (const file of selectStaleDbFiles(
        listing ?? [],
        currentNameByBase,
        keep,
      )) {
        targets.add(file);
      }
    }
  } catch (error) {
    console.warn(`[${logTag}] Stale-copy listing failed:`, error);
  }
  for (const file of targets) {
    await deleteDatabaseQuietly(file);
  }
}

export interface OpenBundledDatabaseOptions {
  /** Content-addressed on-device database filename (`<base>.<sha8>.db`). */
  name: string;
  /** Bundled asset id returned by `require(...)`. */
  assetId: number;
  /** Human-readable asset filename for error/warning logs. */
  assetLabel: string;
  /** Checks whether an opened copy is complete and of the expected schema. */
  isReady: (db: SQLite.SQLiteDatabase) => Promise<boolean>;
  /** Expected lowercase hex MD5 of the bundled asset, for torn-copy checks. */
  expectedMd5?: string;
  /** Session cache of copies already MD5-verified. */
  verifiedCopies?: Set<string>;
  /** Hook run immediately before importing (e.g. sweep stale copies first). */
  beforeImport?: () => Promise<void>;
  logTag?: string;
}

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

/**
 * Opens a bundled SQLite database under its content-addressed on-device name,
 * importing from the bundled asset if missing or incomplete, verifying MD5,
 * and deleting + re-importing once if an existing copy turns out to be corrupt.
 */
export async function openBundledDatabase(
  options: OpenBundledDatabaseOptions,
): Promise<SQLite.SQLiteDatabase> {
  const {
    name,
    assetId,
    assetLabel,
    isReady,
    expectedMd5,
    verifiedCopies,
    beforeImport,
    logTag = 'BundledDb',
  } = options;

  let lastError: unknown = null;
  for (let attempt = 1; attempt <= 2; attempt++) {
    if (attempt > 1) {
      console.warn(
        `[${logTag}] ${name} unreadable (${errorMessage(
          lastError,
        )}); deleting and re-importing it`,
      );
      await deleteDatabaseQuietly(name);
    }
    let db: SQLite.SQLiteDatabase | null = null;
    try {
      db = await SQLite.openDatabaseAsync(name, {useNewConnection: true});
      let freshImport = false;
      if (!(await isReady(db))) {
        await db.closeAsync().catch(() => undefined);
        db = null;
        await importBundledDbAsset(name, assetId, beforeImport);
        db = await SQLite.openDatabaseAsync(name, {useNewConnection: true});
        if (!(await isReady(db))) {
          throw new Error(`${name}: database not ready after import`);
        }
        freshImport = true;
      }
      await verifyBundledDbMd5({
        name,
        assetLabel,
        expectedMd5,
        freshImport,
        verifiedCopies,
        logTag,
      });
      return db;
    } catch (error) {
      if (db) await db.closeAsync().catch(() => undefined);
      lastError = error;
    }
  }
  throw new Error(
    `${name} (${assetLabel}) unreadable after re-import: ${errorMessage(
      lastError,
    )}`,
  );
}
