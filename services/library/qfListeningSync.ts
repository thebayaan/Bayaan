// @ai-generated
import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Crypto from 'expo-crypto';
import {BayaanSettingsApiError} from '@/services/settings/bayaanSettingsApiClient';
import {
  appStateLifecycleError,
  isAppStateConflict,
  isAppStateUnavailable,
  isRejectedDocument,
} from '@/services/sync/appStateErrors';
import type {BayaanAuthStatus} from '@/store/bayaanAuthStore';
import {useAccountListeningStore} from './accountListeningStore';
import {
  forgetOtherAccounts,
  type AppStateDocumentApi,
  type QfLibraryRoundInput,
} from './qfLibrarySync';
import {
  addsListeningDays,
  decodeListeningDays,
  encodeListeningDays,
  listeningDaysAt,
  listeningDaysSince,
  type ListeningDays,
} from './qfListeningDays';

/**
 * Syncs play counts (see qfListeningDays.ts for the document) through the
 * `progress` App State collection. Each round lists the document, takes the
 * union with this device's own listening days and writes it back with its
 * precondition only when that adds a day the document lacks. The document's
 * date never moves backward. A 412 means another device wrote first: the
 * cached copy stays, and the next round lists again and takes the union
 * again, so nothing is lost.
 * Offline, nothing is queued: this device's days stay in its own history and
 * go up on the next round.
 *
 * Listening history on a device is not tied to an account. A device remembers
 * the sign-in it last synced for (its owner): the account and a hash of that
 * sign-in's session, recorded at the start of every account sync round. Each
 * new sign-in, the same account's included, claims the device afresh and
 * takes only the days after the claim day. The history before it, and the
 * claim day itself, may be someone else's (another account, or someone
 * listening while nobody was signed in), so they stay on the device: they
 * still count in "On repeat" here, but never reach the account. Nothing has
 * to be cleaned up on sign-out for this to hold. A renewal while signed in
 * (the same account signing in again for new scopes, with no sign-out
 * between) is not a new sign-in here: it keeps the claim
 * (carryListeningShare).
 */

const COLLECTION = 'progress' as const;
const KEY = 'listening';
const CACHE_PREFIX = 'qf-listening-sync-v1:';
const OWNER_KEY = 'qf-listening-owner-v1';

export interface ListeningOwner {
  accountId: string;
  /** SHA-256 of the sign-in's Bayaan session token (see listeningSignIn). */
  signIn: string;
  /** The first day this sign-in's share of the device history starts. */
  since: number;
  /**
   * @ai: the sign-in that renews this one for the same account (a new
   * session for new scopes): it takes over this claim, `since` included.
   */
  renewedTo?: string;
}

export interface QfListeningSyncStorage {
  /** The account's document as last synced, for offline display. */
  load(accountId: string): Promise<ListeningDays | null>;
  save(accountId: string, days: ListeningDays | null): Promise<void>;
  /** Accounts with a synced copy on this device. */
  accounts(): Promise<string[]>;
  owner(): Promise<ListeningOwner | null>;
  setOwner(owner: ListeningOwner): Promise<void>;
}

export interface QfListeningSyncDeps {
  api: AppStateDocumentApi<typeof COLLECTION>;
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

/**
 * One round for an account. `since` is the account's share of the device
 * history, from claimListeningShare at the start of the account's round.
 */
export async function syncListeningDays(
  deps: QfListeningSyncDeps,
  input: QfLibraryRoundInput & {since: number},
): Promise<QfListeningSyncResult> {
  const idle: QfListeningSyncResult = {rerun: false, unavailable: false};
  const today = deps.today();
  await forgetOtherAccounts(deps.storage, input.accountId, other =>
    deps.storage.save(other, null),
  );
  if (!input.isCurrent()) return idle;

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
    // A newer schema elsewhere is never overwritten; this device shows its
    // own days only until it understands the document.
    const writable = !document || decoded !== undefined;
    const remote = decoded ?? null;

    // The union of both sides' days, by absolute day number, over the window
    // ending at the document's date, or this device's if that is later, so a
    // slow device never drops the account's days. A document from a clock far
    // ahead leaves this device's days out of its window until the dates
    // agree again; that is accepted, as the alternative is moving the date
    // backward over another device's days.
    const local = listeningDaysSince(deps.readLocal(today), input.since);
    const date = remote ? Math.max(remote.d, today) : today;
    const merged = listeningDaysAt(date, local, ...(remote ? [remote] : []));

    // What is cached and shown: never the raw document, only the merge.
    const synced = writable && (remote || merged.v.size) ? merged : null;
    if (writable && addsListeningDays(merged, remote)) {
      try {
        await deps.api.putLibrary(input.sessionToken, {
          collection: COLLECTION,
          key: KEY,
          value: encodeListeningDays(merged),
          idempotencyKey: Crypto.randomUUID(),
          ...(document ? {etag: document.etag} : {}),
        });
      } catch (error) {
        if (!isAppStateConflict(error)) throw error;
        // Another device wrote first: the cached copy stays until the next
        // round.
        return {rerun: true, unavailable: false};
      }
    }
    if (!input.isCurrent()) return idle;
    await deps.storage.save(input.accountId, synced);
    if (input.isUiCurrent()) deps.publish(input.accountId, synced);
    return idle;
  } catch (error) {
    if (!(error instanceof BayaanSettingsApiError)) throw error;
    if (isAppStateUnavailable(error)) return {rerun: false, unavailable: true};
    if (isRejectedDocument(error)) {
      // Only play counts are refused; the rest of the round goes on.
      console.warn(`[QfListeningSync] ${COLLECTION}/${KEY} was rejected`);
      return idle;
    }
    throw appStateLifecycleError(error);
  }
}

