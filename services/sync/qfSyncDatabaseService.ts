import type {
  AnnotationOwnerScope,
  VerseBookmark,
  VerseNote,
  AnnotationRowChanges,
} from '@/types/verse-annotations';
import {
  verseAnnotationDatabase,
  VerseAnnotationDatabase,
} from '@/services/database/VerseAnnotationDatabase';
import {
  verseAnnotationDatabaseService,
  VerseAnnotationDatabaseService,
} from '@/services/database/VerseAnnotationDatabaseService';
import type {QfMutationType, QfSyncResource} from '@/types/qf-sync';
import {
  QF_DEFAULT_COLLECTION_ID,
  type BayaanSyncEffect,
  type BayaanSyncMutation,
  type BayaanSyncPushResult,
} from '@/services/sync/bayaanSyncCodec';
import surahData from '@/data/surahData.json';
import {refreshUnsentPayloadBlock} from './qfUnsentPayloadBlock';
import {isFavoritesRemoval} from './qfSyncResourceMapper';
import {hafsVerseKeyOf, keptVerseKeys} from './hafsVerseKeys';
import {
  ayahNumberOf,
  ayahPartOf,
  decodeHighlightDocument,
  encodeHighlightDocument,
  sameHighlights,
  verseKeyOf,
  type QfHighlightEntries,
  type QfHighlightEntry,
} from './qfHighlightMerge';
import {
  withRetryableQfSyncTransaction as withQfSyncTransaction,
  atQfSqliteBoundary,
} from './qfSqliteRetry';
import {type QfSyncSqliteExecutor} from './qfSyncTransaction';
import {withSyncWrite, type QfSyncWriteScope} from './qfSyncOwnership';

interface AddBookmarkInput {
  accountId: string;
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  rewayahId?: string;
}

interface RemoveBookmarkInput {
  accountId: string;
  verseKey: string;
}

interface AddNoteInput {
  accountId: string;
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  content: string;
  verseKeys?: string[];
  rewayahId?: string;
}

interface UpdateNoteInput {
  accountId: string;
  noteId: string;
  content: string;
}

interface DeleteNoteInput {
  accountId: string;
  noteId: string;
}

interface UpsertReadingLocationInput {
  accountId: string;
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  pageNumber?: number;
  rewayahId?: string;
  lastReadAt: number;
}

interface ApplyRemoteNoteInput {
  accountId: string;
  remoteId: string;
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  content: string;
  verseKeys?: string[];
  serverCreatedAt?: number;
  serverUpdatedAt: number;
}

interface AcknowledgeOperationInput {
  accountId: string;
  localOperationId: string;
  resourceId: string;
  serverCreatedAt?: number;
  serverUpdatedAt?: number;
}

interface MarkOperationInFlightInput {
  accountId: string;
  localOperationId: string;
  startedAt: number;
}

// A sent Favorites removal is acknowledged as a COLLECTION_BOOKMARK delete,
// possibly without identity. Once its identity agrees with the sent bookmark,
// it settles locally exactly like that bookmark's DELETE receipt.
function favoritesRemovalReceipt(
  sent: QfOutboxEntry,
  receipt: BayaanSyncEffect,
): BayaanSyncMutation {
  const removal = isFavoritesRemoval(sent);
  if (receipt.resource !== 'COLLECTION_BOOKMARK') {
    if (removal) {
      throw new Error('Push response mutation does not match sent intent');
    }
    return receipt;
  }
  const bookmarkId = sent.remoteId;
  if (
    !removal ||
    !bookmarkId ||
    receipt.type !== 'DELETE' ||
    (receipt.collectionId !== undefined &&
      receipt.collectionId !== QF_DEFAULT_COLLECTION_ID) ||
    (receipt.bookmarkId !== undefined && receipt.bookmarkId !== bookmarkId) ||
    (receipt.membershipId !== undefined &&
      receipt.membershipId !== `${QF_DEFAULT_COLLECTION_ID}-${bookmarkId}`)
  ) {
    throw new Error('Push response mutation does not match sent intent');
  }
  return {
    resource: 'BOOKMARK',
    type: 'DELETE',
    resourceId: bookmarkId,
    timestamp: receipt.timestamp,
  };
}

// QF answers a Favorites removal for a bookmark no longer in Favorites with a
// 404 for the whole push. A removal is therefore sent alone, so that 404 can
// settle exactly it: a batch either is one removal, or stops before the first.
function isolateFavoritesRemoval(candidates: OutboxRow[]): OutboxRow[] {
  const isRemoval = (row: OutboxRow) =>
    row.resource === 'BOOKMARK' && row.mutation_type === 'DELETE';
  if (candidates.length > 0 && isRemoval(candidates[0])) {
    return [candidates[0]];
  }
  const end = candidates.findIndex(isRemoval);
  return end === -1 ? candidates : candidates.slice(0, end);
}

interface CommitPushSuccessInput extends QfSyncWriteScope {
  expectedHead: number;
  sent: QfOutboxEntry[];
  result: BayaanSyncPushResult;
  syncedAt: number;
}

interface ReleaseInFlightOperationsInput extends QfSyncWriteScope {
  localOperationIds: string[];
  retryAt: number;
}

interface ReconcileUncertainOperationsInput extends QfSyncWriteScope {
  reconciledAt: number;
}

interface ReservePushBatchInput extends QfSyncWriteScope {
  limit: number;
  startedAt: number;
  dueAt: number;
}

interface RebasePendingOperationsInput extends QfSyncWriteScope {
  rebasedAt: number;
}

interface QfSyncDatabaseServiceOptions {
  database?: VerseAnnotationDatabase;
  annotations?: VerseAnnotationDatabaseService;
}

type SyncDatabaseConnection = QfSyncSqliteExecutor;

export interface QfOutboxEntry {
  localOperationId: string;
  ownerScope: AnnotationOwnerScope;
  accountId: string;
  resource: QfSyncResource;
  mutationType: QfMutationType;
  localId: string | null;
  remoteId: string | null;
  payloadJson: string;
  baseServerUpdatedAt: number | null;
  attempts: number;
  nextAttemptAt: number | null;
  createdAt: number;
  revision: number;
  deliveryState: 'PENDING' | 'IN_FLIGHT' | 'AMBIGUOUS';
  inFlightRevision: number | null;
  inFlightMutationType: QfMutationType | null;
  inFlightPayloadJson: string | null;
  inFlightStartedAt: number | null;
}

interface OutboxRow {
  local_operation_id: string;
  owner_scope: AnnotationOwnerScope;
  account_id: string;
  resource: QfSyncResource;
  mutation_type: QfMutationType;
  local_id: string | null;
  remote_id: string | null;
  payload_json: string;
  base_server_updated_at: number | null;
  attempts: number;
  next_attempt_at: number | null;
  created_at: number;
  revision: number;
  delivery_state: 'PENDING' | 'IN_FLIGHT' | 'AMBIGUOUS';
  in_flight_revision: number | null;
  in_flight_mutation_type: QfMutationType | null;
  in_flight_payload_json: string | null;
  in_flight_started_at: number | null;
}

interface SyncStateRow {
  last_mutation_at: string | null;
}

interface SyncStatusRow extends SyncStateRow {
  last_successful_sync_at: number | null;
}

export interface QfSyncPersistedStatus {
  lastSuccessfulSyncAt: number | null;
  pendingCount: number;
  conflictCount: number;
  nextPendingAttemptAt: number | null;
  blockedPayloadCounts?: Record<string, number>;
}

interface PendingStatusRow {
  count: number;
  next_pending_attempt_at: number | null;
}

interface ReconciledRemoteRow {
  id: string;
  remote_id: string | null;
  server_created_at: number | null;
  server_updated_at: number | null;
}

interface BookmarkRow {
  id: string;
  owner_scope: AnnotationOwnerScope;
  verse_key: string;
  surah_number: number;
  ayah_number: number;
  created_at: number;
  rewayah_id: string | null;
  remote_id: string | null;
  server_created_at: number | null;
  server_updated_at: number | null;
}

interface NoteRow {
  id: string;
  owner_scope: AnnotationOwnerScope;
  verse_key: string;
  surah_number: number;
  ayah_number: number;
  content: string;
  verse_keys: string | null;
  created_at: number;
  updated_at: number;
  rewayah_id: string | null;
  remote_id: string | null;
  server_created_at: number | null;
  server_updated_at: number | null;
}

interface ReadingLocationRow {
  id: string;
  owner_scope: AnnotationOwnerScope;
  remote_id: string | null;
  surah_number: number;
  ayah_number: number;
  verse_key: string;
  page_number: number | null;
  rewayah_id: string | null;
  last_read_at: number;
  server_updated_at: number | null;
  created_at: number;
  updated_at: number;
}

interface BookmarkOutboxPayload {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  rewayahId?: string;
  clientCreatedAt: number;
  clientUpdatedAt: number;
}

interface NoteOutboxPayload {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  content: string;
  verseKeys?: string[];
  rewayahId?: string;
  clientCreatedAt: number;
  clientUpdatedAt: number;
}

interface ReadingSessionOutboxPayload {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  pageNumber?: number;
  rewayahId?: string;
  clientCreatedAt: number;
  clientUpdatedAt: number;
}

const DEFAULT_REWAYAH_ID = 'hafs';
const RETURNED_SURAH_COUNTS = new Map<number, number>(
  surahData.map(surah => [surah.id, surah.verses_count]),
);

export interface QfReadingLocation {
  id: string;
  ownerScope: AnnotationOwnerScope;
  remoteId?: string;
  surahNumber: number;
  ayahNumber: number;
  verseKey: string;
  pageNumber?: number;
  rewayahId?: string;
  lastReadAt: number;
  serverUpdatedAt?: number;
  createdAt: number;
  updatedAt: number;
}

export interface QfSyncedHighlights {
  etag: string;
  entries: QfHighlightEntries;
}

export interface QfHighlightSyncSnapshot {
  local: Map<number, QfHighlightEntries>;
  synced: Map<number, QfSyncedHighlights>;
}

interface HighlightSyncRow {
  surah_number: number;
  etag: string;
  entries_json: string;
}

interface LocalHighlightRow {
  verse_key: string;
  surah_number: number;
  color: string;
  rewayah_id: string | null;
}

function parseSyncedEntries(json: string): QfHighlightEntries | undefined {
  try {
    return decodeHighlightDocument(JSON.parse(json));
  } catch {
    return undefined;
  }
}

/**
 * Rows a document cannot carry (an unknown colour or a verse key outside its
 * surah) are left out, so sync neither uploads nor deletes them.
 */
