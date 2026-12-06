// @ai-generated
/**
 * Built-in search filters (RFC-024 §4), filter visibility rules, hidden-kind
 * computation, and text-to-filter suggestions ("Rewaya: Warsh — Add as filter").
 */
import type {Reciter} from '@/data/reciterData';
import type {Surah} from '@/data/surahData';
import {getJuzForSurah} from '@/data/juzData';
import {getLocalReciterImage} from '@/utils/reciterImageLookup';
import {getShortLabel, isRewayahId} from '@/services/rewayah/RewayahIdentity';
import {toSearchKey} from '../normalize';
import {FULL_QURAN_SURAH_COUNT} from './units';
import {
  ALL_RESULT_KINDS,
  type FilterId,
  type FilterRegistry,
  type FilterSuggestion,
  type FilterValue,
  type HiddenKindInfo,
  type RecitationUnit,
  type ResultKind,
  type SearchContext,
  type SearchFilter,
  type SearchQuery,
} from './types';

function countByValue<T>(
  items: readonly T[],
  getIds: (item: T) => readonly string[],
): Map<string, number> {
  const counts = new Map<string, number>();
  for (const item of items) {
    const seen = new Set<string>();
    for (const id of getIds(item)) {
      if (!id || seen.has(id)) continue;
      seen.add(id);
      counts.set(id, (counts.get(id) ?? 0) + 1);
    }
  }
  return counts;
}

function sortedValues(
  counts: Map<string, number>,
  labelOf: (id: string) => {label?: string; labelKey?: string},
): FilterValue[] {
  return [...counts.entries()]
    .filter(([, count]) => count > 0)
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .map(([id, count]) => ({id, count, ...labelOf(id)}));
}

function flagValue(
  total: number,
  matched: number,
  labelKey: string,
): FilterValue[] {
  // RFC-024 §4: a flag shows when some items have it and some do not.
  if (matched === 0 || matched === total) return [];
  return [{id: 'on', labelKey, count: matched}];
}

function hasReciterPhoto(reciter: Reciter): boolean {
  return Boolean(reciter.image_url || getLocalReciterImage(reciter.name));
}

function unitHasDownload(
  unit: RecitationUnit,
  ctx: SearchContext,
  surahId?: number,
): boolean {
  if (surahId !== undefined) {
    return ctx.downloadedUnitSurahs.has(`${unit.id}:${surahId}`);
  }
  const prefix = `${unit.id}:`;
  for (const key of ctx.downloadedUnitSurahs) {
    if (key.startsWith(prefix)) return true;
  }
  return false;
}

function unitHasFollowAlong(
  unit: RecitationUnit,
  ctx: SearchContext,
  surahId?: number,
): boolean {
  if (ctx.followAlongUnitSurahs.has(unit.id)) return true;
  if (surahId !== undefined) {
    return ctx.followAlongUnitSurahs.has(`${unit.id}:${surahId}`);
  }
  const prefix = `${unit.id}:`;
  for (const key of ctx.followAlongUnitSurahs) {
    if (key.startsWith(prefix)) return true;
  }
  return false;
}

function extractTags(target: unknown): string[] {
  if (!target || typeof target !== 'object') return [];
  const raw = (target as {tags?: unknown}).tags;
  if (!Array.isArray(raw)) return [];
  return raw.filter((t): t is string => typeof t === 'string' && t.length > 0);
}

const STYLE_LABEL_KEYS: Readonly<Record<string, string>> = {
  murattal: 'common:styles.murattal',
  mojawwad: 'common:styles.mojawwad',
  molim: 'common:styles.molim',
};

export const COLLECTION_FILTER_KEYS: Readonly<Record<string, string>> = {
  featured: 'home:sections.featured',
  'bayaan-originals': 'home:sections.bayaanOriginals',
  tajweed: 'home:sections.tajweed',
  memorization: 'home:sections.memorization',
  'beginner-friendly': 'home:sections.newToQuran',
};

