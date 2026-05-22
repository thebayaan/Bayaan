/**
 * QuranReflect — community reflections + comments + like wrapper (Sprint 21 S21.U2).
 *
 * Sits alongside `services/userState/notes.ts` (Sprint 18 / Slice B).
 * Notes.ts surfaces the user's OWN annotations (private QF Notes that
 * optionally publish to a QF Post). This file surfaces COMMUNITY
 * reflections — posts authored by other QF users — so the long-press
 * sheet on a verse can show both "your note" and "what the community
 * is reflecting on this verse."
 *
 * SDK-backed (`@quranjs/api/public`). Endpoints (quranReflect service —
 * NOT auth):
 *   GET  /v1/posts/by-verse/{verseKey}        — posts on a verse (auth-user)
 *   GET  /v1/posts/feed                       — paginated community feed
 *   GET  /v1/posts/{id}                       — single post
 *   GET  /v1/posts/{id}/liked                 — has the current user liked?
 *   POST /v1/posts/{id}/toggle-like           — like/unlike toggle
 *   GET  /v1/posts/{id}/comments              — comments on a post (paginated)
 *   GET  /v1/posts/{id}/all-comments          — all comments (one shot)
 *   POST /v1/comments                         — create comment
 *   POST /v1/comments/{id}/toggle-like        — like a comment
 *   GET  /v1/comments/{id}/replies            — replies on a comment
 *
 * `getMyPostsByVerse` is the operation ID for `/v1/posts/by-verse/{verseKey}`.
 *
 * **Runtime probe (Sprint 21 close, 2026-05-20):** the endpoint is fully
 * user-scoped — client_credentials tokens with `scope=post` return 401
 * Unauthorized on both prelive and production. The companion `/posts/feed`
 * endpoint accepts client_credentials and returns global community posts,
 * but ignores every verse-filter query param attempted (verse_key,
 * verseKey, chapter+verse, chapter_id+verse_number, chapter_id+from+to,
 * filter[verse_key]) — all returned the unfiltered global `total`. So:
 *
 *   - With user auth → `posts.getMyPostsByVerse({path: {verseKey}})` works
 *     (server enforces visibility; whether it returns user-only or
 *     community-when-authed is determined by QF and was not separately
 *     re-probed with a user token).
 *   - Without user auth → no public per-verse endpoint exists in the SDK.
 *     Fetching community-wide posts requires user sign-in; the sheet
 *     gracefully degrades to a "sign in to view" CTA in that path.
 *
 * If a future probe shows `by-verse` returns user-only data even when
 * authed, the fallback is to fetch `posts.feed` paginated and filter
 * client-side by `references[].chapterId/from/to` — but that's expensive
 * (feed has 27,963 posts globally as of 2026-05-20).
 *
 * Every call requires the user to be signed in to QF. Callers should gate
 * UI on `useUserState().isAuthenticated` and surface a sign-in CTA
 * otherwise.
 */

import {getQfSdk} from '@/services/auth/sdkClient';
import {withQfCall} from './qfErrors';

export interface QfReflectionAuthor {
  id?: number | string;
  username?: string;
  name?: string;
  displayName?: string;
  avatarUrl?: string | null;
}

export interface QfReflectionPost {
  id: number | string;
  body: string;
  /** Verse range string e.g. `"2:255-2:255"` */
  range?: string;
  ranges?: string[];
  /** Author summary — shape varies by SDK version; we use a permissive type. */
  user?: QfReflectionAuthor;
  author?: QfReflectionAuthor;
  /** Aggregate counts the QF post payload typically carries. */
  likesCount?: number;
  commentsCount?: number;
  /** Whether the calling user has liked this post (may require a separate fetch). */
  liked?: boolean;
  createdAt?: string;
  updatedAt?: string;
  /** QF web URL — useful for "View on QuranReflect" deeplink. */
  link?: string;
  url?: string;
}

export interface QfComment {
  id: number | string;
  body: string;
  user?: QfReflectionAuthor;
  author?: QfReflectionAuthor;
  likesCount?: number;
  repliesCount?: number;
  liked?: boolean;
  createdAt?: string;
  updatedAt?: string;
}

interface QfListResponse<T> {
  data?: T[];
  posts?: T[];
  comments?: T[];
  results?: T[];
  total?: number;
  page?: number;
}

function unwrapList<T>(res: unknown): T[] {
  if (Array.isArray(res)) return res as T[];
  if (res && typeof res === 'object') {
    const r = res as QfListResponse<T>;
    return r.data ?? r.posts ?? r.comments ?? r.results ?? [];
  }
  return [];
}

