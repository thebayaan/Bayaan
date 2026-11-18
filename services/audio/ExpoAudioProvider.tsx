/**
 * ExpoAudioProvider - React provider that bridges expo-audio to the store
 *
 * This provider:
 * 1. Owns the runtime's single expo-audio player instance (never released)
 * 2. Connects the player to ExpoAudioService
 * 3. Uses useAudioPlayerStatus to get reactive updates
 * 4. Updates the playerStore with progress/state changes
 * 5. Handles track end (didJustFinish) to auto-advance to next track
 *
 * Must be mounted at the app root level for audio to work.
 */

import {markPlayerReadyForWidgets} from '@/services/widgets/syncWidgets';
import React, {useEffect, useLayoutEffect, useRef, useCallback} from 'react';
import {AppState, Platform} from 'react-native';
// @ai Qariah: report-only playback telemetry, completed-play signal (S48.6).
import {usePlaybackObserver} from '@/services/diagnostics/playbackObserver';
import {notePlaybackCompleted} from '@/services/notifications/playbackEvents';
// @ai Qariah (#557): continue with the next surah at the end of the queue.
import branding from '@/config/branding';
import {queueNextSurah} from '@/services/player/utils/queueNextSurah';
import {AudioPlayer, createAudioPlayer, useAudioPlayerStatus} from 'expo-audio';
import {expoAudioService} from './ExpoAudioService';
import {lockScreenService} from './LockScreenService';
import {ambientAudioService} from './AmbientAudioService';
import {audioCoordinator} from './AudioCoordinator';
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {isRestoreSeekPending} from '@/services/player/utils/restoreSession'; // @ai
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {useAmbientStore} from '@/store/ambientStore';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';
import {mushafAudioService} from './MushafAudioService';
import {isFeatureEnabled} from '@/config/featureFlags';
import {startAdhkarPlaybackEngine} from '@/services/adhkar/playback/adhkarPlaybackEngine';
import {startAdhkarActivitySync} from '@/services/widgets/live-activity/syncAdhkarActivity';
import {
  startSessionSaving,
  restoreSavedSession,
} from '@/services/adhkar/playback/sessionPersistence';

// Throttle interval for progress updates — wider on Android to reduce re-renders
const PROGRESS_UPDATE_INTERVAL = Platform.OS === 'android' ? 2000 : 1000;
const PROGRESS_PERSIST_INTERVAL = 10000;

interface ExpoAudioProviderProps {
  children: React.ReactNode;
  /**
   * 'car' is the headless Android Auto root, which mounts a provider only
   * while the phone layout's provider is not mounted.
   */
  owner?: 'phone' | 'car';
}

// One player per JS runtime, never released: Android Auto's headless root
// hands the player to the phone layout (and back) without stopping audio.
let sharedPlayer: AudioPlayer | null = null;
let mountedProviders = 0;
let lockScreenSyncing = false;
let stopAdhkarEngine: (() => void) | null = null;
let stopAdhkarActivity: (() => void) | null = null;
let stopAdhkarSaving: (() => void) | null = null;
let phoneProviderMounted = false;
const phoneProviderListeners = new Set<() => void>();

function getSharedPlayer(): AudioPlayer {
  if (!sharedPlayer) sharedPlayer = createAudioPlayer(null);
  return sharedPlayer;
}

function setPhoneProviderMounted(mounted: boolean): void {
  phoneProviderMounted = mounted;
  phoneProviderListeners.forEach(listener => listener());
}

export function subscribePhoneProvider(listener: () => void): () => void {
  phoneProviderListeners.add(listener);
  return () => {
    phoneProviderListeners.delete(listener);
  };
}

export function isPhoneProviderMounted(): boolean {
  return phoneProviderMounted;
}

