// @ai-generated
/**
 * QuranReflect actions as the signed-in reader: like, comment, write,
 * report, and list, edit and delete their own reflections and comments,
 * through the Bayaan backend (`/v1/qf/reflect`), which calls
 * QuranReflect with the reader's own Quran Foundation token. Reading
 * reflections stays in `quranReflectProvider.ts`.
 *
 * Every call needs a Bayaan session. Without one, or when the backend
 * says the Bayaan session itself is invalid (401 QF_REFLECT_SESSION_INVALID),
 * it fails with `signed_out`; a session granted before Bayaan asked for the
 * `post` and `comment` scopes fails with `scope_required`. Both mean "show
 * the sign-in prompt" (reflectSignIn.ts). Any other 401 (Quran Foundation
 * refused the reader's token upstream) is a failed action, not a sign-out.
 * Only an action the reader took forgets the session on the device; a
 * passive lookup (liked state) never does.
 *
 * A backend with these routes off (503 QF_REFLECT_DISABLED), or without
 * them (a 404 that is not QuranReflect's "not found"), fails with
 * `disabled` and hides the actions for the session (reflectionCapability.ts).
 *
 * Posting a reflection or a comment sends an Idempotency-Key. The caller
 * keeps one key per text: a retry of the same text with the same key gets
 * the first attempt's result back, so it can never post twice. 409
 * QF_REFLECT_IN_PROGRESS (`in_progress`) means that attempt is still being
 * saved; 409 QF_REFLECT_OUTCOME_UNKNOWN (`outcome_unknown`) means its
 * outcome can no longer be told: it may be posted, and the backend never
 * sends that key again. No 409 ever means "not posted".
 *
 * An edit sends no key: it sets the whole new text, so sending it again
 * after a lost answer changes nothing more.
 */
import * as Crypto from 'expo-crypto';
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import branding from '@/config/branding';
import {bayaanAuthService} from '@/services/auth/bayaanAuthService';
import {getBayaanSession} from '@/services/auth/bayaanSessionStorage';
import {
  BoundedHttpError,
  boundedJsonRequest,
  readRetryAfterMs,
  type BoundedFetch,
} from '@/services/network/boundedHttp';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {BayaanOpaqueSession} from '@/types/bayaan-auth';
import {turnInteractionsOff} from './reflectionCapability';

/** What the backend gives every call it makes (a token refresh included). */
const UPSTREAM_TIMEOUT_MS = 8_000;
/** How many liked states the backend asks QuranReflect for at once. */
const BACKEND_LIKED_CONCURRENCY = 3;
const TIMEOUT_MARGIN_MS = 7_000;
/**
 * For every call but a liked lookup. A write ends at the backend's 25 s
 * deadline plus up to two token refreshes (8 s each): 41 s. A comments page
 * is one call: a refresh, the call, and on a 401 both again: 32 s. A like
 * reads and toggles (and on a race with another device, both once more), so
 * a slow upstream can outlast this; a like's timeout is followed by reading
 * the liked state back (reflectionLikes.ts), so it is never guessed.
 */
export const REQUEST_TIMEOUT_MS = 55_000;

/**
 * Longer than the backend's worst case for `count` liked states, so a
 * timeout means the answer was lost: a token refresh, then one call per
 * post, BACKEND_LIKED_CONCURRENCY at a time; on a 401, a forced refresh and
 * all the calls again. One post: 39 s; ten: 87 s.
 */
export function likedLookupTimeoutMs(count: number): number {
  const rounds = Math.ceil(Math.max(1, count) / BACKEND_LIKED_CONCURRENCY);
  return 2 * (1 + rounds) * UPSTREAM_TIMEOUT_MS + TIMEOUT_MARGIN_MS;
}
/** 20 comments of at most 8,000 characters, up to 3 bytes each, and room. */
const MAX_RESPONSE_BYTES = 640 * 1024;
/** QuranReflect's bounds, which the backend checks too. */
export const MIN_REFLECTION_LENGTH = 6;
export const MAX_REFLECTION_LENGTH = 10_000;
export const MAX_COMMENT_LENGTH = 8_000;
export const MIN_REPORT_NOTE_LENGTH = 6;
export const MAX_REPORT_NOTE_LENGTH = 10_000;
/** The backend asks QuranReflect for at most this many liked states at once. */
export const MAX_LIKED_IDS = 10;
export const COMMENTS_PAGE_SIZE = 20;
/** The backend gives no more: a larger page could skip some after deletes. */
export const MY_REFLECTIONS_PAGE_SIZE = 10;
/**
 * Where the backend tells the signed-in reader's own author key. One small
 * getter (getOwnAuthorKey) reads it, so it can move to another route.
 */
