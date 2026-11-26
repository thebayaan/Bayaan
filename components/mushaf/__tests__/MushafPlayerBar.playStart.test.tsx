// @ai-generated
/**
 * Qariah (2026-11-26): Play on the Mushaf bar starts at a surah asked for
 * mid-page (Al-Masad on 603, Al-Kahf on 293), and a reciter with no timings
 * for that surah opens the player options instead of playback that fails
 * with "Timestamps unavailable" (A'tii Qah Suhaimi on Al-Kahf).
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

// Recitation follow-along pulls in native audio and ONNX modules.
jest.mock('@/services/recitation/RecitationTrackingService', () => ({
  stopRecitationTracking: jest.fn(),
}));
jest.mock('@/components/mushaf/RecitationMicButton', () => ({
  RecitationMicButton: () => null,
  useRecitationFollowAlong: jest.fn(),
  useRecitationStatusText: () => null,
  useRecitationMic: () => ({
    enabled: false,
    status: 'off',
    progress: 0,
    busy: false,
    toggle: jest.fn(),
  }),
}));
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {colors: {text: '#111111', textSecondary: '#555555'}},
  }),
}));
jest.mock('@expo/vector-icons', () => ({
  Feather: () => null,
  Ionicons: () => null,
}));
jest.mock('@/components/Icons', () => ({
  PlayIcon: () => null,
  PauseIcon: () => null,
}));
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn()},
}));

// mushafPlayerStore's playback dependencies (not exercised here)
jest.mock('expo-audio', () => ({createAudioPlayer: jest.fn()}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mushafWillPlay: jest.fn(), sourceDidStop: jest.fn()},
}));
jest.mock('@/data/reciterData', () => ({RECITERS: []}));
jest.mock('@/services/timestamps/TimestampService', () => ({
  timestampService: {getTimestampsForSurah: async () => null},
}));
const mockHasSurah = jest.fn((_rewayatId: string, _surah: number) => true);
jest.mock('@/services/timestamps/TimestampFetchService', () => ({
  timestampFetchService: {
    hasSurah: (rewayatId: string, surah: number) =>
      mockHasSurah(rewayatId, surah),
    hasSource: () => true,
  },
}));
// Page 293: the end of Al-Isra, then Al-Kahf.
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: () => ['17:105', '17:111', '18:1', '18:4'],
  },
}));

import {SheetManager} from 'react-native-actions-sheet';
import {MushafPlayerBar} from '@/components/mushaf/MushafPlayerBar';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {setAskedSurahStart} from '@/utils/mushafSurahStart';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;
const startPlayback = jest.fn(async () => undefined);

function pressPlay(state: object) {
  act(() => {
    useMushafPlayerStore.setState({
      playbackState: 'idle',
      timestampError: null,
      rangeStart: null,
      rangeUnits: null,
      pendingStartVerseKey: null,
      startPlayback,
      ...state,
    });
  });
  act(() => {
    renderer = TestRenderer.create(<MushafPlayerBar currentPage={293} />);
  });
  const play = renderer!.root.findAll(
    n =>
      typeof n.type !== 'string' &&
      n.props.accessibilityLabel === 'Play' &&
      typeof n.props.onPress === 'function',
  )[0];
  act(() => play.props.onPress());
}

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
  setAskedSurahStart(null);
  jest.clearAllMocks();
  mockHasSurah.mockImplementation(() => true);
});

it('starts at the surah that the reader asked for', () => {
  setAskedSurahStart({page: 293, verseKey: '18:1'});
  pressPlay({rewayatId: 'r1', reciterName: 'R'});
  expect(startPlayback).toHaveBeenCalledWith(293, '18:1');
  expect(mockHasSurah).toHaveBeenCalledWith('r1', 18);
});

it('starts at the page when no surah was asked for', () => {
  pressPlay({rewayatId: 'r1', reciterName: 'R'});
  expect(startPlayback).toHaveBeenCalledWith(293, undefined);
  expect(mockHasSurah).toHaveBeenCalledWith('r1', 17);
});

it('keeps a range that the reader chose', () => {
  setAskedSurahStart({page: 293, verseKey: '18:1'});
  pressPlay({
    rewayatId: 'r1',
    reciterName: 'R',
    rangeStart: {surah: 17, ayah: 105},
  });
  expect(startPlayback).toHaveBeenCalledWith(293, undefined);
});

it('opens the options when the reciter has no timings for the surah', () => {
  setAskedSurahStart({page: 293, verseKey: '18:1'});
  mockHasSurah.mockImplementation((_r, surah) => surah !== 18);
  pressPlay({rewayatId: 'r1', reciterName: 'R'});
  expect(startPlayback).not.toHaveBeenCalled();
  expect(SheetManager.show).toHaveBeenCalledWith('mushaf-player-options', {
    payload: {currentPage: 293, startVerseKey: '18:1'},
  });
});
