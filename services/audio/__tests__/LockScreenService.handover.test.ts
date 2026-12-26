// @ai-generated
/**
 * Who holds the lock screen between the main player and verse audio in the
 * Mushaf, and what artwork the main player may hand to the native side.
 */

const mockMainPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
};

let mockMushafPlayer = {
  setActiveForLockScreen: jest.fn(),
  updateLockScreenMetadata: jest.fn(),
  clearLockScreenControls: jest.fn(),
};

let mockActiveSource = 'none';
let mockLocalUri: string | null = 'file:///cache/reciter.png';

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
      reciterName: 'Test Reciter',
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
  audioCoordinator: {getActiveSource: () => mockActiveSource},
}));

jest.mock('expo-asset', () => ({
  Asset: {
    fromModule: () => ({
      downloadAsync: () => Promise.resolve(),
      get localUri() {
        return mockLocalUri;
      },
      uri: 'assets_reciterimages_bundled',
    }),
  },
}));

jest.mock('@/utils/reciterImageLookup', () => ({
  getLocalReciterImage: (name: string) =>
    name === 'Bundled Reciter' ? 42 : undefined,
}));

import {Platform} from 'react-native';
import {lockScreenService} from '../LockScreenService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';

const setMain = (state: object) =>
  (usePlayerStore as unknown as {setState: (s: object) => void}).setState(
    state,
  );
const setMushaf = (state: object) =>
  (useMushafPlayerStore as unknown as {setState: (s: object) => void}).setState(
    state,
  );

function track(id: string, artwork?: string, reciterName = 'Test Reciter') {
  return {id, title: `Track ${id}`, artist: reciterName, reciterName, artwork};
}

const flush = () => new Promise<void>(r => setTimeout(r, 0));

const mainActivations = () =>
  mockMainPlayer.setActiveForLockScreen.mock.calls.map(
    ([, metadata]) => metadata as {title: string; artworkUrl?: string},
  );

