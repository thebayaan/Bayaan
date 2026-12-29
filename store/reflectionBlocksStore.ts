// @ai-generated
/**
 * QuranReflect authors the reader blocked on this device. Their reflections
 * and comments are hidden in Bayaan on this device only (device-only in
 * docs/architecture/sync-registry.md); Settings → Blocked users unblocks
 * them. Reporting is separate and goes to QuranReflect.
 *
 * Reflections name their author by handle (QuranReflect username) and
 * comments by id and handle, so an author matches on either: a block made
 * from a comment keeps working on that author's comments after a username
 * change.
 */
import {create} from 'zustand';
import {persist} from 'zustand/middleware';
import {persistStorage} from '@/utils/storage';

export interface BlockedAuthor {
  /** QuranReflect user id, when the block came from a comment. */
  id?: string;
  /** QuranReflect username. */
  handle: string;
  /** Display name when blocked, for the Settings list. */
  name: string;
  /** Epoch ms. */
  blockedAt: number;
}

export interface ReflectionAuthorRef {
  id?: string;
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
  author: {id?: string; handle: string},
) {
  if (blocked.id && author.id && blocked.id === author.id) return true;
  const handle = normalizedHandle(author.handle);
  return handle !== '' && normalizedHandle(blocked.handle) === handle;
}

/** An author can be blocked only when Bayaan can recognize them again. */
export function canBlockAuthor(author: {id?: string; handle: string}): boolean {
  return Boolean(author.id) || normalizedHandle(author.handle) !== '';
}

export function isAuthorBlocked(
  blocked: readonly BlockedAuthor[],
  author: {id?: string; handle: string},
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
            // Learn the id (or handle) the first block did not have.
            const merged: BlockedAuthor = {
              ...existing,
              id: existing.id ?? author.id,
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
                ...(author.id ? {id: author.id} : {}),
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
              entry.id !== author.id ||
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
  id?: string;
  handle: string;
}): boolean {
  return useReflectionBlocksStore(state =>
    isAuthorBlocked(state.blocked, author),
  );
}
