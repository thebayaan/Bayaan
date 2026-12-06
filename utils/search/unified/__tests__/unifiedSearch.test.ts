// @ai-generated
/**
 * Comprehensive tests for the RFC-024 unified search engine:
 *  - Query model & `queryFromParams` (including `view=favorites`)
 *  - `RecitationUnit` cross-entry join bug regression on bundled reciters
 *  - `branding.search` tenant fork seam (`field`, `flag`, `sets`, override,
 *    `hiddenSources`, `rewayaAliases`, invalid declarations -> `problems`,
 *    RFC-012 `searchFilters` alias)
 *  - `runSearch` orchestration (sync, async debounce, AbortSignal, error
 *    isolation, `exclusive`/`holds`, `hiddenKindsByFilters`, `suggestFilters`)
 *  - Built-in sources (`goto`, `surah`, `reciter`, `recitation`, `ayah-arabic`,
 *    `ayah-theme`, `collection`)
 */
import {SURAHS} from '@/data/surahData';
import {RECITERS, type Reciter} from '@/data/reciterData';
import reciterData from '@/data/reciters-fallback.json';
import {HAFS_SHOWN} from '../../references';
import {
  buildFilterRegistry,
  buildRecitationUnits,
  createEmptyQuery,
  DEFAULT_UNIFIED_SOURCES,
  hiddenKindsByFilters,
  matchingUnitsForReciter,
  queryFromParams,
  runSearch,
  suggestFilters,
  toggleFilterValue,
  type FilterDeclaration,
  type FilterRegistry,
  type ReciterSourceRow,
  type SearchContext,
  type SearchSource,
  type SearchRunSnapshot,
} from '../index';

const allReciters = reciterData as Reciter[];

beforeAll(() => {
  RECITERS.splice(0, RECITERS.length, ...allReciters);
});

function makeCtx(
  reciters: readonly Reciter[],
  registry: FilterRegistry = buildFilterRegistry(),
  overrides: Partial<SearchContext> = {},
): SearchContext {
  return {
    surahs: SURAHS,
    reciters,
    units: buildRecitationUnits(reciters, registry.rewayaAliases),
    favoriteReciterIds: new Set(),
    downloadedReciterIds: new Set(),
    downloadedUnitSurahs: new Set(),
    followAlongUnitSurahs: new Set(),
    reciterCollections: {},
    collections: [],
    themes: [],
    shownVerses: HAFS_SHOWN,
    registry,
    rewayaAliases: registry.rewayaAliases,
    rewayaLabelKeys: registry.rewayaLabelKeys,
    ...overrides,
  };
}

describe('queryFromParams & query helpers', () => {
  it('maps browse route params cleanly, including view=favorites', () => {
    const q = queryFromParams({
      view: 'favorites',
      surahId: '36',
      rewaya: 'warsh',
      collection: 'tajweed',
      hasPhoto: '1',
    });
    expect(q.filters.favourite).toEqual(['on']);
    expect(q.filters.surah).toEqual(['36']);
    expect(q.filters.rewaya).toEqual(['warsh']);
    expect(q.filters.collection).toEqual(['tajweed']);
    expect(q.filters.hasPhoto).toEqual(['on']);
  });

  it('ignores invalid surahId values (0, 115, abc)', () => {
    for (const bad of ['0', '115', 'abc', '']) {
      expect(queryFromParams({surahId: bad}).filters.surah).toBeUndefined();
    }
  });

  it('toggles filter values cleanly (OR within filter, removes key when emptied)', () => {
    let q = createEmptyQuery();
    q = toggleFilterValue(q, 'rewaya', 'warsh');
    q = toggleFilterValue(q, 'rewaya', 'hafs');
    expect(q.filters.rewaya).toEqual(['warsh', 'hafs']);
    q = toggleFilterValue(q, 'rewaya', 'warsh');
    expect(q.filters.rewaya).toEqual(['hafs']);
    q = toggleFilterValue(q, 'rewaya', 'hafs');
    expect(q.filters.rewaya).toBeUndefined();
  });
});

