// @ai-generated
/**
 * Cross-surface search contract test (search-guidelines §3.2).
 *
 * One table of canonical user queries (`yaseen`, `bqara`, `fatihha`, `noor`,
 * `surah 36`, `36`, `المومنون`, `husary`, `mishari`, `afasi`, `abdul basit`,
 * `minshawy`, `ghamidi`, `shuraym`, `sheikh sudais`, `2:255`, `٢:٢٥٥`,
 * `page 42`, `p50`, `juz 30`, `amma`, `kahf 10`, `kursi`) verified across
 * EVERY surface matcher: catalog search, `rankSurahs`, `rankReciters`,
 * `rankCollectionItems`, `rankVerseItems`, `parseQuranReference`, and the
 * RFC-024 unified `runSearch` engine.
 */
import {SURAHS} from '@/data/surahData';
import {RECITERS, type Reciter} from '@/data/reciterData';
import reciterData from '@/data/reciters-fallback.json';
import {createCatalogSearch, rankReciters, rankSurahs} from '../catalog';
import {rankCollectionItems, rankVerseItems} from '../filterList';
import {HAFS_SHOWN, parseQuranReference} from '../references';
import {
  buildFilterRegistry,
  buildRecitationUnits,
  createEmptyQuery,
  DEFAULT_UNIFIED_SOURCES,
  runSearch,
  type SearchContext,
} from '../unified';

const allReciters = reciterData as Reciter[];

beforeAll(() => {
  RECITERS.splice(0, RECITERS.length, ...allReciters);
});

const SURAH_QUERIES: readonly [string, number][] = [
  ['yaseen', 36],
  ['bqara', 2],
  ['fatihha', 1],
  ['noor', 24],
  ['surah 36', 36],
  ['36', 36],
  ['المومنون', 23],
];

const RECITER_QUERIES: readonly [string, RegExp][] = [
  ['husary', /huss?ar/i],
  ['mishari', /mishar|alafas/i],
  ['afasi', /alafas/i],
  ['abdul basit', /abdul\s*basit|abd.*basit/i],
  ['minshawy', /minshaw/i],
  ['ghamidi', /ghami?di|gami?di/i],
  ['shuraym', /shuraim|shuraym/i],
  ['sheikh sudais', /sudai?e?s/i],
];

describe('Cross-surface contract: surah queries', () => {
  const catalog = createCatalogSearch(allReciters, SURAHS);
  const collectionTracks = SURAHS.map(surah => ({surah}));

  test.each(SURAH_QUERIES)('"%s" -> surah %i on every surface', (query, id) => {
    // 1. rankSurahs (Browse Surahs, Reciter Profile, Organize sheet)
    expect(rankSurahs(query)[0]?.id).toBe(id);

    // 2. createCatalogSearch (Search tab)
    const catSurah = catalog.search(query).find(r => r.type === 'surah');
    expect(catSurah?.item.id).toBe(id);

    // 3. rankCollectionItems (Collection Loved, Downloads, Uploads, Search)
    const colHit = rankCollectionItems(collectionTracks, query, {
      getSurah: item => item.surah,
    });
    expect(colHit[0]?.surah.id).toBe(id);

    // 4. parseQuranReference with includeSurahNames (Mushaf search, VersePicker)
    const refSurah = parseQuranReference(query, {
      includeSurahNames: true,
    }).find(r => r.kind === 'surah');
    expect(refSurah && refSurah.kind === 'surah' ? refSurah.surah.id : -1).toBe(
      id,
    );
  });
});

describe('Cross-surface contract: reciter queries', () => {
  const catalog = createCatalogSearch(allReciters, SURAHS);
  const collectionItems = allReciters.map(reciter => ({reciter}));

  test.each(RECITER_QUERIES)(
    '"%s" matches %s on every surface',
    (query, pattern) => {
      // 1. rankReciters (Browse Reciters, Default Reciter, Favorite Reciters)
      expect(rankReciters(query, allReciters)[0]?.name).toMatch(pattern);

      // 2. createCatalogSearch (Search tab)
      const catReciter = catalog.search(query).find(r => r.type === 'reciter');
      expect(catReciter?.item.name).toMatch(pattern);

      // 3. rankCollectionItems (Collection Loved, Downloads, Uploads)
      const colHit = rankCollectionItems(collectionItems, query, {
        getReciter: item => item.reciter,
      });
      expect(colHit[0]?.reciter.name).toMatch(pattern);
    },
  );
});

describe('Cross-surface contract: Quran reference queries', () => {
  const savedVerses = [
    {surahNumber: 2, ayahNumber: 255},
    {surahNumber: 18, ayahNumber: 10},
  ];
  const registry = buildFilterRegistry();
  const ctx: SearchContext = {
    reciters: allReciters,
    surahs: SURAHS,
    units: buildRecitationUnits(allReciters, registry.rewayaAliases),
    favoriteReciterIds: new Set(),
    downloadedReciterIds: new Set(),
    downloadedUnitSurahs: new Set(),
    followAlongUnitSurahs: new Set(),
    reciterCollections: {},
    collections: [],
    themes: [],
    shownVerses: HAFS_SHOWN,
    registry,
  };

  it('resolves 2:255, ٢:٢٥٥, kahf 10, kursi across parser, Collection, and unified runner', () => {
    for (const [q, expectedSurah, expectedAyah] of [
      ['2:255', 2, 255],
      ['٢:٢٥٥', 2, 255],
      ['kursi', 2, 255],
      ['kahf 10', 18, 10],
    ] as const) {
      // Parser (Search tab, Mushaf search, VersePicker)
      const parsed = parseQuranReference(q);
      expect(parsed[0]).toMatchObject({
        kind: 'verse',
        surah: expectedSurah,
        ayah: expectedAyah,
      });

      // Collection Bookmarks & Notes
      const ranked = rankVerseItems(savedVerses, q, {
        getSurahNumber: v => v.surahNumber,
        getAyahNumber: v => v.ayahNumber,
        getSurah: v => SURAHS[v.surahNumber - 1],
      });
      expect(ranked[0]).toEqual({
        surahNumber: expectedSurah,
        ayahNumber: expectedAyah,
      });

      // RFC-024 unified runner
      const {initial} = runSearch(
        {...createEmptyQuery(), text: q},
        DEFAULT_UNIFIED_SOURCES,
        ctx,
        {registry},
      );
      expect(initial.visibleSections.goto?.rows[0]).toMatchObject({
        type: 'goto-verse',
        surah: expectedSurah,
        ayah: expectedAyah,
      });
    }
  });

  it('resolves page 42, p50, juz 30, amma across parser and unified runner', () => {
    for (const [q, kind, num] of [
      ['page 42', 'page', 42],
      ['p50', 'page', 50],
      ['juz 30', 'juz', 30],
      ['amma', 'juz', 30],
    ] as const) {
      const parsed = parseQuranReference(q);
      expect(parsed[0]?.kind).toBe(kind);

      const {initial} = runSearch(
        {...createEmptyQuery(), text: q},
        DEFAULT_UNIFIED_SOURCES,
        ctx,
        {registry},
      );
      const row = initial.visibleSections.goto?.rows[0] as
        | {type: string; page?: number; juz?: number}
        | undefined;
      expect(row?.type).toBe(`goto-${kind}`);
      expect(kind === 'page' ? row?.page : row?.juz).toBe(num);
    }
  });
});
