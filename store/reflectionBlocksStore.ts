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
 *   and can block (Community Reflections are open to everyone).
 * - Those blocks move to the account that signs in next. So does the list a
 *   version before accounts kept for the whole device.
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
  /** QuranReflect username. */
  handle: string;
  /** Display name when blocked, for the Settings list. */
  name: string;
  /** Epoch ms. */
  blockedAt: number;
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
      version: 2,
      storage: persistStorage(),
      partialize: ({
        owner,
        blocked,
        kept,
        synced,
        sending,
      }): ReflectionBlocksData => ({owner, blocked, kept, synced, sending}),
      // Version 1 had one list for the device: the signed-out one, which
      // moves to the account signed in now, or to the next one.
      migrate: persisted => persisted as ReflectionBlocksData,
      // The saved lists can be read late (services/rehydrateOnForeground).
      // Whoever blocked someone meanwhile is known once `followAccount` runs.
      merge: (persisted, current) => {
        const saved: ReflectionBlocksData = {
          owner: null,
          blocked: [],
          kept: {},
          synced: {},
          sending: {},
          ...(persisted as Partial<ReflectionBlocksData> | undefined),
        };
        if (current.blocked.length === 0) return {...current, ...saved};
        return {
          ...current,
          ...saved,
          ...(saved.owner === null
            ? {blocked: joined(saved.blocked, current.blocked)}
            : {
                kept: {
                  ...saved.kept,
                  [SIGNED_OUT]: joined(
                    saved.kept[SIGNED_OUT] ?? [],
                    current.blocked,
                  ),
                },
              }),
        };
      },
    },
  ),
);

/** `state` with the list of `owner` in force. */
function switchedTo(
  state: ReflectionBlocksData,
  owner: string | null,
): Partial<ReflectionBlocksData> {
  if (owner === state.owner && !state.kept[SIGNED_OUT]) return {};
  const lists = {...state.kept, [state.owner ?? SIGNED_OUT]: state.blocked};
  const own = lists[owner ?? SIGNED_OUT] ?? [];
  const blocked = owner === null ? own : joined(own, lists[SIGNED_OUT] ?? []);
  delete lists[SIGNED_OUT];
  delete lists[owner ?? SIGNED_OUT];
  return {
    owner,
    blocked,
    kept: Object.fromEntries(
      Object.entries(lists).filter(([, list]) => list.length > 0),
    ),
  };
}

/**
 * Puts the list of the account signed in now in force. A session still being
 * restored or renewed keeps the list there is.
 */
function followAccount(): void {
  if (!useReflectionBlocksStore.persist.hasHydrated()) return;
  const {status, profile} = useBayaanAuthStore.getState();
  if (status === 'initializing' || status === 'signing_in') return;
  const owner =
    status === 'authenticated' ? (profile?.accountId ?? null) : null;
  const state = useReflectionBlocksStore.getState();
  const next = switchedTo(state, owner);
  if (Object.keys(next).length > 0) useReflectionBlocksStore.setState(next);
}

useBayaanAuthStore.subscribe(followAccount);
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
