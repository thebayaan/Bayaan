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
jest.mock('@/hooks/useReflectionInteractionsAvailable', () => ({
  useReflectionInteractionsAvailable: () => true,
}));

import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {
  createOwnAuthor,
  useIsOwnReflection,
  useOwnAuthorStore,
} from '../ownAuthor';

const mounted: TestRenderer.ReactTestRenderer[] = [];

beforeEach(() => {
  mockGetOwnKey.mockReset();
  useBayaanAuthStore.getState().resetForTesting();
  useOwnAuthorStore.setState({account: null, key: null});
});

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
});

async function isOwn(author: {key?: string}) {
  const result: {current?: boolean} = {};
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
