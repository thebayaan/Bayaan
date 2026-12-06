// @ai-generated
/**
 * Pure SearchQuery manipulation, URL param parsing, and sanitization
 * (RFC-024 §1).
 */
import type {Reciter} from '@/data/reciterData';
import {resolveRewayatName} from '@/data/rewayat';
import {canonicalRewayaValue} from './units';
import {
  ALL_RESULT_KINDS,
  type FilterId,
  type FilterRegistry,
  type ResultKind,
  type SearchQuery,
  type SearchSort,
} from './types';

const VALID_KINDS = new Set<string>(ALL_RESULT_KINDS);
const VALID_SORTS = new Set<string>([
  'relevance',
  'name',
  'mushaf',
  'revelation',
]);

export function createEmptyQuery(
  overrides: Partial<SearchQuery> = {},
): SearchQuery {
  return {
    text: overrides.text ?? '',
    kinds: overrides.kinds ? [...overrides.kinds] : [],
    filters: overrides.filters
      ? Object.fromEntries(
          Object.entries(overrides.filters)
            .filter(([, vals]) => vals.length > 0)
            .map(([k, vals]) => [k, [...new Set(vals)]]),
        )
      : {},
    sort: overrides.sort,
  };
}

export function hasActiveFilters(q: SearchQuery): boolean {
  return Object.values(q.filters).some(values => values.length > 0);
}

export function isQueryEmpty(q: SearchQuery): boolean {
  return (
    q.text.trim().length === 0 && q.kinds.length === 0 && !hasActiveFilters(q)
  );
}

export function toggleKind(q: SearchQuery, kind: ResultKind): SearchQuery {
  const exists = q.kinds.includes(kind);
  const kinds = exists ? q.kinds.filter(k => k !== kind) : [...q.kinds, kind];
  return {...q, kinds};
}

export function setKinds(
  q: SearchQuery,
  kinds: readonly ResultKind[],
): SearchQuery {
  return {...q, kinds: [...new Set(kinds)]};
}

export function setFilter(
  q: SearchQuery,
  filterId: FilterId,
  values: readonly string[],
): SearchQuery {
  const unique = [...new Set(values.filter(Boolean))];
  const next = {...q.filters};
  if (unique.length === 0) {
    delete next[filterId];
  } else {
    next[filterId] = unique;
  }
  return {...q, filters: next};
}

export function addFilterValue(
  q: SearchQuery,
  filterId: FilterId,
  value: string,
): SearchQuery {
  if (!value) return q;
  const current = q.filters[filterId] ?? [];
  if (current.includes(value)) return q;
  return setFilter(q, filterId, [...current, value]);
}

export function removeFilterValue(
  q: SearchQuery,
  filterId: FilterId,
  value: string,
): SearchQuery {
  const current = q.filters[filterId];
  if (!current) return q;
  return setFilter(
    q,
    filterId,
    current.filter(v => v !== value),
  );
}

export function toggleFilterValue(
  q: SearchQuery,
  filterId: FilterId,
  value: string,
): SearchQuery {
  const current = q.filters[filterId] ?? [];
  return current.includes(value)
    ? removeFilterValue(q, filterId, value)
    : addFilterValue(q, filterId, value);
}

export function clearFilters(q: SearchQuery): SearchQuery {
  return {...q, filters: {}};
}

/**
 * Drops unknown filter ids, invalid kinds, and (when `validValues` is
 * supplied) unknown values from a Query parsed out of a deeplink.
 */
export function sanitizeQuery(
  q: SearchQuery,
  registry: FilterRegistry,
  validValuesByFilter?: ReadonlyMap<FilterId, ReadonlySet<string>>,
): SearchQuery {
  const kinds = q.kinds.filter(k => VALID_KINDS.has(k));
  const filters: Record<FilterId, string[]> = {};
  for (const [id, vals] of Object.entries(q.filters)) {
    const def = registry.byId.get(id);
    if (!def || vals.length === 0) continue;
    const allowed = validValuesByFilter?.get(id);
    const clean = def.flag
      ? vals.some(v => v === 'on' || v === '1' || v === 'true')
        ? ['on']
        : []
      : allowed
        ? vals.filter(v => allowed.has(v))
        : [...new Set(vals.filter(Boolean))];
    if (clean.length > 0) filters[id] = clean;
  }
  const sort = q.sort && VALID_SORTS.has(q.sort) ? q.sort : undefined;
  return {text: q.text, kinds, filters, sort};
}

function firstParam(value: string | string[] | undefined): string | undefined {
  if (Array.isArray(value)) return value[0];
  return value;
}

function listParam(value: string | string[] | undefined): string[] {
  if (!value) return [];
  const raw = Array.isArray(value) ? value : [value];
  return raw
    .flatMap(v => v.split(','))
    .map(v => v.trim())
    .filter(Boolean);
}

function isTruthyFlag(value: string | undefined): boolean {
  return value === '1' || value === 'true' || value === 'on';
}

