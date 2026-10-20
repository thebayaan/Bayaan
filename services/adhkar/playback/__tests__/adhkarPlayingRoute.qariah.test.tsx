// @ai
// Qariah (Sprint 47 Pass C, Task 4): app/adhkar-playing.tsx with the shipping
// flags (`adhkar` off). A qariah://adhkar-playing link has no adhkar session
// and no Adhkar screen to open, so the route only leaves itself for the tabs.
// Upstream's behaviour (adhkar on) is in adhkarPlayingRoute.test.tsx.
import React from 'react';
import {act, create} from 'react-test-renderer';

const mockNavigation = {
  canGoBack: jest.fn(() => true),
  goBack: jest.fn(),
  dispatch: jest.fn(),
};
const mockContainer = {dispatch: jest.fn()};
const mockWait = jest.fn((_timeoutMs: number) => Promise.resolve());
const mockOpen = jest.fn<boolean, [unknown, unknown]>(() => false);

jest.mock('expo-router', () => ({
  useNavigation: () => mockNavigation,
  useNavigationContainerRef: () => mockContainer,
}));
jest.mock('@/services/adhkar/playback/sessionPersistence', () => ({
  waitForSessionRestore: (timeoutMs: number) => mockWait(timeoutMs),
}));
jest.mock('@/services/adhkar/playback/openPlayingDhikr', () => ({
  ...jest.requireActual('@/services/adhkar/playback/openPlayingDhikr'),
  openPlayingDhikr: (navigation: unknown, current: unknown) =>
    mockOpen(navigation, current),
}));

import {featureFlags} from '@/config/featureFlags';
import AdhkarPlayingRoute from '@/app/adhkar-playing';

// The route leaves a frame after it mounts.
function nextFrame(): Promise<void> {
  return new Promise(resolve => setTimeout(resolve, 50));
}

beforeEach(() => {
  jest.clearAllMocks();
  mockNavigation.canGoBack.mockReturnValue(true);
});

it('(precondition) Qariah ships the adhkar feature off', () => {
  expect(featureFlags.adhkar).toBe(false);
});

it('goes back without waiting for a session or opening the Adhkar screen', async () => {
  await act(async () => {
    create(<AdhkarPlayingRoute />);
  });
  await act(async () => {
    await nextFrame();
  });
  expect(mockNavigation.goBack).toHaveBeenCalledTimes(1);
  expect(mockWait).not.toHaveBeenCalled();
  expect(mockOpen).not.toHaveBeenCalled();
  expect(mockContainer.dispatch).not.toHaveBeenCalled();
});

it('swaps itself for the tabs when it is the only route', async () => {
  mockNavigation.canGoBack.mockReturnValue(false);
  await act(async () => {
    create(<AdhkarPlayingRoute />);
  });
  await act(async () => {
    await nextFrame();
  });
  expect(mockNavigation.goBack).not.toHaveBeenCalled();
  expect(mockNavigation.dispatch).toHaveBeenCalledWith({
    type: 'REPLACE',
    payload: {name: '(tabs)'},
  });
  expect(mockContainer.dispatch).not.toHaveBeenCalled();
});

it('does not navigate when it unmounts before the frame', async () => {
  let renderer: ReturnType<typeof create> | null = null;
  await act(async () => {
    renderer = create(<AdhkarPlayingRoute />);
  });
  await act(async () => {
    renderer?.unmount();
  });
  await act(async () => {
    await nextFrame();
  });
  expect(mockNavigation.goBack).not.toHaveBeenCalled();
  expect(mockNavigation.dispatch).not.toHaveBeenCalled();
});
