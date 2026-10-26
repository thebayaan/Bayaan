// @ai Qariah (GitHub #557): at the end of the queue, queue the next surah by
// the same reciter and rewayah. The store and the catalog are fakes.
import type {Track} from '@/types/audio';

type FakeState = {
  queue: {tracks: Track[]; currentIndex: number};
  addToQueue: jest.Mock;
};

const mockState: FakeState = {
  queue: {tracks: [], currentIndex: 0},
  addToQueue: jest.fn(),
};

jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => mockState},
}));

const mockReciters: Record<string, unknown> = {};
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: (id: string) => mockReciters[id],
  getSurahById: (id: number) =>
    id >= 1 && id <= 114 ? {id, name: `Surah ${id}`} : undefined,
}));

// The surahs with a download: generateSmartAudioUrl gives the local file.
const mockDownloaded = new Set<string>();
jest.mock('@/utils/audioUtils', () => ({
  generateSmartAudioUrl: (
    reciter: {id: string},
    surahId: string,
    rewayatId: string,
  ) =>
    mockDownloaded.has(surahId)
      ? `file:///Documents/${reciter.id}-${surahId}.mp3`
      : `https://cdn.example.com/${reciter.id}/${rewayatId}/${surahId}.mp3`,
}));

const mockNetwork = {isOnline: true};
jest.mock('@/store/networkStore', () => ({
  useNetworkStore: {getState: () => mockNetwork},
}));

jest.mock('@/utils/artworkUtils', () => ({
  getReciterArtwork: () => 'https://cdn.example.com/photo.jpg',
}));

import {queueNextSurah} from '../queueNextSurah';

function rewayah(id: string, surahList: number[]) {
  return {id, reciter_id: 'r1', surah_list: surahList};
}

function track(surahId: string, extra: Partial<Track> = {}): Track {
  return {
    id: `r1:${surahId}`,
    url: `https://cdn.example.com/r1/hafs/${surahId}.mp3`,
    title: `Surah ${surahId}`,
    artist: 'Reciter One',
    reciterId: 'r1',
    reciterName: 'Reciter One',
    surahId,
    rewayatId: 'hafs',
    ...extra,
  };
}

function setQueue(tracks: Track[], currentIndex = tracks.length - 1): void {
  mockState.queue = {tracks, currentIndex};
}

/** The one track that queueNextSurah appended. */
function appended(): Track {
  expect(mockState.addToQueue).toHaveBeenCalledTimes(1);
  const [tracks] = mockState.addToQueue.mock.calls[0] as [Track[]];
  expect(tracks).toHaveLength(1);
  return tracks[0];
}

describe('queueNextSurah (#557)', () => {
  beforeEach(() => {
    mockState.addToQueue = jest.fn(() => Promise.resolve());
    mockDownloaded.clear();
    mockNetwork.isOnline = true;
    for (const key of Object.keys(mockReciters)) delete mockReciters[key];
    mockReciters.r1 = {
      id: 'r1',
      name: 'Reciter One',
      rewayat: [rewayah('hafs', [1, 2, 78, 79, 114]), rewayah('warsh', [1, 3])],
    };
  });

  it('appends the next surah by the same reciter and rewayah', async () => {
    setQueue([track('78')]);

    await expect(queueNextSurah()).resolves.toBe(true);

    expect(appended()).toEqual({
      id: 'r1:79',
      url: 'https://cdn.example.com/r1/hafs/79.mp3',
      title: 'Surah 79',
      artist: 'Reciter One',
      reciterId: 'r1',
      artwork: 'https://cdn.example.com/photo.jpg',
      surahId: '79',
      reciterName: 'Reciter One',
      rewayatId: 'hafs',
    });
  });

  it('skips the surahs that the reciter does not have', async () => {
    setQueue([track('2')]);
    await queueNextSurah();
    expect(appended().surahId).toBe('78');
  });

  it('keeps the rewayah of the track', async () => {
    setQueue([track('1', {rewayatId: 'warsh'})]);
    await queueNextSurah();
    const next = appended();
    expect(next.surahId).toBe('3');
    expect(next.rewayatId).toBe('warsh');
  });

  it('stops after the reciter last surah', async () => {
    setQueue([track('114')]);
    await expect(queueNextSurah()).resolves.toBe(false);
    expect(mockState.addToQueue).not.toHaveBeenCalled();
  });

  it('adds nothing while a real queue item is still to play', async () => {
    setQueue([track('1'), track('36')], 0);
    await expect(queueNextSurah()).resolves.toBe(false);
    expect(mockState.addToQueue).not.toHaveBeenCalled();
  });

  it('skips a surah that the queue already played', async () => {
    setQueue([track('79'), track('1'), track('78')]);
    await queueNextSurah();
    expect(appended().surahId).toBe('114');
  });

  it('stops when the queue already holds every later surah', async () => {
    setQueue([track('78'), track('79'), track('114'), track('1'), track('2')]);
    await expect(queueNextSurah()).resolves.toBe(false);
  });

  it('does not continue an upload', async () => {
    setQueue([track('1', {isUserUpload: true})]);
    await expect(queueNextSurah()).resolves.toBe(false);
  });

  it('does not continue when the catalog does not know the reciter', async () => {
    setQueue([track('1', {reciterId: 'gone'})]);
    await expect(queueNextSurah()).resolves.toBe(false);
  });

  it('does not guess a rewayah for a track with no rewayah id', async () => {
    setQueue([track('1', {rewayatId: undefined})]);
    await expect(queueNextSurah()).resolves.toBe(false);
  });

  it('uses the single rewayah of a reciter when the track has no rewayah id', async () => {
    mockReciters.r1 = {
      id: 'r1',
      name: 'Reciter One',
      rewayat: [rewayah('hafs', [1, 2])],
    };
    setQueue([track('1', {rewayatId: undefined})]);
    await queueNextSurah();
    expect(appended().rewayatId).toBe('hafs');
  });

  // Review M2: offline, a stream would settle the player on a surah that cannot play.
  it('offline: does not queue a next surah that would stream', async () => {
    mockNetwork.isOnline = false;
    setQueue([track('78')]);

    await expect(queueNextSurah()).resolves.toBe(false);
    expect(mockState.addToQueue).not.toHaveBeenCalled();
  });

  it('offline: a downloaded next surah still plays', async () => {
    mockNetwork.isOnline = false;
    mockDownloaded.add('79');
    setQueue([track('78')]);

    await expect(queueNextSurah()).resolves.toBe(true);
    expect(appended().url).toBe('file:///Documents/r1-79.mp3');
  });

  it('does nothing with an empty queue', async () => {
    setQueue([], -1);
    await expect(queueNextSurah()).resolves.toBe(false);
  });
});
