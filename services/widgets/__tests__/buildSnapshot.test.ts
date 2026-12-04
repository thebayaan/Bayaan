// services/widgets/__tests__/buildSnapshot.test.ts
import {
  buildSnapshot,
  artworkFileName,
  surahArtworkFileName,
  SnapshotInput,
} from '../buildSnapshot';
import {isWidgetSnapshot} from 'bayaan-widgets';
import type {Track} from '@/types/audio';
import type {Reciter} from '@/data/reciterData';
import type {RecentlyPlayedTrack} from '@/services/player/store/recentlyPlayedStore';
import {SURAHS} from '@/data/surahData';
// @ai-start
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {
  convertPage,
  headerSurahOfPage,
  juzOfPage,
  pageCount,
} from '@/services/mushaf/pageEditions';

// Calls through, so that a test can tell whether a page edition was asked.
jest.mock('@/services/mushaf/pageEditions', () => {
  const actual = jest.requireActual<
    typeof import('@/services/mushaf/pageEditions')
  >('@/services/mushaf/pageEditions');
  return {
    ...actual,
    convertPage: jest.fn(actual.convertPage),
    headerSurahOfPage: jest.fn(actual.headerSurahOfPage),
    juzOfPage: jest.fn(actual.juzOfPage),
    pageCount: jest.fn(actual.pageCount),
  };
});
// @ai-end

const reciter: Reciter = {
  id: 'r1',
  name: 'Mishary Alafasi',
  date: null,
  image_url: 'https://example.com/a.jpg',
  rewayat: [],
};

function track(surahId: number, extra: Partial<Track> = {}): Track {
  return {
    id: `r1-${surahId}`,
    url: 'https://example.com/a.mp3',
    title: SURAHS[surahId - 1].name,
    artist: reciter.name,
    reciterId: 'r1',
    reciterName: reciter.name,
    surahId: String(surahId),
    rewayatId: 'rw1',
    ...extra,
  };
}

function input(overrides: Partial<SnapshotInput> = {}): SnapshotInput {
  return {
    now: 1_791_460_800_000,
    theme: 'system',
    queueTracks: [],
    currentIndex: 0,
    isPlaying: false,
    positionSec: 0,
    durationSec: 0,
    rate: 1,
    recentTracks: [],
    defaultReciter: reciter,
    lastReadPage: null,
    openingTextForPage: () => 'opening',
    tasbeeh: {},
    artworkFileFor: id => artworkFileName(id),
    surahArtworkFileFor: () => null,
    surahOfTheDayId: 36,
    ...overrides,
  };
}

