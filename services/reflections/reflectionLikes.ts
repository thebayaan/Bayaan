// @ai-generated
/**
 * The signed-in reader's likes on QuranReflect posts, shared by the inline
 * card and the popup so both show the same heart.
 *
 * - The backend counts every post id of a liked lookup as one of the 60
 *   units a minute it allows a session. Cards ask passively: batched over
 *   BATCH_WINDOW_MS in requests of up to MAX_LIKED_IDS posts, at most
 *   PASSIVE_IDS_PER_MINUTE posts a minute, and none for a minute after a
 *   429, so passive lookups never use up what taps need. A tap asks at once
 *   for its own post only; a tap that joined a passive request that failed
 *   is asked again on its own. A post whose state the backend could not
 *   look up stays unknown, and a tap on it fails rather than guess.
 * - A tap changes the heart at once (optimistic) and is sent in the
 *   background, one request per post at a time. Only the newest tap is
 *   sent next, and QuranReflect's answer to it is final: a request is
 *   repeated only for a newer tap, never because the answer differed. A
 *   failure puts back what QuranReflect last confirmed; when the answer was
 *   lost (a timeout, a dropped connection, a 5xx) the liked state is read
 *   again first, since the like may have been saved.
 * - The shown count is the feed's count, corrected by the reader's own
 *   change while the feed count is the one that change was based on. A
 *   refreshed feed has its own count, which already includes the change.
 *
 * - A card that leaves the screen drops its queued passive lookup, so the
 *   posts on screen are not left waiting behind posts scrolled past.
 *
 * State is kept for the session in memory only. Another account (or
 * signing out) starts over: entries, queued lookups and sends are dropped,
 * and answers that arrive for the previous session are ignored. A tap whose
 * own request signed the reader out (the backend refused the session) fails
 * with that error, so the reader is asked to sign in, not left with a heart
 * that quietly flips back.
 */
import {create} from 'zustand';
import {
  useBayaanAuthStore,
  type BayaanAuthStatus,
} from '@/store/bayaanAuthStore';
import {
  MAX_LIKED_IDS,
  ReflectActionError,
  reflectionInteractions,
  writeMayHaveLanded,
  type ReflectionInteractions,
} from './reflectionInteractions';

const BATCH_WINDOW_MS = 120;
const RATE_WINDOW_MS = 60_000;
/** A third of the backend's 60 units (post ids) a minute per session. */
export const PASSIVE_IDS_PER_MINUTE = 20;

export interface LikeEntry {
  /** What QuranReflect had when `baseCount` was counted. */
  initial: boolean;
  /** What the heart shows. */
  liked: boolean;
  /** The feed count the reader's change is based on; unset until a tap. */
  baseCount?: number;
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
  /** Counts resets: a card asks again once it changes. */
  generation: number;
  reset: () => void;
}

export const useReflectionLikesStore = create<LikesState>(set => ({
  entries: {},
  sending: {},
  passiveStopped: false,
  generation: 0,
  reset: () =>
    set(state => ({
      entries: {},
      sending: {},
      passiveStopped: false,
      generation: state.generation + 1,
    })),
}));

/** The count to show for a post the feed counted `feedCount` likes on. */
export function shownLikeCount(
  feedCount: number,
  entry: LikeEntry | undefined,
): number {
  if (!entry) return feedCount;
  // A newer feed than the change was based on has counted it already.
  if (entry.baseCount !== undefined && entry.baseCount !== feedCount) {
    return feedCount;
  }
  return Math.max(0, feedCount + Number(entry.liked) - Number(entry.initial));
}

export interface ReflectionLikes {
  /**
   * Asks passively for a post's liked state unless it is known or asked.
   * Returns a cancel for when the card leaves: a lookup not sent yet is
   * dropped once no card wants it and no tap waits for it.
   */
  request(postId: string): () => void;
  /** Resolves with the post's liked state, asking for it at once if needed. */
  ensure(postId: string): Promise<boolean>;
  /**
   * Shows `liked` at once and sends it. Resolves true once QuranReflect
   * saved a change to this tap's state; false when nothing changed, a newer
   * tap or a new session replaced it, or QuranReflect kept another state.
   * Rejects when it could not be saved (the heart is put back).
   * `feedCount` is the like count the card shows from its feed.
   */
  setLiked(
    postId: string,
    liked: boolean,
    feedCount?: number,
  ): Promise<boolean>;
}

