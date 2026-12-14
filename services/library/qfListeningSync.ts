// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Crypto from 'expo-crypto';
import {
  BayaanSettingsApiError,
  type DocumentCollection,
  type RemoteLibraryDocument,
} from '@/services/settings/bayaanSettingsApiClient';
import {
  appStateLifecycleError,
  isAppStateConflict,
} from '@/services/sync/appStateErrors';
import {useAccountListeningStore} from './accountListeningStore';
import {
  decodeListeningDays,
  emptyListeningDays,
  encodeListeningDays,
  listeningDaysAsOf,
  listeningDaysSince,
  mergeListeningDays,
  sameListeningDays,
  type ListeningDays,
} from './qfListeningDays';

/**
 * Syncs play counts (see qfListeningDays.ts for the document) through the
 * `progress` App State collection. Each round lists the document, takes the
 * union with this device's own listening days and writes it back with its
 * precondition when that adds a day. A 412 means another device wrote first:
 * the next round lists again and takes the union again, so nothing is lost.
 * Offline, nothing is queued: this device's days stay in its own history and
 * go up on the next round.
 *
 * Listening history on a device is not tied to an account. A device remembers
 * the account it last synced for (its owner), recorded at the start of every
 * account sync round, before anything else runs. Only a device with no sign
 * of any earlier account (no owner and no settings, library or play-count
 * sync state) gives its whole history to the account, as library items made
 * before sign-in are merged into the first account. Any other account only
 * takes days after it took over, so one person's listening never goes into
 * another's account; the switch day itself stays on the device.
 */

const COLLECTION = 'progress';
const KEY = 'listening';
const CACHE_PREFIX = 'qf-listening-sync-v1:';
const OWNER_KEY = 'qf-listening-owner-v1';
/** Other sync state on the device that shows an account signed in before. */
const SYNC_STATE_PREFIXES = [
  'qf-settings-sync-v1:',
  'qf-library-sync-v1:',
  CACHE_PREFIX,
];
const SETTINGS_DEVICE_CONTEXT_KEY = 'qf-settings-device-context-v1';
/**
 * Calendar dates on two devices can be up to two days apart (time zones).
 * A document dated further ahead comes from a fast clock. Merging into it
 * would push this device's days out of the window, and writing an earlier
 * date would undo the fast device's, so the two would keep overwriting each
 * other. This device leaves such a document alone and only reads it; its own
 * days go up once the dates agree again.
 */
const MAX_DAYS_AHEAD = 2;

export interface QfListeningSyncApi {
  getAppStateCollections(sessionToken: string): Promise<string[]>;
  listLibrary(
    sessionToken: string,
    collection: DocumentCollection,
  ): Promise<RemoteLibraryDocument[]>;
  putLibrary(
    sessionToken: string,
    input: {
      collection: DocumentCollection;
      key: string;
      value: unknown;
      idempotencyKey: string;
      etag?: string;
    },
  ): Promise<string>;
}

export interface ListeningOwner {
  accountId: string;
  /** The first day this account's share of the device history starts. */
  since: number;
}

export interface QfListeningSyncStorage {
  /** The account's document as last synced, for offline display. */
  load(accountId: string): Promise<ListeningDays | null>;
  save(accountId: string, days: ListeningDays | null): Promise<void>;
  /** Accounts with a synced copy on this device. */
  accounts(): Promise<string[]>;
  owner(): Promise<ListeningOwner | null>;
  setOwner(owner: ListeningOwner): Promise<void>;
  /**
   * Whether the device shows an account signed in before this one claimed
   * it: another account's settings sync state or settings device owner, or
   * any library or play-count sync state (written only after a claim).
   */
  hasEarlierAccount(accountId: string): Promise<boolean>;
}

export interface QfListeningSyncDeps {
  api: QfListeningSyncApi;
  storage: QfListeningSyncStorage;
  /** Today's local day number. */
  today(): number;
  /** This device's own listening days, over the window ending `today`. */
  readLocal(today: number): ListeningDays;
  /** Shows the account's days in "On repeat" (null: none). */
  publish(accountId: string | null, days: ListeningDays | null): void;
}

