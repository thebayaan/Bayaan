// @ai-generated
// Qariah (GitHub #557): the surah that plays when the queue ends. A pure
// function with no store import, so Jest can test it without expo-audio. The
// store binding is `queueNextSurah.ts`.

/**
 * The next surah after `currentSurah` that the rewayah has and that the queue
 * does not hold yet, or null after the rewayah's last surah.
 *
 * - A surah that is not in `available` (the rewayah's `surah_list`) is skipped.
 * - A surah in `queued` is skipped: the queue already played it. Without this,
 *   a queue that wraps (the reciter profile queues surah 78 to 114, then 1 to
 *   77) would play 78 to 114 again after 77.
 * - The order of `available` does not matter; null and non-integer entries
 *   are ignored.
 */
export function nextSurahId(
  currentSurah: number,
  available: readonly (number | null)[],
  queued: ReadonlySet<number> = new Set(),
): number | null {
  let next: number | null = null;
  for (const id of available) {
    if (typeof id !== 'number' || !Number.isInteger(id)) continue;
    if (id <= currentSurah || queued.has(id)) continue;
    if (next === null || id < next) next = id;
  }
  return next;
}