describe('RecitationUnit join-bug regression (RFC-024 §2)', () => {
  it('requires surah and rewaya filters to pass on the SAME RecitationUnit', () => {
    const registry = buildFilterRegistry();
    const ctx = makeCtx(allReciters, registry);
    const filters = {surah: ['1'], rewaya: ['duri-abi-amr']};

    const {initial} = runSearch(
      {...createEmptyQuery(), filters},
      DEFAULT_UNIFIED_SOURCES,
      ctx,
      {registry},
    );
    const matchedRows = (initial.visibleSections.reciter?.rows ??
      []) as ReciterSourceRow[];

    for (const row of matchedRows) {
      const reciterUnits = ctx.units.filter(
        u => u.reciter.id === row.reciter.id,
      );
      const units = matchingUnitsForReciter(
        row.reciter,
        reciterUnits,
        filters,
        registry,
        ctx,
      );
      expect(units.length).toBeGreaterThan(0);
      for (const unit of units) {
        expect(unit.rewayaId).toBe('duri-abi-amr');
        expect(unit.surahIds.has(1)).toBe(true);
      }
    }

    // Synthetic cross-entry reciter: Hafs has surah 1, Warsh only has surah 2.
    const synthetic: Reciter = {
      id: 'synth-1',
      name: 'Synthetic Reciter',
      date: null,
      image_url: null,
      rewayat: [
        {
          id: 'u-hafs',
          reciter_id: 'synth-1',
          name: "Hafs A'n Assem",
          style: 'murattal',
          server: '',
          source_type: 'mp3quran',
          created_at: '',
          surah_total: 1,
          surah_list: [1],
        },
        {
          id: 'u-warsh',
          reciter_id: 'synth-1',
          name: "Warsh A'n Nafi'",
          style: 'murattal',
          server: '',
          source_type: 'mp3quran',
          created_at: '',
          surah_total: 1,
          surah_list: [2],
        },
      ],
    };
    const synthCtx = makeCtx([synthetic], registry);
    // Must NOT match surah 1 + Warsh!
    expect(
      matchingUnitsForReciter(
        synthetic,
        synthCtx.units,
        {surah: ['1'], rewaya: ['warsh']},
        registry,
        synthCtx,
      ),
    ).toEqual([]);
    // Must match surah 2 + Warsh!
    expect(
      matchingUnitsForReciter(
        synthetic,
        synthCtx.units,
        {surah: ['2'], rewaya: ['warsh']},
        registry,
        synthCtx,
      ).map(u => u.id),
    ).toEqual(['u-warsh']);
    expect(buildRecitationUnits([synthetic])).toHaveLength(2);
  });
});

