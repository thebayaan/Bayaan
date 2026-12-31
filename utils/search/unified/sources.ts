// @ai-generated
/**
 * Built-in RFC-024 search sources:
 *  - `goto`       (sync, 0 ms)   — unified `parseQuranReference`
 *  - `surah`      (sync, 0 ms)   — `createSurahSearch` + surah filters
 *  - `reciter`    (sync, 0 ms)   — `createReciterSearch` + same-unit filters
 *  - `recitation` (sync, 0 ms)   — RecitationUnits × surahs (streaming count, capped rows)
 *  - `ayah-arabic`(async, 250 ms)— `QuranSearchDataService.search` (+ keyboard swap)
 *  - `ayah-theme` (async, 250 ms)— 1,051 passage themes from `data/quran-themes.json`
 *  - `collection` (sync, 0 ms)   — system playlists, reciter collections & user playlists
 */
import type {Surah} from '@/data/surahData';
import type {Reciter} from '@/data/reciterData';
import {
  isQuranQuery,
  mayBeRootQuery,
} from '@/services/search/QuranSearchDataService';
import {createReciterSearch, createSurahSearch} from '../catalog';
import {SEARCH_DEBOUNCE_MS} from '../constants';
import {createSearchIndex, type SearchIndex} from '../createSearchIndex';
import {swapKeyboardLayout} from '../keyboardLayout';
import {toSearchKey} from '../normalize';
import {isQuranReferenceQuery, parseQuranReference} from '../references';
import {hasActiveFilters} from './query';
import {buildFilterRegistry} from './registry';
import {matchingUnitsForReciter, unitMatchesFilters} from './units';
import type {
  AyahArabicSourceRow,
  AyahThemeSourceRow,
  CollectionSearchEntry,
  CollectionSourceRow,
  FilterRegistry,
  GoToRow,
  QuranThemeEntry,
  RecitationSourceRow,
  RecitationUnit,
  ReciterSourceRow,
  SearchContext,
  SearchQuery,
  SearchSource,
  Section,
  SurahSourceRow,
} from './types';

const DEFAULT_RECITATION_ROW_LIMIT = 50;
const DEFAULT_THEME_ROW_LIMIT = 30;

// WeakMap caches so unchanged arrays don't rebuild SearchIndexes per keystroke.
const surahIndexCache = new WeakMap<readonly Surah[], SearchIndex<Surah>>();
const reciterIndexCache = new WeakMap<
  readonly Reciter[],
  SearchIndex<Reciter>
>();
const themeIndexCache = new WeakMap<
  readonly QuranThemeEntry[],
  SearchIndex<QuranThemeEntry>
>();
const collectionIndexCache = new WeakMap<
  readonly CollectionSearchEntry[],
  SearchIndex<CollectionSearchEntry>
>();

function getSurahIndex(surahs: readonly Surah[]): SearchIndex<Surah> {
  let idx = surahIndexCache.get(surahs);
  if (!idx) {
    idx = createSurahSearch(surahs);
    surahIndexCache.set(surahs, idx);
  }
  return idx;
}

function getReciterIndex(reciters: readonly Reciter[]): SearchIndex<Reciter> {
  let idx = reciterIndexCache.get(reciters);
  if (!idx) {
    idx = createReciterSearch(reciters);
    reciterIndexCache.set(reciters, idx);
  }
  return idx;
}

function getThemeIndex(
  themes: readonly QuranThemeEntry[],
): SearchIndex<QuranThemeEntry> {
  let idx = themeIndexCache.get(themes);
  if (!idx) {
    idx = createSearchIndex(themes, {
      fields: [
        {get: entry => entry.theme, weight: 1},
        {get: entry => entry.keywords ?? [], weight: 0.7},
      ],
    });
    themeIndexCache.set(themes, idx);
  }
  return idx;
}

function getCollectionIndex(
  entries: readonly CollectionSearchEntry[],
): SearchIndex<CollectionSearchEntry> {
  let idx = collectionIndexCache.get(entries);
  if (!idx) {
    idx = createSearchIndex(entries, {
      fields: [
        {get: entry => entry.title, weight: 1},
        {get: entry => entry.subtitle ?? '', weight: 0.7},
        {get: entry => entry.description ?? '', weight: 0.5},
      ],
    });
    collectionIndexCache.set(entries, idx);
  }
  return idx;
}