/** All built-in RFC-024 filters in default display order. */
export function createBuiltInFilters(): SearchFilter[] {
  const rewayaFilter: SearchFilter = {
    id: 'rewaya',
    labelKey: 'home:search.filter.rewaya',
    side: 'unit',
    on: ['reciter', 'recitation'],
    values: ctx => {
      const counts = new Map<string, number>();
      const rawNameById = new Map<string, string>();
      const perReciter = new Map<string, Set<string>>();
      for (const unit of ctx.units) {
        let set = perReciter.get(unit.reciter.id);
        if (!set) {
          set = new Set();
          perReciter.set(unit.reciter.id, set);
        }
        if (!set.has(unit.rewayaId)) {
          set.add(unit.rewayaId);
          counts.set(unit.rewayaId, (counts.get(unit.rewayaId) ?? 0) + 1);
        }
        if (!rawNameById.has(unit.rewayaId) && unit.rewayat.name) {
          rawNameById.set(unit.rewayaId, unit.rewayat.name);
        }
      }
      return sortedValues(counts, id => {
        const customKey =
          ctx.rewayaLabelKeys?.[id] ??
          (rawNameById.get(id)
            ? ctx.rewayaLabelKeys?.[rawNameById.get(id)!]
            : undefined);
        if (customKey) return {labelKey: customKey};
        if (isRewayahId(id)) return {label: getShortLabel(id)};
        return {label: rawNameById.get(id) ?? id.replace(/^other:/, '')};
      });
    },
    match: (target, value) => (target as RecitationUnit).rewayaId === value,
  };

  const styleFilter: SearchFilter = {
    id: 'style',
    labelKey: 'home:search.filter.style',
    side: 'unit',
    on: ['reciter', 'recitation'],
    values: ctx => {
      const counts = countByValue(ctx.reciters, r =>
        ctx.units.filter(u => u.reciter.id === r.id).map(u => u.styleId),
      );
      return sortedValues(counts, id =>
        STYLE_LABEL_KEYS[id]
          ? {labelKey: STYLE_LABEL_KEYS[id]}
          : {label: id.charAt(0).toUpperCase() + id.slice(1)},
      );
    },
    match: (target, value) => (target as RecitationUnit).styleId === value,
  };

  const teacherFilter: SearchFilter = {
    id: 'teacher',
    labelKey: 'home:search.filter.teacher',
    side: 'unit',
    on: ['reciter', 'recitation'],
    values: ctx => {
      const counts = countByValue(ctx.reciters, r =>
        ctx.units
          .filter(u => u.reciter.id === r.id && u.teacher)
          .map(u => u.teacher!),
      );
      return sortedValues(counts, id => ({label: id}));
    },
    match: (target, value) => (target as RecitationUnit).teacher === value,
  };

  const studentFilter: SearchFilter = {
    id: 'student',
    labelKey: 'home:search.filter.student',
    side: 'unit',
    on: ['reciter', 'recitation'],
    values: ctx => {
      const counts = countByValue(ctx.reciters, r =>
        ctx.units
          .filter(u => u.reciter.id === r.id && u.student)
          .map(u => u.student!),
      );
      return sortedValues(counts, id => ({label: id}));
    },
    match: (target, value) => (target as RecitationUnit).student === value,
  };

  const fullQuranFilter: SearchFilter = {
    id: 'fullQuran',
    labelKey: 'home:browse.completeQuran',
    side: 'unit',
    on: ['reciter', 'recitation'],
    flag: true,
    values: ctx => {
      const matched = new Set<string>();
      for (const u of ctx.units) {
        if (u.surahIds.size >= FULL_QURAN_SURAH_COUNT) {
          matched.add(u.reciter.id);
        }
      }
      return flagValue(
        ctx.reciters.length,
        matched.size,
        'home:browse.completeQuran',
      );
    },
    match: (target, value) =>
      value === 'on' &&
      (target as RecitationUnit).surahIds.size >= FULL_QURAN_SURAH_COUNT,
  };

  const followAlongFilter: SearchFilter = {
    id: 'followAlong',
    labelKey: 'home:search.filter.followAlong',
    side: 'unit',
    on: ['reciter', 'recitation'],
    flag: true,
    values: ctx => {
      const matched = new Set<string>();
      for (const u of ctx.units) {
        if (unitHasFollowAlong(u, ctx)) matched.add(u.reciter.id);
      }
      return flagValue(
        ctx.reciters.length,
        matched.size,
        'home:search.filter.followAlong',
      );
    },
    match: (target, value, ctx) =>
      value === 'on' && unitHasFollowAlong(target as RecitationUnit, ctx),
    matchRow: (unit, surahId, value, ctx) =>
      value === 'on' && unitHasFollowAlong(unit, ctx, surahId),
  };

  const downloadedFilter: SearchFilter = {
    id: 'downloaded',
    labelKey: 'home:browse.downloaded',
    side: 'unit',
    on: ['reciter', 'recitation'],
    flag: true,
    values: ctx => {
      const matched = new Set<string>();
      for (const u of ctx.units) {
        if (unitHasDownload(u, ctx)) matched.add(u.reciter.id);
      }
      return flagValue(
        ctx.reciters.length,
        matched.size,
        'home:browse.downloaded',
      );
    },
    match: (target, value, ctx) =>
      value === 'on' && unitHasDownload(target as RecitationUnit, ctx),
    matchRow: (unit, surahId, value, ctx) =>
      value === 'on' && unitHasDownload(unit, ctx, surahId),
  };

  const favouriteFilter: SearchFilter = {
    id: 'favourite',
    labelKey: 'home:search.filter.favourite',
    side: 'reciter',
    on: ['reciter', 'recitation'],
    flag: true,
    values: ctx => {
      let matched = 0;
      for (const r of ctx.reciters) {
        if (ctx.favoriteReciterIds.has(r.id)) matched++;
      }
      return flagValue(
        ctx.reciters.length,
        matched,
        'home:search.filter.favourite',
      );
    },
    match: (target, value, ctx) =>
      value === 'on' && ctx.favoriteReciterIds.has((target as Reciter).id),
  };

  const collectionFilter: SearchFilter = {
    id: 'collection',
    labelKey: 'home:search.filter.collection',
    side: 'reciter',
    on: ['reciter', 'recitation'],
    values: ctx => {
      const values: FilterValue[] = [];
      for (const [id, members] of Object.entries(ctx.reciterCollections)) {
        let count = 0;
        for (const r of ctx.reciters) {
          if (members.has(r.id)) count++;
        }
        if (count > 0) {
          values.push({
            id,
            labelKey: COLLECTION_FILTER_KEYS[id],
            label: COLLECTION_FILTER_KEYS[id] ? undefined : id,
            count,
          });
        }
      }
      return values;
    },
    match: (target, value, ctx) =>
      Boolean(ctx.reciterCollections[value]?.has((target as Reciter).id)),
  };

  const tagsFilter: SearchFilter = {
    id: 'tags',
    labelKey: 'home:search.filter.tags',
    side: 'unit',
    on: ['reciter', 'recitation'],
    values: ctx => {
      const counts = countByValue(ctx.reciters, r => [
        ...extractTags(r),
        ...r.rewayat.flatMap(rw => extractTags(rw)),
      ]);
      return sortedValues(counts, id => ({label: id}));
    },
    match: (target, value) => {
      const unit = target as RecitationUnit;
      return (
        extractTags(unit.reciter).includes(value) ||
        extractTags(unit.rewayat).includes(value)
      );
    },
  };

  const hasPhotoFilter: SearchFilter = {
    id: 'hasPhoto',
    labelKey: 'home:search.filter.hasPhoto',
    side: 'reciter',
    on: ['reciter'],
    flag: true,
    values: ctx => {
      let matched = 0;
      for (const r of ctx.reciters) {
        if (hasReciterPhoto(r)) matched++;
      }
      return flagValue(
        ctx.reciters.length,
        matched,
        'home:search.filter.hasPhoto',
      );
    },
    match: (target, value) =>
      value === 'on' && hasReciterPhoto(target as Reciter),
  };

  const placeFilter: SearchFilter = {
    id: 'place',
    labelKey: 'home:search.filter.place',
    side: 'surah',
    on: ['surah', 'recitation'],
    values: ctx => {
      const counts = countByValue(ctx.surahs, s =>
        s.revelation_place ? [s.revelation_place.toLowerCase()] : [],
      );
      return sortedValues(counts, id => ({
        labelKey:
          id === 'makkah' || id === 'meccan'
            ? 'common:revelation.makkah'
            : 'common:revelation.madinah',
        label: id === 'makkah' ? 'Meccan' : 'Medinan',
      }));
    },
    match: (target, value) =>
      (target as Surah).revelation_place?.toLowerCase() === value.toLowerCase(),
  };

  const juzFilter: SearchFilter = {
    id: 'juz',
    labelKey: 'home:search.filter.juz',
    side: 'surah',
    on: ['surah', 'recitation'],
    values: ctx => {
      const counts = new Map<string, number>();
      for (const s of ctx.surahs) {
        const j = String(getJuzForSurah(s.id));
        counts.set(j, (counts.get(j) ?? 0) + 1);
      }
      return [...counts.entries()]
        .sort((a, b) => Number(a[0]) - Number(b[0]))
        .map(([id, count]) => ({id, label: `Juz ${id}`, count}));
    },
    match: (target, value) =>
      getJuzForSurah((target as Surah).id) === Number(value),
  };

  const reciterEntityFilter: SearchFilter = {
    id: 'reciter',
    labelKey: 'common:terms.reciter',
    side: 'reciter',
    on: ['recitation'],
    values: ctx =>
      ctx.reciters.map(r => ({
        id: r.id,
        label: r.name,
        count: r.rewayat.reduce(
          (sum, rw) => sum + (rw.surah_list?.filter(Boolean).length ?? 0),
          0,
        ),
      })),
    match: (target, value) => (target as Reciter).id === value,
  };

  const surahEntityFilter: SearchFilter = {
    id: 'surah',
    labelKey: 'common:terms.surah',
    side: 'surah',
    on: ['recitation'],
    values: ctx =>
      ctx.surahs.map(s => ({
        id: String(s.id),
        label: s.name,
        count: ctx.units.filter(u => u.surahIds.has(s.id)).length,
      })),
    match: (target, value) => (target as Surah).id === Number(value),
  };

  return [
    rewayaFilter,
    styleFilter,
    collectionFilter,
    favouriteFilter,
    fullQuranFilter,
    followAlongFilter,
    downloadedFilter,
    placeFilter,
    juzFilter,
    teacherFilter,
    studentFilter,
    tagsFilter,
    hasPhotoFilter,
    reciterEntityFilter,
    surahEntityFilter,
  ];
}