const OWN_AUTHOR_PATH = '/me';

export type ReflectActionErrorCode =
  /** No session, or the backend refused it: sign in. */
  | 'signed_out'
  /** The session lacks the post/comment scopes: sign in again. */
  | 'scope_required'
  /** QuranReflect does not allow it for this account (e.g. banned). */
  | 'forbidden'
  | 'not_found'
  | 'rate_limited'
  /** The request was invalid (should not happen from the app's forms). */
  | 'rejected'
  /** No backend address is configured. */
  | 'unconfigured'
  /** The backend or QuranReflect failed, or the answer was malformed. */
  | 'unavailable'
  /** The request did not complete (offline). */
  | 'network'
  /**
   * No answer in time. A write may still have been saved: only the same
   * Idempotency-Key may send it again.
   */
  | 'timeout'
  /** The first attempt with this Idempotency-Key is still being saved. */
  | 'in_progress'
  /**
   * The first attempt with this Idempotency-Key may have been saved, and
   * the backend will never tell or send it again: the same key keeps
   * getting this answer.
   */
  | 'outcome_unknown'
  /** This backend has the actions off, or no such routes: hide them. */
  | 'disabled';

export class ReflectActionError extends Error {
  constructor(
    readonly code: ReflectActionErrorCode,
    readonly status: number | null = null,
    /** `rate_limited`: how long to wait, up to an hour; null if not said. */
    readonly retryAfterMs: number | null = null,
  ) {
    super(`Reflection action ${code}`);
    this.name = 'ReflectActionError';
  }

  /** The reader can fix it by signing in (again). */
  get needsSignIn(): boolean {
    return this.code === 'signed_out' || this.code === 'scope_required';
  }
}

/**
 * Whether a failed write (a post, a comment, a like, a delete) may have been
 * saved anyway: no answer came back (`timeout`, `network`, an unreadable
 * answer), the backend failed upstream (5xx, such as
 * QF_REFLECT_UPSTREAM_UNAVAILABLE), or the first attempt with this
 * Idempotency-Key is still running (`in_progress`) or its outcome can no
 * longer be told (`outcome_unknown`). Refusals (a bad request, a missing
 * scope, a rate limit, QuranReflect refusing the token) are answered before
 * anything is written.
 */
export function writeMayHaveLanded(error: unknown): boolean {
  if (!(error instanceof ReflectActionError)) return true;
  switch (error.code) {
    case 'timeout':
    case 'network':
    case 'in_progress':
    case 'outcome_unknown':
      return true;
    case 'unavailable':
      return error.status !== 401;
    default:
      return false;
  }
}

export type ReportReason = 'offensive' | 'inappropriate' | 'other';

export interface ReflectionComment {
  id: string;
  postId: string;
  body: string;
  /** ISO-8601. */
  createdAt: string;
  likesCount: number;
  author: {
    /** Opaque and stable per author: what a block matches first. */
    key?: string;
    name: string;
    handle: string;
    verified: boolean;
  };
  /** Written by the signed-in reader, who may edit and delete it. */
  isOwn: boolean;
  /**
   * `body` holds HTML another app wrote. Only a comment that says false is
   * offered for editing; a backend without edits leaves it out.
   */
  formatted?: boolean;
}

export interface CommentsPage {
  comments: ReflectionComment[];
  page: number;
  /** 0 when the post has no comments, or is gone: nothing more to load. */
  pages: number;
  total: number;
}

/** An ayah range in Hafs numbering. */
export interface ReflectionRange {
  surah: number;
  from: number;
  to: number;
}

