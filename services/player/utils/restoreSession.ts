import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {
  getAvailableSurahsForRewayat,
  getReciterByIdSync,
  getSurahById,
} from '@/services/dataService';
import {Surah} from '@/data/surahData';
import {generateSmartAudioUrl} from '@/utils/audioUtils';
import {getReciterArtwork} from '@/utils/artworkUtils';
import {expoAudioService} from '@/services/audio/ExpoAudioService';
import {Track} from '@/types/audio';
import {useUploadsStore} from '@/store/uploadsStore';
import {createUserUploadTrack} from '@/utils/track';

/**
 * Waits for playerStore to finish hydrating from AsyncStorage.
 * Returns immediately if already hydrated. Falls back after a timeout
 * to prevent the splash screen from hanging indefinitely on Android
 * where AsyncStorage (SQLite-backed) can be slow or miss the event.
 */
function waitForPlayerStoreHydration(timeoutMs = 3000): Promise<void> {
  return new Promise(resolve => {
    if (usePlayerStore.persist.hasHydrated()) {
      resolve();
      return;
    }

    let settled = false;
    const settle = () => {
      if (settled) return;
      settled = true;
      // @ai Clear the timer, so a fast hydration leaves no 3 s timer behind.
      clearTimeout(timer);
      resolve();
    };

    const timer = setTimeout(() => {
      if (__DEV__ && !settled) {
        console.warn(
          `[RestoreSession] playerStore hydration timed out after ${timeoutMs}ms, continuing`,
        );
      }
      settle();
    }, timeoutMs);

    const unsub = usePlayerStore.persist.onFinishHydration(() => {
      unsub();
      settle();
    });
  });
}

/**
 * Phase 1: Populates the player store queue and playback state from
 * persisted recentTracks[0]. This makes the floating player render
 * immediately showing the last track. Does NOT load audio.
 * @ai When recentTracks cannot rebuild the queue, the restore keeps the
 * persisted queue instead (restorePersistedQueue, TECH_DEBT #271).
 *
 * Phase 2: Loads the audio source and seeks to the saved position
 * so that tapping play works. Run this after app is ready.
 */
export async function restoreSession(): Promise<void> {
  try {
    // Wait for playerStore to hydrate from AsyncStorage so we can read
    // the persisted queue (important for upload tracks).
    await waitForPlayerStoreHydration();

    const persistedState = usePlayerStore.getState();
    const persistedTrack =
      persistedState.queue.tracks[persistedState.queue.currentIndex];

    // Upload tracks aren't tracked in recentlyPlayedStore, so restore from
    // the persisted playerStore queue directly.
    if (persistedTrack?.isUserUpload) {
      restorePersistedQueue(); // @ai
      return;
    }

    const recentTracks = useRecentlyPlayedStore.getState().recentTracks;
    // @ai No recent track to rebuild the queue from (TECH_DEBT #271). A play
    // from a playlist, from the downloads list or from a surah link writes no
    // recent track, and the user can clear the recent tracks. The persisted
    // queue can still hold a track, and the mini player shows it.
    if (recentTracks.length === 0) {
      restorePersistedQueue(); // @ai
      return;
    }

    const recent = recentTracks[0];

    // Handle upload entry in recentlyPlayedStore
    if (recent.isUserUpload && recent.userRecitationId) {
      const recitation = useUploadsStore
        .getState()
        .recitations.find(r => r.id === recent.userRecitationId);
      if (recitation) {
        const uploadTrack = createUserUploadTrack(recitation);
        const startPosition = recent.progress * recent.duration;

        const playerStore = usePlayerStore.getState();
        playerStore.updateQueueState({tracks: [uploadTrack], currentIndex: 0});
        playerStore.updatePlaybackState({
          position: startPosition,
          duration: recent.duration,
          state: 'paused',
        });

        if (__DEV__) {
          console.log('[RestoreSession] Restored upload from recentTracks', {
            title: uploadTrack.title,
            position: Math.round(startPosition),
          });
        }

        loadAudioInBackground(uploadTrack.url, startPosition);
        return;
      }
      // @ai The upload file was deleted, so the recent track cannot rebuild
      // the queue. Restore the persisted queue instead (TECH_DEBT #271).
      restorePersistedQueue();
      return;
    }

    const {reciter, surah, rewayatId, progress, duration} = recent;
    const startPosition = progress * duration;

    // Build the full queue for auto-advance
    const availableSurahIds = await getAvailableSurahsForRewayat(rewayatId);
    const allSurahs = availableSurahIds
      .map(id => getSurahById(id))
      .filter((s): s is Surah => s !== undefined);

    const startIndex = allSurahs.findIndex(s => s.id === surah.id);
    const artwork = getReciterArtwork(reciter);

    let tracks: Track[];
    if (startIndex !== -1 && allSurahs.length > 0) {
      const reorderedSurahs = [
        allSurahs[startIndex],
        ...allSurahs.slice(startIndex + 1),
        ...allSurahs.slice(0, startIndex),
      ];
      tracks = reorderedSurahs.map(s => ({
        id: `${reciter.id}:${s.id}`,
        url: generateSmartAudioUrl(reciter, s.id.toString(), rewayatId),
        title: s.name,
        artist: reciter.name,
        reciterId: reciter.id,
        artwork,
        surahId: s.id.toString(),
        reciterName: reciter.name,
        rewayatId,
      }));
    } else {
      // Fallback: single track
      tracks = [
        {
          id: `${reciter.id}:${surah.id}`,
          url: generateSmartAudioUrl(reciter, surah.id.toString(), rewayatId),
          title: surah.name,
          artist: reciter.name,
          reciterId: reciter.id,
          artwork,
          surahId: surah.id.toString(),
          reciterName: reciter.name,
          rewayatId,
        },
      ];
    }

    // Phase 1: Populate store state (floating player renders immediately)
    const playerStore = usePlayerStore.getState();
    playerStore.updateQueueState({tracks, currentIndex: 0});
    playerStore.updatePlaybackState({
      position: startPosition,
      duration,
      state: 'paused',
    });

    if (__DEV__) {
      console.log('[RestoreSession] Phase 1: Store populated', {
        reciter: reciter.name,
        surah: surah.name,
        position: Math.round(startPosition),
        queueSize: tracks.length,
      });
    }

    // Phase 2: Load audio source in background (non-blocking)
    loadAudioInBackground(tracks[0].url, startPosition);
  } catch (error) {
    console.error('[RestoreSession] Error restoring session:', error);
  }
}