/**
 * Visible filters in the filter sheet (RFC-024 §4):
 * - A filter with fewer than 2 values hides (for non-flag filters)
 * - A flag shows when some items have it and some do not (`values().length > 0`)
 * - An active chip always shows so the user can remove it
 * - Entity chips (`reciter`, `surah`) are added via row "+" controls, not the sheet
 */
export function visibleFiltersForSheet(
  query: SearchQuery,
  registry: FilterRegistry,
  ctx: SearchContext,
): Array<{filter: SearchFilter; values: FilterValue[]}> {
  const result: Array<{filter: SearchFilter; values: FilterValue[]}> = [];
  for (const filter of registry.filters) {
    if (filter.id === 'reciter' || filter.id === 'surah') continue;
    const activeValues = query.filters[filter.id] ?? [];
    const values = filter.values(ctx);
    const hasEnough = filter.flag ? values.length >= 1 : values.length >= 2;
    if (hasEnough || activeValues.length > 0) {
      result.push({filter, values});
    }
  }
  return result;
}

/**
 * Computes which result kinds are hidden by currently active filters
 * (RFC-024 §4: a filter narrows only the kinds in its `on` list; kinds not
 * narrowed by an active filter hide with an explanation).
 */
export function hiddenKindsByFilters(
  query: SearchQuery,
  registry: FilterRegistry,
  allowedKinds: readonly ResultKind[] = ALL_RESULT_KINDS,
): HiddenKindInfo[] {
  const activeEntries = Object.entries(query.filters).filter(
    ([, vals]) => vals.length > 0,
  );
  if (activeEntries.length === 0) return [];

  const hidden: HiddenKindInfo[] = [];
  for (const kind of allowedKinds) {
    const blocking: FilterId[] = [];
    for (const [filterId] of activeEntries) {
      const def = registry.byId.get(filterId);
      if (!def) continue;
      if (!def.on.includes(kind)) {
        blocking.push(filterId);
      }
    }
    if (blocking.length > 0) {
      hidden.push({kind, byFilterIds: blocking});
    }
  }
  return hidden;
}

