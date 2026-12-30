// @ai-generated
/**
 * Likes: the heart changes at once and rolls back when QuranReflect could
 * not save it, taps on a post are sent one at a time and only for a newer
 * tap, liked state is asked in batches within a passive budget, a reset
 * drops the session that ended, and the shown count never counts the
 * reader's change twice.
 */
jest.mock('../reflectionInteractions', () => {
  const actual = jest.requireActual('../reflectionInteractions');
  return {...actual, reflectionInteractions: {}};
});
jest.mock('@/store/bayaanAuthStore', () => ({
  useBayaanAuthStore: {subscribe: jest.fn()},
}));

import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {MAX_LIKED_IDS, ReflectActionError} from '../reflectionInteractions';
import {
  createReflectionLikes,
  PASSIVE_IDS_PER_MINUTE,
  shownLikeCount,
  useReflectionLikesStore,
} from '../reflectionLikes';

function api(initial: Record<string, boolean> = {}) {
  return {
    getLiked: jest.fn(async (ids: string[]) =>
      Object.fromEntries(ids.map(id => [id, initial[id] ?? false])),
    ),
    setLiked: jest.fn(async (_id: string, liked: boolean) => liked),
  };
}

/** A promise the test settles itself. */
function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (error: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return {promise, resolve, reject};
}

const entry = (id: string) => useReflectionLikesStore.getState().entries[id];
const tick = () => new Promise(resolve => setTimeout(resolve, 0));

beforeEach(() => {
  useReflectionLikesStore.getState().reset();
});

