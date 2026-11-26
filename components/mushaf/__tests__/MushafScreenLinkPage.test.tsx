// @ai-generated
/**
 * Qariah (Sprint 47 Task 10, TECH_DEBT #281): a link to the open Mushaf
 * reader (app/mushaf.tsx). A warm qariah://mushaf?page=N, or a link route's
 * dismissTo, gives the reader route new params without a remount; the screen
 * then asks the open viewer to turn (mushafNavigationStore.requestId rises).
 * A surah-only link (qariah://quran/86) also names its surah, so the header
 * shows At-Tariq on page 591, where At-Tariq and Al-A'la start.
 * A link that names a verse also selects and flashes it (#982), as the
 * first open does.
 * Lives outside app/ because every file there is bundled as a route.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

const mockRoute: {params: Record<string, string>} = {params: {}};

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
jest.mock('expo-router', () => ({
  Stack: {Toolbar: () => null},
  useLocalSearchParams: () => mockRoute.params,
  useRoute: () => mockRoute,
}));

jest.mock('expo-screen-orientation', () => ({
  unlockAsync: jest.fn(),
  lockAsync: jest.fn(),
  OrientationLock: {PORTRAIT_UP: 1},
}));

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {colors: {background: '#fff', text: '#111'}}}),
}));

jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));

// The viewer is not under test: the request it reads is.
jest.mock('@/components/mushaf/main', () => ({
  __esModule: true,
  default: () => null,
}));

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    initialized: true,
    rewayah: 'hafs',
    getSurahStartPages: () => ({1: 1, 86: 591, 87: 591}),
    // At-Tariq (86, 17 verses) ends on 591, where Al-A'la (87) starts.
    getPageForVerse: (key: string) => (key === '86:17' ? 591 : undefined),
    switchRewayah: jest.fn(() => Promise.resolve()),
    subscribeCacheChanges: () => () => undefined,
    getCacheVersion: () => 0,
    getRewayahLoadState: () => 'ready',
  },
}));

jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {
    state: 'ready',
    initialized: true,
    subscribe: () => () => undefined,
    initialize: () => Promise.resolve(),
    startIfIdle: jest.fn(),
  },
}));

jest.mock('@/services/mushaf/MushafSessionStore', () => ({
  mushafSessionStore: {setLastScreenWasMushaf: jest.fn()},
}));

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn()},
}));

jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));

// mushafPlayerStore's playback dependencies (not exercised here)
jest.mock('expo-audio', () => ({createAudioPlayer: jest.fn()}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mushafWillPlay: jest.fn(), sourceDidStop: jest.fn()},
}));
jest.mock('@/data/reciterData', () => ({RECITERS: []}));
jest.mock('@/services/timestamps/TimestampService', () => ({
  timestampService: {getTimestampsForSurah: async () => null},
}));
jest.mock('@/services/timestamps/TimestampFetchService', () => ({
  timestampFetchService: {hasSurah: () => true, hasSource: () => true},
}));

// A stored anchor names a unit of the shown rewayah (#982 anchor case).
const mockSelectionForAnchor = jest.fn((_anchor: string): unknown => null);
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: () => [],
    isShownVerseUnitsPending: () => false,
  },
  selectionForAnchor: (anchor: string) => mockSelectionForAnchor(anchor),
  whenShownVerseUnitsResolved: () => Promise.resolve(),
}));

import MushafScreen from '@/app/mushaf';
import {useMushafNavigationStore} from '@/store/mushafNavigationStore';
import {useMushafVerseSelectionStore} from '@/store/mushafVerseSelectionStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;
let errorSpy: jest.SpyInstance;

/** The reader route gets params: at mount, or from a link (a new object). */
function route(params: Record<string, string>): void {
  mockRoute.params = params;
  act(() => {
    if (renderer) renderer.update(<MushafScreen />);
    else renderer = TestRenderer.create(<MushafScreen />);
  });
}

const request = () => useMushafNavigationStore.getState();

/** Each selection the screen makes ("verse@page"); a clear adds nothing. */
let flashes: string[] = [];
let unsubscribe: () => void = () => undefined;
const selected = () => useMushafVerseSelectionStore.getState().selectedVerseKey;