/**
 * Offers filter suggestions when the typed text starts the label of an
 * inactive filter value ("Rewaya: Warsh — Add as a filter", RFC-024 §4).
 */
export function suggestFilters(
  text: string,
  query: SearchQuery,
  registry: FilterRegistry,
  ctx: SearchContext,
  resolveLabel: (value: FilterValue) => string = v => v.label ?? v.id,
  limit = 3,
): FilterSuggestion[] {
  const qKey = toSearchKey(text);
  if (qKey.length < 2) return [];

  const suggestions: FilterSuggestion[] = [];
  for (const filter of registry.filters) {
    if (
      filter.id === 'reciter' ||
      filter.id === 'surah' ||
      filter.id === 'juz'
    ) {
      continue;
    }
    const active = new Set(query.filters[filter.id] ?? []);
    const values = filter.values(ctx);
    if (!filter.flag && values.length < 2) continue;

    for (const val of values) {
      if (active.has(val.id)) continue;
      const label = resolveLabel(val);
      const labelKey = toSearchKey(label);
      if (!labelKey) continue;
      if (
        labelKey.startsWith(qKey) ||
        labelKey.split(' ').some(word => word.startsWith(qKey))
      ) {
        suggestions.push({
          filterId: filter.id,
          filterLabelKey: filter.labelKey,
          value: {...val, label},
        });
        if (suggestions.length >= limit) return suggestions;
      }
    }
  }
  return suggestions;
}
