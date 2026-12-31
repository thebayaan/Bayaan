// @ai-generated
/**
 * The reader's own author key: asked once per account and only when a
 * reflection has a key to compare, not asked again for a minute after a
 * failure, and forgotten for another account.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockGetOwnKey = jest.fn();

jest.mock('../reflectionInteractions', () => ({
  reflectionInteractions: {getOwnAuthorKey: () => mockGetOwnKey()},
}));
let mockAvailable = true;
jest.mock('@/hooks/useReflectionInteractionsAvailable', () => ({
  useReflectionInteractionsAvailable: () => mockAvailable,
}));

import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {
  createOwnAuthor,
  useIsOwnReflection,
  useOwnAuthorStore,
} from '../ownAuthor';

const mounted: TestRenderer.ReactTestRenderer[] = [];

beforeEach(() => {
  mockAvailable = true;
  mockGetOwnKey.mockReset();
  useBayaanAuthStore.getState().resetForTesting();
  useOwnAuthorStore.setState({account: null, key: null});
});

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
});

async function isOwn(author: {key?: string}) {
  const result: {current?: boolean | null} = {};
  function Probe() {
    result.current = useIsOwnReflection(author);
    return null;
  }
  await act(async () => {
    mounted.push(TestRenderer.create(<Probe />));
  });
  return result;
}

describe('useIsOwnReflection', () => {
  it("knows the reader's own reflections once the key is known", async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    mockGetOwnKey.mockResolvedValue('own-key');
    const own = await isOwn({key: 'own-key'});
    const other = await isOwn({key: 'other-key'});
    expect(own.current).toBe(true);
    expect(other.current).toBe(false);
    expect(mockGetOwnKey).toHaveBeenCalledTimes(1);
  });

  // @ai-start
  it('is unknown (null) until the key is known, then decides', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    let answer!: (key: string | null) => void;
    mockGetOwnKey.mockReturnValue(
      new Promise<string | null>(resolve => {
        answer = resolve;
      }),
    );
    const own = await isOwn({key: 'own-key'});
    expect(own.current).toBeNull();
    await act(async () => answer(null));
    // The backend has no key for this reader: nothing is theirs.
    expect(own.current).toBe(false);
  });

  it('stays unknown where the backend has the actions off', async () => {
    mockAvailable = false;
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    expect((await isOwn({key: 'own-key'})).current).toBeNull();
    expect(mockGetOwnKey).not.toHaveBeenCalled();
  });
  // @ai-end

  it('asks nothing for a reflection without a key, or signed out', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    expect((await isOwn({})).current).toBe(false);
    useBayaanAuthStore.getState().setSignedOut();
    expect((await isOwn({key: 'own-key'})).current).toBe(false);
    expect(mockGetOwnKey).not.toHaveBeenCalled();
  });

  it('forgets the key for another account', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    mockGetOwnKey.mockResolvedValue('own-key');
    const own = await isOwn({key: 'own-key'});
    expect(own.current).toBe(true);
    mockGetOwnKey.mockResolvedValue('second-key');
    await act(async () => {
      useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-2'});
    });
    expect(own.current).toBe(false);
    expect(useOwnAuthorStore.getState()).toEqual(
      expect.objectContaining({account: 'account-2', key: 'second-key'}),
    );
  });
});

describe("a block of the reader's own reflections", () => {
  it('is dropped, whether it was there before their key is known or came after', async () => {
    const blocks = () => useReflectionBlocksStore.getState();
    await useReflectionBlocksStore.persist.rehydrate();
    useReflectionBlocksStore.setState({owner: null, blocked: [], kept: {}});
    // From the old list of the whole phone, someone else's blocks.
    blocks().block({key: 'own-key', handle: 'me', name: 'Me'});
    blocks().block({key: 'other-key', handle: 'other', name: 'Other'});
    useReflectionBlocksStore.setState(state => ({
      blocked: state.blocked.map(entry => ({...entry, fromDeviceList: true})),
    }));
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    mockGetOwnKey.mockResolvedValue('own-key');
    await isOwn({key: 'other-key'});
    expect(blocks().blocked.map(entry => entry.key)).toEqual(['other-key']);
    act(() => {
      blocks().block({key: 'own-key', handle: 'me', name: 'Me'});
    });
    expect(blocks().blocked.map(entry => entry.key)).toEqual(['other-key']);
  });
});

describe('createOwnAuthor', () => {
  it('asks again only a minute after a failure', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    let now = 0;
    const api = {getOwnAuthorKey: jest.fn().mockRejectedValue(new Error('x'))};
    const owner = createOwnAuthor(api, () => now);
    owner.ensure('account-1');
    await act(async () => undefined);
    owner.ensure('account-1');
    expect(api.getOwnAuthorKey).toHaveBeenCalledTimes(1);
    now = 61_000;
    api.getOwnAuthorKey.mockResolvedValue('own-key');
    owner.ensure('account-1');
    await act(async () => undefined);
    expect(api.getOwnAuthorKey).toHaveBeenCalledTimes(2);
    expect(useOwnAuthorStore.getState().key).toBe('own-key');
  });
});
