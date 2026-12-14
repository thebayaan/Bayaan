// @ai-generated
// Surah introductions ("About this surah") from Quran Foundation's chapter
// info, read through the Bayaan backend (GET /v1/qf/chapters/:id/info).
// Each chapter is kept on the device once fetched; offline, on any error, or
// before the backend serves it, the bundled English text (data/surahInfo.json,
// Maududi's Tafhim al-Qur'an) is shown instead.
import {createMMKV} from 'react-native-mmkv';

import {resolveContentApiBase} from '@/services/content/contentApi';

const REQUEST_TIMEOUT_MS = 10_000;
/** A cached introduction younger than this is shown without asking again. */
const FRESH_MS = 7 * 24 * 60 * 60_000;
/**
 * After the backend is unreachable or unavailable (route off, 5xx, 429,
 * timeout), no chapter is asked for this long unless Retry-After says
 * otherwise; Retry-After is capped at an hour.
 */
const GLOBAL_BACKOFF_MS = 5 * 60_000;
const MAX_RETRY_AFTER_MS = 60 * 60_000;
/** After a 400/404 or a malformed answer, only that chapter waits. */
const CHAPTER_BACKOFF_MS = 30 * 60_000;
const CHAPTER_COUNT = 114;
const CACHE_VERSION = 1;

/** The attribution Quran Foundation gives the bundled text (resource 58). */
export const BUNDLED_SOURCE =
  "Sayyid Abul Ala Maududi - Tafhim al-Qur'an - The Meaning of the Quran";

export interface ChapterInfo {
  chapterId: number;
  /** Language of `html`, an ISO 639-1 code. */
  language: string;
  /** Formatting-only HTML; the backend strips links, styles and scripts. */
  html: string;
  /** Attribution to show with the text. */
  source: string | null;
  origin: 'quran-foundation' | 'bundled';
}

interface CachedChapterInfo {
  v: number;
  fetchedAt: number;
  info: ChapterInfo;
}

export interface ChapterInfoStorage {
  getString(key: string): string | undefined;
  set(key: string, value: string): void;
}

export interface ChapterInfoDeps {
  storage: ChapterInfoStorage;
  fetchImpl: typeof fetch;
  now: () => number;
  apiBase: string | null;
  apiKey: string | null;
  bundled: (chapterId: number) => {text?: unknown} | undefined;
}

let defaultStorage: ChapterInfoStorage | null = null;