describe('reflectionLikes', () => {
  it('asks for every post requested within the window in one request', async () => {
    const backend = api({b: true});
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    likes.request('a');
    likes.request('b');
    likes.request('a');
    await tick();
    expect(backend.getLiked).toHaveBeenCalledTimes(1);
    expect([...backend.getLiked.mock.calls[0][0]].sort()).toEqual(['a', 'b']);
    expect(entry('a')).toEqual({initial: false, liked: false});
    await expect(likes.ensure('b')).resolves.toBe(true);
    expect(backend.getLiked).toHaveBeenCalledTimes(1);
  });

  it('splits a large batch into requests of at most 10 posts', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    const ids = Array.from({length: 12}, (_, i) => String(i));
    ids.forEach(id => likes.request(id));
    await tick();
    await tick();
    expect(backend.getLiked.mock.calls.map(call => call[0].length)).toEqual([
      MAX_LIKED_IDS,
      2,
    ]);
  });

  it('asks for a tapped post on its own, leaving the passive ones queued', async () => {
    const backend = api({b: true});
    const likes = createReflectionLikes(backend, {batchWindowMs: 50});
    likes.request('a');
    likes.request('c');
    await expect(likes.ensure('b')).resolves.toBe(true);
    expect(backend.getLiked.mock.calls[0]).toEqual([['b']]);
    // The passive posts go in their own request.
    await new Promise(resolve => setTimeout(resolve, 60));
    expect(backend.getLiked.mock.calls.slice(1)).toEqual([[['a', 'c']]]);
  });

  it('keeps a post whose lookup failed upstream unknown, and fails a tap on it', async () => {
    const backend = api();
    backend.getLiked.mockResolvedValueOnce({});
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await expect(likes.setLiked('a', true)).rejects.toMatchObject({
      code: 'unavailable',
    });
    expect(entry('a')).toBeUndefined();
    expect(backend.setLiked).not.toHaveBeenCalled();
  });

  it('shows a like at once and keeps it once saved', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    const saving = likes.setLiked('a', true);
    await Promise.resolve();
    expect(entry('a')?.liked).toBe(true);
    await expect(saving).resolves.toBe(true);
    expect(entry('a')).toEqual({initial: false, liked: true});
    expect(backend.setLiked).toHaveBeenCalledWith('a', true);
  });

  it('rolls back when the like could not be saved', async () => {
    const backend = api();
    backend.setLiked.mockRejectedValueOnce(new ReflectActionError('network'));
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    await expect(likes.setLiked('a', true)).rejects.toMatchObject({
      code: 'network',
    });
    expect(entry('a')?.liked).toBe(false);
  });

  it('sends only the last wanted state after fast taps', async () => {
    const backend = api();
    const held = deferred<boolean>();
    backend.setLiked.mockImplementationOnce(() => held.promise);
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    const first = likes.setLiked('a', true);
    await tick();
    const second = likes.setLiked('a', false);
    const third = likes.setLiked('a', true);
    await tick();
    held.resolve(true);
    // Only the newest tap counts as the saved one (one like event).
    await expect(Promise.all([first, second, third])).resolves.toEqual([
      false,
      false,
      true,
    ]);
    // true was being sent; false then true again leaves nothing to send.
    expect(backend.setLiked).toHaveBeenCalledTimes(1);
    expect(entry('a')?.liked).toBe(true);
  });

  it('sends again only for a newer tap', async () => {
    const backend = api();
    const held = deferred<boolean>();
    backend.setLiked.mockImplementationOnce(() => held.promise);
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    const like = likes.setLiked('a', true);
    await tick();
    const unlike = likes.setLiked('a', false);
    await tick();
    held.resolve(true);
    await expect(Promise.all([like, unlike])).resolves.toEqual([false, false]);
    expect(backend.setLiked.mock.calls).toEqual([
      ['a', true],
      ['a', false],
    ]);
    expect(entry('a')?.liked).toBe(false);
  });

  it("accepts QuranReflect's answer instead of sending again while it disagrees", async () => {
    const backend = api();
    backend.setLiked.mockResolvedValue(false);
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    await expect(likes.setLiked('a', true)).resolves.toBe(false);
    expect(backend.setLiked).toHaveBeenCalledTimes(1);
    expect(entry('a')?.liked).toBe(false);
  });

  it('leaves no finished send behind when a tap needs no change', async () => {
    const backend = api({a: true});
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    // The heart was unknown: the tap wanted a like that already exists.
    await expect(likes.setLiked('a', true)).resolves.toBe(false);
    expect(backend.setLiked).not.toHaveBeenCalled();
    // A later tap is sent, not swallowed by a stale send.
    await expect(likes.setLiked('a', false)).resolves.toBe(true);
    expect(backend.setLiked).toHaveBeenCalledWith('a', false);
    expect(entry('a')?.liked).toBe(false);
  });

  it('reads the state back after a timeout: saved counts as saved', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    backend.setLiked.mockRejectedValueOnce(new ReflectActionError('timeout'));
    backend.getLiked.mockResolvedValueOnce({a: true});
    await expect(likes.setLiked('a', true)).resolves.toBe(true);
    expect(backend.setLiked).toHaveBeenCalledTimes(1);
    expect(entry('a')?.liked).toBe(true);
  });

  it('rolls back after a timeout only once the read-back says it was not saved', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    backend.setLiked.mockRejectedValueOnce(new ReflectActionError('timeout'));
    backend.getLiked.mockResolvedValueOnce({a: false});
    await expect(likes.setLiked('a', true)).rejects.toMatchObject({
      code: 'timeout',
    });
    expect(backend.setLiked).toHaveBeenCalledTimes(1);
    expect(entry('a')?.liked).toBe(false);
  });

  // @ai-start
  it.each([
    ['a dropped connection', new ReflectActionError('network')],
    ['a 5xx', new ReflectActionError('unavailable', 502)],
    ['an unreadable answer', new ReflectActionError('unavailable')],
  ])(
    'reads the state back after %s: saved counts as saved',
    async (_, lost) => {
      const backend = api();
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      await likes.ensure('a');
      backend.setLiked.mockRejectedValueOnce(lost);
      backend.getLiked.mockResolvedValueOnce({a: true});
      // True once: the like event is sent for it.
      await expect(likes.setLiked('a', true)).resolves.toBe(true);
      expect(backend.setLiked).toHaveBeenCalledTimes(1);
      expect(entry('a')?.liked).toBe(true);
    },
  );

  it('does not read the state back after a refusal', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    // QuranReflect refused the reader's token: nothing was written.
    backend.setLiked.mockRejectedValueOnce(
      new ReflectActionError('unavailable', 401),
    );
    await expect(likes.setLiked('a', true)).rejects.toMatchObject({
      code: 'unavailable',
    });
    expect(backend.getLiked).toHaveBeenCalledTimes(1);
    expect(entry('a')?.liked).toBe(false);
  });
  // @ai-end

  it('stops passive requests after a sign-in failure', async () => {
    const backend = api();
    backend.getLiked.mockRejectedValueOnce(
      new ReflectActionError('scope_required', 403),
    );
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await expect(likes.ensure('a')).rejects.toMatchObject({
      code: 'scope_required',
    });
    expect(useReflectionLikesStore.getState().passiveStopped).toBe(true);
    likes.request('b');
    await new Promise(resolve => setTimeout(resolve, 5));
    expect(backend.getLiked).toHaveBeenCalledTimes(1);
  });

  it('drops the passive lookups still queued when the session lacks the scopes', async () => {
    const backend = api({a: true});
    backend.getLiked.mockRejectedValueOnce(
      new ReflectActionError('scope_required', 403),
    );
    const likes = createReflectionLikes(backend, {batchWindowMs: 10});
    likes.request('a');
    likes.request('b');
    // A tap on another post is refused while those two wait.
    await expect(likes.ensure('c')).rejects.toMatchObject({
      code: 'scope_required',
    });
    await new Promise(resolve => setTimeout(resolve, 30));
    expect(backend.getLiked.mock.calls).toEqual([[['c']]]);
    // A new session asks for them again.
    useReflectionLikesStore.getState().reset();
    likes.request('a');
    await new Promise(resolve => setTimeout(resolve, 30));
    expect(backend.getLiked.mock.calls.slice(1)).toEqual([[['a']]]);
    expect(entry('a')?.liked).toBe(true);
  });

  it('asks again for a tap that joined a passive lookup that failed', async () => {
    const backend = api({a: true});
    backend.getLiked.mockRejectedValueOnce(
      new ReflectActionError('rate_limited', 429),
    );
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    likes.request('a');
    await tick();
    // The tap joins the passive request already on its way.
    const asked = likes.ensure('a');
    await expect(asked).resolves.toBe(true);
    expect(backend.getLiked).toHaveBeenCalledTimes(2);
  });

  describe('after a reset (another account)', () => {
    it('drops a liked answer that arrives for the previous session', async () => {
      const backend = api();
      const answer = deferred<Record<string, boolean>>();
      backend.getLiked.mockImplementationOnce(() => answer.promise);
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      const asked = likes.ensure('a').catch(() => 'dropped');
      await tick();
      useReflectionLikesStore.getState().reset();
      answer.resolve({a: true});
      await expect(asked).resolves.toBe('dropped');
      expect(entry('a')).toBeUndefined();
      // The new session asks again.
      await expect(likes.ensure('a')).resolves.toBe(false);
      expect(backend.getLiked).toHaveBeenCalledTimes(2);
    });

    it('drops a send of the previous session without touching the new one', async () => {
      const backend = api();
      const held = deferred<boolean>();
      backend.setLiked.mockImplementationOnce(() => held.promise);
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      await likes.ensure('a');
      const saving = likes.setLiked('a', true);
      await tick();
      useReflectionLikesStore.getState().reset();
      held.resolve(true);
      await expect(saving).resolves.toBe(false);
      expect(useReflectionLikesStore.getState()).toMatchObject({
        entries: {},
        sending: {},
      });
      // A tap in the new session starts its own send.
      await expect(likes.setLiked('a', true)).resolves.toBe(true);
      expect(backend.setLiked).toHaveBeenCalledTimes(2);
    });

    // @ai-start
    it('fails a tap whose own request ended the session, so the reader is asked to sign in', async () => {
      const backend = api();
      const refused = new ReflectActionError('signed_out', 401);
      backend.setLiked.mockImplementationOnce(async () => {
        // The backend refused the session: forgetting it resets the likes
        // before the request fails.
        useReflectionLikesStore.getState().reset();
        throw refused;
      });
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      await likes.ensure('a');
      await expect(likes.setLiked('a', true)).rejects.toBe(refused);
      expect(useReflectionLikesStore.getState()).toMatchObject({
        entries: {},
        sending: {},
      });
    });
    // @ai-end

    it('counts resets, so cards know to ask again', () => {
      const before = useReflectionLikesStore.getState().generation;
      useReflectionLikesStore.getState().reset();
      expect(useReflectionLikesStore.getState().generation).toBe(before + 1);
    });
  });

  // @ai-start
  describe('a card that leaves', () => {
    it('drops its lookup before it is sent', async () => {
      jest.useFakeTimers();
      try {
        const backend = api();
        const likes = createReflectionLikes(backend, {batchWindowMs: 100});
        const cancelA = likes.request('a');
        likes.request('b');
        cancelA();
        await jest.advanceTimersByTimeAsync(200);
        expect(backend.getLiked.mock.calls).toEqual([[['b']]]);
        // Asked again later, it is a new lookup.
        likes.request('a');
        await jest.advanceTimersByTimeAsync(200);
        expect(backend.getLiked.mock.calls.at(-1)).toEqual([['a']]);
      } finally {
        jest.useRealTimers();
      }
    });

    it('keeps a lookup another card or a tap still waits for', async () => {
      jest.useFakeTimers();
      try {
        const backend = api({b: true});
        const likes = createReflectionLikes(backend, {batchWindowMs: 100});
        const first = likes.request('a');
        likes.request('a');
        first();
        const cancelB = likes.request('b');
        const tap = likes.ensure('b');
        cancelB();
        // A cancel twice, or after a reset, changes nothing.
        first();
        await jest.advanceTimersByTimeAsync(200);
        const asked = backend.getLiked.mock.calls.flatMap(call => call[0]);
        expect(asked.sort()).toEqual(['a', 'b']);
        await expect(tap).resolves.toBe(true);
      } finally {
        jest.useRealTimers();
      }
    });

    it('ignores a cancel from before a reset', async () => {
      jest.useFakeTimers();
      try {
        const backend = api();
        const likes = createReflectionLikes(backend, {batchWindowMs: 100});
        const old = likes.request('a');
        useReflectionLikesStore.getState().reset();
        likes.request('a');
        old();
        await jest.advanceTimersByTimeAsync(200);
        expect(backend.getLiked.mock.calls).toEqual([[['a']]]);
      } finally {
        jest.useRealTimers();
      }
    });
  });
  // @ai-end

  describe('the passive budget', () => {
    afterEach(() => {
      jest.useRealTimers();
    });

    it('asks for at most the budget of passive posts a minute, and a tap at once', async () => {
      jest.useFakeTimers();
      const backend = api();
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      const ids = Array.from(
        {length: PASSIVE_IDS_PER_MINUTE + 5},
        (_, i) => `p${i}`,
      );
      ids.forEach(id => likes.request(id));
      await jest.advanceTimersByTimeAsync(1_000);
      const asked = () =>
        backend.getLiked.mock.calls.reduce(
          (sum, call) => sum + call[0].length,
          0,
        );
      // Posts, not requests, count against the budget.
      expect(asked()).toBe(PASSIVE_IDS_PER_MINUTE);
      const calls = backend.getLiked.mock.calls.length;
      // A tap is not held back by the budget, and asks for its post only.
      const tap = likes.ensure('tapped');
      await jest.advanceTimersByTimeAsync(0);
      await expect(tap).resolves.toBe(false);
      expect(backend.getLiked.mock.calls.at(-1)?.[0]).toEqual(['tapped']);
      expect(backend.getLiked).toHaveBeenCalledTimes(calls + 1);
      // The rest goes once the minute is over.
      await jest.advanceTimersByTimeAsync(60_000);
      expect(asked()).toBe(PASSIVE_IDS_PER_MINUTE + 5 + 1);
    });

    it('pauses passive lookups for a minute after a 429', async () => {
      jest.useFakeTimers();
      const backend = api();
      backend.getLiked.mockRejectedValueOnce(
        new ReflectActionError('rate_limited', 429),
      );
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      likes.request('a');
      await jest.advanceTimersByTimeAsync(0);
      expect(backend.getLiked).toHaveBeenCalledTimes(1);
      likes.request('b');
      await jest.advanceTimersByTimeAsync(30_000);
      expect(backend.getLiked).toHaveBeenCalledTimes(1);
      await jest.advanceTimersByTimeAsync(31_000);
      expect(backend.getLiked).toHaveBeenCalledTimes(2);
    });
  });

  describe('the shown count', () => {
    it('corrects the feed count by the reader own change only', () => {
      expect(shownLikeCount(5, undefined)).toBe(5);
      expect(shownLikeCount(5, {initial: false, liked: true})).toBe(6);
      expect(shownLikeCount(5, {initial: true, liked: false})).toBe(4);
      expect(shownLikeCount(5, {initial: true, liked: true})).toBe(5);
      expect(shownLikeCount(0, {initial: true, liked: false})).toBe(0);
    });

    it('shows a refreshed feed count as it is: it already counts the change', () => {
      const liked = {initial: false, liked: true, baseCount: 5};
      expect(shownLikeCount(5, liked)).toBe(6);
      expect(shownLikeCount(6, liked)).toBe(6);
    });

    it('bases a tap on the newer feed count it was made on', async () => {
      const backend = api();
      const likes = createReflectionLikes(backend, {batchWindowMs: 0});
      await likes.ensure('a');
      await likes.setLiked('a', true, 5);
      expect(shownLikeCount(5, entry('a'))).toBe(6);
      // The feed refreshed with the like counted; then the reader unlikes.
      await likes.setLiked('a', false, 6);
      expect(entry('a')).toEqual({initial: true, liked: false, baseCount: 6});
      expect(shownLikeCount(6, entry('a'))).toBe(5);
    });
  });
});

describe('the session reset', () => {
  // The module subscribed to the auth store when it was loaded.
  const onAuthChange = jest.mocked(useBayaanAuthStore.subscribe).mock
    .calls[0][0] as unknown as (
    state: {status: string; profile: {accountId: string} | null},
    previous: {status: string; profile: {accountId: string} | null},
  ) => void;
  const signedIn = (accountId: string) => ({
    status: 'authenticated',
    profile: {accountId},
  });

  it('keeps the hearts for a new profile object of the same account', () => {
    const before = useReflectionLikesStore.getState().generation;
    onAuthChange(signedIn('account-1'), signedIn('account-1'));
    expect(useReflectionLikesStore.getState().generation).toBe(before);
  });

  it('starts over for another account, or signing out', () => {
    const before = useReflectionLikesStore.getState().generation;
    onAuthChange(signedIn('account-2'), signedIn('account-1'));
    onAuthChange({status: 'signed_out', profile: null}, signedIn('account-2'));
    expect(useReflectionLikesStore.getState().generation).toBe(before + 2);
  });
});
