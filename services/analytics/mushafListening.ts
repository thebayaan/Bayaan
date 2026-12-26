// @ai-generated
/**
 * Listening time of the mushaf reader's own audio bar (`audio_listening_time`
 * with `player: mushaf`), fed by MushafAudioService's player status through
 * the mushaf player store. The record follows the native player: it runs
 * while the player plays, ends at a pause, the surah's end, a speed change
 * and any jump in position (a verse repeat, next or previous verse), and is
 * sent every 60 seconds while it plays, as for the main player.
 */
import type {AyahTimestamp} from '@/types/timestamps';
import {findReciterForRewayat} from '@/utils/mushafAudioUtils';
import type {TimingNumbering} from '@/utils/timestampNumbering';
import type {ListenTrack} from './ListenSession';
import {qfAnalytics} from './qf';
import {timingsRangeOf} from './qf/listeningRange';
import {setMushafTimings} from './qf/mushafTimings';

let track: ListenTrack | null = null;
let playing = false;

function close(): void {
  if (!playing) return;
  playing = false;
  qfAnalytics.mushafListening?.segmentClosed();
}

/** A surah was loaded in the audio bar. */
export function mushafAudioLoaded(
  surah: number,
  rewayatId: string,
  timestamps: readonly AyahTimestamp[],
  numbering: TimingNumbering,
): void {
  close();
  const match = findReciterForRewayat(rewayatId);
  track = match
    ? {
        surahId: surah,
        reciterId: match.reciter.id,
        reciterName: match.reciter.name,
        rewayahId: rewayatId,
      }
    : null;
  const rangeOf = timingsRangeOf(timestamps, numbering);
  setMushafTimings(track && rangeOf ? {track, rangeOf} : null);
}

/** A status of the audio bar's player: playing (not buffering), position. */
export function mushafAudioStatus(
  isPlaying: boolean,
  positionMs: number,
): void {
  const listening = qfAnalytics.mushafListening;
  if (!listening || !track) return;
  listening.progress(positionMs);
  if (isPlaying && !playing) {
    playing = true;
    listening.segmentOpened(track);
  } else if (!isPlaying) {
    close();
  }
}

/** The audio bar's speed changed. */
export function mushafAudioRateChanged(rate: number): void {
  if (playing) qfAnalytics.mushafListening?.rateChanged(rate);
}

/** The audio bar stopped or released its player. */
export function mushafAudioStopped(): void {
  close();
}