function defaultDeps(): ChapterInfoDeps {
  defaultStorage ??= createMMKV({id: 'qf-chapter-info'});
  return {
    storage: defaultStorage,
    fetchImpl: fetch,
    now: Date.now,
    apiBase: resolveContentApiBase(),
    apiKey: process.env.EXPO_PUBLIC_BAYAAN_API_KEY || null,
    // Required on first use so the 0.9 MB file is not parsed at startup.
    bundled: chapterId => require('@/data/surahInfo.json')[String(chapterId)],
  };
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isChapterId(chapterId: number): boolean {
  return (
    Number.isInteger(chapterId) && chapterId >= 1 && chapterId <= CHAPTER_COUNT
  );
}

function cacheKey(chapterId: number, language: string): string {
  return `${chapterId}:${language}`;
}

/**
 * A failed fetch. `scope` says what it says about the backend: `chapter`
 * when only this chapter and language failed (400, 404, a malformed
 * answer), `global` when the backend itself is off or unreachable.
 */
class ChapterInfoFetchError extends Error {
  constructor(
    message: string,
    readonly scope: 'chapter' | 'global',
    readonly waitMs: number | null = null,
  ) {
    super(message);
  }
}

/** Per process: no request storm while the route is off or down. */
let globalBackoffUntil = 0;
const chapterBackoffUntil = new Map<string, number>();

export function resetChapterInfoBackoffForTests(): void {
  globalBackoffUntil = 0;
  chapterBackoffUntil.clear();
}

/** Retry-After in ms (seconds or an HTTP date), capped; null if absent. */
function retryAfterMs(response: Response, now: number): number | null {
  const raw = response.headers?.get?.('Retry-After')?.trim();
  if (!raw) return null;
  const ms = /^\d+$/.test(raw) ? Number(raw) * 1000 : Date.parse(raw) - now;
  if (!Number.isFinite(ms) || ms <= 0) return null;
  return Math.min(ms, MAX_RETRY_AFTER_MS);
}

function recordFailure(error: unknown, key: string, now: number): void {
  if (error instanceof ChapterInfoFetchError && error.scope === 'chapter') {
    chapterBackoffUntil.set(key, now + CHAPTER_BACKOFF_MS);
    return;
  }
  const wait =
    error instanceof ChapterInfoFetchError && error.waitMs !== null
      ? error.waitMs
      : GLOBAL_BACKOFF_MS;
  globalBackoffUntil = Math.max(globalBackoffUntil, now + wait);
}

function isBackingOff(key: string, now: number): boolean {
  return now < globalBackoffUntil || now < (chapterBackoffUntil.get(key) ?? 0);
}

/** The bundled English introduction, or null for an unknown chapter. */
export function bundledChapterInfo(
  chapterId: number,
  deps: Pick<ChapterInfoDeps, 'bundled'> = defaultDeps(),
): ChapterInfo | null {
  if (!isChapterId(chapterId)) return null;
  const entry = deps.bundled(chapterId);
  if (!entry || typeof entry.text !== 'string' || !entry.text) return null;
  return {
    chapterId,
    language: 'en',
    html: entry.text,
    source: BUNDLED_SOURCE,
    origin: 'bundled',
  };
}

function readCache(
  storage: ChapterInfoStorage,
  chapterId: number,
  language: string,
): CachedChapterInfo | null {
  try {
    // Storage can throw (native MMKV); a failed read is a cache miss.
    const raw = storage.getString(cacheKey(chapterId, language));
    if (!raw) return null;
    const parsed: unknown = JSON.parse(raw);
    if (
      isRecord(parsed) &&
      parsed.v === CACHE_VERSION &&
      typeof parsed.fetchedAt === 'number' &&
      isRecord(parsed.info) &&
      parsed.info.chapterId === chapterId &&
      typeof parsed.info.html === 'string' &&
      typeof parsed.info.language === 'string'
    ) {
      return parsed as unknown as CachedChapterInfo;
    }
  } catch {
    // A corrupt or unreadable entry is refetched.
  }
  return null;
}

/** The introduction kept on the device from an earlier fetch, any age. */
export function cachedChapterInfo(
  chapterId: number,
  language: string,
  deps: Pick<ChapterInfoDeps, 'storage'> = defaultDeps(),
): ChapterInfo | null {
  if (!isChapterId(chapterId)) return null;
  return readCache(deps.storage, chapterId, language)?.info ?? null;
}

/**
 * What to show before loading finishes: the device copy, else the bundled
 * English text, so the sheet never opens empty. Never throws.
 */
export function initialChapterInfo(
  chapterId: number,
  language: string,
): ChapterInfo | null {
  try {
    const deps = defaultDeps();
    return (
      cachedChapterInfo(chapterId, language, deps) ??
      bundledChapterInfo(chapterId, deps)
    );
  } catch {
    return safeBundledChapterInfo(chapterId);
  }
}

/** The bundled text with the default loader, or null if even that fails. */
export function safeBundledChapterInfo(chapterId: number): ChapterInfo | null {
  try {
    return bundledChapterInfo(chapterId, {
      bundled: id => require('@/data/surahInfo.json')[String(id)],
    });
  } catch {
    return null;
  }
}

/** Parses the backend's `{data: ChapterInfo}` body. */
export function parseChapterInfoResponse(
  body: unknown,
  chapterId: number,
): ChapterInfo | null {
  const data = isRecord(body) ? body.data : null;
  if (
    !isRecord(data) ||
    data.chapter_id !== chapterId ||
    typeof data.text !== 'string' ||
    !data.text ||
    typeof data.language !== 'string'
  ) {
    return null;
  }
  return {
    chapterId,
    language: data.language,
    html: data.text,
    source:
      typeof data.source === 'string' && data.source.trim()
        ? data.source.trim()
        : null,
    origin: 'quran-foundation',
  };
}

async function fetchChapterInfo(
  deps: ChapterInfoDeps,
  chapterId: number,
  language: string,
): Promise<ChapterInfo> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);
  try {
    let response: Response;
    try {
      response = await deps.fetchImpl(
        `${
          deps.apiBase
        }/v1/qf/chapters/${chapterId}/info?language=${encodeURIComponent(
          language,
        )}`,
        {
          headers: {Authorization: `Bearer ${deps.apiKey}`},
          signal: controller.signal,
        },
      );
    } catch {
      throw new ChapterInfoFetchError('chapter_info_network', 'global');
    }
    if (!response.ok) {
      const scope =
        response.status === 400 || response.status === 404
          ? 'chapter'
          : 'global';
      throw new ChapterInfoFetchError(
        `chapter_info_${response.status}`,
        scope,
        retryAfterMs(response, deps.now()),
      );
    }
    let body: unknown;
    try {
      body = await response.json();
    } catch {
      throw new ChapterInfoFetchError('chapter_info_malformed', 'chapter');
    }
    const info = parseChapterInfoResponse(body, chapterId);
    if (!info)
      throw new ChapterInfoFetchError('chapter_info_malformed', 'chapter');
    return info;
  } finally {
    clearTimeout(timer);
  }
}

/**
 * The best introduction available for `chapterId` in `language` (the app
 * language; the backend answers in English where Quran Foundation has none):
 * a fresh device copy, else the backend's, else an older device copy, else
 * the bundled English text. Null only for an unknown chapter.
 */
export async function loadChapterInfo(
  chapterId: number,
  language: string,
  overrides: Partial<ChapterInfoDeps> = {},
): Promise<ChapterInfo | null> {
  if (!isChapterId(chapterId)) return null;
  const deps = {...defaultDeps(), ...overrides};
  const cached = readCache(deps.storage, chapterId, language);
  const now = deps.now();
  if (cached && now - cached.fetchedAt < FRESH_MS) return cached.info;

  const key = cacheKey(chapterId, language);
  if (deps.apiBase && deps.apiKey && !isBackingOff(key, now)) {
    let info: ChapterInfo | null = null;
    try {
      info = await fetchChapterInfo(deps, chapterId, language);
    } catch (error) {
      recordFailure(error, key, deps.now());
      console.warn('[chapterInfo] falling back:', (error as Error).message);
    }
    if (info) {
      chapterBackoffUntil.delete(key);
      try {
        const entry: CachedChapterInfo = {
          v: CACHE_VERSION,
          fetchedAt: deps.now(),
          info,
        };
        deps.storage.set(key, JSON.stringify(entry));
      } catch {
        // Not kept on the device this time; still shown.
      }
      return info;
    }
  }
  return cached?.info ?? bundledChapterInfo(chapterId, deps);
}
