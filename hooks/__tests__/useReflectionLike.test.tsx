// @ai-generated
/**
 * The heart sends the Quran Foundation like event only once QuranReflect
 * saved the change, and none when the save failed.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockSetLiked = jest.fn();
const mockLikeEvent = jest.fn();

jest.mock('@/services/reflections/reflectionInteractions', () => ({
  reflectionInteractionsAvailable: () => true,
}));
jest.mock('@/services/reflections/reflectionLikes', () => {
  const {create} = jest.requireActual('zustand');
  return {
    reflectionLikes: {
      request: jest.fn(),
      setLiked: (...args: unknown[]) => mockSetLiked(...args),
    },
    shownLikeCount: (count: number) => count,
    useReflectionLikesStore: create(() => ({entries: {}})),
  };
});
jest.mock('@/services/reflections/reflectSignIn', () => ({
  isSignedIn: () => true,
  promptReflectSignIn: jest.fn(async () => false),
  showReflectActionFailure: jest.fn(),
}));
jest.mock('@/store/bayaanAuthStore', () => ({
  useBayaanAuthStore: (select: (state: {status: string}) => unknown) =>
    select({status: 'authenticated'}),
}));
jest.mock('@/services/analytics/qf/qfReflectEvents', () => ({
  qfReflectLike: (...args: unknown[]) => mockLikeEvent(...args),
}));

import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {useReflectionLike, type ReflectionLike} from '../useReflectionLike';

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
    TestRenderer.create(<Probe />);
  });
  return result;
}

beforeEach(() => {
  mockSetLiked.mockReset();
  mockLikeEvent.mockReset();
});

describe('useReflectionLike', () => {
  it('sends the like event once QuranReflect saved the like', async () => {
    mockSetLiked.mockResolvedValue(undefined);
    const like = await renderLike();
    await act(async () => like.current!.toggle());
    expect(mockSetLiked).toHaveBeenCalledWith('41234', true);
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
});