async function readLocalHighlights(
  db: Pick<QfSyncSqliteExecutor, 'getAllAsync'>,
  ownerScope: `qf:${string}`,
  surahNumber?: number,
): Promise<Map<number, QfHighlightEntries>> {
  const rows = await db.getAllAsync<LocalHighlightRow>(
    surahNumber === undefined
      ? `SELECT verse_key, surah_number, color, rewayah_id FROM highlights
         WHERE owner_scope = ?`
      : `SELECT verse_key, surah_number, color, rewayah_id FROM highlights
         WHERE owner_scope = ? AND surah_number = ?`,
    surahNumber === undefined ? [ownerScope] : [ownerScope, surahNumber],
  );
  const bySurah = new Map<number, Record<string, QfHighlightEntry>>();
  for (const row of rows) {
    const part = ayahPartOf(row.verse_key, row.surah_number);
    const decoded = part
      ? decodeHighlightDocument({
          v: [[part, row.color, row.rewayah_id ?? 'hafs']],
        })
      : undefined;
    if (!part || !decoded) continue;
    const entries = bySurah.get(row.surah_number) ?? {};
    entries[part] = decoded[part];
    bySurah.set(row.surah_number, entries);
  }
  return bySurah;
}

function ownerScopeFromAccountId(accountId: string): `qf:${string}` {
  return `qf:${accountId}`;
}

function generateId(): string {
  return `${Date.now().toString(36)}${Math.random().toString(36).slice(2)}`;
}

function toOutboxEntry(row: OutboxRow): QfOutboxEntry {
  return {
    localOperationId: row.local_operation_id,
    ownerScope: row.owner_scope,
    accountId: row.account_id,
    resource: row.resource,
    mutationType: row.mutation_type,
    localId: row.local_id,
    remoteId: row.remote_id,
    payloadJson: row.payload_json,
    baseServerUpdatedAt: row.base_server_updated_at,
    attempts: row.attempts,
    nextAttemptAt: row.next_attempt_at,
    createdAt: row.created_at,
    revision: row.revision,
    deliveryState: row.delivery_state,
    inFlightRevision: row.in_flight_revision,
    inFlightMutationType: row.in_flight_mutation_type,
    inFlightPayloadJson: row.in_flight_payload_json,
    inFlightStartedAt: row.in_flight_started_at,
  };
}

