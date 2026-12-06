import * as SQLite from 'expo-sqlite';
import * as FileSystem from 'expo-file-system/legacy';
import {currentLanguage} from '@/i18n/language';
import {
  WBW_BUNDLED_LANGUAGE,
  WBW_SUPPORTED_LANGUAGES,
  isWbwOnDemandLanguage,
  resolveWbwLanguage,
  type WbwLanguageCode,
  type WbwOnDemandLanguageCode,
} from './wbwLanguages';

export interface WBWWord {
  position: number;
  textUthmani: string;
  translation: string;
  transliteration: string;
  audioUrl: string;
  /** Resolved language code of `translation` (defaults to `'en'`). */
  translationLanguage?: WbwLanguageCode;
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

/** Quran.com API v4 base URL for on-demand per-surah WBW fetches. */
export const WBW_QURAN_API_BASE = 'https://api.quran.com/api/v4';

const PER_PAGE = 50;
const MAX_CHAPTER_PAGES = 20;
const FETCH_TIMEOUT_MS = 10_000;
const FAILURE_COOLDOWN_MS = 30_000;
const VERSE_KEY_PATTERN = /^(\d{1,3}):(\d{1,3})$/;

interface QuranComWordPayload {
  position?: number;
  char_type_name?: string;
  translation?: {text?: string | null} | null;
}

interface QuranComVersePayload {
  verse_key?: string;
  words?: QuranComWordPayload[];
}

interface QuranComChapterResponse {
  verses?: QuranComVersePayload[];
  pagination?: {total_pages?: number};
}

interface CachedTranslationEntry {
  verseKey: string;
  position: number;
  translation: string;
}

/**
 * A word-by-word text as the app shows it: one holding U+FFFD (a lost
 * letter) is missing, '', which hides its line in the grid and in Word
 * Study, like a word with no data.
 */
function readable(text: string | null | undefined): string {
  return text && !text.includes('\uFFFD') ? text : '';
}

function parseChapterNumber(verseKey: string): number | null {
  const match = VERSE_KEY_PATTERN.exec(verseKey);
  if (!match) return null;
  const surah = Number(match[1]);
  const ayah = Number(match[2]);
  if (surah < 1 || surah > 114 || ayah < 1) return null;
  return surah;
}

function cacheDbName(lang: WbwOnDemandLanguageCode): string {
  return `wbw-cache-${lang}.db`;
}

function fullPackDbName(lang: WbwOnDemandLanguageCode): string {
  return `wbw-${lang}.db`;
}

function localizedCacheKey(
  lang: WbwOnDemandLanguageCode,
  verseKey: string,
): string {
  return `${lang}:${verseKey}`;
}

function chapterKey(lang: WbwOnDemandLanguageCode, chapter: number): string {
  return `${lang}:${chapter}`;
}

function normalizeRemoteBaseUrl(url: string | null | undefined): string | null {
  const trimmed = url?.trim();
  if (!trimmed) return null;
  return trimmed.replace(/\/+$/, '');
}

/**
 * Overlays localized word translations onto bundled `wbw-en.db` base words by
 * word position. Preserves bundled `textUthmani`, `transliteration` (including
 * `WBW_TRANSLITERATION_FIXES`), `audioUrl`, and DigitalKhatt alignment even if
 * a remote response omits a word.
 */
function applyLocalizedTranslations(
  baseWords: readonly WBWWord[],
  translationsByPos: ReadonlyMap<number, string>,
  lang: WbwOnDemandLanguageCode,
): WBWWord[] {
  let matchedAny = false;
  const merged = baseWords.map(word => {
    const localized = readable(translationsByPos.get(word.position));
    if (localized) {
      matchedAny = true;
      return {
        ...word,
        translation: localized,
        translationLanguage: lang,
      };
    }
    return word;
  });
  return matchedAny ? merged : [...baseWords];
}

export class WBWDataService {
  private db: SQLite.SQLiteDatabase | null = null;
  private baseCache: Map<string, WBWWord[]> = new Map();
  private localizedCache: Map<string, WBWWord[]> = new Map();
  private fullPackDbs: Map<
    WbwOnDemandLanguageCode,
    SQLite.SQLiteDatabase | null
  > = new Map();
  private fullPackDownloads: Map<WbwOnDemandLanguageCode, Promise<boolean>> =
    new Map();
  private cacheDbs: Map<
    WbwOnDemandLanguageCode,
    Promise<SQLite.SQLiteDatabase>
  > = new Map();
  private cachedChapters: Map<WbwOnDemandLanguageCode, Set<number>> = new Map();
  private writeQueues: Map<WbwOnDemandLanguageCode, Promise<void>> = new Map();
  private inFlightChapters: Map<string, Promise<boolean>> = new Map();
  private failedChapterRetryAfter: Map<string, number> = new Map();

