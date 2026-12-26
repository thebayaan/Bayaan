// @ai-generated
/**
 * The page edition in route params, pushes and links. Only IndoPak is ever
 * written: a page with no edition is a Madani page (page-edition decision 1,
 * stock-layout.md), so every Madani param, push and link stays exactly as it
 * was (page-edition decision 7).
 */
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {parseAnchorKey} from '@/services/mushaf/RewayahVerseUnits';

/** The page edition a param names: 'madani' or 'indopak' only. Anything
 *  else, an array (a repeated param) included, names none. */
export function parsePageEdition(value: unknown): PageEdition | undefined {
  return value === 'madani' || value === 'indopak' ? value : undefined;
}

/** The params that carry the edition: `{edition: 'indopak'}` for IndoPak,
 *  none for Madani or no edition. */
export function editionParams(edition?: PageEdition): {edition?: 'indopak'} {
  return edition === 'indopak' ? {edition: 'indopak'} : {};
}

/** The Hafs key ('S:A') of a Hafs key or a stored anchor ('S:A' or
 *  'S:A:W'), else null. Only the format and the surah are checked, not that
 *  the verse exists: '2:999' gives '2:999', and convertPage then takes the
 *  page that holds most of the words. */
export function hafsKeyOf(key?: string | null): string | null {
  if (!key) return null;
  const anchor = parseAnchorKey(key);
  return anchor ? `${anchor.surah}:${anchor.ayah}` : null;
}
