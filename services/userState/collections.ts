/**
 * QF user-data API — Collections resource.
 *
 * Collections are named buckets of bookmarks. The default collection is
 * accessible at the well-known id `__default__`. Sprint 4 wires only the
 * read paths; the create/delete + bookmark CRUD are scaffolded for v2.x
 * named-bookmark-list work.
 *
 * Endpoints (relative to getQfApiBase()):
 *   GET    /collections
 *   GET    /collections/__default__
 *   POST   /collections          {name}
 *   DELETE /collections/{id}
 *
 * Sprint 4 (S4.1).
 */

import {qfGet, qfPost, qfDelete} from './qfApiClient';

export interface QfCollection {
  id: string;
  name: string;
  /** Optional — present on detail responses. */
  bookmarksCount?: number;
  /** ISO-8601 timestamp; raw passthrough from QF. */
  createdAt?: string;
  /** ISO-8601 timestamp; raw passthrough from QF. */
  updatedAt?: string;
}

interface QfCollectionsListResponse {
  collections?: QfCollection[];
  data?: QfCollection[];
}

export async function getUserCollections(): Promise<QfCollection[]> {
  const res = await qfGet<QfCollectionsListResponse | QfCollection[]>(
    '/collections',
  );
  if (Array.isArray(res)) return res;
  return res.collections ?? res.data ?? [];
}

export async function getDefaultCollection(): Promise<QfCollection | null> {
  try {
    return await qfGet<QfCollection>('/collections/__default__');
  } catch (e) {
    // 404 = no default exists yet; QF auto-creates on first bookmark write.
    if (
      e instanceof Error &&
      'status' in e &&
      (e as {status: number}).status === 404
    ) {
      return null;
    }
    throw e;
  }
}

export async function createCollection(name: string): Promise<QfCollection> {
  return qfPost<QfCollection>('/collections', {name});
}

export async function deleteCollection(collectionId: string): Promise<void> {
  await qfDelete(`/collections/${encodeURIComponent(collectionId)}`);
}
