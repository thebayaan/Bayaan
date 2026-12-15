import * as SQLite from 'expo-sqlite';
import * as FileSystem from 'expo-file-system/legacy';
import {
  useMushafSettingsStore,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {migratePersistedId} from '@/services/rewayah/RewayahIdentity';
import {
  MUSHAF_TABLES_1441_SHA256, // @ai
  MUSHAF_TABLES_INDOPAK_SHA256, // @ai
  MUSHAF_TABLES_SHA256,
  REWAYAH_DATA_MANIFEST,
  REWAYAH_DATA_MD5,
} from './rewayahDataManifest';
// @ai-start
import {
  EDITION_OF_LAYOUT,
  lineLayoutFor,
  MADANI_1421_LINES_SHA8,
  PAGE_COUNT,
  type MushafLineLayout,
  type PageEdition,
} from './mushafLineLayout';
// @ai-end
import {
  checkWordsTable,
  WordStore,
  type VerseIndex,
  type WordSlot,
} from './wordStore'; // @ai
import {loadVerseIndex} from './mushafTables'; // @ai
import {buildMushafLayout, type MushafLayout} from './mushafLayout'; // @ai
import {RETIRED_DB_BASES} from './retiredDbBases'; // @ai
import {WordStores} from './wordStores'; // @ai
import {joinSlotTexts, layoutLineSlots, visibleWords} from './lineWordSpans';
// @ai-start
import {layoutLineKey, rewayahBasmalaService} from './RewayahBasmalaService';
// @ai-end

// @ai: what the surah getters give before the data is loaded.
const NO_PAGES: Record<number, number> = Object.freeze({});

// Every Digital Khatt SQLite asset the app bundles, keyed by file basename.
// Keep each key equal to its file name: it indexes the generated content
// manifest (rewayahDataManifest.ts) that names the on-device copies, and
// scripts/rewayah/gen-manifest.mjs builds that manifest from these require()
// calls. Run `node scripts/rewayah/gen-manifest.mjs` after changing any of
// these files; services/mushaf/__tests__/rewayahDataManifest.test.ts fails
// while the manifest is stale.
const DK_DB_ASSETS = {
  'digital-khatt-v2.db': require('../../data/mushaf/digitalkhatt/digital-khatt-v2.db'),
  'dk_words_shouba.db': require('../../data/mushaf/digitalkhatt/dk_words_shouba.db'),
  'dk_words_bazzi.db': require('../../data/mushaf/digitalkhatt/dk_words_bazzi.db'),
  'dk_words_qumbul.db': require('../../data/mushaf/digitalkhatt/dk_words_qumbul.db'),
  'dk_words_warsh.db': require('../../data/mushaf/digitalkhatt/dk_words_warsh.db'),
  'dk_words_qaloon.db': require('../../data/mushaf/digitalkhatt/dk_words_qaloon.db'),
  'dk_words_doori.db': require('../../data/mushaf/digitalkhatt/dk_words_doori.db'),
  'dk_words_soosi.db': require('../../data/mushaf/digitalkhatt/dk_words_soosi.db'),
  'dk_readings.db': require('../../data/mushaf/digitalkhatt/dk_readings.db'), // @ai
  'dk_words_indopak.db': require('../../data/mushaf/digitalkhatt/dk_words_indopak.db'), // @ai
} as const;

type DkDbAssetFile = keyof typeof DK_DB_ASSETS;

// Each rewayah ships its own words DB. All of them share one layout, generated
// at build time (mushafTables.ts). `fontFamily` is the Skia typeface to render
// this rewayah's text with; KFGQPC-per-qiraat fonts carry the correct OpenType features
// for narration-specific marks (silah, imalah, etc.).
interface RewayahAssetConfig {
  // On-device DB names without the content hash. The copy actually opened is
  // `<base>.<sha8>.db` (see bundledDbSpec), so a changed asset is imported
  // under a new name instead of being shadowed by an older copy. These
  // unversioned spellings are the names releases before content addressing
  // used; the stale-copy sweep deletes them.
  wordsDbName: string;
  wordsAssetFile: DkDbAssetFile;
  fontFamily: string | null;
}

// Partial by design: only the 8 canonical slugs with DK data bundled today
// have entries. The other 12 in RewayahId are taxonomy-only for now.
// Callers that need an entry must go through requireRewayahAssets() which
// throws a helpful error if data is absent; use RewayahIdentity.hasTextData
// to branch ahead of time.
//
// DB filenames on disk (dk_words_shouba.db etc.) keep the pre-canonical
// spellings to avoid renaming bundled assets; the RewayahId keys change, the
// asset paths don't.
const REWAYAH_DATA: Partial<Record<RewayahId, RewayahAssetConfig>> = {
  hafs: {
    wordsDbName: 'dk_words.db',
    wordsAssetFile: 'digital-khatt-v2.db',
    fontFamily: null, // defer to user's uthmaniFont/mushafRenderer choice
  },
  shubah: {
    wordsDbName: 'dk_words_shouba.db',
    wordsAssetFile: 'dk_words_shouba.db',
    fontFamily: null,
  },
  'al-bazzi': {
    wordsDbName: 'dk_words_bazzi.db',
    wordsAssetFile: 'dk_words_bazzi.db',
    fontFamily: null, // render with DK font; sibling of Hafs, shares layout
  },
  qunbul: {
    wordsDbName: 'dk_words_qumbul.db',
    wordsAssetFile: 'dk_words_qumbul.db',
    fontFamily: null,
  },
  warsh: {
    wordsDbName: 'dk_words_warsh.db',
    wordsAssetFile: 'dk_words_warsh.db',
    fontFamily: null,
  },
  qalun: {
    wordsDbName: 'dk_words_qaloon.db',
    wordsAssetFile: 'dk_words_qaloon.db',
    fontFamily: null,
  },
  'al-duri-abi-amr': {
    wordsDbName: 'dk_words_doori.db',
    wordsAssetFile: 'dk_words_doori.db',
    fontFamily: null,
  },
  'al-susi': {
    wordsDbName: 'dk_words_soosi.db',
    wordsAssetFile: 'dk_words_soosi.db',
    fontFamily: null,
  },
};

function requireRewayahAssets(rewayah: RewayahId): RewayahAssetConfig {
  const cfg = REWAYAH_DATA[rewayah];
  if (!cfg) {
    throw new Error(
      `[DigitalKhatt] No text data bundled for rewayah "${rewayah}". ` +
        `Check RewayahIdentity.hasTextData before calling.`,
    );
  }
  return cfg;
}

export function getRewayahFontFamily(rewayah: RewayahId): string | null {
  return REWAYAH_DATA[rewayah]?.fontFamily ?? null;
}

// @ai-start
// ── Auxiliary DBs ───────────────────────────────────────────────────────────
//
// Bundled DBs that are neither a rewayah's words nor the layout. They are
// delivered exactly like those (content-addressed copy, md5 check once per
// session, delete and re-import once when unreadable, stale-copy sweeps,
// resetDatabases) but are only ever read on demand through readAuxDb, never
// into the main or side caches.
export type DkAuxDbId = 'readings';

interface AuxDbConfig {
  dbName: string; // on-device name without the content hash
  assetFile: DkDbAssetFile;
  table: 'slots'; // a table every good copy has (checked before reading)
}

const AUX_DB_DATA: Readonly<Record<DkAuxDbId, AuxDbConfig>> = {
  // How each of the 8 rewayat reads every Hafs word
  // (scripts/rewayah/build_readings_index.py, services/mushaf/WordReadingsService.ts).
  readings: {
    dbName: 'dk_readings.db',
    assetFile: 'dk_readings.db',
    table: 'slots',
  },
};
// @ai-end

// @ai-start
// ── The IndoPak page text ───────────────────────────────────────────────────
//
// Renderer dk_indopak draws DigitalKhatt's own IndoPak text on the mushaf
// page (scripts/indopak/build-indopak-words.mjs): the Hafs word slots and
// verse keys, with IndoPak words, on the lines `lineLayoutFor` gives renderer
// dk_indopak (IndoPak's own 610 pages while INDOPAK_OWN_PAGES is true, as it
// is; see mushafLineLayout.ts). The page lines (getLineText, getWordText,
// getWordInfo: what is drawn and every overlay's offsets) read it while the
// reader shows Hafs under that renderer and the words have loaded; the verse
// getters (getVerseWords, getVerseText: the player, the lists, shares) keep
// the Uthmani words, which every other surface draws.
/** The text the page lines draw: the rewayah's words, or the IndoPak text. */
export type DkPageText = 'uthmani' | 'indopak';

const INDOPAK_TEXT = {
  dbName: 'dk_words_indopak.db', // on-device name without the content hash
  assetFile: 'dk_words_indopak.db',
} as const satisfies {dbName: string; assetFile: DkDbAssetFile};

// The verse whose words are the basmala the IndoPak text draws on every
// basmala line (the build checks that its 112 basmala lines are this text).
const INDOPAK_BASMALA_VERSE = '1:1';
// The verse-end mark, the last slot of that verse in the IndoPak text.
const INDOPAK_VERSE_END = '\u06dd';
// @ai-end

// @ai-start
// The Hafs basmala (layout DB has NULL word IDs for basmallah lines). Other
// rewayat draw their own surah-opening basmala (contract C6): see
// RewayahBasmalaService and getLineText.
export {BASMALLAH_TEXT} from './RewayahBasmalaService';
// @ai-end

export interface DKLine {
  page_number: number;
  line_number: number;
  line_type: 'surah_name' | 'basmallah' | 'ayah';
  is_centered: 0 | 1;
  first_word_id: number;
  last_word_id: number;
  surah_number: number;
}

export interface DKWordInfo {
  text: string;
  verseKey: string; // "surah:ayah"
  wordPositionInVerse: number;
}

// ── Content-addressed on-device copies ──────────────────────────────────────
//
// expo-sqlite's importDatabaseFromAssetAsync is a no-op when the target file
// already exists, and the files live in <Documents|filesDir>/SQLite, which
// survives app updates. Copying every bundled DB to `<base>.<sha8>.db`
// (sha8 = first 8 hex chars of the asset's sha256, from the generated
// manifest) makes a corrected asset land under a new name, so it is imported
// instead of being shadowed by the copy an older release left behind. Old
// copies (unversioned names and other hashes) are deleted after a successful
// open; a DB that is open or being imported is never deleted.
// @ai-start
// They are also deleted before any import, so a nearly full device has room
// for the current copy, and a copy that fails part-way is never kept.
// @ai-end

const DB_EXTENSION = '.db';
const SHA8_LENGTH = 8;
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
    throw new Error(`[DigitalKhatt] Invalid sha256 for ${dbName}: "${sha256}"`);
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

/** The asset hashes a main cache was built from. */
export interface DKDataIdentity {
  rewayah: RewayahId;
  wordsSha8: string;
  layoutSha8: string;
  // @ai-start
  /** Version of the surah-opening basmala the rewayah draws on basmallah
   *  lines (RewayahBasmalaService.getDataVersion, contract C6). Absent for
   *  Hafs, whose basmala is the built-in BASMALLAH_TEXT. */
  basmalaVersion?: string;
  /** sha8 of the IndoPak words DB while the page lines draw the IndoPak
   *  text instead of the rewayah's words (renderer dk_indopak, Hafs). */
  indopakSha8?: string;
  // @ai-end
}

/**
 * Cache-key form of a data identity: `<rewayah>@<wordsSha8>.<layoutSha8>`,
 * plus `.<basmalaVersion>` for a rewayah with its own basmala, and
 * `.indopak-<sha8>` while the page lines draw the IndoPak text (@ai).
 */
export function dataIdentityKey(identity: DKDataIdentity): string {
  // @ai-start
  const key = `${identity.rewayah}@${identity.wordsSha8}.${identity.layoutSha8}`;
  const withBasmala = identity.basmalaVersion
    ? `${key}.${identity.basmalaVersion}`
    : key;
  return identity.indopakSha8
    ? `${withBasmala}.indopak-${identity.indopakSha8}`
    : withBasmala;
  // @ai-end
}

// @ai-start
/** A data identity, with the rewayah's basmala version when it has one. */
function makeDataIdentity(
  rewayah: RewayahId,
  wordsSha8: string,
  layoutSha8: string,
): DKDataIdentity {
  const identity: DKDataIdentity = {rewayah, wordsSha8, layoutSha8};
  const basmalaVersion = rewayahBasmalaService.getDataVersion(rewayah);
  if (basmalaVersion) identity.basmalaVersion = basmalaVersion;
  return identity;
}

/** The tables of each line layout (rewayahDataManifest.ts); '1421r' is
 *  named by MADANI_1421_LINES_SHA8. */
const TABLES_SHA256: Readonly<
  Record<Exclude<MushafLineLayout, '1421r'>, string>
> = {
  '1421': MUSHAF_TABLES_SHA256,
  '1441': MUSHAF_TABLES_1441_SHA256,
  indopak: MUSHAF_TABLES_INDOPAK_SHA256,
};

/** The sha8 that names the tables of a line layout in a data identity. */
function layoutTablesSha8(layout: MushafLineLayout): string {
  if (layout === '1421r') return MADANI_1421_LINES_SHA8;
  return TABLES_SHA256[layout].slice(0, SHA8_LENGTH);
}

/** `identity` naming the tables of `layout` (itself when it already does). */
function withLineLayout(
  identity: DKDataIdentity,
  layout: MushafLineLayout,
): DKDataIdentity {
  const layoutSha8 = layoutTablesSha8(layout);
  return identity.layoutSha8 === layoutSha8
    ? identity
    : {...identity, layoutSha8};
}
// @ai-end

function assetSha256(file: DkDbAssetFile): string {
  const sha256 = REWAYAH_DATA_MANIFEST[file];
  if (!sha256) {
    throw new Error(
      `[DigitalKhatt] ${file} has no entry in rewayahDataManifest.ts. ` +
        `Run: node scripts/rewayah/gen-manifest.mjs`,
    );
  }
  return sha256;
}

/**
 * Identity of the data a rewayah loads in this build (from the bundled
 * manifest), whether or not it is loaded. Null for rewayat without DK data.
 * @ai `layout`: the line layout of the pages (mushafLineLayout.ts); the words
 * are the same on every one.
 */
export function getRewayahDataIdentity(
  rewayah: RewayahId,
  layout: MushafLineLayout = '1421', // @ai
): DKDataIdentity | null {
  const cfg = REWAYAH_DATA[rewayah];
  if (!cfg) return null;
  // @ai-start
  return makeDataIdentity(
    rewayah,
    assetSha256(cfg.wordsAssetFile).slice(0, SHA8_LENGTH),
    layoutTablesSha8(layout),
  );
  // @ai-end
}

/**
 * dataIdentityKey(getRewayahDataIdentity(rewayah, layout)), or null.
 * @ai `layout` as in getRewayahDataIdentity.
 */
export function getRewayahDataIdentityKey(
  rewayah: RewayahId,
  layout: MushafLineLayout = '1421', // @ai
): string | null {
  const identity = getRewayahDataIdentity(rewayah, layout); // @ai
  return identity ? dataIdentityKey(identity) : null;
}

// @ai-start
/** First 8 hex chars of the IndoPak words DB's sha256. */
function indopakSha8(): string {
  return assetSha256(INDOPAK_TEXT.assetFile).slice(0, SHA8_LENGTH);
}

/**
 * Identity key of the page text renderer dk_indopak draws in this build
 * (Hafs with the IndoPak words, on that renderer's line layout
 * (lineLayoutFor): IndoPak's own pages while INDOPAK_OWN_PAGES is true, the
 * 1421H print's otherwise), whether or not it is loaded: the key the layouts
 * of that text are kept under.
 */
export function getIndoPakTextIdentityKey(): string {
  const hafs = getRewayahDataIdentity(
    'hafs',
    lineLayoutFor('dk_indopak', 'hafs'),
  );
  if (!hafs) throw new Error('[DigitalKhatt] No Hafs data bundled');
  return dataIdentityKey({...hafs, indopakSha8: indopakSha8()});
}
// @ai-end

/** Asset basenames of every bundled DK DB (the manifest's key set). */
export function getBundledDkDbAssetFiles(): string[] {
  return Object.keys(DK_DB_ASSETS);
}

/**
 * Current content-addressed on-device name for every DB base the app uses
 * (`dk_words_warsh` → `dk_words_warsh.<sha8>.db`). Throws if
 * a base would map to two different assets.
 */
export function getCurrentDbNamesByBase(): Map<string, string> {
  const byBase = new Map<string, string>();
  for (const cfg of Object.values(REWAYAH_DATA)) {
    if (!cfg) continue;
    const base = dbBaseName(cfg.wordsDbName);
    const name = contentAddressedDbName(
      cfg.wordsDbName,
      assetSha256(cfg.wordsAssetFile),
    );
    const existing = byBase.get(base);
    if (existing !== undefined && existing !== name) {
      throw new Error(
        `[DigitalKhatt] On-device DB base "${base}" maps to two assets`,
      );
    }
    byBase.set(base, name);
  }
  // @ai-start
  // The IndoPak words of renderer dk_indopak, like a rewayah's words.
  byBase.set(
    dbBaseName(INDOPAK_TEXT.dbName),
    contentAddressedDbName(
      INDOPAK_TEXT.dbName,
      assetSha256(INDOPAK_TEXT.assetFile),
    ),
  );
  // @ai-end
  // @ai-start
  // The auxiliary DBs too, so stale-copy sweeps and resetDatabases cover
  // their old copies. One without a manifest entry is left out instead of
  // stopping the sweeps of every words copy; readAuxDb reports it.
  for (const cfg of Object.values(AUX_DB_DATA)) {
    const sha256 = REWAYAH_DATA_MANIFEST[cfg.assetFile];
    if (!sha256) continue;
    const base = dbBaseName(cfg.dbName);
    const name = contentAddressedDbName(cfg.dbName, sha256);
    const existing = byBase.get(base);
    if (existing !== undefined && existing !== name) {
      throw new Error(
        `[DigitalKhatt] On-device DB base "${base}" maps to two assets`,
      );
    }
    byBase.set(base, name);
  }
  // @ai-end
  return byBase;
}

// @ai-start
/** First 8 hex chars of an auxiliary DB's sha256: its data version. */
export function getAuxDbIdentity(id: DkAuxDbId): string {
  return assetSha256(AUX_DB_DATA[id].assetFile).slice(0, SHA8_LENGTH);
}

/** sha256 of a bundled Digital Khatt DB asset (the generated manifest), or
 *  null when the manifest has no such file. */
export function getBundledAssetSha256(file: string): string | null {
  return REWAYAH_DATA_MANIFEST[file] ?? null;
}
// @ai-end

/**
 * getCurrentDbNamesByBase() plus each retired base with an empty current name,
 * which makes every copy of it stale (selectStaleDbFiles).
 */
function sweepNamesByBase(): Map<string, string> {
  const byBase = getCurrentDbNamesByBase();
  for (const base of RETIRED_DB_BASES) byBase.set(base, '');
  return byBase;
}

interface BundledDbSpec {
  name: string; // content-addressed on-device file name
  base: string; // e.g. dk_words_warsh
  assetId: number;
  assetFile: DkDbAssetFile;
  sha8: string;
  table: 'words' | 'slots'; // @ai: a table every good copy has
}

function bundledDbSpec(
  dbName: string,
  assetFile: DkDbAssetFile,
  table: BundledDbSpec['table'] = 'words', // @ai
): BundledDbSpec {
  const sha256 = assetSha256(assetFile);
  return {
    name: contentAddressedDbName(dbName, sha256),
    base: dbBaseName(dbName),
    assetId: DK_DB_ASSETS[assetFile],
    assetFile,
    sha8: sha256.slice(0, SHA8_LENGTH),
    table, // @ai
  };
}

// File URI of expo-sqlite's default database directory (expo-file-system
// wants a file:// URI; expo-sqlite reports a plain path). Both point at
// <Documents>/SQLite on iOS and <filesDir>/SQLite on Android.
function sqliteDirectoryUri(): string | null {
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

async function deleteDatabaseQuietly(name: string): Promise<void> {
  try {
    await SQLite.deleteDatabaseAsync(name);
  } catch {
    // Missing (nothing to delete) or still open (SQLite refuses; leave it).
  }
}

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

// ── Errors and load states ──────────────────────────────────────────────────

/**
 * switchRewayah(rewayah) was overtaken by a newer request for a different
 * rewayah before it committed. Nothing failed; the newer request decides the
 * active rewayah. Callers should ignore it (see isRewayahSwitchSuperseded).
 */
export class RewayahSwitchSupersededError extends Error {
  readonly requested: RewayahId;
  readonly supersededBy: RewayahId;

  constructor(requested: RewayahId, supersededBy: RewayahId) {
    super(
      `[DigitalKhatt] Switch to "${requested}" superseded by "${supersededBy}"`,
    );
    this.name = 'RewayahSwitchSupersededError';
    this.requested = requested;
    this.supersededBy = supersededBy;
    Object.setPrototypeOf(this, RewayahSwitchSupersededError.prototype);
  }
}

export function isRewayahSwitchSuperseded(
  error: unknown,
): error is RewayahSwitchSupersededError {
  return (
    error instanceof RewayahSwitchSupersededError ||
    (error instanceof Error && error.name === 'RewayahSwitchSupersededError')
  );
}

/** A rewayah's DB could not be read, even after deleting and re-importing it. */
export class RewayahLoadError extends Error {
  readonly rewayah: RewayahId;
  readonly reason: unknown;

  constructor(rewayah: RewayahId, reason: unknown) {
    const detail = errorMessage(reason);
    super(`[DigitalKhatt] Could not load rewayah "${rewayah}": ${detail}`);
    this.name = 'RewayahLoadError';
    this.rewayah = rewayah;
    this.reason = reason;
    Object.setPrototypeOf(this, RewayahLoadError.prototype);
  }
}

/**
 * Whether a rewayah's words can be read right now:
 * - 'ready': in memory (active main cache or a side cache);
 * - 'loading': a load that will provide it is in flight (or, before the first
 *   commit, initialization will decide whether it becomes the active one);
 * - 'error': the last load failed (sticky until a new explicit request);
 * - 'idle': not loaded and not loading; call ensureRewayahLoaded();
 * - 'unavailable': no DK text data is bundled for this rewayah.
 */
export type RewayahLoadState =
  | 'ready'
  | 'loading'
  | 'error'
  | 'idle'
  | 'unavailable';

// ── Row → cache builders ────────────────────────────────────────────────────

interface MainSnapshot {
  rewayah: RewayahId;
  words: WordStore; // @ai: read on demand (WordStore)
  identity: DKDataIdentity;
}

interface MainWaiter {
  // null: settle on the next commit of whatever rewayah wins (initialize).
  target: RewayahId | null;
  resolve: () => void;
  reject: (error: unknown) => void;
}

// @ai-start
// `table` is the spec's: words for the words DBs, slots for the readings
// index (an auxiliary DB read through readAuxDb).
async function hasTable(
  db: SQLite.SQLiteDatabase,
  table: BundledDbSpec['table'],
): Promise<boolean> {
  // A damaged file throws here; treat that like a missing table so the asset
  // is re-imported.
  const row = await db
    .getFirstAsync<{
      name: string;
    }>(`SELECT name FROM sqlite_master WHERE type='table' AND name='${table}';`)
    .catch(() => null);
  return row != null;
}
// @ai-end

// @ai-start
/** The generated verse index, after the checks on a copy of a words table. */
async function checkedVerseIndex(
  db: SQLite.SQLiteDatabase,
): Promise<VerseIndex> {
  const index = loadVerseIndex();
  await checkWordsTable(db, index);
  return index;
}
// @ai-end

// Background work (worker loop, stale-copy sweeps) handles its own errors;
// this only keeps an unexpected bug from becoming an unhandled rejection.
function runInBackground(label: string, task: Promise<unknown>): void {
  task.catch(error => {
    console.error(`[DigitalKhattDataService] ${label} failed:`, error);
  });
}

type RewayahChangeListener = (rewayah: RewayahId) => void;
type CacheChangeListener = () => void;
type LineLayoutChangeListener = (layout: MushafLineLayout) => void; // @ai

export class DigitalKhattDataService {
  // Main cache: the active rewayah (what the mushaf renders). Replaced as a
  // whole by swapMain(); never cleared or partially filled in place.
  // @ai: its words are a WordStore, read on demand.
  private words: WordStore | null = null;
  private mainTextFailed = false; // @ai: see announceMainCommit
  // @ai-start
  // The layout is fixed build-time data, built on first use (layout), once
  // for each line layout (mushafLineLayout.ts). The pages are set on the line
  // layout of the font in the settings store with the committed rewayah,
  // settled with the page text (settleServing): on first use
  // (servedLineLayout), then at each store change and each commit.
  private layouts = new Map<MushafLineLayout, MushafLayout>();
  private lineLayout: MushafLineLayout | null = null;
  private lineLayoutListeners: Set<LineLayoutChangeListener> = new Set();
  // @ai-end
  private currentRewayah: RewayahId = 'hafs';
  private rewayahListeners: Set<RewayahChangeListener> = new Set();
  // Monotonic version for reactive consumers (useRewayahWords via
  // useSyncExternalStore) and for derived caches keyed by it. Bumped on every
  // cache-content change: each main-cache commit (initial load and every
  // switch), each side-cache load or failed load, and resetDatabases.
  private cacheVersion = 0;
  private cacheListeners: Set<CacheChangeListener> = new Set();
  // @ai-start
  // The WordStore of each open rewayah (wordStores.ts): the active one, the
  // one active before a switch, and those other surfaces read without
  // changing currentRewayah (the player shows a reciter's rewayah; side
  // loads, ensureRewayahLoaded).
  private stores = new WordStores(rewayah => this.openWordStore(rewayah));
  // @ai-end
  private sideLoading: Map<RewayahId, Promise<void>> = new Map();
  private _initialized = false;
  private _initializing: Promise<void> | null = null;

  // Identity of the main cache: its words DB and the generated tables.
  private activeIdentity: DKDataIdentity | null = null;
  // Main-cache load queue. `desiredRewayah` is the latest requested rewayah
  // (null when nothing is pending); one worker loads it, and commits only if
  // it is still the latest request when the load finishes.
  private desiredRewayah: RewayahId | null = null;
  private mainWaiters: MainWaiter[] = [];
  private mainWorkerRunning = false;
  private mainOutcomeListeners: (() => void)[] = [];
  private loadErrors: Map<RewayahId, unknown> = new Map();
  // Per-DB-name operation chain: imports, opens and deletes of one file never
  // overlap, so concurrent loaders cannot collide.
  private dbLocks: Map<string, Promise<void>> = new Map();
  private openDbCounts: Map<string, number> = new Map();
  private sweptBases: Set<string> = new Set();
  private sweepsInFlight: Map<string, Promise<void>> = new Map(); // @ai
  // On-device copies whose bytes matched the bundled asset this session.
  private verifiedCopies: Set<string> = new Set(); // @ai
  // Bumped by resetDatabases so in-flight loads drop their results.
  private epoch = 0;
  // @ai-start
  // The saved rewayah a startup fallback to Hafs stands in for, recorded in
  // the settings store by the Hafs commit (runInitialLoad, swapMain).
  private pendingFallbackFrom: RewayahId | null = null;
  // @ai-end
  // @ai-start
  // The IndoPak page text (see INDOPAK_TEXT): its words while renderer
  // dk_indopak wants them, their load, the error of the last failed load or
  // read (kept until the renderer is chosen again, so a broken copy is not
  // read in a loop), and whether the page lines draw them now. They are
  // drawn only once loaded. Until then IndoPak's own lines wait for them
  // (isPageTextPending) and the 1421H lines draw the rewayah's words. After
  // a failed load or read, and whenever the IndoPak words are not wanted,
  // the page lines draw the rewayah's words.
  private indopak: WordStore | null = null;
  private indopakLoading: Promise<void> | null = null;
  private indopakError: unknown = null;
  private indopakServed = false;
  private indopakCloses = new Set<Promise<void>>();
  // Set while a main commit runs: the settings store changes inside it
  // (swapMain), and the commit announces what its settles changed
  // (announceMainCommit).
  private committing = false;
  // @ai-end
  // @ai-start
  // What the pages serve, settled together (settleServing): the line layout
  // (lineLayout, null until the first settle), the text drawn
  // (indopakServed), and whether IndoPak's own lines wait for the IndoPak
  // words. Settled lazily, on first use, so the store is not read at
  // construction: the first settle is not a change.
  private indopakPending = false;
  private servingChanges = {layout: false, text: false, pending: false};
  // initialize() has run: store changes load or close the IndoPak words.
  private followsRenderer = false;
  // @ai-end

  // @ai-start
  constructor() {
    // The pages follow the font and the renderer (onServingInputs), the
    // persisted one included, which arrives when the store hydrates. This is
    // the only store subscription. Guarded: a stand-in settings store (tests)
    // may only offer getState.
    if (typeof useMushafSettingsStore?.subscribe === 'function') {
      useMushafSettingsStore.subscribe(() => this.onServingInputs());
    }
  }
  // @ai-end

  get initialized(): boolean {
    return this._initialized;
  }

  // @ai-start
  /**
   * The text the page lines draw: 'indopak' while the reader shows Hafs
   * under renderer dk_indopak and the IndoPak words have loaded, else
   * 'uthmani' (the rewayah's words). A page draws 'indopak' in the IndoPak
   * face and nothing else in it. Changes notify like a commit: the cache
   * version and the layout identity key change, onRewayahChange listeners
   * run, then cache subscribers.
   */
  get pageText(): DkPageText {
    return this.indopakServed ? 'indopak' : 'uthmani';
  }
  // @ai-end

  /**
   * The rewayah whose text the main cache serves. Changes only when a load
   * commits; while a switch is loading it still names the previous rewayah.
   */
  get rewayah(): RewayahId {
    return this.currentRewayah;
  }

  /**
   * The rewayah a main-cache load is fetching right now, or null when the
   * active rewayah is final.
   */
  get pendingRewayah(): RewayahId | null {
    if (!this.mainWorkerRunning || this.desiredRewayah === null) return null;
    if (this._initialized && this.desiredRewayah === this.currentRewayah) {
      return null;
    }
    return this.desiredRewayah;
  }

  get isSwitching(): boolean {
    return this.pendingRewayah !== null;
  }

  /**
   * Fires synchronously inside each commit that changes the active rewayah
   * (including the first commit when it is not Hafs), and inside the commit
   * that reloads it after a failed read (@ai), after the maps are swapped and
   * before cache subscribers are notified.
   * @ai Also when the page text changes (pageText), with the rewayah shown.
   */
  onRewayahChange(listener: RewayahChangeListener): () => void {
    this.rewayahListeners.add(listener);
    return () => this.rewayahListeners.delete(listener);
  }

  // @ai-start
  /**
   * The line layout the pages are set on (mushafLineLayout.ts): that of the
   * font in the settings store with the committed rewayah (lineLayoutFor).
   * Madani 1441 is set on the 1441H print's lines, IndoPak with Hafs on
   * IndoPak's own, every other font on the 1421H print's. Settled with the
   * page text (settleServing): it changes with a font choice, or with a
   * commit (a rewayah that IndoPak's pages do not serve).
   */
  get servedLineLayout(): MushafLineLayout {
    return this.lineLayout ?? this.settleServing();
  }

  /** True while IndoPak's own lines wait for the IndoPak words (neither
   *  loaded nor failed): the pages draw a placeholder, so no Uthmani words are
   *  drawn on those lines. Never on the Madani lines. */
  get isPageTextPending(): boolean {
    if (this.lineLayout === null) this.settleServing();
    return this.indopakPending;
  }

  /** How the served pages are numbered (mushafLineLayout.ts). */
  get servedPageEdition(): PageEdition {
    return EDITION_OF_LAYOUT[this.servedLineLayout];
  }

  /** Pages of the served edition: 604 or 610. */
  getPageCount(): number {
    return PAGE_COUNT[this.servedPageEdition];
  }

  /**
   * Fires synchronously when the pages change line layout: a font choice, or
   * a commit (a rewayah that IndoPak's pages do not serve). It runs after the
   * cache version is bumped and before cache subscribers are notified, as
   * onRewayahChange does in a commit, and before the onRewayahChange
   * listeners when both run.
   */
  onLineLayoutChange(listener: LineLayoutChangeListener): () => void {
    this.lineLayoutListeners.add(listener);
    return () => this.lineLayoutListeners.delete(listener);
  }

  /** Settles what the pages serve from the renderer and the committed rewayah,
   *  records what changed, and returns the line layout. Notifies no one. */
  private settleServing(): MushafLineLayout {
    // The first settle (no line layout yet) is not a change: nothing was set
    // on any lines before it.
    const first = this.lineLayout === null;
    const layout = lineLayoutFor(
      useMushafSettingsStore.getState().mushafRenderer,
      this.currentRewayah,
    );
    if (layout !== this.lineLayout) {
      if (!first) this.servingChanges.layout = true;
      this.lineLayout = layout;
    }
    // Always: a snapshot's identity names the lines at load time.
    if (this.activeIdentity) {
      this.activeIdentity = withLineLayout(this.activeIdentity, layout);
    }
    const wanted = this.wantsIndoPakText();
    const served =
      this.activeIdentity !== null &&
      wanted &&
      this.indopak !== null &&
      !this.indopak.hasFailed;
    if (served !== this.indopakServed) {
      this.indopakServed = served;
      this.servingChanges.text = true;
    }
    // Only IndoPak's own lines wait for its words. On the 1421H lines (with
    // INDOPAK_OWN_PAGES false) the Uthmani words are drawn meanwhile, as before
    // IndoPak had its own pages.
    const pending =
      wanted && !served && this.indopakError === null && layout === 'indopak';
    if (pending !== this.indopakPending) {
      this.indopakPending = pending;
      if (!first) this.servingChanges.pending = true;
    }
    return layout;
  }

  private takeServingChanges(): {
    layout: boolean;
    text: boolean;
    pending: boolean;
  } {
    const changes = this.servingChanges;
    this.servingChanges = {layout: false, text: false, pending: false};
    return changes;
  }

  /** Outside a commit: one bump, the layout listeners if the lines changed,
   *  the rewayah listeners if the text changed, then one notify. */
  private announceServing(): void {
    const c = this.takeServingChanges();
    if (!c.layout && !c.text && !c.pending) return;
    this.cacheVersion += 1;
    if (c.layout) this.runLineLayoutListeners();
    if (c.text) this.runRewayahListeners();
    this.notifyCacheListeners();
  }

  // Announces a change of the line layout to the onLineLayoutChange
  // listeners (they clear the line-text and layout caches).
  private runLineLayoutListeners(): void {
    const layout = this.servedLineLayout;
    for (const listener of [...this.lineLayoutListeners]) {
      try {
        listener(layout);
      } catch (error) {
        console.error(
          '[DigitalKhattDataService] Line layout listener threw:',
          error,
        );
      }
    }
  }
  // @ai-end

  // Bound to the instance so useSyncExternalStore receives a stable reference.
  subscribeCacheChanges = (listener: CacheChangeListener): (() => void) => {
    this.cacheListeners.add(listener);
    return () => {
      this.cacheListeners.delete(listener);
    };
  };

  // Referentially stable snapshot getter; returns a number, so
  // useSyncExternalStore's default shallow compare is correct.
  getCacheVersion = (): number => this.cacheVersion;

  /** Asset identity of the text the main cache serves; null before init.
   *  @ai With `indopakSha8` while the page lines draw the IndoPak text. */
  getDataIdentity(): DKDataIdentity | null {
    // @ai-start
    if (!this.activeIdentity || !this.indopakServed) return this.activeIdentity;
    return {...this.activeIdentity, indopakSha8: indopakSha8()};
    // @ai-end
  }

  /**
   * Key for caches derived from the main cache's text (page layouts):
   * `<rewayah>@<wordsSha8>.<layoutSha8>` (plus `.<basmalaVersion>` for a
   * rewayah with its own basmala lines), or null before the first load.
   * Changes exactly when the served text changes.
   *
   * @ai Also null from the moment a read of the main words fails and until
   * they load again, so the memos keyed by it compute again after the reload,
   * and a layout with words missing is not filed. (A blank line gives an
   * unusable layout, but a line that a chunk boundary cuts gives a usable one.)
   */
  getLayoutIdentityKey(): string | null {
    if (!this.words || this.words.hasFailed) return null; // @ai
    // @ai-start
    // The same for the IndoPak words while the page lines draw them.
    if (this.indopakServed && (!this.indopak || this.indopak.hasFailed)) {
      return null;
    }
    const identity = this.getDataIdentity();
    return identity ? dataIdentityKey(identity) : null;
    // @ai-end
  }

  private notifyCacheChange(): void {
    this.cacheVersion += 1;
    this.notifyCacheListeners();
  }

  private notifyCacheListeners(): void {
    for (const listener of [...this.cacheListeners]) {
      try {
        listener();
      } catch (error) {
        console.error('[DigitalKhattDataService] Cache listener threw:', error);
      }
    }
  }

  async initialize(): Promise<void> {
    if (this._initialized) return;
    if (this._initializing) return this._initializing;
    this.followsRenderer = true; // @ai

    // Defensive normalization: the store's persisted value may still be a
    // pre-canonical slug (e.g. "qaloon") if the user is on a build whose
    // persist version was bumped without running migratePersistedId, or
    // whose AsyncStorage retained a broken intermediate write. Run the
    // migrator here so the service never trusts an invalid slug, and
    // write the corrected value back to the store so every other reader
    // picks up the fix.
    const rawRewayah = useMushafSettingsStore.getState().rewayah;
    const normalized = migratePersistedId(rawRewayah as unknown as string);
    if (normalized !== rawRewayah) {
      useMushafSettingsStore.getState().setRewayah(normalized);
    }
    const init = this.runInitialLoad(normalized);
    this._initializing = init;
    init.catch(error => {
      console.error('[DigitalKhattDataService] Initialization failed:', error);
      if (this._initializing === init) this._initializing = null;
    });
    return init;
  }

  private async runInitialLoad(persisted: RewayahId): Promise<void> {
    const epoch = this.epoch;
    let target = persisted;
    if (!REWAYAH_DATA[target]) {
      console.warn(
        `[DigitalKhattDataService] No text data bundled for "${target}"; starting with Hafs`,
      );
      target = 'hafs';
    }
    // @ai-start
    // Rewayat whose load failed during this startup.
    const failed = new Set<RewayahId>();
    try {
      for (;;) {
        try {
          // Settles on the first commit, whichever rewayah wins: a switch
          // requested meanwhile (e.g. opening a bookmark) takes precedence.
          await this.requestMain(target, true);
          return;
        } catch (error) {
          if (this._initialized || epoch !== this.epoch) throw error;
          failed.add(
            error instanceof RewayahLoadError ? error.rewayah : target,
          );
          const saved = this.savedRewayah();
          if (!failed.has(saved)) {
            // What failed was a switch requested during startup (its caller
            // reports that), not the saved rewayah: load the saved one.
            target = saved;
            this.pendingFallbackFrom = null;
            continue;
          }
          if (failed.has('hafs')) throw error;
          // A blank mushaf on every launch is worse than reading Hafs: fall
          // back and keep the failure visible through getRewayahLoadState /
          // getRewayahLoadError. The reader's saved rewayah is kept: the
          // Hafs commit records the fallback (swapMain), so the store goes on
          // persisting the saved rewayah (the next launch tries it again)
          // and the notice it triggers never claims Hafs before Hafs is on
          // screen, or when Hafs cannot be loaded either.
          console.warn(
            `[DigitalKhattDataService] Could not load "${saved}" at startup; falling back to Hafs`,
            error,
          );
          target = 'hafs';
          this.pendingFallbackFrom = saved;
        }
      }
    } finally {
      this.pendingFallbackFrom = null;
    }
    // @ai-end
  }

  // @ai-start
  // The rewayah the settings store keeps for the reader (labels read it; it
  // is persisted), or Hafs when it has no bundled text.
  private savedRewayah(): RewayahId {
    const saved = useMushafSettingsStore.getState().rewayah;
    return REWAYAH_DATA[saved] ? saved : 'hafs';
  }
  // @ai-end

  /**
   * Dev-only: delete every runtime SQLite copy this service manages (current
   * and stale content-addressed names of the per-rewayah words DBs, and any
   * copy of a RETIRED_DB_BASES DB, such as the layout DB of older releases)
   * and drop all caches. On next launch the assets are re-imported from
   * source. Pair with `mushafLayoutCacheService.clearAll()` in dev tooling.
   */
  async resetDatabases(): Promise<void> {
    this.epoch += 1;
    const resetError = new Error('[DigitalKhattDataService] Databases reset');
    const waiters = this.mainWaiters;
    this.mainWaiters = [];
    for (const waiter of waiters) waiter.reject(resetError);
    this.desiredRewayah = null;
    this._initialized = false;
    this._initializing = null;
    this.words = null; // @ai
    this.activeIdentity = null;
    this.sideLoading.clear();
    this.loadErrors.clear();
    this.sweptBases.clear();
    this.sweepsInFlight.clear(); // @ai
    this.verifiedCopies.clear(); // @ai
    // @ai-start
    this.indopakServed = false;
    this.indopakError = null;
    const indopakLoading = this.indopakLoading;
    this.indopakLoading = null;
    this.closeIndoPak();
    // @ai-end
    // @ai: open words connections close before their files are deleted.
    await this.stores.closeAll();
    // @ai-start
    // An IndoPak load still running closes what it opened (epoch).
    await indopakLoading;
    await Promise.all(this.indopakCloses);
    // @ai-end

    const currentByBase = sweepNamesByBase();
    const names = new Set<string>();
    for (const [base, current] of currentByBase) {
      if (current) names.add(current);
      names.add(`${base}${DB_EXTENSION}`);
    }
    try {
      const dir = sqliteDirectoryUri();
      const listing = dir ? await FileSystem.readDirectoryAsync(dir) : [];
      // An empty "current" name makes every copy of each base eligible.
      const everything = new Map([...currentByBase.keys()].map(b => [b, '']));
      for (const file of selectStaleDbFiles(listing ?? [], everything)) {
        names.add(file);
      }
    } catch {
      // Listing failed; the explicit names above still get deleted.
    }
    for (const name of names) await deleteDatabaseQuietly(name);
    // @ai-start
    // What the pages serve now that nothing is loaded: IndoPak's own lines
    // wait again while the IndoPak words are wanted. The notify below
    // announces it.
    this.settleServing();
    this.takeServingChanges();
    // @ai-end
    // Caches wiped; surface that to consumers so they don't hold onto stale
    // word arrays.
    this.notifyCacheChange();
  }

  /**
   * Make `rewayah` the active (main-cache) rewayah.
   *
   * - Serialized, latest request wins: a request overtaken by a request for a
   *   different rewayah rejects with RewayahSwitchSupersededError (callers
   *   should ignore it: isRewayahSwitchSuperseded). Repeated requests for the
   *   pending rewayah share its outcome.
   * - Atomic: the words (and the layout, if it differs) are read into fresh
   *   maps; `rewayah`, every map and the data identity flip together in one
   *   synchronous commit, which then syncs the settings store, runs
   *   onLineLayoutChange listeners if the lines changed (@ai), onRewayahChange
   *   listeners and notifies cache subscribers. Readers never see a
   *   half-cleared cache and `rewayah` never names unloaded text.
   * - On failure (after one delete + re-import of the on-device copy) the
   *   previous rewayah stays active and intact, getRewayahLoadState(rewayah)
   *   becomes 'error', and the promise rejects with RewayahLoadError.
   */
  async switchRewayah(rewayah: RewayahId): Promise<void> {
    requireRewayahAssets(rewayah);
    return this.requestMain(rewayah, false);
  }

  private requestMain(target: RewayahId, anyOutcome: boolean): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      if (anyOutcome) {
        // initialize(): a switch already requested keeps precedence.
        if (this.desiredRewayah === null) this.desiredRewayah = target;
        this.mainWaiters.push({target: null, resolve, reject});
        runInBackground('Main-cache worker', this.runMainWorker());
        return;
      }
      if (this.desiredRewayah !== target) this.supersedeMainWaiters(target);
      if (this._initialized && target === this.currentRewayah) {
        // Already active: nothing to load or wait for. A load still running
        // for another rewayah is now superseded and discarded when it ends.
        this.desiredRewayah = this.mainWorkerRunning ? target : null;
        resolve();
        return;
      }
      this.desiredRewayah = target;
      this.mainWaiters.push({target, resolve, reject});
      runInBackground('Main-cache worker', this.runMainWorker());
    });
  }

  private supersedeMainWaiters(target: RewayahId): void {
    const kept: MainWaiter[] = [];
    for (const waiter of this.mainWaiters) {
      if (waiter.target !== null && waiter.target !== target) {
        waiter.reject(new RewayahSwitchSupersededError(waiter.target, target));
      } else {
        kept.push(waiter);
      }
    }
    this.mainWaiters = kept;
  }

  private settleMainWaiters(target: RewayahId, error: unknown | null): void {
    const kept: MainWaiter[] = [];
    for (const waiter of this.mainWaiters) {
      if (waiter.target !== null && waiter.target !== target) {
        kept.push(waiter);
      } else if (error === null) {
        waiter.resolve();
      } else {
        waiter.reject(error);
      }
    }
    this.mainWaiters = kept;
  }

  private flushMainOutcomeListeners(): void {
    const listeners = this.mainOutcomeListeners;
    this.mainOutcomeListeners = [];
    for (const listener of listeners) listener();
  }

  // Resolves after the next main-cache load attempt finishes (committed,
  // failed or superseded). Never rejects.
  private waitForMainOutcome(): Promise<void> {
    return new Promise<void>(resolve => {
      this.mainOutcomeListeners.push(resolve);
    });
  }

  private async runMainWorker(): Promise<void> {
    if (this.mainWorkerRunning) return;
    this.mainWorkerRunning = true;
    try {
      while (this.mainWaiters.length > 0) {
        const target = this.desiredRewayah ?? this.currentRewayah;
        if (this._initialized && target === this.currentRewayah) {
          this.desiredRewayah = null;
          this.settleMainWaiters(target, null);
          if (this.mainWaiters.length > 0) {
            // Only waiters for another rewayah remain (queued from inside a
            // listener); serve the newest of them.
            this.desiredRewayah =
              this.mainWaiters[this.mainWaiters.length - 1].target;
          }
          continue;
        }

        const epoch = this.epoch;
        // @ai: its store stays open until the commit makes it the active one.
        const release = this.stores.retain(target);
        let snapshot: MainSnapshot | null = null;
        let failure: unknown = null;
        try {
          snapshot = await this.loadMainSnapshot(target);
          // @ai A read of its words failed (the store is dropped a microtask
          // later), before this load or while it ran. A commit would serve
          // empty words as ready, with no retry.
          if (snapshot.words.hasFailed) {
            const {dbName} = snapshot.words;
            snapshot = null;
            throw new Error(`Reading ${dbName} failed before the commit`);
          }
        } catch (error) {
          failure = error;
        }

        try {
          // resetDatabases ran meanwhile and already rejected the waiters.
          if (epoch !== this.epoch) continue;
          // Superseded: the newer request's waiter is queued; loop to it.
          if ((this.desiredRewayah ?? this.currentRewayah) !== target) continue;
          if (!snapshot) {
            this.desiredRewayah = null;
            this.loadErrors.set(target, failure);
            console.error(
              `[DigitalKhattDataService] Loading "${target}" failed; keeping "${this.currentRewayah}"`,
              failure,
            );
            this.settleMainWaiters(
              target,
              new RewayahLoadError(target, failure),
            );
            // The error state is observable (getRewayahLoadState).
            this.notifyCacheChange();
            continue;
          }
          const firstCommit = !this._initialized;
          const prevRewayah = this.currentRewayah;
          // @ai-start
          // The commit settles what the pages serve (swapMain) and announces
          // it (announceMainCommit); the settings store changes inside it.
          this.committing = true;
          try {
            this.swapMain(snapshot);
            this.desiredRewayah = null;
            // Settle before announcing, so a switch requested from inside a
            // listener cannot reject this (already committed) request as
            // superseded.
            this.settleMainWaiters(target, null);
            this.announceMainCommit(prevRewayah);
          } finally {
            this.committing = false;
          }
          // The IndoPak words load or close as the committed rewayah and
          // the renderer want.
          this.onServingInputs();
          // @ai-end
          if (firstCommit) {
            // Reclaim space from copies of every base, including rewayat this
            // session may never open (older releases' unversioned files).
            runInBackground('Stale-copy sweep', this.sweepStaleCopies('all'));
          }
        } finally {
          release(); // @ai
          this.flushMainOutcomeListeners();
        }
      }
    } finally {
      this.mainWorkerRunning = false;
      if (this._initialized && this.desiredRewayah === this.currentRewayah) {
        this.desiredRewayah = null;
      }
    }
  }

  private async loadMainSnapshot(target: RewayahId): Promise<MainSnapshot> {
    const cfg = requireRewayahAssets(target);
    const wordsSpec = bundledDbSpec(cfg.wordsDbName, cfg.wordsAssetFile);
    // @ai-start
    // The words are the rewayah's WordStore: the open one, or a new one,
    // checked inside the read (a copy that fails the checks is deleted,
    // re-imported and read again like any unreadable copy).
    const words = await this.stores.load(target);
    console.log(
      `[DigitalKhattDataService] Loaded ${target}: ${words.wordCount} words, ${words.index.keys.length} verses`,
    );
    // The IndoPak words first, when they are to be drawn: the commit then
    // draws them at once, not the Uthmani words for a moment. A failed load
    // leaves the Uthmani words (loadIndoPak never rejects).
    if (this.wantsIndoPakText(target)) await this.loadIndoPak();
    // @ai-end
    return {
      rewayah: target,
      words,
      identity: makeDataIdentity(
        target,
        wordsSpec.sha8,
        layoutTablesSha8(this.servedLineLayout),
      ), // @ai
    };
  }

  // The only place the main cache changes after a load. Synchronous, so no
  // reader can observe a mix of old and new maps. announceMainCommit() must
  // follow in the same synchronous block.
  private swapMain(next: MainSnapshot): void {
    this.words = next.words; // @ai
    this.currentRewayah = next.rewayah;
    this.activeIdentity = next.identity; // @ai: settleServing names the lines
    this._initialized = true;
    // @ai-start
    // The lines and the page text follow the rewayah committed, before the
    // store writes below: no store subscriber sees the old lines or the
    // IndoPak text with the new words. The identity takes the lines served
    // (they may have changed while it loaded). Committing: only recorded.
    this.settleServing();
    // @ai-end
    this.loadErrors.delete(next.rewayah);
    // @ai: the outgoing rewayah stays readable (e.g. the player still showing
    // a track in it), as the most recent store nothing shows.
    this.stores.setActive(next.rewayah);

    // @ai-start
    // A startup fallback is recorded here, by the Hafs commit itself: one
    // store update names the Hafs now served and keeps the saved rewayah to
    // persist, and the notice it triggers is true when it shows.
    const fallbackFrom = this.pendingFallbackFrom;
    this.pendingFallbackFrom = null;
    if (fallbackFrom !== null && next.rewayah === 'hafs') {
      useMushafSettingsStore.getState().startRewayahFallback(fallbackFrom);
    }
    // @ai-end
    // Keep the settings store in step with the text actually served (a no-op
    // when the caller already set it, or under qcf_v2 where the store pins
    // Hafs).
    const store = useMushafSettingsStore.getState();
    if (store.rewayah !== next.rewayah) store.setRewayah(next.rewayah);
  }

  // @ai-start
  // Bumps the cache version (so derived caches keyed by it are stale before
  // anyone runs), runs the onLineLayoutChange listeners if the commit changed
  // the lines, then the onRewayahChange listeners (they clear line-text and
  // layout caches and reload diff ranges) if the rewayah or the text changed
  // or a read failed, then wakes cache subscribers.
  // @ai-end
  private announceMainCommit(prevRewayah: RewayahId): void {
    this.cacheVersion += 1;
    const rewayah = this.currentRewayah;
    // @ai-start
    // The line-text and layout caches filled during a failed read have words
    // missing, and this commit serves the same rewayah again.
    const textFailed = this.mainTextFailed;
    this.mainTextFailed = false;
    // What this commit serves: the lines, and the IndoPak words or the
    // rewayah's. Settled in swapMain and, through the store subscription, at
    // each store change since; settled again here for a stand-in store
    // without subscribe (tests), whose changes reach no settle.
    this.settleServing();
    const c = this.takeServingChanges();
    if (c.layout) this.runLineLayoutListeners();
    if (prevRewayah !== rewayah || textFailed || c.text) {
      // @ai-end
      for (const listener of [...this.rewayahListeners]) {
        try {
          listener(rewayah);
        } catch (error) {
          console.error(
            '[DigitalKhattDataService] Rewayah listener threw:',
            error,
          );
        }
      }
    }
    this.notifyCacheListeners();
  }

  // ── Bundled DB access ─────────────────────────────────────────────────────

  private withDbLock<T>(name: string, task: () => Promise<T>): Promise<T> {
    const previous = this.dbLocks.get(name) ?? Promise.resolve();
    const run = previous.then(task);
    const tail = run.then(
      () => undefined,
      () => undefined,
    );
    this.dbLocks.set(name, tail);
    tail.then(() => {
      if (this.dbLocks.get(name) === tail) this.dbLocks.delete(name);
    });
    return run;
  }

  private isDbBusy(name: string): boolean {
    return this.dbLocks.has(name) || (this.openDbCounts.get(name) ?? 0) > 0;
  }

  private async openDb(name: string): Promise<SQLite.SQLiteDatabase> {
    // @ai A connection of its own. A store closes in the background, so a new
    // open of the same copy can overlap the close. With the shared connection,
    // that close, or the garbage collection of the old JS object (Android),
    // closes the native connection under the new store.
    const db = await SQLite.openDatabaseAsync(name, {useNewConnection: true});
    this.openDbCounts.set(name, (this.openDbCounts.get(name) ?? 0) + 1);
    return db;
  }

  private async closeDb(
    name: string,
    db: SQLite.SQLiteDatabase,
  ): Promise<void> {
    try {
      await db.closeAsync();
    } catch (error) {
      console.warn(`[DigitalKhattDataService] Closing ${name} failed:`, error);
    } finally {
      const count = (this.openDbCounts.get(name) ?? 1) - 1;
      if (count > 0) this.openDbCounts.set(name, count);
      else this.openDbCounts.delete(name);
    }
  }

  // Reads a bundled DB through its content-addressed on-device copy, under
  // the per-name lock. If the copy is missing it is imported; if reading fails
  // the copy is deleted, re-imported and read once more before giving up.
  // @ai: keepOpen leaves the connection open after a successful read (the
  // read hands it to a WordStore, which closes it).
  private readBundledDb<T>(
    spec: BundledDbSpec,
    read: (db: SQLite.SQLiteDatabase) => Promise<T>,
    keepOpen = false,
  ): Promise<T> {
    return this.withDbLock(spec.name, () =>
      this.readBundledDbLocked(spec, read, keepOpen),
    ).then(result => {
      runInBackground('Stale-copy sweep', this.sweepStaleCopies([spec.base]));
      return result;
    });
  }

  // @ai-start
  /**
   * Runs `read` on the verified on-device copy of an auxiliary DB: the
   * content-addressed copy is imported on first use, checked against the
   * bundled asset's md5 once per session, and deleted and re-imported once
   * when it cannot be read. The copy is opened for this call only, under the
   * same per-file lock as the words DBs, and closed afterwards. Rejects when
   * it stays unreadable (or `read` keeps throwing). Never touches the main
   * cache, the side caches or the cache version.
   */
  readAuxDb<T>(
    id: DkAuxDbId,
    read: (db: SQLite.SQLiteDatabase) => Promise<T>,
  ): Promise<T> {
    const cfg = AUX_DB_DATA[id];
    if (!cfg) {
      return Promise.reject(
        new Error(`[DigitalKhatt] Unknown auxiliary DB "${String(id)}"`),
      );
    }
    let spec: BundledDbSpec;
    try {
      spec = bundledDbSpec(cfg.dbName, cfg.assetFile, cfg.table);
    } catch (error) {
      return Promise.reject(error);
    }
    return this.readBundledDb(spec, read);
  }
  // @ai-end

  private async readBundledDbLocked<T>(
    spec: BundledDbSpec,
    read: (db: SQLite.SQLiteDatabase) => Promise<T>,
    keepOpen: boolean, // @ai
  ): Promise<T> {
    let lastError: unknown = null;
    for (let attempt = 1; attempt <= 2; attempt++) {
      if (attempt > 1) {
        const detail = errorMessage(lastError);
        console.warn(
          `[DigitalKhattDataService] ${spec.name} unreadable (${detail}); deleting and re-importing it`,
        );
        await deleteDatabaseQuietly(spec.name);
      }
      try {
        return await this.openAndRead(spec, read, keepOpen);
      } catch (error) {
        lastError = error;
      }
    }
    const detail = errorMessage(lastError);
    throw new Error(
      `${spec.name} (${spec.assetFile}) unreadable after re-import: ${detail}`,
    );
  }

  private async openAndRead<T>(
    spec: BundledDbSpec,
    read: (db: SQLite.SQLiteDatabase) => Promise<T>,
    keepOpen: boolean, // @ai
  ): Promise<T> {
    let db: SQLite.SQLiteDatabase | null = await this.openDb(spec.name);
    let imported = false; // @ai
    try {
      if (!(await hasTable(db, spec.table))) {
        // @ai: the spec's table (slots for the readings index), not always words.
        // First use of this data version (or a damaged copy): import the
        // bundled asset under its content-addressed name. Opening a missing
        // file created an empty one, which must go first: the import skips
        // existing files.
        await this.closeDb(spec.name, db);
        db = null;
        await deleteDatabaseQuietly(spec.name);
        // @ai-start
        // Make room first: copies this build never opens (an older release's
        // unversioned files, other data versions) go before the import, not
        // only after a successful load, so a nearly full device can still
        // take the current copy.
        await this.sweepStaleCopies('all');
        try {
          await SQLite.importDatabaseFromAssetAsync(spec.name, {
            assetId: spec.assetId,
          });
        } catch (error) {
          // A copy that ran out of space leaves a partial file behind; it
          // must not fill the disk until the next launch.
          await deleteDatabaseQuietly(spec.name);
          throw error;
        }
        // @ai-end
        db = await this.openDb(spec.name);
        // @ai-start
        if (!(await hasTable(db, spec.table))) {
          throw new Error(`table "${spec.table}" missing after import`);
        }
        // @ai-end
        imported = true; // @ai
      }
      await this.verifyCopy(spec, imported); // @ai
      const result = await read(db);
      if (keepOpen) db = null; // @ai: the WordStore owns it now.
      return result;
    } finally {
      if (db) await this.closeDb(spec.name, db);
    }
  }

  // @ai-start
  // Checks a copy's bytes against the bundled asset once per session. The
  // native import is a plain file copy (not atomic on Android), so an app
  // killed in the middle of it leaves a copy that still opens: SQLite fills
  // the missing end of the last page with zeros and the last words lose
  // marks without any error. A copy left by an earlier launch that does not
  // match throws, and readBundledDbLocked deletes and re-imports it. A copy
  // made from the bundled asset by this call cannot be cut short (a copy that
  // runs out of space throws), so a mismatch there points at the platform's
  // md5 instead and never blocks reading. Skipped when no md5 is reported.
  private async verifyCopy(
    spec: BundledDbSpec,
    freshImport: boolean,
  ): Promise<void> {
    if (this.verifiedCopies.has(spec.name)) return;
    const expected = REWAYAH_DATA_MD5[spec.assetFile];
    const dir = sqliteDirectoryUri();
    if (!expected || !dir) return;
    let md5: string | undefined;
    try {
      const info = await FileSystem.getInfoAsync(
        `${dir}${encodeURIComponent(spec.name)}`,
        {md5: true},
      );
      md5 = info.exists ? info.md5?.toLowerCase() : undefined;
    } catch (error) {
      console.warn(
        `[DigitalKhattDataService] Could not check ${spec.name}:`,
        error,
      );
      return;
    }
    if (!md5) return;
    if (md5 !== expected && !freshImport) {
      throw new Error(
        `${spec.name} does not match ${spec.assetFile} (md5 ${md5})`,
      );
    }
    if (md5 !== expected) {
      console.warn(
        `[DigitalKhattDataService] ${spec.name} was just imported but its md5 ${md5} is not ${expected}; reading it anyway`,
      );
    }
    this.verifiedCopies.add(spec.name);
  }
  // @ai-end

  // Deletes on-device copies of `bases` (or of every base) other than their
  // current content-addressed name: unversioned files from older releases and
  // copies of other data versions. Skips anything open or being imported.
  // Runs once per base per session; failures are retried on the next
  // successful open.
  private async sweepStaleCopies(
    bases: readonly string[] | 'all',
  ): Promise<void> {
    let currentByBase: Map<string, string>;
    try {
      currentByBase = sweepNamesByBase();
    } catch (error) {
      console.warn(
        '[DigitalKhattDataService] Stale-copy sweep skipped:',
        error,
      );
      return;
    }
    const requested = bases === 'all' ? [...currentByBase.keys()] : bases;
    // @ai-start
    // A sweep of the same base that is still running (another loader's) is
    // awaited too, so an import never starts before that space is free.
    const running = requested.flatMap(
      base => this.sweepsInFlight.get(base) ?? [],
    );
    const todo = requested.filter(base => !this.sweptBases.has(base));
    if (todo.length === 0) {
      await Promise.all(running);
      return;
    }
    for (const base of todo) this.sweptBases.add(base);
    const sweep = this.deleteStaleCopies(todo, currentByBase);
    for (const base of todo) this.sweepsInFlight.set(base, sweep);
    try {
      await Promise.all([...running, sweep]);
    } finally {
      for (const base of todo) {
        if (this.sweepsInFlight.get(base) === sweep) {
          this.sweepsInFlight.delete(base);
        }
      }
    }
  }

  // The body of sweepStaleCopies for bases not swept yet. Never rejects.
  private async deleteStaleCopies(
    todo: readonly string[],
    currentByBase: ReadonlyMap<string, string>,
  ): Promise<void> {
    // @ai-end
    const epoch = this.epoch;
    try {
      const dir = sqliteDirectoryUri();
      if (!dir) return;
      const listing = await FileSystem.readDirectoryAsync(dir);
      if (epoch !== this.epoch) return;
      const current = new Map<string, string>();
      for (const base of todo) {
        const name = currentByBase.get(base);
        if (name !== undefined) current.set(base, name);
      }
      const busy = new Set<string>([
        ...this.dbLocks.keys(),
        ...this.openDbCounts.keys(),
      ]);
      for (const file of selectStaleDbFiles(listing ?? [], current, busy)) {
        if (this.isDbBusy(file)) continue;
        try {
          await SQLite.deleteDatabaseAsync(file);
          console.log(`[DigitalKhattDataService] Removed stale copy ${file}`);
        } catch (error) {
          console.warn(
            `[DigitalKhattDataService] Could not remove ${file}:`,
            error,
          );
        }
      }
    } catch (error) {
      for (const base of todo) this.sweptBases.delete(base);
      console.warn('[DigitalKhattDataService] Stale-copy sweep failed:', error);
    }
  }

  // @ai-start
  /** Opens the words of `rewayah` as a WordStore (see checkedVerseIndex). */
  private async openWordStore(rewayah: RewayahId): Promise<WordStore> {
    const cfg = requireRewayahAssets(rewayah);
    const spec = bundledDbSpec(cfg.wordsDbName, cfg.wordsAssetFile);
    return this.readBundledDb(
      spec,
      async db =>
        new WordStore(
          spec.name,
          db,
          await checkedVerseIndex(db),
          (name, open) => this.closeDb(name, open),
          (store, error) => this.onWordReadFailed(store, error),
        ),
      true,
    );
  }

  // The store that serves `rewayah` (the active one when omitted).
  private storeOf(rewayah?: RewayahId): WordStore | null | undefined {
    return !rewayah || rewayah === this.currentRewayah
      ? this.words
      : this.stores.get(rewayah);
  }

  /**
   * Every word of `rewayah` in id order, outside the chunk cache (the
   * verse-units build), or null while its store is not open.
   */
  readWordSlots(rewayah: RewayahId): Iterable<WordSlot> | null {
    const store = this.isRewayahReady(rewayah) ? this.storeOf(rewayah) : null;
    return store && store.wordCount > 0 ? store.readInOrder() : null;
  }

  // A chunk read failed. Its getter gave '', but '' is also a real word text
  // (7 of the 8 words DBs have such words), so a page would draw as valid with
  // words missing. Deferred: the read ran inside a render, and this wakes
  // subscribers.
  private onWordReadFailed(store: WordStore, error: unknown): void {
    console.warn(
      `[DigitalKhattDataService] Reading words from ${store.dbName} failed:`,
      error,
    );
    Promise.resolve().then(() => this.dropFailedStore(store, error));
  }

  // The rewayah of `store` reads 'error', so its surfaces offer their retry,
  // and its copy goes, so that retry imports the bundled asset again.
  private dropFailedStore(store: WordStore, error: unknown): void {
    const rewayah = this.stores.fail(store);
    if (rewayah === null) return; // A reset already closed it.
    if (store === this.words) {
      this.words = null;
      this.mainTextFailed = true;
      this._initialized = false;
      this._initializing = null; // initialize() must load it again.
    }
    this.loadErrors.set(rewayah, new RewayahLoadError(rewayah, error));
    runInBackground(
      `Replacing ${store.dbName}`,
      this.withDbLock(store.dbName, async () => {
        await store.close();
        this.verifiedCopies.delete(store.dbName);
        await deleteDatabaseQuietly(store.dbName);
      }),
    );
    this.notifyCacheChange();
  }
  // @ai-end

  // @ai-start
  // ── The IndoPak page text (INDOPAK_TEXT) ──────────────────────────────────

  // Whether the page lines are to draw the IndoPak words: the reader shows
  // Hafs (`rewayah`, the committed one by default) under renderer dk_indopak.
  private wantsIndoPakText(rewayah: RewayahId = this.currentRewayah): boolean {
    return (
      rewayah === 'hafs' &&
      useMushafSettingsStore.getState().mushafRenderer === 'dk_indopak'
    );
  }

  // Announces a change of the page text to the onRewayahChange listeners,
  // with the rewayah shown, as a commit does (announceMainCommit).
  private runRewayahListeners(): void {
    const rewayah = this.currentRewayah;
    for (const listener of [...this.rewayahListeners]) {
      try {
        listener(rewayah);
      } catch (error) {
        console.error(
          '[DigitalKhattDataService] Rewayah listener threw:',
          error,
        );
      }
    }
  }

  /** The store changed, or the IndoPak words loaded or failed. */
  private onServingInputs(): void {
    this.settleServing();
    // announceMainCommit announces; runMainWorker loads after it.
    if (this.committing) return;
    this.announceServing();
    if (!this.followsRenderer) return; // nothing opens before initialize()
    if (this.wantsIndoPakText()) {
      runInBackground('IndoPak text load', this.loadIndoPak());
    } else {
      this.indopakError = null; // a later choice of the renderer tries again
      this.closeIndoPak();
    }
  }

  // Loads the IndoPak words, once at a time. Never rejects: after a failed
  // load the page lines keep the rewayah's words, and the next load waits
  // for the renderer to be chosen again (indopakError).
  private loadIndoPak(): Promise<void> {
    if (this.indopak || this.indopakError !== null) return Promise.resolve();
    if (this.indopakLoading) return this.indopakLoading;
    const epoch = this.epoch;
    const load: Promise<void> = this.openIndoPakStore().then(
      async store => {
        if (this.indopakLoading === load) this.indopakLoading = null;
        if (epoch !== this.epoch || !this.wantsIndoPakText()) {
          await this.trackClose(store.close());
          return;
        }
        this.indopak = store;
        this.onServingInputs();
      },
      (error: unknown) => {
        if (this.indopakLoading === load) this.indopakLoading = null;
        if (epoch !== this.epoch) return;
        this.indopakError = error;
        console.warn(
          '[DigitalKhattDataService] Loading the IndoPak text failed; the page draws the Uthmani text',
          error,
        );
        // Ends the wait on IndoPak's own lines. No reload: loadIndoPak
        // returns at once while indopakError is set.
        this.onServingInputs();
      },
    );
    this.indopakLoading = load;
    return load;
  }

  /** Opens the IndoPak words as a WordStore (see checkedVerseIndex: they
   *  have the Hafs verse index, which gen-mushaf-tables.mjs checks). */
  private async openIndoPakStore(): Promise<WordStore> {
    const spec = bundledDbSpec(INDOPAK_TEXT.dbName, INDOPAK_TEXT.assetFile);
    return this.readBundledDb(
      spec,
      async db =>
        new WordStore(
          spec.name,
          db,
          await checkedVerseIndex(db),
          (name, open) => this.closeDb(name, open),
          (store, error) => this.onIndoPakReadFailed(store, error),
        ),
      true,
    );
  }

  // A chunk read of the IndoPak words failed: the page goes back to the
  // rewayah's words, and the copy is replaced (as onWordReadFailed does for
  // a rewayah's words). Deferred: the read ran inside a render.
  private onIndoPakReadFailed(store: WordStore, error: unknown): void {
    console.warn(
      `[DigitalKhattDataService] Reading the IndoPak text from ${store.dbName} failed:`,
      error,
    );
    Promise.resolve().then(() => {
      if (store !== this.indopak) return; // Closed or reset meanwhile.
      this.indopak = null;
      this.indopakError = error;
      runInBackground(
        `Replacing ${store.dbName}`,
        this.withDbLock(store.dbName, async () => {
          await this.trackClose(store.close());
          this.verifiedCopies.delete(store.dbName);
          await deleteDatabaseQuietly(store.dbName);
        }),
      );
      this.onServingInputs();
    });
  }

  private closeIndoPak(): void {
    const store = this.indopak;
    if (!store) return;
    this.indopak = null;
    runInBackground('IndoPak text close', this.trackClose(store.close()));
  }

  // Keeps a close in flight in indopakCloses (resetDatabases awaits them).
  private trackClose(closed: Promise<void>): Promise<void> {
    this.indopakCloses.add(closed);
    const done = (): void => {
      this.indopakCloses.delete(closed);
    };
    closed.then(done, done);
    return closed;
  }

  // The words the page lines draw: the IndoPak words or the rewayah's.
  private pageWords(): WordStore | null {
    return this.indopakServed ? this.indopak : this.words;
  }

  // The basmala the IndoPak text draws on a basmala line: its verse 1:1,
  // without the verse's end mark (an empty ring there), as the reference
  // pages draw it.
  private indopakBasmala(store: WordStore): string {
    const i = store.index.byKey.get(INDOPAK_BASMALA_VERSE);
    if (i === undefined) return '';
    const first = store.index.first[i];
    let last = store.index.last[i];
    if (last > first && store.text(last).trim() === INDOPAK_VERSE_END) last--;
    return layoutLineSlots(first, last, id => store.text(id)).text;
  }
  // @ai-end

  // @ai-start
  /** The layout the pages are set on (servedLineLayout, mushafLayout.ts)
   *  once the data is loaded, else null. */
  private get layout(): MushafLayout | null {
    if (!this._initialized) return null;
    const lineLayout = this.servedLineLayout;
    let layout = this.layouts.get(lineLayout);
    if (!layout) {
      layout = buildMushafLayout(lineLayout);
      this.layouts.set(lineLayout, layout);
    }
    return layout;
  }
  // @ai-end

  getPageLines(pageNum: number): DKLine[] {
    return this.layout?.pageLines.get(pageNum) || []; // @ai
  }

  /** @ai A word of the page lines: the IndoPak word while pageText says so. */
  getWordText(wordId: number): string {
    return this.pageWords()?.text(wordId) ?? ''; // @ai
  }

  /**
   * Rendered text of a page line. Ayah lines follow the Release 1 slot model
   * (services/mushaf/lineWordSpans.ts): blank slots render nothing and add no
   * separator, a slot containing spaces stays one unit. Every per-line overlay
   * computes its char offsets with getLineWordSpans over the same join.
   * A basmallah line draws the surah-opening basmala of the active rewayah
   * for the surah it opens (Hafs: BASMALLAH_TEXT; contract C6).
   * @ai While pageText is 'indopak', the IndoPak text's words and basmala.
   */
  getLineText(line: DKLine): string {
    if (line.line_type === 'surah_name') return '';
    // @ai-start
    if (line.line_type === 'basmallah') {
      if (this.indopakServed && this.indopak) {
        return this.indopakBasmala(this.indopak);
      }
      return rewayahBasmalaService.getText(
        this.currentRewayah,
        this.getBasmalaSurah(line),
      );
    }
    // @ai-end
    return layoutLineSlots(line.first_word_id, line.last_word_id, wordId =>
      this.getWordText(wordId),
    ).text;
  }

  // @ai-start
  /**
   * The surah a basmallah line opens (the surah_name line right before it in
   * the layout), or null for any other line or before the layout is loaded.
   */
  getBasmalaSurah(line: DKLine): number | null {
    if (line.line_type !== 'basmallah') return null;
    return (
      this.layout?.basmalaSurahs.get(
        layoutLineKey(line.page_number, line.line_number),
      ) ?? null
    );
  }
  // @ai-end

  /** @ai A slot of the page lines: the IndoPak word while pageText says so
   *  (same verse key and position as the Hafs slot). */
  getWordInfo(wordId: number): DKWordInfo | undefined {
    return this.pageWords()?.info(wordId); // @ai
  }

  getSurahStartPages(): Record<number, number> {
    return this.layout?.surahStartPages ?? NO_PAGES; // @ai
  }

  getPageToSurah(): Record<number, number> {
    return this.layout?.pageToSurah ?? NO_PAGES; // @ai
  }

  /**
   * The verse's rendered words in order: blank slots ('' text) are omitted, so
   * joining `text` with single spaces gives exactly getVerseText(). Each entry
   * keeps its Hafs wordPositionInVerse. A slot may hold several space-separated
   * tokens and may end with an inline verse marker (' ۝N'); it is still one
   * word unit (see lineWordSpans.ts).
   */
  getVerseWords(verseKey: string, rewayah?: RewayahId): DKWordInfo[] {
    const slots = this.storeOf(rewayah)?.verseWords(verseKey); // @ai
    return slots ? visibleWords(slots) : [];
  }

  getVerseText(verseKey: string, rewayah?: RewayahId): string {
    return joinSlotTexts(this.getVerseWords(verseKey, rewayah));
  }

  /**
   * Lazy-load the words DB for a rewayah other than the current one into a
   * side cache so it can be read synchronously by getVerseText/getVerseWords
   * with the `rewayah` param. No-op if rewayah is the current one or already
   * cached. Used by the player to render text for a reciter whose rewayah
   * differs from the mushaf's active rewayah without mutating global state.
   *
   * `retry` (@ai): forget the last failed load of `rewayah` and load it
   * again (a Retry button, a surface mounting over a failure). Without it a
   * failed startup (Hafs could not be loaded) keeps rethrowing its error.
   */
  async ensureRewayahLoaded(
    rewayah: RewayahId,
    options?: {retry?: boolean}, // @ai
  ): Promise<void> {
    // Resolves once the rewayah's words are readable (isRewayahReady), and
    // rejects if loading fails; either way cache subscribers are notified.
    // Before the first commit the placeholder `rewayah` (Hafs) waits for
    // initialization instead of loading a duplicate copy, and a rewayah the
    // main cache is already loading waits for that load. Never substitutes
    // another rewayah's text.
    if (this.isRewayahReady(rewayah)) {
      // @ai-start
      // An explicit request makes its store the most recently used one (a
      // surface that keeps showing it retains it: retainRewayah).
      await this.stores.load(rewayah);
      // @ai-end
      return;
    }
    requireRewayahAssets(rewayah);
    const retrying = options?.retry === true && this.forgetFailedLoad(rewayah); // @ai

    while (rewayah === this.currentRewayah && !this._initialized) {
      if (!this.mainWorkerRunning && this.loadErrors.has(rewayah)) {
        throw this.loadErrors.get(rewayah);
      }
      await this.waitForMainOutcome();
    }
    let waitedForMain = false;
    while (this.pendingRewayah === rewayah) {
      waitedForMain = true;
      await this.waitForMainOutcome();
    }
    if (this.isRewayahReady(rewayah)) return;
    if (waitedForMain && this.loadErrors.has(rewayah)) {
      throw this.loadErrors.get(rewayah);
    }

    const existing = this.sideLoading.get(rewayah);
    if (existing) return existing;
    const load = this.loadSideRewayah(rewayah, this.epoch); // @ai
    this.sideLoading.set(rewayah, load);
    if (retrying) this.notifyCacheChange(); // @ai: 'error' is 'loading' now
    return load;
  }

  // @ai-start
  // Forgets the failed load of `rewayah` (a retry); true when there was one.
  // Before the first commit that failure was startup itself (Hafs could not
  // be loaded either), which nothing else retries: startup runs again, the
  // saved rewayah first, exactly as at launch, and `rewayah` reads
  // 'loading' until it ends.
  private forgetFailedLoad(rewayah: RewayahId): boolean {
    if (!this.loadErrors.has(rewayah)) return false;
    this.loadErrors.delete(rewayah);
    if (!this._initialized && rewayah === this.currentRewayah) {
      // After a startup still settling, if it did not commit.
      (this._initializing ?? Promise.resolve())
        .catch(() => undefined)
        .then(() => (this._initialized ? undefined : this.initialize()))
        .catch(() => undefined); // initialize() reports its own failure
      this.notifyCacheChange();
    }
    return true;
  }
  // @ai-end

  private async loadSideRewayah(
    rewayah: RewayahId,
    epoch: number,
  ): Promise<void> {
    try {
      await this.stores.load(rewayah); // @ai
    } catch (error) {
      if (epoch !== this.epoch) return; // @ai: a reset dropped it.
      this.sideLoading.delete(rewayah);
      this.loadErrors.set(rewayah, error);
      console.warn(
        `[DigitalKhattDataService] Side load of "${rewayah}" failed:`,
        error,
      );
      this.notifyCacheChange();
      throw error;
    }
    if (epoch !== this.epoch) return;
    this.sideLoading.delete(rewayah);
    this.loadErrors.delete(rewayah);
    // Side cache for this rewayah is now ready; wake any consumer reading
    // it (e.g. SkiaVerseText on the player screen rendering a non-mushaf
    // rewayah).
    this.notifyCacheChange();
  }

  // @ai-start
  /**
   * Marks `rewayah`'s words as shown by a mounted surface (useRewayahWords)
   * until the returned function is called: while any surface retains it, its
   * side copy is never evicted (e.g. the player's reciter rewayah while the
   * mushaf switches). Loads nothing; ensureRewayahLoaded does.
   */
  retainRewayah(rewayah: RewayahId): () => void {
    return this.stores.retain(rewayah);
  }
  // @ai-end

  /** True when `rewayah`'s words are in memory (main or side cache). */
  isRewayahReady(rewayah: RewayahId): boolean {
    if (rewayah === this.currentRewayah) return this._initialized;
    return this.stores.get(rewayah) !== undefined; // @ai
  }

  getRewayahLoadState(rewayah: RewayahId): RewayahLoadState {
    if (!REWAYAH_DATA[rewayah]) return 'unavailable';
    if (this.isRewayahReady(rewayah)) return 'ready';
    if (this.sideLoading.has(rewayah) || this.pendingRewayah === rewayah) {
      return 'loading';
    }
    if (this.loadErrors.has(rewayah)) return 'error';
    // Before the first commit `rewayah` is a placeholder that getVerseWords
    // routes to the (still empty) main cache; initialization decides.
    if (rewayah === this.currentRewayah) return 'loading';
    return 'idle';
  }

  /** The error of the last failed load of `rewayah`, or null. */
  getRewayahLoadError(rewayah: RewayahId): unknown {
    return this.loadErrors.get(rewayah) ?? null;
  }

  /**
   * getVerseWords with an explicit signal: null while `rewayah`'s words are
   * not in memory (loading, failed or never requested), so callers can wait
   * (ensureRewayahLoaded) or label honestly instead of showing empty or
   * another rewayah's text. [] means loaded but no words for the verse.
   */
  tryGetVerseWords(verseKey: string, rewayah: RewayahId): DKWordInfo[] | null {
    return this.isRewayahReady(rewayah)
      ? this.getVerseWords(verseKey, rewayah)
      : null;
  }

  /** getVerseText with the same null-while-not-loaded signal. */
  tryGetVerseText(verseKey: string, rewayah: RewayahId): string | null {
    return this.isRewayahReady(rewayah)
      ? this.getVerseText(verseKey, rewayah)
      : null;
  }

  getPageForVerse(verseKey: string): number | undefined {
    // @ai: from the verse index and the layout: no word is read.
    return this.layout?.verseToPage.get(verseKey);
  }

  // @ai-start
  /**
   * The page of one Hafs slot ('S:A' word `position`; every rewayah keeps
   * Hafs slots). The slot itself is looked up, from the verse's first page
   * on and at most 3 pages, so a layout where a verse runs onto the next
   * page still gets the right one; undefined before the data has loaded or
   * when the slot is not there. From the verse index and the layout, like
   * getPageForVerse: no word is read. A verse is one id range, and its slot
   * `position` is the id `first + position - 1` (wordStore.ts).
   */
  getPageForWord(verseKey: string, position: number): number | undefined {
    const first = this.getPageForVerse(verseKey);
    const index = this.words?.index;
    const i = index?.byKey.get(verseKey);
    if (first === undefined || !index || i === undefined) return undefined;
    if (!Number.isInteger(position) || position < 1) return undefined;
    const wordId = index.first[i] + position - 1;
    if (wordId > index.last[i]) return undefined;
    for (let page = first; page < first + 3; page++) {
      for (const line of this.getPageLines(page)) {
        if (
          line.line_type === 'ayah' &&
          line.first_word_id <= wordId &&
          wordId <= line.last_word_id
        ) {
          return page;
        }
      }
    }
    return undefined;
  }
  // @ai-end
}

export const digitalKhattDataService = new DigitalKhattDataService();
