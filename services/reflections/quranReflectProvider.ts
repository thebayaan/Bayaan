/**
 * RFC-018 provider for Bayaan: QuranReflect reflections on one ayah, read
 * through the Bayaan backend (`GET /v1/qf/reflections`), which holds the
 * Quran Foundation credentials. The backend applies the same filters
 * Quran.com uses for its ayah reflections tab: reviewed, verified
 * reflections only.
 *
 * Both reflection surfaces (the inline card under an ayah and the
 * long-press popup) call this for the same ayah, so results are cached here
 * by ayah and language, and concurrent calls share one request (RFC-018
 * makes provider caching load-bearing).
 */
import {currentLanguage} from '@/i18n/language';
import {resolveContentApiBase} from '@/services/content/contentApi';
import type {
  CommunityReflection,
  CommunityReflectionsProvider,
} from '@/types/CommunityReflection';

const REQUEST_TIMEOUT_MS = 10_000;
const CACHE_TTL_MS = 5 * 60_000;
const CACHE_MAX_ENTRIES = 200;
const PAGE_LIMIT = 10;
const FALLBACK_LANGUAGE = 'en';

/** Language codes the backend maps to QuranReflect languages. */
const SUPPORTED_LANGUAGES = new Set([
  'ar',
  'bn',
  'en',
  'es',
  'fa',
  'fr',
  'id',
  'it',
  'ms',
  'nl',
  'pt',
  'ru',
  'sq',
  'sw',
  'th',
  'tr',
  'ur',
  'zh',
]);

interface CachedReflections {
  expiresAt: number;
  reflections: CommunityReflection[];
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isReflection(value: unknown): value is CommunityReflection {
  if (!isRecord(value) || !isRecord(value.author)) return false;
  return (
    typeof value.id === 'string' &&
    typeof value.author.name === 'string' &&
    typeof value.author.handle === 'string' &&
    typeof value.author.verified === 'boolean' &&
    typeof value.body === 'string' &&
    typeof value.likesCount === 'number' &&
    typeof value.commentsCount === 'number' &&
    typeof value.publishedAt === 'string' &&
    typeof value.url === 'string' &&
    typeof value.language === 'string'
  );
}

/**
 * The reader's language first, then English, so an ayah with no reflections
 * in the reader's language still shows English ones.
 */
export function reflectionLanguages(locale?: string): string[] {
  const primary = (locale ?? currentLanguage).toLowerCase().split(/[-_]/)[0];
  const languages = [primary, FALLBACK_LANGUAGE].filter(code =>
    SUPPORTED_LANGUAGES.has(code),
  );
  return [...new Set(languages)];
}

export interface QuranReflectProviderOptions {
  fetchImpl?: typeof fetch;
  now?: () => number;
  resolveBase?: () => string | null;
  apiKey?: () => string;
}

export function createQuranReflectProvider(
  options: QuranReflectProviderOptions = {},
): CommunityReflectionsProvider {
  const fetchImpl = options.fetchImpl ?? fetch;
  const now = options.now ?? Date.now;
  const resolveBase = options.resolveBase ?? resolveContentApiBase;
  const apiKey =
    options.apiKey ?? (() => process.env.EXPO_PUBLIC_BAYAAN_API_KEY ?? '');
  const cache = new Map<string, CachedReflections>();
  const inFlight = new Map<string, Promise<CommunityReflection[]>>();

  function remember(key: string, reflections: CommunityReflection[]) {
    cache.delete(key);
    if (cache.size >= CACHE_MAX_ENTRIES) {
      const oldest = cache.keys().next().value;
      if (oldest !== undefined) cache.delete(oldest);
    }
    cache.set(key, {expiresAt: now() + CACHE_TTL_MS, reflections});
  }

  async function request(
    base: string,
    verseKey: string,
    languages: string[],
  ): Promise<CommunityReflection[]> {
    const params = new URLSearchParams({
      verse_key: verseKey,
      lang: languages.join(','),
      sort: 'popular',
      limit: String(PAGE_LIMIT),
    });
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);
    try {
      const response = await fetchImpl(
        `${base}/v1/qf/reflections?${params.toString()}`,
        {
          headers: {Authorization: `Bearer ${apiKey()}`},
          signal: controller.signal,
        },
      );
      if (!response.ok) throw new Error(`reflections_${response.status}`);
      let body: unknown;
      try {
        body = JSON.parse(await response.text());
      } catch {
        throw new Error('reflections_malformed');
      }
      const data = isRecord(body) && isRecord(body.data) ? body.data : null;
      if (!data || !Array.isArray(data.reflections)) {
        throw new Error('reflections_malformed');
      }
      return data.reflections.filter(isReflection);
    } finally {
      clearTimeout(timer);
    }
  }

  return (surahNumber, ayahNumber, locale) => {
    const base = resolveBase();
    if (!base) return Promise.reject(new Error('reflections_unconfigured'));
    const verseKey = `${surahNumber}:${ayahNumber}`;
    const languages = reflectionLanguages(locale);
    const key = `${verseKey}|${languages.join(',')}`;
    const cached = cache.get(key);
    if (cached && cached.expiresAt > now()) {
      return Promise.resolve(cached.reflections);
    }
    const pending = inFlight.get(key);
    if (pending) return pending;
    const next = request(base, verseKey, languages)
      .then(reflections => {
        remember(key, reflections);
        return reflections;
      })
      .finally(() => inFlight.delete(key));
    inFlight.set(key, next);
    return next;
  };
}

/** Bayaan's provider, wired in `config/branding.js`. */
export const quranReflectProvider = createQuranReflectProvider();
