// @ai-generated
/**
 * Filter registry and `branding.search` fork seam (RFC-024 §5).
 *
 * Builds filters from data-only `FilterDeclaration` entries (safe for Node
 * evaluation in `app.config.js`), supports the RFC-012 `branding.searchFilters`
 * alias, overrides built-ins by id, and reports invalid entries in `problems`
 * without ever throwing.
 */
import type {Reciter} from '@/data/reciterData';
import {toSearchKey} from '../normalize';
import {createBuiltInFilters} from './filters';
import {
  ALL_RESULT_KINDS,
  type FilterDeclaration,
  type FilterId,
  type FilterRegistry,
  type FilterValue,
  type RecitationUnit,
  type ResultKind,
  type SearchContext,
  type SearchFilter,
  type SearchFilterDimension,
  type TenantSearchConfig,
} from './types';

const VALID_KINDS = new Set<string>(ALL_RESULT_KINDS);

// RFC-012 dimension name -> RFC-024 filter id alias map (RFC-024 §5).
const LEGACY_DIMENSION_MAP: Readonly<Record<SearchFilterDimension, FilterId>> =
  {
    rewaya: 'rewaya',
    'has-surah': 'surah',
    'has-photo': 'hasPhoto',
    'recitation-style': 'style',
  };

function looseKey(name: string): string {
  return toSearchKey(name).replace(/\s+/g, '');
}

function readDynamicField(target: unknown, field: string): string[] {
  if (!target || typeof target !== 'object') return [];
  const raw = (target as Record<string, unknown>)[field];
  if (typeof raw === 'string' && raw.trim()) return [raw.trim()];
  if (typeof raw === 'number' && Number.isFinite(raw)) return [String(raw)];
  if (Array.isArray(raw)) {
    return raw
      .map(v => (typeof v === 'string' ? v.trim() : ''))
      .filter(Boolean);
  }
  return [];
}

function isTruthyDynamicFlag(target: unknown, flag: string): boolean {
  if (!target || typeof target !== 'object') return false;
  const raw = (target as Record<string, unknown>)[flag];
  if (typeof raw === 'boolean') return raw;
  if (typeof raw === 'string') return raw.trim().length > 0;
  if (typeof raw === 'number') return raw !== 0;
  if (Array.isArray(raw)) return raw.length > 0;
  return Boolean(raw);
}

function buildTenantFilter(
  decl: FilterDeclaration,
  problems: string[],
): SearchFilter | null {
  if (!decl || typeof decl !== 'object') {
    problems.push('Tenant filter declaration must be an object');
    return null;
  }
  if (typeof decl.id !== 'string' || !decl.id.trim()) {
    problems.push('Tenant filter declaration is missing a non-empty id');
    return null;
  }
  if (typeof decl.labelKey !== 'string' || !decl.labelKey.trim()) {
    problems.push(`Tenant filter "${decl.id}" is missing labelKey`);
    return null;
  }
  if (!Array.isArray(decl.on) || decl.on.length === 0) {
    problems.push(
      `Tenant filter "${decl.id}" must declare at least one kind in "on"`,
    );
    return null;
  }
  const on = decl.on.filter((k): k is ResultKind => VALID_KINDS.has(k));
  if (on.length === 0) {
    problems.push(
      `Tenant filter "${decl.id}" has no valid result kinds in "on"`,
    );
    return null;
  }

  // 1. Field values declaration
  if ('field' in decl) {
    if (typeof decl.field !== 'string' || !decl.field.trim()) {
      problems.push(`Tenant filter "${decl.id}" has an empty "field"`);
      return null;
    }
    const side = decl.side === 'unit' ? 'unit' : 'reciter';
    const fieldName = decl.field.trim();
    return {
      id: decl.id,
      labelKey: decl.labelKey,
      side,
      on,
      values: (ctx: SearchContext): FilterValue[] => {
        const counts = new Map<string, {label: string; count: number}>();
        for (const reciter of ctx.reciters) {
          const seen = new Set<string>();
          const targets =
            side === 'unit'
              ? ctx.units
                  .filter(u => u.reciter.id === reciter.id)
                  .map(u => u.rewayat)
              : [reciter];
          for (const target of targets) {
            for (const val of readDynamicField(target, fieldName)) {
              const id = toSearchKey(val).replace(/\s+/g, '-') || val;
              if (seen.has(id)) continue;
              seen.add(id);
              const prev = counts.get(id);
              counts.set(id, {
                label: prev?.label ?? val,
                count: (prev?.count ?? 0) + 1,
              });
            }
          }
        }
        return [...counts.entries()]
          .sort((a, b) => b[1].count - a[1].count || a[0].localeCompare(b[0]))
          .map(([id, entry]) => ({id, label: entry.label, count: entry.count}));
      },
      match: (target, value) => {
        const obj =
          side === 'unit' ? (target as RecitationUnit).rewayat : target;
        return readDynamicField(obj, fieldName).some(
          raw => (toSearchKey(raw).replace(/\s+/g, '-') || raw) === value,
        );
      },
    };
  }

  // 2. Boolean/presence flag declaration
  if ('flag' in decl) {
    if (typeof decl.flag !== 'string' || !decl.flag.trim()) {
      problems.push(`Tenant filter "${decl.id}" has an empty "flag"`);
      return null;
    }
    const side = decl.side === 'unit' ? 'unit' : 'reciter';
    const flagName = decl.flag.trim();
    return {
      id: decl.id,
      labelKey: decl.labelKey,
      side,
      on,
      flag: true,
      values: (ctx: SearchContext): FilterValue[] => {
        let matched = 0;
        for (const reciter of ctx.reciters) {
          const ok =
            side === 'unit'
              ? ctx.units
                  .filter(u => u.reciter.id === reciter.id)
                  .some(u => isTruthyDynamicFlag(u.rewayat, flagName))
              : isTruthyDynamicFlag(reciter, flagName);
          if (ok) matched++;
        }
        if (matched === 0 || matched === ctx.reciters.length) return [];
        return [{id: 'on', labelKey: decl.labelKey, count: matched}];
      },
      match: (target, value) => {
        if (value !== 'on') return false;
        const obj =
          side === 'unit' ? (target as RecitationUnit).rewayat : target;
        return isTruthyDynamicFlag(obj, flagName);
      },
    };
  }

  // 3. Named sets of reciters
  if ('sets' in decl) {
    if (!Array.isArray(decl.sets) || decl.sets.length === 0) {
      problems.push(`Tenant filter "${decl.id}" has an empty "sets" array`);
      return null;
    }
    const compiledSets = decl.sets
      .filter(s => {
        if (!s || typeof s.id !== 'string' || !s.id.trim()) {
          problems.push(`Tenant filter "${decl.id}" has a set without an id`);
          return false;
        }
        return true;
      })
      .map(s => ({
        id: s.id,
        labelKey: s.labelKey,
        ids: new Set(s.memberIds ?? []),
        names: new Set((s.memberNames ?? []).map(looseKey).filter(Boolean)),
      }));

    if (compiledSets.length === 0) return null;

    const bySetId = new Map(compiledSets.map(s => [s.id, s]));
    const inSet = (reciter: Reciter, setId: string): boolean => {
      const set = bySetId.get(setId);
      if (!set) return false;
      return set.ids.has(reciter.id) || set.names.has(looseKey(reciter.name));
    };

    return {
      id: decl.id,
      labelKey: decl.labelKey,
      side: 'reciter',
      on,
      values: (ctx: SearchContext): FilterValue[] =>
        compiledSets
          .map(set => ({
            id: set.id,
            labelKey: set.labelKey,
            count: ctx.reciters.filter(r => inSet(r, set.id)).length,
          }))
          .filter(v => v.count > 0),
      match: (target, value) => inSet(target as Reciter, value),
    };
  }

  problems.push(
    `Tenant filter "${
      (decl as {id?: string}).id ?? 'unknown'
    }" must declare one of field, flag, or sets`,
  );
  return null;
}

