// @ai-generated
/**
 * The signed-in reader's likes on QuranReflect posts, shared by the inline
 * card and the popup so both show the same heart.
 *
 * - Liked state is asked in batches: every card that asks within
 *   BATCH_WINDOW_MS goes out as one request of up to MAX_LIKED_IDS posts.
 * - A tap changes the heart at once (optimistic) and is sent in the
 *   background. Taps on one post are sent one after another, and only the
 *   last wanted state is sent, so fast taps cost one request at most; a
 *   failure puts back what QuranReflect last confirmed.
 * - The shown count is the feed's count, corrected by the reader's own
 *   change: the feed already counted a like that existed when it was read.
 *
 * State is kept for the session in memory only; signing out clears it.
 */
import {create} from 'zustand';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {
  MAX_LIKED_IDS,
  ReflectActionError,
  reflectionInteractions,
  type ReflectionInteractions,
} from './reflectionInteractions';

const BATCH_WINDOW_MS = 120;

interface LikeEntry {
  /** What QuranReflect said before this session changed anything. */
  initial: boolean;
  /** What the heart shows. */
  liked: boolean;
}

interface LikesState {
  entries: Record<string, LikeEntry>;
  /** Posts whose change is being sent. */
  sending: Record<string, true>;
  /**
   * The backend said this session cannot read likes (signed out, or the
   * scopes are missing): cards stop asking until the session changes.
   */
  passiveStopped: boolean;
  reset: () => void;
}

export const useReflectionLikesStore = create<LikesState>(set => ({
  entries: {},
  sending: {},
  passiveStopped: false,
  reset: () => set({entries: {}, sending: {}, passiveStopped: false}),
}));

/** The count to show for a post the feed counted `feedCount` likes on. */
export function shownLikeCount(
  feedCount: number,
  entry: LikeEntry | undefined,
): number {
  if (!entry) return feedCount;
  return Math.max(0, feedCount + Number(entry.liked) - Number(entry.initial));
}

export interface ReflectionLikes {
  /** Asks for a post's liked state unless it is known or asked already. */
  request(postId: string): void;
  /** Resolves with the post's liked state (asking for it if needed). */
  ensure(postId: string): Promise<boolean>;
  /** Shows `liked` at once and sends it; rejects when it could not be saved. */
  setLiked(postId: string, liked: boolean): Promise<void>;
}

export function createReflectionLikes(
  api: Pick<ReflectionInteractions, 'getLiked' | 'setLiked'>,
  options: {batchWindowMs?: number} = {},
): ReflectionLikes {
  const windowMs = options.batchWindowMs ?? BATCH_WINDOW_MS;
  const store = useReflectionLikesStore;
  let queued: string[] = [];
  let timer: ReturnType<typeof setTimeout> | null = null;
  const waiting = new Map<
    string,
    Array<{resolve: (liked: boolean) => void; reject: (cause: unknown) => void}>
  >();
  /** The last state the reader wants, per post, while one is being sent. */
  const wanted = new Map<string, boolean>();
  const chains = new Map<string, Promise<void>>();

  function settle(postId: string, result: boolean | {error: unknown}) {
    const callers = waiting.get(postId) ?? [];
    waiting.delete(postId);
    for (const caller of callers) {
      if (typeof result === 'boolean') caller.resolve(result);
      else caller.reject(result.error);
    }
  }

  function flush() {
    timer = null;
    const batch = queued.splice(0, MAX_LIKED_IDS);
    if (queued.length > 0) timer = setTimeout(flush, 0);
    if (batch.length === 0) return;
    api.getLiked(batch).then(
      liked => {
        store.setState(state => {
          const entries = {...state.entries};
          for (const id of batch) {
            // A tap while this was asked wins over the older answer.
            if (entries[id] || typeof liked[id] !== 'boolean') continue;
            entries[id] = {initial: liked[id], liked: liked[id]};
          }
          return {entries};
        });
        for (const id of batch) {
          const entry = store.getState().entries[id];
          settle(id, entry ? entry.liked : false);
        }
      },
      error => {
        if (error instanceof ReflectActionError && error.needsSignIn) {
          store.setState({passiveStopped: true});
        }
        for (const id of batch) settle(id, {error});
      },
    );
  }

  function enqueue(postId: string) {
    if (queued.includes(postId) || waiting.has(postId)) return;
    waiting.set(postId, waiting.get(postId) ?? []);
    queued.push(postId);
    timer ??= setTimeout(flush, windowMs);
  }

  function ensure(postId: string): Promise<boolean> {
    const entry = store.getState().entries[postId];
    if (entry) return Promise.resolve(entry.liked);
    return new Promise((resolve, reject) => {
      const callers = waiting.get(postId);
      if (callers) {
        callers.push({resolve, reject});
        return;
      }
      waiting.set(postId, [{resolve, reject}]);
      queued.push(postId);
      timer ??= setTimeout(flush, windowMs);
    });
  }

  function request(postId: string) {
    const state = store.getState();
    if (state.entries[postId] || state.passiveStopped) return;
    enqueue(postId);
  }

  function show(postId: string, liked: boolean, initial?: boolean) {
    store.setState(state => {
      const current = state.entries[postId];
      return {
        entries: {
          ...state.entries,
          [postId]: {initial: current?.initial ?? initial ?? liked, liked},
        },
      };
    });
  }

  function setSending(postId: string, on: boolean) {
    store.setState(state => {
      const sending = {...state.sending};
      if (on) sending[postId] = true;
      else delete sending[postId];
      return {sending};
    });
  }

  async function setLiked(postId: string, liked: boolean): Promise<void> {
    // The count needs what QuranReflect had before the first change.
    const before = await ensure(postId);
    const confirmedBefore = store.getState().entries[postId]?.liked ?? before;
    show(postId, liked, before);
    wanted.set(postId, liked);
    const previous = chains.get(postId);
    if (previous) {
      // The running send picks up the newest wanted state when it ends.
      return previous;
    }
    let confirmed = confirmedBefore;
    const run = (async () => {
      setSending(postId, true);
      try {
        while (wanted.has(postId) && wanted.get(postId) !== confirmed) {
          const next = wanted.get(postId)!;
          confirmed = await api.setLiked(postId, next);
        }
        wanted.delete(postId);
        show(postId, confirmed);
      } catch (error) {
        wanted.delete(postId);
        show(postId, confirmed);
        throw error;
      } finally {
        setSending(postId, false);
        chains.delete(postId);
      }
    })();
    chains.set(postId, run);
    return run;
  }

  return {request, ensure, setLiked};
}

export const reflectionLikes = createReflectionLikes(reflectionInteractions);

// A new session (another account, or the same one signed in again with
// more scopes) starts over: no hearts from the previous one.
useBayaanAuthStore.subscribe((state, previous) => {
  if (state.profile !== previous.profile || state.status !== previous.status) {
    useReflectionLikesStore.getState().reset();
  }
});