// @ai-start
/**
 * Restores the persisted playerStore queue as the session (TECH_DEBT #271).
 *
 * The store hydrates this queue before the restore runs, and the mini player
 * shows its current track at once. The restore must load a source for that
 * track. If it does not, a tap on Play shows Pause and no audio plays. So
 * each restore path that does not replace the queue calls this function.
 *
 * It keeps the user's queue (for example a playlist) and its current track,
 * and loads that track at the saved position. With no current track it does
 * nothing, and the app shows no player.
 */
function restorePersistedQueue(): void {
  const playerStore = usePlayerStore.getState();
  const {tracks, currentIndex} = playerStore.queue;
  if (!tracks[currentIndex]) return;

  const freshTracks = tracks.map(withCurrentUrl);
  const track = freshTracks[currentIndex];
  const startPosition =
    playerStore.playback.position > 0 ? playerStore.playback.position : 0;

  playerStore.updateQueueState({tracks: freshTracks});
  playerStore.updatePlaybackState({
    state: 'paused',
    position: startPosition,
    duration: playerStore.playback.duration,
  });

  if (__DEV__) {
    console.log('[RestoreSession] Restored the persisted queue', {
      title: track.title,
      position: Math.round(startPosition),
      queueSize: freshTracks.length,
    });
  }

  loadAudioInBackground(track.url, startPosition);
}

/**
 * Builds the URL of a persisted track again from its identity, as the play
 * paths do. A persisted URL can be out of date: iOS can move the app
 * container on an update (see createDownloadedTrack), and the user can add
 * or delete a download. When the identity does not resolve (the reciter or
 * the rewayah left the catalog, or the upload was deleted), the track keeps
 * its persisted URL.
 */
function withCurrentUrl(track: Track): Track {
  try {
    if (track.isUserUpload) {
      const recitation = useUploadsStore
        .getState()
        .recitations.find(r => r.id === track.userRecitationId);
      return recitation
        ? {...track, url: createUserUploadTrack(recitation).url}
        : track;
    }
    const reciter = getReciterByIdSync(track.reciterId);
    if (!reciter || !track.surahId) return track;
    return {
      ...track,
      url: generateSmartAudioUrl(reciter, track.surahId, track.rewayatId),
    };
  } catch {
    // generateAudioUrl() throws when the rewayah is not in the catalog.
    return track;
  }
}
// @ai-end

/**
 * @ai True while the restore still owns the player. Two conditions:
 * - the queue's current track is still the restored track, and
 * - the ExpoAudioService load generation is still `expectedGeneration`.
 *
 * loadTrack() can wait for the player on a cold start
 * (planning/boot-restore-player-order-plan.md). A user pick in that window
 * starts a newer load, and Settings -> Clear cache runs cleanup(). Both move
 * the generation. The generation check is necessary because the user can
 * pick the SAME surah: the URL check alone then stays true, and the restore
 * would seek the user's track. The check uses the generation, not the store
 * playback state, because the provider can set 'buffering' during a normal
 * restore load, and a state check would then skip a real resume.
 */
function restoreStillOwnsPlayer(
  url: string,
  expectedGeneration: number,
): boolean {
  const {queue} = usePlayerStore.getState();
  return (
    queue.tracks[queue.currentIndex]?.url === url &&
    expoAudioService.getLoadGeneration() === expectedGeneration
  );
}

/** Loads the audio source and seeks to position. Runs after store is populated. */
function loadAudioInBackground(url: string, startPosition: number) {
  // @ai The load generation when the restore scheduled its load. A load or a
  // cleanup() after this point belongs to newer work.
  const scheduledGeneration = expoAudioService.getLoadGeneration();
  // Use setTimeout to defer off the critical startup path
  setTimeout(async () => {
    try {
      // Newer work started before the timer fired: do not start a load.
      if (!restoreStillOwnsPlayer(url, scheduledGeneration)) return;
      await expoAudioService.loadTrack(url);
      // loadTrack() increments the generation once. Any other change means
      // newer work started during the load: do not seek over it.
      if (!restoreStillOwnsPlayer(url, scheduledGeneration + 1)) return;
      if (startPosition > 0) {
        await expoAudioService.seekTo(startPosition);
      }
      if (__DEV__) {
        console.log('[RestoreSession] Phase 2: Audio loaded and seeked');
      }
    } catch (error) {
      // Non-fatal — user can still tap the card to replay
      if (__DEV__) {
        console.debug('[RestoreSession] Background audio load failed:', error);
      }
    }
  }, 100);
}
