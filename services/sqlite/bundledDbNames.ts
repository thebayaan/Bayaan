// @ai-generated
/**
 * Pure content-addressed SQLite filename helpers shared across bundled
 * database services (DigitalKhattDataService, IrabDataService) and Node-only
 * build scripts (no Expo / React Native imports).
 *
 * expo-sqlite's importDatabaseFromAssetAsync is a no-op when the target file
 * already exists, and the files live in <Documents|filesDir>/SQLite, which
 * survives app updates. Copying every bundled DB to `<base>.<sha8>.db` makes
 * a corrected asset land under a new name, so it is imported instead of being
 * shadowed by the copy an older release left behind.
 */

export const DB_EXTENSION = '.db';
export const SHA8_LENGTH = 8;
const SQLITE_SIDECAR_SUFFIXES = ['-journal', '-wal', '-shm'] as const;

/** `dk_words_warsh.db` → `dk_words_warsh` */
export function dbBaseName(dbName: string): string {
  return dbName.endsWith(DB_EXTENSION)
    ? dbName.slice(0, -DB_EXTENSION.length)
    : dbName;
}

/** `dk_words_warsh.db` + sha256 → `dk_words_warsh.1a2b3c4d.db` */
export function contentAddressedDbName(dbName: string, sha256: string): string {
  const sha8 = sha256.slice(0, SHA8_LENGTH).toLowerCase();
  if (!/^[0-9a-f]{8}$/.test(sha8)) {
    throw new Error(`[BundledDb] Invalid sha256 for ${dbName}: "${sha256}"`);
  }
  return `${dbBaseName(dbName)}.${sha8}${DB_EXTENSION}`;
}

/**
 * Picks the on-device files to delete from a directory listing: for every
 * base in `currentNameByBase`, its unversioned legacy copy (`<base>.db`), any
 * other content-addressed copy (`<base>.<8 hex>.db`) and the SQLite sidecar
 * files (-journal, -wal, -shm) of those copies. Never selects the current
 * copy of a base, anything whose DB name is in `keep` (open or busy), or files
 * of other bases: base `dk_words` does not match `dk_words_warsh.<hash>.db`.
 */
export function selectStaleDbFiles(
  fileNames: readonly string[],
  currentNameByBase: ReadonlyMap<string, string>,
  keep: ReadonlySet<string> = new Set(),
): string[] {
  const stale: string[] = [];
  for (const fileName of fileNames) {
    const sidecar = SQLITE_SIDECAR_SUFFIXES.find(suffix =>
      fileName.endsWith(suffix),
    );
    const dbFile = sidecar ? fileName.slice(0, -sidecar.length) : fileName;
    if (!dbFile.endsWith(DB_EXTENSION)) continue;
    const stem = dbFile.slice(0, -DB_EXTENSION.length);
    const match = /^(.+?)(?:\.[0-9a-f]{8})?$/.exec(stem);
    if (!match) continue;
    const current = currentNameByBase.get(match[1]);
    if (current === undefined) continue;
    if (dbFile === current || keep.has(dbFile)) continue;
    stale.push(fileName);
  }
  return stale;
}