/**
 * SDK method-name resolution (post-runtime probe, 2026-05-20):
 *
 * Unlike the `auth.v1.notes.*` resource (which has hand-coded ergonomic
 * wrappers like `list` / `listByVerseKey`), the `quranReflect.v1.posts.*`
 * and `comments.*` resources are populated **purely** by the SDK's
 * auto-derivation pass in `y(serviceDef, requestMap)` — see
 * `node_modules/@quranjs/api/dist/public.min.js` function `F(op)`.
 *
 * The auto-derivation rules are:
 *   - path `/v1/x` (1 seg)              → `w[method]` (get=list, post=create, …)
 *   - path `/v1/x/{id}` (2 seg, last placeholder)  → `get`/`remove`/`update`
 *   - path `/v1/x/y/{z}` (3 seg, last placeholder) → `d(operationId)` ← FALLBACK
 *   - path `/v1/x/{id}/y` (3 seg, last NOT placeholder, y≠x) → `d(y)`
 *
 * So `postsControllerGetMyPostsByVerse` (path `/v1/posts/by-verse/{verseKey}`)
 * falls through to `d(operationId)` = the camel-cased operationId itself
 * = `postsControllerGetMyPostsByVerse`. Calling
 * `sdk.quranReflect.v1.posts.getMyPostsByVerse(…)` throws "is not a function".
 *
 * The robust fix is to use `sdk.quranReflect.v1.raw` — that's the
 * resource-grouping-bypassing map keyed by full operationId.
 *
 * Caveat: every call here needs to know its exact operationId; rename
 * those upstream and we break here. We accept that cost — the SDK
 * doesn't surface a stable ergonomic shape for community-posts, and
 * coding against `raw[opId]` is at least obvious about the coupling.
 */

/**
 * Posts on a specific verse.
 *
 * Operation: `postsControllerGetMyPostsByVerse`
 * Path:      `/v1/posts/by-verse/{verseKey}`  (auth=user)
 *
 * Runtime probe (2026-05-20): with `client_credentials` token, this
 * 401s. With user auth, the visibility scope (own-posts vs community)
 * was not separately probed — see file header.
 */
export async function listPostsByVerse(
  verseKey: string,
): Promise<QfReflectionPost[]> {
  return withQfCall(`/posts/by-verse/${verseKey}`, async () => {
    const sdk = getQfSdk();
    const res = await sdk.quranReflect.v1.raw.postsControllerGetMyPostsByVerse({
      path: {verseKey},
    });
    return unwrapList<QfReflectionPost>(res);
  });
}

/** Operation: `postsControllerFindOne` — path `/v1/posts/{id}`. */
export async function getPost(
  postId: string | number,
): Promise<QfReflectionPost | null> {
  return withQfCall(`/posts/${postId}`, async () => {
    const res = await getQfSdk().quranReflect.v1.raw.postsControllerFindOne({
      path: {id: String(postId)},
    });
    return (res as QfReflectionPost) ?? null;
  });
}

/**
 * Toggle the like state of a post. QF returns the post with `liked` updated.
 *
 * Operation: `postsControllerToggleLike` — path `/v1/posts/{id}/toggle-like`.
 */
export async function togglePostLike(
  postId: string | number,
): Promise<QfReflectionPost | null> {
  return withQfCall(`/posts/${postId}/toggle-like`, async () => {
    const res = await getQfSdk().quranReflect.v1.raw.postsControllerToggleLike({
      path: {id: String(postId)},
    });
    return (res as QfReflectionPost) ?? null;
  });
}

/**
 * Get all comments on a post (one-shot, non-paginated).
 *
 * Operation: `postsControllerGetAllComment` — path `/v1/posts/{id}/all-comments`.
 */
export async function listAllComments(
  postId: string | number,
): Promise<QfComment[]> {
  return withQfCall(`/posts/${postId}/all-comments`, async () => {
    const res = await getQfSdk().quranReflect.v1.raw.postsControllerGetAllComment({
      path: {id: String(postId)},
    });
    return unwrapList<QfComment>(res);
  });
}

/**
 * Get paginated comments on a post.
 *
 * Operation: `postsControllerGetComments` — path `/v1/posts/{id}/comments`.
 */
export async function listComments(
  postId: string | number,
): Promise<QfComment[]> {
  return withQfCall(`/posts/${postId}/comments`, async () => {
    const res = await getQfSdk().quranReflect.v1.raw.postsControllerGetComments({
      path: {id: String(postId)},
    });
    return unwrapList<QfComment>(res);
  });
}

/**
 * Create a new comment on a post.
 *
 * Operation: `commentsControllerCreate` — path `/v1/comments`.
 */
export async function createComment(
  postId: string | number,
  body: string,
): Promise<QfComment | null> {
  return withQfCall(`/comments (post=${postId})`, async () => {
    const res = await getQfSdk().quranReflect.v1.raw.commentsControllerCreate({
      body: {postId, body},
    });
    return (res as QfComment) ?? null;
  });
}

/**
 * Toggle the like state of a comment.
 *
 * Operation: `commentsControllerToggleLike` — path `/v1/comments/{id}/toggle-like`.
 */
export async function toggleCommentLike(
  commentId: string | number,
): Promise<QfComment | null> {
  return withQfCall(`/comments/${commentId}/toggle-like`, async () => {
    const res = await getQfSdk().quranReflect.v1.raw.commentsControllerToggleLike({
      path: {id: String(commentId)},
    });
    return (res as QfComment) ?? null;
  });
}

/** Best-effort author label for UI — falls back through user fields. */
export function authorLabel(post: QfReflectionPost | QfComment): string {
  const u = post.user ?? post.author;
  if (!u) return 'Anonymous';
  return u.displayName ?? u.name ?? u.username ?? 'Anonymous';
}
