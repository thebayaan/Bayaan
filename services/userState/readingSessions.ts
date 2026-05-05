/**
 * QF user-data API — Reading Sessions resource.
 *
 * QF's `reading_session` is the canonical "where the user left off" record.
 * Qariah maps "last-played track" onto a reading session: reciter slug + surah
 * number + ayah number (default 1) + ISO timestamp.
 *
 * Endpoints (relative to getQfApiBase()):
 *   GET  /reading-sessions
 *   POST /reading-sessions       {reciter_id, surah_number, ayah_number, timestamp}
 *   PUT  /reading-sessions/{id}  {reciter_id, surah_number, ayah_number, timestamp}
 *
 * Sprint 4 (S4.1).
 */

import {qfGet, qfPost, qfPut} from './qfApiClient';

export interface QfReadingSession {
  id: string;
  /** Qariah reciter slug, written as the QF `reciter_id` field. */
  reciterId: string;
  surahNumber: number;
  ayahNumber: number;
  /** ISO-8601 timestamp from QF. */
  timestamp: string;
}

export interface ReadingSessionPayload {
  reciterId: string;
  surahNumber: number;
  /** Defaults to 1 when caller doesn't track ayah-level position. */
  ayahNumber?: number;
  /** Defaults to Date.now() in ISO format. */
  timestamp?: string;
}

interface QfReadingSessionsListResponse {
  reading_sessions?: QfReadingSession[];
  data?: QfReadingSession[];
}

interface QfRawReadingSession {
  id: string;
  reciter_id: string;
  surah_number: number;
  ayah_number: number;
  timestamp: string;
}

function fromRaw(r: QfRawReadingSession | QfReadingSession): QfReadingSession {
  // QF returns snake_case; some clients pass camelCase. Normalize.
  if ('reciterId' in r) return r;
  const raw = r as QfRawReadingSession;
  return {
    id: raw.id,
    reciterId: raw.reciter_id,
    surahNumber: raw.surah_number,
    ayahNumber: raw.ayah_number,
    timestamp: raw.timestamp,
  };
}

function toRawBody(p: ReadingSessionPayload): Record<string, unknown> {
  return {
    reciter_id: p.reciterId,
    surah_number: p.surahNumber,
    ayah_number: p.ayahNumber ?? 1,
    timestamp: p.timestamp ?? new Date().toISOString(),
  };
}

export async function getLatestReadingSession(): Promise<QfReadingSession | null> {
  const res = await qfGet<
    QfReadingSessionsListResponse | QfRawReadingSession[] | QfReadingSession[]
  >('/reading-sessions');
  let list: Array<QfRawReadingSession | QfReadingSession>;
  if (Array.isArray(res)) {
    list = res;
  } else {
    list = res.reading_sessions ?? res.data ?? [];
  }
  if (list.length === 0) return null;
  // QF list endpoint is "most recent first"; defensive max-by-timestamp.
  const normalized = list.map(fromRaw);
  normalized.sort((a, b) => (a.timestamp < b.timestamp ? 1 : -1));
  return normalized[0];
}

/**
 * Last-write-wins create. Caller can pass a known id to update an existing
 * session (PUT); without an id this creates a new one (POST).
 *
 * The sync queue passes `id` only on retry-after-create.
 */
export async function upsertReadingSession(
  payload: ReadingSessionPayload,
  existingId?: string,
): Promise<QfReadingSession> {
  const body = toRawBody(payload);
  const raw = existingId
    ? await qfPut<QfRawReadingSession | QfReadingSession>(
        `/reading-sessions/${encodeURIComponent(existingId)}`,
        body,
      )
    : await qfPost<QfRawReadingSession | QfReadingSession>(
        '/reading-sessions',
        body,
      );
  return fromRaw(raw);
}
