// @ai-generated
// Qariah (Sprint 48): the cards of the "Newly Added" Listen row.
import type {NewlyAddedRecitation} from '@/data/reciterCollections';

/** The most cards in the row. */
export const NEWLY_ADDED_ROW_LIMIT = 20;

/**
 * The most cards for one reciter. One new reciter with many surahs must not
 * fill the row (tester feedback #555 asked for mixed reciters).
 */
export const NEWLY_ADDED_PER_RECITER = 3;

/**
 * Takes the recitations in the order given (newest first from
 * `getNewlyAddedRecitations`), skips a recitation when its reciter already
 * has `perReciter` cards, and stops at `limit` cards. The order of the
 * cards that it keeps does not change.
 */
export function selectNewlyAddedRow(
  recitations: readonly NewlyAddedRecitation[],
  limit: number = NEWLY_ADDED_ROW_LIMIT,
  perReciter: number = NEWLY_ADDED_PER_RECITER,
): NewlyAddedRecitation[] {
  const row: NewlyAddedRecitation[] = [];
  const perReciterCount = new Map<string, number>();
  for (const recitation of recitations) {
    if (row.length >= limit) break;
    const count = perReciterCount.get(recitation.reciter.id) ?? 0;
    if (count >= perReciter) continue;
    perReciterCount.set(recitation.reciter.id, count + 1);
    row.push(recitation);
  }
  return row;
}

/** A stable key for one recitation. */
export function newlyAddedRecitationKey(recitation: NewlyAddedRecitation) {
  return `${recitation.reciter.id}|${recitation.rewayah.id}|${recitation.surah}`;
}
