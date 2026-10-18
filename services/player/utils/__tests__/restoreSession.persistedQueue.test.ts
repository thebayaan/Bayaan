/**
 * @ai TECH_DEBT #271 — a restored track must play after a cold start, for each
 * entry point that can start a play.
 *
 * Device defect (3.2.2 (2579) and 3.2.1 (vc2027), Android): play a surah from
 * a playlist, pause, force-stop, open the app, tap Play in the mini player.
 * The button showed Pause and no audio played. A play from a playlist writes
 * no recent track, so restoreSession() returned early and loaded no source,
 * but the hydrated player queue still showed the track.
 *
 * Each test runs the writes that one entry point makes, a progress tick and a
 * pause, then a "restart": the stores hydrate again from storage, and the audio
 * service starts with no player and no source. Then restoreSession() runs, the
 * player arrives, and the user taps Play.
 *
 * These tests use the REAL ExpoAudioService, the REAL playerStore, the REAL
 * recentlyPlayedStore and the REAL restoreSession. The catalog, the URL
 * builder, the native player and the side-effect services are fakes.
 */

jest.mock('expo-audio', () => ({
  setAudioModeAsync: jest.fn(() => Promise.resolve()),
}));

jest.mock('@/services/diagnostics/playbackHealth', () => ({
  notePlaybackLoad: jest.fn(),
  notePlaybackPaused: jest.fn(),
  notePlaybackPlayRequested: jest.fn(),
  notePlaybackAutoPlayLoad: jest.fn(),
}));

jest.mock('@/services/diagnostics/diagnostics', () => ({
  diagBreadcrumb: jest.fn(),
}));

// The real module starts a module-level interval (AsyncExpiringMap) that keeps
// Jest from exiting. The storage layer calls only these two functions.
jest.mock('@sentry/react-native', () => ({
  addBreadcrumb: jest.fn(),
  captureMessage: jest.fn(),
}));

jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mainWillPlay: jest.fn()},
}));

jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackPlaybackSkipped: jest.fn(),
    trackPlaybackSeeked: jest.fn(),
    trackRateChanged: jest.fn(),
  },
}));

// recentlyPlayedStore mirrors explicit plays to QF when signed in.
jest.mock('@/services/userState', () => ({
  enqueueReadingSessionSync: jest.fn(),
}));

// A two-reciter catalog. Reciter B has one rewayah with surahs 1-114.
type FakeRewayat = {id: string; surah_list: number[]};
type FakeReciter = {id: string; name: string; rewayat: FakeRewayat[]};
const ALL_SURAHS = Array.from({length: 114}, (_, i) => i + 1);
const mockCatalog: FakeReciter[] = [
  {
    id: 'reciter-a',
    name: 'Reciter A',
    rewayat: [{id: 'rw-a', surah_list: ALL_SURAHS}],
  },
  {
    id: 'reciter-b',
    name: 'Reciter B',
    rewayat: [{id: 'rw-b', surah_list: ALL_SURAHS}],
  },
];

jest.mock('@/services/dataService', () => ({
  getAvailableSurahsForRewayat: jest.fn(async (rewayatId: string) => {
    for (const r of mockCatalog) {
      const rw = r.rewayat.find(x => x.id === rewayatId);
      if (rw) return rw.surah_list;
    }
    return [];
  }),
  getSurahById: (id: number) => ({id, name: `Surah ${id}`}),
  getReciterByIdSync: (id: string) => mockCatalog.find(r => r.id === id),
}));

// The downloads that exist now: `${reciterId}:${surahId}:${rewayatId}`.
const mockDownloaded = new Set<string>();

// Same contract as utils/audioUtils: a downloaded surah resolves to a file in
// the CURRENT app container, otherwise to the rewayah server. It throws when
// the rewayah is not in the catalog, as generateAudioUrl() does.
jest.mock('@/utils/audioUtils', () => ({
  generateSmartAudioUrl: (
    reciter: {id: string; rewayat: {id: string}[]},
    surahId: string,
    rewayatId?: string,
  ) => {
    const rw = rewayatId
      ? reciter.rewayat.find(r => r.id === rewayatId)
      : reciter.rewayat[0];
    if (!rw) throw new Error('No rewayat found for reciter');
    if (mockDownloaded.has(`${reciter.id}:${surahId}:${rw.id}`)) {
      return `file:///container-new/Documents/${reciter.id}-${surahId}.mp3`;
    }
    return `https://cdn.example.test/${rw.id}/${surahId.padStart(3, '0')}.mp3`;
  },
}));