function getRegistry(ctx: SearchContext): FilterRegistry {
  return ctx.registry ?? buildFilterRegistry();
}

function surahMatchesFilters(
  surah: Surah,
  q: SearchQuery,
  registry: FilterRegistry,
  ctx: SearchContext,
): boolean {
  for (const [filterId, values] of Object.entries(q.filters)) {
    if (!values || values.length === 0) continue;
    const def = registry.byId.get(filterId);
    if (!def || def.side !== 'surah') continue;
    if (!values.some(val => def.match(surah, val, ctx))) return false;
  }
  return true;
}

function hasFilterOnSide(
  q: SearchQuery,
  registry: FilterRegistry,
  sides: readonly string[],
): boolean {
  for (const [filterId, values] of Object.entries(q.filters)) {
    if (!values || values.length === 0) continue;
    const def = registry.byId.get(filterId);
    if (def && sides.includes(def.side)) return true;
  }
  return false;
}

function groupUnitsByReciter(
  units: readonly RecitationUnit[],
): Map<string, RecitationUnit[]> {
  const map = new Map<string, RecitationUnit[]>();
  for (const unit of units) {
    const list = map.get(unit.reciter.id);
    if (list) list.push(unit);
    else map.set(unit.reciter.id, [unit]);
  }
  return map;
}

// ---------------------------------------------------------------------------
// 1. Go-to source (powered by the ONE unified parseQuranReference)
// ---------------------------------------------------------------------------

export const gotoSource: SearchSource<GoToRow> = {
  id: 'goto',
  kind: 'surah',
  alsoKinds: ['ayah'],
  runs: (q, ctx) =>
    q.text.trim().length > 0 &&
    !hasActiveFilters(q) &&
    isQuranReferenceQuery(q.text, ctx.shownVerses),
  search: (q, ctx): Section<GoToRow> => {
    const refs = parseQuranReference(q.text, {
      shown: ctx.shownVerses,
      includeSurahNames: false,
      includePlainNumber: false,
      includeJuzList: false,
    });
    const rows: GoToRow[] = refs.flatMap<GoToRow>(ref => {
      switch (ref.kind) {
        case 'verse':
          return [
            {
              type: 'goto-verse',
              surah: ref.surah,
              ayah: ref.ayah,
              target: ref.target,
              named: ref.named,
            },
          ];
        case 'range':
          return [
            {
              type: 'goto-range',
              startSurah: ref.startSurah,
              startAyah: ref.startAyah,
              endSurah: ref.endSurah,
              endAyah: ref.endAyah,
              startTarget: ref.startTarget,
              endTarget: ref.endTarget,
            },
          ];
        case 'page':
          return [{type: 'goto-page', page: ref.page}];
        case 'juz':
          return [{type: 'goto-juz', juz: ref.juz, page: ref.page}];
        case 'surah':
          return [{type: 'goto-surah', surah: ref.surah}];
        default:
          return [];
      }
    });
    return {
      status: 'done',
      rows,
      total: rows.length,
      header: {count: rows.length, labelKey: 'home:search.sections.goTo'},
    };
  },
};

// ---------------------------------------------------------------------------
// 2. Surah source
// ---------------------------------------------------------------------------

export const surahSource: SearchSource<SurahSourceRow> = {
  id: 'surah',
  kind: 'surah',
  runs: (q, ctx) => {
    const trimmed = q.text.trim();
    if (trimmed.length > 0) {
      return !isQuranReferenceQuery(trimmed, ctx.shownVerses);
    }
    const registry = getRegistry(ctx);
    return hasFilterOnSide(q, registry, ['surah']) || q.kinds.includes('surah');
  },
  search: (q, ctx): Section<SurahSourceRow> => {
    const registry = getRegistry(ctx);
    const trimmed = q.text.trim();
    const filtered = ctx.surahs.filter(s =>
      surahMatchesFilters(s, q, registry, ctx),
    );
    const allowedIds = new Set(filtered.map(s => s.id));

    let rows: SurahSourceRow[];
    if (trimmed) {
      const hits = getSurahIndex(ctx.surahs).search(trimmed);
      rows = hits
        .filter(hit => allowedIds.has(hit.item.id))
        .map(hit => ({type: 'surah', surah: hit.item, score: hit.score}));
    } else {
      const sorted = [...filtered];
      if (q.sort === 'revelation') {
        sorted.sort((a, b) => a.revelation_order - b.revelation_order);
      } else if (q.sort === 'name') {
        sorted.sort((a, b) => a.name.localeCompare(b.name));
      } else {
        sorted.sort((a, b) => a.id - b.id);
      }
      rows = sorted.map(surah => ({type: 'surah', surah, score: 0}));
    }

    return {
      status: 'done',
      rows,
      total: rows.length,
      header: {count: rows.length, labelKey: 'common:terms.surahs'},
    };
  },
};

