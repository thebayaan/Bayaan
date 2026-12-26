// @ai-generated
/**
 * Integration tests for Mushaf lock-screen ownership using the real
 * AudioCoordinator, real MushafAudioService, real LockScreenService, and real
 * adhkar session store (only native AudioPlayer instances and player/mushaf
 * stores' persistence are faked).
 */

interface FakeAudioPlayer {
  id: number;
  loop: boolean;
  playing: boolean;
  isLoaded: boolean;
  isBuffering: boolean;
  currentTime: number;
  duration: number;
  setPlaybackRate: jest.Mock;
  play: jest.Mock;
  pause: jest.Mock;
  seekTo: jest.Mock;
  remove: jest.Mock;
  setActiveForLockScreen: jest.Mock;
  updateLockScreenMetadata: jest.Mock;
  clearLockScreenControls: jest.Mock;
  addListener: jest.Mock;
  emitStatus: (status: Record<string, unknown>) => void;
}

const mockCreatedMushafPlayers: FakeAudioPlayer[] = [];

function mockCreateFakeAudioPlayer(): FakeAudioPlayer {
  const listeners: Array<(status: Record<string, unknown>) => void> = [];
  const player: FakeAudioPlayer = {
    id: mockCreatedMushafPlayers.length + 1,
    loop: false,
    playing: false,
    isLoaded: true,
    isBuffering: false,
    currentTime: 0,
    duration: 120,
    setPlaybackRate: jest.fn(),
    play: jest.fn(() => {
      player.playing = true;
    }),
    pause: jest.fn(() => {
      player.playing = false;
    }),
    seekTo: jest.fn(),
    remove: jest.fn(),
    setActiveForLockScreen: jest.fn(),
    updateLockScreenMetadata: jest.fn(),
    clearLockScreenControls: jest.fn(),
    addListener: jest.fn(
      (_event: string, cb: (status: Record<string, unknown>) => void) => {
        listeners.push(cb);
        return {
          remove: () => {
            const idx = listeners.indexOf(cb);
            if (idx >= 0) listeners.splice(idx, 1);
          },
        };
      },
    ),
    emitStatus: (status: Record<string, unknown>) => {
      listeners.forEach(cb => cb(status));
    },
  };
  mockCreatedMushafPlayers.push(player);
  return player;
}

const mockMainPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
};

const mockAdhkarPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
  setLockScreenTrackControls: jest.fn(),
};

jest.mock('expo-audio', () => ({
  createAudioPlayer: jest.fn(() => mockCreateFakeAudioPlayer()),
}));

jest.mock('@/services/player/store/playerStore', () => {
  const {create} = jest.requireActual('zustand');
  const usePlayerStore = create(
    (set: (p: Record<string, unknown>) => void) => ({
      queue: {tracks: [], currentIndex: 0},
      playback: {state: 'paused'},
      pause: () => set({playback: {state: 'paused'}}),
    }),
  );
  return {usePlayerStore};
});

jest.mock('@/store/mushafPlayerStore', () => {
  const {create} = jest.requireActual('zustand');
  const useMushafPlayerStore = create(
    (set: (p: Record<string, unknown>) => void) => ({
      playbackState: 'idle',
      currentSurah: 0,
      currentVerseKey: null,
      currentVerseLabel: null,
      numberingMode: null,
      reciterName: 'Test Reciter',
      setPlaybackState: (playbackState: string) => set({playbackState}),
    }),
  );
  return {useMushafPlayerStore};
});

jest.mock('../ExpoAudioService', () => ({
  expoAudioService: {getPlayer: () => mockMainPlayer},
}));

jest.mock('@/services/adhkar/playback/adhkarArtwork', () => ({
  cachedAdhkarArtworkUri: () => undefined,
  loadAdhkarArtworkUri: () => Promise.resolve(null),
}));

jest.mock('@/services/recitation/activeSession', () => ({
  activeSessionPurpose: () => null,
}));