jest.mock('@/utils/artworkUtils', () => ({
  getReciterArtwork: () => undefined,
}));

type FakeRecitation = {id: string; filePath: string};
const mockRecitations: FakeRecitation[] = [];
jest.mock('@/store/uploadsStore', () => ({
  useUploadsStore: {getState: () => ({recitations: mockRecitations})},
}));

jest.mock('@/utils/track', () => ({
  createUserUploadTrack: (recitation: {id: string; filePath: string}) => ({
    id: `upload-${recitation.id}`,
    url: `file:///container-new/Documents/uploads/${recitation.filePath}`,
    title: 'My upload',
    artist: 'My Recitations',
    reciterId: '',
    reciterName: 'My Recitations',
    isUserUpload: true,
    userRecitationId: recitation.id,
  }),
}));

import {restoreSession} from '../restoreSession';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {RECITERS, type Reciter} from '@/data/reciterData';
import {SURAHS} from '@/data/surahData';
import type {Track} from '@/types/audio';

/** The slice of expo-audio's AudioPlayer that ExpoAudioService uses. */
class FakeAudioPlayer {
  isLoaded = false;
  playing = false;
  isBuffering = false;
  currentTime = 0;
  duration = 0;
  playbackRate = 1;
  volume = 1;
  muted = false;
  sources: string[] = [];
  private listeners = new Set<(s: {isLoaded: boolean}) => void>();

  replace = jest.fn(async (source: {uri: string}) => {
    this.sources.push(source.uri);
    this.isLoaded = false;
    this.currentTime = 0;
    // The new source loads a moment later, as on a device.
    setTimeout(() => {
      this.isLoaded = true;
      this.duration = 300;
      this.emit(false);
      this.emit(true);
    }, 5);
  });

  // No source: play() changes nothing that the user can hear. That is the
  // device defect, so the tests check the loaded source, not this flag.
  play = jest.fn(async () => {
    this.playing = true;
  });

  pause = jest.fn(async () => {
    this.playing = false;
  });

  seekTo = jest.fn(async (sec: number) => {
    this.currentTime = sec;
  });

  setPlaybackRate = jest.fn();

  addListener(event: string, cb: (s: {isLoaded: boolean}) => void) {
    if (event === 'playbackStatusUpdate') this.listeners.add(cb);
    return {
      remove: () => {
        this.listeners.delete(cb);
      },
    };
  }

  private emit(isLoaded: boolean) {
    for (const cb of [...this.listeners]) cb({isLoaded});
  }
}

const sleep = (ms: number) => new Promise<void>(r => setTimeout(r, ms));

function inject(player: FakeAudioPlayer): void {
  expoAudioService.setPlayer(
    player as unknown as Parameters<typeof expoAudioService.setPlayer>[0],
  );
}

function catalogReciter(id: string): Reciter {
  const r = RECITERS.find(x => x.id === id);
  if (!r) throw new Error(`no reciter ${id}`);
  return r;
}

function surah(id: number) {
  const s = SURAHS.find(x => x.id === id);
  if (!s) throw new Error(`no surah ${id}`);
  return s;
}

/** A remote catalog URL, as the fake URL builder returns it. */
function cdnUrl(rewayatId: string, surahId: number): string {
  return `https://cdn.example.test/${rewayatId}/${String(surahId).padStart(3, '0')}.mp3`;
}

/** The track that utils/track createTrack() builds (playlist, collection). */
function catalogTrack(reciterId: string, surahId: number, url?: string): Track {
  const r = mockCatalog.find(x => x.id === reciterId);
  if (!r) throw new Error(`no reciter ${reciterId}`);
  const rewayatId = r.rewayat[0].id;
  return {
    id: `${reciterId}-${surahId}`,
    url: url ?? cdnUrl(rewayatId, surahId),
    title: `Surah ${surahId}`,
    artist: r.name,
    reciterId,
    reciterName: r.name,
    surahId: String(surahId),
    rewayatId,
    duration: 0,
  };
}

let player: FakeAudioPlayer;

/** The first session: the native player exists. */
function startFirstSession(): void {
  player = new FakeAudioPlayer();
  inject(player);
}

/**
 * The progress write that ExpoAudioProvider.persistCurrentProgress makes while
 * a track plays: the recent-track progress, then the player store position.
 */