export function ExpoAudioProvider({
  children,
  owner = 'phone',
}: ExpoAudioProviderProps) {
  const player = getSharedPlayer();

  // Tell the headless car root to step aside before its effects double up.
  useLayoutEffect(() => {
    if (owner !== 'phone') return;
    setPhoneProviderMounted(true);
    return () => setPhoneProviderMounted(false);
  }, [owner]);

  // Get reactive status updates
  const status = useAudioPlayerStatus(player);
  usePlaybackObserver(player, status); // @ai Qariah: report-only telemetry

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
  const wasBuffering = useRef(false); // @ai
  const lastTrackIdRef = useRef<string | null>(null);

  // Get store actions
  const updatePlaybackState = usePlayerStore(
    state => state.updatePlaybackState,
  );
  const skipToNext = usePlayerStore(state => state.skipToNext);

  const persistCurrentProgress = useCallback(
    (position: number, duration: number, force = false) => {
      if (duration <= 0 || position < 0) return;
      // @ai Qariah (TECH_DEBT #285): do not save the 0 that the restore's source reports before its seek.
      if (isRestoreSeekPending()) return;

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
        // @ai A failed initialize() must not block setPlayer(), or every play() waits and plays nothing.
        try {
          await expoAudioService.initialize();
        } catch (error) {
          console.error('[ExpoAudioProvider] Failed to initialize:', error);
        }

        // Connect the player instance to the service
        expoAudioService.setPlayer(player);

        // Start lock screen sync after player is connected. In a handover
        // the provider that is leaving already started it.
        if (!lockScreenSyncing) {
          lockScreenSyncing = true;
          await lockScreenService.startSync();
          // @ai Qariah: start the adhkar engine only with `adhkar` on, so nothing takes the lock screen.
          if (isFeatureEnabled('adhkar')) {
            stopAdhkarEngine = startAdhkarPlaybackEngine();
            stopAdhkarActivity = startAdhkarActivitySync();
            stopAdhkarSaving = startSessionSaving();
            restoreSavedSession().catch(() => {});
          }
        }

        markPlayerReadyForWidgets();

        if (__DEV__)
          console.log('[ExpoAudioProvider] Player connected to service');
      } catch (error) {
        console.error('[ExpoAudioProvider] Failed to initialize:', error);
      }
    };

    initializePlayer();
    mountedProviders += 1;

    // Cleanup on unmount. Sync is shared across a handover, so only the last
    // provider out stops it.
    return () => {
      mountedProviders -= 1;
      // Let a handover partner (the car root remounting) mount first.
      setTimeout(() => {
        if (mountedProviders > 0 || !lockScreenSyncing) return;
        lockScreenSyncing = false;
        lockScreenService.stopSync();
        stopAdhkarEngine?.();
        stopAdhkarEngine = null;
        stopAdhkarActivity?.();
        stopAdhkarActivity = null;
        stopAdhkarSaving?.();
        stopAdhkarSaving = null;
      }, 0);
      if (__DEV__) console.log('[ExpoAudioProvider] Unmounting, cleaning up');
    };
  }, [player]);

  // Merged progress + playback state effect (throttled)
  useEffect(() => {
    const now = Date.now();
    const shouldUpdateProgress =
      now - lastProgressUpdate.current >= PROGRESS_UPDATE_INTERVAL;

    // Throttled position/duration update
    if (status.isLoaded && shouldUpdateProgress) {
      lastProgressUpdate.current = now;
      updatePlaybackState({
        // @ai Qariah (TECH_DEBT #285): keep the restored position while the restore's seek runs.
        ...(isRestoreSeekPending() ? {} : {position: status.currentTime}),
        duration: status.duration,
        buffering: status.isBuffering,
      });

      if (status.playing) {
        persistCurrentProgress(status.currentTime, status.duration);

        // Update meaningful listen tracker (currentTime is in seconds)
        analyticsService.updatePlaybackProgress(
          Math.round(status.currentTime * 1000),
        );
      }
    }

    // Detect track changes for analytics
    const trackStore = usePlayerStore.getState();
    const currentTrack =
      trackStore.queue.tracks[trackStore.queue.currentIndex] ?? null;
    const currentTrackId = currentTrack?.id ?? null;
    const {listenSession} = analyticsService; // @ai

    if (currentTrackId !== lastTrackIdRef.current) {
      // A new queue took over, unless a skip or a completion ended it. @ai
      listenSession.end('replaced'); // @ai
      lastTrackIdRef.current = currentTrackId;
    }

    // @ai-start
    // The native playing and buffering edges, so a button press and an
    // outside pause take one path. ListenSession reads a stall from
    // isBuffering: iOS reports playing false in a stall, Android true. On
    // Android isLoaded is also false in a stall, so the check for it comes
    // after this.
    if (
      (status.isLoaded || status.isBuffering) &&
      (status.playing !== wasPlaying.current ||
        status.isBuffering !== wasBuffering.current)
    ) {
      const stopped = wasPlaying.current && !status.playing;
      wasPlaying.current = status.playing;
      wasBuffering.current = status.isBuffering;
      listenSession.playingChanged(status.playing, {
        positionMs: Math.round(status.currentTime * 1000),
        durationMs: Math.round(status.duration * 1000),
        didJustFinish: status.didJustFinish,
        isBuffering: status.isBuffering,
      });
      // Save the final position when playback stops.
      if (stopped && status.isLoaded && status.duration > 0) {
        persistCurrentProgress(status.currentTime, status.duration, true);
      }
    }
    if (!status.isLoaded) return;
    // @ai-end

    // Start a listening session when a track starts playing
    if (
      currentTrack &&
      !currentTrack.isUserUpload &&
      currentTrack.surahId &&
      status.playing &&
      status.duration > 0 &&
      !listenSession.isOpen // @ai
    ) {
      analyticsService.setTrackDuration(
        Math.round(status.duration * 1000),
        parseInt(currentTrack.surahId, 10),
        currentTrack.reciterId,
        currentTrack.reciterName,
        currentTrack.rewayatId ?? '',
      );

      // @ai-start
      listenSession.start(
        {
          surahId: parseInt(currentTrack.surahId, 10),
          reciterId: currentTrack.reciterId,
          reciterName: currentTrack.reciterName,
          rewayahId: currentTrack.rewayatId ?? '',
        },
        Math.round(status.currentTime * 1000),
      );
      // @ai-end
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
    }
  }, [
    status.currentTime,
    status.duration,
    status.didJustFinish, // @ai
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
      // @ai-start
      const hasNext =
        currentIndex < tracks.length - 1 || repeatMode === 'queue';

      // @ai Qariah (#557): the queue ended; queue the next surah by the same reciter.
      const queuedNextSurah =
        repeatMode !== 'track' &&
        !hasNext &&
        branding.continueToNextSurah === true &&
        (await queueNextSurah());
      const completedTrack = tracks[currentIndex]; // @ai Qariah (S48.6)

      // The session ends here, once, so the skipToNext() below sends no skip.
      analyticsService.listenSession.end('completed', {
        durationMs: Math.round(latestStatusRef.current.duration * 1000),
        autoplayNext: repeatMode === 'track' || hasNext || queuedNextSurah, // @ai Qariah (#557)
      });
      // @ai-end
      if (completedTrack?.surahId && !completedTrack.isUserUpload) {
        notePlaybackCompleted(); // @ai Qariah (S48.6): the notification card
      }

      if (repeatMode === 'track') {
        // Repeat current track
        if (__DEV__)
          console.log('[ExpoAudioProvider] Repeat mode: track - restarting');
        await expoAudioService.seekTo(0);
        await expoAudioService.play();
      } else if (hasNext) {
        // Auto-advance to next track // @ai
        if (__DEV__)
          console.log('[ExpoAudioProvider] Auto-advancing to next track');
        await skipToNext();
      } else if (queuedNextSurah) {
        // @ai Qariah (#557): the next surah by the same reciter is now queued.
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