/** Callers of a session that ended. */
class LikesResetError extends Error {}

interface Caller {
  resolve: (liked: boolean) => void;
  reject: (cause: unknown) => void;
}

interface TapCaller {
  tap: number;
  resolve: (saved: boolean) => void;
  reject: (cause: unknown) => void;
}

/** One post's sends, one at a time. */
interface PostQueue {
  /** What QuranReflect had when the queue started. */
  start: boolean;
  /** The newest tap's state. */
  wanted: boolean;
  /** What QuranReflect last confirmed. */
  confirmed: boolean;
  /** The newest tap. */
  tap: number;
  /** The tap whose state was sent last (0: none yet). */
  sentTap: number;
  callers: TapCaller[];
  /** Its session ended: it must not touch the store again. */
  dead: boolean;
}

export function createReflectionLikes(
  api: Pick<ReflectionInteractions, 'getLiked' | 'setLiked'>,
  options: {batchWindowMs?: number; now?: () => number} = {},
): ReflectionLikes {
  const windowMs = options.batchWindowMs ?? BATCH_WINDOW_MS;
  const now = options.now ?? Date.now;
  const store = useReflectionLikesStore;
  let activeIds: string[] = [];
  let passiveIds: string[] = [];
  let timer: ReturnType<typeof setTimeout> | null = null;
  let timerAt = 0;
  /** Posts asked for and not answered yet, with who waits for them. */
  let waiting = new Map<string, Caller[]>();
  const queues = new Map<string, PostQueue>();
  /** The passive lookups of the last minute: when, and how many posts. */
  let passiveSent: Array<{at: number; count: number}> = [];
  let pausedUntil = 0;
  let taps = 0;
  /** How many cards want each queued passive lookup. */
  let wanted = new Map<string, number>();

  // A reset drops everything of the session that ended.
  store.subscribe((state, previous) => {
    if (state.generation === previous.generation) return;
    if (timer) clearTimeout(timer);
    timer = null;
    activeIds = [];
    passiveIds = [];
    const callers = waiting;
    waiting = new Map();
    for (const list of callers.values()) {
      for (const caller of list) caller.reject(new LikesResetError());
    }
    // A send's callers are settled by drain once its request ends: a
    // request that itself ended the session (the backend refused it) tells
    // them so.
    for (const queue of queues.values()) queue.dead = true;
    queues.clear();
    wanted = new Map();
    passiveSent = [];
    pausedUntil = 0;
  });

  function schedule(delayMs: number) {
    const at = now() + delayMs;
    if (timer && timerAt <= at) return;
    if (timer) clearTimeout(timer);
    timerAt = at;
    timer = setTimeout(flush, delayMs);
  }

  function settle(postId: string, result: boolean | {error: unknown}) {
    const callers = waiting.get(postId) ?? [];
    waiting.delete(postId);
    for (const caller of callers) {
      if (typeof result === 'boolean') caller.resolve(result);
      else caller.reject(result.error);
    }
  }

  /** Drops the queued passive lookups: they would only be refused too. */
  function dropPassive() {
    // No tap waits for them: a tap moves its post to the active ones.
    for (const id of passiveIds) waiting.delete(id);
    passiveIds = [];
    wanted.clear();
  }

  function pause() {
    pausedUntil = now() + RATE_WINDOW_MS;
  }

  function flush() {
    timer = null;
    const generation = store.getState().generation;
    const at = now();
    passiveSent = passiveSent.filter(sent => at - sent.at < RATE_WINDOW_MS);
    let batch: string[];
    let passive = false;
    if (activeIds.length > 0) {
      // A tap asks for its own post only: every id costs the session a unit.
      batch = activeIds.splice(0, 1);
    } else if (passiveIds.length > 0) {
      const left =
        PASSIVE_IDS_PER_MINUTE -
        passiveSent.reduce((sum, sent) => sum + sent.count, 0);
      const freeAt = Math.max(
        pausedUntil,
        left > 0 ? 0 : passiveSent[0].at + RATE_WINDOW_MS,
      );
      if (freeAt > at) {
        schedule(freeAt - at);
        return;
      }
      batch = passiveIds.splice(0, Math.min(MAX_LIKED_IDS, left));
      for (const id of batch) wanted.delete(id);
      passive = true;
      passiveSent.push({at, count: batch.length});
    } else {
      return;
    }
    if (activeIds.length > 0 || passiveIds.length > 0) schedule(0);
    api.getLiked(batch).then(
      liked => {
        if (store.getState().generation !== generation) return;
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
          // Left out: the lookup failed upstream. Unknown is not "not
          // liked", so a tap waiting for it fails instead of guessing.
          settle(
            id,
            entry
              ? entry.liked
              : {error: new ReflectActionError('unavailable')},
          );
        }
      },
      error => {
        if (store.getState().generation !== generation) return;
        if (error instanceof ReflectActionError) {
          if (error.needsSignIn) {
            store.setState({passiveStopped: true});
            dropPassive();
          }
          if (error.code === 'rate_limited') pause();
        }
        for (const id of batch) {
          if (passive && (waiting.get(id)?.length ?? 0) > 0) {
            // A tap joined this passive lookup: ask again for the tap.
            activeIds.push(id);
            continue;
          }
          settle(id, {error});
        }
        if (activeIds.length > 0) schedule(0);
      },
    );
  }

  const noCancel = () => undefined;

  function request(postId: string): () => void {
    const state = store.getState();
    if (state.entries[postId] || state.passiveStopped) return noCancel;
    if (waiting.has(postId)) {
      // Only a queued passive lookup can be dropped again.
      if (!wanted.has(postId)) return noCancel;
    } else {
      waiting.set(postId, []);
      passiveIds.push(postId);
      schedule(windowMs);
    }
    wanted.set(postId, (wanted.get(postId) ?? 0) + 1);
    const generation = state.generation;
    let cancelled = false;
    return () => {
      if (cancelled || store.getState().generation !== generation) return;
      cancelled = true;
      const count = (wanted.get(postId) ?? 0) - 1;
      if (count > 0) {
        wanted.set(postId, count);
        return;
      }
      wanted.delete(postId);
      const queued = passiveIds.indexOf(postId);
      if (queued < 0 || (waiting.get(postId)?.length ?? 0) > 0) return;
      passiveIds.splice(queued, 1);
      waiting.delete(postId);
    };
  }

  function ensure(postId: string): Promise<boolean> {
    const entry = store.getState().entries[postId];
    if (entry) return Promise.resolve(entry.liked);
    return new Promise((resolve, reject) => {
      const callers = waiting.get(postId);
      if (callers) {
        callers.push({resolve, reject});
        const queued = passiveIds.indexOf(postId);
        if (queued >= 0) {
          passiveIds.splice(queued, 1);
          wanted.delete(postId);
          activeIds.push(postId);
          schedule(0);
        }
        return;
      }
      waiting.set(postId, [{resolve, reject}]);
      activeIds.push(postId);
      schedule(0);
    });
  }

  function show(postId: string, liked: boolean) {
    store.setState(state => {
      const current = state.entries[postId];
      return {
        entries: {
          ...state.entries,
          [postId]: current ? {...current, liked} : {initial: liked, liked},
        },
      };
    });
  }

  /** A tap's heart, with the feed count its change is based on. */
  function showTap(
    postId: string,
    liked: boolean,
    shownBefore: boolean,
    feedCount: number | undefined,
  ) {
    store.setState(state => {
      const current = state.entries[postId] ?? {
        initial: shownBefore,
        liked: shownBefore,
      };
      let {initial, baseCount} = current;
      if (feedCount !== undefined) {
        // A newer feed counted the state the heart showed before this tap.
        if (baseCount !== undefined && baseCount !== feedCount) {
          initial = current.liked;
        }
        baseCount = feedCount;
      }
      return {
        entries: {
          ...state.entries,
          [postId]: {
            initial,
            liked,
            ...(baseCount !== undefined ? {baseCount} : {}),
          },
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

  /**
   * A send whose session ended while its request ran: its callers get the
   * request's own sign-in error (it signed the reader out), else false.
   */
  function endDead(queue: PostQueue, error: unknown): void {
    const callers = queue.callers;
    queue.callers = [];
    const signIn = error instanceof ReflectActionError && error.needsSignIn;
    for (const caller of callers) {
      if (signIn) caller.reject(error);
      else caller.resolve(false);
    }
  }

  async function drain(postId: string, queue: PostQueue): Promise<void> {
    let failure: unknown = null;
    setSending(postId, true);
    // Send the newest tap until QuranReflect has answered it; repeat only
    // for a tap newer than the one sent.
    while (
      !queue.dead &&
      queue.wanted !== queue.confirmed &&
      queue.sentTap !== queue.tap
    ) {
      const next = queue.wanted;
      queue.sentTap = queue.tap;
      try {
        const answer = await api.setLiked(postId, next);
        if (queue.dead) return endDead(queue, null);
        queue.confirmed = answer;
        failure = null;
      } catch (error) {
        if (queue.dead) return endDead(queue, error);
        failure = error;
        if (error instanceof ReflectActionError) {
          if (error.code === 'rate_limited') pause();
        }
        if (writeMayHaveLanded(error)) {
          // Its answer was lost (a timeout, a dropped connection, a 5xx): it
          // may have been saved, so read it back instead of guessing.
          const reread = await api.getLiked([postId]).catch(() => null);
          if (queue.dead) return endDead(queue, null);
          const value = reread?.[postId];
          if (typeof value === 'boolean') queue.confirmed = value;
        }
      }
    }
    if (queue.dead) return endDead(queue, null);
    if (queues.get(postId) === queue) queues.delete(postId);
    setSending(postId, false);
    show(postId, queue.confirmed);
    const saved =
      queue.wanted === queue.confirmed && queue.confirmed !== queue.start;
    for (const caller of queue.callers) {
      if (caller.tap !== queue.tap) caller.resolve(false);
      else if (queue.wanted === queue.confirmed) caller.resolve(saved);
      else if (failure !== null) caller.reject(failure);
      else caller.resolve(false); // QuranReflect kept another state.
    }
    queue.callers = [];
  }

  async function setLiked(
    postId: string,
    liked: boolean,
    feedCount?: number,
  ): Promise<boolean> {
    const generation = store.getState().generation;
    let before: boolean;
    try {
      // The count needs what QuranReflect had before the first change.
      before = await ensure(postId);
    } catch (error) {
      if (error instanceof LikesResetError) return false;
      throw error;
    }
    if (store.getState().generation !== generation) return false;
    const shownBefore = store.getState().entries[postId]?.liked ?? before;
    showTap(postId, liked, shownBefore, feedCount);
    const tap = ++taps;
    const running = queues.get(postId);
    if (running) {
      // The running send takes the newest tap when its request ends.
      running.wanted = liked;
      running.tap = tap;
      return new Promise((resolve, reject) =>
        running.callers.push({tap, resolve, reject}),
      );
    }
    if (liked === shownBefore) return false;
    const queue: PostQueue = {
      start: shownBefore,
      wanted: liked,
      confirmed: shownBefore,
      tap,
      sentTap: 0,
      callers: [],
      dead: false,
    };
    // Registered before any request starts, so a tap arriving meanwhile
    // joins it, and a queue that ended is never left behind.
    queues.set(postId, queue);
    const result = new Promise<boolean>((resolve, reject) =>
      queue.callers.push({tap, resolve, reject}),
    );
    drain(postId, queue).catch(error => {
      if (queue.dead) return endDead(queue, error);
      if (queues.get(postId) === queue) queues.delete(postId);
      setSending(postId, false);
      show(postId, queue.confirmed);
      for (const caller of queue.callers) caller.reject(error);
      queue.callers = [];
    });
    return result;
  }

  return {request, ensure, setLiked};
}

export const reflectionLikes = createReflectionLikes(reflectionInteractions);

/** The account whose session this is, or null when none is signed in. */
function sessionAccount(state: {
  status: BayaanAuthStatus;
  profile: {accountId: string} | null;
}): string | null {
  return state.status === 'authenticated'
    ? (state.profile?.accountId ?? null)
    : null;
}

// Another account, or signing out, starts over. A new profile object for
// the same account (a restore, a name change) keeps the hearts; a new
// session of the same account resets through resetReflectionLikes().
useBayaanAuthStore.subscribe((state, previous) => {
  if (sessionAccount(state) !== sessionAccount(previous)) {
    useReflectionLikesStore.getState().reset();
  }
});

/** Starts over for a new session of the same account (e.g. new scopes). */
export function resetReflectionLikes(): void {
  useReflectionLikesStore.getState().reset();
}