function progressTick(position: number, duration = 300): void {
  const store = usePlayerStore.getState();
  const t = store.queue.tracks[store.queue.currentIndex];
  if (!t) return;
  const progress = position / duration;
  if (t.isUserUpload && t.userRecitationId) {
    useRecentlyPlayedStore
      .getState()
      .updateUploadProgress(t.userRecitationId, progress, duration);
  } else if (t.reciterId && t.surahId) {
    useRecentlyPlayedStore
      .getState()
      .updateProgress(t.reciterId, parseInt(t.surahId, 10), progress, duration);
  }
  store.updatePlaybackState({position, duration});
}

/**
 * Force-stop and open the app. The stores hydrate again from storage, and the
 * audio service has no player and no source. Then the boot runs
 * restoreSession(), and ExpoAudioProvider injects a new player.
 */
async function restartAndRestore(): Promise<FakeAudioPlayer> {
  await sleep(10); // Let the persist writes reach storage.
  expoAudioService.reset();
  await usePlayerStore.persist.rehydrate();
  await useRecentlyPlayedStore.persist.rehydrate();
  await restoreSession();
  const next = new FakeAudioPlayer();
  inject(next); // The natural order: setPlayer before the 100 ms restore timer.
  await sleep(150);
  return next;
}

/** The track that the mini player shows (FloatingPlayer / MiniPlayer). */
function shownTrack(): Track | undefined {
  const {queue} = usePlayerStore.getState();
  return queue.tracks[queue.currentIndex];
}

/**
 * The defect check. A tap on Play in the mini player must play the source of
 * the track that the mini player shows, from the saved position.
 */
async function expectTapOnPlayPlaysShownTrack(
  p: FakeAudioPlayer,
  savedPosition: number,
): Promise<void> {
  const shownUrl = shownTrack()?.url;
  expect(shownUrl).toBeTruthy();
  // The restore loaded the shown track and seeked to the saved position.
  expect(p.sources).toEqual([shownUrl]);
  expect(expoAudioService.getCurrentUrl()).toBe(shownUrl);
  expect(p.seekTo).toHaveBeenCalledWith(savedPosition);

  await usePlayerStore.getState().play();

  expect(p.play).toHaveBeenCalledTimes(1);
  expect(p.sources).toEqual([shownUrl]); // Play did not need a new load.
  expect(usePlayerStore.getState().playback.state).toBe('playing');
}

beforeAll(() => {
  // The in-memory catalog that the app loads before restoreSession().
  RECITERS.splice(0, RECITERS.length, ...(mockCatalog as unknown as Reciter[]));
});

beforeEach(async () => {
  jest.clearAllMocks();
  mockDownloaded.clear();
  mockRecitations.splice(0);
  expoAudioService.reset();
  usePlayerStore.getState().reset();
  useRecentlyPlayedStore.getState().reset();
  await sleep(5);
});

describe('restoreSession — TECH_DEBT #271 (the device repro)', () => {
  it('P1: a play from a playlist on a fresh install -> after a restart, a tap on Play plays the shown track', async () => {
    startFirstSession();
    // PlaylistDetail.handleSurahPress: the tapped track first, then the rest.
    const playlist = [
      catalogTrack('reciter-b', 11),
      catalogTrack('reciter-a', 2),
    ];
    await usePlayerStore.getState().updateQueue(playlist, 0);
    await usePlayerStore.getState().play();
    progressTick(18);
    await usePlayerStore.getState().pause();

    // The cause: a playlist play writes no recent track.
    expect(useRecentlyPlayedStore.getState().recentTracks).toEqual([]);

    const p = await restartAndRestore();

    expect(shownTrack()?.id).toBe('reciter-b-11');
    await expectTapOnPlayPlaysShownTrack(p, 18);
    // The restore keeps the user's session: the playlist queue and its order.
    expect(usePlayerStore.getState().queue.tracks.map(t => t.id)).toEqual([
      'reciter-b-11',
      'reciter-a-2',
    ]);
  });
});