function resolveRewayaFromTeacherStudent(
  teacher: string | undefined,
  student: string | undefined,
  reciters: readonly Reciter[] | undefined,
  rewayaAliases?: Readonly<Record<string, string>>,
): string | null {
  if (!teacher || !reciters) return null;
  for (const reciter of reciters) {
    for (const rewaya of reciter.rewayat) {
      const entry = rewaya.name ? resolveRewayatName(rewaya.name) : undefined;
      if (!entry || entry.teacher !== teacher) continue;
      if (student && entry.student !== student) continue;
      return canonicalRewayaValue(rewaya.name, rewayaAliases);
    }
  }
  return null;
}

/**
 * Builds an initial SearchQuery from route params (RFC-024 §1 & §6).
 *
 * Reads the unified params (`q`, `kinds`, `sort`, plus any filter id) AND
 * remains backward-compatible with legacy params:
 *  - `surahId` -> `surah=<id>` (+ `kinds: ['recitation']` if kinds unset)
 *  - `teacher` / `student` -> canonical `rewaya` chip when resolvable (or teacher/student)
 *  - `hasPhoto=1|true` -> `hasPhoto=['on']`
 *  - `view=favorites` -> `favourite=['on']` (fixing the lost param in #550!)
 */
export function queryFromParams(
  params: Record<string, string | string[] | undefined>,
  options: {
    reciters?: readonly Reciter[];
    rewayaAliases?: Readonly<Record<string, string>>;
    knownFilterIds?: ReadonlySet<string>;
  } = {},
): SearchQuery {
  const text = firstParam(params.q) ?? '';
  const rawKinds = listParam(params.kinds).filter((k): k is ResultKind =>
    VALID_KINDS.has(k),
  );
  const rawSort = firstParam(params.sort);
  const sort: SearchSort | undefined =
    rawSort && VALID_SORTS.has(rawSort) ? (rawSort as SearchSort) : undefined;

  const filters: Record<FilterId, string[]> = {};
  const addValues = (id: FilterId, vals: string[]) => {
    if (vals.length === 0) return;
    filters[id] = [...new Set([...(filters[id] ?? []), ...vals])];
  };

  // Legacy `surahId` param (1–114)
  const rawSurahId = firstParam(params.surahId);
  if (rawSurahId) {
    const parsed = parseInt(rawSurahId, 10);
    if (Number.isInteger(parsed) && parsed >= 1 && parsed <= 114) {
      addValues('surah', [String(parsed)]);
    }
  }

  // Legacy `view=favorites` param (previously ignored by both reciter/browse routes!)
  const view = firstParam(params.view);
  if (view === 'favorites' || view === 'favourites') {
    addValues('favourite', ['on']);
  }

  // Legacy `hasPhoto` param
  const rawHasPhoto = firstParam(params.hasPhoto);
  if (isTruthyFlag(rawHasPhoto)) {
    addValues('hasPhoto', ['on']);
  }

  // Legacy `teacher` / `student` params (Home "Explore by rewayah" cards)
  const teacher = firstParam(params.teacher);
  const student = firstParam(params.student);
  if (teacher || student) {
    const resolvedRewaya = resolveRewayaFromTeacherStudent(
      teacher,
      student,
      options.reciters,
      options.rewayaAliases,
    );
    if (resolvedRewaya) {
      addValues('rewaya', [resolvedRewaya]);
    } else {
      if (teacher) addValues('teacher', [teacher]);
      if (student) addValues('student', [student]);
    }
  }

  // Unified filter params (rewaya, style, collection, reciter, surah, place,
  // juz, fullQuran, followAlong, downloaded, favourite, tags, or tenant filters)
  const RESERVED = new Set([
    'q',
    'kinds',
    'sort',
    'surahId',
    'view',
    'teacher',
    'student',
    'rewayatName',
    'hasPhoto',
  ]);
  const FLAG_IDS = new Set([
    'fullQuran',
    'followAlong',
    'downloaded',
    'favourite',
    'hasPhoto',
  ]);
  const STANDARD_FILTER_IDS = new Set([
    'rewaya',
    'style',
    'teacher',
    'student',
    'fullQuran',
    'followAlong',
    'downloaded',
    'favourite',
    'collection',
    'tags',
    'hasPhoto',
    'place',
    'juz',
    'reciter',
    'surah',
  ]);

  for (const [key, raw] of Object.entries(params)) {
    if (RESERVED.has(key) || raw === undefined) continue;
    const isKnown =
      STANDARD_FILTER_IDS.has(key) || options.knownFilterIds?.has(key);
    if (!isKnown) continue;
    if (FLAG_IDS.has(key)) {
      if (isTruthyFlag(firstParam(raw))) addValues(key, ['on']);
    } else {
      addValues(key, listParam(raw));
    }
  }

  const kinds: ResultKind[] = [...rawKinds];
  if (kinds.length === 0 && filters.surah?.length) {
    kinds.push('recitation');
  }

  return createEmptyQuery({text, kinds, filters, sort});
}
