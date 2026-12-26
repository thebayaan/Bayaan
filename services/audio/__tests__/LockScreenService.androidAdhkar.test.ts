/**
 * Android release lock screen regression tests for adhkar playback (#468):
 * - Bare Android drawable names from expo-asset must not poison the artwork
 *   cache or abort subsequent dhikr metadata / trackControls updates.
 * - Native artwork errors on activation or metadata update must retry once
 *   without artwork and still apply updated trackControls.
 */

const mockMainPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
};
const mockMushafPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
};
const adhkarPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
  setLockScreenTrackControls: jest.fn(),
};

const mockDownloadAsync = jest.fn<Promise<void>, []>();
const mockFromModule = jest.fn();
jest.mock('expo-asset', () => ({
  Asset: {fromModule: (id: number) => mockFromModule(id)},
}));

jest.mock('@/constants/adhkarImages', () => ({
  ADHKAR_CATEGORY_IMAGES: {
    'morning-adhkar': {dark: 11, light: 12},
    'evening-adhkar': {dark: 21, light: 22},
    travel: {dark: 31, light: 32},
  },
}));
jest.mock('@/assets/images/icon.png', () => 99);

jest.mock('@/services/player/store/playerStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    usePlayerStore: create(() => ({
      queue: {tracks: [], currentIndex: 0},
      playback: {state: 'paused'},
    })),
  };
});

jest.mock('@/store/mushafPlayerStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useMushafPlayerStore: create(() => ({
      playbackState: 'idle',
      currentSurah: 0,
      currentVerseKey: null,
      currentVerseLabel: null,
      numberingMode: null,
      reciterName: null,
    })),
  };
});

jest.mock('../ExpoAudioService', () => ({
  expoAudioService: {getPlayer: () => mockMainPlayer},
}));

jest.mock('../MushafAudioService', () => ({
  mushafAudioService: {getPlayer: () => mockMushafPlayer},
}));

jest.mock('../AudioCoordinator', () => ({
  audioCoordinator: {getActiveSource: () => 'adhkar'},
}));

jest.mock('@/i18n', () => ({
  __esModule: true,
  default: {
    t: (key: string, o?: {current: number; total: number}) =>
      key === 'home:adhkar.position' && o
        ? `${o.current} of ${o.total}`
        : key === 'settings:credits.items.alafasyTitle'
          ? 'Mishary Rashid Alafasy'
          : key,
  },
}));

jest.mock('@/config/branding', () => ({
  __esModule: true,
  default: {appName: 'Bayaan'},
}));

import {lockScreenService} from '../LockScreenService';
import type {AudioPlayer} from 'expo-audio';
import type {AdhkarSession} from '@/services/adhkar/playback/types';

const asPlayer = (p: typeof adhkarPlayer): AudioPlayer =>
  p as unknown as AudioPlayer;

const flush = (): Promise<void> => new Promise(r => setImmediate(r));

function makeSession(
  listId: string,
  listTitle: string,
  index: number,
): AdhkarSession {
  return {
    listId,
    listTitle,
    items: Array.from({length: 23}, (_, i) => ({
      dhikrId: String(i),
      audioFile: `${i}.mp3`,
      playable: true,
      preview: '',
    })),
    index,
    mode: 'all',
    loop: false,
    status: 'playing',
    error: false,
    trackToken: index + 1,
    positionSec: 0,
    lastActiveAt: 0,
  };
}

let warnSpy: jest.SpyInstance;

beforeEach(async () => {
  warnSpy = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  [mockMainPlayer, mockMushafPlayer, adhkarPlayer].forEach(p =>
    Object.values(p).forEach(fn => fn.mockReset()),
  );
  mockDownloadAsync.mockReset().mockResolvedValue(undefined);
  mockFromModule.mockReset();
  await lockScreenService.startSync();
});

afterEach(() => {
  lockScreenService.stopSync();
  warnSpy.mockRestore();
});

