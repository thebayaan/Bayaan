import * as SQLite from 'expo-sqlite';
import {keyFor} from '@/services/content/contentKeys'; // @ai
import {wbwContentDbService} from './WbwContentDbService'; // @ai
import {
  DEFAULT_WBW_TRANSLATION_ID,
  WBW_TRANSLITERATION_KEY,
} from './wbwEditions'; // @ai

export interface WBWWord {
  position: number;
  textUthmani: string;
  translation: string;
  transliteration: string;
  audioUrl: string;
}

/**
 * Transliterations that wbw-en.db holds damaged, by 's:a:w': a letter of
 * each became U+FFFD when the file was fetched. Each takes the spelling the
 * file gives every other copy of the same Arabic word (2:172:6, 2:198:6 and
 * 2:158:24 among them). The installed copy of the database is never
 * replaced, so the fix lives here rather than in the file.
 */
export const WBW_TRANSLITERATION_FIXES: Readonly<Record<string, string>> = {
  '2:57:10': 'ṭayyibāti',
  '5:2:20': 'faḍlan',
  '24:18:6': 'ʿalīmun',
};

/**
 * A word-by-word text as the app shows it: one holding U+FFFD (a lost
 * letter) is missing, '', which hides its line in the grid and in Word
 * Study, like a word with no data.
 */
function readable(text: string | null): string {
  return text && !text.includes('\uFFFD') ? text : '';
}

class WBWDataService {
  private db: SQLite.SQLiteDatabase | null = null;
  private cache: Map<string, WBWWord[]> = new Map();
  private _initialized = false;
  private _initializing: Promise<void> | null = null;
  // @ai-start
  // The meanings edition the reader chose, and the synced editions installed
  // (content keys). Words from a synced edition are laid over the bundled
  // rows by (verse, position); the bundled English fills in the rest.
  private translationId = DEFAULT_WBW_TRANSLATION_ID;
  private synced: ReadonlySet<string> = new Set();
  // Bumped whenever what getVerseWords returns may change; a lookup that
  // started under an older generation does not fill the cache.
  private generation = 0;
  // wbwEditionController's version signal, registered by the controller so
  // this service does not import it.
  private onInvalidate: (() => void) | null = null;
  // @ai-end

  get initialized(): boolean {
    return this._initialized;
  }

  async initialize(): Promise<void> {
    if (this._initialized) return;
    if (this._initializing) return this._initializing;
    this._initializing = this._doInit();
    return this._initializing;
  }

  private async _doInit(): Promise<void> {
    try {
      const dbName = 'wbw-en.db';
      let db = await SQLite.openDatabaseAsync(dbName);

      const tableCheck = await db
        .getFirstAsync<{
          name: string;
        }>(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='words';",
        )
        .catch(() => null);

      if (!tableCheck) {
        await db.closeAsync();
        await SQLite.deleteDatabaseAsync(dbName);
        await SQLite.importDatabaseFromAssetAsync(dbName, {
          // eslint-disable-next-line @typescript-eslint/no-require-imports
          assetId: require('../../data/wbw/wbw-en.db'),
        });
        db = await SQLite.openDatabaseAsync(dbName);
      }

      this.db = db;
      this._initialized = true;
      console.log('[WBWDataService] Initialized');
      await this.reloadSynced(); // @ai
    } catch (error) {
      console.error('[WBWDataService] Initialization failed:', error);
      this._initializing = null;
      throw error;
    }
  }

  // @ai-start
  /** Called whenever the words may have changed (wbwEditionController). */
  setInvalidationListener(listener: (() => void) | null): void {
    this.onInvalidate = listener;
  }

  // Every path that opens, reloads or re-points the words ends here, so
  // mounted views re-render whoever triggered it (a lazy open included).
  private invalidate(): void {
    this.generation += 1;
    this.cache.clear();
    this.onInvalidate?.();
  }

  /** The meanings edition to show (a QF word_by_word_translations id). */
  setTranslationEdition(id: string): void {
    if (id === this.translationId) return;
    this.translationId = id;
    this.invalidate();
  }

  /** Re-reads which synced editions are installed (after an install or removal). */
  async reloadSynced(): Promise<void> {
    try {
      const editions = await wbwContentDbService.getEditions();
      this.synced = new Set(editions.map(edition => edition.key));
    } catch (error) {
      // The bundled words still show.
      console.warn('[WBWDataService] Synced editions unavailable:', error);
      this.synced = new Set();
    }
    this.invalidate();
  }

  // One synced edition's texts for the verse; empty when not installed.
  // Null when the read failed: the verse shows the bundled words this time
  // and is not cached, so the next read tries the edition again.
  private async syncedTexts(
    key: string,
    verseKey: string,
  ): Promise<Map<number, string> | null> {
    if (!this.synced.has(key)) return new Map();
    try {
      return await wbwContentDbService.getVerseTexts(key, verseKey);
    } catch {
      return null;
    }
  }
  // @ai-end

  /** Synchronous cache-only lookup — returns null on cache miss */
  getVerseWordsCached(verseKey: string): WBWWord[] | null {
    return this.cache.get(verseKey) ?? null;
  }

  async getVerseWords(verseKey: string): Promise<WBWWord[]> {
    const cached = this.cache.get(verseKey);
    if (cached) return cached;

    if (!this.db) return [];
    const generation = this.generation; // @ai

    // @ai-start
    // The bundled rows and the synced texts are independent reads. The
    // chosen edition replaces the English meanings for a verse it covers; a
    // verse it has no words for keeps the bundled English, so no verse mixes
    // two languages.
    const [rows, meanings, transliterations] = await Promise.all([
      this.db.getAllAsync<{
        position: number;
        text_uthmani: string;
        translation: string;
        transliteration: string;
        audio_url: string;
      }>(
        'SELECT position, text_uthmani, translation, transliteration, audio_url FROM words WHERE verse_key = ? ORDER BY position',
        [verseKey],
      ),
      this.syncedTexts(keyFor('wbw_translation', this.translationId), verseKey),
      this.syncedTexts(WBW_TRANSLITERATION_KEY, verseKey),
    ]);
    const words: WBWWord[] = rows.map(row => ({
      position: row.position,
      textUthmani: row.text_uthmani || '',
      translation:
        meanings && meanings.size > 0
          ? readable(meanings.get(row.position) ?? null)
          : readable(row.translation),
      transliteration:
        readable(transliterations?.get(row.position) ?? null) ||
        readable(row.transliteration) ||
        (WBW_TRANSLITERATION_FIXES[`${verseKey}:${row.position}`] ?? ''),
      audioUrl: row.audio_url,
    }));

    if (generation === this.generation && meanings && transliterations)
      this.cache.set(verseKey, words);
    // @ai-end
    return words;
  }
}

export const wbwDataService = new WBWDataService();
