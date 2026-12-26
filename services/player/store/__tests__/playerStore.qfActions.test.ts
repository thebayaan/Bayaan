// @ai-generated
jest.mock('@react-native-async-storage/async-storage', () => {
  const mem = new Map<string, string>();
  return {
    getItem: jest.fn((k: string) => Promise.resolve(mem.get(k) ?? null)),
    setItem: jest.fn((k: string, v: string) => {
      mem.set(k, v);
      return Promise.resolve();
    }),
    removeItem: jest.fn((k: string) => {
      mem.delete(k);
      return Promise.resolve();
    }),
  };
});
jest.mock('@/services/audio/ExpoAudioService', () => ({
  expoAudioService: {
    loadTrack: jest.fn(),
    play: jest.fn(() => Promise.resolve()),
    pause: jest.fn(() => Promise.resolve()),
    cleanup: jest.fn(),
  },
}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mainWillPlay: jest.fn()},
}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {},
}));

jest.mock('@/services/analytics/qf/qfAction', () => ({qfAction: jest.fn()}));

import {usePlayerStore} from '../playerStore';
import {qfAction} from '@/services/analytics/qf/qfAction';
import type {Track} from '@/types/audio';

const sent = () =>
  (qfAction as jest.Mock).mock.calls.map(([name, props]) => ({name, props}));

beforeEach(() => (qfAction as jest.Mock).mockClear());

describe('main player actions for Quran Foundation', () => {
  it('sends a repeat change only when the mode changes', () => {
    usePlayerStore.getState().setRepeatMode('none');
    (qfAction as jest.Mock).mockClear();
    usePlayerStore.getState().setRepeatMode('track');
    usePlayerStore.getState().setRepeatMode('track');
    expect(sent()).toEqual([
      {name: 'audio_repeat_changed', props: {mode: 'track'}},
    ]);
  });

  it('sends the sleep timer, 0 when turned off', () => {
    usePlayerStore.getState().setSleepTimer(15);
    usePlayerStore.getState().setSleepTimer(0);
    expect(sent()).toEqual([
      {name: 'sleep_timer_set', props: {minutes: 15}},
      {name: 'sleep_timer_set', props: {minutes: 0}},
    ]);
  });

  it('sends a shuffle of up next with the queue length', () => {
    usePlayerStore.setState(state => ({
      queue: {
        ...state.queue,
        tracks: ['a', 'b', 'c'].map(id => ({id}) as unknown as Track),
        currentIndex: 0,
      },
    }));
    usePlayerStore.getState().shuffleUpNext();
    expect(sent()).toEqual([
      {name: 'audio_queue_shuffled', props: {queue_length: 3}},
    ]);
  });
});
