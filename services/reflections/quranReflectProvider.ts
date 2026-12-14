// @ai-generated
/**
 * RFC-018 provider for Bayaan: QuranReflect reflections on one ayah, read
 * through the Bayaan backend (`GET /v1/qf/reflections`), which holds the
 * Quran Foundation credentials. The backend applies the same filters
 * Quran.com uses for its ayah reflections tab: reviewed, verified
 * reflections only.
 *
 * The app asks for its own language only. The backend returns reflections
 * in that language, or the English ones when an ayah has none in it.
 *
 * Both reflection surfaces (the inline card under an ayah and the
 * long-press popup) call this for the same ayah, so results are cached here
 * by ayah and language, and concurrent calls share one request (RFC-018
 * makes provider caching load-bearing).
 *
 * Failures must not turn scrolling into a request per ayah: a failed ayah
 * is not asked again for a minute, any failure pauses every request for the
 * backend's Retry-After (or 30 seconds), and a refused API key or a backend
 * with reflections turned off stops requests for the rest of the session.
 * A request the reader made (`refresh`, from the popup) skips the minute and
 * the pause.
 *
 * The backend is the QF BFF: `branding.qfBffBase`, else
 * EXPO_PUBLIC_BAYAAN_API_URL (`bayaanAuthConfig.apiUrl`).
 */
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import {currentLanguage} from '@/i18n/language';
import type {
  CommunityReflection,
  CommunityReflectionsProvider,
} from '@/types/CommunityReflection';

const REQUEST_TIMEOUT_MS = 10_000;
const CACHE_TTL_MS = 5 * 60_000;
const CACHE_MAX_ENTRIES = 200;
const PAGE_LIMIT = 10;
const FALLBACK_LANGUAGE = 'en';
const FAILURE_TTL_MS = 60_000;
const DEFAULT_PAUSE_MS = 30_000;
const MAX_PAUSE_MS = 15 * 60_000;
/** Backend answers that will not change during this session. */
const SESSION_STOP_STATUSES = new Set([401, 403]);
const DISABLED_CODE = 'QF_REFLECTIONS_DISABLED';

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
  reflections: CommunityReflection[] | null;
  error?: Error;
}

/** A failed request, with what it tells the provider about retrying. */
class ReflectionsRequestError extends Error {
  constructor(
    message: string,
    readonly stopSession = false,
    readonly retryAfterMs: number | null = null,
  ) {
    super(message);
    this.name = 'ReflectionsRequestError';
  }
}

function readRetryAfterMs(response: Response): number | null {
  const seconds = Number(response.headers.get('retry-after'));
  return Number.isFinite(seconds) && seconds > 0
    ? Math.min(seconds * 1000, MAX_PAUSE_MS)
    : null;
}

async function failureFor(
  response: Response,
): Promise<ReflectionsRequestError> {
  const message = `reflections_${response.status}`;
  if (SESSION_STOP_STATUSES.has(response.status)) {
    return new ReflectionsRequestError(message, true);
  }
  let code: unknown;
  try {
    const body: unknown = JSON.parse(await response.text());
    code = isRecord(body) && isRecord(body.error) ? body.error.code : undefined;
  } catch {
    code = undefined;
  }
  return new ReflectionsRequestError(
    message,
    code === DISABLED_CODE,
    readRetryAfterMs(response),
  );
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
    typeof value.language === 'string' &&
    (value.type === undefined ||
      value.type === 'reflection' ||
      value.type === 'lesson')
  );
}

/**
 * The reader's language when QuranReflect has it, else English. The backend
 * falls back to English for an ayah with no reflections in it.
 */
export function reflectionLanguage(locale?: string): string {
  const primary = (locale ?? currentLanguage).toLowerCase().split(/[-_]/)[0];
  return SUPPORTED_LANGUAGES.has(primary) ? primary : FALLBACK_LANGUAGE;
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
  const resolveBase =
    options.resolveBase ??
    (() => bayaanAuthConfig.apiUrl.replace(/\/+$/, '') || null);
  const apiKey =
    options.apiKey ?? (() => process.env.EXPO_PUBLIC_BAYAAN_API_KEY ?? '');
  const cache = new Map<string, CachedReflections>();
  const inFlight = new Map<string, Promise<CommunityReflection[]>>();
  let stopped: Error | null = null;
  let pausedUntil = 0;

  function remember(key: string, entry: CachedReflections) {
    cache.delete(key);
    if (cache.size >= CACHE_MAX_ENTRIES) {
      const oldest = cache.keys().next().value;
      if (oldest !== undefined) cache.delete(oldest);
    }
    cache.set(key, entry);
  }

  function recordFailure(key: string, cause: unknown): Error {
    const error =
      cause instanceof Error ? cause : new Error('reflections_failed');
    if (error instanceof ReflectionsRequestError && error.stopSession) {
      stopped = error;
      return error;
    }
    const pauseMs =
      error instanceof ReflectionsRequestError && error.retryAfterMs !== null
        ? error.retryAfterMs
        : DEFAULT_PAUSE_MS;
    pausedUntil = Math.max(pausedUntil, now() + pauseMs);
    remember(key, {
      expiresAt: now() + FAILURE_TTL_MS,
      reflections: null,
      error,
    });
    return error;
  }

  async function request(
    base: string,
    verseKey: string,
    language: string,
  ): Promise<CommunityReflection[]> {
    const params = new URLSearchParams({
      verse_key: verseKey,
      lang: language,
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
      if (!response.ok) throw await failureFor(response);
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

  return (surahNumber, ayahNumber, locale, requestOptions) => {
    const refresh = requestOptions?.refresh === true;
    if (stopped) return Promise.reject(stopped);
    const base = resolveBase();
    if (!base) return Promise.reject(new Error('reflections_unconfigured'));
    const verseKey = `${surahNumber}:${ayahNumber}`;
    const language = reflectionLanguage(locale);
    const key = `${verseKey}|${language}`;
    const cached = cache.get(key);
    if (cached && cached.expiresAt > now()) {
      if (cached.reflections) return Promise.resolve(cached.reflections);
      if (!refresh) return Promise.reject(cached.error);
    }
    const pending = inFlight.get(key);
    if (pending) return pending;
    if (!refresh && pausedUntil > now()) {
      return Promise.reject(new Error('reflections_paused'));
    }
    const next = request(base, verseKey, language)
      .then(
        reflections => {
          remember(key, {expiresAt: now() + CACHE_TTL_MS, reflections});
          return reflections;
        },
        (cause: unknown) => {
          throw recordFailure(key, cause);
        },
      )
      .finally(() => inFlight.delete(key));
    inFlight.set(key, next);
    return next;
  };
}

/** Bayaan's provider, wired in `config/branding.js`. */
export const quranReflectProvider = createQuranReflectProvider();
