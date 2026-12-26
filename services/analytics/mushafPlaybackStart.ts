// @ai-generated
import {findReciterForRewayat} from '@/utils/mushafAudioUtils';
import {analyticsService} from './AnalyticsService';
import {qfAnalytics} from './qf';
import {formatPlaybackSpeed} from './qf/qfListening';

// The reader has its own speed and must not replace the main player's
// paused track or open a listening segment on that player's clock.
export function trackMushafPlaybackStart(
  surah: number,
  rewayatId: string,
  source: 'mushaf' | 'autoplay',
  positionMs: number,
  rate: number,
): void {
  const match = findReciterForRewayat(rewayatId);
  if (!match) return;
  const {reciter} = match;
  qfAnalytics.track('audio_playback_started', {
    surah_number: surah,
    recitation_id: reciter.id,
    rewayah_id: rewayatId,
    source,
    position_seconds: Math.max(0, Math.round(positionMs / 1000)),
    playback_speed: formatPlaybackSpeed(rate),
  });
  analyticsService.trackPlaybackStarted({
    surah_id: surah,
    reciter_id: reciter.id,
    reciter_name: reciter.name,
    rewayah_id: rewayatId,
    source,
    position_ms: positionMs,
  });
}
