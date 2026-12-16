import {
  BayaanSyncApiError,
  type BayaanSyncPullRequest,
  type BayaanSyncPushRequest,
} from './bayaanSyncApiClient';
import {
  type BayaanSyncEffect,
  type BayaanSyncMutation,
  type BayaanSyncPullPage,
  type BayaanSyncPushResult,
} from './bayaanSyncCodec';
import type {
  QfOutboxEntry,
  QfSyncDatabaseService,
} from './qfSyncDatabaseService';
import {type QfSyncTransactionDatabase} from './qfSyncTransaction';
import {
  isFavoritesRemoval,
  mapOutboxEntryToSyncMutation,
} from './qfSyncResourceMapper';
import {hafsVerseKeyOf, keptVerseKeys, sameHafsVerses} from './hafsVerseKeys';
import surahData from '@/data/surahData.json';
import {atQfSqliteBoundary} from './qfSqliteRetry';
import {
  assertSyncCurrent,
  withSyncWrite,
  type QfSyncWriteScope,
} from './qfSyncOwnership';

const DEFAULT_PAGE_LIMIT = 1000;
const DEFAULT_MAX_RESTARTS = 2;
const DEFAULT_MAX_PAGES = 1000;
const DEFAULT_BASE_BACKOFF_MS = 250;

export interface QfSyncPullTransport {
  pull(
    opaqueSessionToken: string,
    request: BayaanSyncPullRequest,
  ): Promise<BayaanSyncPullPage>;
}

export interface QfSyncPushTransport {
  push(
    opaqueSessionToken: string,
    request: BayaanSyncPushRequest,
  ): Promise<BayaanSyncPushResult>;
}

export interface QfSyncTransport
  extends QfSyncPullTransport, QfSyncPushTransport {}

export type QfSyncPushStore = Pick<
  QfSyncDatabaseService,
  | 'getStoredHead'
  | 'getOutboxEntries'
  | 'reservePushBatch'
  | 'commitPushSuccess'
  | 'releaseInFlightOperations'
  | 'reconcileUncertainOperations'
  | 'rebasePendingOperations'
  | 'settleMissingFavoritesRemoval'
>;

export interface QfSyncPullStore {
  getStoredHead(accountId: string): Promise<number>;
  applyPage(
    accountId: string,
    mutations: BayaanSyncEffect[],
    isCurrent?: () => boolean,
  ): Promise<void>;
  commitStableHead(
    accountId: string,
    expectedHead: number,
    stableHead: number,
    syncedAt: number,
    isCurrent?: () => boolean,
  ): Promise<boolean>;
}

interface SyncSqliteConnection {
  runAsync(
    source: string,
    params?: unknown[] | Record<string, unknown>,
  ): Promise<unknown>;
  getAllAsync<T extends Record<string, unknown>>(
    source: string,
    params?: unknown[] | Record<string, unknown>,
  ): Promise<T[]>;
  getFirstAsync<T extends Record<string, unknown>>(
    source: string,
    params?: unknown[] | Record<string, unknown>,
  ): Promise<T | null>;
}

type SyncTransactionDatabase = SyncSqliteConnection & QfSyncTransactionDatabase;

interface SyncDatabaseProvider {
  getConnection(): Promise<SyncTransactionDatabase>;
}

interface SyncStateRow extends Record<string, unknown> {
  last_mutation_at: string | null;
}

interface RemoteRow extends Record<string, unknown> {
  id: string;
  remote_id: string | null;
  server_created_at?: number | null;
  server_updated_at: number | null;
  created_at: number;
  updated_at?: number;
  rewayah_id: string | null;
  last_read_at?: number;
}

interface NoteRow extends RemoteRow {
  verse_key: string;
  surah_number: number;
  ayah_number: number;
  content: string;
  verse_keys: string | null;
}

interface NoteOutboxRow extends Record<string, unknown> {
  local_operation_id: string;
  payload_json: string;
  base_server_updated_at: number | null;
  revision: number;
  mutation_type: 'CREATE' | 'UPDATE' | 'DELETE';
  delivery_state: 'PENDING' | 'IN_FLIGHT' | 'AMBIGUOUS';
  in_flight_revision: number | null;
  in_flight_mutation_type: 'CREATE' | 'UPDATE' | 'DELETE' | null;
  in_flight_payload_json: string | null;
}

interface PendingOutboxRow extends Record<string, unknown> {
  local_operation_id: string;
}

interface ReadingOutboxRow extends PendingOutboxRow {
  payload_json: string;
  delivery_state: 'PENDING' | 'IN_FLIGHT' | 'AMBIGUOUS';
}

function readingIntentTime(row: ReadingOutboxRow): number {
  const payload: unknown = JSON.parse(row.payload_json);
  if (
    !payload ||
    typeof payload !== 'object' ||
    !('clientUpdatedAt' in payload) ||
    typeof payload.clientUpdatedAt !== 'number' ||
    !Number.isFinite(payload.clientUpdatedAt)
  ) {
    throw new Error('Invalid local reading intent timestamp');
  }
  return payload.clientUpdatedAt;
}

interface PendingNotePayload {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  content: string;
  verseKeys?: string[];
  rewayahId?: string;
  clientCreatedAt: number;
  clientUpdatedAt: number;
}

const SURAH_VERSE_COUNTS = new Map<number, number>(
  surahData.map(surah => [surah.id, surah.verses_count]),
);

function ownerScope(accountId: string): `qf:${string}` {
  if (!accountId) throw new Error('Account id is required');
  return `qf:${accountId}`;
}

function generateLocalId(): string {
  return `${Date.now().toString(36)}${Math.random().toString(36).slice(2)}`;
}

function dataFor(mutation: BayaanSyncMutation): Record<string, unknown> {
  if (!mutation.data) throw new Error('Remote mutation data is required');
  return mutation.data;
}