beforeEach(async () => {
  mockMushafPlayer = {
    setActiveForLockScreen: jest.fn(),
    updateLockScreenMetadata: jest.fn(),
    clearLockScreenControls: jest.fn(),
  };
  mockActiveSource = 'none';
  mockLocalUri = 'file:///cache/reciter.png';
  setMain({queue: {tracks: [], currentIndex: 0}, playback: {state: 'paused'}});
  setMushaf({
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
});

describe('verse audio and the lock screen', () => {
  it('takes the lock screen when it plays', () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:5',
      currentVerseLabel: '2:5',
    });

    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMushafPlayer.setActiveForLockScreen.mock.calls[0][1]).toEqual({
      title: 'Al-Baqarah · 2:5',
      artist: 'Test Reciter',
    });
    // The main player's entry goes, so its buttons cannot start a surah
    // over the verse audio.
    expect(mockMainPlayer.clearLockScreenControls).toHaveBeenCalled();
  });

  it('claims it once per player, and again for the next surah’s player', () => {
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:5',
      currentVerseLabel: '2:5',
    });
    setMushaf({currentVerseKey: '2:6', currentVerseLabel: '2:6'});
    const first = mockMushafPlayer;
    expect(first.setActiveForLockScreen).toHaveBeenCalledTimes(1);

    // The next surah gets a new player.
    mockMushafPlayer = {
      setActiveForLockScreen: jest.fn(),
      updateLockScreenMetadata: jest.fn(),
      clearLockScreenControls: jest.fn(),
    };
    setMushaf({
      playbackState: 'playing',
      currentSurah: 3,
      currentVerseKey: '3:1',
      currentVerseLabel: '3:1',
    });

    expect(first.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
  });

  // @ai-start
  it('a next surah cued while paused claims it for its player', () => {
    setMushaf({playbackState: 'playing', currentSurah: 2});
    setMushaf({playbackState: 'paused'});
    const first = mockMushafPlayer;
    expect(first.setActiveForLockScreen).toHaveBeenCalledTimes(1);

    // Next on the last verse while paused: the next surah loads in a new
    // player (releasing the old one cleared the entry on iOS) and stays
    // paused.
    mockMushafPlayer = {
      setActiveForLockScreen: jest.fn(),
      updateLockScreenMetadata: jest.fn(),
      clearLockScreenControls: jest.fn(),
    };
    setMushaf({playbackState: 'loading', currentSurah: 3});
    expect(mockMushafPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
    setMushaf({playbackState: 'paused'});

    expect(first.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMushafPlayer.setActiveForLockScreen.mock.calls[0][1]).toEqual({
      title: "Ali 'Imran",
      artist: 'Test Reciter',
    });
  });

  it('a paused Mushaf does not take it back from the main player', () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    setMushaf({playbackState: 'playing', currentSurah: 2});
    setMushaf({playbackState: 'paused'});
    mockActiveSource = 'main';
    setMain({
      queue: {tracks: [track('b')], currentIndex: 0},
      playback: {state: 'playing'},
    });
    mockMushafPlayer.setActiveForLockScreen.mockClear();

    setMushaf({currentVerseKey: '2:7', currentVerseLabel: '2:7'});
    expect(mockMushafPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
  });

  it('a paused Mushaf cuing the next surah does not steal it back from the main player', () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:286',
      currentVerseLabel: '2:286',
    });
    setMushaf({playbackState: 'paused'});
    mockActiveSource = 'main';
    setMain({
      queue: {tracks: [track('b')], currentIndex: 0},
      playback: {state: 'playing'},
    });
    mockMainPlayer.clearLockScreenControls.mockClear();

    // Next on the last verse while paused: loads surah 3 in a new player and
    // stays paused while the main player is still playing.
    mockMushafPlayer = {
      setActiveForLockScreen: jest.fn(),
      updateLockScreenMetadata: jest.fn(),
      clearLockScreenControls: jest.fn(),
    };
    setMushaf({playbackState: 'loading', currentSurah: 3});
    setMushaf({
      playbackState: 'paused',
      currentSurah: 3,
      currentVerseKey: '3:1',
      currentVerseLabel: '3:1',
    });

    expect(mockMushafPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
    expect(mockMainPlayer.clearLockScreenControls).not.toHaveBeenCalled();
  });

  it('loading a Mushaf surah while the main player plays does not re-activate main', () => {
    mockActiveSource = 'main';
    setMain({
      queue: {tracks: [track('a')], currentIndex: 0},
      playback: {state: 'playing'},
    });
    mockMainPlayer.setActiveForLockScreen.mockClear();

    setMushaf({playbackState: 'loading', currentSurah: 2});
    // Main player emits progress ticks while Mushaf is still loading.
    setMain({playback: {state: 'playing', position: 10}});
    setMain({playback: {state: 'playing', position: 12}});
    // Load fails and returns to idle.
    setMushaf({playbackState: 'idle'});

    expect(mockMainPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
    expect(mockMushafPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
  });

  it('re-claims the lock screen when the same Mushaf player resumes after main took over', () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    mockActiveSource = 'mushaf';
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:5',
      currentVerseLabel: '2:5',
    });
    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);

    // Main takes over, pausing the Mushaf (same player instance kept).
    setMushaf({playbackState: 'paused'});
    mockActiveSource = 'main';
    setMain({
      queue: {tracks: [track('b')], currentIndex: 0},
      playback: {state: 'playing'},
    });
    mockMainPlayer.clearLockScreenControls.mockClear();

    // User resumes the paused Mushaf player.
    mockActiveSource = 'mushaf';
    setMushaf({playbackState: 'playing'});

    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(2);
    expect(mockMushafPlayer.setActiveForLockScreen.mock.calls[1][1]).toEqual({
      title: 'Al-Baqarah · 2:5',
      artist: 'Test Reciter',
    });
    expect(mockMainPlayer.clearLockScreenControls).toHaveBeenCalledTimes(1);
  });

  it('uses the new surah name rather than a stale previous surah title before verse 1 arrives', () => {
    mockActiveSource = 'mushaf';
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:286',
      currentVerseLabel: '2:286',
    });
    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    // Initial activation already passed the verse title, no redundant update.
    expect(mockMushafPlayer.updateLockScreenMetadata).not.toHaveBeenCalled();

    // Advance into Surah 3 while in its basmala intro (no verse key yet).
    const nextPlayer = {
      setActiveForLockScreen: jest.fn(),
      updateLockScreenMetadata: jest.fn(),
      clearLockScreenControls: jest.fn(),
    };
    mockMushafPlayer = nextPlayer;
    setMushaf({
      playbackState: 'loading',
      currentSurah: 3,
      numberingMode: 'hafs',
      currentVerseKey: null,
      currentVerseLabel: null,
    });
    expect(nextPlayer.updateLockScreenMetadata).not.toHaveBeenCalled();

    setMushaf({playbackState: 'playing'});
    expect(nextPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(nextPlayer.setActiveForLockScreen.mock.calls[0][1]).toEqual({
      title: "Ali 'Imran",
      artist: 'Test Reciter',
    });
    expect(nextPlayer.updateLockScreenMetadata).not.toHaveBeenCalled();

    // First verse arrives after the intro.
    setMushaf({currentVerseKey: '3:1', currentVerseLabel: '3:1'});
    expect(nextPlayer.updateLockScreenMetadata).toHaveBeenCalledTimes(1);
    expect(nextPlayer.updateLockScreenMetadata).toHaveBeenCalledWith({
      title: "Ali 'Imran · 3:1",
      artist: 'Test Reciter',
    });
  });

  it('updates lock screen metadata when the Mushaf reciter changes while active', () => {
    mockActiveSource = 'mushaf';
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:5',
      currentVerseLabel: '2:5',
      reciterName: 'Test Reciter',
    });
    expect(mockMushafPlayer.updateLockScreenMetadata).not.toHaveBeenCalled();

    setMushaf({reciterName: 'Other Reciter'});
    expect(mockMushafPlayer.updateLockScreenMetadata).toHaveBeenCalledWith({
      title: 'Al-Baqarah · 2:5',
      artist: 'Other Reciter',
    });
  });

  it('retries Mushaf activation if setActiveForLockScreen throws, and does not claim ownership until it succeeds', () => {
    const originalOS = Platform.OS;
    Platform.OS = 'ios';
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    try {
      const nextVerse = jest.fn();
      mockMushafPlayer.setActiveForLockScreen.mockImplementationOnce(() => {
        throw new Error('transient native failure');
      });
      mockActiveSource = 'mushaf';
      setMushaf({
        playbackState: 'playing',
        currentSurah: 2,
        numberingMode: 'hafs',
        currentVerseKey: '2:5',
        currentVerseLabel: '2:5',
        nextVerse,
      });

      // Activation failed, so car skip does not claim Mushaf holds the entry.
      expect(lockScreenService.skipMushafVerseIfHeld(true)).toBe(false);
      expect(nextVerse).not.toHaveBeenCalled();

      // Next verse retries activation and succeeds.
      setMushaf({currentVerseKey: '2:6', currentVerseLabel: '2:6'});
      expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(2);
      expect(mockMushafPlayer.setActiveForLockScreen.mock.calls[1][1]).toEqual({
        title: 'Al-Baqarah · 2:6',
        artist: 'Test Reciter',
      });
      expect(lockScreenService.skipMushafVerseIfHeld(true)).toBe(true);
      expect(nextVerse).toHaveBeenCalledTimes(1);
    } finally {
      warn.mockRestore();
      Platform.OS = originalOS;
    }
  });

  it('restores the Mushaf entry on startSync() after a provider handover while Mushaf plays or owns pause', async () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    mockActiveSource = 'mushaf';
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'disabled',
      currentVerseKey: null,
      currentVerseLabel: null,
    });

    // Simulate ExpoAudioProvider stopSync -> startSync handover while playing.
    lockScreenService.stopSync();
    jest.clearAllMocks();
    await lockScreenService.startSync();

    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMushafPlayer.setActiveForLockScreen.mock.calls[0][1]).toEqual({
      title: 'Al-Baqarah',
      artist: 'Test Reciter',
    });
    expect(mockMainPlayer.setActiveForLockScreen).not.toHaveBeenCalled();

    // Handover while Mushaf is paused as the active source also keeps Mushaf.
    setMushaf({playbackState: 'paused'});
    lockScreenService.stopSync();
    jest.clearAllMocks();
    await lockScreenService.startSync();

    expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMainPlayer.setActiveForLockScreen).not.toHaveBeenCalled();

    // Handover when main is the active source restores main instead.
    mockActiveSource = 'main';
    lockScreenService.stopSync();
    jest.clearAllMocks();
    await lockScreenService.startSync();

    expect(mockMainPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);
    expect(mockMushafPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
  });
  // @ai-end

  it('gives the lock screen back when the main player plays, without a Stop', () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    setMushaf({playbackState: 'playing', currentSurah: 2});
    // Starting a surah pauses the verse audio; it does not make it idle.
    setMushaf({playbackState: 'paused'});
    mockMainPlayer.setActiveForLockScreen.mockClear();

    mockActiveSource = 'main';
    setMain({
      queue: {tracks: [track('b')], currentIndex: 0},
      playback: {state: 'playing'},
    });
    expect(mainActivations().map(m => m.title)).toEqual(['Track b']);

    // And it keeps following the main player's tracks from here on.
    setMain({queue: {tracks: [track('c')], currentIndex: 0}});
    expect(mainActivations().map(m => m.title)).toEqual(['Track b', 'Track c']);
  });

  it('keeps the lock screen while the main player is only paused', () => {
    setMain({queue: {tracks: [track('a')], currentIndex: 0}});
    setMushaf({playbackState: 'playing', currentSurah: 2});
    mockMainPlayer.setActiveForLockScreen.mockClear();

    mockActiveSource = 'mushaf';
    setMain({queue: {tracks: [track('b')], currentIndex: 0}});

    expect(mockMainPlayer.setActiveForLockScreen).not.toHaveBeenCalled();
  });
});

