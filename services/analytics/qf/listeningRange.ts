// @ai-generated
import {useTimestampStore} from '@/store/timestampStore';
import type {AyahTimestamp} from '@/types/timestamps';
import {
  getRegisteredTimingNumbering,
  type TimingNumbering,
} from '@/utils/timestampNumbering';
import type {ListenTrack} from '../ListenSession';

/** The verses heard between two positions in the file, as `first-last`. */
export type RangeOf = (startMs: number, endMs: number) => string | undefined;

/**
 * The track's verse timings, while the timestamp store holds them. The
 * store follows the queue, so the caller keeps what this returns: the last
 * record of a track is sent when the queue has already moved on.
 */
export function listeningRangeOf(track: ListenTrack): RangeOf | undefined {
  const {currentTimestampKey, currentSurahTimestamps: entries} =
    useTimestampStore.getState();
  if (!entries || currentTimestampKey !== `${track.rewayahId}-${track.surahId}`)
    return;
  const numbering = getRegisteredTimingNumbering(entries);
  if (!numbering || numbering === 'pending') return;
  return timingsRangeOf(entries, numbering);
}

/**
 * The verses heard between two positions of a file with these timings:
 * the file interval intersected with actual verses, not the intro or
 * silence. Follow Along resolves each timing entry to one or more Hafs
 * keys. Undefined when the numbering is disabled.
 */
export function timingsRangeOf(
  entries: readonly AyahTimestamp[],
  numbering: TimingNumbering,
): RangeOf | undefined {
  if (numbering.mode === 'disabled') return;
  return (startMs, endMs) => {
    if (endMs <= startMs) return;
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
  };
}

/** The verses heard, from the timings the store holds now. */
export function listeningRange(
  track: ListenTrack,
  startMs: number,
  endMs: number,
): string | undefined {
  return listeningRangeOf(track)?.(startMs, endMs);
}