// ---------------------------------------------------------------------------
// 3. Reciter source (unit-level filter matching — fixes cross-entry join bug)
// ---------------------------------------------------------------------------

export const reciterSource: SearchSource<ReciterSourceRow> = {
  id: 'reciter',
  kind: 'reciter',
  runs: (q, ctx) => {
    const trimmed = q.text.trim();
    if (trimmed.length > 0) {
      return !isQuranReferenceQuery(trimmed, ctx.shownVerses);
    }
    const registry = getRegistry(ctx);
    return (
      hasFilterOnSide(q, registry, ['reciter', 'unit']) ||
      q.kinds.includes('reciter')
    );
  },
  search: (q, ctx): Section<ReciterSourceRow> => {
    const registry = getRegistry(ctx);
    const trimmed = q.text.trim();
    const unitsByReciter = groupUnitsByReciter(ctx.units);

    const matchingById = new Map<string, RecitationUnit[]>();
    for (const reciter of ctx.reciters) {
      const units = unitsByReciter.get(reciter.id) ?? [];
      const matched = matchingUnitsForReciter(
        reciter,
        units,
        q.filters,
        registry,
        ctx,
      );
      if (matched.length > 0) {
        matchingById.set(reciter.id, matched);
      }
    }

    let rows: ReciterSourceRow[];
    if (trimmed) {
      const idx = getReciterIndex(ctx.reciters);
      let hits = idx.search(trimmed);
      if (hits.length === 0) {
        hits = idx.search(trimmed, undefined, {allowOneMissingWord: true});
      }
      rows = hits.flatMap<ReciterSourceRow>(hit => {
        const units = matchingById.get(hit.item.id);
        return units
          ? [
              {
                type: 'reciter',
                reciter: hit.item,
                matchingUnits: units,
                score: hit.score,
              },
            ]
          : [];
      });
    } else {
      const kept = ctx.reciters.filter(r => matchingById.has(r.id));
      kept.sort((a, b) => a.name.localeCompare(b.name));
      rows = kept.map(reciter => ({
        type: 'reciter',
        reciter,
        matchingUnits: matchingById.get(reciter.id) ?? [],
        score: 0,
      }));
    }

    return {
      status: 'done',
      rows,
      total: rows.length,
      header: {count: rows.length, labelKey: 'common:terms.reciters'},
    };
  },
};

// ---------------------------------------------------------------------------
// 4. Recitation source (units × surahs — counts without allocating 25k rows)
// ---------------------------------------------------------------------------

