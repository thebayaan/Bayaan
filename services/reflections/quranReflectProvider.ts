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
 * The inline card under an ayah asks for its most popular posts of both
 * types; the long-press popup asks for reflections and lessons apart, page
 * by page (`listByType`). Answers are cached here by ayah, language, type
 * and page, and concurrent calls for the same one share a request (RFC-018
 * makes provider caching load-bearing). At most `MAX_CONCURRENT_REQUESTS`
 * run at once; the rest wait their turn, the popup's first.
 *
 * Failures must not turn scrolling into a request per ayah, and the backend
 * already caches, serves stale pages and sends Retry-After, so the provider
 * keeps two states only:
 *
 * - `pausedUntil`: any failure pauses every passive request (the inline
 *   cards) for the backend's Retry-After, or 30 seconds without one, at most
 *   15 minutes. One failed ayah therefore pauses every inline card.
 * - `stopped`: a refused API key, or a backend with reflections turned off,
 *   stops requests for the rest of the session (`final`).
 *
 * A request the reader made (`refresh`, from the popup) skips the pause,
 * and moves an ayah's queued passive request to the front of the queue
 * instead of waiting behind it. A passive caller may pass an `AbortSignal`:
 * once every caller of a queued request has aborted (its card unmounted or
 * left the screen), the request leaves the queue unsent. A failure during a
 * pause carries `resumed`, which resolves when the pause ends, so a card
 * still on screen asks again then (one timer per provider, none per card).
 *
 * The backend is the Quran Foundation BFF: `branding.qfBffBase`, else
 * EXPO_PUBLIC_BAYAAN_API_URL (`bayaanAuthConfig.apiUrl`).
 */
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import {currentLanguage} from '@/i18n/language';
import {
  BoundedHttpError,
  boundedJsonRequest,
  type BoundedFetch,
} from '@/services/network/boundedHttp';
import type {
  CommunityReflection,
  CommunityReflectionsFailure,
  CommunityReflectionsPage,
  CommunityReflectionsProvider,
  CommunityReflectionsRequestOptions,
  CommunityReflectionType,
} from '@/types/CommunityReflection';
import {recordInteractionsOffered} from './reflectionCapability';

const REQUEST_TIMEOUT_MS = 10_000;
/** The backend caps a feed page at 2 MiB; so does the app. */
const MAX_RESPONSE_BYTES = 2 * 1024 * 1024;
const CACHE_TTL_MS = 5 * 60_000;
const CACHE_MAX_ENTRIES = 200;
const PAGE_LIMIT = 10;
/** The backend serves no page after this one. */
const MAX_PAGE = 50;
const FALLBACK_LANGUAGE = 'en';
/** How long one failure without Retry-After pauses every inline card. */
export const DEFAULT_PAUSE_MS = 30_000;
const MAX_PAUSE_MS = 15 * 60_000;
export const MAX_CONCURRENT_REQUESTS = 3;
/** The backend's 503 body says reflections are off on that deployment. */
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

export type ReflectionsErrorCode =
  /** No backend address is configured. */
  | 'unconfigured'
  /** The backend refused the API key (401 or 403). */
  | 'refused'
  /** The backend has reflections turned off. */
  | 'disabled'
  /** A passive request while the provider is paused after a failure. */
  | 'paused'
  /** Any other HTTP error (see `status`). */
  | 'unavailable'
  /** The request did not complete (network failure or timeout). */
  | 'network'
  /** The response was not a reflections page. */
  | 'malformed'
  /** Every caller of a queued passive request left before it started. */
  | 'aborted';

/** Asking again this session cannot help. */
const FINAL_CODES: ReadonlySet<ReflectionsErrorCode> = new Set([
  'unconfigured',
  'refused',
  'disabled',
]);

export class ReflectionsError
  extends Error
  implements CommunityReflectionsFailure
{
  readonly final: boolean;

  constructor(
    readonly code: ReflectionsErrorCode,
    readonly status: number | null = null,
    /** Set from the backend's Retry-After on a failed response. */
    readonly retryAfterMs: number | null = null,
  ) {
    super(status === null ? `Reflections ${code}` : `Reflections ${status}`);
    this.name = 'ReflectionsError';
    this.final = FINAL_CODES.has(code);
  }
}

function readRetryAfterMs(response: Response): number | null {
  const seconds = Number(response.headers.get('retry-after'));
  return Number.isFinite(seconds) && seconds > 0 ? seconds * 1000 : null;
}

