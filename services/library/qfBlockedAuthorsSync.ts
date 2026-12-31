// @ai-generated
import * as Crypto from 'expo-crypto';
import {
  BayaanSettingsApiError,
  type AppStateSettingsKey,
  type RemoteSettingsDocument,
} from '@/services/settings/bayaanSettingsApiClient';
import {
  appStateLifecycleError,
  isAppStateConflict,
  isAppStateUnavailable,
  isRejectedDocument,
} from '@/services/sync/appStateErrors';
import {
  blocksOfAccount,
  isAuthorBlocked,
  MAX_BLOCKED_AUTHORS,
  setBlocksOfAccount,
  useReflectionBlocksStore,
  type BlockedAuthor,
  type SyncedBlocks,
} from '@/store/reflectionBlocksStore';
import {utf8Length} from './qfLibraryDocuments';
import {EMPTY_ENTRIES, mergeEntries, sameEntries} from './qfLibraryMerge';
import type {QfLibraryRoundInput} from './qfLibrarySync';

/**
 * The `settings/reflections` App State document: the QuranReflect authors an
 * account blocked, `{blockedAuthors: {"k:<author key>": [name, blockedAt]}}`.
 * The name is for the Settings list only, and empty when it would be the
 * username, which never leaves the device that blocked.
 *
 * Each round merges it per author against the copy last synced, as the
 * library does (qfLibraryMerge.ts): a block on one phone and an unblock on
 * another both survive. A device that never synced has no such copy, so its
 * first round joins both lists; nobody is ever asked which list to keep.
 *
 * A block without an author key (made from an old answer) can't be matched
 * elsewhere. It stays on the device, for the same account, until the store
 * learns the key.
 *
 * An entry this version can't read says nothing: it never removes a block of
 * this device. It is not written back, as the backend would refuse the list.
 */
const DOCUMENT_KEY = 'reflections';
const FIELD = 'blockedAuthors';
/** The backend refuses the whole document over one entry outside these. */
const ENTRY_KEY = /^k:[A-Za-z0-9_-]{43}$/;
/** Of the name as JSON, without its quotes. */
const MAX_NAME_BYTES = 48;

export interface QfBlockedAuthorsApi {
  getDocument(
    sessionToken: string,
    key: typeof DOCUMENT_KEY,
  ): Promise<RemoteSettingsDocument<typeof DOCUMENT_KEY> | null>;
  putDocument(
    sessionToken: string,
    input: {
      key: AppStateSettingsKey;
      body: string;
      idempotencyKey: string;
      etag?: string;
    },
  ): Promise<string>;
}

/**
 * The name to sync. The backend names an author without one by the username,
 * so that counts as no name.
 */
function syncedName({handle, name}: BlockedAuthor): string {
  if (!handle) return name;
  const shown = name.trim().toLowerCase();
  return shown === handle.trim().toLowerCase() || shown === '' ? '' : name;
}

/**
 * The author's entry as JSON, its name cut to what the document takes. An
 * entry read from the document encodes to itself, or it would read as a
 * change made on this device.
 */
function encodeEntry(author: BlockedAuthor): string {
  const letters = Array.from(syncedName(author));
  const bytes = () => utf8Length(JSON.stringify(letters.join(''))) - 2;
  while (bytes() > MAX_NAME_BYTES) letters.pop();
  const time = Math.max(0, Math.round(author.blockedAt)) || 0;
  return JSON.stringify([letters.join(''), time]);
}

function entryKey(author: BlockedAuthor): string | null {
  const key = `k:${author.key ?? ''}`;
  return ENTRY_KEY.test(key) ? key : null;
}

function encodeList(list: readonly BlockedAuthor[]): Record<string, string> {
  const entries: Record<string, string> = {};
  for (const author of list) {
    const key = entryKey(author);
    if (key) entries[key] = encodeEntry(author);
  }
  return entries;
}

function decodeAuthor(key: string, entry: string): BlockedAuthor {
  const [name, blockedAt] = JSON.parse(entry) as [string, number];
  return {key: key.slice(2), handle: '', name, blockedAt};
}

interface DocumentEntries {
  /** As JSON. */
  readable: Record<string, string>;
  /** Their keys. */
  unreadable: string[];
}

/** Null when there is no list in the document, or none this version reads. */
function documentEntries(
  value: Record<string, unknown> | undefined,
): DocumentEntries | null {
  const map = value?.[FIELD];
  if (!map || typeof map !== 'object' || Array.isArray(map)) return null;
  const entries: DocumentEntries = {readable: {}, unreadable: []};
  for (const [key, entry] of Object.entries(map)) {
    if (
      ENTRY_KEY.test(key) &&
      Array.isArray(entry) &&
      entry.length === 2 &&
      typeof entry[0] === 'string' &&
      Number.isSafeInteger(entry[1]) &&
      entry[1] >= 0
    ) {
      entries.readable[key] = JSON.stringify(entry);
    } else {
      entries.unreadable.push(key);
    }
  }
  return entries;
}

/**
 * The copy to merge against. When the answer to the last write was lost,
 * an entry the account has just as this device sent it did arrive, so it is
 * this device's, and an unblock since then counts.
 */
function mergeBase(
  synced: SyncedBlocks,
  sending: SyncedBlocks | undefined,
  remote: SyncedBlocks,
): SyncedBlocks {
  if (!sending) return synced;
  const base: Record<string, string> = {};
  for (const key of Object.keys({...synced, ...sending})) {
    const entry = remote[key] === sending[key] ? sending[key] : synced[key];
    if (entry !== undefined) base[key] = entry;
  }
  return base;
}