function toReadingLocation(row: ReadingLocationRow): QfReadingLocation {
  return {
    id: row.id,
    ownerScope: row.owner_scope,
    remoteId: row.remote_id ?? undefined,
    surahNumber: row.surah_number,
    ayahNumber: row.ayah_number,
    verseKey: row.verse_key,
    pageNumber: row.page_number ?? undefined,
    rewayahId: row.rewayah_id ?? undefined,
    lastReadAt: row.last_read_at,
    serverUpdatedAt: row.server_updated_at ?? undefined,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

function parseVerseKeys(value: string | null): string[] | undefined {
  if (!value) return undefined;
  return value.split(',');
}

function returnedClientDate(value: unknown, fallback: number): number {
  if (typeof value !== 'string') return fallback;
  const parsed = Date.parse(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function returnedVerseOrdinal(verseKey: string): number {
  const match = /^(\d+):(\d+)$/.exec(verseKey);
  if (!match) throw new Error('Invalid returned verse range');
  const surah = Number(match[1]);
  const ayah = Number(match[2]);
  const count = RETURNED_SURAH_COUNTS.get(surah);
  if (!count || ayah < 1 || ayah > count) {
    throw new Error('Invalid returned verse range');
  }
  let ordinal = ayah;
  for (let current = 1; current < surah; current += 1) {
    ordinal += RETURNED_SURAH_COUNTS.get(current) ?? 0;
  }
  return ordinal;
}

function returnedVerseAt(ordinal: number): string {
  let remaining = ordinal;
  for (let surah = 1; surah <= 114; surah += 1) {
    const count = RETURNED_SURAH_COUNTS.get(surah);
    if (!count) break;
    if (remaining <= count) return `${surah}:${remaining}`;
    remaining -= count;
  }
  throw new Error('Invalid returned verse range');
}

function expandReturnedRanges(value: unknown): string[] {
  if (!Array.isArray(value) || value.length === 0) {
    throw new Error('Invalid returned verse ranges');
  }
  const verses = new Set<string>();
  for (const item of value) {
    if (typeof item !== 'string')
      throw new Error('Invalid returned verse range');
    const match = /^(\d+:\d+)-(\d+:\d+)$/.exec(item);
    if (!match) throw new Error('Invalid returned verse range');
    const start = returnedVerseOrdinal(match[1]);
    const end = returnedVerseOrdinal(match[2]);
    if (end < start) throw new Error('Invalid returned verse range');
    for (let ordinal = start; ordinal <= end; ordinal += 1) {
      verses.add(returnedVerseAt(ordinal));
    }
  }
  return [...verses];
}

export class QfSyncDatabaseService {
  private readonly database: VerseAnnotationDatabase;
  private readonly annotations: VerseAnnotationDatabaseService;

  constructor(options: QfSyncDatabaseServiceOptions = {}) {
    this.database = options.database ?? verseAnnotationDatabase;
    this.annotations = options.annotations ?? verseAnnotationDatabaseService;
  }

  async initialize(): Promise<void> {
    await this.database.initialize();
  }

  async addBookmark(input: AddBookmarkInput): Promise<VerseBookmark> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    let bookmark: VerseBookmark | undefined;

    await withQfSyncTransaction(connection, async db => {
      bookmark = await this.addBookmarkInTransaction(db, ownerScope, input);
    });

    if (!bookmark) {
      throw new Error('Bookmark was not created');
    }

    return bookmark;
  }

  private async addBookmarkInTransaction(
    db: SyncDatabaseConnection,
    ownerScope: `qf:${string}`,
    input: AddBookmarkInput,
  ): Promise<VerseBookmark> {
    const rewayahId = input.rewayahId ?? DEFAULT_REWAYAH_ID;
    // Read and INSERT OR IGNORE share the private/exclusive transaction.
    // A persisted row is not new intent: retain its retry/uncertain evidence.
    const existingBookmark = await this.getBookmarkRow(
      db,
      ownerScope,
      input.verseKey,
    );
    const existingOperation = await this.getBookmarkOutboxEntry(
      db,
      ownerScope,
      input.verseKey,
    );
    const bookmark = await this.annotations.addBookmarkForOwnerScope(
      ownerScope,
      input.verseKey,
      input.surahNumber,
      input.ayahNumber,
      rewayahId,
      db,
    );

    if (existingBookmark) return bookmark;

    const payload = {
      verseKey: input.verseKey,
      surahNumber: input.surahNumber,
      ayahNumber: input.ayahNumber,
      rewayahId,
      clientCreatedAt: bookmark.createdAt,
      clientUpdatedAt: bookmark.createdAt,
    } satisfies BookmarkOutboxPayload;
    if (
      existingOperation?.deliveryState === 'PENDING' &&
      existingOperation.mutationType === 'DELETE' &&
      existingOperation.remoteId
    ) {
      await db.runAsync(
        `UPDATE bookmarks
         SET remote_id = ?, server_updated_at = ?
         WHERE owner_scope = ? AND id = ?`,
        [
          existingOperation.remoteId,
          existingOperation.baseServerUpdatedAt,
          ownerScope,
          bookmark.id,
        ],
      );
      await this.clearBookmarkOutbox(db, ownerScope, input.verseKey);
      return bookmark;
    }
    if (existingOperation && existingOperation.deliveryState !== 'PENDING') {
      await db.runAsync(
        `UPDATE qf_sync_outbox
         SET mutation_type = 'CREATE', local_id = ?, remote_id = NULL,
             payload_json = ?, base_server_updated_at = NULL,
             created_at = ?, revision = revision + 1
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [
          bookmark.id,
          JSON.stringify(payload),
          bookmark.createdAt,
          ownerScope,
          existingOperation.localOperationId,
        ],
      );
      return bookmark;
    }

    await this.clearBookmarkOutbox(db, ownerScope, input.verseKey);
    await this.enqueueMutation(db, {
      accountId: input.accountId,
      ownerScope,
      resource: 'BOOKMARK',
      mutationType: 'CREATE',
      localId: bookmark.id,
      remoteId: bookmark.remoteId,
      payload,
      createdAt: bookmark.createdAt,
    });
    return bookmark;
  }

  async removeBookmark(input: RemoveBookmarkInput): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);

    await withQfSyncTransaction(connection, async db => {
      await this.removeBookmarkInTransaction(db, ownerScope, input);
    });
  }

  private async removeBookmarkInTransaction(
    db: SyncDatabaseConnection,
    ownerScope: `qf:${string}`,
    input: RemoveBookmarkInput,
  ): Promise<void> {
    const bookmark = await this.getBookmarkRow(db, ownerScope, input.verseKey);
    if (!bookmark) {
      return;
    }

    const existingOperation = await this.getBookmarkOutboxEntry(
      db,
      ownerScope,
      input.verseKey,
    );

    await this.annotations.removeBookmarkInOwnerScope(
      ownerScope,
      input.verseKey,
      db,
    );
    const deletedAt = Date.now();
    const payload = {
      verseKey: bookmark.verse_key,
      surahNumber: bookmark.surah_number,
      ayahNumber: bookmark.ayah_number,
      rewayahId: bookmark.rewayah_id ?? undefined,
      clientCreatedAt: bookmark.created_at,
      clientUpdatedAt: deletedAt,
    } satisfies BookmarkOutboxPayload;
    if (
      existingOperation?.mutationType === 'CREATE' &&
      existingOperation.deliveryState === 'PENDING' &&
      !existingOperation.remoteId
    ) {
      await this.clearBookmarkOutbox(db, ownerScope, input.verseKey);
      return;
    }
    if (existingOperation && existingOperation.deliveryState !== 'PENDING') {
      await db.runAsync(
        `UPDATE qf_sync_outbox
         SET mutation_type = 'DELETE', local_id = ?, remote_id = ?,
             payload_json = ?, base_server_updated_at = ?, created_at = ?,
             revision = revision + 1
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [
          bookmark.id,
          bookmark.remote_id ?? existingOperation.remoteId,
          JSON.stringify(payload),
          bookmark.server_updated_at,
          deletedAt,
          ownerScope,
          existingOperation.localOperationId,
        ],
      );
      return;
    }

    await this.clearBookmarkOutbox(db, ownerScope, input.verseKey);
    await this.enqueueMutation(db, {
      accountId: input.accountId,
      ownerScope,
      resource: 'BOOKMARK',
      mutationType: 'DELETE',
      localId: bookmark.id,
      remoteId: bookmark.remote_id ?? undefined,
      payload,
      createdAt: deletedAt,
      baseServerUpdatedAt: bookmark.server_updated_at ?? undefined,
    });
  }

  /**
   * The bookmark and highlight writes of one change for a signed-in account,
   * all or none in one transaction. Bookmark writes take the same outbox path
   * as addBookmark / removeBookmark, so their intent commits with the rows.
   */
  async applyAnnotationChanges(input: {
    accountId: string;
    changes: AnnotationRowChanges;
  }): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    await withQfSyncTransaction(connection, async db => {
      await this.annotations.applyAnnotationChangesInOwnerScope(
        ownerScope,
        input.changes,
        {
          transaction: db,
          removeBookmark: async (verseKey, txn) => {
            await this.removeBookmarkInTransaction(txn, ownerScope, {
              accountId: input.accountId,
              verseKey,
            });
          },
          addBookmark: async (row, txn) => {
            await this.addBookmarkInTransaction(txn, ownerScope, {
              accountId: input.accountId,
              ...row,
            });
          },
        },
      );
    });
  }

  async addNote(input: AddNoteInput): Promise<VerseNote> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    const rewayahId = input.rewayahId ?? DEFAULT_REWAYAH_ID;
    let note: VerseNote | undefined;

    await withQfSyncTransaction(connection, async db => {
      note = await this.annotations.addNoteForOwnerScope(
        ownerScope,
        input.verseKey,
        input.surahNumber,
        input.ayahNumber,
        input.content,
        input.verseKeys,
        rewayahId,
        db,
      );

      await this.enqueueMutation(db, {
        accountId: input.accountId,
        ownerScope,
        resource: 'NOTE',
        mutationType: 'CREATE',
        localId: note.id,
        remoteId: note.remoteId,
        payload: {
          verseKey: input.verseKey,
          surahNumber: input.surahNumber,
          ayahNumber: input.ayahNumber,
          content: input.content,
          verseKeys: input.verseKeys,
          rewayahId,
          clientCreatedAt: note.createdAt,
          clientUpdatedAt: note.updatedAt,
        } satisfies NoteOutboxPayload,
        createdAt: note.updatedAt,
      });
    });

    if (!note) {
      throw new Error('Note was not created');
    }

    return note;
  }

  async updateNote(input: UpdateNoteInput): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);

    await withQfSyncTransaction(connection, async db => {
      const before = await this.getNoteRow(db, ownerScope, input.noteId);
      if (!before) {
        throw new Error(`Note ${input.noteId} was not found`);
      }

      await this.annotations.updateNoteInOwnerScope(
        ownerScope,
        input.noteId,
        input.content,
        db,
      );

      const after = await this.getNoteRow(db, ownerScope, input.noteId);
      if (!after) {
        throw new Error(`Note ${input.noteId} was not found after update`);
      }

      const existingOperation = await this.getLatestNoteOutboxEntry(
        db,
        ownerScope,
        input.noteId,
      );

      if (
        existingOperation &&
        !after.remote_id &&
        existingOperation.mutationType === 'CREATE'
      ) {
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET payload_json = ?, created_at = ?, revision = revision + 1
           WHERE local_operation_id = ?`,
          [
            JSON.stringify({
              verseKey: after.verse_key,
              surahNumber: after.surah_number,
              ayahNumber: after.ayah_number,
              content: after.content,
              verseKeys: parseVerseKeys(after.verse_keys),
              rewayahId: after.rewayah_id ?? undefined,
              clientCreatedAt: after.created_at,
              clientUpdatedAt: after.updated_at,
            } satisfies NoteOutboxPayload),
            after.updated_at,
            existingOperation.localOperationId,
          ],
        );
        await this.refreshNoteBlock(
          db,
          ownerScope,
          existingOperation.localOperationId,
        );
        return;
      }

      if (existingOperation) {
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET mutation_type = ?, remote_id = ?, payload_json = ?,
               base_server_updated_at = ?, created_at = ?,
               revision = revision + 1
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [
            after.remote_id ? 'UPDATE' : 'CREATE',
            after.remote_id,
            JSON.stringify({
              verseKey: after.verse_key,
              surahNumber: after.surah_number,
              ayahNumber: after.ayah_number,
              content: after.content,
              verseKeys: parseVerseKeys(after.verse_keys),
              rewayahId: after.rewayah_id ?? undefined,
              clientCreatedAt: after.created_at,
              clientUpdatedAt: after.updated_at,
            } satisfies NoteOutboxPayload),
            after.server_updated_at,
            after.updated_at,
            ownerScope,
            existingOperation.localOperationId,
          ],
        );
        await this.refreshNoteBlock(
          db,
          ownerScope,
          existingOperation.localOperationId,
        );
        return;
      }

      await this.clearNoteOutbox(db, ownerScope, input.noteId);
      await this.enqueueMutation(db, {
        accountId: input.accountId,
        ownerScope,
        resource: 'NOTE',
        mutationType: after.remote_id ? 'UPDATE' : 'CREATE',
        localId: after.id,
        remoteId: after.remote_id ?? undefined,
        payload: {
          verseKey: after.verse_key,
          surahNumber: after.surah_number,
          ayahNumber: after.ayah_number,
          content: after.content,
          verseKeys: parseVerseKeys(after.verse_keys),
          rewayahId: after.rewayah_id ?? undefined,
          clientCreatedAt: after.created_at,
          clientUpdatedAt: after.updated_at,
        } satisfies NoteOutboxPayload,
        createdAt: after.updated_at,
        baseServerUpdatedAt: after.server_updated_at ?? undefined,
      });
    });
  }

  async deleteNote(input: DeleteNoteInput): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);

    await withQfSyncTransaction(connection, async db => {
      const note = await this.getNoteRow(db, ownerScope, input.noteId);
      if (!note) {
        return;
      }

      const existingOperation = await this.getLatestNoteOutboxEntry(
        db,
        ownerScope,
        input.noteId,
      );

      await this.annotations.deleteNoteByIdInOwnerScope(
        ownerScope,
        input.noteId,
        db,
      );
      const remoteId =
        note.remote_id ?? existingOperation?.remoteId ?? undefined;
      const deletedAt = Date.now();
      const deletePayload = {
        verseKey: note.verse_key,
        surahNumber: note.surah_number,
        ayahNumber: note.ayah_number,
        content: note.content,
        verseKeys: parseVerseKeys(note.verse_keys),
        rewayahId: note.rewayah_id ?? DEFAULT_REWAYAH_ID,
        clientCreatedAt: note.created_at,
        clientUpdatedAt: deletedAt,
      } satisfies NoteOutboxPayload;

      if (
        existingOperation?.mutationType === 'CREATE' &&
        existingOperation.deliveryState === 'PENDING' &&
        !remoteId
      ) {
        await this.clearNoteOutbox(db, ownerScope, input.noteId);
        return;
      }

      if (existingOperation && existingOperation.deliveryState !== 'PENDING') {
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET mutation_type = 'DELETE', remote_id = ?, payload_json = ?,
               base_server_updated_at = ?, created_at = ?, revision = revision + 1
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [
            remoteId ?? null,
            JSON.stringify(deletePayload),
            note.server_updated_at ?? null,
            deletedAt,
            ownerScope,
            existingOperation.localOperationId,
          ],
        );
        return;
      }

      if (!remoteId && !existingOperation) {
        return;
      }

      await this.clearNoteOutbox(db, ownerScope, input.noteId);
      await this.enqueueMutation(db, {
        accountId: input.accountId,
        ownerScope,
        resource: 'NOTE',
        mutationType: 'DELETE',
        localId: note.id,
        remoteId,
        payload: deletePayload,
        createdAt: deletedAt,
        baseServerUpdatedAt: note.server_updated_at ?? undefined,
      });
    });
  }

  async upsertReadingLocation(
    input: UpsertReadingLocationInput,
  ): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    const rewayahId = input.rewayahId ?? DEFAULT_REWAYAH_ID;

    await withQfSyncTransaction(connection, async db => {
      const existing = await this.getLatestReadingLocationRow(db, ownerScope);
      if (existing && input.lastReadAt <= existing.last_read_at) {
        return;
      }

      const rowId = existing?.id ?? generateId();
      const createdAt = existing?.created_at ?? input.lastReadAt;

      if (existing) {
        await db.runAsync(
          `UPDATE qf_reading_locations
           SET surah_number = ?, ayah_number = ?, verse_key = ?, page_number = ?, rewayah_id = ?, last_read_at = ?, updated_at = ?
           WHERE id = ? AND owner_scope = ?`,
          [
            input.surahNumber,
            input.ayahNumber,
            input.verseKey,
            input.pageNumber ?? null,
            rewayahId,
            input.lastReadAt,
            input.lastReadAt,
            rowId,
            ownerScope,
          ],
        );
      } else {
        await db.runAsync(
          `INSERT INTO qf_reading_locations
             (id, owner_scope, remote_id, surah_number, ayah_number, verse_key, page_number, rewayah_id, last_read_at, server_updated_at, created_at, updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [
            rowId,
            ownerScope,
            null,
            input.surahNumber,
            input.ayahNumber,
            input.verseKey,
            input.pageNumber ?? null,
            rewayahId,
            input.lastReadAt,
            null,
            createdAt,
            input.lastReadAt,
          ],
        );
      }

      const latest = await this.getReadingLocationRowById(
        db,
        ownerScope,
        rowId,
      );
      if (!latest) {
        throw new Error('Reading location was not persisted');
      }

      const payload = {
        verseKey: latest.verse_key,
        surahNumber: latest.surah_number,
        ayahNumber: latest.ayah_number,
        pageNumber: latest.page_number ?? undefined,
        rewayahId: latest.rewayah_id ?? undefined,
        clientCreatedAt: latest.created_at,
        clientUpdatedAt: latest.updated_at,
      } satisfies ReadingSessionOutboxPayload;
      const existingOperation = await this.getReadingSessionOutboxEntry(
        db,
        ownerScope,
      );
      if (existingOperation && existingOperation.deliveryState !== 'PENDING') {
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET mutation_type = ?, local_id = ?, remote_id = ?, payload_json = ?,
               base_server_updated_at = ?, created_at = ?, revision = revision + 1
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [
            latest.remote_id ? 'UPDATE' : 'CREATE',
            latest.id,
            latest.remote_id,
            JSON.stringify(payload),
            latest.server_updated_at,
            latest.updated_at,
            ownerScope,
            existingOperation.localOperationId,
          ],
        );
        return;
      }

      await this.clearReadingSessionOutbox(db, ownerScope);
      await this.enqueueMutation(db, {
        accountId: input.accountId,
        ownerScope,
        resource: 'READING_SESSION',
        mutationType: latest.remote_id ? 'UPDATE' : 'CREATE',
        localId: latest.id,
        remoteId: latest.remote_id ?? undefined,
        payload,
        createdAt: latest.updated_at,
        baseServerUpdatedAt: latest.server_updated_at ?? undefined,
      });
    });
  }

  async getReadingLocations(accountId: string): Promise<QfReadingLocation[]> {
    const db = await this.database.getConnection();
    const rows = (await db.getAllAsync(
      `SELECT * FROM qf_reading_locations WHERE owner_scope = ? ORDER BY last_read_at DESC`,
      [ownerScopeFromAccountId(accountId)],
    )) as ReadingLocationRow[];
    return rows.map(toReadingLocation);
  }

  async getLatestReadingLocation(
    accountId: string,
  ): Promise<QfReadingLocation | null> {
    const db = await this.database.getConnection();
    const row = await this.getLatestReadingLocationRow(
      db,
      ownerScopeFromAccountId(accountId),
    );
    return row ? toReadingLocation(row) : null;
  }

  async getOutboxEntries(accountId: string): Promise<QfOutboxEntry[]> {
    const db = await this.database.getConnection();
    const rows = (await atQfSqliteBoundary(() =>
      db.getAllAsync(
        `SELECT * FROM qf_sync_outbox WHERE owner_scope = ? ORDER BY created_at, local_operation_id`,
        [ownerScopeFromAccountId(accountId)],
      ),
    )) as OutboxRow[];
    return rows.map(toOutboxEntry);
  }

  async getStoredHead(accountId: string): Promise<number> {
    const db = await this.database.getConnection();
    const row = (await atQfSqliteBoundary(() =>
      db.getFirstAsync(
        `SELECT last_mutation_at FROM qf_sync_state WHERE owner_scope = ?`,
        [ownerScopeFromAccountId(accountId)],
      ),
    )) as SyncStateRow | null;
    if (!row?.last_mutation_at) return 0;
    const head = Number(row.last_mutation_at);
    return Number.isSafeInteger(head) && head >= 0 ? head : 0;
  }

  async getSyncStatus(accountId: string): Promise<QfSyncPersistedStatus> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(accountId);
    let status!: QfSyncPersistedStatus;
    await withQfSyncTransaction(connection, async db => {
      // Old writers can change bytes or reuse IDs without maintaining markers.
      await this.refreshPendingBlocks(db, ownerScope);
      const [state, pending, conflicts, blocks] = await Promise.all([
        db.getFirstAsync(
          `SELECT last_mutation_at, last_successful_sync_at
         FROM qf_sync_state WHERE owner_scope = ?`,
          [ownerScope],
        ),
        db.getFirstAsync(
          `SELECT COUNT(*) AS count,
                MIN(CASE WHEN delivery_state = 'PENDING' AND NOT EXISTS
                         (SELECT 1 FROM qf_sync_payload_blocks AS block
                          WHERE block.owner_scope = qf_sync_outbox.owner_scope
                            AND block.local_operation_id = qf_sync_outbox.local_operation_id)
                         THEN COALESCE(next_attempt_at, 0) END)
                  AS next_pending_attempt_at
         FROM qf_sync_outbox WHERE owner_scope = ?`,
          [ownerScope],
        ),
        db.getFirstAsync(
          `SELECT COUNT(*) AS count FROM qf_note_conflicts
         WHERE owner_scope = ? AND resolved_at IS NULL`,
          [ownerScope],
        ),
        db.getAllAsync(
          'SELECT reason, COUNT(*) AS count FROM qf_sync_payload_blocks WHERE owner_scope = ? GROUP BY reason',
          [ownerScope],
        ),
      ]);
      status = {
        blockedPayloadCounts: Object.fromEntries(
          (blocks as Array<{reason: string; count: number}>).map(block => [
            block.reason,
            block.count,
          ]),
        ),
        lastSuccessfulSyncAt:
          (state as SyncStatusRow | null)?.last_successful_sync_at ?? null,
        pendingCount: (pending as PendingStatusRow | null)?.count ?? 0,
        conflictCount: (conflicts as {count: number} | null)?.count ?? 0,
        nextPendingAttemptAt:
          (pending as PendingStatusRow | null)?.next_pending_attempt_at ?? null,
      };
    });
    return status;
  }

  async markOperationInFlight(
    input: MarkOperationInFlightInput,
  ): Promise<QfOutboxEntry> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    let marked: OutboxRow | null = null;

    await withQfSyncTransaction(connection, async db => {
      const row = (await db.getFirstAsync(
        `SELECT * FROM qf_sync_outbox
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [ownerScope, input.localOperationId],
      )) as OutboxRow | null;
      if (!row) {
        throw new Error(
          `Outbox operation ${input.localOperationId} was not found`,
        );
      }
      if (row.delivery_state !== 'PENDING') {
        throw new Error(
          `Outbox operation ${input.localOperationId} is ${row.delivery_state}`,
        );
      }

      await db.runAsync(
        `UPDATE qf_sync_outbox
         SET delivery_state = 'IN_FLIGHT',
             in_flight_revision = revision,
             in_flight_mutation_type = mutation_type,
             in_flight_payload_json = payload_json,
             in_flight_started_at = ?
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [input.startedAt, ownerScope, input.localOperationId],
      );
      marked = (await db.getFirstAsync(
        `SELECT * FROM qf_sync_outbox
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [ownerScope, input.localOperationId],
      )) as OutboxRow | null;
    });

    if (!marked) {
      throw new Error(
        `Outbox operation ${input.localOperationId} was not marked`,
      );
    }
    return toOutboxEntry(marked);
  }

  async reservePushBatch(
    input: ReservePushBatchInput,
  ): Promise<QfOutboxEntry[]> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    const reserved: QfOutboxEntry[] = [];
    await withSyncWrite(connection, input.isCurrent, async db => {
      await this.refreshPendingBlocks(db, ownerScope);
      const candidates = (await db.getAllAsync(
        `SELECT * FROM qf_sync_outbox
         WHERE owner_scope = ? AND delivery_state = 'PENDING'
           AND NOT EXISTS (SELECT 1 FROM qf_sync_payload_blocks AS block
             WHERE block.owner_scope = qf_sync_outbox.owner_scope
               AND block.local_operation_id = qf_sync_outbox.local_operation_id)
           AND (next_attempt_at IS NULL OR next_attempt_at <= ?)
         ORDER BY created_at, local_operation_id LIMIT ?`,
        [ownerScope, input.dueAt, input.limit],
      )) as OutboxRow[];
      for (const candidate of isolateFavoritesRemoval(candidates)) {
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET delivery_state = 'IN_FLIGHT',
               in_flight_revision = revision,
               in_flight_mutation_type = mutation_type,
               in_flight_payload_json = payload_json,
               in_flight_started_at = ?
           WHERE owner_scope = ? AND local_operation_id = ?
             AND delivery_state = 'PENDING'`,
          [input.startedAt, ownerScope, candidate.local_operation_id],
        );
        const marked = (await db.getFirstAsync(
          `SELECT * FROM qf_sync_outbox
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [ownerScope, candidate.local_operation_id],
        )) as OutboxRow | null;
        if (
          !marked ||
          marked.delivery_state !== 'IN_FLIGHT' ||
          marked.in_flight_revision !== candidate.revision
        ) {
          throw new Error('Outbox batch reservation changed concurrently');
        }
        reserved.push(toOutboxEntry(marked));
      }
    });
    return reserved;
  }

  async acknowledgeOperation(input: AcknowledgeOperationInput): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);

    await withQfSyncTransaction(connection, async db => {
      const row = (await db.getFirstAsync(
        `SELECT * FROM qf_sync_outbox WHERE owner_scope = ? AND local_operation_id = ?`,
        [ownerScope, input.localOperationId],
      )) as OutboxRow | null;
      if (!row) {
        throw new Error(
          `Outbox operation ${input.localOperationId} was not found`,
        );
      }
      await this.acknowledgeOperationInTransaction(db, ownerScope, row, input);
    });
  }

  async commitPushSuccess(input: CommitPushSuccessInput): Promise<boolean> {
    if (input.sent.length !== input.result.mutations.length) {
      throw new Error('Push response does not correlate to the sent batch');
    }
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    let committed = false;

    await withSyncWrite(connection, input.isCurrent, async db => {
      const state = (await db.getFirstAsync(
        `SELECT last_mutation_at FROM qf_sync_state WHERE owner_scope = ?`,
        [ownerScope],
      )) as SyncStateRow | null;
      const currentHead = state?.last_mutation_at
        ? Number(state.last_mutation_at)
        : 0;
      if (currentHead !== input.expectedHead) return;

      for (const [index, sent] of input.sent.entries()) {
        const mutation = favoritesRemovalReceipt(
          sent,
          input.result.mutations[index],
        );
        if (
          sent.inFlightMutationType === null ||
          mutation.resource !== sent.resource ||
          mutation.type !== sent.inFlightMutationType ||
          (mutation.type !== 'CREATE' &&
            (!sent.remoteId || mutation.resourceId !== sent.remoteId))
        ) {
          throw new Error('Push response mutation does not match sent intent');
        }
        const row = (await db.getFirstAsync(
          `SELECT * FROM qf_sync_outbox
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [ownerScope, sent.localOperationId],
        )) as OutboxRow | null;
        if (
          !row ||
          row.delivery_state !== 'IN_FLIGHT' ||
          row.in_flight_revision !== sent.inFlightRevision ||
          row.in_flight_mutation_type !== sent.inFlightMutationType ||
          row.in_flight_payload_json !== sent.inFlightPayloadJson ||
          !mutation.resourceId
        ) {
          throw new Error('Push acknowledgement has no durable sent evidence');
        }
        await this.applyReturnedMutationInTransaction(
          db,
          ownerScope,
          row,
          mutation,
        );
        await this.acknowledgeOperationInTransaction(db, ownerScope, row, {
          accountId: input.accountId,
          localOperationId: sent.localOperationId,
          resourceId: mutation.resourceId,
          serverCreatedAt:
            mutation.type === 'CREATE' ? mutation.timestamp : undefined,
          serverUpdatedAt: mutation.timestamp,
        });
      }

      await db.runAsync(
        `INSERT INTO qf_sync_state
           (owner_scope, last_mutation_at, last_successful_sync_at, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(owner_scope) DO UPDATE SET
           last_mutation_at = excluded.last_mutation_at,
           last_successful_sync_at = excluded.last_successful_sync_at,
           updated_at = excluded.updated_at`,
        [
          ownerScope,
          String(input.result.lastMutationAt),
          input.syncedAt,
          input.syncedAt,
          input.syncedAt,
        ],
      );
      committed = true;
    });
    return committed;
  }

  /**
   * A Favorites removal QF rejected as not found: the bookmark already left
   * Favorites (or QF) elsewhere, so the intent holds. The local row is gone;
   * drop the sent operation without touching the stored head.
   */
  async settleMissingFavoritesRemoval(
    input: QfSyncWriteScope & {localOperationId: string},
  ): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    await withSyncWrite(connection, input.isCurrent, async db => {
      const row = (await db.getFirstAsync(
        `SELECT * FROM qf_sync_outbox
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [ownerScope, input.localOperationId],
      )) as OutboxRow | null;
      if (
        !row ||
        row.delivery_state !== 'IN_FLIGHT' ||
        row.resource !== 'BOOKMARK' ||
        row.in_flight_mutation_type !== 'DELETE'
      ) {
        return;
      }
      const currentStillEqualsSent =
        row.revision === row.in_flight_revision &&
        row.mutation_type === row.in_flight_mutation_type &&
        row.payload_json === row.in_flight_payload_json;
      if (currentStillEqualsSent) {
        await db.runAsync(
          `DELETE FROM qf_sync_outbox
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [ownerScope, input.localOperationId],
        );
        return;
      }
      // A newer revision (e.g. the verse was bookmarked again) still needs
      // delivery.
      await db.runAsync(
        `UPDATE qf_sync_outbox
         SET delivery_state = 'PENDING', in_flight_revision = NULL,
             in_flight_mutation_type = NULL, in_flight_payload_json = NULL,
             in_flight_started_at = NULL
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [ownerScope, input.localOperationId],
      );
    });
  }

  /**
   * Explicit sign-out: delete everything this account left on the device, as
   * Quran.com web does, so a shared device keeps no copy. The next sign-in
   * pulls it again from QF (the stored head is deleted too). Guest rows and
   * the guest-import ledger (decisions and counts only) are kept. Highlights
   * are kept too: QF does not sync them, so this device holds the only copy
   * until they sync through QF App State.
   */
  /** This account's highlights and last synced documents, per surah. */
  async getHighlightSyncSnapshot(
    accountId: string,
  ): Promise<QfHighlightSyncSnapshot> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(accountId);
    return atQfSqliteBoundary(async () => {
      const local = await readLocalHighlights(connection, ownerScope);
      const rows = await connection.getAllAsync<HighlightSyncRow>(
        `SELECT surah_number, etag, entries_json FROM qf_highlight_sync
         WHERE owner_scope = ?`,
        [ownerScope],
      );
      const synced = new Map<number, QfSyncedHighlights>();
      for (const row of rows) {
        const entries = parseSyncedEntries(row.entries_json);
        if (entries) {
          synced.set(row.surah_number, {etag: row.etag, entries});
        }
      }
      return {local, synced};
    });
  }

  /**
   * Replaces one surah's highlights with a merged set, unless they changed
   * since `expected` was read; then nothing is written and false returned so
   * the next sync merges the newer edit.
   */
  async applySyncedHighlights(input: {
    accountId: string;
    surahNumber: number;
    expected: QfHighlightEntries;
    next: QfHighlightEntries;
  }): Promise<boolean> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    let applied = false;
    await withQfSyncTransaction(connection, async db => {
      const current =
        (await readLocalHighlights(db, ownerScope, input.surahNumber)).get(
          input.surahNumber,
        ) ?? {};
      if (!sameHighlights(current, input.expected)) return;
      for (const part of Object.keys(current)) {
        if (input.next[part]) continue;
        await db.runAsync(
          `DELETE FROM highlights WHERE owner_scope = ? AND verse_key = ?`,
          [ownerScope, verseKeyOf(input.surahNumber, part)],
        );
      }
      for (const [part, entry] of Object.entries(input.next)) {
        const existing = current[part];
        if (
          existing?.color === entry.color &&
          existing.rewayahId === entry.rewayahId
        ) {
          continue;
        }
        await db.runAsync(
          `INSERT INTO highlights (id, owner_scope, verse_key, surah_number, ayah_number, color, created_at, rewayah_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)
           ON CONFLICT(owner_scope, verse_key) DO UPDATE SET color = excluded.color, rewayah_id = excluded.rewayah_id`,
          [
            generateId(),
            ownerScope,
            verseKeyOf(input.surahNumber, part),
            input.surahNumber,
            ayahNumberOf(part),
            entry.color,
            Date.now(),
            entry.rewayahId,
          ],
        );
      }
      applied = true;
    });
    return applied;
  }

  /** Records the document QF now holds for a surah; null forgets it. */
  async saveSyncedHighlights(input: {
    accountId: string;
    surahNumber: number;
    synced: QfSyncedHighlights | null;
  }): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    await withQfSyncTransaction(connection, async db => {
      if (!input.synced) {
        await db.runAsync(
          `DELETE FROM qf_highlight_sync WHERE owner_scope = ? AND surah_number = ?`,
          [ownerScope, input.surahNumber],
        );
        return;
      }
      await db.runAsync(
        `INSERT INTO qf_highlight_sync (owner_scope, surah_number, etag, entries_json)
         VALUES (?, ?, ?, ?)
         ON CONFLICT(owner_scope, surah_number) DO UPDATE SET
           etag = excluded.etag, entries_json = excluded.entries_json`,
        [
          ownerScope,
          input.surahNumber,
          input.synced.etag,
          JSON.stringify(encodeHighlightDocument(input.synced.entries)),
        ],
      );
    });
  }

  async purgeAccountData(accountId: string): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(accountId);
    await withQfSyncTransaction(connection, async db => {
      // Only highlights exactly as last synced have a copy on Quran.com.
      // The rest (App State off, offline, rejected, unsynced edits) stay on
      // the device, scoped to the account, and merge back on sign-in.
      const local = await readLocalHighlights(db, ownerScope);
      const synced = await db.getAllAsync<HighlightSyncRow>(
        `SELECT surah_number, etag, entries_json FROM qf_highlight_sync
         WHERE owner_scope = ?`,
        [ownerScope],
      );
      for (const row of synced) {
        const entries = parseSyncedEntries(row.entries_json);
        const current = local.get(row.surah_number) ?? {};
        if (!entries || !sameHighlights(current, entries)) continue;
        for (const part of Object.keys(entries)) {
          await db.runAsync(
            `DELETE FROM highlights WHERE owner_scope = ? AND verse_key = ?`,
            [ownerScope, verseKeyOf(row.surah_number, part)],
          );
        }
      }
      for (const table of [
        'bookmarks',
        'notes',
        'qf_reading_locations',
        'qf_sync_outbox',
        'qf_sync_payload_blocks',
        'qf_note_conflicts',
        'qf_sync_state',
        'qf_highlight_sync',
      ]) {
        await db.runAsync(`DELETE FROM ${table} WHERE owner_scope = ?`, [
          ownerScope,
        ]);
      }
    });
  }

  async releaseInFlightOperations(
    input: ReleaseInFlightOperationsInput,
  ): Promise<void> {
    if (input.localOperationIds.length === 0) return;
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    await withSyncWrite(connection, input.isCurrent, async db => {
      for (const localOperationId of input.localOperationIds) {
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET delivery_state = 'PENDING', attempts = attempts + 1,
               next_attempt_at = ?, in_flight_revision = NULL,
               in_flight_mutation_type = NULL, in_flight_payload_json = NULL,
               in_flight_started_at = NULL
           WHERE owner_scope = ? AND local_operation_id = ?
             AND delivery_state = 'IN_FLIGHT'`,
          [input.retryAt, ownerScope, localOperationId],
        );
      }
    });
  }

  async reconcileUncertainOperations(
    input: ReconcileUncertainOperationsInput,
  ): Promise<{acknowledged: number; ambiguous: number}> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    let acknowledged = 0;
    let ambiguous = 0;

    await withSyncWrite(connection, input.isCurrent, async db => {
      const rows = (await db.getAllAsync(
        `SELECT * FROM qf_sync_outbox
         WHERE owner_scope = ? AND delivery_state IN ('IN_FLIGHT', 'AMBIGUOUS')
         ORDER BY created_at, local_operation_id`,
        [ownerScope],
      )) as OutboxRow[];
      for (const row of rows) {
        if (
          row.in_flight_revision === null ||
          row.in_flight_mutation_type === null ||
          row.in_flight_payload_json === null
        ) {
          ambiguous += 1;
          continue;
        }
        if (
          row.resource === 'READING_SESSION' &&
          row.in_flight_mutation_type === 'UPDATE' &&
          row.local_id &&
          row.remote_id
        ) {
          const reading = await this.getReadingLocationRowById(
            db,
            ownerScope,
            row.local_id,
          );
          const payload = JSON.parse(
            row.payload_json,
          ) as ReadingSessionOutboxPayload;
          if (
            reading?.remote_id === row.remote_id &&
            reading.server_updated_at !== null &&
            row.base_server_updated_at !== null &&
            reading.server_updated_at > row.base_server_updated_at &&
            Number.isFinite(payload.clientUpdatedAt) &&
            reading.last_read_at >= payload.clientUpdatedAt
          ) {
            // Stable-pull evidence for this exact remote identity supersedes
            // even a revised UPDATE. Do not infer that the sent bytes landed;
            // the newer server position satisfies/wins over current intent.
            await db.runAsync(
              `DELETE FROM qf_sync_outbox WHERE owner_scope = ? AND local_operation_id = ?`,
              [ownerScope, row.local_operation_id],
            );
            continue;
          }
        }
        const remote = await this.findReconciledRemote(db, ownerScope, row);
        if (remote?.remote_id) {
          await this.acknowledgeOperationInTransaction(db, ownerScope, row, {
            accountId: input.accountId,
            localOperationId: row.local_operation_id,
            resourceId: remote.remote_id,
            serverCreatedAt: remote.server_created_at ?? undefined,
            serverUpdatedAt: remote.server_updated_at ?? undefined,
          });
          acknowledged += 1;
          continue;
        }
        if (
          row.resource === 'NOTE' &&
          row.in_flight_mutation_type === 'CREATE'
        ) {
          await db.runAsync(
            `UPDATE qf_sync_outbox SET delivery_state = 'AMBIGUOUS'
             WHERE owner_scope = ? AND local_operation_id = ?`,
            [ownerScope, row.local_operation_id],
          );
          ambiguous += 1;
          continue;
        }
        await db.runAsync(
          `UPDATE qf_sync_outbox
           SET delivery_state = 'PENDING', attempts = attempts + 1,
               next_attempt_at = ?, in_flight_revision = NULL,
               in_flight_mutation_type = NULL, in_flight_payload_json = NULL,
               in_flight_started_at = NULL
           WHERE owner_scope = ? AND local_operation_id = ?`,
          [input.reconciledAt, ownerScope, row.local_operation_id],
        );
      }
    });
    return {acknowledged, ambiguous};
  }

  async rebasePendingOperations(
    input: RebasePendingOperationsInput,
  ): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);
    await withSyncWrite(connection, input.isCurrent, async db => {
      await this.refreshPendingBlocks(db, ownerScope);
      const rows = (await db.getAllAsync(
        `SELECT * FROM qf_sync_outbox
         WHERE owner_scope = ? AND delivery_state = 'PENDING'
           AND NOT EXISTS (SELECT 1 FROM qf_sync_payload_blocks AS block
             WHERE block.owner_scope = qf_sync_outbox.owner_scope
               AND block.local_operation_id = qf_sync_outbox.local_operation_id)
         ORDER BY created_at, local_operation_id`,
        [ownerScope],
      )) as OutboxRow[];
      for (const row of rows) {
        if (row.resource === 'BOOKMARK') {
          const payload = JSON.parse(row.payload_json) as BookmarkOutboxPayload;
          const bookmark = (await db.getFirstAsync(
            `SELECT * FROM bookmarks WHERE owner_scope = ? AND verse_key = ?`,
            [ownerScope, payload.verseKey],
          )) as BookmarkRow | null;
          if (row.mutation_type === 'DELETE') {
            if (bookmark?.remote_id) {
              await db.runAsync(
                `UPDATE qf_sync_outbox
                 SET remote_id = ?, base_server_updated_at = ?,
                     next_attempt_at = ?
                 WHERE owner_scope = ? AND local_operation_id = ?`,
                [
                  bookmark.remote_id,
                  bookmark.server_updated_at,
                  input.rebasedAt,
                  ownerScope,
                  row.local_operation_id,
                ],
              );
            }
          } else if (bookmark?.remote_id) {
            await db.runAsync(
              `DELETE FROM qf_sync_outbox
               WHERE owner_scope = ? AND local_operation_id = ?`,
              [ownerScope, row.local_operation_id],
            );
          }
          continue;
        }

        if (row.resource === 'NOTE') {
          const payload = JSON.parse(row.payload_json) as NoteOutboxPayload;
          const verseKeys = (
            payload.verseKeys?.length ? payload.verseKeys : [payload.verseKey]
          ).join(',');
          const note = row.local_id
            ? ((await db.getFirstAsync(
                `SELECT * FROM notes WHERE owner_scope = ? AND id = ?`,
                [ownerScope, row.local_id],
              )) as NoteRow | null)
            : null;
          if (row.mutation_type === 'CREATE') {
            const matches = (await db.getAllAsync(
              `SELECT * FROM notes
               WHERE owner_scope = ? AND remote_id IS NOT NULL AND id <> ?
                 AND verse_key = ? AND content = ? AND created_at = ?
                 AND COALESCE(verse_keys, '') = ?`,
              [
                ownerScope,
                row.local_id ?? '',
                payload.verseKey,
                payload.content,
                payload.clientCreatedAt,
                verseKeys,
              ],
            )) as NoteRow[];
            if (matches.length === 1 && note) {
              await db.runAsync(
                `UPDATE notes
                 SET remote_id = ?, server_created_at = ?, server_updated_at = ?
                 WHERE owner_scope = ? AND id = ?`,
                [
                  matches[0].remote_id,
                  matches[0].server_created_at,
                  matches[0].server_updated_at,
                  ownerScope,
                  note.id,
                ],
              );
              await db.runAsync(
                `DELETE FROM notes WHERE owner_scope = ? AND id = ?`,
                [ownerScope, matches[0].id],
              );
              await db.runAsync(
                `DELETE FROM qf_sync_outbox
                 WHERE owner_scope = ? AND local_operation_id = ?`,
                [ownerScope, row.local_operation_id],
              );
            }
            continue;
          }
          if (row.mutation_type === 'UPDATE' && note?.remote_id) {
            const remoteMatchesIntent =
              note.content === payload.content &&
              (note.verse_keys ?? note.verse_key) === verseKeys &&
              note.server_updated_at !== null &&
              (row.base_server_updated_at === null ||
                note.server_updated_at > row.base_server_updated_at);
            if (remoteMatchesIntent) {
              await db.runAsync(
                `DELETE FROM qf_sync_outbox
                 WHERE owner_scope = ? AND local_operation_id = ?`,
                [ownerScope, row.local_operation_id],
              );
            } else {
              await db.runAsync(
                `UPDATE qf_sync_outbox
                 SET remote_id = ?, base_server_updated_at = ?, next_attempt_at = ?
                 WHERE owner_scope = ? AND local_operation_id = ?`,
                [
                  note.remote_id,
                  note.server_updated_at,
                  input.rebasedAt,
                  ownerScope,
                  row.local_operation_id,
                ],
              );
            }
          }
          continue;
        }

        if (row.resource === 'READING_SESSION') {
          const payload = JSON.parse(
            row.payload_json,
          ) as ReadingSessionOutboxPayload;
          const reading = await this.getLatestReadingLocationRow(
            db,
            ownerScope,
          );
          if (!reading?.remote_id) continue;
          const remoteMatchesIntent =
            reading.verse_key === payload.verseKey &&
            reading.surah_number === payload.surahNumber &&
            reading.ayah_number === payload.ayahNumber &&
            reading.server_updated_at !== null &&
            (row.base_server_updated_at === null ||
              reading.server_updated_at > row.base_server_updated_at);
          if (remoteMatchesIntent) {
            await db.runAsync(
              `DELETE FROM qf_sync_outbox
               WHERE owner_scope = ? AND local_operation_id = ?`,
              [ownerScope, row.local_operation_id],
            );
          } else {
            await db.runAsync(
              `UPDATE qf_sync_outbox
               SET mutation_type = 'UPDATE', remote_id = ?,
                   base_server_updated_at = ?, next_attempt_at = ?
               WHERE owner_scope = ? AND local_operation_id = ?`,
              [
                reading.remote_id,
                reading.server_updated_at,
                input.rebasedAt,
                ownerScope,
                row.local_operation_id,
              ],
            );
          }
        }
      }
    });
  }

  async applyRemoteNote(input: ApplyRemoteNoteInput): Promise<void> {
    const connection = await this.database.getConnection();
    const ownerScope = ownerScopeFromAccountId(input.accountId);

    await withQfSyncTransaction(connection, async db => {
      const canonical = await this.getNoteRowByRemoteId(
        db,
        ownerScope,
        input.remoteId,
      );

      if (!canonical) {
        await db.runAsync(
          `INSERT INTO notes
             (id, owner_scope, verse_key, surah_number, ayah_number, content, verse_keys, created_at, updated_at, rewayah_id, remote_id, server_created_at, server_updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [
            generateId(),
            ownerScope,
            input.verseKey,
            input.surahNumber,
            input.ayahNumber,
            input.content,
            input.verseKeys?.join(',') ?? null,
            input.serverCreatedAt ?? input.serverUpdatedAt,
            input.serverUpdatedAt,
            DEFAULT_REWAYAH_ID,
            input.remoteId,
            input.serverCreatedAt ?? null,
            input.serverUpdatedAt,
          ],
        );
        return;
      }

      if (
        canonical.server_updated_at !== null &&
        input.serverUpdatedAt <= canonical.server_updated_at
      ) {
        return;
      }

      const pending = await this.getLatestNoteOutboxEntry(
        db,
        ownerScope,
        canonical.id,
      );
      const pendingPayload =
        pending?.resource === 'NOTE'
          ? (JSON.parse(pending.payloadJson) as NoteOutboxPayload)
          : null;
      const pendingBaseServerUpdatedAt =
        pending?.baseServerUpdatedAt ?? canonical.server_updated_at;

      if (
        pendingPayload &&
        pendingBaseServerUpdatedAt !== null &&
        input.serverUpdatedAt <= pendingBaseServerUpdatedAt
      ) {
        return;
      }

      await db.runAsync(
        `UPDATE notes
         SET verse_key = ?, surah_number = ?, ayah_number = ?, content = ?, verse_keys = ?, remote_id = ?, server_created_at = ?, server_updated_at = ?, updated_at = ?
         WHERE owner_scope = ? AND id = ?`,
        [
          input.verseKey,
          input.surahNumber,
          input.ayahNumber,
          input.content,
          input.verseKeys?.join(',') ?? null,
          input.remoteId,
          input.serverCreatedAt ?? canonical.server_created_at,
          input.serverUpdatedAt,
          input.serverUpdatedAt,
          ownerScope,
          canonical.id,
        ],
      );

      if (!pending || !pendingPayload) {
        return;
      }

      const conflictCopy = await this.annotations.addNoteForOwnerScope(
        ownerScope,
        pendingPayload.verseKey,
        pendingPayload.surahNumber,
        pendingPayload.ayahNumber,
        pendingPayload.content,
        pendingPayload.verseKeys,
        pendingPayload.rewayahId,
        db,
      );

      await this.clearNoteOutbox(db, ownerScope, canonical.id);
      await this.enqueueMutation(db, {
        accountId: input.accountId,
        ownerScope,
        resource: 'NOTE',
        mutationType: 'CREATE',
        localId: conflictCopy.id,
        remoteId: undefined,
        payload: {
          verseKey: conflictCopy.verseKey,
          surahNumber: conflictCopy.surahNumber,
          ayahNumber: conflictCopy.ayahNumber,
          content: conflictCopy.content,
          verseKeys: conflictCopy.verseKeys,
          rewayahId: conflictCopy.rewayahId,
          clientCreatedAt: conflictCopy.createdAt,
          clientUpdatedAt: conflictCopy.updatedAt,
        } satisfies NoteOutboxPayload,
        createdAt: conflictCopy.updatedAt,
      });

      await db.runAsync(
        `INSERT INTO qf_note_conflicts
           (id, owner_scope, note_id, local_content, remote_content, remote_id, base_server_updated_at, created_at, resolved_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          generateId(),
          ownerScope,
          canonical.id,
          pendingPayload.content,
          input.content,
          input.remoteId,
          pendingBaseServerUpdatedAt,
          Date.now(),
          Date.now(), // Transaction preserves both versions and queued copy.
        ],
      );
    });
  }

  private async acknowledgeOperationInTransaction(
    db: SyncDatabaseConnection,
    ownerScope: `qf:${string}`,
    row: OutboxRow,
    input: AcknowledgeOperationInput,
  ): Promise<void> {
    if (
      row.delivery_state !== 'IN_FLIGHT' &&
      row.delivery_state !== 'AMBIGUOUS'
    ) {
      throw new Error(
        `Outbox operation ${input.localOperationId} has no durable in-flight revision`,
      );
    }
    if (
      row.in_flight_revision === null ||
      row.in_flight_mutation_type === null ||
      row.in_flight_payload_json === null
    ) {
      throw new Error(
        `Outbox operation ${input.localOperationId} has no durable in-flight revision`,
      );
    }

    if (row.in_flight_mutation_type !== 'DELETE' && row.local_id) {
      if (row.resource === 'BOOKMARK') {
        await db.runAsync(
          `UPDATE bookmarks
           SET remote_id = ?, server_created_at = ?, server_updated_at = ?
           WHERE owner_scope = ? AND id = ?`,
          [
            input.resourceId,
            input.serverCreatedAt ?? null,
            input.serverUpdatedAt ?? null,
            ownerScope,
            row.local_id,
          ],
        );
      } else if (row.resource === 'NOTE') {
        await db.runAsync(
          `UPDATE notes
           SET remote_id = ?,
               server_created_at = COALESCE(?, server_created_at),
               server_updated_at = ?
           WHERE owner_scope = ? AND id = ?`,
          [
            input.resourceId,
            input.serverCreatedAt ?? null,
            input.serverUpdatedAt ?? null,
            ownerScope,
            row.local_id,
          ],
        );
      } else {
        await db.runAsync(
          `UPDATE qf_reading_locations
           SET remote_id = ?, server_updated_at = ?
           WHERE owner_scope = ? AND id = ?`,
          [
            input.resourceId,
            input.serverUpdatedAt ?? null,
            ownerScope,
            row.local_id,
          ],
        );
      }
    }

    const currentRevisionWasAcknowledged =
      row.revision === row.in_flight_revision &&
      row.mutation_type === row.in_flight_mutation_type &&
      row.payload_json === row.in_flight_payload_json;
    const bookmarkCreateStillPresent =
      row.resource === 'BOOKMARK' &&
      row.in_flight_mutation_type === 'CREATE' &&
      row.mutation_type === 'CREATE';
    if (currentRevisionWasAcknowledged || bookmarkCreateStillPresent) {
      await db.runAsync(
        `DELETE FROM qf_sync_outbox
         WHERE owner_scope = ? AND local_operation_id = ?`,
        [ownerScope, input.localOperationId],
      );
      return;
    }

    const nextMutationType =
      (row.resource === 'NOTE' || row.resource === 'READING_SESSION') &&
      row.in_flight_mutation_type === 'CREATE' &&
      row.mutation_type === 'CREATE'
        ? 'UPDATE'
        : row.mutation_type;
    const nextRemoteId =
      row.in_flight_mutation_type === 'DELETE' && row.mutation_type === 'CREATE'
        ? null
        : input.resourceId;
    await db.runAsync(
      `UPDATE qf_sync_outbox
       SET mutation_type = ?, remote_id = ?, base_server_updated_at = ?,
           delivery_state = 'PENDING', in_flight_revision = NULL,
           in_flight_mutation_type = NULL, in_flight_payload_json = NULL,
           in_flight_started_at = NULL
       WHERE owner_scope = ? AND local_operation_id = ?`,
      [
        nextMutationType,
        nextRemoteId,
        input.serverUpdatedAt ?? null,
        ownerScope,
        input.localOperationId,
      ],
    );
  }

  private async applyReturnedMutationInTransaction(
    db: SyncDatabaseConnection,
    ownerScope: `qf:${string}`,
    row: OutboxRow,
    mutation: BayaanSyncMutation,
  ): Promise<void> {
    const currentStillEqualsSent =
      row.revision === row.in_flight_revision &&
      row.mutation_type === row.in_flight_mutation_type &&
      row.payload_json === row.in_flight_payload_json;
    if (!currentStillEqualsSent) {
      return;
    }
    if (mutation.type === 'DELETE') {
      if (mutation.resource === 'BOOKMARK') {
        await db.runAsync(
          `DELETE FROM bookmarks
           WHERE owner_scope = ? AND (id = ? OR remote_id = ?)`,
          [ownerScope, row.local_id, mutation.resourceId],
        );
      } else if (mutation.resource === 'NOTE') {
        await db.runAsync(
          `DELETE FROM notes
           WHERE owner_scope = ? AND (id = ? OR remote_id = ?)`,
          [ownerScope, row.local_id, mutation.resourceId],
        );
      } else {
        await db.runAsync(
          `DELETE FROM qf_reading_locations
           WHERE owner_scope = ? AND (id = ? OR remote_id = ?)`,
          [ownerScope, row.local_id, mutation.resourceId],
        );
      }
      return;
    }
    if (!row.local_id) return;
    const data = mutation.data;
    if (!data) throw new Error('Returned mutation data is required');
    if (mutation.resource === 'BOOKMARK') {
      if (
        !Number.isSafeInteger(data.key) ||
        !Number.isSafeInteger(data.verseNumber)
      ) {
        throw new Error('Invalid returned bookmark');
      }
      const surah = data.key as number;
      const ayah = data.verseNumber as number;
      if (
        surah < 1 ||
        ayah < 1 ||
        ayah > (RETURNED_SURAH_COUNTS.get(surah) ?? 0)
      ) {
        throw new Error('Invalid returned bookmark');
      }
      const local = await db.getFirstAsync<{verse_key: string}>(
        `SELECT verse_key FROM bookmarks WHERE owner_scope = ? AND id = ?`,
        [ownerScope, row.local_id],
      );
      const [verseKey] = keptVerseKeys(local ? [local.verse_key] : [], [
        `${surah}:${ayah}`,
      ]);
      await db.runAsync(
        `UPDATE bookmarks
         SET verse_key = ?, surah_number = ?, ayah_number = ?
         WHERE owner_scope = ? AND id = ?`,
        [verseKey, surah, ayah, ownerScope, row.local_id],
      );
      return;
    }
    if (mutation.resource === 'NOTE') {
      if (typeof data.body !== 'string' || data.saveToQR !== false) {
        throw new Error('Invalid returned private note');
      }
      const local = await db.getFirstAsync<{
        verse_key: string;
        verse_keys: string | null;
      }>(
        `SELECT verse_key, verse_keys FROM notes WHERE owner_scope = ? AND id = ?`,
        [ownerScope, row.local_id],
      );
      const verseKeys = keptVerseKeys(
        local ? (local.verse_keys ?? local.verse_key).split(',') : [],
        expandReturnedRanges(data.ranges),
      );
      const [surah, ayah] = hafsVerseKeyOf(verseKeys[0]).split(':').map(Number);
      await db.runAsync(
        `UPDATE notes
         SET verse_key = ?, surah_number = ?, ayah_number = ?, content = ?,
             verse_keys = ?, updated_at = ?
         WHERE owner_scope = ? AND id = ?`,
        [
          verseKeys[0],
          surah,
          ayah,
          data.body,
          verseKeys.join(','),
          mutation.timestamp,
          ownerScope,
          row.local_id,
        ],
      );
      return;
    }
    if (
      !Number.isSafeInteger(data.chapterNumber) ||
      !Number.isSafeInteger(data.verseNumber)
    ) {
      throw new Error('Invalid returned reading session');
    }
    const surah = data.chapterNumber as number;
    const ayah = data.verseNumber as number;
    if (
      surah < 1 ||
      ayah < 1 ||
      ayah > (RETURNED_SURAH_COUNTS.get(surah) ?? 0)
    ) {
      throw new Error('Invalid returned reading session');
    }
    await db.runAsync(
      `UPDATE qf_reading_locations
       SET surah_number = ?, ayah_number = ?, verse_key = ?,
           last_read_at = ?, updated_at = ?
       WHERE owner_scope = ? AND id = ?`,
      [
        surah,
        ayah,
        `${surah}:${ayah}`,
        returnedClientDate(data.clientUpdatedAt, mutation.timestamp),
        mutation.timestamp,
        ownerScope,
        row.local_id,
      ],
    );
  }

  private async findReconciledRemote(
    db: SyncDatabaseConnection,
    ownerScope: `qf:${string}`,
    row: OutboxRow,
  ): Promise<ReconciledRemoteRow | null> {
    if (
      row.local_id &&
      row.resource === 'NOTE' &&
      row.in_flight_mutation_type === 'UPDATE' &&
      row.in_flight_payload_json
    ) {
      const payload = JSON.parse(
        row.in_flight_payload_json,
      ) as NoteOutboxPayload;
      const note = (await db.getFirstAsync(
        `SELECT * FROM notes WHERE owner_scope = ? AND id = ?`,
        [ownerScope, row.local_id],
      )) as NoteRow | null;
      const verseKeys = (
        payload.verseKeys?.length ? payload.verseKeys : [payload.verseKey]
      ).join(',');
      const updateWasObserved =
        note?.remote_id &&
        note.content === payload.content &&
        (note.verse_keys ?? note.verse_key) === verseKeys &&
        note.server_updated_at !== null &&
        (row.base_server_updated_at === null ||
          note.server_updated_at > row.base_server_updated_at);
      if (updateWasObserved) return note;
      return null;
    }

    if (
      row.resource === 'READING_SESSION' &&
      row.in_flight_mutation_type === 'UPDATE' &&
      row.local_id &&
      row.in_flight_payload_json
    ) {
      const reading = await this.getReadingLocationRowById(
        db,
        ownerScope,
        row.local_id,
      );
      const payload = JSON.parse(
        row.in_flight_payload_json,
      ) as ReadingSessionOutboxPayload;
      if (
        reading?.remote_id === row.remote_id &&
        reading.verse_key === payload.verseKey &&
        reading.last_read_at === payload.clientUpdatedAt &&
        reading.server_updated_at !== null &&
        (row.base_server_updated_at === null ||
          reading.server_updated_at > row.base_server_updated_at)
      )
        return {...reading, server_created_at: null};
      return null;
    }

    if (row.local_id) {
      if (
        row.resource === 'READING_SESSION' &&
        row.in_flight_mutation_type === 'CREATE' &&
        row.in_flight_revision !== row.revision
      ) {
        return null;
      }
      const table =
        row.resource === 'BOOKMARK'
          ? 'bookmarks'
          : row.resource === 'NOTE'
            ? 'notes'
            : 'qf_reading_locations';
      const createdColumn =
        row.resource === 'READING_SESSION'
          ? 'NULL AS server_created_at'
          : 'server_created_at';
      const local = (await db.getFirstAsync(
        `SELECT id, remote_id, ${createdColumn}, server_updated_at
         FROM ${table} WHERE owner_scope = ? AND id = ?`,
        [ownerScope, row.local_id],
      )) as ReconciledRemoteRow | null;
      const updateWasObserved =
        row.in_flight_mutation_type !== 'UPDATE' ||
        (local?.server_updated_at !== null &&
          local?.server_updated_at !== undefined &&
          (row.base_server_updated_at === null ||
            local.server_updated_at > row.base_server_updated_at));
      if (local?.remote_id && updateWasObserved) return local;
    }

    if (
      row.resource === 'BOOKMARK' &&
      row.in_flight_mutation_type === 'CREATE' &&
      row.in_flight_payload_json
    ) {
      const payload = JSON.parse(
        row.in_flight_payload_json,
      ) as BookmarkOutboxPayload;
      const matches = (await db.getAllAsync(
        `SELECT id, remote_id, server_created_at, server_updated_at
         FROM bookmarks
         WHERE owner_scope = ? AND remote_id IS NOT NULL AND verse_key = ?`,
        [ownerScope, payload.verseKey],
      )) as ReconciledRemoteRow[];
      if (matches.length === 1) {
        if (row.mutation_type === 'DELETE') {
          await db.runAsync(
            `DELETE FROM bookmarks WHERE owner_scope = ? AND id = ?`,
            [ownerScope, matches[0].id],
          );
        }
        return matches[0];
      }
    }

    if (
      row.resource !== 'NOTE' ||
      row.in_flight_mutation_type !== 'CREATE' ||
      !row.in_flight_payload_json
    ) {
      return null;
    }
    const payload = JSON.parse(row.in_flight_payload_json) as NoteOutboxPayload;
    const matches = (await db.getAllAsync(
      `SELECT id, remote_id, server_created_at, server_updated_at
       FROM notes
       WHERE owner_scope = ? AND remote_id IS NOT NULL AND id <> ?
         AND verse_key = ? AND content = ? AND created_at = ?
         AND COALESCE(verse_keys, '') = ?`,
      [
        ownerScope,
        row.local_id ?? '',
        payload.verseKey,
        payload.content,
        payload.clientCreatedAt,
        (payload.verseKeys?.length
          ? payload.verseKeys
          : [payload.verseKey]
        ).join(','),
      ],
    )) as ReconciledRemoteRow[];
    if (matches.length !== 1) return null;
    await db.runAsync(`DELETE FROM notes WHERE owner_scope = ? AND id = ?`, [
      ownerScope,
      matches[0].id,
    ]);
    return matches[0];
  }

  private async refreshNoteBlock(
    db: SyncDatabaseConnection,
    ownerScope: string,
    operationId: string,
  ): Promise<void> {
    const row = (await db.getFirstAsync(
      'SELECT * FROM qf_sync_outbox WHERE owner_scope = ? AND local_operation_id = ?',
      [ownerScope, operationId],
    )) as OutboxRow | null;
    if (row) await refreshUnsentPayloadBlock(db, toOutboxEntry(row));
  }

  private async refreshPendingBlocks(
    db: SyncDatabaseConnection,
    ownerScope: string,
  ): Promise<void> {
    await db.runAsync(
      `DELETE FROM qf_sync_payload_blocks WHERE owner_scope = ? AND NOT EXISTS
      (SELECT 1 FROM qf_sync_outbox AS op WHERE op.owner_scope = qf_sync_payload_blocks.owner_scope
       AND op.local_operation_id = qf_sync_payload_blocks.local_operation_id AND op.delivery_state = 'PENDING')`,
      [ownerScope],
    );
    let cursor: {createdAt: number; id: string} | null = null;
    for (;;) {
      const rows = (await db.getAllAsync(
        `SELECT * FROM qf_sync_outbox WHERE owner_scope = ? AND delivery_state = 'PENDING'
        ${
          cursor
            ? 'AND (created_at > ? OR (created_at = ? AND local_operation_id > ?))'
            : ''
        }
        ORDER BY created_at, local_operation_id LIMIT 100`,
        cursor
          ? [ownerScope, cursor.createdAt, cursor.createdAt, cursor.id]
          : [ownerScope],
      )) as OutboxRow[];
      if (rows.length === 0) break;
      for (const row of rows)
        await refreshUnsentPayloadBlock(db, toOutboxEntry(row));
      const last = rows[rows.length - 1];
      cursor = {createdAt: last.created_at, id: last.local_operation_id};
    }
  }

  private async enqueueMutation(
    db: SyncDatabaseConnection,
    {
      accountId,
      ownerScope,
      resource,
      mutationType,
      localId,
      remoteId,
      payload,
      createdAt,
      baseServerUpdatedAt,
    }: {
      accountId: string;
      ownerScope: `qf:${string}`;
      resource: QfSyncResource;
      mutationType: QfMutationType;
      localId: string | null;
      remoteId?: string;
      payload: Record<string, unknown>;
      createdAt: number;
      baseServerUpdatedAt?: number;
    },
  ): Promise<void> {
    const operationId = generateId();
    await db.runAsync(
      `INSERT INTO qf_sync_outbox (
         local_operation_id,
         owner_scope,
         account_id,
         resource,
         mutation_type,
         local_id,
         remote_id,
         payload_json,
         base_server_updated_at,
         attempts,
         next_attempt_at,
         created_at,
         revision,
         delivery_state
       )
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 1, 'PENDING')`,
      [
        operationId,
        ownerScope,
        accountId,
        resource,
        mutationType,
        localId,
        remoteId ?? null,
        JSON.stringify(payload),
        baseServerUpdatedAt ?? null,
        null,
        createdAt,
      ],
    );
    if (resource === 'NOTE')
      await this.refreshNoteBlock(db, ownerScope, operationId);
  }

  private async getBookmarkRow(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    verseKey: string,
  ): Promise<BookmarkRow | null> {
    return (await db.getFirstAsync(
      `SELECT * FROM bookmarks WHERE owner_scope = ? AND verse_key = ?`,
      [ownerScope, verseKey],
    )) as BookmarkRow | null;
  }

  private async getNoteRow(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    noteId: string,
  ): Promise<NoteRow | null> {
    return (await db.getFirstAsync(
      `SELECT * FROM notes WHERE owner_scope = ? AND id = ?`,
      [ownerScope, noteId],
    )) as NoteRow | null;
  }

  private async getNoteRowByRemoteId(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    remoteId: string,
  ): Promise<NoteRow | null> {
    return (await db.getFirstAsync(
      `SELECT * FROM notes WHERE owner_scope = ? AND remote_id = ?`,
      [ownerScope, remoteId],
    )) as NoteRow | null;
  }

  private async getLatestReadingLocationRow(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
  ): Promise<ReadingLocationRow | null> {
    return (await db.getFirstAsync(
      `SELECT * FROM qf_reading_locations WHERE owner_scope = ? ORDER BY last_read_at DESC LIMIT 1`,
      [ownerScope],
    )) as ReadingLocationRow | null;
  }

  private async getReadingLocationRowById(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    id: string,
  ): Promise<ReadingLocationRow | null> {
    return (await db.getFirstAsync(
      `SELECT * FROM qf_reading_locations WHERE owner_scope = ? AND id = ?`,
      [ownerScope, id],
    )) as ReadingLocationRow | null;
  }

  private async getLatestNoteOutboxEntry(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    noteId: string,
  ): Promise<QfOutboxEntry | null> {
    const row = (await db.getFirstAsync(
      `SELECT * FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'NOTE' AND local_id = ?
       ORDER BY created_at DESC, local_operation_id DESC
       LIMIT 1`,
      [ownerScope, noteId],
    )) as OutboxRow | null;

    return row ? toOutboxEntry(row) : null;
  }

  private async getReadingSessionOutboxEntry(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
  ): Promise<QfOutboxEntry | null> {
    const row = (await db.getFirstAsync(
      `SELECT * FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'READING_SESSION'
       ORDER BY CASE WHEN delivery_state = 'PENDING' THEN 1 ELSE 0 END,
                created_at DESC, local_operation_id DESC
       LIMIT 1`,
      [ownerScope],
    )) as OutboxRow | null;
    return row ? toOutboxEntry(row) : null;
  }

  private async getBookmarkOutboxEntry(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    verseKey: string,
  ): Promise<QfOutboxEntry | null> {
    const rows = (await db.getAllAsync(
      `SELECT * FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'BOOKMARK'
       ORDER BY created_at DESC, local_operation_id DESC`,
      [ownerScope],
    )) as OutboxRow[];
    for (const row of rows) {
      const payload = JSON.parse(row.payload_json) as BookmarkOutboxPayload;
      if (payload.verseKey === verseKey) return toOutboxEntry(row);
    }
    return null;
  }

  private async clearBookmarkOutbox(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    verseKey: string,
  ): Promise<void> {
    const rows = (await db.getAllAsync(
      `SELECT local_operation_id, payload_json
       FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'BOOKMARK'
         AND delivery_state = 'PENDING'`,
      [ownerScope],
    )) as Array<{local_operation_id: string; payload_json: string}>;

    for (const row of rows) {
      const payload = JSON.parse(row.payload_json) as BookmarkOutboxPayload;
      if (payload.verseKey !== verseKey) continue;
      await db.runAsync(
        `DELETE FROM qf_sync_outbox WHERE local_operation_id = ?`,
        [row.local_operation_id],
      );
    }
  }

  private async clearNoteOutbox(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
    noteId: string,
  ): Promise<void> {
    await db.runAsync(
      `DELETE FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'NOTE' AND local_id = ?`,
      [ownerScope, noteId],
    );
  }

  private async clearReadingSessionOutbox(
    db: SyncDatabaseConnection,
    ownerScope: AnnotationOwnerScope,
  ): Promise<void> {
    await db.runAsync(
      `DELETE FROM qf_sync_outbox
       WHERE owner_scope = ? AND resource = 'READING_SESSION'
         AND delivery_state = 'PENDING'`,
      [ownerScope],
    );
  }
}

export const qfSyncDatabaseService = new QfSyncDatabaseService();
