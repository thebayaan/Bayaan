/**
 * ExpoAudioProvider - React provider that bridges expo-audio to the store
 *
 * This provider:
 * 1. Creates and manages the expo-audio player instance
 * 2. Connects the player to ExpoAudioService
 * 3. Uses useAudioPlayerStatus to get reactive updates
 * 4. Updates the playerStore with progress/state changes
 * 5. Handles track end (didJustFinish) to auto-advance to next track
 *
 * Must be mounted at the app root level for audio to work.
 */

import React, {useEffect, useRef, useCallback} from 'react';
import {AppState, Platform} from 'react-native';
import {useAudioPlayer, useAudioPlayerStatus} from 'expo-audio';
import {expoAudioService} from './ExpoAudioService';
import {lockScreenService} from './LockScreenService';
import {ambientAudioService} from './AmbientAudioService';
import {audioCoordinator} from './AudioCoordinator';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {useAmbientStore} from '@/store/ambientStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {mushafAudioService} from './MushafAudioService';
import {
  markPlaybackActive,
  updatePlaybackPosition,
  clearPlaybackActive,
} from '@/services/diagnostics/playbackSentinel';

// Throttle interval for progress updates — wider on Android to reduce re-renders
const PROGRESS_UPDATE_INTERVAL = Platform.OS === 'android' ? 2000 : 1000;
const PROGRESS_PERSIST_INTERVAL = 10000;

interface ExpoAudioProviderProps {
  children: React.ReactNode;
}

