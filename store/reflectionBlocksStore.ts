// @ai-generated
/**
 * QuranReflect authors the reader blocked. Their reflections and comments
 * are hidden in Bayaan; Settings → Blocked users unblocks them. Reporting is
 * separate and goes to QuranReflect.
 *
 * The list belongs to the account. `blocked` is the one in force: the
 * signed-in account's, or this device's own while signed out. Signing in or
 * out switches it; the other lists wait in `kept` and are never shown.
 * - Signed out, a reader sees only what was blocked here while signed out,
 *   and can block (Community Reflections are open to everyone). Those blocks
 *   stay with the signed-out state: they never join an account, and never
 *   sync.
 * - A version before accounts kept one list for the whole device. It moves
 *   to the first account that signs in, once, and is in force while signed
 *   out until then (`fromDeviceList`).
 *
 * An account's list syncs to its other devices as `settings/reflections`
 * (services/library/qfBlockedAuthorsSync.ts). `synced` holds each account's
 * list as last synced. It is saved here, in one write with the lists: a copy
 * saved without the list it describes would read as the reader unblocking
 * people. `sending` is the list on its way to the account: when its answer
 * is lost, it tells what this device sent from what another one did.
 *
 * Authors are matched by `key` first: an opaque, stable string the backend
 * sends for each author on reflections and comments (raw QuranReflect ids
 * are not sent, for privacy). The username (handle) is the fallback when
 * one side has no key, e.g. a block made from an older answer. Two
 * different keys are two people, even under the same username (a username
 * can change hands). Blocking an already blocked author again adds the key
 * the block lacked.
 */
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {persistStorage} from '@/utils/storage';

/** The most authors one list holds, a limit of the synced document. */
export const MAX_BLOCKED_AUTHORS = 100;

/** The key in `kept` of the list made while signed out. */
const SIGNED_OUT = '';

export interface BlockedAuthor {
  /** The author's opaque key, when the answer carried one. */
  key?: string;
  /** QuranReflect username; empty for a block that arrived by sync. */
  handle: string;
  /** Display name when blocked, for the Settings list. Can be empty. */
  name: string;
  /** Epoch ms. */
  blockedAt: number;
  /** From the old list of the whole device, until an account has it. */
  fromDeviceList?: true;
  /**
   * Whose list it was made in (an account id or `SIGNED_OUT`), until the
   * saved lists are read. Without it: the owner of the saved list in force.
   */
  madeIn?: string;
}

export interface ReflectionAuthorRef {
  key?: string;
  handle: string;
  name: string;
}

/** A list as last synced, in the form the document has it. */
export type SyncedBlocks = Readonly<Record<string, string>>;

interface ReflectionBlocksData {
  /** The account `blocked` belongs to; null while signed out. */
  owner: string | null;
  blocked: BlockedAuthor[];
  /** The lists not in force, by account id or `SIGNED_OUT`. */
  kept: Record<string, BlockedAuthor[]>;
  /** By account id. */
  synced: Record<string, SyncedBlocks>;
  /** By account id, until the answer. */
  sending: Record<string, SyncedBlocks>;
}

interface ReflectionBlocksState extends ReflectionBlocksData {
  /** False when the list is full: nobody was blocked. */
  block: (author: ReflectionAuthorRef) => boolean;
  unblock: (author: BlockedAuthor) => void;
}

function normalizedHandle(handle: string): string {
  return handle.trim().toLowerCase();
}

function matches(
  blocked: BlockedAuthor,
  author: {key?: string; handle: string},
) {
  if (blocked.key && author.key) return blocked.key === author.key;
  const handle = normalizedHandle(author.handle);
  return handle !== '' && normalizedHandle(blocked.handle) === handle;
}

/** An author can be blocked only when Bayaan can recognize them again. */
export function canBlockAuthor(author: {
  key?: string;
  handle: string;
}): boolean {
  return Boolean(author.key) || normalizedHandle(author.handle) !== '';
}

export function isAuthorBlocked(
  blocked: readonly BlockedAuthor[],
  author: {key?: string; handle: string},
): boolean {
  return blocked.some(entry => matches(entry, author));
}

