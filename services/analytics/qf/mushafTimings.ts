// @ai-generated
import type {ListenTrack} from '../ListenSession';
import type {RangeOf} from './listeningRange';

/**
 * The verse timings of the surah loaded in the mushaf reader's audio bar,
 * for the range of its listening time. Set by services/analytics/
 * mushafListening.ts when a surah loads; kept small so the facade can
 * import it without the audio code.
 */
let current: {track: ListenTrack; rangeOf: RangeOf} | null = null;

export function setMushafTimings(
  timings: {track: ListenTrack; rangeOf: RangeOf} | null,
): void {
  current = timings;
}

export function mushafRangeOf(track: ListenTrack): RangeOf | undefined {
  return current?.track === track ? current.rangeOf : undefined;
}
