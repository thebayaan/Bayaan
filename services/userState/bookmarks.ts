/**
 * QF user-data API — Bookmarks resource.
 *
 * Bookmarks live inside collections. Sprint 4 only scaffolds — v2.x backlog
 * wires the verse-bookmark UI through these calls.
 *
 * Endpoints (relative to getQfApiBase()):
 *   GET    /collections/{collectionId}/bookmarks
 *   POST   /collections/{collectionId}/bookmarks   {verse_key}
 *   DELETE /bookmarks/{bookmarkId}
 *
 * Sprint 4 (S4.1).
 */

import {qfGet, qfPost, qfDelete} from './qfApiClient';

export interface QfBookmark {
  id: string;
  collectionId: string;
  /** "{surahNumber}:{ayahNumber}", e.g. "2:255". */
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  /** ISO-8601 timestamp; raw passthrough from QF. */
  createdAt?: string;
}

interface QfBookmarksListResponse {
  bookmarks?: QfBookmark[];
  data?: QfBookmark[];
}

export async function getBookmarks(collectionId: string): Promise<QfBookmark[]> {
  const path = `/collections/${encodeURIComponent(collectionId)}/bookmarks`;
  const res = await qfGet<QfBookmarksListResponse | QfBookmark[]>(path);
  if (Array.isArray(res)) return res;
  return res.bookmarks ?? res.data ?? [];
}

export async function addBookmark(
  collectionId: string,
  verseKey: string,
): Promise<QfBookmark> {
  const path = `/collections/${encodeURIComponent(collectionId)}/bookmarks`;
  return qfPost<QfBookmark>(path, {verse_key: verseKey});
}

export async function deleteBookmark(bookmarkId: string): Promise<void> {
  await qfDelete(`/bookmarks/${encodeURIComponent(bookmarkId)}`);
}