describe('main player artwork', () => {
  it('passes a remote photo through', () => {
    setMain({
      queue: {
        tracks: [track('a', 'https://cdn.example.com/reciter.jpg')],
        currentIndex: 0,
      },
    });

    expect(mainActivations()[0].artworkUrl).toBe(
      'https://cdn.example.com/reciter.jpg',
    );
  });

  it('never hands over a value that is not a loadable url', () => {
    // Android reads the field as a java.net.URL and rejects the whole call
    // for these, which left no lock screen controls at all.
    for (const artwork of [
      'assets_reciterimages_someone',
      'data:image/png;base64,AAAA',
      '',
    ]) {
      mockMainPlayer.setActiveForLockScreen.mockClear();
      setMain({
        queue: {
          tracks: [track(`t-${artwork.length}`, artwork, 'No Photo')],
          currentIndex: 0,
        },
      });
      const [metadata] = mainActivations();
      expect(metadata.title).toBeDefined();
      expect('artworkUrl' in metadata).toBe(false);
    }
  });

  it('adds a bundled photo once it has been copied to a file', async () => {
    setMain({
      queue: {
        tracks: [track('a', 'assets_reciterimages_bundled', 'Bundled Reciter')],
        currentIndex: 0,
      },
    });
    expect('artworkUrl' in mainActivations()[0]).toBe(false);

    await flush();

    expect(mockMainPlayer.updateLockScreenMetadata).toHaveBeenCalledWith(
      expect.objectContaining({artworkUrl: 'file:///cache/reciter.png'}),
    );
  });

  it('still sets up the controls when the call is rejected with artwork', () => {
    mockMainPlayer.setActiveForLockScreen.mockImplementationOnce(() => {
      throw new Error('Cannot cast to URL');
    });
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);

    setMain({
      queue: {
        tracks: [track('a', 'https://cdn.example.com/reciter.jpg')],
        currentIndex: 0,
      },
    });

    expect(mockMainPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(2);
    expect(mainActivations()[1]).toEqual({
      title: 'Track a',
      artist: 'Test Reciter',
    });
    warn.mockRestore();
  });
});