function positiveInteger(value: unknown, field: string): number {
  if (!Number.isSafeInteger(value) || (value as number) <= 0) {
    throw new Error(`Invalid remote ${field}`);
  }
  return value as number;
}

function remoteDate(value: unknown, fallback: number): number {
  if (typeof value !== 'string') return fallback;
  const parsed = Date.parse(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function parseVerseKey(value: string): {surah: number; ayah: number} {
  const match = /^(\d+):(\d+)$/.exec(value);
  if (!match) throw new Error(`Invalid verse range: ${value}`);
  const surah = Number(match[1]);
  const ayah = Number(match[2]);
  const verseCount = SURAH_VERSE_COUNTS.get(surah);
  if (!verseCount || ayah < 1 || ayah > verseCount) {
    throw new Error(`Invalid verse range: ${value}`);
  }
  return {surah, ayah};
}

function verseOrdinal({surah, ayah}: {surah: number; ayah: number}): number {
  let ordinal = ayah;
  for (let current = 1; current < surah; current += 1) {
    ordinal += SURAH_VERSE_COUNTS.get(current) ?? 0;
  }
  return ordinal;
}

function verseAtOrdinal(ordinal: number): string {
  let remaining = ordinal;
  for (let surah = 1; surah <= 114; surah += 1) {
    const count = SURAH_VERSE_COUNTS.get(surah);
    if (!count) break;
    if (remaining <= count) return `${surah}:${remaining}`;
    remaining -= count;
  }
  throw new Error('Invalid verse range ordinal');
}

function expandVerseRanges(value: unknown): string[] {
  if (!Array.isArray(value) || value.length === 0) {
    throw new Error('Invalid verse range list');
  }
  const expanded = new Set<string>();
  for (const range of value) {
    if (typeof range !== 'string') throw new Error('Invalid verse range');
    const match = /^(\d+:\d+)-(\d+:\d+)$/.exec(range);
    if (!match) throw new Error(`Invalid verse range: ${range}`);
    const start = verseOrdinal(parseVerseKey(match[1]));
    const end = verseOrdinal(parseVerseKey(match[2]));
    if (end < start) throw new Error(`Invalid verse range: ${range}`);
    for (let ordinal = start; ordinal <= end; ordinal += 1) {
      expanded.add(verseAtOrdinal(ordinal));
    }
  }
  return [...expanded];
}

function parsePendingNote(value: string): PendingNotePayload | null {
  try {
    const parsed = JSON.parse(value) as Partial<PendingNotePayload>;
    if (
      typeof parsed.verseKey !== 'string' ||
      !Number.isSafeInteger(parsed.surahNumber) ||
      !Number.isSafeInteger(parsed.ayahNumber) ||
      typeof parsed.content !== 'string' ||
      !Number.isFinite(parsed.clientCreatedAt) ||
      !Number.isFinite(parsed.clientUpdatedAt)
    ) {
      return null;
    }
    return parsed as PendingNotePayload;
  } catch {
    return null;
  }
}

export class SqliteQfSyncPullStore implements QfSyncPullStore {
  constructor(private readonly database: SyncDatabaseProvider) {}

  async getStoredHead(accountId: string): Promise<number> {
    const db = await this.database.getConnection();
    const row = await atQfSqliteBoundary(() =>
      db.getFirstAsync<SyncStateRow>(
        `SELECT last_mutation_at FROM qf_sync_state WHERE owner_scope = ?`,
        [ownerScope(accountId)],
      ),
    );
    if (!row?.last_mutation_at) return 0;
    const head = Number(row.last_mutation_at);
    return Number.isSafeInteger(head) && head >= 0 ? head : 0;
  }

  async commitStableHead(
    accountId: string,
    expectedHead: number,
    stableHead: number,
    syncedAt: number,
    isCurrent?: () => boolean,
  ): Promise<boolean> {
    const connection = await this.database.getConnection();
    const scope = ownerScope(accountId);
    let committed = false;
    await withSyncWrite(connection, isCurrent, async db => {
      const row = await db.getFirstAsync<SyncStateRow>(
        `SELECT last_mutation_at FROM qf_sync_state WHERE owner_scope = ?`,
        [scope],
      );
      const currentHead = row?.last_mutation_at
        ? Number(row.last_mutation_at)
        : 0;
      if (currentHead !== expectedHead) return;

      await db.runAsync(
        `INSERT INTO qf_sync_state
           (owner_scope, last_mutation_at, last_successful_sync_at, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(owner_scope) DO UPDATE SET
           last_mutation_at = excluded.last_mutation_at,
           last_successful_sync_at = excluded.last_successful_sync_at,
           updated_at = excluded.updated_at`,
        [scope, String(stableHead), syncedAt, syncedAt, syncedAt],
      );
      committed = true;
    });
    return committed;
  }

  async applyPage(
    accountId: string,
    mutations: BayaanSyncEffect[],
    isCurrent?: () => boolean,
  ): Promise<void> {
    const connection = await this.database.getConnection();
    const scope = ownerScope(accountId);
    await withSyncWrite(connection, isCurrent, async db => {
      for (const mutation of mutations) {
        assertSyncCurrent(isCurrent);
        // Memberships are not modelled locally: QF decides what a Favorites
        // removal does. Never requested, so ignore any that arrive.
        if (mutation.resource === 'COLLECTION_BOOKMARK') {
          continue;
        } else if (mutation.type === 'DELETE') {
          await this.applyTombstone(db, scope, accountId, mutation);
        } else if (mutation.resource === 'BOOKMARK') {
          await this.applyBookmark(db, scope, mutation);
        } else if (mutation.resource === 'NOTE') {
          await this.applyNote(db, scope, accountId, mutation);
        } else {
          await this.applyReadingSession(db, scope, mutation);
        }
      }
    });
  }

  private async applyBookmark(
    db: SyncSqliteConnection,
    scope: `qf:${string}`,
    mutation: BayaanSyncMutation,
  ): Promise<void> {
    const data = dataFor(mutation);
    const surah = positiveInteger(data.key, 'bookmark chapter');
    const ayah = positiveInteger(data.verseNumber, 'bookmark verse');
    if (ayah > (SURAH_VERSE_COUNTS.get(surah) ?? 0)) {
      throw new Error('Invalid remote bookmark verse');
    }
    const verseKey = `${surah}:${ayah}`;
    const existing = await db.getFirstAsync<RemoteRow>(
      `SELECT * FROM bookmarks
       WHERE owner_scope = ? AND (remote_id = ? OR verse_key = ?)
       ORDER BY CASE WHEN remote_id = ? THEN 0 ELSE 1 END LIMIT 1`,
      [scope, mutation.resourceId, verseKey, mutation.resourceId],
    );
    if (
      existing?.server_updated_at !== null &&
      existing?.server_updated_at !== undefined &&
      mutation.timestamp <= existing.server_updated_at
    ) {
      return;
    }
    const createdAt = remoteDate(data.clientCreatedAt, mutation.timestamp);
    if (existing) {
      const [keptKey] = keptVerseKeys(
        typeof existing.verse_key === 'string' ? [existing.verse_key] : [],
        [verseKey],
      );
      await db.runAsync(
        `UPDATE bookmarks
         SET verse_key = ?, surah_number = ?, ayah_number = ?, remote_id = ?,
             server_created_at = COALESCE(server_created_at, ?), server_updated_at = ?
         WHERE owner_scope = ? AND id = ?`,
        [
          keptKey,
          surah,
          ayah,
          mutation.resourceId,
          createdAt,
          mutation.timestamp,
          scope,
          existing.id,
        ],
      );
      // The pulled bookmark satisfies an unsent create for this verse. Never
      // discard uncertain deliveries: they still need push recovery.
      await db.runAsync(
        `DELETE FROM qf_sync_outbox
         WHERE owner_scope = ? AND resource = 'BOOKMARK' AND local_id = ?
           AND mutation_type = 'CREATE' AND delivery_state = 'PENDING'`,
        [scope, existing.id],
      );
      return;
    }
    // The visible row is removed before its remote DELETE is delivered. Keep
    // that account-scoped identity owned by the durable intent, even when
    // delivery is deferred, forbidden or uncertain. A pull is not a receipt.
    const deleted = await db.getFirstAsync<PendingOutboxRow>(
      `SELECT local_operation_id FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'BOOKMARK' AND remote_id = ?
         AND mutation_type = 'DELETE' LIMIT 1`,
      [scope, mutation.resourceId],
    );
    if (deleted) return;
    await db.runAsync(
      `INSERT INTO bookmarks
         (id, owner_scope, verse_key, surah_number, ayah_number, created_at, rewayah_id, remote_id, server_created_at, server_updated_at)
       VALUES (?, ?, ?, ?, ?, ?, 'hafs', ?, ?, ?)`,
      [
        generateLocalId(),
        scope,
        verseKey,
        surah,
        ayah,
        createdAt,
        mutation.resourceId,
        createdAt,
        mutation.timestamp,
      ],
    );
  }

  private async applyNote(
    db: SyncSqliteConnection,
    scope: `qf:${string}`,
    accountId: string,
    mutation: BayaanSyncMutation,
  ): Promise<void> {
    const data = dataFor(mutation);
    if (typeof data.body !== 'string' || data.saveToQR !== false) {
      throw new Error('Invalid remote private note');
    }
    const remoteVerseKeys = expandVerseRanges(data.ranges);
    const createdAt = remoteDate(data.clientCreatedAt, mutation.timestamp);
    const canonical = await db.getFirstAsync<NoteRow>(
      `SELECT * FROM notes WHERE owner_scope = ? AND remote_id = ?`,
      [scope, mutation.resourceId],
    );
    // A note on a split Hafs verse keeps its local anchors when QF names the
    // same Hafs verses.
    const verseKeys = keptVerseKeys(
      canonical ? (canonical.verse_keys ?? canonical.verse_key).split(',') : [],
      remoteVerseKeys,
    );
    const [surahNumber, ayahNumber] = hafsVerseKeyOf(verseKeys[0])
      .split(':')
      .map(Number);
    if (
      canonical?.server_updated_at !== null &&
      canonical?.server_updated_at !== undefined &&
      mutation.timestamp <= canonical.server_updated_at
    ) {
      return;
    }
    if (!canonical) {
      // Deleting locally removes the row before delivery. Its durable outbox
      // tombstone still owns this identity, including uncertain deliveries.
      const deleted = await db.getFirstAsync<PendingOutboxRow>(
        `SELECT local_operation_id FROM qf_sync_outbox
         WHERE owner_scope = ? AND resource = 'NOTE' AND remote_id = ?
           AND mutation_type = 'DELETE' LIMIT 1`,
        [scope, mutation.resourceId],
      );
      if (deleted) return;
      await db.runAsync(
        `INSERT INTO notes
           (id, owner_scope, verse_key, surah_number, ayah_number, content, verse_keys, created_at, updated_at, rewayah_id, remote_id, server_created_at, server_updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'hafs', ?, ?, ?)`,
        [
          generateLocalId(),
          scope,
          verseKeys[0],
          surahNumber,
          ayahNumber,
          data.body,
          verseKeys.join(','),
          createdAt,
          mutation.timestamp,
          mutation.resourceId,
          createdAt,
          mutation.timestamp,
        ],
      );
      return;
    }

    const pendingRow = await db.getFirstAsync<NoteOutboxRow>(
      `SELECT * FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'NOTE' AND local_id = ?
       ORDER BY created_at DESC, local_operation_id DESC LIMIT 1`,
      [scope, canonical.id],
    );
    const pending = pendingRow
      ? parsePendingNote(pendingRow.payload_json)
      : null;
    const pendingBase =
      pendingRow?.base_server_updated_at ?? canonical.server_updated_at;
    if (pending && pendingBase !== null && mutation.timestamp <= pendingBase) {
      return;
    }

    const uncertain =
      pendingRow?.delivery_state === 'IN_FLIGHT' ||
      pendingRow?.delivery_state === 'AMBIGUOUS';
    const sent = pendingRow?.in_flight_payload_json
      ? parsePendingNote(pendingRow.in_flight_payload_json)
      : null;
    const sentVerseKeys = sent
      ? sent.verseKeys?.length
        ? sent.verseKeys
        : [sent.verseKey]
      : [];
    const pulledMatchesSentRevision =
      uncertain &&
      pendingRow?.in_flight_mutation_type === mutation.type &&
      sent !== null &&
      sent.content === data.body &&
      sameHafsVerses(sentVerseKeys, remoteVerseKeys);
    if (pulledMatchesSentRevision && pendingRow && sent) {
      const currentStillEqualsSent =
        pendingRow.revision === pendingRow.in_flight_revision &&
        pendingRow.mutation_type === pendingRow.in_flight_mutation_type &&
        pendingRow.payload_json === pendingRow.in_flight_payload_json;
      if (currentStillEqualsSent) {
        await db.runAsync(
          `UPDATE notes
           SET verse_key = ?, surah_number = ?, ayah_number = ?, content = ?,
               verse_keys = ?, remote_id = ?,
               server_created_at = COALESCE(server_created_at, ?),
               server_updated_at = ?, updated_at = ?
           WHERE owner_scope = ? AND id = ?`,
          [
            verseKeys[0],
            surahNumber,
            ayahNumber,
            data.body,
            verseKeys.join(','),
            mutation.resourceId,
            createdAt,
            mutation.timestamp,
            mutation.timestamp,
            scope,
            canonical.id,
          ],
        );
        await db.runAsync(
          `DELETE FROM qf_sync_outbox
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [scope, pendingRow.local_operation_id],
        );
      } else {
        const nextMutationType =
          pendingRow.in_flight_mutation_type === 'CREATE' &&
          pendingRow.mutation_type === 'CREATE'
            ? 'UPDATE'
            : pendingRow.mutation_type;
        await db.runAsync(
          `UPDATE notes
           SET remote_id = ?, server_created_at = COALESCE(server_created_at, ?),
               server_updated_at = ?
           WHERE owner_scope = ? AND id = ?`,
          [
            mutation.resourceId,
            createdAt,
            mutation.timestamp,
            scope,
            canonical.id,
          ],
        );
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET mutation_type = ?, remote_id = ?, base_server_updated_at = ?,
               delivery_state = 'PENDING', in_flight_revision = NULL,
               in_flight_mutation_type = NULL, in_flight_payload_json = NULL,
               in_flight_started_at = NULL
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [
            nextMutationType,
            mutation.resourceId,
            mutation.timestamp,
            scope,
            pendingRow.local_operation_id,
          ],
        );
      }
      return;
    }

    if (uncertain) {
      return;
    }

    await db.runAsync(
      `UPDATE notes
       SET verse_key = ?, surah_number = ?, ayah_number = ?, content = ?, verse_keys = ?,
           remote_id = ?, server_created_at = COALESCE(server_created_at, ?),
           server_updated_at = ?, updated_at = ?
       WHERE owner_scope = ? AND id = ?`,
      [
        verseKeys[0],
        surahNumber,
        ayahNumber,
        data.body,
        verseKeys.join(','),
        mutation.resourceId,
        createdAt,
        mutation.timestamp,
        mutation.timestamp,
        scope,
        canonical.id,
      ],
    );
    if (pending && !uncertain) {
      await this.preservePendingNote(
        db,
        scope,
        accountId,
        canonical,
        pending,
        data.body,
        pendingBase,
      );
    }
  }

  private async preservePendingNote(
    db: SyncSqliteConnection,
    scope: `qf:${string}`,
    accountId: string,
    canonical: NoteRow,
    pending: PendingNotePayload,
    remoteContent: string,
    baseServerUpdatedAt: number | null,
  ): Promise<void> {
    const copyId = generateLocalId();
    await db.runAsync(
      `INSERT INTO notes
         (id, owner_scope, verse_key, surah_number, ayah_number, content, verse_keys, created_at, updated_at, rewayah_id, remote_id, server_created_at, server_updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, NULL)`,
      [
        copyId,
        scope,
        pending.verseKey,
        pending.surahNumber,
        pending.ayahNumber,
        pending.content,
        pending.verseKeys?.join(',') ?? null,
        pending.clientCreatedAt,
        pending.clientUpdatedAt,
        pending.rewayahId ?? canonical.rewayah_id ?? 'hafs',
      ],
    );
    await db.runAsync(
      `DELETE FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'NOTE' AND local_id = ?`,
      [scope, canonical.id],
    );
    await db.runAsync(
      `INSERT INTO qf_sync_outbox
         (local_operation_id, owner_scope, account_id, resource, mutation_type,
          local_id, remote_id, payload_json, base_server_updated_at, attempts,
          next_attempt_at, created_at, revision, delivery_state)
       VALUES (?, ?, ?, 'NOTE', 'CREATE', ?, NULL, ?, NULL, 0, NULL, ?, 1, 'PENDING')`,
      [
        generateLocalId(),
        scope,
        accountId,
        copyId,
        JSON.stringify(pending),
        pending.clientUpdatedAt,
      ],
    );
    await db.runAsync(
      `INSERT INTO qf_note_conflicts
         (id, owner_scope, note_id, local_content, remote_content, remote_id,
          base_server_updated_at, created_at, resolved_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        generateLocalId(),
        scope,
        canonical.id,
        pending.content,
        remoteContent,
        canonical.remote_id,
        baseServerUpdatedAt,
        Date.now(),
        Date.now(), // Both versions and the copy's outbox intent are durable.
      ],
    );
  }

  private async applyReadingSession(
    db: SyncSqliteConnection,
    scope: `qf:${string}`,
    mutation: BayaanSyncMutation,
  ): Promise<void> {
    const data = dataFor(mutation);
    const surah = positiveInteger(data.chapterNumber, 'reading chapter');
    const ayah = positiveInteger(data.verseNumber, 'reading verse');
    if (ayah > (SURAH_VERSE_COUNTS.get(surah) ?? 0)) {
      throw new Error('Invalid remote reading verse');
    }
    const lastReadAt = remoteDate(data.clientUpdatedAt, mutation.timestamp);
    const createdAt = remoteDate(data.clientCreatedAt, lastReadAt);
    const existing = await db.getFirstAsync<RemoteRow>(
      `SELECT * FROM (
         SELECT *, 0 AS match_priority FROM qf_reading_locations
         WHERE owner_scope = ? AND remote_id = ?
         UNION ALL
         SELECT *, 1 AS match_priority FROM qf_reading_locations
         WHERE owner_scope = ? AND remote_id IS NULL
       )
       ORDER BY match_priority, last_read_at DESC LIMIT 1`,
      [scope, mutation.resourceId, scope],
    );
    const intents = existing
      ? await db.getAllAsync<ReadingOutboxRow>(
          `SELECT local_operation_id, payload_json, delivery_state
           FROM qf_sync_outbox
           WHERE owner_scope = ? AND resource = 'READING_SESSION'
             AND local_id = ? AND mutation_type <> 'DELETE'
           ORDER BY created_at DESC, local_operation_id DESC`,
          [scope, existing.id],
        )
      : [];
    // Row.updated_at may be a server mutation timestamp, not the time of the
    // queued device edit. Compare durable payload intent with clientUpdatedAt.
    const localIntent = intents.reduce<ReadingOutboxRow | null>(
      (latest, intent) =>
        !latest || readingIntentTime(intent) > readingIntentTime(latest)
          ? intent
          : latest,
      null,
    );
    const localWins =
      localIntent && readingIntentTime(localIntent) > lastReadAt;
    if (
      existing?.server_updated_at !== null &&
      existing?.server_updated_at !== undefined &&
      mutation.timestamp <= existing.server_updated_at
    ) {
      return;
    }
    if (existing && localIntent && localWins) {
      await db.runAsync(
        `UPDATE qf_reading_locations
         SET remote_id = ?, server_updated_at = CASE WHEN ? THEN ? ELSE server_updated_at END
         WHERE owner_scope = ? AND id = ?`,
        [
          mutation.resourceId,
          intents.every(intent => intent.delivery_state === 'PENDING') ? 1 : 0,
          mutation.timestamp,
          scope,
          existing.id,
        ],
      );
      for (const intent of intents) {
        // A coalesced/superseded unsent revision must not be pushed first.
        // Immutable in-flight evidence is retained until stable-pull recovery.
        if (
          intent.delivery_state === 'PENDING' &&
          intent.local_operation_id !== localIntent.local_operation_id
        ) {
          await db.runAsync(
            `DELETE FROM qf_sync_outbox
             WHERE owner_scope = ? AND local_operation_id = ? AND delivery_state = 'PENDING'`,
            [scope, intent.local_operation_id],
          );
        } else {
          await db.runAsync(
            `UPDATE qf_sync_outbox
             SET mutation_type = 'UPDATE', remote_id = ?,
                 base_server_updated_at = CASE WHEN delivery_state = 'PENDING' THEN ? ELSE base_server_updated_at END,
                 revision = revision + 1
             WHERE owner_scope = ? AND local_operation_id = ?`,
            [
              mutation.resourceId,
              mutation.timestamp,
              scope,
              intent.local_operation_id,
            ],
          );
        }
      }
      return;
    }
    if (existing) {
      await db.runAsync(
        `UPDATE qf_reading_locations
         SET remote_id = ?, surah_number = ?, ayah_number = ?, verse_key = ?,
             last_read_at = ?, server_updated_at = ?, updated_at = ?
         WHERE owner_scope = ? AND id = ?`,
        [
          mutation.resourceId,
          surah,
          ayah,
          `${surah}:${ayah}`,
          lastReadAt,
          mutation.timestamp,
          mutation.timestamp,
          scope,
          existing.id,
        ],
      );
      for (const intent of intents) {
        if (intent.delivery_state !== 'PENDING') continue;
        await db.runAsync(
          `DELETE FROM qf_sync_outbox
           WHERE owner_scope = ? AND local_operation_id = ? AND delivery_state = 'PENDING'`,
          [scope, intent.local_operation_id],
        );
      }
      return;
    }
    await db.runAsync(
      `INSERT INTO qf_reading_locations
         (id, owner_scope, remote_id, surah_number, ayah_number, verse_key,
          page_number, rewayah_id, last_read_at, server_updated_at, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, NULL, 'hafs', ?, ?, ?, ?)`,
      [
        generateLocalId(),
        scope,
        mutation.resourceId,
        surah,
        ayah,
        `${surah}:${ayah}`,
        lastReadAt,
        mutation.timestamp,
        createdAt,
        mutation.timestamp,
      ],
    );
  }

  private async applyTombstone(
    db: SyncSqliteConnection,
    scope: `qf:${string}`,
    accountId: string,
    mutation: BayaanSyncMutation,
  ): Promise<void> {
    if (mutation.resource === 'BOOKMARK') {
      const bookmark = await db.getFirstAsync<RemoteRow>(
        `SELECT * FROM bookmarks WHERE owner_scope = ? AND remote_id = ?`,
        [scope, mutation.resourceId],
      );
      if (!bookmark || this.isStaleTombstone(bookmark, mutation)) return;
      if (
        await this.hasPendingLocalIntent(db, scope, 'BOOKMARK', bookmark.id)
      ) {
        return;
      }
      await db.runAsync(
        `DELETE FROM bookmarks WHERE owner_scope = ? AND id = ?`,
        [scope, bookmark.id],
      );
      return;
    }
    if (mutation.resource === 'READING_SESSION') {
      const reading = await db.getFirstAsync<RemoteRow>(
        `SELECT * FROM qf_reading_locations
         WHERE owner_scope = ? AND remote_id = ?`,
        [scope, mutation.resourceId],
      );
      if (!reading || this.isStaleTombstone(reading, mutation)) return;
      if (
        await this.hasPendingLocalIntent(
          db,
          scope,
          'READING_SESSION',
          reading.id,
        )
      ) {
        return;
      }
      await db.runAsync(
        `DELETE FROM qf_reading_locations WHERE owner_scope = ? AND id = ?`,
        [scope, reading.id],
      );
      return;
    }

    const canonical = await db.getFirstAsync<NoteRow>(
      `SELECT * FROM notes WHERE owner_scope = ? AND remote_id = ?`,
      [scope, mutation.resourceId],
    );
    if (!canonical || this.isStaleTombstone(canonical, mutation)) return;
    const pendingRow = await db.getFirstAsync<NoteOutboxRow>(
      `SELECT * FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'NOTE' AND local_id = ?
       ORDER BY created_at DESC, local_operation_id DESC LIMIT 1`,
      [scope, canonical.id],
    );
    const pending = pendingRow
      ? parsePendingNote(pendingRow.payload_json)
      : null;
    const pendingBase =
      pendingRow?.base_server_updated_at ?? canonical.server_updated_at;
    if (pending && pendingBase !== null && mutation.timestamp <= pendingBase) {
      return;
    }
    if (
      pendingRow?.delivery_state === 'IN_FLIGHT' ||
      pendingRow?.delivery_state === 'AMBIGUOUS'
    ) {
      return;
    }
    await db.runAsync(`DELETE FROM notes WHERE owner_scope = ? AND id = ?`, [
      scope,
      canonical.id,
    ]);
    if (pending) {
      await this.preservePendingNote(
        db,
        scope,
        accountId,
        canonical,
        pending,
        '',
        pendingBase,
      );
    }
  }

  private isStaleTombstone(
    row: RemoteRow,
    mutation: BayaanSyncMutation,
  ): boolean {
    return (
      row.server_updated_at !== null &&
      mutation.timestamp <= row.server_updated_at
    );
  }

  private async hasPendingLocalIntent(
    db: SyncSqliteConnection,
    scope: `qf:${string}`,
    resource: 'BOOKMARK' | 'READING_SESSION',
    localId: string,
  ): Promise<boolean> {
    const pending = await db.getFirstAsync<PendingOutboxRow>(
      `SELECT local_operation_id FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = ? AND local_id = ?
         AND mutation_type <> 'DELETE'
       ORDER BY created_at DESC, local_operation_id DESC LIMIT 1`,
      [scope, resource, localId],
    );
    return pending !== null;
  }
}

interface QfSyncCoordinatorOptions {
  transport: QfSyncPullTransport & Partial<QfSyncPushTransport>;
  store: QfSyncPullStore;
  pushStore?: QfSyncPushStore;
  maxRestarts?: number;
  maxPages?: number;
  baseBackoffMs?: number;
  sleep?: (delayMs: number) => Promise<void>;
  now?: () => number;
}

interface SyncInput extends QfSyncWriteScope {
  sessionToken: string;
}

function currentWriteScope({
  accountId,
  isCurrent,
}: SyncInput): QfSyncWriteScope {
  assertSyncCurrent(isCurrent);
  return {accountId, isCurrent};
}

export type QfSyncPushCoordinatorResult =
  | {status: 'synced'; head: number; pushed: number}
  | {status: 'idle'; head: number}
  | {
      status: 'recovered';
      head: number;
      acknowledged: number;
      ambiguous: number;
    }
  | {
      status: 'deferred';
      reason:
        | 'initial_pull_required'
        | 'concurrent_sync'
        | 'conflict'
        | 'pull_deferred'
        | 'transport_unavailable';
      retryAfterMs: number;
    };

export type QfSyncPullResult =
  | {status: 'synced'; head: number; restarts: number}
  | {
      status: 'deferred';
      reason:
        | 'unstable_head'
        | 'concurrent_sync'
        | 'page_limit'
        | 'invalid_pagination';
      retryAfterMs: number;
      restarts: number;
    };

function defaultSleep(delayMs: number): Promise<void> {
  return new Promise(resolve => setTimeout(resolve, delayMs));
}

function nextPageDecision(
  page: BayaanSyncPullPage,
  requestedPage: number,
  requestedLimit: number,
): boolean | null {
  const paginationFieldCount = [
    page.page,
    page.limit,
    page.total,
    page.hasMore,
  ].filter(field => field !== undefined).length;
  if (paginationFieldCount !== 0 && paginationFieldCount !== 4) {
    return null;
  }
  if (
    (page.page !== undefined && page.page !== requestedPage) ||
    (page.limit !== undefined && page.limit !== requestedLimit)
  ) {
    return null;
  }
  if (
    page.hasMore !== undefined &&
    page.page !== undefined &&
    page.limit !== undefined &&
    page.total !== undefined
  ) {
    const traversed = page.page * page.limit;
    if (
      !Number.isSafeInteger(traversed) ||
      page.hasMore !== traversed < page.total
    ) {
      return null;
    }
  }
  if (page.hasMore !== undefined) return page.hasMore;
  if (
    page.page !== undefined &&
    page.limit !== undefined &&
    page.total !== undefined
  ) {
    const traversed = page.page * page.limit;
    return Number.isSafeInteger(traversed) ? traversed < page.total : null;
  }
  if ((page.receivedMutationCount ?? page.mutations.length) >= requestedLimit)
    return null;
  return false;
}

function immutableInFlightEntry(entry: QfOutboxEntry): QfOutboxEntry {
  if (
    entry.deliveryState !== 'IN_FLIGHT' ||
    entry.inFlightRevision === null ||
    entry.inFlightMutationType === null ||
    entry.inFlightPayloadJson === null
  ) {
    throw new Error(
      `Outbox operation ${entry.localOperationId} has no durable in-flight revision`,
    );
  }
  return {
    ...entry,
    mutationType: entry.inFlightMutationType,
    payloadJson: entry.inFlightPayloadJson,
    revision: entry.inFlightRevision,
  };
}

const accountPushTails = new Map<string, Promise<void>>();

async function serializeAccountPush<T>(
  accountId: string,
  task: () => Promise<T>,
): Promise<T> {
  const previous = accountPushTails.get(accountId) ?? Promise.resolve();
  let release!: () => void;
  const current = new Promise<void>(resolve => {
    release = resolve;
  });
  const tail = previous.then(() => current);
  accountPushTails.set(accountId, tail);
  await previous;
  try {
    return await task();
  } finally {
    release();
    if (accountPushTails.get(accountId) === tail) {
      accountPushTails.delete(accountId);
    }
  }
}

export class QfSyncCoordinator {
  private readonly maxRestarts: number;
  private readonly maxPages: number;
  private readonly baseBackoffMs: number;
  private readonly sleep: (delayMs: number) => Promise<void>;
  private readonly now: () => number;

  constructor(private readonly options: QfSyncCoordinatorOptions) {
    this.maxRestarts = options.maxRestarts ?? DEFAULT_MAX_RESTARTS;
    this.maxPages = options.maxPages ?? DEFAULT_MAX_PAGES;
    this.baseBackoffMs = options.baseBackoffMs ?? DEFAULT_BASE_BACKOFF_MS;
    this.sleep = options.sleep ?? defaultSleep;
    this.now = options.now ?? Date.now;
  }

  async pull(input: SyncInput): Promise<QfSyncPullResult> {
    // OFFSET pagination must restart from the stored head when changing limit.
    // Pages already applied are idempotent; no cursor was committed on failure.
    for (
      let limit = DEFAULT_PAGE_LIMIT;
      ;
      limit = Math.max(1, Math.floor(limit / 2))
    ) {
      try {
        return await this.pullAtLimit(input, limit);
      } catch (error) {
        if (
          !(error instanceof BayaanSyncApiError) ||
          error.code !== 'response_too_large' ||
          limit === 1
        )
          throw error;
      }
    }
  }

  private async pullAtLimit(
    input: SyncInput,
    limit: number,
  ): Promise<QfSyncPullResult> {
    assertSyncCurrent(input.isCurrent);
    const storedHead = await this.options.store.getStoredHead(input.accountId);

    for (let attempt = 0; attempt <= this.maxRestarts; attempt += 1) {
      let traversalHead: number | undefined;
      let traversalChanged = false;
      let pageNumber = 1;

      for (; pageNumber <= this.maxPages; pageNumber += 1) {
        assertSyncCurrent(input.isCurrent);
        const page = await this.options.transport.pull(input.sessionToken, {
          mutationsSince: storedHead,
          metadataOnly: false,
          limit,
          page: pageNumber,
        });
        const hasNextPage = nextPageDecision(page, pageNumber, limit);
        if (hasNextPage === null) {
          return {
            status: 'deferred',
            reason: 'invalid_pagination',
            retryAfterMs: this.backoffFor(attempt),
            restarts: attempt,
          };
        }

        if (traversalHead === undefined) {
          traversalHead = page.lastMutationAt;
        } else if (page.lastMutationAt !== traversalHead) {
          traversalChanged = true;
        }
        if (page.lastMutationAt < storedHead) {
          traversalChanged = true;
        }

        assertSyncCurrent(input.isCurrent);
        await this.options.store.applyPage(
          input.accountId,
          page.mutations,
          input.isCurrent,
        );
        if (!hasNextPage) break;
      }

      if (pageNumber > this.maxPages) {
        return {
          status: 'deferred',
          reason: 'page_limit',
          retryAfterMs: this.backoffFor(attempt),
          restarts: attempt,
        };
      }

      assertSyncCurrent(input.isCurrent);
      const metadata = await this.options.transport.pull(input.sessionToken, {
        mutationsSince: storedHead,
        metadataOnly: true,
      });
      assertSyncCurrent(input.isCurrent);
      const headIsStable =
        !traversalChanged &&
        traversalHead !== undefined &&
        traversalHead === metadata.lastMutationAt &&
        metadata.lastMutationAt >= storedHead;

      if (headIsStable) {
        const committed = await this.options.store.commitStableHead(
          input.accountId,
          storedHead,
          metadata.lastMutationAt,
          this.now(),
          input.isCurrent,
        );
        if (!committed) {
          return {
            status: 'deferred',
            reason: 'concurrent_sync',
            retryAfterMs: this.backoffFor(attempt),
            restarts: attempt,
          };
        }
        return {
          status: 'synced',
          head: metadata.lastMutationAt,
          restarts: attempt,
        };
      }

      if (attempt === this.maxRestarts) {
        return {
          status: 'deferred',
          reason: 'unstable_head',
          retryAfterMs: this.backoffFor(attempt),
          restarts: attempt,
        };
      }
      await this.sleep(this.backoffFor(attempt));
    }

    throw new Error('Unreachable stable pull state');
  }

  async push(input: SyncInput): Promise<QfSyncPushCoordinatorResult> {
    return serializeAccountPush(input.accountId, () => this.pushAccount(input));
  }

  private async pushAccount(
    input: SyncInput,
  ): Promise<QfSyncPushCoordinatorResult> {
    assertSyncCurrent(input.isCurrent);
    const store = this.options.pushStore;
    const transport = this.options.transport;
    if (!store || !transport.push) {
      return {
        status: 'deferred',
        reason: 'transport_unavailable',
        retryAfterMs: this.backoffFor(0),
      };
    }

    const uncertain = (await store.getOutboxEntries(input.accountId)).some(
      entry => entry.deliveryState !== 'PENDING',
    );
    if (uncertain) {
      const pulled = await this.pull(input);
      if (pulled.status !== 'synced') {
        return {
          status: 'deferred',
          reason: 'pull_deferred',
          retryAfterMs: pulled.retryAfterMs,
        };
      }
      const recovery = await store.reconcileUncertainOperations({
        ...currentWriteScope(input),
        reconciledAt: this.now(),
      });
      return {
        status: 'recovered',
        head: pulled.head,
        ...recovery,
      };
    }

    for (let conflictAttempt = 0; conflictAttempt <= 1; conflictAttempt += 1) {
      const head = await store.getStoredHead(input.accountId);
      if (head <= 0) {
        return {
          status: 'deferred',
          reason: 'initial_pull_required',
          retryAfterMs: this.backoffFor(0),
        };
      }

      const reservedAt = this.now();
      const sent = await store.reservePushBatch({
        ...currentWriteScope(input),
        limit: 100,
        startedAt: reservedAt,
        dueAt: reservedAt,
      });
      if (sent.length === 0) return {status: 'idle', head};

      assertSyncCurrent(input.isCurrent);
      let responseReceived = false;
      try {
        const result = await transport.push(input.sessionToken, {
          lastMutationAt: head,
          mutations: sent.map(entry =>
            mapOutboxEntryToSyncMutation(immutableInFlightEntry(entry)),
          ) as BayaanSyncPushRequest['mutations'],
        });
        responseReceived = true;
        const committed = await store.commitPushSuccess({
          ...currentWriteScope(input),
          expectedHead: head,
          sent,
          result,
          syncedAt: this.now(),
        });
        if (!committed) {
          return {
            status: 'deferred',
            reason: 'concurrent_sync',
            retryAfterMs: this.backoffFor(0),
          };
        }
        return {
          status: 'synced',
          head: result.lastMutationAt,
          pushed: sent.length,
        };
      } catch (error) {
        assertSyncCurrent(input.isCurrent);
        if (
          error instanceof BayaanSyncApiError &&
          error.code === 'sync_conflict'
        ) {
          const retryAfterMs = this.backoffFor(conflictAttempt);
          await store.releaseInFlightOperations({
            ...currentWriteScope(input),
            localOperationIds: sent.map(entry => entry.localOperationId),
            retryAt:
              conflictAttempt === 0 ? this.now() : this.now() + retryAfterMs,
          });
          if (conflictAttempt === 1) {
            return {
              status: 'deferred',
              reason: 'conflict',
              retryAfterMs,
            };
          }
          const pulled = await this.pull(input);
          if (pulled.status !== 'synced') {
            return {
              status: 'deferred',
              reason: 'pull_deferred',
              retryAfterMs: pulled.retryAfterMs,
            };
          }
          await store.rebasePendingOperations({
            ...currentWriteScope(input),
            rebasedAt: this.now(),
          });
          continue;
        }

        // QF rejects a Favorites removal for a bookmark that already left
        // Favorites with a 404 for the push. A removal is pushed alone, so the
        // intent already holds: settle it and let the next push drain.
        if (
          error instanceof BayaanSyncApiError &&
          error.code === 'not_found' &&
          sent.length === 1 &&
          isFavoritesRemoval(sent[0])
        ) {
          await store.settleMissingFavoritesRemoval({
            ...currentWriteScope(input),
            localOperationId: sent[0].localOperationId,
          });
          return {status: 'synced', head, pushed: 1};
        }

        const outcomeIsAmbiguous =
          responseReceived ||
          (error instanceof BayaanSyncApiError &&
            (error.code === 'service_unavailable' ||
              error.code === 'invalid_response' ||
              error.code === 'response_too_large'));
        if (outcomeIsAmbiguous) {
          const pulled = await this.pull(input);
          if (pulled.status !== 'synced') {
            return {
              status: 'deferred',
              reason: 'pull_deferred',
              retryAfterMs: pulled.retryAfterMs,
            };
          }
          const recovery = await store.reconcileUncertainOperations({
            ...currentWriteScope(input),
            reconciledAt: this.now(),
          });
          return {
            status: 'recovered',
            head: pulled.head,
            ...recovery,
          };
        }

        await store.releaseInFlightOperations({
          ...currentWriteScope(input),
          localOperationIds: sent.map(entry => entry.localOperationId),
          retryAt: this.now() + this.backoffFor(0),
        });
        throw error;
      }
    }

    throw new Error('Unreachable push conflict state');
  }

  private backoffFor(attempt: number): number {
    return this.baseBackoffMs * 2 ** attempt;
  }
}