export function ExpoAudioProvider({children}: ExpoAudioProviderProps) {
  // Create the audio player instance
  const player = useAudioPlayer(null);

  // Get reactive status updates
  const status = useAudioPlayerStatus(player);

  // Refs for tracking state
  const lastProgressUpdate = useRef(0);
  const lastPersistedAt = useRef(0);
  const lastPersistedProgress = useRef(0);
  const latestStatusRef = useRef({
    isLoaded: false,
    currentTime: 0,
    duration: 0,
  });
  const isHandlingTrackEnd = useRef(false);
  const wasPlaying = useRef(false);
  // @ai REPORT-ONLY playback-kill sentinel arm-state (#54/#104). Tracked
  // separately from `wasPlaying` because `wasPlaying` flips to false on a
  // mid-play BUFFERING tick — so a user pause that lands after a rebuffer
  // would otherwise leave the sentinel armed and false-report a kill. This
  // ref arms once on entering playing and disarms on the first
  // non-playing/non-buffering state, regardless of buffering churn.
  const playbackSentinelArmed = useRef(false);

  // Analytics refs
  const playbackStartTimeRef = useRef(0);
  const accumulatedListenMsRef = useRef(0);
  const lastTrackIdRef = useRef<string | null>(null);
  const hasFiredStartedRef = useRef(false);

  // Get store actions
  const updatePlaybackState = usePlayerStore(
    state => state.updatePlaybackState,
  );
  const skipToNext = usePlayerStore(state => state.skipToNext);

  const persistCurrentProgress = useCallback(
    (position: number, duration: number, force = false) => {
      if (duration <= 0 || position < 0) return;

      const store = usePlayerStore.getState();
      const currentTrack = store.queue.tracks[store.queue.currentIndex];
      if (!currentTrack) return;

      const progress = Math.max(0, Math.min(1, position / duration));
      const now = Date.now();
      const progressDelta = Math.abs(progress - lastPersistedProgress.current);
      const elapsed = now - lastPersistedAt.current;

      // Avoid writing every second; persist meaningful progress or forced events.
      if (
        !force &&
        elapsed < PROGRESS_PERSIST_INTERVAL &&
        progressDelta < 0.01
      ) {
        return;
      }

      if (currentTrack.isUserUpload && currentTrack.userRecitationId) {
        // Upload track — update via upload-specific progress path
        useRecentlyPlayedStore
          .getState()
          .updateUploadProgress(
            currentTrack.userRecitationId,
            progress,
            duration,
          );
      } else if (currentTrack.reciterId && currentTrack.surahId) {
        // System reciter track
        useRecentlyPlayedStore
          .getState()
          .updateProgress(
            currentTrack.reciterId,
            parseInt(currentTrack.surahId, 10),
            progress,
            duration,
          );
      }

      // Always update playerStore playback position (persisted for all tracks)
      store.updatePlaybackState({position, duration});

      lastPersistedAt.current = now;
      lastPersistedProgress.current = progress;
    },
    [],
  );

  // Connect player to service on mount
  useEffect(() => {
    const initializePlayer = async () => {
      try {
        // Initialize the audio service
        await expoAudioService.initialize();

        // Connect the player instance to the service
        expoAudioService.setPlayer(player);

        // Start lock screen sync after player is connected
        await lockScreenService.startSync();

        // Sprint 24 S24.1 (FB-1) — request POST_NOTIFICATIONS on Android
        // 13+ so the expo-audio AudioControlsService can post its media
        // notification, which is required to keep the foreground service
        // alive when the app is backgrounded on aggressive OEMs (Samsung
        // One UI 6.1, OnePlus, Xiaomi). Without the permission Samsung
        // kills the service within seconds of home-button and audio
        // stops. expo-notifications is already a project dep; dynamic
        // import keeps initial-bundle weight off iOS where this is a
        // no-op. Fire-and-forget — the audio path doesn't depend on
        // the result, and the OS prompt is one-shot per install.
        if (Platform.OS === 'android') {
          import('expo-notifications')
            .then(Notifications =>
              Notifications.getPermissionsAsync().then(({status}) => {
                if (status === 'granted') return;
                return Notifications.requestPermissionsAsync({
                  android: {
                    allowAlert: true,
                    allowBadge: false,
                    allowSound: false,
                  },
                });
              }),
            )
            .catch(err => {
              if (__DEV__) {
                console.log(
                  '[ExpoAudioProvider] POST_NOTIFICATIONS request failed (non-fatal):',
                  err,
                );
              }
            });
        }

        if (__DEV__)
          console.log('[ExpoAudioProvider] Player connected to service');
      } catch (error) {
        console.error('[ExpoAudioProvider] Failed to initialize:', error);
      }
    };

    initializePlayer();

    // Cleanup on unmount
    return () => {
      lockScreenService.stopSync();
      if (__DEV__) console.log('[ExpoAudioProvider] Unmounting, cleaning up');
    };
  }, [player]);

  // Merged progress + playback state effect (throttled)
  useEffect(() => {
    if (!status.isLoaded) return;

    const now = Date.now();
    const shouldUpdateProgress =
      now - lastProgressUpdate.current >= PROGRESS_UPDATE_INTERVAL;

    // Throttled position/duration update
    if (shouldUpdateProgress) {
      lastProgressUpdate.current = now;
      updatePlaybackState({
        position: status.currentTime,
        duration: status.duration,
        buffering: status.isBuffering,
      });

      if (status.playing) {
        persistCurrentProgress(status.currentTime, status.duration);

        // Update meaningful listen tracker (currentTime is in seconds)
        analyticsService.updatePlaybackProgress(
          Math.round(status.currentTime * 1000),
        );

        // @ai REPORT-ONLY playback-kill sentinel (#54/#104): refresh where the
        // audio currently is, so a process death reports the position it died
        // at. Already inside the throttled progress path — one tiny sync MMKV
        // write per tick.
        updatePlaybackPosition(status.currentTime);
      }
    }

    // Detect track changes for analytics
    const trackStore = usePlayerStore.getState();
    const currentTrack =
      trackStore.queue.tracks[trackStore.queue.currentIndex] ?? null;
    const currentTrackId = currentTrack?.id ?? null;

    if (currentTrackId !== lastTrackIdRef.current) {
      // Track changed — reset accumulated listen time
      accumulatedListenMsRef.current = 0;
      playbackStartTimeRef.current = 0;
      hasFiredStartedRef.current = false;
      lastTrackIdRef.current = currentTrackId;
    }

    // Fire playback_started and set track duration when a new track starts playing
    if (
      currentTrack &&
      !currentTrack.isUserUpload &&
      currentTrack.surahId &&
      status.playing &&
      status.duration > 0 &&
      !hasFiredStartedRef.current
    ) {
      hasFiredStartedRef.current = true;
      playbackStartTimeRef.current = Date.now();

      analyticsService.setTrackDuration(
        Math.round(status.duration * 1000),
        parseInt(currentTrack.surahId, 10),
        currentTrack.reciterId,
        currentTrack.reciterName,
        currentTrack.rewayatId ?? '',
      );

      analyticsService.trackPlaybackStarted({
        surah_id: parseInt(currentTrack.surahId, 10),
        reciter_id: currentTrack.reciterId,
        reciter_name: currentTrack.reciterName,
        rewayah_id: currentTrack.rewayatId ?? '',
        source: 'queue',
        position_ms: Math.round(status.currentTime * 1000),
      });
    }

    // Playback state mapping (always check, not throttled)
    let state: 'playing' | 'paused' | 'buffering' | 'ready' = 'ready';
    if (status.isBuffering) {
      state = 'buffering';
    } else if (status.playing) {
      state = 'playing';
    } else {
      state = 'paused';
    }

    const currentState = usePlayerStore.getState().playback.state;
    if (currentState !== state && currentState !== 'loading') {
      // When main player starts playing, coordinate with mushaf player
      if (state === 'playing' && currentState !== 'playing') {
        audioCoordinator.mainWillPlay();

        // Re-apply playback rate after interruptions (calls, alarms, etc.)
        // The OS resets the native player's rate to 1.0 but the store keeps
        // the user's chosen rate — sync them back up.
        const storedRate = usePlayerStore.getState().playback.rate;
        if (storedRate !== 1 && player.playbackRate !== storedRate) {
          expoAudioService.setRate(storedRate);
        }
      }

      updatePlaybackState({state});

      // Analytics: track play/pause transitions for non-user-upload tracks
      const analyticsTrack =
        trackStore.queue.tracks[trackStore.queue.currentIndex];
      if (
        analyticsTrack &&
        !analyticsTrack.isUserUpload &&
        analyticsTrack.surahId
      ) {
        const surahId = parseInt(analyticsTrack.surahId, 10);

        if (state === 'playing' && currentState === 'paused') {
          // Resumed from pause
          playbackStartTimeRef.current = Date.now();
          analyticsService.trackPlaybackResumed({
            surah_id: surahId,
            reciter_id: analyticsTrack.reciterId,
            reciter_name: analyticsTrack.reciterName,
            position_ms: Math.round(status.currentTime * 1000),
          });
        } else if (
          state === 'paused' &&
          wasPlaying.current &&
          playbackStartTimeRef.current > 0
        ) {
          // Paused from playing — calculate listened time
          const sessionMs = Date.now() - playbackStartTimeRef.current;
          accumulatedListenMsRef.current += sessionMs;
          analyticsService.trackPlaybackPaused({
            surah_id: surahId,
            reciter_id: analyticsTrack.reciterId,
            reciter_name: analyticsTrack.reciterName,
            position_ms: Math.round(status.currentTime * 1000),
            listened_ms: sessionMs,
          });
          playbackStartTimeRef.current = 0;
        }
      }

      // Save progress when pausing (to capture final position)
      if (state === 'paused' && wasPlaying.current && status.duration > 0) {
        persistCurrentProgress(status.currentTime, status.duration, true);
      }
    }

    // @ai REPORT-ONLY playback-kill sentinel (#54's user symptom / #104):
    // keep a synchronous MMKV record while audio is audibly playing; clear it
    // when JS observes the stop. If the process dies with the record still set
    // (OEM task killer, swipe-away from recents, crash mid-playback), the NEXT
    // launch reports `playback-killed-in-background` — today that death is a
    // silent absence of events. Buffering does NOT disarm (a mid-buffer kill is
    // still a mid-playback kill); the first non-playing/non-buffering state
    // does. Does not alter playback.
    if (status.playing) {
      if (!playbackSentinelArmed.current) {
        playbackSentinelArmed.current = true;
        markPlaybackActive({
          surahId: currentTrack?.surahId ?? null,
          reciterId: currentTrack?.reciterId ?? null,
          reciterName: currentTrack?.reciterName ?? null,
          positionSec: status.currentTime,
        });
      }
    } else if (!status.isBuffering && playbackSentinelArmed.current) {
      playbackSentinelArmed.current = false;
      clearPlaybackActive();
    }

    wasPlaying.current = status.playing;
  }, [
    status.currentTime,
    status.duration,
    status.isLoaded,
    status.isBuffering,
    status.playing,
    updatePlaybackState,
    persistCurrentProgress,
  ]);

  // Keep latest status in refs for background persistence events.
  useEffect(() => {
    latestStatusRef.current = {
      isLoaded: status.isLoaded,
      currentTime: status.currentTime,
      duration: status.duration,
    };
  }, [status.isLoaded, status.currentTime, status.duration]);

  // Persist playback progress when app goes to background/inactive.
  useEffect(() => {
    const subscription = AppState.addEventListener('change', nextState => {
      if (nextState === 'active') return;
      const latest = latestStatusRef.current;
      if (!latest.isLoaded || latest.duration <= 0) return;
      persistCurrentProgress(latest.currentTime, latest.duration, true);
    });

    return () => {
      subscription.remove();
    };
  }, [persistCurrentProgress]);

  // Handle track end (didJustFinish)
  const handleTrackEnd = useCallback(async () => {
    if (isHandlingTrackEnd.current) {
      return;
    }

    isHandlingTrackEnd.current = true;
    if (__DEV__) console.log('[ExpoAudioProvider] Track ended');

    try {
      const store = usePlayerStore.getState();
      const {repeatMode} = store.settings;
      const {currentIndex, tracks} = store.queue;

      // Analytics: track completion
      const completedTrack = tracks[currentIndex];
      if (
        completedTrack &&
        !completedTrack.isUserUpload &&
        completedTrack.surahId
      ) {
        const sessionMs =
          playbackStartTimeRef.current > 0
            ? Date.now() - playbackStartTimeRef.current
            : 0;
        const totalListened = accumulatedListenMsRef.current + sessionMs;
        const durationMs = Math.round(latestStatusRef.current.duration * 1000);

        analyticsService.trackPlaybackCompleted({
          surah_id: parseInt(completedTrack.surahId, 10),
          reciter_id: completedTrack.reciterId,
          reciter_name: completedTrack.reciterName,
          duration_ms: durationMs,
          listened_ms: totalListened,
          completion_pct:
            durationMs > 0
              ? Math.round((totalListened / durationMs) * 100)
              : 100,
        });

        // Reset listen tracking refs
        playbackStartTimeRef.current = 0;
        accumulatedListenMsRef.current = 0;
      }

      if (repeatMode === 'track') {
        // Repeat current track
        if (__DEV__)
          console.log('[ExpoAudioProvider] Repeat mode: track - restarting');
        await expoAudioService.seekTo(0);
        await expoAudioService.play();
      } else if (currentIndex < tracks.length - 1 || repeatMode === 'queue') {
        // Auto-advance to next track
        if (__DEV__)
          console.log('[ExpoAudioProvider] Auto-advancing to next track');
        await skipToNext();
      } else {
        // End of queue, no repeat
        if (__DEV__) console.log('[ExpoAudioProvider] End of queue reached');
        updatePlaybackState({state: 'ended'});
      }
    } catch (error) {
      console.error('[ExpoAudioProvider] Error handling track end:', error);
    } finally {
      isHandlingTrackEnd.current = false;
    }
  }, [skipToNext, updatePlaybackState]);

  // Monitor for track end via didJustFinish
  useEffect(() => {
    // expo-audio sets didJustFinish to true when track completes
    if (status.didJustFinish) {
      handleTrackEnd();
    }
  }, [status.didJustFinish, handleTrackEnd]);

  // ========== AMBIENT SOUND SYNC ==========
  // Sync ambient playback with the active audio source (main or mushaf).
  // Ambient should pause when audio pauses, resume when audio plays,
  // and fade out when the queue ends.
  const prevAudioPlaying = useRef(false);

  // Subscribe to mushaf playback state for ambient sync
  const mushafPlaybackState = useMushafPlayerStore(s => s.playbackState);

  useEffect(() => {
    // Determine if any Quran audio source is currently playing
    const activeSource = audioCoordinator.getActiveSource();
    const isAudioPlaying =
      activeSource === 'mushaf'
        ? mushafPlaybackState === 'playing'
        : status.playing;
    const wasAudioPlaying = prevAudioPlaying.current;
    prevAudioPlaying.current = isAudioPlaying;

    // Only act on actual transitions
    if (isAudioPlaying === wasAudioPlaying) return;

    const {isEnabled, currentSound} = useAmbientStore.getState();
    if (!isEnabled || !currentSound) return;

    if (isAudioPlaying) {
      // Audio started playing -> resume ambient
      if (
        ambientAudioService.hasPlayer() &&
        !ambientAudioService.getIsPlaying()
      ) {
        ambientAudioService.play();
        if (__DEV__)
          console.log('[ExpoAudioProvider] Ambient resumed with audio');
      }
    } else {
      // Audio paused -> pause ambient
      if (ambientAudioService.getIsPlaying()) {
        ambientAudioService.pause();
        if (__DEV__)
          console.log('[ExpoAudioProvider] Ambient paused with audio');
      }
    }
  }, [status.playing, mushafPlaybackState]);

  // Handle queue end — fade out ambient when queue is done
  useEffect(() => {
    const currentState = usePlayerStore.getState().playback.state;
    if (currentState === 'ended') {
      const {isEnabled} = useAmbientStore.getState();
      if (isEnabled && ambientAudioService.getIsPlaying()) {
        ambientAudioService.fadeOut();
        if (__DEV__)
          console.log('[ExpoAudioProvider] Ambient fading out (queue ended)');
      }
    }
  }, [status.didJustFinish]);

  // Render children - this provider doesn't render any UI
  return <>{children}</>;
}

export default ExpoAudioProvider;