describe('restoreSession — the other entry points', () => {
  it('E1: a surah link (app/reciter/[slug]/[surah]) writes no recent track -> the shown track plays', async () => {
    startFirstSession();
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-a', 36)], 0);
    progressTick(42);
    await usePlayerStore.getState().pause();
    expect(useRecentlyPlayedStore.getState().recentTracks).toEqual([]);

    const p = await restartAndRestore();

    expect(shownTrack()?.id).toBe('reciter-a-36');
    await expectTapOnPlayPlaysShownTrack(p, 42);
  });

  it('E2: a queue of several surahs (playlist Play all) after an auto-advance -> the current track plays and the queue stays', async () => {
    startFirstSession();
    const queue = [
      catalogTrack('reciter-a', 1),
      catalogTrack('reciter-b', 112),
      catalogTrack('reciter-a', 113),
    ];
    await usePlayerStore.getState().updateQueue(queue, 0);
    await usePlayerStore.getState().skipToNext();
    progressTick(7);
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    expect(usePlayerStore.getState().queue.currentIndex).toBe(1);
    expect(shownTrack()?.id).toBe('reciter-b-112');
    await expectTapOnPlayPlaysShownTrack(p, 7);
    expect(usePlayerStore.getState().queue.tracks.map(t => t.id)).toEqual([
      'reciter-a-1',
      'reciter-b-112',
      'reciter-a-113',
    ]);
  });

  it('E3: a play from Collection > Downloads with a file path from an old app container -> the restore loads the file in the current container', async () => {
    startFirstSession();
    mockDownloaded.add('reciter-a:18:rw-a');
    const oldPath = 'file:///container-old/Documents/reciter-a-18.mp3';
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-a', 18, oldPath)], 0);
    progressTick(60);
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    const shown = shownTrack();
    expect(shown?.url).toBe('file:///container-new/Documents/reciter-a-18.mp3');
    expect(p.sources).not.toContain(oldPath);
    await expectTapOnPlayPlaysShownTrack(p, 60);
  });

  it('E4: a play whose download was deleted after the play -> the restore loads the remote URL', async () => {
    startFirstSession();
    const deletedFile = 'file:///container-new/Documents/reciter-b-55.mp3';
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-b', 55, deletedFile)], 0);
    progressTick(5);
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    expect(shownTrack()?.url).toBe(cdnUrl('rw-b', 55));
    await expectTapOnPlayPlaysShownTrack(p, 5);
  });

  it('E5: a reciter profile play (startNewChain) -> the recent track rebuilds the queue as before', async () => {
    startFirstSession();
    // ReciterProfile.handleSurahPress: the queue, then startNewChain.
    await usePlayerStore
      .getState()
      .updateQueue(
        [catalogTrack('reciter-a', 67), catalogTrack('reciter-a', 68)],
        0,
      );
    useRecentlyPlayedStore
      .getState()
      .startNewChain(catalogReciter('reciter-a'), surah(67), 0, 0, 'rw-a');
    progressTick(30);
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    // The recent-track path: the full rewayah list, from the played surah.
    const {queue} = usePlayerStore.getState();
    expect(queue.tracks).toHaveLength(114);
    expect(shownTrack()?.id).toBe('reciter-a:67');
    await expectTapOnPlayPlaysShownTrack(p, 30);
  });

  it('E6: a playlist play while a recent track of another reciter exists -> the progress tick adds the reciter, and the shown track plays', async () => {
    startFirstSession();
    useRecentlyPlayedStore
      .getState()
      .startNewChain(catalogReciter('reciter-a'), surah(2), 0.1, 300, 'rw-a');
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-b', 11)], 0);
    progressTick(18);
    await usePlayerStore.getState().pause();
    expect(useRecentlyPlayedStore.getState().recentTracks[0].reciter.id).toBe(
      'reciter-b',
    );

    const p = await restartAndRestore();

    expect(shownTrack()?.surahId).toBe('11');
    expect(shownTrack()?.reciterId).toBe('reciter-b');
    await expectTapOnPlayPlaysShownTrack(p, 18);
  });

  it('E7: the user cleared the recent tracks (RecitersView) after a play -> the shown track plays', async () => {
    startFirstSession();
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-a', 19)], 0);
    useRecentlyPlayedStore
      .getState()
      .startNewChain(catalogReciter('reciter-a'), surah(19), 0, 0, 'rw-a');
    progressTick(90);
    await usePlayerStore.getState().pause();
    useRecentlyPlayedStore.getState().clearRecentTracks();

    const p = await restartAndRestore();

    expect(shownTrack()?.id).toBe('reciter-a-19');
    await expectTapOnPlayPlaysShownTrack(p, 90);
  });

  it('E8: the head recent track is an upload that the user deleted -> the persisted queue plays', async () => {
    startFirstSession();
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-b', 97)], 0);
    useRecentlyPlayedStore
      .getState()
      .startUploadChain(catalogReciter('reciter-a'), surah(1), 0.5, 100, '', {
        userRecitationId: 'deleted-upload',
        uploadTitle: 'Gone',
        uploadArtist: 'My Recitations',
      });
    usePlayerStore
      .getState()
      .updatePlaybackState({position: 12, duration: 300});
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    expect(shownTrack()?.id).toBe('reciter-b-97');
    await expectTapOnPlayPlaysShownTrack(p, 12);
  });

  it('E9: a persisted upload track -> it plays from the file of its recitation', async () => {
    startFirstSession();
    mockRecitations.push({id: 'u1', filePath: 'u1.m4a'});
    const upload: Track = {
      id: 'upload-u1',
      url: 'file:///container-old/Documents/uploads/u1.m4a',
      title: 'My upload',
      artist: 'My Recitations',
      reciterId: '',
      reciterName: 'My Recitations',
      isUserUpload: true,
      userRecitationId: 'u1',
    };
    await usePlayerStore.getState().updateQueue([upload], 0);
    progressTick(25);
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    expect(shownTrack()?.url).toBe(
      'file:///container-new/Documents/uploads/u1.m4a',
    );
    await expectTapOnPlayPlaysShownTrack(p, 25);
  });

  it('E10: the reciter is no longer in the catalog -> the track keeps its persisted URL and plays', async () => {
    startFirstSession();
    const gone: Track = {
      ...catalogTrack('reciter-a', 3),
      id: 'reciter-gone-3',
      reciterId: 'reciter-gone',
      url: 'https://cdn.example.test/old/003.mp3',
    };
    await usePlayerStore.getState().updateQueue([gone], 0);
    usePlayerStore.getState().updatePlaybackState({position: 4, duration: 300});
    await usePlayerStore.getState().pause();

    const p = await restartAndRestore();

    expect(shownTrack()?.url).toBe('https://cdn.example.test/old/003.mp3');
    await expectTapOnPlayPlaysShownTrack(p, 4);
  });

  it('E11: nothing was played -> no load, and no track to show', async () => {
    const p = await restartAndRestore();
    expect(shownTrack()).toBeUndefined();
    expect(p.replace).not.toHaveBeenCalled();
  });
});

