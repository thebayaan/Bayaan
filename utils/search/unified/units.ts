// @ai-generated
/**
 * RecitationUnit builder and single-unit filter evaluation (RFC-024 §2).
 *
 * A RecitationUnit is one `(reciter, rewayat)` entry. Evaluating every
 * unit-side filter (rewaya, style, teacher, student, surah, fullQuran,
 * followAlong, downloaded) on the SAME unit fixes the cross-entry join bug
 * where e.g. "Al-Fatihah + Al-Duri" used to match Mishary Alafasy across two
 * different rewayat entries and then play Hafs.
 */
import type {Reciter, Rewayat} from '@/data/reciterData';
import {resolveRewayatName} from '@/data/rewayat';
import {resolveRewayahFromName} from '@/services/rewayah/RewayahIdentity';
import {toSearchKey} from '../normalize';
import type {
  FilterId,
  FilterRegistry,
  RecitationUnit,
  SearchContext,
} from './types';

export const FULL_QURAN_SURAH_COUNT = 114;

function toSlug(text: string): string {
  return toSearchKey(text).replace(/\s+/g, '-');
}

/**
 * Resolves a catalog rewaya name to a canonical value id:
 *  1. Tenant `rewayaAliases` override (if configured),
 *  2. `RewayahIdentity.resolveRewayahFromName(name)` (canonical RewayahId),
 *  3. Fallback `'other:<slug>'` so unknown catalog names stay filterable.
 */
export function canonicalRewayaValue(
  name: string | undefined,
  aliases?: Readonly<Record<string, string>>,
): string {
  if (!name?.trim()) return 'other:unknown';
  if (aliases) {
    const direct = aliases[name];
    if (direct) return direct;
    const key = toSearchKey(name);
    for (const [aliasName, target] of Object.entries(aliases)) {
      if (toSearchKey(aliasName) === key) return target;
    }
  }
  const canonical = resolveRewayahFromName(name);
  if (canonical) return canonical;
  const slug = toSlug(name);
  return slug ? `other:${slug}` : 'other:unknown';
}

/**
 * Canonicalizes recitation style labels, folding `murattal 1` / `murattal 2`
 * into `murattal` and spelling variants (`moalim`, `muallim`) into `molim`.
 */
export function canonicalStyleValue(style: string | undefined): string {
  const key = toSearchKey(style ?? '');
  if (!key) return 'murattal';
  if (key.startsWith('murattal') || key.startsWith('murtal')) return 'murattal';
  if (key.startsWith('mojaw') || key.startsWith('mujaw')) return 'mojawwad';
  if (
    key.startsWith('molim') ||
    key.startsWith('moalim') ||
    key.startsWith('mualim') ||
    key.startsWith('muallim') ||
    key.startsWith('moalem')
  ) {
    return 'molim';
  }
  return key.replace(/\s+/g, '-');
}

function surahIdSet(rewayat: Rewayat): ReadonlySet<number> {
  const set = new Set<number>();
  if (rewayat.surah_list && rewayat.surah_list.length > 0) {
    for (const id of rewayat.surah_list) {
      if (typeof id === 'number' && id >= 1 && id <= FULL_QURAN_SURAH_COUNT) {
        set.add(id);
      }
    }
  } else if (
    typeof rewayat.surah_total === 'number' &&
    rewayat.surah_total >= FULL_QURAN_SURAH_COUNT
  ) {
    for (let id = 1; id <= FULL_QURAN_SURAH_COUNT; id++) set.add(id);
  }
  return set;
}

/** Builds all playable RecitationUnits for `reciters`. */
export function buildRecitationUnits(
  reciters: readonly Reciter[],
  rewayaAliases?: Readonly<Record<string, string>>,
): RecitationUnit[] {
  const units: RecitationUnit[] = [];
  for (const reciter of reciters) {
    for (const rewayat of reciter.rewayat) {
      const parsed = rewayat.name
        ? resolveRewayatName(rewayat.name)
        : undefined;
      units.push({
        id: rewayat.id,
        reciter,
        rewayat,
        surahIds: surahIdSet(rewayat),
        rewayaId: canonicalRewayaValue(rewayat.name, rewayaAliases),
        styleId: canonicalStyleValue(rewayat.style),
        teacher: parsed?.teacher,
        student: parsed?.student,
      });
    }
  }
  return units;
}

/**
 * Tests whether a single `RecitationUnit` satisfies ALL active unit-side and
 * reciter-side filters (and, when `surahId` is given, that the SAME unit has
 * that surah and satisfies any row-level checks such as `downloaded` or
 * `followAlong` for that surah).
 *
 * OR inside a single filter's values, AND across distinct filters.
 */