jest.mock('expo-asset', () => ({
  Asset: {
    fromModule: () => ({
      downloadAsync: () => Promise.resolve(),
      localUri: null,
      uri: '',
    }),
  },
}));

jest.mock('@/utils/reciterImageLookup', () => ({
  getLocalReciterImage: () => undefined,
}));

import type {AudioPlayer} from 'expo-audio';
import {audioCoordinator} from '../AudioCoordinator';
import {lockScreenService} from '../LockScreenService';
import {mushafAudioService} from '../MushafAudioService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {useAdhkarSessionStore} from '@/store/adhkarSessionStore';
import type {AdhkarSession} from '@/services/adhkar/playback/types';

type SettableStore = {setState: (s: object) => void};
const mainStore = usePlayerStore as unknown as SettableStore;
const mushafStore = useMushafPlayerStore as unknown as SettableStore;

const mainTrack = {
  id: 'main-1',
  title: 'Al-Fatihah',
  artist: 'Main Reciter',
  reciterName: 'Main Reciter',
};

const adhkarSession: AdhkarSession = {
  listId: 'morning-adhkar',
  listTitle: 'Morning Adhkar',
  items: [
    {dhikrId: '1', audioFile: '1.mp3', playable: true, preview: ''},
    {dhikrId: '2', audioFile: '2.mp3', playable: true, preview: ''},
  ],
  index: 0,
  mode: 'all',
  loop: false,
  status: 'playing',
  error: false,
  trackToken: 1,
  positionSec: 0,
  lastActiveAt: 0,
};

const asPlayer = (p: object): AudioPlayer => p as unknown as AudioPlayer;

beforeEach(async () => {
  mockCreatedMushafPlayers.length = 0;
  jest.clearAllMocks();
  mushafAudioService.stop();
  audioCoordinator.sourceDidStop('main');
  audioCoordinator.sourceDidStop('mushaf');
  audioCoordinator.sourceDidStop('adhkar');
  useAdhkarSessionStore.setState({session: null});
  mainStore.setState({
    queue: {tracks: [mainTrack], currentIndex: 0},
    playback: {state: 'paused'},
  });
  mushafStore.setState({
    playbackState: 'idle',
    currentSurah: 0,
    currentVerseKey: null,
    currentVerseLabel: null,
    numberingMode: null,
    reciterName: 'Test Reciter',
  });
  await lockScreenService.startSync();
  jest.clearAllMocks();
});

afterEach(() => {
  lockScreenService.stopSync();
  mushafAudioService.stop();
});