describe('buildSnapshot', () => {
  it('produces a valid snapshot on a fresh install', () => {
    const snap = buildSnapshot(input());
    expect(isWidgetSnapshot(snap)).toBe(true);
    expect(snap.nowPlaying).toBeNull();
    expect(snap.lastRead).toBeNull();
    // Empty state hint: surah of the day with default reciter
    expect(snap.recent).toEqual([]);
    expect(snap.upNext[0]?.surahId).toBe(36);
  });

  it('treats the empty placeholder reciter as no default reciter', () => {
    const placeholder: Reciter = {
      id: '',
      name: '',
      date: null,
      image_url: null,
      rewayat: [],
    };
    const snap = buildSnapshot(input({defaultReciter: placeholder}));
    expect(snap.defaultReciter).toBeNull();
    expect(snap.upNext).toEqual([]);
  });

  it('maps the current track, next 3 tracks and playback state', () => {
    const snap = buildSnapshot(
      input({
        queueTracks: [track(18), track(36), track(67), track(55), track(56)],
        currentIndex: 0,
        isPlaying: true,
        positionSec: 120,
        durationSec: 1800,
        rate: 1.5,
      }),
    );
    expect(snap.nowPlaying?.track.surahId).toBe(18);
    expect(snap.nowPlaying?.isPlaying).toBe(true);
    expect(snap.nowPlaying?.rate).toBe(1.5);
    expect(snap.upNext.map(t => t.surahId)).toEqual([36, 67, 55]);
    expect(snap.nowPlaying?.track.artworkFile).toBe('reciter-r1.jpg');
  });

  it('uses the cached surah card, else the reciter photo', () => {
    const snap = buildSnapshot(
      input({
        queueTracks: [track(18), track(36)],
        surahArtworkFileFor: id =>
          id === 18 ? surahArtworkFileName(id) : null,
      }),
    );
    expect(snap.nowPlaying?.track.artworkFile).toBe('surah-18.jpg');
    expect(snap.upNext[0]?.artworkFile).toBe('reciter-r1.jpg');
  });

  it('keeps the reciter photo for uploads and the surah card for the empty state', () => {
    const upload = track(18, {isUserUpload: true});
    const withUpload = buildSnapshot(
      input({
        queueTracks: [upload],
        surahArtworkFileFor: id => surahArtworkFileName(id),
      }),
    );
    expect(withUpload.nowPlaying?.track.artworkFile).toBe('reciter-r1.jpg');
    const empty = buildSnapshot(
      input({surahArtworkFileFor: id => surahArtworkFileName(id)}),
    );
    expect(empty.upNext[0]?.artworkFile).toBe('surah-36.jpg');
  });

  it('clamps non-finite playback numbers', () => {
    const snap = buildSnapshot(
      input({
        queueTracks: [track(18)],
        positionSec: NaN,
        durationSec: Infinity,
        rate: NaN,
      }),
    );
    expect(snap.nowPlaying?.positionSec).toBe(0);
    expect(snap.nowPlaying?.durationSec).toBe(0);
    expect(snap.nowPlaying?.rate).toBe(1);
    expect(JSON.parse(JSON.stringify(snap))).toEqual(snap);
  });

  it('falls back to the track title when the surah id has no name', () => {
    const snap = buildSnapshot(
      input({queueTracks: [track(18, {surahId: '200', title: 'Custom'})]}),
    );
    expect(snap.nowPlaying?.track.surahName).toBe('Custom');
  });

  it('handles a user upload without a surah', () => {
    const upload = track(1, {
      surahId: undefined,
      isUserUpload: true,
      title: 'My recitation',
    });
    const snap = buildSnapshot(input({queueTracks: [upload]}));
    expect(snap.nowPlaying?.track.surahId).toBe(0);
    expect(snap.nowPlaying?.track.surahName).toBe('My recitation');
    expect(snap.nowPlaying?.track.isUserUpload).toBe(true);
  });

  it('maps recents (max 6) and per reciter recents (max 3)', () => {
    const recent: RecentlyPlayedTrack[] = [1, 2, 3, 4, 5, 6, 7].map(id => ({
      reciter,
      surah: SURAHS[id - 1],
      rewayatId: 'rw1',
      progress: 0.5,
      duration: 100,
      timestamp: 1000 - id,
    }));
    const snap = buildSnapshot(input({recentTracks: recent}));
    expect(snap.recent).toHaveLength(6);
    expect(snap.reciterRecents.r1.map(t => t.surahId)).toEqual([1, 2, 3]);
  });

  it('builds last read with juz and opening text', () => {
    const snap = buildSnapshot(input({lastReadPage: 295}));
    expect(snap.lastRead).toEqual({
      page: 295,
      surahId: 18,
      surahName: SURAHS[17].name,
      juz: 15,
      openingText: 'opening',
    });
  });

  it('labels last read with the surah the mushaf header shows', () => {
    const headerMap: Record<number, number> = {293: 18};
    const snap = buildSnapshot(
      input({
        lastReadPage: 293,
        surahIdForPage: page => headerMap[page] ?? null,
      }),
    );
    expect(snap.lastRead?.surahId).toBe(18);
    expect(snap.lastRead?.surahName).toBe(SURAHS[17].name);
  });

  it('falls back to the first surah on the page when the header map has no entry', () => {
    const snap = buildSnapshot(
      input({lastReadPage: 293, surahIdForPage: () => null}),
    );
    expect(snap.lastRead?.surahId).toBe(17);
  });
});