beforeEach(() => {
  flashes = [];
  mockSelectionForAnchor.mockImplementation(() => null);
  useMushafVerseSelectionStore.getState().clearSelection();
  unsubscribe = useMushafVerseSelectionStore.subscribe(s => {
    if (s.selectedVerseKey)
      flashes.push(`${s.selectedVerseKey}@${s.selectedPageNumber}`);
  });
  jest.useFakeTimers();
  useMushafNavigationStore.setState({
    targetPage: null,
    targetVerseKey: null,
    targetSurahId: null,
    requestId: 0,
  });
  // react-test-renderer prints a deprecation notice under React 19.
  errorSpy = jest.spyOn(console, 'error').mockImplementation(() => undefined);
});

afterEach(() => {
  unsubscribe();
  act(() => renderer?.unmount());
  renderer = null;
  errorSpy.mockRestore();
  jest.useRealTimers();
});

it('the mount asks for nothing: the viewer opens on the page itself', () => {
  route({page: '50'});
  expect(request().requestId).toBe(0);
});

it('a page link to the open reader asks the viewer for that page', () => {
  route({page: '50'});
  route({page: '100'});
  expect(request()).toMatchObject({
    requestId: 1,
    targetPage: 100,
    targetSurahId: null,
  });
});

it('a second link to the same page asks again (the reader may have turned)', () => {
  route({page: '50'});
  route({page: '50'});
  expect(request().requestId).toBe(1);
});

it('a surah link asks for its first page and names the surah', () => {
  route({page: '50'});
  route({surah: '86'});
  expect(request()).toMatchObject({
    requestId: 1,
    targetPage: 591,
    targetSurahId: 86,
  });
});

// @ai Qariah: a surah below another on its page (Al-Masad on 603, 2026-11-24).
it('a link to a surah that starts mid-page flashes its first verse', () => {
  route({page: '50'});
  route({surah: '87'});
  expect(request()).toMatchObject({targetPage: 591, targetSurahId: 87});
  expect(flashes).toEqual(['87:1@591']);
});

it('a link to a surah that opens its page flashes nothing', () => {
  route({page: '50'});
  route({surah: '86'});
  expect(flashes).toEqual([]);
});

it('an ayah link (with its page) asks for the page and no surah', () => {
  route({page: '50'});
  route({surah: '86', ayah: '1', page: '591'});
  expect(request()).toMatchObject({
    requestId: 1,
    targetPage: 591,
    targetSurahId: null,
  });
});

describe('a link that names a verse (#982)', () => {
  it('the first open flashes its verse once', () => {
    route({surah: '2', ayah: '255', page: '42'});
    // A render with the same route params is not a link.
    act(() => renderer?.update(<MushafScreen />));
    expect(flashes).toEqual(['2:255@42']);
    act(() => jest.advanceTimersByTime(3000));
    expect(selected()).toBeNull();
  });

  it('a link with a new verse to the open reader selects and flashes it', () => {
    route({surah: '2', ayah: '255', page: '42'});
    route({surah: '3', ayah: '7', page: '50'});
    expect(request()).toMatchObject({requestId: 1, targetPage: 50});
    // One flash for the open, one for the link: no double flash.
    expect(flashes).toEqual(['2:255@42', '3:7@50']);
    expect(selected()).toBe('3:7');
    act(() => jest.advanceTimersByTime(3000));
    expect(selected()).toBeNull();
  });

  it('the flash of the first open ends when a link comes', () => {
    route({surah: '2', ayah: '255', page: '42'});
    act(() => jest.advanceTimersByTime(1000));
    route({page: '100'});
    // A page link names no verse: nothing new flashes, and the old one goes.
    expect(flashes).toEqual(['2:255@42']);
    expect(selected()).toBeNull();
  });

  it('a second link to the same verse flashes it again', () => {
    route({page: '50'});
    route({surah: '3', ayah: '7', page: '50'});
    act(() => jest.advanceTimersByTime(3000));
    route({surah: '3', ayah: '7', page: '50'});
    expect(flashes).toEqual(['3:7@50', '3:7@50']);
    expect(selected()).toBe('3:7');
  });

  it('a link with a stored anchor selects the unit that it names', () => {
    const unit = {key: '3:7', anchor: '3:7', hafsKeys: ['3:7']};
    mockSelectionForAnchor.mockImplementation(anchor =>
      anchor === '3:7' ? {rewayah: 'hafs', units: [unit]} : null,
    );
    route({page: '50'});
    route({surah: '3', ayah: '7', page: '50', anchor: '3:7'});
    expect(mockSelectionForAnchor).toHaveBeenCalledWith('3:7');
    expect(flashes).toEqual(['3:7@50']);
  });
});
