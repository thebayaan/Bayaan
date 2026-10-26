// @ai-generated
// Qariah (GitHub #557): when the queue ends, queue the next surah by the same
// reciter and rewayah. ExpoAudioProvider calls it at the end of a track, only
// when `branding.continueToNextSurah` is on and the queue has no next item.
import type {Rewayat, Reciter} from '@/data/reciterData';
import type {Track} from '@/types/audio';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {getReciterByIdSync, getSurahById} from '@/services/dataService';
import {generateSmartAudioUrl} from '@/utils/audioUtils';
import {getReciterArtwork} from '@/utils/artworkUtils';
import {useNetworkStore} from '@/store/networkStore';
import {nextSurahId} from './nextSurah';

/** The rewayah of the track; with no rewayah id, only a reciter's single rewayah. */
function rewayahOf(
  reciter: Reciter,
  rewayatId: string | undefined,
): Rewayat | undefined {
  if (rewayatId) return reciter.rewayat.find(r => r.id === rewayatId);
  return reciter.rewayat.length === 1 ? reciter.rewayat[0] : undefined;
}

/**
 * Appends the next surah by the reciter and rewayah of the last queue item.
 * Returns true when it appended a track; the caller then skips to it.
 *
 * Returns false (the player stops, as before) when the current track is not
 * the last queue item (a real queue item plays first), when it is an upload
 * or has no surah, when the catalog does not know the reciter or the rewayah,
 * after the rewayah's last surah, and offline when the next surah is not
 * downloaded.
 */
export async function queueNextSurah(): Promise<boolean> {
  const {queue, addToQueue} = usePlayerStore.getState();
  const last = queue.tracks[queue.currentIndex];
  if (!last || queue.currentIndex !== queue.tracks.length - 1) return false;
  if (last.isUserUpload || !last.surahId) return false;

  const reciter = getReciterByIdSync(last.reciterId);
  if (!reciter) return false;
  const rewayah = rewayahOf(reciter, last.rewayatId);
  if (!rewayah) return false;

  const queued = new Set(
    queue.tracks
      .filter(
        t =>
          !t.isUserUpload &&
          t.reciterId === reciter.id &&
          rewayahOf(reciter, t.rewayatId)?.id === rewayah.id,
      )
      .map(t => Number(t.surahId)),
  );
  const next = nextSurahId(
    Number(last.surahId),
    rewayah.surah_list ?? [],
    queued,
  );
  if (next === null) return false;
  const surah = getSurahById(next);
  if (!surah) return false;

  let url: string;
  try {
    url = generateSmartAudioUrl(reciter, String(next), rewayah.id);
  } catch {
    // generateAudioUrl() throws when the rewayah is not in the catalog.
    return false;
  }
  // Offline, a stream cannot play: stop, as at the end of the queue, and do not queue (and persist) a
  // surah that cannot play. A downloaded next surah (a local file) still plays.
  if (!useNetworkStore.getState().isOnline && /^https?:/.test(url)) {
    return false;
  }

  const track: Track = {
    id: `${reciter.id}:${next}`,
    url,
    title: surah.name,
    artist: reciter.name,
    reciterId: reciter.id,
    artwork: getReciterArtwork(reciter),
    surahId: String(next),
    reciterName: reciter.name,
    rewayatId: rewayah.id,
  };
  // No await before this point: the queue that was read is the queue that grows.
  await addToQueue([track]);
  return true;
}