function failureFor(response: Response, body: unknown): ReflectionsError {
  const {status} = response;
  if (status === 401 || status === 403) {
    return new ReflectionsError('refused', status);
  }
  const code =
    isRecord(body) && isRecord(body.error) ? body.error.code : undefined;
  if (code === DISABLED_CODE) return new ReflectionsError('disabled', status);
  return new ReflectionsError(
    'unavailable',
    status,
    readRetryAfterMs(response),
  );
}

function defaultBase(): string | null {
  return bayaanAuthConfig.apiUrl.replace(/\/+$/, '') || null;
}

/** expo/fetch streams response bodies, which the byte cap needs. */
function expoFetch(input: string, init?: RequestInit): Promise<Response> {
  const module = require('expo/fetch') as {fetch: BoundedFetch};
  return module.fetch(input, init);
}

/** Whether Bayaan has a backend to ask; without one the slots stay off. */
export function isQuranReflectConfigured(): boolean {
  return defaultBase() !== null;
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
    (value.author.key === undefined || typeof value.author.key === 'string') &&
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

interface Waiter {
  resolve: () => void;
  reject: (error: ReflectionsError) => void;
}

/** What a request asks for. */
interface FeedQuery {
  verseKey: string;
  language: string;
  /** Only posts of this type; both types when not given. */
  type?: CommunityReflectionType;
  page: number;
}

function feedKey({verseKey, language, type, page}: FeedQuery): string {
  return [verseKey, language, type ?? '', page].join('|');
}

function isOfType(
  post: CommunityReflection,
  type: CommunityReflectionType,
): boolean {
  return (post.type ?? 'reflection') === type;
}

/** One request, shared by every caller asking for the same while it runs. */
interface Load {
  /** Its `inFlight` key (`feedKey`). */
  key: string;
  promise: Promise<CommunityReflectionsPage>;
  /** The reader asked for it: it skips the pause and queues first. */
  refresh: boolean;
  /** Set while it waits for a slot. */
  waiter: Waiter | null;
  /** A caller without an AbortSignal holds it until it settles. */
  pinned: boolean;
  /** Callers with a signal that has not aborted. */
  holders: number;
}

export interface QuranReflectProviderOptions {
  fetchImpl?: BoundedFetch;
  now?: () => number;
  resolveBase?: () => string | null;
  apiKey?: () => string;
}

export function createQuranReflectProvider(
  options: QuranReflectProviderOptions = {},
): CommunityReflectionsProvider {
  const fetchImpl = options.fetchImpl ?? expoFetch;
  const now = options.now ?? Date.now;
  const resolveBase = options.resolveBase ?? defaultBase;
  const apiKey =
    options.apiKey ?? (() => process.env.EXPO_PUBLIC_BAYAAN_API_KEY ?? '');
  const cache = new Map<
    string,
    {expiresAt: number; result: CommunityReflectionsPage}
  >();
  let stopped: ReflectionsError | null = null;
  let pausedUntil = 0;
  let resume: Promise<void> | null = null;
  let active = 0;
  const waiting: Waiter[] = [];
  const inFlight = new Map<string, Load>();

  /** Waits for one of the request slots; the reader's requests go first. */
  function acquireSlot(load: Load): Promise<void> {
    if (active < MAX_CONCURRENT_REQUESTS) {
      active += 1;
      return Promise.resolve();
    }
    return new Promise((resolve, reject) => {
      const waiter: Waiter = {
        resolve: () => {
          load.waiter = null;
          resolve();
        },
        reject: error => {
          load.waiter = null;
          reject(error);
        },
      };
      load.waiter = waiter;
      if (load.refresh) waiting.unshift(waiter);
      else waiting.push(waiter);
    });
  }

  function unqueue(waiter: Waiter): void {
    const index = waiting.indexOf(waiter);
    if (index >= 0) waiting.splice(index, 1);
  }

  function releaseSlot(): void {
    const next = waiting.shift();
    // The slot passes straight to the next request, so `active` stays.
    if (next) next.resolve();
    else active -= 1;
  }

  /** The reader asked for an ayah whose passive request is queued. */
  function promote(load: Load): void {
    load.refresh = true;
    const {waiter} = load;
    if (!waiter) return;
    unqueue(waiter);
    waiting.unshift(waiter);
  }

  /** Counts a caller; one without a signal holds the request for good. */
  function hold(load: Load, signal: AbortSignal | undefined): void {
    if (!signal) {
      load.pinned = true;
      return;
    }
    if (signal.aborted) return;
    load.holders += 1;
    signal.addEventListener(
      'abort',
      () => {
        load.holders -= 1;
        const {waiter} = load;
        if (waiter && !load.refresh && !load.pinned && load.holders === 0) {
          unqueue(waiter);
          // Now, not when the rejection settles: a caller in the same tick
          // (the popup) must start a fresh request, not join this one.
          if (inFlight.get(load.key) === load) inFlight.delete(load.key);
          waiter.reject(new ReflectionsError('aborted'));
        }
      },
      {once: true},
    );
  }

  /** Resolves when the current pause ends; one timer however many wait. */
  function whenResumed(): Promise<void> {
    resume ??= new Promise(resolve => {
      const check = () => {
        const remaining = pausedUntil - now();
        if (remaining > 0) {
          setTimeout(check, remaining);
          return;
        }
        resume = null;
        resolve();
      };
      setTimeout(check, Math.max(0, pausedUntil - now()));
    });
    return resume;
  }

  /** Lets a caller still showing the ayah ask again when the pause ends. */
  function withResume(
    promise: Promise<CommunityReflectionsPage>,
  ): Promise<CommunityReflectionsPage> {
    return promise.catch((cause: unknown) => {
      if (
        cause instanceof ReflectionsError &&
        !cause.final &&
        cause.code !== 'aborted' &&
        pausedUntil > now()
      ) {
        // `resumed` (CommunityReflectionsFailure) resolves when the pause
        // ends. A getter, so the timer runs only once a caller reads it.
        Object.defineProperty(cause, 'resumed', {
          configurable: true,
          get: whenResumed,
        });
      }
      throw cause;
    });
  }

  /** Why a request may not go out now, or null when it may. */
  function blocked(refresh: boolean): ReflectionsError | null {
    if (stopped) return stopped;
    if (!refresh && pausedUntil > now()) {
      return new ReflectionsError('paused');
    }
    return null;
  }

  function remember(key: string, result: CommunityReflectionsPage) {
    cache.delete(key);
    if (cache.size >= CACHE_MAX_ENTRIES) {
      const oldest = cache.keys().next().value;
      if (oldest !== undefined) cache.delete(oldest);
    }
    cache.set(key, {expiresAt: now() + CACHE_TTL_MS, result});
  }

  function recordFailure(error: ReflectionsError): void {
    if (error.final) {
      stopped = error;
      return;
    }
    const pauseMs = Math.min(
      error.retryAfterMs ?? DEFAULT_PAUSE_MS,
      MAX_PAUSE_MS,
    );
    pausedUntil = Math.max(pausedUntil, now() + pauseMs);
  }

  async function request(
    base: string,
    {verseKey, language, type, page}: FeedQuery,
  ): Promise<CommunityReflectionsPage> {
    const params = new URLSearchParams({
      verse_key: verseKey,
      lang: language,
      sort: 'popular',
      limit: String(PAGE_LIMIT),
    });
    if (type) params.set('type', type);
    if (page > 1) params.set('page', String(page));
    let result: {response: Response; body: unknown};
    try {
      result = await boundedJsonRequest(
        fetchImpl,
        `${base}/v1/qf/reflections?${params.toString()}`,
        {headers: {Authorization: `Bearer ${apiKey()}`}},
        {
          timeoutMs: REQUEST_TIMEOUT_MS,
          maxResponseBytes: MAX_RESPONSE_BYTES,
          // The backend says "reflections are off" in its 503 body.
          readErrorBodyStatus: 503,
        },
      );
    } catch (cause) {
      const code =
        cause instanceof BoundedHttpError &&
        (cause.code === 'invalid_json' || cause.code === 'response_too_large')
          ? 'malformed'
          : 'network';
      throw new ReflectionsError(code);
    }
    const {response, body} = result;
    if (!response.ok) throw failureFor(response, body);
    const data = isRecord(body) && isRecord(body.data) ? body.data : null;
    if (!data || !Array.isArray(data.reflections)) {
      throw new ReflectionsError('malformed');
    }
    // Whether this backend offers likes, comments and writing; a backend
    // that does not say so offers none.
    recordInteractionsOffered(data.interactions === true);
    return {
      reflections: data.reflections
        .filter(isReflection)
        // A backend from before `type` ignores it and sends both types.
        .filter(post => !type || isOfType(post, type)),
      more:
        typeof data.pages === 'number' && page < Math.min(data.pages, MAX_PAGE),
      ...(typeof data.language === 'string' ? {language: data.language} : {}),
    };
  }

  async function load(
    entry: Load,
    base: string,
    query: FeedQuery,
  ): Promise<CommunityReflectionsPage> {
    // An abandoned queued request rejects here, before it holds a slot.
    await acquireSlot(entry);
    try {
      // A failure while this one waited may have paused or stopped requests.
      const refusal = blocked(entry.refresh);
      if (refusal) throw refusal;
      return await request(base, query);
    } catch (cause) {
      const error =
        cause instanceof ReflectionsError
          ? cause
          : new ReflectionsError('network');
      if (error.code !== 'paused') recordFailure(error);
      throw error;
    } finally {
      releaseSlot();
    }
  }

  function cached(query: FeedQuery): CommunityReflectionsPage | null {
    const entry = cache.get(feedKey(query));
    return entry && entry.expiresAt > now() ? entry.result : null;
  }

  /**
   * One type's posts from the inline card's answer, when that holds every
   * post of the ayah. With none of the type it cannot tell: the backend may
   * have some in English.
   */
  function cachedInMixed(query: FeedQuery): CommunityReflectionsPage | null {
    const {type, page} = query;
    if (!type || page !== 1) return null;
    const mixed = cached({...query, type: undefined});
    if (!mixed || mixed.more) return null;
    const reflections = mixed.reflections.filter(post => isOfType(post, type));
    return reflections.length > 0 ? {...mixed, reflections} : null;
  }

  function ask(
    query: FeedQuery,
    requestOptions?: CommunityReflectionsRequestOptions,
  ): Promise<CommunityReflectionsPage> {
    const refresh = requestOptions?.refresh === true;
    const signal = requestOptions?.signal;
    const base = resolveBase();
    if (!base) return Promise.reject(new ReflectionsError('unconfigured'));
    const key = feedKey(query);
    const known = cached(query) ?? cachedInMixed(query);
    if (known) return Promise.resolve(known);
    const pending = inFlight.get(key);
    if (pending) {
      // The reader does not wait behind a queued passive request (nor get
      // its "paused" refusal): it becomes the reader's request instead.
      if (refresh) promote(pending);
      hold(pending, signal);
      return withResume(pending.promise);
    }
    if (signal?.aborted) {
      return Promise.reject(new ReflectionsError('aborted'));
    }
    const refusal = blocked(refresh);
    if (refusal) return withResume(Promise.reject(refusal));
    const entry: Load = {
      key,
      promise: Promise.resolve({reflections: [], more: false}),
      refresh,
      waiter: null,
      pinned: false,
      holders: 0,
    };
    hold(entry, signal);
    entry.promise = load(entry, base, query)
      .then(result => {
        remember(key, result);
        return result;
      })
      .finally(() => {
        if (inFlight.get(key) === entry) inFlight.delete(key);
      });
    inFlight.set(key, entry);
    return withResume(entry.promise);
  }

  const provide = async (
    surahNumber: number,
    ayahNumber: number,
    locale?: string,
    requestOptions?: CommunityReflectionsRequestOptions,
  ): Promise<CommunityReflection[]> => {
    const verseKey = `${surahNumber}:${ayahNumber}`;
    const language = reflectionLanguage(locale);
    const result = await ask({verseKey, language, page: 1}, requestOptions);
    return result.reflections;
  };
  return Object.assign(provide, {
    // Its posts are QuranReflect's, so the backend can like, comment on,
    // report and write them as the reader.
    quranReflectActions: true,
    listByType: (
      surahNumber: number,
      ayahNumber: number,
      type: CommunityReflectionType,
      page: number,
      locale?: string,
      requestOptions?: CommunityReflectionsRequestOptions,
    ) =>
      ask(
        {
          verseKey: `${surahNumber}:${ayahNumber}`,
          language: reflectionLanguage(locale),
          type,
          page,
        },
        requestOptions,
      ),
  });
}

/** Bayaan's provider, wired in `config/branding.js`. */
export const quranReflectProvider = createQuranReflectProvider();