/** Two devices together can pass the limit: the newest blocks stay. */
function capped(entries: Record<string, string>): Record<string, string> {
  const keys = Object.keys(entries);
  if (keys.length <= MAX_BLOCKED_AUTHORS) return entries;
  return Object.fromEntries(
    keys
      .map(key => decodeAuthor(key, entries[key]))
      .sort((a, b) => b.blockedAt - a.blockedAt)
      .slice(0, MAX_BLOCKED_AUTHORS)
      .map(author => [`k:${author.key}`, entries[`k:${author.key}`]]),
  );
}

/** The device's list once it holds `entries`, with what can't sync kept. */
function mergedList(
  list: readonly BlockedAuthor[],
  entries: SyncedBlocks,
): BlockedAuthor[] {
  const own = new Map(list.map(author => [entryKey(author), author]));
  const synced = Object.entries(entries).map(([key, entry]) => {
    const author = own.get(key);
    // The device may have the whole of a name the document has cut.
    if (author && encodeEntry(author) === entry) return author;
    const decoded = decodeAuthor(key, entry);
    const named = {...decoded, handle: author?.handle ?? ''};
    return encodeEntry(named) === entry ? named : decoded;
  });
  return [
    ...synced,
    ...list.filter(
      author => entryKey(author) === null && !isAuthorBlocked(synced, author),
    ),
  ];
}

export async function syncBlockedAuthors(
  api: QfBlockedAuthorsApi,
  input: QfLibraryRoundInput,
): Promise<{rerun: boolean; unavailable: boolean}> {
  const {accountId, sessionToken} = input;
  const settled = {rerun: false, unavailable: false};
  try {
    const remote = await api.getDocument(sessionToken, DOCUMENT_KEY);
    // Not read from the device yet: the next round has it.
    if (!useReflectionBlocksStore.persist.hasHydrated()) return settled;
    if (!input.isCurrent()) return settled;
    // Another account whose session expired: what it synced is not kept on
    // this device any longer than after a sign-out.
    for (const other of Object.keys(
      useReflectionBlocksStore.getState().synced,
    )) {
      if (other !== accountId) purgeSyncedBlocks(other);
    }
    // A newer schema elsewhere is left alone, never downgraded.
    if (remote?.readOnly) return settled;

    const {list, synced, sending} = blocksOfAccount(accountId);
    const found = documentEntries(remote?.value);
    const remoteEntries: Record<string, string> = {...found?.readable};
    for (const key of found?.unreadable ?? []) {
      // Unchanged since it was synced, as far as this version can tell.
      if (synced[key] !== undefined) remoteEntries[key] = synced[key];
    }
    // No list is an account without one yet, not one that unblocked everybody.
    const merged = capped(
      mergeEntries(
        found ? mergeBase(synced, sending, remoteEntries) : EMPTY_ENTRIES,
        encodeList(list),
        remoteEntries,
      ),
    );
    const toSend = sameEntries(merged, remoteEntries) ? undefined : merged;
    // In one step with the reads above, so no block made meanwhile is lost.
    // What the device still has to send is the difference to `remoteEntries`.
    if (
      toSend ||
      sending ||
      !sameEntries(merged, encodeList(list)) ||
      !sameEntries(remoteEntries, synced)
    ) {
      setBlocksOfAccount(
        accountId,
        mergedList(list, merged),
        remoteEntries,
        toSend,
      );
    }
    if (!toSend) return settled;

    await api.putDocument(sessionToken, {
      key: DOCUMENT_KEY,
      body: JSON.stringify({
        schemaVersion: 1,
        value: {
          // A field a later version added stays.
          ...remote?.value,
          [FIELD]: Object.fromEntries(
            Object.entries(merged).map(([key, entry]) => [
              key,
              JSON.parse(entry) as unknown,
            ]),
          ),
        },
      }),
      idempotencyKey: Crypto.randomUUID(),
      ...(remote ? {etag: remote.etag} : {}),
    });
    if (!input.isCurrent()) return settled;
    setBlocksOfAccount(accountId, [...blocksOfAccount(accountId).list], merged);
    return settled;
  } catch (error) {
    // Another device wrote first: the next round merges its list.
    if (isAppStateConflict(error)) return {rerun: true, unavailable: false};
    if (!(error instanceof BayaanSettingsApiError)) throw error;
    // A backend from before this document answers 400. The list stays on the
    // device and the rest of the sync goes on.
    if (isAppStateUnavailable(error) || isRejectedDocument(error)) {
      return {rerun: false, unavailable: true};
    }
    throw appStateLifecycleError(error);
  }
}

/**
 * On explicit sign-out, removes the blocks the account has a copy of, as the
 * library does. What it does not have yet stays, for the same account: a
 * block that never synced, and which entries an unblock removes.
 */
export function purgeSyncedBlocks(accountId: string): void {
  const {list, synced, sending} = blocksOfAccount(accountId);
  const own = encodeList(list);
  // The list loses these, so no copy may still have them: that would read
  // as the reader unblocking them.
  const purged = new Set(
    Object.keys(synced).filter(key => synced[key] === own[key]),
  );
  if (purged.size === 0) return;
  const rest = (copy: SyncedBlocks): SyncedBlocks =>
    Object.fromEntries(
      Object.entries(copy).filter(([key]) => !purged.has(key)),
    );
  setBlocksOfAccount(
    accountId,
    list.filter(author => {
      const key = entryKey(author);
      return key === null || !purged.has(key);
    }),
    rest(synced),
    sending && rest(sending),
  );
}