export const recitationSource: SearchSource<RecitationSourceRow> = {
  id: 'recitation',
  kind: 'recitation',
  runs: (q, ctx) => {
    const hasEntityChip =
      (q.filters.reciter?.length ?? 0) > 0 ||
      (q.filters.surah?.length ?? 0) > 0;
    if (hasEntityChip) return true;

    const registry = getRegistry(ctx);
    const hasReciterSide = hasFilterOnSide(q, registry, ['reciter', 'unit']);
    const hasSurahSide = hasFilterOnSide(q, registry, ['surah']);
    if (hasReciterSide && hasSurahSide) return true;

    return q.kinds.includes('recitation') && q.text.trim().length > 0;
  },
  search: (q, ctx): Section<RecitationSourceRow> => {
    const registry = getRegistry(ctx);
    const trimmed = q.text.trim();

    // Filter candidate surahs first.
    const surahPool = ctx.surahs.filter(s =>
      surahMatchesFilters(s, q, registry, ctx),
    );
    let orderedSurahs: Array<{surah: Surah; score: number}>;
    const surahScoreMap = new Map<number, number>();
    if (trimmed && (q.filters.reciter?.length ?? 0) > 0) {
      // Searching inside one reciter's recitations: text filters surahs.
      const hits = getSurahIndex(surahPool).search(trimmed);
      orderedSurahs = hits.map(h => ({surah: h.item, score: h.score}));
      for (const h of hits) surahScoreMap.set(h.item.id, h.score);
    } else if (trimmed && (q.filters.surah?.length ?? 0) === 0) {
      const hits = getSurahIndex(surahPool).search(trimmed);
      for (const h of hits) surahScoreMap.set(h.item.id, h.score);
      orderedSurahs =
        hits.length > 0
          ? hits.map(h => ({surah: h.item, score: h.score}))
          : surahPool.map(surah => ({surah, score: 0}));
    } else {
      orderedSurahs = surahPool.map(surah => ({surah, score: 0}));
    }

    // Score reciters if text is present (when not scoped solely to a single reciter).
    const reciterScoreMap = new Map<string, number>();
    if (trimmed && (q.filters.reciter?.length ?? 0) === 0) {
      const idx = getReciterIndex(ctx.reciters);
      let hits = idx.search(trimmed);
      if (hits.length === 0) {
        hits = idx.search(trimmed, undefined, {allowOneMissingWord: true});
      }
      for (const h of hits) reciterScoreMap.set(h.item.id, h.score);
    }

    // Filter candidate units on unit-level + reciter-level filters (excluding surah row checks).
    const candidateUnits: Array<{unit: RecitationUnit; score: number}> = [];
    for (const unit of ctx.units) {
      if (!unitMatchesFilters(unit, q.filters, registry, ctx)) continue;
      const rScore = reciterScoreMap.get(unit.reciter.id) ?? 0;
      if (trimmed && (q.filters.surah?.length ?? 0) > 0 && rScore === 0) {
        // Surah chip is active + text typed: text filters reciters.
        continue;
      }
      if (
        trimmed &&
        (q.filters.reciter?.length ?? 0) === 0 &&
        (q.filters.surah?.length ?? 0) === 0 &&
        rScore === 0 &&
        surahScoreMap.size === 0
      ) {
        continue;
      }
      candidateUnits.push({unit, score: rScore});
    }

    if (trimmed && reciterScoreMap.size > 0) {
      candidateUnits.sort((a, b) => b.score - a.score);
    }

    // Stream through matching (unit, surah) pairs: count ALL matches, materialize
    // only the top DEFAULT_RECITATION_ROW_LIMIT rows (RFC-024 §2).
    let total = 0;
    const rows: RecitationSourceRow[] = [];

    for (const {unit, score: rScore} of candidateUnits) {
      for (const {surah, score: sScore} of orderedSurahs) {
        if (!unit.surahIds.has(surah.id)) continue;
        if (!unitMatchesFilters(unit, q.filters, registry, ctx, surah.id)) {
          continue;
        }
        if (
          trimmed &&
          (q.filters.reciter?.length ?? 0) === 0 &&
          (q.filters.surah?.length ?? 0) === 0 &&
          rScore === 0 &&
          sScore === 0
        ) {
          continue;
        }
        total++;
        if (rows.length < DEFAULT_RECITATION_ROW_LIMIT) {
          rows.push({
            type: 'recitation',
            unit,
            surah,
            score: rScore + sScore,
          });
        }
      }
    }

    if (trimmed) {
      rows.sort((a, b) => b.score - a.score);
    }

    return {
      status: 'done',
      rows,
      total,
      header: {count: total, labelKey: 'home:search.sections.recitations'},
    };
  },
};

// ---------------------------------------------------------------------------
// 5. Ayah Arabic source (#521 Quran text + root search + keyboard-layout swap)
// ---------------------------------------------------------------------------

function resolveArabicQuery(q: SearchQuery, ctx: SearchContext): string {
  const trimmed = q.text.trim();
  if (!trimmed) return '';
  if (isQuranQuery(trimmed)) return trimmed;
  // Keyboard-layout swap when Latin text produces no catalog hit (RFC-024 open Q5).
  const swapped = swapKeyboardLayout(trimmed);
  if (!swapped || !isQuranQuery(swapped)) return '';
  const surahHits = getSurahIndex(ctx.surahs).search(trimmed, 1);
  if (surahHits.length > 0) return '';
  const reciterHits = getReciterIndex(ctx.reciters).search(trimmed, 1);
  if (reciterHits.length > 0) return '';
  return swapped;
}

