// @ai-generated
/**
 * Likes: the heart changes at once and rolls back when QuranReflect could
 * not save it, fast taps send only what changed, liked state is asked in
 * batches, and the shown count follows the reader's own change.
 */
jest.mock('../reflectionInteractions', () => {
  const actual = jest.requireActual('../reflectionInteractions');
  return {...actual, reflectionInteractions: {}};
});
jest.mock('@/store/bayaanAuthStore', () => ({
  useBayaanAuthStore: {subscribe: jest.fn()},
}));

import {ReflectActionError} from '../reflectionInteractions';
import {
  createReflectionLikes,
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

const entry = (id: string) => useReflectionLikesStore.getState().entries[id];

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
    await expect(likes.ensure('b')).resolves.toBe(true);
    expect(backend.getLiked).toHaveBeenCalledTimes(1);
    expect(backend.getLiked).toHaveBeenCalledWith(['a', 'b']);
    expect(entry('a')).toEqual({initial: false, liked: false});
  });

  it('splits a large batch into requests of at most 10 posts', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    const ids = Array.from({length: 12}, (_, i) => String(i));
    await Promise.all(ids.map(id => likes.ensure(id)));
    expect(backend.getLiked.mock.calls.map(call => call[0].length)).toEqual([
      10, 2,
    ]);
  });

  it('shows a like at once and keeps it once saved', async () => {
    const backend = api();
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    const saving = likes.setLiked('a', true);
    await Promise.resolve();
    expect(entry('a')?.liked).toBe(true);
    await saving;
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
    let release!: () => void;
    backend.setLiked.mockImplementationOnce(
      (_id, liked) =>
        new Promise(resolve => {
          release = () => resolve(liked);
        }),
    );
    const likes = createReflectionLikes(backend, {batchWindowMs: 0});
    await likes.ensure('a');
    const first = likes.setLiked('a', true);
    await new Promise(resolve => setTimeout(resolve, 0));
    const second = likes.setLiked('a', false);
    const third = likes.setLiked('a', true);
    await new Promise(resolve => setTimeout(resolve, 0));
    release();
    await Promise.all([first, second, third]);
    // true was being sent; false then true again leaves nothing to send.
    expect(backend.setLiked).toHaveBeenCalledTimes(1);
    expect(entry('a')?.liked).toBe(true);
  });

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

  it('corrects the feed count by the reader own change only', () => {
    expect(shownLikeCount(5, undefined)).toBe(5);
    expect(shownLikeCount(5, {initial: false, liked: true})).toBe(6);
    expect(shownLikeCount(5, {initial: true, liked: false})).toBe(4);
    expect(shownLikeCount(5, {initial: true, liked: true})).toBe(5);
    expect(shownLikeCount(0, {initial: true, liked: false})).toBe(0);
  });
});
