// @ai-generated
/**
 * The My reflections row in Settings: for a signed-in reader where the
 * backend offers QuranReflect actions, also when Settings opens before any
 * reflections page said so.
 */
import React from 'react';
import {AppState} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

const mockGetOwnKey = jest.fn();
let mockBuildOffers = true;
jest.mock('@/services/reflections/reflectionInteractions', () => ({
  reflectionInteractions: {getOwnAuthorKey: () => mockGetOwnKey()},
  reflectionInteractionsAvailable: () => mockBuildOffers,
}));

import {
  recordInteractionsOffered,
  useReflectCapabilityStore,
} from '@/services/reflections/reflectionCapability';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useMyReflectionsOffered} from '../useMyReflectionsOffered';

let tree: TestRenderer.ReactTestRenderer | null = null;

async function render() {
  const result: {current?: boolean} = {};
  function Probe() {
    result.current = useMyReflectionsOffered();
    return null;
  }
  await act(async () => {
    tree = TestRenderer.create(<Probe />);
  });
  return result;
}

beforeEach(() => {
  mockBuildOffers = true;
  mockGetOwnKey.mockReset().mockResolvedValue('own-key');
  useReflectCapabilityStore.setState({offered: null, off: false});
  useBayaanAuthStore.getState().resetForTesting();
});

afterEach(() => {
  act(() => tree?.unmount());
  act(() => useBayaanAuthStore.getState().setSignedOut());
});

describe('useMyReflectionsOffered', () => {
  it('asks the backend once when no reflections page has said yet', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-1'});
    expect((await render()).current).toBe(true);
    expect(mockGetOwnKey).toHaveBeenCalledTimes(1);
  });

  it('stays hidden when that fails, or the backend has the actions off', async () => {
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-2'});
    mockGetOwnKey.mockRejectedValue(new Error('offline'));
    const offered = await render();
    expect(offered.current).toBe(false);
    await act(async () => recordInteractionsOffered(false));
    expect(offered.current).toBe(false);
  });

  it('asks again when the reader comes back after a failure', async () => {
    const clock = jest.spyOn(Date, 'now').mockReturnValue(1_000_000);
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-5'});
    mockGetOwnKey.mockRejectedValueOnce(new Error('offline'));
    const offered = await render();
    expect(offered.current).toBe(false);
    clock.mockReturnValue(1_000_000 + 61_000);
    for (const next of ['background', 'active']) {
      await act(async () => {
        (AppState as unknown as {currentState: string}).currentState = next;
        (AppState.addEventListener as jest.Mock).mock.calls
          .filter(([type]) => type === 'change')
          .forEach(([, listener]) => listener(next));
      });
    }
    clock.mockRestore();
    expect(mockGetOwnKey).toHaveBeenCalledTimes(2);
    expect(offered.current).toBe(true);
  });

  it('asks nothing once a page said, and follows signing out', async () => {
    recordInteractionsOffered(true);
    useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-3'});
    const offered = await render();
    expect(offered.current).toBe(true);
    await act(async () => useBayaanAuthStore.getState().setSignedOut());
    expect(offered.current).toBe(false);
    expect(mockGetOwnKey).not.toHaveBeenCalled();
  });

  it('asks nothing signed out, or in a build without the actions', async () => {
    expect((await render()).current).toBe(false);
    mockBuildOffers = false;
    await act(async () =>
      useBayaanAuthStore.getState().setAuthenticated({accountId: 'account-4'}),
    );
    expect(mockGetOwnKey).not.toHaveBeenCalled();
  });
});
