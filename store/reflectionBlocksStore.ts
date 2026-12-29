// @ai-generated
/**
 * QuranReflect authors the reader blocked on this device. Their reflections
 * and comments are hidden in Bayaan on this device only (device-only in
 * docs/architecture/sync-registry.md); Settings → Blocked users unblocks
 * them. Reporting is separate and goes to QuranReflect.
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
import {persistStorage} from '@/utils/storage';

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

interface ReflectionBlocksState {
  blocked: BlockedAuthor[];
  block: (author: ReflectionAuthorRef) => void;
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

export const useReflectionBlocksStore = create<ReflectionBlocksState>()(
  persist(
    set => ({
      blocked: [],
      block: author =>
        set(state => {
          if (!canBlockAuthor(author)) return state;
          const existing = state.blocked.find(entry => matches(entry, author));
          if (existing) {
            // Learn the key (or handle) the first block did not have.
            const merged: BlockedAuthor = {
              ...existing,
              key: existing.key ?? author.key,
              handle: existing.handle || author.handle,
            };
            return {
              blocked: state.blocked.map(entry =>
                entry === existing ? merged : entry,
              ),
            };
          }
          return {
            blocked: [
              ...state.blocked,
              {
                ...(author.key ? {key: author.key} : {}),
                handle: author.handle,
                name: author.name,
                blockedAt: Date.now(),
              },
            ],
          };
        }),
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
      version: 1,
      storage: persistStorage(),
      partialize: state => ({blocked: state.blocked}),
    },
  ),
);

/** Whether an author is blocked on this device (reactive). */
export function useIsAuthorBlocked(author: {
  key?: string;
  handle: string;
}): boolean {
  return useReflectionBlocksStore(state =>
    isAuthorBlocked(state.blocked, author),
  );
}
