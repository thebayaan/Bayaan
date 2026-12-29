// @ai-generated
/**
 * QuranReflect actions as the signed-in reader: like, comment, write and
 * report, through the Bayaan backend (`/v1/qf/reflect`), which calls
 * QuranReflect with the reader's own Quran Foundation token. Reading
 * reflections stays in `quranReflectProvider.ts`.
 *
 * Every call needs a Bayaan session. Without one, or when the backend
 * refuses it (401), it fails with `signed_out`; a session granted before
 * Bayaan asked for the `post` and `comment` scopes fails with
 * `scope_required`. Both mean "show the sign-in prompt" (reflectSignIn.ts).
 */
import {bayaanAuthConfig} from '@/config/bayaanAuth';
import {bayaanAuthService} from '@/services/auth/bayaanAuthService';
import {getBayaanSession} from '@/services/auth/bayaanSessionStorage';
import {
  BoundedHttpError,
  boundedJsonRequest,
  type BoundedFetch,
} from '@/services/network/boundedHttp';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {BayaanOpaqueSession} from '@/types/bayaan-auth';

const REQUEST_TIMEOUT_MS = 10_000;
/** A page of 20 comments of at most 8,000 characters. */
const MAX_RESPONSE_BYTES = 512 * 1024;
/** QuranReflect's bounds, which the backend checks too. */
export const MIN_REFLECTION_LENGTH = 6;
export const MAX_REFLECTION_LENGTH = 10_000;
export const MAX_COMMENT_LENGTH = 8_000;
export const MIN_REPORT_NOTE_LENGTH = 6;
export const MAX_REPORT_NOTE_LENGTH = 10_000;
/** The backend asks QuranReflect for at most this many liked states at once. */
export const MAX_LIKED_IDS = 10;
export const COMMENTS_PAGE_SIZE = 20;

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
  /** The request did not complete (offline or timeout). */
  | 'network';

export class ReflectActionError extends Error {
  constructor(
    readonly code: ReflectActionErrorCode,
    readonly status: number | null = null,
  ) {
    super(`Reflection action ${code}`);
    this.name = 'ReflectActionError';
  }

  /** The reader can fix it by signing in (again). */
  get needsSignIn(): boolean {
    return this.code === 'signed_out' || this.code === 'scope_required';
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
  author: {id: string; name: string; handle: string; verified: boolean};
  /** Written by the signed-in reader, who may delete it. */
  isOwn: boolean;
}

export interface CommentsPage {
  comments: ReflectionComment[];
  page: number;
  pages: number;
  total: number;
}

export interface ReflectionInteractions {
  /** Liked state of up to MAX_LIKED_IDS posts. */
  getLiked(postIds: string[]): Promise<Record<string, boolean>>;
  /** Sets the like; resolves with the state QuranReflect now has. */
  setLiked(postId: string, liked: boolean): Promise<boolean>;
  listComments(postId: string, page?: number): Promise<CommentsPage>;
  /** The new comment, or null when it was saved but must be reloaded. */
  addComment(postId: string, body: string): Promise<ReflectionComment | null>;
  deleteComment(commentId: string): Promise<void>;
  /** A new public reflection on one ayah; QuranReflect reviews it first. */
  createReflection(verseKey: string, body: string): Promise<{id: string}>;
  reportReflection(
    postId: string,
    reason: ReportReason,
    note?: string,
  ): Promise<void>;
}

export interface ReflectionInteractionsOptions {
  fetchImpl?: BoundedFetch;
  resolveBase?: () => string | null;
  getSession?: () => Promise<BayaanOpaqueSession | null>;
  /** A 401 for this session: forget it on the device. */
  onSessionRefused?: (session: BayaanOpaqueSession) => Promise<void> | void;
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

function failureFor(status: number, body: unknown): ReflectActionError {
  const code =
    isRecord(body) && isRecord(body.error) ? body.error.code : undefined;
  if (status === 401) return new ReflectActionError('signed_out', status);
  if (status === 403) {
    return new ReflectActionError(
      code === 'QF_REFLECT_SCOPE_REQUIRED' ? 'scope_required' : 'forbidden',
      status,
    );
  }
  if (status === 404) return new ReflectActionError('not_found', status);
  if (status === 429) return new ReflectActionError('rate_limited', status);
  if (status === 400 || status === 409 || status === 413) {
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
    typeof value.author.id === 'string' &&
    typeof value.author.name === 'string' &&
    typeof value.author.handle === 'string' &&
    typeof value.author.verified === 'boolean'
  );
}

export function createReflectionInteractions(
  options: ReflectionInteractionsOptions = {},
): ReflectionInteractions {
  const fetchImpl = options.fetchImpl ?? expoFetch;
  const resolveBase = options.resolveBase ?? defaultBase;
  const getSession = options.getSession ?? getBayaanSession;
  const onSessionRefused = options.onSessionRefused ?? forgetSession;

  async function call(
    method: 'GET' | 'PUT' | 'POST' | 'DELETE',
    path: string,
    body?: unknown,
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
          timeoutMs: REQUEST_TIMEOUT_MS,
          maxResponseBytes: MAX_RESPONSE_BYTES,
          // A 403 says whether a scope is missing.
          readErrorBodyStatus: 403,
        },
      );
    } catch (cause) {
      throw new ReflectActionError(
        cause instanceof BoundedHttpError &&
        (cause.code === 'invalid_json' || cause.code === 'response_too_large')
          ? 'unavailable'
          : 'network',
      );
    }
    const {response} = result;
    if (!response.ok) {
      const error = failureFor(response.status, result.body);
      if (error.code === 'signed_out') {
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
      );
      if (!isRecord(body.liked)) malformed();
      const liked: Record<string, boolean> = {};
      for (const id of postIds) {
        const value = (body.liked as Record<string, unknown>)[id];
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
        page: typeof body.page === 'number' ? body.page : page,
        pages: typeof body.pages === 'number' ? body.pages : 1,
        total: typeof body.total === 'number' ? body.total : 0,
      };
    },

    async addComment(postId, text) {
      const body = await call('POST', '/comments', {postId, body: text});
      if (body.comment === null) return null;
      return isComment(body.comment) ? body.comment : null;
    },

    async deleteComment(commentId) {
      await call('DELETE', `/comments/${encodeURIComponent(commentId)}`);
    },

    async createReflection(verseKey, text) {
      const body = await call('POST', '/posts', {verseKey, body: text});
      const post = isRecord(body.post) ? body.post : null;
      if (!post || typeof post.id !== 'string') malformed();
      return {id: (post as {id: string}).id};
    },

    async reportReflection(postId, reason, note) {
      const trimmed = note?.trim();
      await call('POST', `/posts/${encodeURIComponent(postId)}/report`, {
        reason,
        ...(trimmed ? {comment: trimmed} : {}),
      });
    },
  };
}

/** Whether the app can offer likes, comments and writing at all. */
export function reflectionInteractionsAvailable(): boolean {
  return bayaanAuthConfig.qfSyncEnabled && defaultBase() !== null;
}

export const reflectionInteractions = createReflectionInteractions();