/** `list` with `author` added, or learning what its entry did not have. */
function withAuthor(
  list: BlockedAuthor[],
  author: BlockedAuthor,
): BlockedAuthor[] {
  const existing = list.find(entry => matches(entry, author));
  if (!existing) return [...list, author];
  const key = existing.key ?? author.key;
  const merged: BlockedAuthor = {
    ...existing,
    ...(key ? {key} : {}),
    handle: existing.handle || author.handle,
  };
  return list.map(entry => (entry === existing ? merged : entry));
}

/** Both lists as one. Past the limit, the newest blocks stay. */
function joined(
  list: BlockedAuthor[],
  other: readonly BlockedAuthor[],
): BlockedAuthor[] {
  const all = other.reduce(withAuthor, list);
  if (all.length <= MAX_BLOCKED_AUTHORS) return all;
  return [...all]
    .sort((a, b) => b.blockedAt - a.blockedAt)
    .slice(0, MAX_BLOCKED_AUTHORS);
}

/**
 * Whose list is in force: the account signed in now, or null. A session still
 * being restored or renewed keeps the `current` one.
 */
function accountInForce(current: string | null): string | null {
  const {status, profile} = useBayaanAuthStore.getState();
  if (status === 'initializing' || status === 'signing_in') return current;
  return status === 'authenticated' ? (profile?.accountId ?? null) : null;
}

/** Every list, by account id or `SIGNED_OUT`. */
function listsOf({
  owner,
  blocked,
  kept,
}: ReflectionBlocksData): Record<string, BlockedAuthor[]> {
  return {...kept, [owner ?? SIGNED_OUT]: blocked};
}

/** `lists` with the one of `owner` in force. */
function inForce(
  lists: Record<string, BlockedAuthor[]>,
  owner: string | null,
): Pick<ReflectionBlocksData, 'owner' | 'blocked' | 'kept'> {
  const {[owner ?? SIGNED_OUT]: blocked = [], ...others} = lists;
  return {
    owner,
    blocked,
    kept: Object.fromEntries(
      Object.entries(others).filter(([, list]) => list.length > 0),
    ),
  };
}

/**
 * The list of the account signed in, as last known: a session being restored
 * or renewed keeps it, and at start nothing is known.
 */
let knownList: string | undefined;
function noteAccount(): void {
  const {status} = useBayaanAuthStore.getState();
  if (status === 'initializing' || status === 'signing_in') return;
  knownList = accountInForce(null) ?? SIGNED_OUT;
}
noteAccount();
useBayaanAuthStore.subscribe(noteAccount);

/** Whether the saved lists are in the store. */
let listsRead = false;

export const useReflectionBlocksStore = create<ReflectionBlocksState>()(
  persist(
    (set, get) => ({
      owner: null,
      blocked: [],
      kept: {},
      synced: {},
      sending: {},
      block: author => {
        if (!canBlockAuthor(author)) return true;
        const {blocked} = get();
        if (
          blocked.length >= MAX_BLOCKED_AUTHORS &&
          !isAuthorBlocked(blocked, author)
        ) {
          return false;
        }
        set({
          blocked: withAuthor(blocked, {
            ...(author.key ? {key: author.key} : {}),
            handle: author.handle,
            name: author.name,
            blockedAt: Date.now(),
            ...(!listsRead && knownList !== undefined
              ? {madeIn: knownList}
              : {}),
          }),
        });
        return true;
      },
      unblock: author =>
        set(state => ({
          blocked: state.blocked.filter(
            entry =>
              entry.handle !== author.handle ||
              entry.key !== author.key ||
              entry.blockedAt !== author.blockedAt,
          ),
        })),
    }),
    {
      name: 'reflection-blocks-store',
      version: 3,
      storage: persistStorage(),
      partialize: ({
        owner,
        blocked,
        kept,
        synced,
        sending,
      }): ReflectionBlocksData => ({owner, blocked, kept, synced, sending}),
      migrate: (persisted, version) => {
        const saved = persisted as Partial<ReflectionBlocksData>;
        // Version 1 had one list for the device.
        if (version < 2) {
          return {
            blocked: (saved.blocked ?? []).map(entry => ({
              ...entry,
              fromDeviceList: true,
            })),
          } as ReflectionBlocksData;
        }
        // Version 2 kept synced copies in a form no account has: without
        // them the next sync joins the account's list and the device's.
        return {...saved, synced: {}, sending: {}} as ReflectionBlocksData;
      },
      // The saved lists can be read late (services/rehydrateOnForeground).
      // A block made meanwhile joins the list it was made in, whoever is
      // signed in by now.
      merge: (persisted, current) => {
        const saved: ReflectionBlocksData = {
          owner: null,
          blocked: [],
          kept: {},
          synced: {},
          sending: {},
          ...(persisted as Partial<ReflectionBlocksData> | undefined),
        };
        const lists = listsOf(saved);
        for (const {madeIn, ...entry} of current.blocked) {
          const id = madeIn ?? saved.owner ?? SIGNED_OUT;
          lists[id] = joined(lists[id] ?? [], [entry]);
        }
        listsRead = true;
        return {...current, ...saved, ...inForce(lists, saved.owner)};
      },
    },
  ),
);