describe('Mushaf lock-screen end-to-end ownership', () => {
  it('takes over from Main, advances surahs without stale titles, and restores Main on Stop', () => {
    // 1. Main plays first.
    audioCoordinator.mainWillPlay();
    mainStore.setState({playback: {state: 'playing'}});

    // 2. Mushaf loads Surah 2 and plays (startPlayback sequence).
    mushafStore.setState({playbackState: 'loading'});
    mushafAudioService.loadSurah(2, 'https://cdn.example.com/2.mp3', [
      {
        surahNumber: 2,
        ayahNumber: 1,
        timestampFrom: 0,
        timestampTo: 5000,
        durationMs: 5000,
      },
    ]);
    const p1 = mockCreatedMushafPlayers[0];
    mushafStore.setState({
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:1',
      currentVerseLabel: '2:1',
    });
    mushafAudioService.play();
    mushafStore.setState({playbackState: 'playing'});

    expect(audioCoordinator.getActiveSource()).toBe('mushaf');
    expect(usePlayerStore.getState().playback.state).toBe('paused');
    expect(mockMainPlayer.clearLockScreenControls).toHaveBeenCalledTimes(1);
    expect(p1.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(p1.setActiveForLockScreen).toHaveBeenCalledWith(
      true,
      {title: 'Al-Baqarah · 2:1', artist: 'Test Reciter'},
      {showSeekForward: false, showSeekBackward: false},
    );
    expect(p1.updateLockScreenMetadata).not.toHaveBeenCalled();

    // 3. Surah 2 finishes and Surah 3 loads in its intro (no verse key yet).
    mushafStore.setState({playbackState: 'loading'});
    mushafAudioService.loadSurah(3, 'https://cdn.example.com/3.mp3', [
      {
        surahNumber: 3,
        ayahNumber: 1,
        timestampFrom: 4000,
        timestampTo: 9000,
        durationMs: 5000,
      },
    ]);
    const p2 = mockCreatedMushafPlayers[1];
    mushafStore.setState({
      currentSurah: 3,
      numberingMode: 'hafs',
      currentVerseKey: null,
      currentVerseLabel: null,
    });
    mushafAudioService.play();
    mushafStore.setState({playbackState: 'playing'});

    expect(p1.clearLockScreenControls).toHaveBeenCalledTimes(1);
    expect(p1.remove).toHaveBeenCalledTimes(1);
    expect(p2.setActiveForLockScreen).toHaveBeenCalledWith(
      true,
      {title: "Ali 'Imran", artist: 'Test Reciter'},
      {showSeekForward: false, showSeekBackward: false},
    );

    // 4. Stop clears p2 and restores Main.
    mockMainPlayer.setActiveForLockScreen.mockClear();
    mushafAudioService.stop();
    mushafStore.setState({
      playbackState: 'idle',
      currentSurah: 0,
      currentVerseKey: null,
      currentVerseLabel: null,
    });

    expect(p2.clearLockScreenControls).toHaveBeenCalledTimes(1);
    expect(mockMainPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
  });

  it('Adhkar playing -> Mushaf resume switches cleanly without flashing Main on the lock screen', () => {
    // Prepare a paused Mushaf player.
    mushafAudioService.loadSurah(2, 'https://cdn.example.com/2.mp3', []);
    const mushafPlayer = mockCreatedMushafPlayers[0];
    mushafStore.setState({
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:5',
      currentVerseLabel: '2:5',
    });
    mushafAudioService.play();
    mushafStore.setState({playbackState: 'playing'});

    // Adhkar starts and takes over.
    useAdhkarSessionStore.getState().dispatch({
      type: 'pressPlayAll',
      source: {
        listId: 'morning-adhkar',
        listTitle: 'Morning Adhkar',
        items: adhkarSession.items,
      },
    });
    const createdSession = useAdhkarSessionStore.getState().session;
    if (!createdSession) throw new Error('expected adhkar session');
    useAdhkarSessionStore
      .getState()
      .dispatch({type: 'playStarted', token: createdSession.trackToken});
    const playingSession = useAdhkarSessionStore.getState().session;
    if (!playingSession) throw new Error('expected playing adhkar session');
    audioCoordinator.adhkarWillPlay();
    lockScreenService.activateAdhkar(
      asPlayer(mockAdhkarPlayer),
      playingSession,
    );

    // Mirror adhkarPlaybackEngine clearing lock screen when otherAudioStarted pauses it.
    const unsubAdhkar = useAdhkarSessionStore.subscribe((state, prev) => {
      if (
        prev.session?.status === 'playing' &&
        state.session?.status === 'paused' &&
        audioCoordinator.getActiveSource() !== 'adhkar'
      ) {
        lockScreenService.clearAdhkar(asPlayer(mockAdhkarPlayer));
      }
    });

    mockMainPlayer.setActiveForLockScreen.mockClear();
    mushafPlayer.setActiveForLockScreen.mockClear();
    mockAdhkarPlayer.clearLockScreenControls.mockClear();

    try {
      // User taps Resume in MushafPlayerBar / mushaf.tsx / keyActions.ts.
      mushafAudioService.play();
      mushafStore.setState({playbackState: 'playing'});
    } finally {
      unsubAdhkar();
    }

    expect(mockAdhkarPlayer.clearLockScreenControls).toHaveBeenCalledTimes(1);
    expect(mockMainPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
    expect(mushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mushafPlayer.setActiveForLockScreen).toHaveBeenCalledWith(
      true,
      {title: 'Al-Baqarah · 2:5', artist: 'Test Reciter'},
      {showSeekForward: false, showSeekBackward: false},
    );
  });

  it('paused cross-surah cue does not steal from Main, and later resuming that surah claims the lock screen', () => {
    mushafAudioService.loadSurah(2, 'https://cdn.example.com/2.mp3', []);
    mushafStore.setState({
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:286',
      currentVerseLabel: '2:286',
    });
    mushafAudioService.play();
    mushafStore.setState({playbackState: 'playing'});

    // Main takes over, pausing Mushaf.
    audioCoordinator.mainWillPlay();
    mainStore.setState({playback: {state: 'playing'}});
    mockMainPlayer.clearLockScreenControls.mockClear();

    // User cues Surah 3 while Mushaf is paused (keepPaused = true).
    mushafStore.setState({playbackState: 'loading'});
    mushafAudioService.loadSurah(3, 'https://cdn.example.com/3.mp3', []);
    const p2 = mockCreatedMushafPlayers[1];
    mushafStore.setState({
      playbackState: 'paused',
      currentSurah: 3,
      numberingMode: 'hafs',
      currentVerseKey: '3:1',
      currentVerseLabel: '3:1',
    });

    expect(p2.setActiveForLockScreen).not.toHaveBeenCalled();
    expect(mockMainPlayer.clearLockScreenControls).not.toHaveBeenCalled();

    // Later, user resumes Surah 3 in Mushaf.
    mushafAudioService.play();
    mushafStore.setState({playbackState: 'playing'});

    expect(mockMainPlayer.clearLockScreenControls).toHaveBeenCalledTimes(1);
    expect(p2.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(p2.setActiveForLockScreen).toHaveBeenCalledWith(
      true,
      {title: "Ali 'Imran · 3:1", artist: 'Test Reciter'},
      {showSeekForward: false, showSeekBackward: false},
    );
  });

  it('claims the lock screen when a paused Mushaf player starts from outside (headphones / OS resume)', () => {
    const nowSpy = jest.spyOn(Date, 'now');
    try {
      nowSpy.mockReturnValue(10_000);
      mushafAudioService.setOnPlayingChange(playing => {
        useMushafPlayerStore
          .getState()
          .setPlaybackState(playing ? 'playing' : 'paused');
      });

      mushafAudioService.loadSurah(2, 'https://cdn.example.com/2.mp3', []);
      const mushafPlayer = mockCreatedMushafPlayers[0];
      mushafStore.setState({
        currentSurah: 2,
        numberingMode: 'hafs',
        currentVerseKey: '2:5',
        currentVerseLabel: '2:5',
      });
      mushafAudioService.play();
      mushafStore.setState({playbackState: 'playing'});

      // Main takes over, pausing Mushaf.
      audioCoordinator.mainWillPlay();
      mainStore.setState({playback: {state: 'playing'}});
      mushafPlayer.setActiveForLockScreen.mockClear();

      // Past NATIVE_SETTLE_MS, OS resumes the Mushaf player externally.
      nowSpy.mockReturnValue(12_000);
      mushafPlayer.playing = true;
      mushafPlayer.emitStatus({
        isLoaded: true,
        playing: true,
        isBuffering: false,
        didJustFinish: false,
        currentTime: 5,
        duration: 120,
      });

      expect(audioCoordinator.getActiveSource()).toBe('mushaf');
      expect(mushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
      expect(mushafPlayer.setActiveForLockScreen).toHaveBeenCalledWith(
        true,
        {title: 'Al-Baqarah · 2:5', artist: 'Test Reciter'},
        {showSeekForward: false, showSeekBackward: false},
      );
    } finally {
      nowSpy.mockRestore();
    }
  });
});
