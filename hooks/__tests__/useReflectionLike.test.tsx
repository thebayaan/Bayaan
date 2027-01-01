// @ai-generated
/**
 * The heart sends the Quran Foundation like event only once QuranReflect
 * saved the change, and none when the save failed or a newer tap replaced
 * it; it asks for the liked state again after a reset, and waits while the
 * session is still being restored.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockSetLiked = jest.fn();
const mockLikeEvent = jest.fn();
const mockRequest = jest.fn();
const mockPrompt = jest.fn(async () => false);
let mockStatus = 'authenticated';

jest.mock('@/hooks/useReflectionInteractionsAvailable', () => ({
  useReflectionInteractionsAvailable: () => true,
}));
jest.mock('@/services/reflections/reflectionLikes', () => {
  const {create} = jest.requireActual('zustand');
  return {
    reflectionLikes: {
      request: (...args: unknown[]) => mockRequest(...args),
      setLiked: (...args: unknown[]) => mockSetLiked(...args),
    },
    shownLikeCount: (count: number) => count,
    useReflectionLikesStore: create(() => ({entries: {}, generation: 0})),
  };
});
jest.mock('@/services/reflections/reflectSignIn', () => ({
  isAuthPending: () => mockStatus === 'initializing',
  isSignedIn: () => mockStatus === 'authenticated',
  promptReflectSignIn: () => mockPrompt(),
  showReflectActionFailure: jest.fn(),
}));
jest.mock('@/store/bayaanAuthStore', () => ({
  useBayaanAuthStore: (select: (state: {status: string}) => unknown) =>
    select({status: mockStatus}),
}));
jest.mock('@/services/analytics/qf/qfReflectEvents', () => ({
  qfReflectLike: (...args: unknown[]) => mockLikeEvent(...args),
}));

import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {ReflectActionError} from '@/services/reflections/reflectionInteractions';
import {useReflectionLikesStore} from '@/services/reflections/reflectionLikes';
import {useReflectionLike, type ReflectionLike} from '../useReflectionLike';

const mounted: TestRenderer.ReactTestRenderer[] = [];

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
});

async function renderLike() {
  const result: {current?: ReflectionLike} = {};
  function Probe() {
    result.current = useReflectionLike(
      {id: '41234', likesCount: 3, type: 'lesson'},
      'quran_reader',
    );
    return null;
  }
  await act(async () => {
    mounted.push(TestRenderer.create(<Probe />));
  });
  return result;
}

beforeEach(() => {
  mockSetLiked.mockReset();
  mockLikeEvent.mockReset();
  mockRequest.mockReset();
  mockPrompt.mockClear();
  jest.mocked(showReflectActionFailure).mockClear();
  mockStatus = 'authenticated';
  useReflectionLikesStore.setState({generation: 0});
});

describe('useReflectionLike', () => {
  it('drops its lookup while hidden, and asks again when back', async () => {
    const drop = jest.fn();
    mockRequest.mockReturnValue(drop);
    function Probe({inFront}: {inFront: boolean}) {
      useReflectionLike(
        {id: '41234', likesCount: 3},
        'reflection_community',
        inFront,
      );
      return null;
    }
    let tree!: TestRenderer.ReactTestRenderer;
    await act(async () => {
      tree = TestRenderer.create(<Probe inFront />);
      mounted.push(tree);
    });
    expect(mockRequest).toHaveBeenCalledTimes(1);
    await act(async () => tree.update(<Probe inFront={false} />));
    expect(drop).toHaveBeenCalledTimes(1);
    expect(mockRequest).toHaveBeenCalledTimes(1);
    await act(async () => tree.update(<Probe inFront />));
    expect(mockRequest).toHaveBeenCalledTimes(2);
  });

  it('sends the like event once QuranReflect saved the like', async () => {
    mockSetLiked.mockResolvedValue(true);
    const like = await renderLike();
    await act(async () => like.current!.toggle());
    // With the feed count the change is based on.
    expect(mockSetLiked).toHaveBeenCalledWith('41234', true, 3);
    expect(mockLikeEvent).toHaveBeenCalledWith(
      true,
      {id: '41234', type: 'lesson'},
      'quran_reader',
    );
  });

  it('sends no event when the like could not be saved', async () => {
    mockSetLiked.mockRejectedValue(new Error('offline'));
    const like = await renderLike();
    await act(async () => like.current!.toggle());
    expect(mockLikeEvent).not.toHaveBeenCalled();
    expect(showReflectActionFailure).toHaveBeenCalled();
  });

  it('sends no event for a tap a newer one replaced', async () => {
    mockSetLiked.mockResolvedValue(false);
    const like = await renderLike();
    await act(async () => like.current!.toggle());
    expect(mockLikeEvent).not.toHaveBeenCalled();
    expect(showReflectActionFailure).not.toHaveBeenCalled();
  });

  it('asks for the liked state again after a reset', async () => {
    await renderLike();
    expect(mockRequest).toHaveBeenCalledTimes(1);
    await act(async () => {
      useReflectionLikesStore.setState({generation: 1});
    });
    expect(mockRequest).toHaveBeenCalledTimes(2);
  });

  // @ai-start
  it('drops its lookup when the card leaves', async () => {
    const cancel = jest.fn();
    mockRequest.mockReturnValue(cancel);
    await renderLike();
    expect(cancel).not.toHaveBeenCalled();
    act(() => mounted.splice(0).forEach(tree => tree.unmount()));
    expect(cancel).toHaveBeenCalledTimes(1);
  });

  it('asks to sign in when the tap itself ended the session', async () => {
    mockSetLiked.mockImplementation(async () => {
      // The backend refused the session: the reader is signed out.
      mockStatus = 'signed_out';
      useReflectionLikesStore.setState({generation: 1});
      throw new ReflectActionError('signed_out', 401);
    });
    const like = await renderLike();
    await act(async () => like.current!.toggle());
    expect(showReflectActionFailure).toHaveBeenCalledWith(
      expect.objectContaining({code: 'signed_out'}),
      expect.any(String),
    );
  });

  it.each(['signed_out', 'scope_required'] as const)(
    "asks nothing about the previous session's %s once another one is signed in",
    async code => {
      mockSetLiked.mockImplementation(async () => {
        useReflectionLikesStore.setState({generation: 1});
        throw new ReflectActionError(code, 401);
      });
      const like = await renderLike();
      await act(async () => like.current!.toggle());
      expect(showReflectActionFailure).not.toHaveBeenCalled();
    },
  );
  // @ai-end

  it('waits while the session is still being restored', async () => {
    mockStatus = 'initializing';
    const like = await renderLike();
    expect(like.current!.pending).toBe(true);
    await act(async () => like.current!.toggle());
    expect(mockPrompt).not.toHaveBeenCalled();
    expect(mockSetLiked).not.toHaveBeenCalled();
    expect(mockRequest).not.toHaveBeenCalled();
  });
});