describe('restoreSession — the Sprint 45 guarantees on the persisted-queue path', () => {
  async function playlistSessionThenRestartWithoutPlayer(): Promise<void> {
    startFirstSession();
    await usePlayerStore
      .getState()
      .updateQueue([catalogTrack('reciter-b', 11)], 0);
    progressTick(18);
    await usePlayerStore.getState().pause();
    await sleep(10);
    expoAudioService.reset();
    await usePlayerStore.persist.rehydrate();
    await useRecentlyPlayedStore.persist.rehydrate();
    await restoreSession();
    await sleep(150); // The restore load now waits for the player.
  }

  it('G1: a user pick while the restore load waits -> only the user track loads, no restore seek', async () => {
    await playlistSessionThenRestartWithoutPlayer();
    const pick = catalogTrack('reciter-a', 1);
    const update = usePlayerStore.getState().updateQueue([pick], 0);
    await sleep(10);

    const p = new FakeAudioPlayer();
    inject(p);
    await update;
    await sleep(50);

    expect(p.sources).toEqual([pick.url]);
    expect(p.seekTo).not.toHaveBeenCalledWith(18);
    expect(shownTrack()?.url).toBe(pick.url);
  });

  it('G2: Settings > Clear cache while the restore load waits -> no load, no play, no player shown', async () => {
    await playlistSessionThenRestartWithoutPlayer();
    await usePlayerStore.getState().cleanup();

    const p = new FakeAudioPlayer();
    inject(p);
    await sleep(50);

    expect(p.replace).not.toHaveBeenCalled();
    expect(p.play).not.toHaveBeenCalled();
    expect(shownTrack()).toBeUndefined();
  });

  it('G3: an early tap on Play while the restore load waits -> the restored track loads, then plays from the saved position', async () => {
    await playlistSessionThenRestartWithoutPlayer();
    const tap = usePlayerStore.getState().play();
    await sleep(10);
    expect(usePlayerStore.getState().playback.state).not.toBe('playing');

    const p = new FakeAudioPlayer();
    inject(p);
    await tap;
    await sleep(50);

    expect(p.sources).toEqual([cdnUrl('rw-b', 11)]);
    expect(p.play).toHaveBeenCalledTimes(1);
    expect(p.replace.mock.invocationCallOrder[0]).toBeLessThan(
      p.play.mock.invocationCallOrder[0],
    );
    expect(p.seekTo).toHaveBeenCalledWith(18);
    expect(usePlayerStore.getState().playback.state).toBe('playing');
  });
});