describe('Android release adhkar lock screen resilience (#468)', () => {
  it('advances metadata and trackControls when expo-asset returns a bare Android drawable name', async () => {
    // On Android release builds, expo-asset sets localUri to the bare drawable
    // name (no scheme), which Kotlin rejects as a MalformedURLException.
    mockFromModule.mockReturnValue({
      downloadAsync: mockDownloadAsync,
      localUri: 'assets_images_adhkar_morning_dark',
      uri: 'assets_images_adhkar_morning_dark',
    });

    // Simulate Kotlin rejecting any non-URL artworkUrl.
    const rejectNonUrl = (metadata?: {artworkUrl?: string}) => {
      if (
        metadata?.artworkUrl &&
        !/^(https?|file):\/\//i.test(metadata.artworkUrl)
      ) {
        throw new Error(`MalformedURLException: ${metadata.artworkUrl}`);
      }
    };
    adhkarPlayer.setActiveForLockScreen.mockImplementation((_a, m) =>
      rejectNonUrl(m),
    );
    adhkarPlayer.updateLockScreenMetadata.mockImplementation(m =>
      rejectNonUrl(m),
    );

    // 1 of 23 starts: previous=false, next=true.
    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('morning-adhkar', 'Morning', 0),
    );
    await flush();

    // Bare drawable name was ignored (never sent to updateLockScreenMetadata).
    expect(adhkarPlayer.updateLockScreenMetadata).not.toHaveBeenCalled();

    // User taps Next -> 2 of 23: metadata AND trackControls must both update.
    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('morning-adhkar', 'Morning', 1),
    );
    expect(adhkarPlayer.updateLockScreenMetadata).toHaveBeenCalledWith({
      title: 'Morning · 2 of 23',
      artist: 'Mishary Rashid Alafasy',
      albumTitle: 'Morning',
    });
    expect(adhkarPlayer.setLockScreenTrackControls).toHaveBeenCalledWith({
      previous: true,
      next: true,
    });
  });

  it('retries activateAdhkar without artwork if native rejects artwork on initial activation', async () => {
    // Prime the cache with a valid file:// URL.
    mockFromModule.mockReturnValue({
      downloadAsync: mockDownloadAsync,
      localUri: 'file:///cache/evening.png',
      uri: 'file:///cache/evening.png',
    });
    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('evening-adhkar', 'Evening', 0),
    );
    await flush();
    lockScreenService.clearAdhkar(asPlayer(adhkarPlayer));
    adhkarPlayer.setActiveForLockScreen.mockClear();
    adhkarPlayer.updateLockScreenMetadata.mockClear();

    // Re-activation with cached artwork fails when artworkUrl is present.
    adhkarPlayer.setActiveForLockScreen.mockImplementationOnce(() => {
      throw new Error('artwork rejected');
    });

    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('evening-adhkar', 'Evening', 0),
    );

    expect(adhkarPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(2);
    expect(adhkarPlayer.setActiveForLockScreen).toHaveBeenLastCalledWith(
      true,
      {
        title: 'Evening · 1 of 23',
        artist: 'Mishary Rashid Alafasy',
        albumTitle: 'Evening',
      },
      {
        showSeekForward: false,
        showSeekBackward: false,
        trackControls: {previous: false, next: true},
      },
    );
    // Entry is marked active, so moving to 2 of 23 updates in place.
    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('evening-adhkar', 'Evening', 1),
    );
    expect(adhkarPlayer.updateLockScreenMetadata).toHaveBeenCalledWith(
      expect.objectContaining({title: 'Evening · 2 of 23'}),
    );
    expect(adhkarPlayer.setLockScreenTrackControls).toHaveBeenCalledWith({
      previous: true,
      next: true,
    });
  });

  it('retries updateLockScreenMetadata without artwork and still applies trackControls', async () => {
    // Prime cached artwork for 'travel'.
    mockFromModule.mockReturnValue({
      downloadAsync: mockDownloadAsync,
      localUri: 'file:///cache/travel.png',
      uri: 'file:///cache/travel.png',
    });
    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('travel', 'Travel', 0),
    );
    await flush();
    adhkarPlayer.updateLockScreenMetadata.mockClear();
    adhkarPlayer.setLockScreenTrackControls.mockClear();

    adhkarPlayer.updateLockScreenMetadata.mockImplementationOnce(() => {
      throw new Error('artwork rejected');
    });

    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('travel', 'Travel', 1),
    );

    expect(adhkarPlayer.updateLockScreenMetadata).toHaveBeenCalledTimes(2);
    expect(adhkarPlayer.updateLockScreenMetadata).toHaveBeenLastCalledWith({
      title: 'Travel · 2 of 23',
      artist: 'Bayaan',
      albumTitle: 'Travel',
    });
    expect(adhkarPlayer.setLockScreenTrackControls).toHaveBeenCalledWith({
      previous: true,
      next: true,
    });
  });

  it('still applies trackControls even when updateLockScreenMetadata throws twice', () => {
    mockFromModule.mockReturnValue({
      downloadAsync: mockDownloadAsync,
      localUri: null,
      uri: '',
    });
    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('saved', 'Saved', 0),
    );
    adhkarPlayer.updateLockScreenMetadata.mockImplementation(() => {
      throw new Error('native metadata failure');
    });

    lockScreenService.activateAdhkar(
      asPlayer(adhkarPlayer),
      makeSession('saved', 'Saved', 1),
    );

    expect(adhkarPlayer.setLockScreenTrackControls).toHaveBeenCalledWith({
      previous: true,
      next: true,
    });
  });
});