export interface QfListeningSyncResult {
  /** Another device wrote first; settle it on a later round. */
  rerun: boolean;
  /** QF hasn't enabled `progress` for this client, or App State is off. */
  unavailable: boolean;
}

function isUnavailable(error: BayaanSettingsApiError): boolean {
  return (
    error.status === 403 ||
    error.status === 404 ||
    error.code === 'QF_SETTINGS_DISABLED'
  );
}

/** The BFF or QF refused this document alone (as library sync treats it). */
function isRejected(error: BayaanSettingsApiError): boolean {
  return (
    error.status >= 400 &&
    error.status < 500 &&
    ![401, 403, 404, 408, 409, 412, 428, 429].includes(error.status) &&
    error.code !== 'QF_SETTINGS_DISABLED'
  );
}

export async function syncListeningDays(
  deps: QfListeningSyncDeps,
  input: {accountId: string; sessionToken: string; isCurrent: () => boolean},
): Promise<QfListeningSyncResult> {
  const idle: QfListeningSyncResult = {rerun: false, unavailable: false};
  const today = deps.today();
  const since = await claimListeningShare(deps.storage, input.accountId, today);
  if (!input.isCurrent()) return idle;
  // Another account's copy must not show under this one.
  for (const other of await deps.storage.accounts()) {
    if (other !== input.accountId) await deps.storage.save(other, null);
  }
  const cached = await deps.storage.load(input.accountId);
  if (!input.isCurrent()) return idle;
  deps.publish(input.accountId, cached);

  try {
    const enabled = await deps.api.getAppStateCollections(input.sessionToken);
    if (!enabled.includes(COLLECTION)) return {rerun: false, unavailable: true};
    const listed = await deps.api.listLibrary(input.sessionToken, COLLECTION);
    if (!input.isCurrent()) return idle;
    const document = listed.find(item => item.key === KEY);
    const decoded =
      document && !document.readOnly
        ? decodeListeningDays(document.value)
        : undefined;
    const ahead = decoded !== undefined && decoded.d > today + MAX_DAYS_AHEAD;
    // A newer schema elsewhere is never overwritten; this device shows its
    // own days only until it understands the document. Nor is a document
    // from a fast clock (see MAX_DAYS_AHEAD); it is read as of today.
    const writable = (!document || decoded !== undefined) && !ahead;
    const remote =
      decoded && ahead ? listeningDaysAsOf(decoded, today) : decoded;

    const local = listeningDaysSince(deps.readLocal(today), since);
    const merged = mergeListeningDays(
      local,
      remote ?? emptyListeningDays(today),
    );

    let synced: ListeningDays | null = remote ?? null;
    let rerun = false;
    if (writable && !sameListeningDays(merged, remote ?? null)) {
      try {
        await deps.api.putLibrary(input.sessionToken, {
          collection: COLLECTION,
          key: KEY,
          value: encodeListeningDays(merged),
          idempotencyKey: Crypto.randomUUID(),
          ...(document ? {etag: document.etag} : {}),
        });
        synced = merged;
      } catch (error) {
        if (!isAppStateConflict(error)) throw error;
        rerun = true;
      }
    }
    if (!input.isCurrent()) return {rerun, unavailable: false};
    await deps.storage.save(input.accountId, synced);
    if (input.isCurrent()) deps.publish(input.accountId, synced);
    return {rerun, unavailable: false};
  } catch (error) {
    if (!(error instanceof BayaanSettingsApiError)) throw error;
    if (isUnavailable(error)) return {rerun: false, unavailable: true};
    if (isRejected(error)) {
      // Only play counts are refused; the rest of the round goes on.
      console.warn(`[QfListeningSync] ${COLLECTION}/${KEY} was rejected`);
      return idle;
    }
    throw appStateLifecycleError(error);
  }
}