const REFLECTION_VISIBILITIES = ['public', 'members'] as const;
const REFLECTION_STATUSES = ['under_review', 'published', 'hidden'] as const;

/** One of the signed-in reader's own reflections. */
export interface MyReflection {
  id: string;
  body: string;
  /** One written on QuranReflect can have several, or none. */
  ranges: ReflectionRange[];
  /** `members`: only the members of a QuranReflect group see it. */
  visibility: (typeof REFLECTION_VISIBILITIES)[number];
  /** Every new or edited one is `under_review` until a moderator saw it. */
  status: (typeof REFLECTION_STATUSES)[number];
  /** A language code, or '' when unknown. */
  language: string;
  likesCount: number;
  commentsCount: number;
  /** ISO-8601. */
  createdAt: string;
  updatedAt: string;
  /**
   * False when saving plain text would lose something: it mentions people,
   * has formatting, or a tag QuranReflect no longer takes. A backend that
   * does not say takes the edit.
   */
  editable?: boolean;
}

export interface MyReflectionsPage {
  reflections: MyReflection[];
  /**
   * How many pages there are. A page can hold fewer reflections than asked
   * for, so only this says whether there are more.
   */
  pages: number;
}

export interface ReflectionInteractions {
  /**
   * Liked state of up to MAX_LIKED_IDS posts. A post whose lookup failed
   * upstream is left out: unknown, not "not liked".
   */
  getLiked(postIds: string[]): Promise<Record<string, boolean>>;
  /** Sets the like; resolves with the state QuranReflect now has. */
  setLiked(postId: string, liked: boolean): Promise<boolean>;
  listComments(postId: string, page?: number): Promise<CommentsPage>;
  /**
   * The new comment. Only its id when an earlier try had posted it, and null
   * when it was saved without saying which: both must be reloaded.
   */
  addComment(
    postId: string,
    body: string,
    idempotencyKey: string,
  ): Promise<ReflectionComment | {id: string} | null>;
  /** The edited comment, or null when it was saved but must be reloaded. */
  updateComment(
    commentId: string,
    body: string,
  ): Promise<ReflectionComment | null>;
  /** Rejects unless QuranReflect says the comment was removed. */
  deleteComment(commentId: string): Promise<void>;
  /** The reader's own reflections, newest first. */
  getMyReflections(page?: number): Promise<MyReflectionsPage>;
  /**
   * A new public reflection on one ayah; QuranReflect reviews it first.
   * The id is null when QuranReflect saved it without saying which.
   */
  createReflection(
    verseKey: string,
    body: string,
    idempotencyKey: string,
  ): Promise<{id: string | null}>;
  /**
   * Gives the reader's reflection a new text; its ayahs stay. QuranReflect
   * reviews it again. The edited reflection, or null when it was saved but
   * must be reloaded.
   */
  updateReflection(postId: string, body: string): Promise<MyReflection | null>;
  /** Rejects unless QuranReflect says the reflection was deleted. */
  deleteReflection(postId: string): Promise<void>;
  reportReflection(
    postId: string,
    reason: ReportReason,
    note?: string,
  ): Promise<void>;
  /** Reports someone else's comment; reporting it again counts as done. */
  reportComment(
    commentId: string,
    reason: ReportReason,
    note?: string,
  ): Promise<void>;
  /**
   * The signed-in reader's own author key (as on `author.key`), or null
   * when the backend has none for them. A passive lookup.
   */
  getOwnAuthorKey(): Promise<string | null>;
}

