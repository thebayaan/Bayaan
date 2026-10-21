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
import {notePlaybackProgress} from '@/services/diagnostics/playbackHealth';
// @ai Qariah (Sprint 48, S48.6): the completed-play signal of the iOS
// notification card.
import {notePlaybackCompleted} from '@/services/notifications/playbackEvents';
import * as Sentry from '@sentry/react-native';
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
import {
  markPlaybackActive,
  updatePlaybackPosition,
  clearPlaybackActive,
  peekActivePlayback,
  type ActivePlayback,
} from '@/services/diagnostics/playbackSentinel';
import {useBackgroundPlaybackStore} from '@/store/backgroundPlaybackStore';
import {qariahAnalytics} from '@/services/analytics/qariahEvents';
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

  // @ai S33.2 — emit the involuntary-background-stop signal. Called from BOTH
  // detection paths: (1) the DISARM moment, when JS observes playback stop while
  // the app is backgrounded (the JS-OBSERVED variant — battery-restricted OEMs
  // pause/stop the media service; proven on the A35 device-verify, where the
  // stop surfaced as a clean pause and disarmed the sentinel); and (2) the next
  // FOREGROUND, when the sentinel is still armed but the player is no longer
  // playing (the SILENT variant — player destroyed with no JS event). REPORT-ONLY
  // + trips the one-time battery-unrestrict prompt. Foreground user button-pauses
  // are excluded by the AppState check at the call site; a backgrounded
  // media-notification pause is a known minor false-positive.
  const reportStoppedInBackground = useCallback(
    (rec: ActivePlayback | null, via: 'disarm' | 'foreground'): void => {
      const detectedAt = Date.now();
      try {
        Sentry.captureMessage('playback-stopped-in-background', {
          level: 'warning',
          tags: {scope: 'audio', detect_via: via},
          extra: {
            surah_id: rec?.surahId ?? null,
            reciter_id: rec?.reciterId ?? null,
            position_sec: rec?.positionSec ?? 0,
            started_at_ms: rec?.startedAt ?? 0,
            detected_at_ms: detectedAt,
          },
        });
      } catch {
        // best-effort; telemetry must never throw into the audio path
      }
      qariahAnalytics.trackPlaybackStoppedInBackground({
        surah_id: rec?.surahId ?? null,
        reciter_id: rec?.reciterId ?? null,
        reciter_name: rec?.reciterName ?? null,
        position_sec: rec?.positionSec ?? 0,
        started_at_ms: rec?.startedAt ?? 0,
        detected_at_ms: detectedAt,
      });
      // Record the kill for the bounded battery-unrestrict prompt (Android
      // only — the OEM background-stop path).
      if (Platform.OS === 'android') {
        useBackgroundPlaybackStore.getState().recordKill();
      }
    },
    [],
  );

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
      // @ai Qariah (TECH_DEBT #285): the restore's source reports 0 until its
      // seek lands. Do not save that as the position (or the recent progress).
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
        // @ai A failed initialize() (audio mode) must not block setPlayer().
        // Without the player, every play() and loadTrack() waits
        // PLAYER_WAIT_MS and then plays nothing. Report the error and go on.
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
          // @ai Qariah (Sprint 47 Pass C): the adhkar engine, its Live
          // Activity, session saving and the saved-session restore start
          // only when the adhkar feature is on. With `adhkar` off no adhkar
          // session can exist, so nothing takes the lock screen entry or the
          // car's next / previous from the Quran player.
          if (isFeatureEnabled('adhkar')) {
            stopAdhkarEngine = startAdhkarPlaybackEngine();
            stopAdhkarActivity = startAdhkarActivitySync();
            stopAdhkarSaving = startSessionSaving();
            restoreSavedSession().catch(() => {});
          }
        }

        markPlayerReadyForWidgets();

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
            .then(async Notifications => {
              const current = await Notifications.getPermissionsAsync();
              const status =
                current.status === 'granted'
                  ? current
                  : await Notifications.requestPermissionsAsync({
                      android: {
                        allowAlert: true,
                        allowBadge: false,
                        allowSound: false,
                      },
                    });
              // S39.2 (#104) — when the user blocks POST_NOTIFICATIONS the
              // media foreground-service notification can't post, so OEMs kill
              // background playback. Record the denial so the bounded
              // notifications-blocked prompt (useNotificationsDeniedPrompt) can
              // explain it + deep-link to Settings. Clear it if granted, so a
              // later grant retires the prompt.
              if (status.status === 'denied') {
                useBackgroundPlaybackStore
                  .getState()
                  .recordNotificationsDenied();
              } else if (
                status.status === 'granted' &&
                useBackgroundPlaybackStore.getState().notificationsDenied
              ) {
                useBackgroundPlaybackStore.setState({
                  notificationsDenied: false,
                });
              }
            })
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
    if (!status.isLoaded) return;

    // @ai REPORT-ONLY playback-health: a few comparisons, no native reads.
    notePlaybackProgress(
      status.currentTime,
      status.playing,
      status.isBuffering,
    );

    const now = Date.now();
    const shouldUpdateProgress =
      now - lastProgressUpdate.current >= PROGRESS_UPDATE_INTERVAL;

    // Throttled position/duration update
    if (shouldUpdateProgress) {
      lastProgressUpdate.current = now;
      updatePlaybackState({
        // @ai Qariah (TECH_DEBT #285): keep the restored position while the
        // restore's seek runs (the source reports 0 until it lands).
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
      // A JS-observed stop (user pause, notification, call/audio-focus loss, or
      // a recoverable service pause) — disarm. This is deliberately NOT reported
      // as an involuntary background stop: those interruptions are frequent and
      // legitimate. Only a SILENT player death (sentinel still armed on the next
      // foreground) is the OEM-kill signal — see the foreground detector below.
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

  // @ai S33.2 — involuntary background-stop detector, SILENT variant. The disarm
  // branch above catches the JS-observed stop (player paused while backgrounded).
  // This catches the case where the player is destroyed with NO JS event at all
  // (whole media service torn down): the sentinel stays armed, and on the next
  // return to foreground the player is no longer playing. REPORT-ONLY. A user
  // pause (in-app or notification) is JS-observed → disarms above → not seen here.
  // See planning/background-audio-kill-diagnosis-2026-06-10.md.
  useEffect(() => {
    const sub = AppState.addEventListener('change', nextState => {
      if (nextState !== 'active') return;
      if (!playbackSentinelArmed.current) return; // we did not think audio was playing
      let stillPlaying = false;
      try {
        stillPlaying = player.playing;
      } catch {
        stillPlaying = false; // player object gone → it was stopped
      }
      if (stillPlaying) return; // audio survived — nothing to report

      // Armed but not playing on return → silent involuntary background stop.
      const rec = peekActivePlayback();
      playbackSentinelArmed.current = false;
      clearPlaybackActive();
      reportStoppedInBackground(rec, 'foreground');
    });
    return () => sub.remove();
  }, [player, reportStoppedInBackground]);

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
          // @ai Qariah (TECH_DEBT #296): the same value as `playback_started`
          // and `meaningful_listen` send, so a finish rate per riwayah works.
          rewayah_id: completedTrack.rewayatId ?? '',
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
        // @ai Qariah (Sprint 48, S48.6): the iOS notification card waits for
        // the first completed play.
        notePlaybackCompleted();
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