/**
 * Builds the active FilterRegistry from built-ins + `branding.search` +
 * optional legacy `branding.searchFilters` alias. Never throws.
 */
export function buildFilterRegistry(config?: {
  search?: TenantSearchConfig;
  searchFilters?: readonly SearchFilterDimension[];
}): FilterRegistry {
  const problems: string[] = [];
  const builtIns = createBuiltInFilters();
  const builtInById = new Map(builtIns.map(f => [f.id, f]));

  // Start with built-ins, optionally limited & ordered by RFC-012 searchFilters.
  let orderedBuiltIns: SearchFilter[];
  if (config?.searchFilters && config.searchFilters.length > 0) {
    orderedBuiltIns = [];
    const seen = new Set<string>();
    for (const dim of config.searchFilters) {
      const mappedId = LEGACY_DIMENSION_MAP[dim];
      const filter = mappedId ? builtInById.get(mappedId) : undefined;
      if (filter && !seen.has(filter.id)) {
        seen.add(filter.id);
        orderedBuiltIns.push(filter);
      } else if (!mappedId) {
        problems.push(
          `Unknown legacy searchFilters dimension "${String(dim)}"`,
        );
      }
    }
    // Entity chips always remain available for deeplinks/row "+" actions.
    for (const entityId of ['reciter', 'surah'] as const) {
      const entity = builtInById.get(entityId);
      if (entity && !seen.has(entityId)) {
        seen.add(entityId);
        orderedBuiltIns.push(entity);
      }
    }
  } else {
    orderedBuiltIns = [...builtIns];
  }

  // Apply tenant declarations from branding.search.filters: overrides built-in
  // by id, otherwise appends (always visible even when searchFilters is set).
  const byId = new Map<FilterId, SearchFilter>(
    orderedBuiltIns.map(f => [f.id, f]),
  );
  const order: FilterId[] = orderedBuiltIns.map(f => f.id);

  for (const decl of config?.search?.filters ?? []) {
    const built = buildTenantFilter(decl, problems);
    if (!built) continue;
    if (!byId.has(built.id)) {
      order.push(built.id);
    }
    byId.set(built.id, built);
  }

  const filters = order
    .map(id => byId.get(id))
    .filter((f): f is SearchFilter => Boolean(f));

  return {
    filters,
    byId,
    hiddenSources: new Set(config?.search?.hiddenSources ?? []),
    rewayaAliases: config?.search?.rewayaAliases ?? {},
    rewayaLabelKeys: config?.search?.rewayaLabelKeys ?? {},
    problems,
  };
}