export interface ReflectionInteractionsOptions {
  fetchImpl?: BoundedFetch;
  resolveBase?: () => string | null;
  getSession?: () => Promise<BayaanOpaqueSession | null>;
  /** The backend says this session is invalid: forget it on the device. */
  onSessionRefused?: (session: BayaanOpaqueSession) => Promise<void> | void;
  /** Default REQUEST_TIMEOUT_MS. */
  timeoutMs?: number;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function defaultBase(): string | null {
  return bayaanAuthConfig.apiUrl.replace(/\/+$/, '') || null;
}

/** expo/fetch streams response bodies, which the byte cap needs. */
function expoFetch(input: string, init?: RequestInit): Promise<Response> {
  const module = require('expo/fetch') as {fetch: BoundedFetch};
  return module.fetch(input, init);
}

function forgetSession(session: BayaanOpaqueSession): Promise<void> {
  return bayaanAuthService.revokeSession(
    session.profile.accountId,
    session.token,
    () => useBayaanAuthStore.getState().setSignedOut(),
  );
}

/** The backend's 401 for a Bayaan session it no longer accepts. */
const SESSION_INVALID = 'QF_REFLECT_SESSION_INVALID';
/** The backend's 503 when QuranReflect interactions are off. */
const DISABLED = 'QF_REFLECT_DISABLED';
/** QuranReflect does not know the post or comment. */
const NOT_FOUND = 'QF_REFLECT_NOT_FOUND';

function failureFor(response: Response, body: unknown): ReflectActionError {
  const {status} = response;
  const code =
    isRecord(body) && isRecord(body.error) ? body.error.code : undefined;
  if (status === 401) {
    // Only the Bayaan session itself being invalid means "sign in". Quran
    // Foundation refusing the reader's token (QF_REFLECT_UNAUTHORIZED) is a
    // failed action: signing the reader out would not be the cause's fix.
    return new ReflectActionError(
      code === SESSION_INVALID ? 'signed_out' : 'unavailable',
      status,
    );
  }
  if (status === 403) {
    return new ReflectActionError(
      code === 'QF_REFLECT_SCOPE_REQUIRED' ? 'scope_required' : 'forbidden',
      status,
    );
  }
  if (status === 404) {
    // Any other 404 is a backend without these routes.
    return new ReflectActionError(
      code === NOT_FOUND ? 'not_found' : 'disabled',
      status,
    );
  }
  if (status === 503 && code === DISABLED) {
    return new ReflectActionError('disabled', status);
  }
  if (status === 429) {
    return new ReflectActionError(
      'rate_limited',
      status,
      readRetryAfterMs(response),
    );
  }
  if (status === 409) {
    // A write held by its Idempotency-Key: never "not posted", which would
    // unlock a text that may be on QuranReflect already.
    return new ReflectActionError(
      code === 'QF_REFLECT_IN_PROGRESS' ? 'in_progress' : 'outcome_unknown',
      status,
    );
  }
  // E.g. a report QuranReflect refused.
  if (
    code === 'QF_REFLECT_REJECTED' ||
    status === 400 ||
    status === 413 ||
    status === 422
  ) {
    return new ReflectActionError('rejected', status);
  }
  return new ReflectActionError('unavailable', status);
}

function isComment(value: unknown): value is ReflectionComment {
  if (!isRecord(value) || !isRecord(value.author)) return false;
  return (
    typeof value.id === 'string' &&
    typeof value.postId === 'string' &&
    typeof value.body === 'string' &&
    typeof value.createdAt === 'string' &&
    typeof value.likesCount === 'number' &&
    typeof value.isOwn === 'boolean' &&
    (value.formatted === undefined || typeof value.formatted === 'boolean') &&
    (value.author.key === undefined || typeof value.author.key === 'string') &&
    typeof value.author.name === 'string' &&
    typeof value.author.handle === 'string' &&
    typeof value.author.verified === 'boolean'
  );
}

function isRange(value: unknown): value is ReflectionRange {
  return (
    isRecord(value) &&
    typeof value.surah === 'number' &&
    typeof value.from === 'number' &&
    typeof value.to === 'number'
  );
}

function isMyReflection(value: unknown): value is MyReflection {
  if (!isRecord(value)) return false;
  return (
    typeof value.id === 'string' &&
    typeof value.body === 'string' &&
    Array.isArray(value.ranges) &&
    value.ranges.every(isRange) &&
    REFLECTION_VISIBILITIES.some(item => item === value.visibility) &&
    REFLECTION_STATUSES.some(item => item === value.status) &&
    typeof value.language === 'string' &&
    typeof value.likesCount === 'number' &&
    typeof value.commentsCount === 'number' &&
    typeof value.createdAt === 'string' &&
    typeof value.updatedAt === 'string' &&
    (value.editable === undefined || typeof value.editable === 'boolean')
  );
}

/** A count in a page's answer, or `fallback` when it is not one. */
function countOr(value: unknown, fallback: number): number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0
    ? value
    : fallback;
}