  private _initialized = false;
  private _initializing: Promise<void> | null = null;
  private _languageOverride: string | null = null;
  private _remoteBaseUrl: string | null = normalizeRemoteBaseUrl(
    process.env.EXPO_PUBLIC_WBW_CDN_URL,
  );
  private _listeners = new Set<() => void>();
  private _cacheVersion = 0;

  get initialized(): boolean {
    return this._initialized;
  }

  /**
   * Subscribe to localized cache / language changes (compatible with React's
   * `useSyncExternalStore`).
   */
  subscribeCacheChanges = (listener: () => void): (() => void) => {
    this._listeners.add(listener);
    return () => {
      this._listeners.delete(listener);
    };
  };

  /** Monotonic snapshot version bumped whenever localized WBW data lands. */
  getCacheVersion = (): number => this._cacheVersion;

  private _notify(): void {
    this._cacheVersion++;
    for (const listener of this._listeners) {
      listener();
    }
  }

  /** Active WBW dataset language for the current session (never `'ar'`). */
  getActiveLanguage(): WbwLanguageCode {
    return resolveWbwLanguage(this._languageOverride ?? currentLanguage);
  }

  /**
   * Optional override for the active WBW language (e.g. tests or a future
   * manual WBW language picker). Pass `null` to follow `currentLanguage`.
   */
  setLanguageOverride(language: string | null): void {
    const prev = this.getActiveLanguage();
    this._languageOverride = language;
    const next = this.getActiveLanguage();
    if (prev !== next) {
      this._notify();
    }
  }

  /**
   * Configures an optional R2 / CDN base URL serving pre-built `wbw-<lang>.db`
   * full language packs. When `null`, Bayaan serves per-surah on-demand WBW
   * directly from Quran.com API v4 + local SQLite cache (`wbw-cache-<lang>.db`).
   */
  configureRemoteBaseUrl(url: string | null): void {
    this._remoteBaseUrl = normalizeRemoteBaseUrl(url);
  }