describe('branding.search tenant fork seam (RFC-024 §5)', () => {
  const reciterA: Reciter = {
    id: 'r-a',
    name: 'Reciter Alpha',
    date: null,
    image_url: null,
    rewayat: [
      {
        id: 'ra-1',
        reciter_id: 'r-a',
        name: "Hafs A'n Assem",
        style: 'murattal',
        server: '',
        surah_total: 114,
        surah_list: [1, 2],
      },
    ],
    country: 'Egypt',
    verified: true,
  } as Reciter & {country: string; verified: boolean};

  const reciterB: Reciter = {
    id: 'r-b',
    name: 'Reciter Beta',
    date: null,
    image_url: null,
    rewayat: [
      {
        id: 'rb-1',
        reciter_id: 'r-b',
        name: 'Custom Local Rewaya',
        style: 'mojawwad',
        server: '',
        surah_total: 1,
        surah_list: [1],
      },
    ],
    country: 'Morocco',
    verified: false,
  } as Reciter & {country: string; verified: boolean};

  it('supports data-only field, flag, sets filters, hiddenSources, rewayaAliases, and records problems without throwing', () => {
    const registry = buildFilterRegistry({
      search: {
        filters: [
          {
            id: 'country',
            labelKey: 'filters.country',
            on: ['reciter'],
            field: 'country',
          },
          {
            id: 'verified',
            labelKey: 'filters.verified',
            on: ['reciter'],
            flag: 'verified',
          },
          {
            id: 'curated',
            labelKey: 'filters.curated',
            on: ['reciter'],
            sets: [
              {
                id: 'ramadan',
                labelKey: 'sets.ramadan',
                memberIds: ['r-a'],
              },
            ],
          },
          // Invalid declaration: missing source mode — must report in problems, never throw
          {
            id: 'broken',
            labelKey: 'filters.broken',
            on: ['reciter'],
          } as unknown as FilterDeclaration,
        ],
        hiddenSources: ['ayah-theme'],
        rewayaAliases: {'Custom Local Rewaya': 'warsh'},
      },
    });

    expect(registry.problems.length).toBeGreaterThan(0);
    expect(registry.hiddenSources.has('ayah-theme')).toBe(true);
    expect(registry.byId.get('country')).toBeDefined();
    expect(registry.byId.get('verified')?.flag).toBe(true);
    expect(registry.byId.get('curated')).toBeDefined();

    const ctx = makeCtx([reciterA, reciterB], registry);

    const countryVals = registry.byId.get('country')!.values(ctx);
    expect(countryVals.map(v => v.id).sort()).toEqual(['egypt', 'morocco']);
    expect(registry.byId.get('country')!.match(reciterA, 'egypt', ctx)).toBe(
      true,
    );
    expect(registry.byId.get('verified')!.match(reciterA, 'on', ctx)).toBe(
      true,
    );
    expect(registry.byId.get('verified')!.match(reciterB, 'on', ctx)).toBe(
      false,
    );
    expect(registry.byId.get('curated')!.match(reciterA, 'ramadan', ctx)).toBe(
      true,
    );

    // Rewaya alias maps "Custom Local Rewaya" -> "warsh"
    const unitsB = buildRecitationUnits([reciterB], registry.rewayaAliases);
    expect(unitsB[0]?.rewayaId).toBe('warsh');
  });

  it('supports legacy RFC-012 branding.searchFilters alias', () => {
    const registry = buildFilterRegistry({
      searchFilters: ['rewaya', 'has-photo'],
    });
    expect(registry.filters.map(f => f.id)).toEqual([
      'rewaya',
      'hasPhoto',
      'reciter',
      'surah',
    ]);
  });
});