/**
 * Identifies a sign-in without storing its secret: a hash of its Bayaan
 * session token, which stays the same for the whole sign-in and is new on
 * every sign-in.
 */
export function listeningSignIn(sessionToken: string): Promise<string> {
  return Crypto.digestStringAsync(
    Crypto.CryptoDigestAlgorithm.SHA256,
    sessionToken,
  );
}

/**
 * Records this sign-in as the device's owner if it isn't already, and
 * returns the first day of device history it may sync: the day after the
 * claim (see above). Runs once at the start of every account sync round,
 * before library sync, so the claim never waits for QF to enable `progress`.
 */
export async function claimListeningShare(
  storage: QfListeningSyncStorage,
  owner: Omit<ListeningOwner, 'since'>,
  today: number,
): Promise<number> {
  const current = await storage.owner();
  // Accepted: listening while the UI shows signed out but the stored session
  // survives counts for that sign-in, since restoring it is the same sign-in.
  if (current?.accountId === owner.accountId) {
    if (current.signIn === owner.signIn) return current.since;
    // @ai-start
    // The same account renewed its session (carryListeningShare): the new
    // session takes over the claim, so nothing listened to is left behind.
    if (current.renewedTo === owner.signIn) {
      await storage.setOwner({...owner, since: current.since});
      return current.since;
    }
    // @ai-end
  }
  const since = today + 1;
  await storage.setOwner({...owner, since});
  return since;
}

// @ai-start
/**
 * Before a renewed session of the same account replaces the stored one
 * (a new sign-in for new scopes, see bayaanAuthService): the claim of the
 * session it renews passes to the new one. The old session keeps the claim
 * until a round runs with the new one, so a round in between, with either
 * token, keeps `since` too. The renewed session may itself be a renewal no
 * round has run with yet: the claim then passes on from it the same way, so
 * any number of renewals before a round keep it. A claim of another account,
 * or of another sign-in, is left as it is.
 */
export async function carryListeningShare(
  storage: QfListeningSyncStorage,
  renewal: {accountId: string; previousToken: string; token: string},
): Promise<void> {
  const current = await storage.owner();
  if (!current || current.accountId !== renewal.accountId) return;
  const [previous, next] = await Promise.all([
    listeningSignIn(renewal.previousToken),
    listeningSignIn(renewal.token),
  ]);
  if (current.signIn !== previous && current.renewedTo !== previous) return;
  await storage.setOwner({...current, signIn: previous, renewedTo: next});
}
// @ai-end

/**
 * On explicit sign-out: forgets the account's synced copy and stops showing
 * it. This is the only place a copy is forgotten; "On repeat" ignores a
 * shown copy that is not the signed-in account's. This device's own
 * listening history stays, as it did before sync.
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
        return raw ? (decodeListeningDays(JSON.parse(raw)) ?? null) : null;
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
          typeof parsed.signIn === 'string' &&
          Number.isSafeInteger(parsed.since)
        ) {
          return {
            accountId: parsed.accountId,
            signIn: parsed.signIn,
            since: parsed.since as number,
            // @ai
            ...(typeof parsed.renewedTo === 'string'
              ? {renewedTo: parsed.renewedTo}
              : {}),
          };
        }
      } catch {
        // Unreadable: claimed again, from the next day.
      }
      return null;
    },
    async setOwner(owner) {
      await store.setItem(OWNER_KEY, JSON.stringify(owner));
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

interface AuthSnapshot {
  status: BayaanAuthStatus;
  profile: {accountId: string} | null;
}

/**
 * Shows a signed-in account's synced copy at once, before (and without) any
 * network round, so "On repeat" has it offline.
 */
export function followAuthForListening(
  authStore: {
    getState(): AuthSnapshot;
    subscribe(listener: (state: AuthSnapshot) => void): () => void;
  },
  deps: Pick<QfListeningSyncDeps, 'storage' | 'publish'> = {
    storage: qfListeningSyncStorage,
    publish: publishAccountListening,
  },
): () => void {
  let hydrated: string | null = null;
  const check = (auth: AuthSnapshot) => {
    const account =
      auth.status === 'authenticated'
        ? (auth.profile?.accountId ?? null)
        : null;
    if (account === hydrated) return;
    hydrated = account;
    if (!account) return;
    deps.storage
      .load(account)
      .then(days => {
        // A sync round may have shown a newer copy meanwhile.
        const shown = useAccountListeningStore.getState().accountId;
        if (hydrated === account && shown !== account) {
          deps.publish(account, days);
        }
      })
      .catch(() => undefined);
  };
  check(authStore.getState());
  return authStore.subscribe(check);
}
