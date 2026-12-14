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
/** After a failed fetch, stop asking for a while (the flag may be off). */
const FAILURE_BACKOFF_MS = 5 * 60_000;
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

/** Last failed fetch, per process: no request storm while the route is off. */
let lastFailureAt: number | null = null;

export function resetChapterInfoBackoffForTests(): void {
  lastFailureAt = null;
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
  const raw = storage.getString(cacheKey(chapterId, language));
  if (!raw) return null;
  try {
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
    // A corrupt entry is refetched.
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
    const response = await deps.fetchImpl(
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
    if (!response.ok) throw new Error(`chapter_info_${response.status}`);
    const info = parseChapterInfoResponse(await response.json(), chapterId);
    if (!info) throw new Error('chapter_info_malformed');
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

  const backingOff =
    lastFailureAt !== null && now - lastFailureAt < FAILURE_BACKOFF_MS;
  if (deps.apiBase && deps.apiKey && !backingOff) {
    try {
      const info = await fetchChapterInfo(deps, chapterId, language);
      const entry: CachedChapterInfo = {
        v: CACHE_VERSION,
        fetchedAt: deps.now(),
        info,
      };
      deps.storage.set(cacheKey(chapterId, language), JSON.stringify(entry));
      lastFailureAt = null;
      return info;
    } catch (error) {
      lastFailureAt = deps.now();
      console.warn('[chapterInfo] falling back:', (error as Error).message);
    }
  }
  return cached?.info ?? bundledChapterInfo(chapterId, deps);
}