describe('runSearch orchestration & built-in sources (RFC-024 §3–§4)', () => {
  beforeEach(() => {
    jest.useFakeTimers();
  });
  afterEach(() => {
    jest.useRealTimers();
  });

  it('runs sync sources immediately, isolates async errors, and honours AbortSignal', async () => {
    const updates: SearchRunSnapshot[] = [];
    const controller = new AbortController();

    const okAsync: SearchSource<string> = {
      id: 'ok-async',
      kind: 'ayah',
      debounceMs: 250,
      runs: q => q.text.length > 0,
      search: async () => ({status: 'done', rows: ['hit-1'], total: 1}),
    };
    const failingAsync: SearchSource<string> = {
      id: 'bad-async',
      kind: 'collection',
      debounceMs: 250,
      runs: q => q.text.length > 0,
      search: async () => {
        throw new Error('boom');
      },
    };
    const syncSource: SearchSource<string> = {
      id: 'sync-src',
      kind: 'surah',
      runs: () => true,
      search: () => ({status: 'done', rows: ['surah-1'], total: 1}),
    };

    const registry = buildFilterRegistry();
    const ctx = makeCtx([], registry);

    const {initial, done} = runSearch(
      {...createEmptyQuery(), text: 'test'},
      [syncSource, okAsync, failingAsync],
      ctx,
      {
        registry,
        signal: controller.signal,
        onUpdate: snap => updates.push(snap),
      },
    );

    expect(initial.visibleSections['sync-src']?.status).toBe('done');
    expect(initial.visibleSections['ok-async']?.status).toBe('loading');
    expect(initial.isPending).toBe(true);

    jest.advanceTimersByTime(250);
    const final = await done;
    expect(final.visibleSections['sync-src']?.rows).toEqual(['surah-1']);
    expect(final.visibleSections['ok-async']?.rows).toEqual(['hit-1']);
    expect(final.visibleSections['bad-async']?.status).toBe('error');
    expect(final.isPending).toBe(false);
    expect(updates.length).toBeGreaterThan(0);

    // Abort before debounce fires prevents async execution
    const abortedSearch = jest.fn(async () => ({
      status: 'done' as const,
      rows: ['never'],
      total: 1,
    }));
    const abortCtrl = new AbortController();
    const abortRun = runSearch(
      {...createEmptyQuery(), text: 'cancelled'},
      [
        {
          id: 'abortable',
          kind: 'ayah',
          debounceMs: 250,
          runs: () => true,
          search: abortedSearch,
        },
      ],
      ctx,
      {registry, signal: abortCtrl.signal},
    );
    abortCtrl.abort();
    jest.advanceTimersByTime(300);
    await abortRun.done;
    expect(abortedSearch).not.toHaveBeenCalled();
  });

  it('honours holds while loading and exclusive when resolved (root search)', async () => {
    const syncCatalog: SearchSource<string> = {
      id: 'surah',
      kind: 'surah',
      runs: () => true,
      search: () => ({status: 'done', rows: ['Al-Fatihah'], total: 1}),
    };
    const rootSource: SearchSource<string> = {
      id: 'ayah-arabic',
      kind: 'ayah',
      debounceMs: 250,
      runs: () => true,
      holds: q => q.text === 'ر ح م',
      search: async () => ({
        status: 'done',
        rows: ['root:رحم'],
        total: 1,
        exclusive: true,
      }),
    };

    const registry = buildFilterRegistry();
    const ctx = makeCtx([], registry);
    const {initial, done} = runSearch(
      {...createEmptyQuery(), text: 'ر ح م'},
      [syncCatalog, rootSource],
      ctx,
      {registry},
    );

    // Holding: surah section is held back while rootSource loads
    expect(Object.keys(initial.visibleSections)).toEqual(['ayah-arabic']);
    expect(initial.visibleSections['ayah-arabic']?.status).toBe('loading');

    jest.advanceTimersByTime(250);
    const final = await done;
    // Exclusive: only rootSource is visible
    expect(Object.keys(final.visibleSections)).toEqual(['ayah-arabic']);
    expect(final.visibleSections['ayah-arabic']?.rows).toEqual(['root:رحم']);
  });

  it('computes hiddenKindsByFilters and text-to-filter suggestions', () => {
    const registry = buildFilterRegistry();
    const ctx = makeCtx(allReciters, registry);
    const query = {...createEmptyQuery(), filters: {rewaya: ['warsh']}};

    const hidden = hiddenKindsByFilters(query, registry);
    expect(hidden.map(h => h.kind)).toContain('surah');
    expect(hidden.map(h => h.kind)).not.toContain('reciter');

    const suggestions = suggestFilters(
      'warsh',
      createEmptyQuery(),
      registry,
      ctx,
    );
    expect(
      suggestions.some(s => s.filterId === 'rewaya' && s.value.id === 'warsh'),
    ).toBe(true);
  });

  it('runs theme, recitation, and collection sources through DEFAULT_UNIFIED_SOURCES', async () => {
    const registry = buildFilterRegistry();
    const ctx = makeCtx(allReciters.slice(0, 20), registry, {
      themes: [
        {
          theme: 'Patience and perseverance',
          surah: 2,
          ayahFrom: 153,
          ayahTo: 157,
          verseKeyFrom: '2:153',
          verseKeyTo: '2:157',
          totalAyahs: 5,
          keywords: ['sabr', 'patience'],
        },
      ],
      collections: [
        {
          id: 'pl-1',
          type: 'user-playlist',
          title: 'Friday Kahf Routine',
        },
      ],
    });

    const themeRun = runSearch(
      {...createEmptyQuery(), text: 'patience'},
      DEFAULT_UNIFIED_SOURCES,
      ctx,
      {registry},
    );
    expect(themeRun.initial.visibleSections['ayah-theme']?.status).toBe(
      'loading',
    );
    jest.advanceTimersByTime(250);
    const themeSnap = await themeRun.done;
    expect(themeSnap.visibleSections['ayah-theme']?.rows).toHaveLength(1);

    const colSnap = runSearch(
      {...createEmptyQuery(), text: 'friday kahf'},
      DEFAULT_UNIFIED_SOURCES,
      ctx,
      {registry},
    ).initial;
    expect(colSnap.visibleSections.collection?.rows).toHaveLength(1);

    const recitationSnap = runSearch(
      {...createEmptyQuery(), filters: {surah: ['36']}},
      DEFAULT_UNIFIED_SOURCES,
      ctx,
      {registry},
    ).initial;
    expect(
      (recitationSnap.visibleSections.recitation?.rows.length ?? 0) > 0,
    ).toBe(true);
  });
});
