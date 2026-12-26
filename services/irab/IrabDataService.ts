import * as SQLite from 'expo-sqlite';
// @ai-start
import {
  IRAB_DB_MD5,
  IRAB_DB_NAME,
  IRAB_DB_VERSION,
  IRAB_ON_DEVICE_DB_NAME,
} from '@/constants/bundledDatabases';
import {
  openBundledDatabase,
  sweepStaleDbCopies,
} from '@/services/sqlite/bundledDb';
import {
  decodeEntries,
  decodeMorph,
  decodePassageText,
  IRAB_PASSAGES_ENCODING,
  type IrabBookPassages,
  type WordIrab,
} from './irabFormat';

/**
 * The bundled i'rab database is delivered through the shared content-addressed
 * importer (`services/sqlite/bundledDb.ts`), the same mechanism
 * `DigitalKhattDataService` uses:
 * - On-device copy name: `irab.<sha8>.db` (`IRAB_ON_DEVICE_DB_NAME`), derived
 *   from `IRAB_DB_SHA256`. Any rebuild automatically lands under a new name.
 * - Legacy copies (`irab-v1.db`, `irab-v2.db`) and earlier content-addressed
 *   copies (`irab.<oldSha8>.db` plus SQLite sidecars) are swept before import
 *   so a nearly full phone has room, and once per session even when the
 *   current copy is already installed.
 * - Completeness is verified against `meta.version` and
 *   `meta.passages_encoding` (plus MD5 verification once per session), never
 *   by probing a column name.
 */
const DB_NAME = IRAB_ON_DEVICE_DB_NAME;
const LEGACY_DB_NAMES: readonly string[] = ['irab-v1.db', 'irab-v2.db'];
const SWEEP_NAMES_BY_BASE: ReadonlyMap<string, string> = new Map([
  ['irab', DB_NAME],
  ['irab-v1', ''],
  ['irab-v2', ''],
]);

async function isIrabDbReady(db: SQLite.SQLiteDatabase): Promise<boolean> {
  try {
    const rows = await db.getAllAsync<{key: string; value: string}>(
      "SELECT key, value FROM meta WHERE key IN ('version', 'passages_encoding')",
    );
    const meta = new Map(rows.map(r => [r.key, r.value]));
    return (
      meta.get('version') === String(IRAB_DB_VERSION) &&
      meta.get('passages_encoding') === IRAB_PASSAGES_ENCODING
    );
  } catch {
    return false;
  }
}
// @ai-end

class IrabDataService {
  private db: SQLite.SQLiteDatabase | null = null;
  private texts: string[] = [];
  private verseCache = new Map<string, WordIrab[]>();
  private initializing: Promise<void> | null = null;
  private swept = false; // @ai
  private verifiedCopies = new Set<string>(); // @ai

  /** Opens the database on first use (not at app start). */
  initialize(): Promise<void> {
    if (this.db) return Promise.resolve();
    if (!this.initializing) {
      this.initializing = this.open().catch(error => {
        this.initializing = null;
        throw error;
      });
    }
    return this.initializing;
  }

  // @ai-start
  private async sweepStaleOnce(): Promise<void> {
    if (this.swept) return;
    this.swept = true;
    await sweepStaleDbCopies({
      currentNameByBase: SWEEP_NAMES_BY_BASE,
      keep: new Set([DB_NAME]),
      explicitLegacyNames: LEGACY_DB_NAMES,
      logTag: 'IrabDataService',
    });
  }

  private async open(): Promise<void> {
    // Reclaim stale copies up front on first open of the session: frees space
    // before any import on a nearly full phone, and cleans up any legacy copy
    // left behind by an earlier session even when the current copy is ready.
    await this.sweepStaleOnce();
    const db = await openBundledDatabase({
      name: DB_NAME,
      assetId: require('../../assets/data/irab-v2.db'),
      assetLabel: IRAB_DB_NAME,
      isReady: isIrabDbReady,
      expectedMd5: IRAB_DB_MD5,
      verifiedCopies: this.verifiedCopies,
      beforeImport: () => this.sweepStaleOnce(),
      logTag: 'IrabDataService',
    });
    try {
      const rows = await db.getAllAsync<{id: number; text: string}>(
        'SELECT id, text FROM texts ORDER BY id',
      );
      const texts: string[] = [];
      for (const row of rows) texts[row.id] = row.text;
      this.texts = texts;
      this.db = db;
    } catch (error) {
      await db.closeAsync().catch(() => undefined);
      throw error;
    }
  }
  // @ai-end

  /** Every word of a (Hafs) verse with its i'rab, in word order. */
  async getVerse(verseKey: string): Promise<WordIrab[]> {
    const cached = this.verseCache.get(verseKey);
    if (cached) return cached;
    await this.initialize();
    const rows = await this.db!.getAllAsync<{
      position: number;
      entries: string;
      agreed: number;
      morph: string;
    }>(
      'SELECT position, entries, agreed, morph FROM word_irab WHERE verse_key = ? ORDER BY position',
      [verseKey],
    );
    const words = rows.map(row => ({
      position: row.position,
      entries: decodeEntries(row.entries, this.texts),
      agreed: row.agreed === 1,
      morph: decodeMorph(row.morph, this.texts),
    }));
    this.verseCache.set(verseKey, words);
    return words;
  }

  /**
   * The classical i'rab books' passages that discuss a (Hafs) verse, each
   * with its id: a page discussing several verses has the same id in each.
   */
  async getBooks(verseKey: string): Promise<IrabBookPassages[]> {
    await this.initialize();
    const rows = await this.db!.getAllAsync<{
      book_id: number;
      name_ar: string;
      author_ar: string;
      passage_id: number;
      text: string | Uint8Array | ArrayBuffer; // @ai
      part: string;
      page: string;
    }>(
      `SELECT b.id AS book_id, b.name_ar, b.author_ar,
              p.id AS passage_id, p.text, p.part, p.page
         FROM verse_passages v
         JOIN books b ON b.id = v.book_id
         JOIN passages p ON p.id = v.passage_id
        WHERE v.verse_key = ?
        ORDER BY v.book_id, v.ord`, // @ai: follows verse_passages PK
      [verseKey],
    );
    const books = new Map<number, IrabBookPassages>();
    for (const row of rows) {
      let book = books.get(row.book_id);
      if (!book) {
        book = {
          bookId: row.book_id,
          nameAr: row.name_ar,
          authorAr: row.author_ar,
          passages: [],
        };
        books.set(row.book_id, book);
      }
      book.passages.push({
        id: row.passage_id,
        text: decodePassageText(row.text), // @ai
        part: row.part,
        page: row.page,
      });
    }
    return [...books.values()];
  }
}

export const irabDataService = new IrabDataService();