/**
 * Records this account as the device's owner if it isn't already, and
 * returns the first day of device history it may sync (see above). Runs at
 * the start of every account sync round, before library sync, so the claim
 * never depends on QF enabling `progress`.
 */
export async function claimListeningShare(
  storage: QfListeningSyncStorage,
  accountId: string,
  today: number,
): Promise<number> {
  const owner = await storage.owner();
  if (owner?.accountId === accountId) return owner.since;
  const fresh = !owner && !(await storage.hasEarlierAccount(accountId));
  const since = fresh ? 0 : today + 1;
  await storage.setOwner({accountId, since});
  return since;
}

/**
 * On explicit sign-out: forgets the account's synced copy and stops showing
 * it. This device's own listening history stays, as it did before sync.
 */
export async function purgeListeningDays(
  deps: Pick<QfListeningSyncDeps, 'storage' | 'publish'>,
  accountId: string,
): Promise<void> {
  // Stop showing it first, so a storage failure can't leave it on screen.
  deps.publish(null, null);
  await deps.storage.save(accountId, null);
}

export function createQfListeningSyncStorage(
  store: Pick<
    typeof AsyncStorage,
    'getItem' | 'setItem' | 'removeItem' | 'getAllKeys'
  > = AsyncStorage,
): QfListeningSyncStorage {
  return {
    async load(accountId) {
      try {
        const raw = await store.getItem(`${CACHE_PREFIX}${accountId}`);
        return raw ? decodeListeningDays(JSON.parse(raw)) ?? null : null;
      } catch {
        // A corrupt copy only costs showing this device's days until sync.
        return null;
      }
    },
    async save(accountId, days) {
      const key = `${CACHE_PREFIX}${accountId}`;
      if (days) {
        await store.setItem(key, JSON.stringify(encodeListeningDays(days)));
      } else {
        await store.removeItem(key);
      }
    },
    async accounts() {
      const keys = await store.getAllKeys();
      return keys
        .filter(key => key.startsWith(CACHE_PREFIX))
        .map(key => key.slice(CACHE_PREFIX.length));
    },
    async owner() {
      try {
        const raw = await store.getItem(OWNER_KEY);
        if (raw === null) return null;
        const parsed = JSON.parse(raw) as Partial<ListeningOwner> | null;
        if (
          parsed &&
          typeof parsed.accountId === 'string' &&
          Number.isSafeInteger(parsed.since)
        ) {
          return {accountId: parsed.accountId, since: parsed.since as number};
        }
      } catch {
        // Unreadable: treated as another account's below.
      }
      // An unknown owner is never assumed to be this account.
      return {accountId: '', since: Number.MAX_SAFE_INTEGER};
    },
    async setOwner(owner) {
      await store.setItem(OWNER_KEY, JSON.stringify(owner));
    },
    async hasEarlierAccount(accountId) {
      const keys = await store.getAllKeys();
      for (const key of keys) {
        const prefix = SYNC_STATE_PREFIXES.find(item => key.startsWith(item));
        if (!prefix) continue;
        // This account's own settings state is written by the settings
        // lifecycle, which can run before the first claim.
        if (prefix === 'qf-settings-sync-v1:' && key === prefix + accountId) {
          continue;
        }
        return true;
      }
      try {
        const raw = await store.getItem(SETTINGS_DEVICE_CONTEXT_KEY);
        const owner = raw
          ? (JSON.parse(raw) as {ownerAccountId?: unknown}).ownerAccountId
          : undefined;
        return typeof owner === 'string' && owner !== accountId;
      } catch {
        // Unreadable: assume another account, never a fresh device.
        return true;
      }
    },
  };
}

export const qfListeningSyncStorage = createQfListeningSyncStorage();

export function publishAccountListening(
  accountId: string | null,
  days: ListeningDays | null,
): void {
  useAccountListeningStore.setState({accountId, days});
}