// @ai-start
describe('next / previous from the car while verse audio holds the entry', () => {
  const originalOS = Platform.OS;
  afterEach(() => {
    Platform.OS = originalOS;
  });

  it('on iOS, move by verse in the Mushaf, and say so', () => {
    Platform.OS = 'ios';
    const nextVerse = jest.fn();
    const previousVerse = jest.fn();
    setMushaf({
      playbackState: 'playing',
      currentSurah: 2,
      numberingMode: 'hafs',
      currentVerseKey: '2:5',
      currentVerseLabel: '2:5',
      nextVerse,
      previousVerse,
    });

    expect(lockScreenService.skipMushafVerseIfHeld(true)).toBe(true);
    expect(lockScreenService.skipMushafVerseIfHeld(false)).toBe(true);
    expect(nextVerse).toHaveBeenCalledTimes(1);
    expect(previousVerse).toHaveBeenCalledTimes(1);
  });

  it('are left to the surah queue when the Mushaf does not hold it', () => {
    const nextVerse = jest.fn();
    setMushaf({nextVerse, previousVerse: jest.fn()});
    expect(lockScreenService.skipMushafVerseIfHeld(true)).toBe(false);
    expect(nextVerse).not.toHaveBeenCalled();
  });

  it('on iOS, move by verse while it is paused too', () => {
    // CarPlay's Now Playing shows the paused verse audio.
    Platform.OS = 'ios';
    const nextVerse = jest.fn();
    setMushaf({playbackState: 'playing', currentSurah: 2, nextVerse});
    setMushaf({playbackState: 'paused'});

    expect(lockScreenService.skipMushafVerseIfHeld(true)).toBe(true);
    expect(nextVerse).toHaveBeenCalledTimes(1);
  });

  // Android Auto shows the car bridge's now playing, the surah queue, and
  // never this entry. Moving the hidden verse audio left its screen as it
  // was, so next / previous there seemed to do nothing.
  it.each(['playing', 'paused'])(
    'on Android, are left to the surah queue Android Auto shows (verse audio %s)',
    playbackState => {
      Platform.OS = 'android';
      const nextVerse = jest.fn();
      const previousVerse = jest.fn();
      setMushaf({
        playbackState: 'playing',
        currentSurah: 2,
        nextVerse,
        previousVerse,
      });
      setMushaf({playbackState});
      // The verse audio does hold the phone's entry.
      expect(mockMushafPlayer.setActiveForLockScreen).toHaveBeenCalledTimes(1);

      expect(lockScreenService.skipMushafVerseIfHeld(true)).toBe(false);
      expect(lockScreenService.skipMushafVerseIfHeld(false)).toBe(false);
      expect(nextVerse).not.toHaveBeenCalled();
      expect(previousVerse).not.toHaveBeenCalled();
    },
  );
});
// @ai-end