export function unitMatchesFilters(
  unit: RecitationUnit,
  filters: Record<FilterId, string[]>,
  registry: FilterRegistry,
  ctx: SearchContext,
  surahId?: number,
): boolean {
  if (surahId !== undefined && !unit.surahIds.has(surahId)) {
    return false;
  }

  for (const [filterId, values] of Object.entries(filters)) {
    if (!values || values.length === 0) continue;
    const def = registry.byId.get(filterId);
    if (!def) continue;

    if (def.side === 'unit') {
      const passed = values.some(val =>
        surahId !== undefined && def.matchRow
          ? def.matchRow(unit, surahId, val, ctx)
          : def.match(unit, val, ctx),
      );
      if (!passed) return false;
    } else if (def.side === 'reciter') {
      const passed = values.some(val => def.match(unit.reciter, val, ctx));
      if (!passed) return false;
    } else if (filterId === 'surah') {
      // Surah chip narrows to units that actually contain one of the selected surahs.
      const passed = values.some(val => {
        const id = Number(val);
        return Number.isInteger(id) && unit.surahIds.has(id);
      });
      if (!passed) return false;
    }
  }
  return true;
}

/**
 * Returns the subset of `units` for `reciter` that satisfy EVERY active
 * reciter-side and unit-side filter together on the same unit.
 * A reciter passes iff at least one of its units passes.
 */
export function matchingUnitsForReciter(
  reciter: Reciter,
  reciterUnits: readonly RecitationUnit[],
  filters: Record<FilterId, string[]>,
  registry: FilterRegistry,
  ctx: SearchContext,
): RecitationUnit[] {
  // Check reciter-side filters once before checking individual units.
  for (const [filterId, values] of Object.entries(filters)) {
    if (!values || values.length === 0) continue;
    const def = registry.byId.get(filterId);
    if (!def || def.side !== 'reciter') continue;
    if (!values.some(val => def.match(reciter, val, ctx))) return [];
  }

  // If `surah` filter is set, pass each selected surah to row-level checks too.
  const selectedSurahs = (filters.surah ?? [])
    .map(Number)
    .filter(n => Number.isInteger(n) && n >= 1 && n <= FULL_QURAN_SURAH_COUNT);

  return reciterUnits.filter(unit => {
    if (selectedSurahs.length > 0) {
      return selectedSurahs.some(sid =>
        unitMatchesFilters(unit, filters, registry, ctx, sid),
      );
    }
    return unitMatchesFilters(unit, filters, registry, ctx);
  });
}

/**
 * Direct unit-level predicate for BrowseReciters (when filtering by surahId,
 * rewayah, completeOnly, downloadedOnly): ensures ALL selected criteria pass
 * on the SAME rewaya entry.
 */
export function matchingRewayatForBrowse(
  reciter: Reciter,
  criteria: {
    surahId?: number;
    rewayahId?: string | null;
    completeOnly?: boolean;
    downloadedUnitSurahs?: ReadonlySet<string>;
    downloadedReciterIds?: ReadonlySet<string>;
    downloadedOnly?: boolean;
    rewayaAliases?: Readonly<Record<string, string>>;
  },
): Rewayat[] {
  const {
    surahId,
    rewayahId,
    completeOnly,
    downloadedOnly,
    downloadedUnitSurahs,
    downloadedReciterIds,
    rewayaAliases,
  } = criteria;

  return reciter.rewayat.filter(rewaya => {
    const surahs = surahIdSet(rewaya);
    if (surahId !== undefined && !surahs.has(surahId)) return false;
    if (
      rewayahId &&
      canonicalRewayaValue(rewaya.name, rewayaAliases) !== rewayahId
    ) {
      return false;
    }
    if (completeOnly && surahs.size < FULL_QURAN_SURAH_COUNT) return false;
    if (downloadedOnly) {
      if (downloadedUnitSurahs && downloadedUnitSurahs.size > 0) {
        if (surahId !== undefined) {
          if (!downloadedUnitSurahs.has(`${rewaya.id}:${surahId}`)) {
            return false;
          }
        } else {
          // Any downloaded surah in this specific rewayat entry.
          let hasOne = false;
          for (const key of downloadedUnitSurahs) {
            if (key.startsWith(`${rewaya.id}:`)) {
              hasOne = true;
              break;
            }
          }
          if (!hasOne) return false;
        }
      } else if (downloadedReciterIds) {
        if (!downloadedReciterIds.has(reciter.id)) return false;
      } else {
        return false;
      }
    }
    return true;
  });
}
