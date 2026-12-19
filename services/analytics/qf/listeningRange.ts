// @ai-generated
import {useTimestampStore} from '@/store/timestampStore';
import {getRegisteredTimingNumbering} from '@/utils/timestampNumbering';
import type {ListenTrack} from '../ListenSession';

/** Intersect the file interval with actual verses, not the intro or silence.
 * Follow Along resolves each timing entry to one or more Hafs keys. */
export function listeningRange(
  track: ListenTrack,
  startMs: number,
  endMs: number,
): string | undefined {
  const {currentTimestampKey, currentSurahTimestamps: entries} =
    useTimestampStore.getState();
  if (
    !entries ||
    endMs <= startMs ||
    currentTimestampKey !== `${track.rewayahId}-${track.surahId}`
  )
    return;
  const numbering = getRegisteredTimingNumbering(entries);
  if (!numbering || numbering === 'pending' || numbering.mode === 'disabled')
    return;
  let first: string | undefined;
  let last: string | undefined;
  for (const entry of entries) {
    if (entry.timestampFrom >= endMs) break;
    if (entry.timestampTo <= startMs) continue;
    const keys = numbering.hafsKeysForEntry(entry.ayahNumber);
    if (!keys.length) continue;
    first ??= keys[0];
    last = keys[keys.length - 1];
  }
  return first && last ? `${first}-${last}` : undefined;
}