  /** Returns the hosted R2 URL for `wbw-<lang>.db` if configured, else `null`. */
  getRemotePackUrl(lang: WbwOnDemandLanguageCode): string | null {
    if (!this._remoteBaseUrl) return null;
    return `${this._remoteBaseUrl}/${fullPackDbName(lang)}`;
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
          assetId: require('../../data/wbw/wbw-en.db'),
        });
        db = await SQLite.openDatabaseAsync(dbName);
      }

      this.db = db;
      this._initialized = true;
      console.log('[WBWDataService] Initialized');
    } catch (error) {
      console.error('[WBWDataService] Initialization failed:', error);
      this._initializing = null;
      throw error;
    }
  }

  private _resolveLanguage(language?: string): WbwLanguageCode {
    return language !== undefined
      ? resolveWbwLanguage(language)
      : this.getActiveLanguage();
  }

  /**
   * True when `verseKey` already has data for the active/requested language
   * locally (always `true` for `'en'`, `'ar'`, and unsupported languages).
   */
  isVerseLocalized(verseKey: string, language?: string): boolean {
    const lang = this._resolveLanguage(language);
    if (!isWbwOnDemandLanguage(lang)) return true;
    if (this.fullPackDbs.get(lang)) return true;
    if (this.localizedCache.has(localizedCacheKey(lang, verseKey))) return true;
    const chapter = parseChapterNumber(verseKey);
    return (
      chapter !== null && (this.cachedChapters.get(lang)?.has(chapter) ?? false)
    );
  }

  /**
   * Language actually shown for `verseKey` right now (`'en'` while falling back
   * to bundled `wbw-en.db`, or the localized code once cached/loaded).
   */
  getVerseLanguage(verseKey: string, language?: string): WbwLanguageCode {
    const lang = this._resolveLanguage(language);
    if (!isWbwOnDemandLanguage(lang)) return WBW_BUNDLED_LANGUAGE;
    const cached = this.localizedCache.get(localizedCacheKey(lang, verseKey));
    if (cached && cached.length > 0) {
      return cached[0].translationLanguage ?? WBW_BUNDLED_LANGUAGE;
    }
    if (this.fullPackDbs.get(lang)) return lang;
    const chapter = parseChapterNumber(verseKey);
    if (chapter !== null && this.cachedChapters.get(lang)?.has(chapter)) {
      return lang;
    }
    return WBW_BUNDLED_LANGUAGE;
  }

  /**
   * Synchronous cache-only lookup — returns localized words when cached, falls
   * back to cached bundled English words if available, or `null` on cache miss.
   */
  getVerseWordsCached(verseKey: string, language?: string): WBWWord[] | null {
    const lang = this._resolveLanguage(language);
    if (isWbwOnDemandLanguage(lang)) {
      const localized = this.localizedCache.get(
        localizedCacheKey(lang, verseKey),
      );
      if (localized) return localized;
    }
    return this.baseCache.get(verseKey) ?? null;
  }

  /**
   * Local-only async lookup (zero network calls): reads bundled `wbw-en.db`
   * plus any locally installed `wbw-<lang>.db` pack or cached surah in
   * `wbw-cache-<lang>.db`. Ideal for non-blocking initial UI render.
   */
  async getVerseWordsLocal(
    verseKey: string,
    language?: string,
  ): Promise<WBWWord[]> {
    const baseWords = await this._getBaseVerseWords(verseKey);
    if (baseWords.length === 0) return [];

    const lang = this._resolveLanguage(language);
    if (!isWbwOnDemandLanguage(lang)) return baseWords;

    const localized = await this._readLocalLocalizedVerse(
      verseKey,
      lang,
      baseWords,
    );
    return localized ?? baseWords;
  }

  /**
   * Returns WBW words for `verseKey` in the active (or requested) language.
   *
   * - For `'en'`, `'ar'`, and unsupported locales: bundled `wbw-en.db` fast
   *   path with zero network requests.
   * - For verified Quran.com v4 languages (`ur`, `id`, `bn`, `tr`, `fa`, `hi`,
   *   `ta`): checks memory cache -> installed `wbw-<lang>.db` -> local SQLite
   *   per-surah cache `wbw-cache-<lang>.db` -> on-demand Quran.com v4 chapter
   *   fetch (persisted to SQLite). Falls back seamlessly to bundled `wbw-en.db`
   *   whenever offline or if the fetch fails.
   */
  async getVerseWords(verseKey: string, language?: string): Promise<WBWWord[]> {
    const baseWords = await this._getBaseVerseWords(verseKey);
    if (baseWords.length === 0) return [];

    const lang = this._resolveLanguage(language);
    if (!isWbwOnDemandLanguage(lang)) return baseWords;

    const localLocalized = await this._readLocalLocalizedVerse(
      verseKey,
      lang,
      baseWords,
    );
    if (localLocalized) return localLocalized;

    const chapter = parseChapterNumber(verseKey);
    if (chapter === null) return baseWords;

    const loaded = await this.ensureChapterLoaded(chapter, lang);
    if (!loaded) return baseWords;

    const afterFetch = await this._readLocalLocalizedVerse(
      verseKey,
      lang,
      baseWords,
    );
    return afterFetch ?? baseWords;
  }

  /**
   * Ensures WBW translations for `chapter` (1..114) are locally cached for the
   * active (or specified) language. Deduplicates concurrent chapter fetches and
   * never throws on offline/network errors (returns `false` on failure).
   */
  async ensureChapterLoaded(
    chapter: number,
    language?: string,
    options?: {forceRetry?: boolean},
  ): Promise<boolean> {
    if (!Number.isInteger(chapter) || chapter < 1 || chapter > 114) {
      return false;
    }

    const lang = this._resolveLanguage(language);
    if (!isWbwOnDemandLanguage(lang)) return true;

    const fullPack = await this._getFullPackDb(lang);
    if (fullPack) return true;

    const cacheDb = await this._openCacheDbSafe(lang);
    if (cacheDb && this.cachedChapters.get(lang)?.has(chapter)) {
      return true;
    }

    const key = chapterKey(lang, chapter);
    const existing = this.inFlightChapters.get(key);
    if (existing) return existing;

    const retryAfter = this.failedChapterRetryAfter.get(key);
    if (!options?.forceRetry && retryAfter && Date.now() < retryAfter) {
      return false;
    }

    const task = this._fetchAndPersistChapter(chapter, lang, cacheDb).finally(
      () => {
        if (this.inFlightChapters.get(key) === task) {
          this.inFlightChapters.delete(key);
        }
      },
    );
    this.inFlightChapters.set(key, task);
    return task;
  }

  /**
   * Downloads a pre-built full `wbw-<lang>.db` pack from the configured R2/CDN
   * base URL into the SQLite directory and switches `lang` onto it.
   */
  async downloadLanguagePack(lang: WbwOnDemandLanguageCode): Promise<boolean> {
    const existing = this.fullPackDownloads.get(lang);
    if (existing) return existing;

    const task = this._doDownloadLanguagePack(lang).finally(() => {
      if (this.fullPackDownloads.get(lang) === task) {
        this.fullPackDownloads.delete(lang);
      }
    });
    this.fullPackDownloads.set(lang, task);
    return task;
  }

  /**
   * Registers an already-present `wbw-<lang>.db` in the SQLite directory (e.g.
   * after an external import or in tests) and notifies subscribers.
   */
  async registerFullPack(lang: WbwOnDemandLanguageCode): Promise<boolean> {
    const db = await this._openAndValidateFullPack(lang);
    if (!db) return false;
    const prev = this.fullPackDbs.get(lang);
    if (prev && prev !== db) {
      await prev.closeAsync().catch(() => undefined);
    }
    this.fullPackDbs.set(lang, db);
    this._clearLocalizedMemoryCache(lang);
    this._notify();
    return true;
  }

  private async _getBaseVerseWords(verseKey: string): Promise<WBWWord[]> {
    const cached = this.baseCache.get(verseKey);
    if (cached) return cached;

    if (!this.db) return [];

    const rows = await this.db.getAllAsync<{
      position: number;
      text_uthmani: string;
      translation: string;
      transliteration: string;
      audio_url: string;
    }>(
      'SELECT position, text_uthmani, translation, transliteration, audio_url FROM words WHERE verse_key = ? ORDER BY position',
      [verseKey],
    );

    const words: WBWWord[] = rows.map(row => ({
      position: row.position,
      textUthmani: row.text_uthmani || '',
      translation: readable(row.translation),
      transliteration:
        readable(row.transliteration) ||
        (WBW_TRANSLITERATION_FIXES[`${verseKey}:${row.position}`] ?? ''),
      audioUrl: row.audio_url,
      translationLanguage: WBW_BUNDLED_LANGUAGE,
    }));

    this.baseCache.set(verseKey, words);
    return words;
  }

  private async _readLocalLocalizedVerse(
    verseKey: string,
    lang: WbwOnDemandLanguageCode,
    baseWords: readonly WBWWord[],
  ): Promise<WBWWord[] | null> {
    const memKey = localizedCacheKey(lang, verseKey);
    const mem = this.localizedCache.get(memKey);
    if (mem) return mem;

    // Tier 1: Installed full language pack (`wbw-<lang>.db`)
    const fullPack = await this._getFullPackDb(lang);
    if (fullPack) {
      try {
        const rows = await fullPack.getAllAsync<{
          position: number;
          translation: string;
        }>(
          'SELECT position, translation FROM words WHERE verse_key = ? ORDER BY position',
          [verseKey],
        );
        if (rows.length > 0) {
          const map = new Map<number, string>(
            rows.map(r => [r.position, r.translation]),
          );
          const merged = applyLocalizedTranslations(baseWords, map, lang);
          this.localizedCache.set(memKey, merged);
          return merged;
        }
      } catch (error) {
        console.warn(
          `[WBWDataService] Full pack read failed for ${lang} ${verseKey}:`,
          error,
        );
      }
    }

    // Tier 2: Per-surah SQLite cache (`wbw-cache-<lang>.db`)
    const chapter = parseChapterNumber(verseKey);
    if (chapter === null) return null;

    const cacheDb = await this._openCacheDbSafe(lang);
    if (!cacheDb || !this.cachedChapters.get(lang)?.has(chapter)) {
      return null;
    }

    try {
      const rows = await cacheDb.getAllAsync<{
        position: number;
        translation: string;
      }>(
        'SELECT position, translation FROM word_translations WHERE verse_key = ? ORDER BY position',
        [verseKey],
      );
      if (rows.length === 0) return null;

      const map = new Map<number, string>(
        rows.map(r => [r.position, r.translation]),
      );
      const merged = applyLocalizedTranslations(baseWords, map, lang);
      this.localizedCache.set(memKey, merged);
      return merged;
    } catch (error) {
      console.warn(
        `[WBWDataService] Cache read failed for ${lang} ${verseKey}:`,
        error,
      );
      return null;
    }
  }

  private async _getFullPackDb(
    lang: WbwOnDemandLanguageCode,
  ): Promise<SQLite.SQLiteDatabase | null> {
    if (this.fullPackDbs.has(lang)) {
      return this.fullPackDbs.get(lang) ?? null;
    }

    const sqliteDir = FileSystem.documentDirectory
      ? `${FileSystem.documentDirectory}SQLite/`
      : null;
    if (!sqliteDir) {
      this.fullPackDbs.set(lang, null);
      return null;
    }

    try {
      const info = await FileSystem.getInfoAsync(
        `${sqliteDir}${fullPackDbName(lang)}`,
      );
      if (!info.exists || !('size' in info) || (info.size ?? 0) <= 0) {
        this.fullPackDbs.set(lang, null);
        return null;
      }
    } catch {
      this.fullPackDbs.set(lang, null);
      return null;
    }

    const db = await this._openAndValidateFullPack(lang);
    this.fullPackDbs.set(lang, db);
    return db;
  }

  private async _openAndValidateFullPack(
    lang: WbwOnDemandLanguageCode,
  ): Promise<SQLite.SQLiteDatabase | null> {
    const dbName = fullPackDbName(lang);
    try {
      const db = await SQLite.openDatabaseAsync(dbName);
      const table = await db
        .getFirstAsync<{
          name: string;
        }>(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='words';",
        )
        .catch(() => null);
      if (!table) {
        await db.closeAsync().catch(() => undefined);
        return null;
      }
      return db;
    } catch {
      return null;
    }
  }

  private async _doDownloadLanguagePack(
    lang: WbwOnDemandLanguageCode,
  ): Promise<boolean> {
    const url = this.getRemotePackUrl(lang);
    const sqliteDir = FileSystem.documentDirectory
      ? `${FileSystem.documentDirectory}SQLite/`
      : null;
    if (!url || !sqliteDir) return false;

    const dbName = fullPackDbName(lang);
    const finalPath = `${sqliteDir}${dbName}`;
    const tempPath = `${finalPath}.tmp`;

    try {
      await FileSystem.makeDirectoryAsync(sqliteDir, {intermediates: true});
      const result = await FileSystem.downloadAsync(url, tempPath);
      if (result.status !== 200) {
        await FileSystem.deleteAsync(tempPath, {idempotent: true}).catch(
          () => undefined,
        );
        return false;
      }

      const prevDb = this.fullPackDbs.get(lang);
      if (prevDb) {
        await prevDb.closeAsync().catch(() => undefined);
        this.fullPackDbs.delete(lang);
      }

      await FileSystem.deleteAsync(finalPath, {idempotent: true}).catch(
        () => undefined,
      );
      await FileSystem.moveAsync({from: tempPath, to: finalPath});

      const db = await this._openAndValidateFullPack(lang);
      if (!db) {
        await FileSystem.deleteAsync(finalPath, {idempotent: true}).catch(
          () => undefined,
        );
        this.fullPackDbs.set(lang, null);
        return false;
      }

      this.fullPackDbs.set(lang, db);
      this._clearLocalizedMemoryCache(lang);
      this._notify();
      return true;
    } catch (error) {
      console.warn(
        `[WBWDataService] Failed to download language pack ${lang}:`,
        error,
      );
      await FileSystem.deleteAsync(tempPath, {idempotent: true}).catch(
        () => undefined,
      );
      return false;
    }
  }

  private async _openCacheDbSafe(
    lang: WbwOnDemandLanguageCode,
  ): Promise<SQLite.SQLiteDatabase | null> {
    try {
      return await this._openCacheDb(lang);
    } catch (error) {
      console.warn(
        `[WBWDataService] Could not open cache DB for ${lang}:`,
        error,
      );
      return null;
    }
  }

  private _openCacheDb(
    lang: WbwOnDemandLanguageCode,
  ): Promise<SQLite.SQLiteDatabase> {
    const existing = this.cacheDbs.get(lang);
    if (existing) return existing;

    const opening = (async () => {
      const db = await SQLite.openDatabaseAsync(cacheDbName(lang));
      await db.execAsync(`
        CREATE TABLE IF NOT EXISTS cached_chapters (
          chapter_number INTEGER PRIMARY KEY,
          fetched_at INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS word_translations (
          verse_key TEXT NOT NULL,
          position INTEGER NOT NULL,
          translation TEXT NOT NULL,
          PRIMARY KEY (verse_key, position)
        );
        CREATE INDEX IF NOT EXISTS idx_wt_verse ON word_translations (verse_key);
      `);

      const rows = await db.getAllAsync<{chapter_number: number}>(
        'SELECT chapter_number FROM cached_chapters',
      );
      const chapterSet = new Set<number>(rows.map(r => r.chapter_number));
      this.cachedChapters.set(lang, chapterSet);
      if (chapterSet.size > 0) {
        this._notify();
      }
      return db;
    })().catch(error => {
      this.cacheDbs.delete(lang);
      throw error;
    });

    this.cacheDbs.set(lang, opening);
    return opening;
  }

  private _enqueueWrite(
    lang: WbwOnDemandLanguageCode,
    task: () => Promise<void>,
  ): Promise<void> {
    const prev = this.writeQueues.get(lang) ?? Promise.resolve();
    const next = prev.then(task, task);
    this.writeQueues.set(lang, next);
    return next;
  }

  private async _fetchAndPersistChapter(
    chapter: number,
    lang: WbwOnDemandLanguageCode,
    cacheDb: SQLite.SQLiteDatabase | null,
  ): Promise<boolean> {
    const key = chapterKey(lang, chapter);
    try {
      const entries = await this._fetchChapterFromQuranCom(chapter, lang);
      if (entries.length === 0) {
        this.failedChapterRetryAfter.set(key, Date.now() + FAILURE_COOLDOWN_MS);
        return false;
      }

      if (cacheDb) {
        const fetchedAt = Date.now();
        await this._enqueueWrite(lang, async () => {
          await cacheDb.withTransactionAsync(async () => {
            for (const entry of entries) {
              await cacheDb.runAsync(
                'INSERT OR REPLACE INTO word_translations (verse_key, position, translation) VALUES (?, ?, ?)',
                [entry.verseKey, entry.position, entry.translation],
              );
            }
            await cacheDb.runAsync(
              'INSERT OR REPLACE INTO cached_chapters (chapter_number, fetched_at) VALUES (?, ?)',
              [chapter, fetchedAt],
            );
          });
        });

        let chapters = this.cachedChapters.get(lang);
        if (!chapters) {
          chapters = new Set<number>();
          this.cachedChapters.set(lang, chapters);
        }
        chapters.add(chapter);
      }

      // Group fetched translations by verse so in-memory cache is immediately
      // warm for any verse of this chapter already in `baseCache`.
      const byVerse = new Map<string, Map<number, string>>();
      for (const entry of entries) {
        let verseMap = byVerse.get(entry.verseKey);
        if (!verseMap) {
          verseMap = new Map<number, string>();
          byVerse.set(entry.verseKey, verseMap);
        }
        verseMap.set(entry.position, entry.translation);
      }

      for (const [verseKey, translationsByPos] of byVerse) {
        const base = this.baseCache.get(verseKey);
        if (base) {
          this.localizedCache.set(
            localizedCacheKey(lang, verseKey),
            applyLocalizedTranslations(base, translationsByPos, lang),
          );
        }
      }

      this.failedChapterRetryAfter.delete(key);
      this._notify();
      return true;
    } catch (error) {
      console.warn(
        `[WBWDataService] On-demand fetch failed for ${lang} chapter ${chapter}:`,
        error,
      );
      this.failedChapterRetryAfter.set(key, Date.now() + FAILURE_COOLDOWN_MS);
      return false;
    }
  }

  private async _fetchChapterFromQuranCom(
    chapter: number,
    lang: WbwOnDemandLanguageCode,
  ): Promise<CachedTranslationEntry[]> {
    const quranComLang = WBW_SUPPORTED_LANGUAGES[lang].quranComLang;
    const entries: CachedTranslationEntry[] = [];
    let page = 1;
    let totalPages = 1;

    while (page <= totalPages && page <= MAX_CHAPTER_PAGES) {
      const url =
        `${WBW_QURAN_API_BASE}/verses/by_chapter/${chapter}` +
        `?language=${encodeURIComponent(quranComLang)}` +
        `&words=true&per_page=${PER_PAGE}&page=${page}` +
        '&word_fields=text_uthmani';

      const json =
        await this._fetchJsonWithTimeout<QuranComChapterResponse>(url);
      const verses = json.verses;
      if (!Array.isArray(verses) || verses.length === 0) {
        break;
      }

      const reportedTotal = json.pagination?.total_pages;
      if (
        typeof reportedTotal === 'number' &&
        Number.isInteger(reportedTotal) &&
        reportedTotal >= 1
      ) {
        totalPages = reportedTotal;
      }

      for (const verse of verses) {
        if (!verse.verse_key || !Array.isArray(verse.words)) continue;
        for (const word of verse.words) {
          if (word.char_type_name !== 'word') continue;
          if (typeof word.position !== 'number' || word.position < 1) continue;
          const text = readable(word.translation?.text);
          if (!text) continue;
          entries.push({
            verseKey: verse.verse_key,
            position: word.position,
            translation: text,
          });
        }
      }

      page++;
    }

    return entries;
  }

  private async _fetchJsonWithTimeout<T>(url: string): Promise<T> {
    const hasAbort = typeof AbortController !== 'undefined';
    const controller = hasAbort ? new AbortController() : null;
    const timer = controller
      ? setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS)
      : null;

    try {
      const response = await fetch(
        url,
        controller ? {signal: controller.signal} : undefined,
      );
      if (!response.ok) {
        throw new Error(`HTTP ${response.status} from ${url}`);
      }
      return (await response.json()) as T;
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  private _clearLocalizedMemoryCache(lang: WbwOnDemandLanguageCode): void {
    const prefix = `${lang}:`;
    for (const key of this.localizedCache.keys()) {
      if (key.startsWith(prefix)) {
        this.localizedCache.delete(key);
      }
    }
  }

  /**
   * Closes all open SQLite handles and clears in-memory state. Used by tests
   * to simulate app relaunches or switch languages cleanly.
   */
  async resetForTesting(): Promise<void> {
    if (this.db) {
      await this.db.closeAsync().catch(() => undefined);
      this.db = null;
    }
    for (const db of this.fullPackDbs.values()) {
      if (db) await db.closeAsync().catch(() => undefined);
    }
    for (const promise of this.cacheDbs.values()) {
      const db = await promise.catch(() => null);
      if (db) await db.closeAsync().catch(() => undefined);
    }
    this.fullPackDbs.clear();
    this.fullPackDownloads.clear();
    this.cacheDbs.clear();
    this.cachedChapters.clear();
    this.writeQueues.clear();
    this.inFlightChapters.clear();
    this.failedChapterRetryAfter.clear();
    this.baseCache.clear();
    this.localizedCache.clear();
    this._initialized = false;
    this._initializing = null;
    this._languageOverride = null;
    this._remoteBaseUrl = normalizeRemoteBaseUrl(
      process.env.EXPO_PUBLIC_WBW_CDN_URL,
    );
    this._listeners.clear();
    this._cacheVersion = 0;
  }
}

export const wbwDataService = new WBWDataService();