export const ayahArabicSource: SearchSource<AyahArabicSourceRow> = {
  id: 'ayah-arabic',
  kind: 'ayah',
  debounceMs: SEARCH_DEBOUNCE_MS,
  runs: (q, ctx) =>
    Boolean(ctx.searchQuran) && resolveArabicQuery(q, ctx).length > 0,
  holds: q => mayBeRootQuery(q.text.trim()),
  search: async (q, ctx, run): Promise<Section<AyahArabicSourceRow>> => {
    const query = resolveArabicQuery(q, ctx);
    if (!query || !ctx.searchQuran || run.signal.aborted) {
      return {status: 'done', rows: [], total: 0};
    }
    const outcome = await ctx.searchQuran(query);
    if (run.signal.aborted || outcome.kind === 'none') {
      return {status: 'done', rows: [], total: 0};
    }
    const total =
      outcome.kind === 'root'
        ? (outcome.result?.hits(null).length ?? 0)
        : outcome.result.hits.length;
    return {
      status: 'done',
      rows: [{type: 'ayah-arabic-outcome', query, outcome}],
      total,
      exclusive: outcome.kind === 'root',
      header: {count: total, labelKey: 'common:terms.ayahs'},
    };
  },
};

// ---------------------------------------------------------------------------
// 6. Ayah Theme source (1,051 passage themes from data/quran-themes.json)
// ---------------------------------------------------------------------------

export const ayahThemeSource: SearchSource<AyahThemeSourceRow> = {
  id: 'ayah-theme',
  kind: 'ayah',
  debounceMs: SEARCH_DEBOUNCE_MS,
  runs: (q, ctx) => {
    const trimmed = q.text.trim();
    if (ctx.themes.length === 0) return false;
    if (toSearchKey(trimmed).length < 3) return false;
    if (isQuranReferenceQuery(trimmed, ctx.shownVerses)) return false;
    if (mayBeRootQuery(trimmed)) return false;
    return true;
  },
  search: (q, ctx): Section<AyahThemeSourceRow> => {
    const index = getThemeIndex(ctx.themes);
    const hits = index.search(q.text.trim(), DEFAULT_THEME_ROW_LIMIT);
    const rows: AyahThemeSourceRow[] = hits.map(hit => ({
      type: 'ayah-theme',
      entry: hit.item,
      score: hit.score,
    }));
    return {
      status: 'done',
      rows,
      total: rows.length,
      header: {count: rows.length, labelKey: 'home:search.sections.themes'},
    };
  },
};

// ---------------------------------------------------------------------------
// 7. Collection source (system playlists, reciter collections, user playlists)
// ---------------------------------------------------------------------------

export const collectionSource: SearchSource<CollectionSourceRow> = {
  id: 'collection',
  kind: 'collection',
  runs: (q, ctx) => {
    if (ctx.collections.length === 0) return false;
    const trimmed = q.text.trim();
    if (q.kinds.includes('collection')) return true;
    if (toSearchKey(trimmed).length < 2) return false;
    return !isQuranReferenceQuery(trimmed, ctx.shownVerses);
  },
  search: (q, ctx): Section<CollectionSourceRow> => {
    const trimmed = q.text.trim();
    let rows: CollectionSourceRow[];
    if (trimmed) {
      const hits = getCollectionIndex(ctx.collections).search(trimmed);
      rows = hits.map(hit => ({
        type: 'collection',
        entry: hit.item,
        score: hit.score,
      }));
    } else {
      rows = ctx.collections.map(entry => ({
        type: 'collection',
        entry,
        score: 0,
      }));
    }
    return {
      status: 'done',
      rows,
      total: rows.length,
      header: {
        count: rows.length,
        labelKey: 'home:search.sections.collections',
      },
    };
  },
};

/** Default RFC-024 source list in canonical section order (§3). */
export const DEFAULT_UNIFIED_SOURCES: readonly SearchSource<unknown>[] = [
  gotoSource as SearchSource<unknown>,
  surahSource as SearchSource<unknown>,
  reciterSource as SearchSource<unknown>,
  recitationSource as SearchSource<unknown>,
  ayahArabicSource as SearchSource<unknown>,
  ayahThemeSource as SearchSource<unknown>,
  collectionSource as SearchSource<unknown>,
];