// @ai-start
describe('buildSnapshot: the page edition of the last read', () => {
  const asked = [convertPage, headerSurahOfPage, juzOfPage, pageCount].map(
    fn => fn as jest.Mock,
  );
  beforeEach(() => asked.forEach(fn => fn.mockClear()));

  it('writes a Madani page as before, key order included, asking no edition', () => {
    // The three Madani cases above (page-edition decision 7, stock-layout.md).
    const cases: Array<[Partial<SnapshotInput>, string]> = [
      [
        {lastReadPage: 295},
        '{"page":295,"surahId":18,"surahName":"Al-Kahf","juz":15,"openingText":"opening"}',
      ],
      [
        {lastReadPage: 293, surahIdForPage: page => (page === 293 ? 18 : null)},
        '{"page":293,"surahId":18,"surahName":"Al-Kahf","juz":15,"openingText":"opening"}',
      ],
      [
        {lastReadPage: 293, surahIdForPage: () => null},
        '{"page":293,"surahId":17,"surahName":"Al-Isra","juz":15,"openingText":"opening"}',
      ],
    ];
    for (const [overrides, json] of cases) {
      const snap = buildSnapshot(input(overrides));
      expect(JSON.stringify(snap.lastRead)).toBe(json);
      // No edition is Madani (page-edition decision 1, stock-layout.md).
      const named = buildSnapshot(
        input({
          ...overrides,
          lastReadEdition: 'madani',
          shownEdition: 'madani',
        }),
      );
      expect(JSON.stringify(named)).toBe(JSON.stringify(snap));
    }
    asked.forEach(fn => expect(fn).not.toHaveBeenCalled());
  });

  it('shows an IndoPak page, with the Madani page that holds most of it', () => {
    const openingTextForPage = jest.fn<string, [number, PageEdition]>(
      () => 'opening',
    );
    const surahIdForPage = jest.fn<number | null, [number, PageEdition]>(
      () => null,
    );
    const snap = buildSnapshot(
      input({
        lastReadPage: 609,
        lastReadEdition: 'indopak',
        shownEdition: 'indopak',
        openingTextForPage,
        surahIdForPage,
      }),
    );
    // `page` stays a Madani page for builds that read only it (page-edition
    // decision 5, stock-layout.md); the surah is the one IndoPak's header names
    // on its page 609.
    expect(JSON.stringify(snap.lastRead)).toBe(
      '{"page":603,"surahId":112,"surahName":"Al-Ikhlas","juz":30,"openingText":"opening","edition":"indopak","editionPage":609,"pageCount":610}',
    );
    expect(openingTextForPage).toHaveBeenCalledWith(609, 'indopak');
    expect(surahIdForPage).toHaveBeenCalledWith(609, 'indopak');
    expect(isWidgetSnapshot(snap)).toBe(true);
  });

  it('labels an IndoPak page with the surah the reader named on it', () => {
    const snap = buildSnapshot(
      input({
        lastReadPage: 609,
        lastReadEdition: 'indopak',
        shownEdition: 'indopak',
        surahIdForPage: (page, edition) =>
          page === 609 && edition === 'indopak' ? 109 : null,
      }),
    );
    expect(snap.lastRead).toMatchObject({
      page: 603,
      surahId: 109,
      surahName: SURAHS[108].name,
      editionPage: 609,
    });
  });

  it('shows an IndoPak page on the Madani page that holds most of it when Madani is served', () => {
    const openingTextForPage = jest.fn<string, [number, PageEdition]>(
      () => 'opening',
    );
    const surahIdForPage = jest.fn<number | null, [number, PageEdition]>(
      () => null,
    );
    const snap = buildSnapshot(
      input({
        lastReadPage: 609,
        lastReadEdition: 'indopak',
        shownEdition: 'madani',
        openingTextForPage,
        surahIdForPage,
      }),
    );
    // With no served map (before the data loads) the surah is the one Madani
    // 603's header names, Al-Masad, the last of the three to start on it, as
    // the served map does once loaded; not the bundled list's first one on
    // the page, Al-Kafirun.
    expect(JSON.stringify(snap.lastRead)).toBe(
      '{"page":603,"surahId":111,"surahName":"Al-Masad","juz":30,"openingText":"opening"}',
    );
    // Both are asked for the page shown, not the page read.
    expect(openingTextForPage).toHaveBeenCalledWith(603, 'madani');
    expect(surahIdForPage).toHaveBeenCalledWith(603, 'madani');
  });

  it('shows a Madani page on its IndoPak page when IndoPak is served', () => {
    const snap = buildSnapshot(
      input({
        lastReadPage: 293,
        lastReadEdition: 'madani',
        shownEdition: 'indopak',
      }),
    );
    // IndoPak 292 holds most of Madani 293, and Madani 293 most of it.
    expect(JSON.stringify(snap.lastRead)).toBe(
      '{"page":293,"surahId":17,"surahName":"Al-Isra","juz":15,"openingText":"opening","edition":"indopak","editionPage":292,"pageCount":610}',
    );
  });

  it('keeps the Madani page read as the page of a Madani page shown as IndoPak', () => {
    // IndoPak 500 holds most of Madani 500, but Madani 501 holds most of
    // IndoPak 500, and an older build would open IndoPak 501 from it. IndoPak
    // 27 holds most of Madani 28, and Madani 27 most of IndoPak 27.
    const shown = [500, 28].map(
      lastReadPage =>
        buildSnapshot(
          input({
            lastReadPage,
            lastReadEdition: 'madani',
            shownEdition: 'indopak',
          }),
        ).lastRead,
    );
    expect(shown).toMatchObject([
      {page: 500, editionPage: 500},
      {page: 28, editionPage: 27},
    ]);
  });

  it('gives an IndoPak page its juz in IndoPak, not in the Madani table', () => {
    // IndoPak starts juz 7, 11 and 30 on its pages 122, 202 and 586; the
    // Madani table starts them on 121, 201 and 582.
    const juz = [121, 201, 582, 585].map(
      lastReadPage =>
        buildSnapshot(
          input({
            lastReadPage,
            lastReadEdition: 'indopak',
            shownEdition: 'indopak',
          }),
        ).lastRead?.juz,
    );
    expect(juz).toEqual([6, 10, 29, 29]);
  });

  it('writes no last read for a number that is not an IndoPak page', () => {
    for (const lastReadPage of [0, 611]) {
      const snap = buildSnapshot(
        input({
          lastReadPage,
          lastReadEdition: 'indopak',
          shownEdition: 'indopak',
        }),
      );
      expect(snap.lastRead).toBeNull();
    }
  });
});
// @ai-end