/** `state` with the list of `owner` in force. */
function switchedTo(
  state: ReflectionBlocksData,
  owner: string | null,
): Partial<ReflectionBlocksData> {
  if (owner === state.owner) return {};
  const lists = listsOf(state);
  if (owner !== null) {
    const signedOut = lists[SIGNED_OUT] ?? [];
    lists[SIGNED_OUT] = signedOut.filter(entry => !entry.fromDeviceList);
    lists[owner] = joined(
      lists[owner] ?? [],
      signedOut
        .filter(entry => entry.fromDeviceList)
        .map(({fromDeviceList: _moved, ...entry}) => entry),
    );
  }
  return inForce(lists, owner);
}

/** Puts the list of the account signed in now in force. */
function followAccount(): void {
  if (!useReflectionBlocksStore.persist.hasHydrated()) return;
  const state = useReflectionBlocksStore.getState();
  const next = switchedTo(state, accountInForce(state.owner));
  if (Object.keys(next).length > 0) useReflectionBlocksStore.setState(next);
}

useBayaanAuthStore.subscribe(followAccount);
useReflectionBlocksStore.persist.onHydrate(() => {
  listsRead = false;
});
useReflectionBlocksStore.persist.onFinishHydration(followAccount);

/** The blocks of one account, in force or not. */
export function blocksOfAccount(accountId: string): {
  list: readonly BlockedAuthor[];
  synced: SyncedBlocks;
  sending?: SyncedBlocks;
} {
  const {owner, blocked, kept, synced, sending} =
    useReflectionBlocksStore.getState();
  return {
    list: owner === accountId ? blocked : (kept[accountId] ?? []),
    synced: synced[accountId] ?? {},
    sending: sending[accountId],
  };
}

/** What sync writes: the account's list and its synced copies, together. */
export function setBlocksOfAccount(
  accountId: string,
  list: BlockedAuthor[],
  syncedCopy: SyncedBlocks,
  sendingCopy?: SyncedBlocks,
): void {
  useReflectionBlocksStore.setState(state => {
    const {[accountId]: _list, ...kept} = state.kept;
    const {[accountId]: _copy, ...synced} = state.synced;
    const {[accountId]: _sending, ...sending} = state.sending;
    if (Object.keys(syncedCopy).length > 0) synced[accountId] = syncedCopy;
    if (sendingCopy) sending[accountId] = sendingCopy;
    if (state.owner === accountId) return {blocked: list, synced, sending};
    if (list.length > 0) kept[accountId] = list;
    return {kept, synced, sending};
  });
}

/** Whether the reader blocked an author (reactive). */
export function useIsAuthorBlocked(author: {
  key?: string;
  handle: string;
}): boolean {
  return useReflectionBlocksStore(state =>
    isAuthorBlocked(state.blocked, author),
  );
}
