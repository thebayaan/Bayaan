// @ai-generated
/**
 * Quran Foundation actions of the mushaf reader's audio bar: the
 * recitation (Bayaan reciter of the rewayah loaded, surah) and the verse
 * being recited, read from the mushaf player store when the action happens.
 * Nothing is sent when no reciter is known for the loaded rewayah.
 */
import {findReciterForRewayat} from '@/utils/mushafAudioUtils';
import {qfAction, qfAyahKey} from './qf/qfAction';
import {formatPlaybackSpeed} from './qf/qfListening';
import type {QfEventProps} from './qf/qfEventCatalog';

type MushafAudioAction =
  | 'mushaf_audio_paused'
  | 'mushaf_audio_resumed'
  | 'mushaf_audio_stopped'
  | 'mushaf_audio_ayah_skipped'
  | 'mushaf_audio_repeat_set';

type Common = 'surah_number' | 'recitation_id' | 'rewayah_id' | 'ayah_key';

/** The bar's recitation and verse now, or null when there is none. */
export function mushafAudioNow(): {
  surah_number: number;
  recitation_id: string;
  rewayah_id: string;
  ayah_key: string;
} | null {
  try {
    const {useMushafPlayerStore} =
      require('@/store/mushafPlayerStore') as typeof import('@/store/mushafPlayerStore');
    const {rewayatId, currentSurah, currentVerseKey} =
      useMushafPlayerStore.getState();
    if (!rewayatId || !currentSurah) return null;
    const match = findReciterForRewayat(rewayatId);
    if (!match) return null;
    return {
      surah_number: currentSurah,
      recitation_id: match.reciter.id,
      rewayah_id: rewayatId,
      ayah_key: currentVerseKey ?? `${currentSurah}:1`,
    };
  } catch {
    return null;
  }
}

export function mushafAudioAction<N extends MushafAudioAction>(
  name: N,
  extra: Omit<QfEventProps[N], Common>,
  now = mushafAudioNow(),
): void {
  if (now) qfAction(name, {...now, ...extra} as QfEventProps[N]);
}

/** A repeat range chosen for the bar (the repeat or audio options sheet). */
export function mushafRepeatSet(
  rewayatId: string | null,
  firstKey: string,
  lastKey: string,
  verseRepeatCount: number,
  rangeRepeatCount: number,
): void {
  const match = rewayatId ? findReciterForRewayat(rewayatId) : undefined;
  if (!match || !rewayatId) return;
  qfAction('mushaf_audio_repeat_set', {
    surah_number: Number(firstKey.split(':')[0]),
    recitation_id: match.reciter.id,
    rewayah_id: rewayatId,
    ayah_key: qfAyahKey(firstKey),
    end_ayah_key: qfAyahKey(lastKey),
    verse_repeat_count: verseRepeatCount,
    range_repeat_count: rangeRepeatCount,
  });
}

/** Another reciter chosen for the bar. */
export function mushafReciterSelected(rewayatId: string): void {
  const match = findReciterForRewayat(rewayatId);
  if (match)
    qfAction('reciter_selected', {
      recitation_id: match.reciter.id,
      player: 'mushaf',
    });
}

/** The bar's speed changed by the person (sync restores send nothing). */
export function mushafSpeedChanged(previous: number, next: number): void {
  if (previous === next) return;
  qfAction('audio_speed_changed', {
    playback_speed: formatPlaybackSpeed(next),
    previous_speed: formatPlaybackSpeed(previous),
    player: 'mushaf',
  });
}