export function createReflectionInteractions(
  options: ReflectionInteractionsOptions = {},
): ReflectionInteractions {
  const fetchImpl = options.fetchImpl ?? expoFetch;
  const resolveBase = options.resolveBase ?? defaultBase;
  const getSession = options.getSession ?? getBayaanSession;
  const onSessionRefused = options.onSessionRefused ?? forgetSession;
  const timeoutMs = options.timeoutMs ?? REQUEST_TIMEOUT_MS;
  // A test's own timeout applies to liked lookups too.
  const likedTimeoutMs = (count: number) =>
    options.timeoutMs ?? likedLookupTimeoutMs(count);

  async function call(
    method: 'GET' | 'PUT' | 'POST' | 'PATCH' | 'DELETE',
    path: string,
    body?: unknown,
    options: {
      /** A lookup the reader did not ask for: it never forgets the session. */
      passive?: boolean;
      idempotencyKey?: string;
      /** Default `timeoutMs`. */
      timeoutMs?: number;
    } = {},
  ): Promise<Record<string, unknown>> {
    const base = resolveBase();
    if (!base) throw new ReflectActionError('unconfigured');
    const session = await getSession().catch(() => null);
    if (!session) throw new ReflectActionError('signed_out');
    const headers: Record<string, string> = {
      Authorization: `Bearer ${session.token}`,
      Accept: 'application/json',
    };
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    if (options.idempotencyKey) {
      headers['Idempotency-Key'] = options.idempotencyKey;
    }
    let result: {response: Response; body: unknown};
    try {
      result = await boundedJsonRequest(
        fetchImpl,
        `${base}/v1/qf/reflect${path}`,
        {
          method,
          headers,
          ...(body !== undefined ? {body: JSON.stringify(body)} : {}),
        },
        {
          timeoutMs: options.timeoutMs ?? timeoutMs,
          maxResponseBytes: MAX_RESPONSE_BYTES,
          // Their codes tell an invalid session, a missing scope, a write
          // still in progress, a refused request, a missing item and
          // interactions turned off apart.
          readErrorBodyStatus: [400, 401, 403, 404, 409, 422, 503],
        },
      );
    } catch (cause) {
      throw new ReflectActionError(
        cause instanceof BoundedHttpError
          ? cause.code === 'timeout'
            ? 'timeout'
            : cause.code === 'invalid_json' ||
                cause.code === 'response_too_large'
              ? 'unavailable'
              : 'network'
          : 'network',
      );
    }
    const {response} = result;
    if (!response.ok) {
      const error = failureFor(response, result.body);
      if (error.code === 'disabled') turnInteractionsOff();
      if (error.code === 'signed_out' && !options.passive) {
        await Promise.resolve(onSessionRefused(session)).catch(() => undefined);
      }
      throw error;
    }
    if (!isRecord(result.body)) throw new ReflectActionError('unavailable');
    return result.body;
  }

  function malformed(): never {
    throw new ReflectActionError('unavailable');
  }

  return {
    async getLiked(postIds) {
      if (postIds.length === 0) return {};
      const body = await call(
        'GET',
        `/posts/liked?ids=${postIds.map(encodeURIComponent).join(',')}`,
        undefined,
        {passive: true, timeoutMs: likedTimeoutMs(postIds.length)},
      );
      if (!isRecord(body.liked)) malformed();
      const liked: Record<string, boolean> = {};
      for (const id of postIds) {
        const value = (body.liked as Record<string, unknown>)[id];
        // null: the lookup failed upstream, so it stays unknown.
        if (typeof value === 'boolean') liked[id] = value;
      }
      return liked;
    },

    async setLiked(postId, liked) {
      const body = await call(
        'PUT',
        `/posts/${encodeURIComponent(postId)}/like`,
        {liked},
      );
      if (typeof body.liked !== 'boolean') malformed();
      return body.liked as boolean;
    },

    async listComments(postId, page = 1) {
      const body = await call(
        'GET',
        `/posts/${encodeURIComponent(
          postId,
        )}/comments?page=${page}&limit=${COMMENTS_PAGE_SIZE}`,
      );
      if (!Array.isArray(body.comments)) malformed();
      return {
        comments: (body.comments as unknown[]).filter(isComment),
        page: Math.max(1, countOr(body.page, page)),
        // 0 (no comments, or a deleted post) means no page to load.
        pages: countOr(body.pages, 1),
        total: countOr(body.total, 0),
      };
    },

    async addComment(postId, text, idempotencyKey) {
      const body = await call(
        'POST',
        '/comments',
        {postId, body: text},
        {idempotencyKey},
      );
      const {comment} = body;
      if (isComment(comment)) return comment;
      return isRecord(comment) && typeof comment.id === 'string'
        ? {id: comment.id}
        : null;
    },

    async updateComment(commentId, text) {
      const body = await call(
        'PATCH',
        `/comments/${encodeURIComponent(commentId)}`,
        {body: text},
      );
      return isComment(body.comment) ? body.comment : null;
    },

    async deleteComment(commentId) {
      const body = await call(
        'DELETE',
        `/comments/${encodeURIComponent(commentId)}`,
      );
      // `removed: false`: QuranReflect kept the comment.
      if (body.removed !== true) throw new ReflectActionError('unavailable');
    },

    async getMyReflections(page = 1) {
      const body = await call(
        'GET',
        `/posts/mine?page=${page}&limit=${MY_REFLECTIONS_PAGE_SIZE}`,
      );
      if (!Array.isArray(body.posts)) malformed();
      return {
        reflections: (body.posts as unknown[]).filter(isMyReflection),
        pages: countOr(body.pages, 1),
      };
    },

    async createReflection(verseKey, text, idempotencyKey) {
      const body = await call(
        'POST',
        '/posts',
        {verseKey, body: text},
        {idempotencyKey},
      );
      // A 2xx is a saved reflection, even when QuranReflect gave no id.
      const id = isRecord(body.post) ? body.post.id : null;
      return {id: typeof id === 'string' ? id : null};
    },

    async updateReflection(postId, text) {
      // Only the text: a verse would replace all the reflection's ranges.
      const body = await call('PATCH', `/posts/${encodeURIComponent(postId)}`, {
        body: text,
      });
      return isMyReflection(body.post) ? body.post : null;
    },

    async deleteReflection(postId) {
      const body = await call('DELETE', `/posts/${encodeURIComponent(postId)}`);
      // `deleted: false`: QuranReflect kept the reflection.
      if (body.deleted !== true) throw new ReflectActionError('unavailable');
    },

    async reportReflection(postId, reason, note) {
      const trimmed = note?.trim();
      await call('POST', `/posts/${encodeURIComponent(postId)}/report`, {
        reason,
        ...(trimmed ? {comment: trimmed} : {}),
      });
    },

    async reportComment(commentId, reason, note) {
      const trimmed = note?.trim();
      await call('POST', `/comments/${encodeURIComponent(commentId)}/report`, {
        reason,
        ...(trimmed ? {comment: trimmed} : {}),
      });
    },

    async getOwnAuthorKey() {
      const body = await call('GET', OWN_AUTHOR_PATH, undefined, {
        passive: true,
      });
      return typeof body.key === 'string' && body.key !== '' ? body.key : null;
    },
  };
}

/**
 * Whether this build can offer likes, comments and writing at all: Quran ID
 * sync and a backend, and reflections from Bayaan's QuranReflect provider.
 * A fork's provider serves posts from elsewhere, whose ids QuranReflect
 * does not know, so it gets none of these actions. The backend must offer
 * them too: useReflectionInteractionsAvailable() asks both.
 */
export function reflectionInteractionsAvailable(): boolean {
  return (
    bayaanAuthConfig.qfSyncEnabled &&
    defaultBase() !== null &&
    branding.communityReflectionsProvider?.quranReflectActions === true
  );
}

export const reflectionInteractions = createReflectionInteractions();

/** A new Idempotency-Key, for one text the reader posts. */
export function newIdempotencyKey(): string {
  return Crypto.randomUUID();
}
