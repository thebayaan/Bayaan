/**
 * ExpoAudioService - Core expo-audio wrapper
 *
 * This is a singleton service that manages audio playback using expo-audio.
 * It handles basic playback: play/pause/seek/rate operations.
 * Queue management is handled by playerStore.
 */

import {Platform} from 'react-native';
import {
  setAudioModeAsync,
  AudioPlayer,
  AudioSource,
  type AudioStatus,
} from 'expo-audio';

/** Per-call handles for one readiness wait. Never shared between loads. */
interface LoadWait {
  promise: Promise<boolean>;
  markSwapped: () => void;
  cancel: () => void;
}

type PlaybackState =
  | 'idle'
  | 'loading'
  | 'ready'
  | 'playing'
  | 'paused'
  | 'error';

interface ExpoAudioServiceState {
  isInitialized: boolean;
  playbackState: PlaybackState;
  error: Error | null;
}

type StateListener = (state: ExpoAudioServiceState) => void;

class ExpoAudioService {
  private static instance: ExpoAudioService;
  private player: AudioPlayer | null = null;
  private isInitialized = false;
  private currentUrl: string | null = null;
  private stateListeners: Set<StateListener> = new Set();
  private playbackState: PlaybackState = 'idle';
  /** True when the last loadTrack() returned before the player confirmed
   *  the source was loaded. The track may still be buffering; callers use
   *  this to tell "ready" apart from "gave up waiting". */
  private loadTimedOut = false;
  /**
   * Cancels the in-flight waitForLoaded() window, if any.
   *
   * The wait is armed BEFORE player.replace() so the load->ready transition
   * cannot be missed. That ordering means a replace() rejection would
   * otherwise leave the window's 5s timer and its status listener alive: they
   * outlive the failed load, leak a listener per failure, and eventually log
   * a misleading "Timeout waiting for track to load" for what was really a
   * network error. loadTrack()'s failure path calls this to tear it down.
   */
  /**
   * The readiness wait belonging to the CURRENT load, kept only so cleanup()
   * can tear it down.
   *
   * It must NOT be the channel loadTrack() uses to reach its own wait. Two
   * loadTrack() calls can overlap — playerStore.loadTrackAtIndex() serialises
   * nothing, so tapping a second track while the first still awaits replace()
   * runs both. When these handles lived on the instance, the later call
   * overwrote them and the earlier call's `replace()` then marked the LATER
   * call as swapped, letting it accept a stale isLoaded:true describing the
   * previous track. That is precisely the bug the swap anchor exists to
   * prevent. Each call now holds its own handles as locals; this field is
   * identity-checked so a finishing call cannot clear a newer one's.
   */
  private activeLoadWait: LoadWait | null = null;
  private lastError: Error | null = null;

  private constructor() {
    // Private constructor for singleton
  }

  static getInstance(): ExpoAudioService {
    if (!ExpoAudioService.instance) {
      ExpoAudioService.instance = new ExpoAudioService();
    }
    return ExpoAudioService.instance;
  }

  // ========== INITIALIZATION ==========

  /**
   * Initialize audio mode for background playback.
   * Should be called once during app startup.
   */
  async initialize(): Promise<void> {
    if (this.isInitialized) {
      if (__DEV__) console.log('[ExpoAudioService] Already initialized');
      return;
    }

    try {
      await setAudioModeAsync({
        playsInSilentMode: true,
        shouldPlayInBackground: true,
        interruptionMode: 'doNotMix',
      });

      this.isInitialized = true;
      if (__DEV__) console.log('[ExpoAudioService] Initialized successfully');
    } catch (error) {
      console.error('[ExpoAudioService] Initialization failed:', error);
      this.lastError =
        error instanceof Error ? error : new Error(String(error));
      this.notifyListeners();
      throw error;
    }
  }

  /**
   * Check if the service is initialized
   */
  getIsInitialized(): boolean {
    return this.isInitialized;
  }

  // ========== PLAYER MANAGEMENT ==========

  /**
   * Set the player instance from the useAudioPlayer hook.
   * This must be called from a React component that uses useAudioPlayer.
   */
  setPlayer(player: AudioPlayer): void {
    this.player = player;
    if (__DEV__) console.log('[ExpoAudioService] Player instance set');
  }

  /**
   * Get the current player instance
   */
  getPlayer(): AudioPlayer | null {
    return this.player;
  }

  /**
   * Check if player is ready
   */
  hasPlayer(): boolean {
    return this.player !== null;
  }

  // ========== TRACK LOADING ==========

  /**
   * Load a track from a URL.
   * Uses the player's replace method to load new audio.
   */
  async loadTrack(url: string): Promise<void> {
    if (!this.player) {
      throw new Error(
        '[ExpoAudioService] Player not set. Call setPlayer first.',
      );
    }

    // Declared outside the try so the catch can tear down this call's window.
    let wait: LoadWait | undefined;
    try {
      this.playbackState = 'loading';
      this.notifyListeners();

      if (__DEV__) console.log('[ExpoAudioService] Loading track:', url);

      // Create the audio source
      const source: AudioSource = {uri: url};

      // Arm the event-driven readiness wait BEFORE replace() so the
      // load->ready transition can't be missed. CRITICAL: never poll
      // this.player.isLoaded — that synchronous getter round-trips through
      // expo-audio's runOnMain -> runBlocking(mainQueue) on the JS thread, and
      // on a slow device with a busy main thread the old poll loop (~110 reads)
      // turned into a multi-second JS-thread hard-lock at play, while audio kept
      // playing on its own native thread (Redmi Note 9 freeze, 2026-06-19).
      wait = this.waitForLoaded(5000);
      // Exposed only so cleanup() can tear it down. loadTrack uses `wait`
      // directly, so a concurrent load cannot redirect this call's handles.
      this.activeLoadWait = wait;

      // Replace current audio with new source
      await this.player.replace(source);

      // The swap has taken effect. Only now may the readiness wait fall back
      // to accepting an isLoaded:true it did not see transition.
      wait.markSwapped();

      // Wait for the player to report the new source is loaded (event-driven)
      const loaded = await wait.promise;

      this.currentUrl = url;
      this.loadTimedOut = !loaded;
      if (loaded) {
        this.playbackState = 'ready';
        this.lastError = null;
      } else {
        // The window expired without the player confirming the source loaded.
        // It is almost certainly STILL loading — a 195 MB surah over a weak
        // link needs far longer than 5s — so this is NOT an error and must not
        // be reported as one. But it is not `ready` either, and saying so is
        // what let the app present a playable-looking track whose position sat
        // at 0:00 forever with nothing on screen to explain it. Stay in
        // `loading`, and leave `lastError` untouched rather than clearing a
        // real earlier failure on the strength of a load that never happened.
        this.playbackState = 'loading';
      }
      this.notifyListeners();

      if (__DEV__)
        console.log(
          '[ExpoAudioService] Track loaded successfully, duration:',
          this.getDuration(),
        );
    } catch (error) {
      // Tear down THIS call's readiness window. Without it a replace()
      // rejection leaves its 5s timer and status listener alive.
      wait?.cancel();
      console.error('[ExpoAudioService] Failed to load track:', error);
      this.playbackState = 'error';
      this.lastError =
        error instanceof Error ? error : new Error(String(error));
      this.notifyListeners();
      throw error;
    }
  }

  /**
   * Resolve once the player reports the new source is loaded, driven by the
   * native-pushed `playbackStatusUpdate` event. Falls back to a timeout so a
   * failed/slow load can't hang the caller.
   *
   * MUST be called BEFORE `replace()` so the load->ready transition isn't
   * missed. Deliberately does NOT read `this.player.isLoaded`: that synchronous
   * getter round-trips through expo-audio's `runOnMain` -> `runBlocking(
   * mainQueue)` on the JS thread, so the previous busy-poll implementation
   * blocked the JS thread ~110 times against a saturated main thread on slow
   * devices and hard-locked the UI at play (Redmi Note 9, root-caused
   * 2026-06-19). The event is delivered native->JS and never blocks.
   */
  private waitForLoaded(timeoutMs = 5000): LoadWait {
    // Named so the "no player" and "not yet armed" cases read as deliberate
    // rather than as four anonymous empty functions.
    const noop = (): void => {
      /* nothing to tear down */
    };
    const player = this.player;
    if (!player) {
      return {promise: Promise.resolve(false), markSwapped: noop, cancel: noop};
    }

    let markSwapped: () => void = noop;
    let cancel: () => void = noop;
    // Declared before the promise body so finish() can identity-check it.
    // finish() only ever runs from a listener or a timer, i.e. after the
    // assignment below has completed.
    // A holder rather than a bare `let`, so finish() can identity-check
    // without TypeScript flagging use-before-assignment.
    const self: {handle: LoadWait | null} = {handle: null};
    const promise = new Promise<boolean>(resolve => {
      let settled = false;
      let seenUnloaded = false;
      let sub: {remove: () => void} | undefined;
      // The grace window is anchored on the SWAP, not on the arm. A status
      // that arrives before `replace()` resolves describes the OUTGOING
      // source, so it must never satisfy the fall-through. See
      // `markSourceSwapped`.
      let swappedAt: number | null = null;
      // Prefer to observe an isLoaded:false (the new source has begun loading)
      // before accepting isLoaded:true — otherwise a stale periodic status
      // update carrying the PREVIOUS track's isLoaded:true (expo-audio's ~500ms
      // timer) could resolve us before replace() takes effect, and play() would
      // run on a half-swapped source. This is the old Phase-1 "wait for false
      // first" intent, now event-driven. If no false arrives within the grace
      // window (fast/cached/same-source load that skips BUFFERING), accept the
      // next true anyway rather than stalling until the timeout.
      const acceptStaleAfterMs = 500;

      const finish = (loaded: boolean): void => {
        if (settled) return;
        settled = true;
        // Only clear the shared pointer if it still refers to THIS wait.
        if (this.activeLoadWait === self.handle) this.activeLoadWait = null;
        clearTimeout(timer);
        try {
          sub?.remove();
        } catch {
          // listener already gone; ignore
        }
        resolve(loaded);
      };

      const timer = setTimeout(() => {
        if (__DEV__) {
          console.warn('[ExpoAudioService] Timeout waiting for track to load');
        }
        finish(false);
      }, timeoutMs);

      // Expose a teardown so a failed replace() can close this window
      // instead of leaving it armed. Settling with `false` is correct: the
      // source never confirmed loaded.
      cancel = () => finish(false);
      markSwapped = () => {
        if (swappedAt === null) swappedAt = Date.now();
      };

      sub = player.addListener(
        'playbackStatusUpdate',
        (status: AudioStatus) => {
          if (!status?.isLoaded) {
            seenUnloaded = true;
            return;
          }
          // isLoaded === true: accept once the new source has confirmed loading
          // (seenUnloaded), or once the grace window has elapsed SINCE THE SWAP.
          // Before the swap resolves, an isLoaded:true can only describe the
          // outgoing source, so it is never accepted.
          const graceElapsed =
            swappedAt !== null && Date.now() - swappedAt >= acceptStaleAfterMs;
          if (seenUnloaded || graceElapsed) {
            finish(true);
          }
        },
      );
    });

    self.handle = {promise, markSwapped, cancel};
    return self.handle;
  }

  /**
   * Get the currently loaded track URL
   */
  getCurrentUrl(): string | null {
    return this.currentUrl;
  }

  // ========== PLAYBACK CONTROLS ==========

  /**
   * Start playback
   */
  async play(): Promise<void> {
    if (!this.player) {
      if (__DEV__) console.warn('[ExpoAudioService] Cannot play: no player');
      return;
    }

    try {
      await this.player.play();
      this.playbackState = 'playing';
      this.notifyListeners();
      if (__DEV__) console.log('[ExpoAudioService] Playing');
    } catch (error) {
      console.error('[ExpoAudioService] Play failed:', error);
      this.playbackState = 'error';
      this.lastError =
        error instanceof Error ? error : new Error(String(error));
      this.notifyListeners();
      throw error;
    }
  }

  /**
   * Pause playback
   */
  async pause(): Promise<void> {
    if (!this.player) {
      if (__DEV__) console.warn('[ExpoAudioService] Cannot pause: no player');
      return;
    }

    try {
      await this.player.pause();
      this.playbackState = 'paused';
      this.notifyListeners();
      if (__DEV__) console.log('[ExpoAudioService] Paused');
    } catch (error) {
      console.error('[ExpoAudioService] Pause failed:', error);
      throw error;
    }
  }

  /**
   * Toggle play/pause
   */
  async togglePlayPause(): Promise<void> {
    if (this.player?.playing) {
      await this.pause();
    } else {
      await this.play();
    }
  }

  /**
   * Seek to a position in seconds
   */
  async seekTo(seconds: number): Promise<void> {
    if (!this.player) {
      if (__DEV__) console.warn('[ExpoAudioService] Cannot seek: no player');
      return;
    }

    try {
      // Only clamp to duration if duration is known (> 0)
      // Otherwise just clamp to non-negative value
      const duration = this.getDuration();
      const clampedSeconds =
        duration > 0
          ? Math.max(0, Math.min(seconds, duration))
          : Math.max(0, seconds);
      await this.player.seekTo(clampedSeconds);
      if (__DEV__) console.log('[ExpoAudioService] Seeked to:', clampedSeconds);
    } catch (error) {
      console.error('[ExpoAudioService] Seek failed:', error);
      throw error;
    }
  }

  /**
   * Seek forward by a number of seconds
   */
  async seekForward(seconds = 15): Promise<void> {
    const newPosition = this.getCurrentTime() + seconds;
    await this.seekTo(newPosition);
  }

  /**
   * Seek backward by a number of seconds
   */
  async seekBackward(seconds = 15): Promise<void> {
    const newPosition = this.getCurrentTime() - seconds;
    await this.seekTo(newPosition);
  }

  // ========== PLAYBACK SETTINGS ==========

  /**
   * Set playback rate (0.5 to 2.0)
   * Also enables pitch correction so audio doesn't sound distorted
   */
  setRate(rate: number): void {
    if (!this.player) {
      if (__DEV__)
        console.warn('[ExpoAudioService] Cannot set rate: no player');
      return;
    }

    // Clamp to valid range (expo-audio supports 0.1 to 2.0)
    const clampedRate = Math.max(0.5, Math.min(2.0, rate));
    // Use setPlaybackRate method with 'high' pitch correction quality
    this.player.setPlaybackRate(clampedRate, 'high');
    if (__DEV__) console.log('[ExpoAudioService] Rate set to:', clampedRate);
  }

  /**
   * Set volume (0.0 to 1.0)
   */
  setVolume(volume: number): void {
    if (!this.player) {
      if (__DEV__)
        console.warn('[ExpoAudioService] Cannot set volume: no player');
      return;
    }

    // Clamp to valid range
    const clampedVolume = Math.max(0, Math.min(1, volume));
    this.player.volume = clampedVolume;
    if (__DEV__)
      console.log('[ExpoAudioService] Volume set to:', clampedVolume);
  }

  /**
   * Mute the player
   */
  setMuted(muted: boolean): void {
    if (!this.player) {
      if (__DEV__) console.warn('[ExpoAudioService] Cannot mute: no player');
      return;
    }

    this.player.muted = muted;
    if (__DEV__) console.log('[ExpoAudioService] Muted:', muted);
  }

  // ========== STATUS GETTERS ==========

  /**
   * Get current playback position in seconds
   */
  getCurrentTime(): number {
    return this.player?.currentTime ?? 0;
  }

  /**
   * Alias for getCurrentTime - for compatibility with queue manager
   */
  getPosition(): number {
    return this.getCurrentTime();
  }

  /**
   * Get total duration in seconds
   */
  getDuration(): number {
    return this.player?.duration ?? 0;
  }

  /**
   * Check if currently playing
   */
  getIsPlaying(): boolean {
    return this.player?.playing ?? false;
  }

  /**
   * Check if track is loaded and ready
   */
  getIsLoaded(): boolean {
    return this.player?.isLoaded ?? false;
  }

  /**
   * Check if currently buffering
   */
  getIsBuffering(): boolean {
    return this.player?.isBuffering ?? false;
  }

  /**
   * Get current playback rate
   */
  getPlaybackRate(): number {
    return this.player?.playbackRate ?? 1;
  }

  /**
   * Get current volume
   */
  getVolume(): number {
    return this.player?.volume ?? 1;
  }

  /**
   * True when the last loadTrack() returned before the player confirmed the
   * source had loaded. Consumed by the stalled-playback notice.
   */
  getLoadTimedOut(): boolean {
    return this.loadTimedOut;
  }

  /**
   * Clear the timed-out marker once audio is genuinely playing.
   *
   * Without this the flag survives until the NEXT loadTrack(), so a session
   * that timed out and then recovered would keep claiming it had timed out.
   * The stall notice normally clears on position movement, but the JS
   * progress store can desync from the native player after a wedge — in that
   * case the flag is the only thing still asserting a problem, and it would
   * pin a "still loading" message over healthy playback. Cheap and
   * idempotent, so it is safe to call on every status update.
   */
  clearLoadTimedOut(): void {
    this.activeLoadWait?.cancel();
    this.loadTimedOut = false;
  }

  /**
   * Read AVPlayer's own account of why it is not playing. iOS ONLY.
   *
   * Returns nulls on Android by design, and does NOT touch the player there.
   * Two reasons. expo-audio's Android `currentStatus` binding wraps the read in
   * `runOnMain { }` — that is `runBlocking(mainQueue)` on the JS thread, the
   * exact mechanism behind the Redmi Note 9 hard-lock — and its Kotlin
   * `currentStatus()` hardcodes `reasonForWaitingToPlay` to null and derives
   * `timeControlStatus` from `playing` alone. So the read would cost a
   * main-queue park on a device that is already struggling, and return nothing.
   * The iOS binding has no dispatch wrapper and runs inline.
   *
   * Call this ONLY when a stall has already been detected. There is no reason
   * to touch several AVPlayer properties on the healthy path.
   */
  getWaitingDiagnostics(): {
    timeControlStatus: string | null;
    reasonForWaitingToPlay: string | null;
    isLoaded: boolean | null;
  } {
    const empty = {
      timeControlStatus: null,
      reasonForWaitingToPlay: null,
      isLoaded: null,
    };
    if (Platform.OS !== 'ios' || !this.player) return empty;
    try {
      const status = this.player.currentStatus;
      return {
        timeControlStatus: status?.timeControlStatus ?? null,
        reasonForWaitingToPlay: status?.reasonForWaitingToPlay ?? null,
        // Item readiness. NOT `playbackState`, which is AVPlayer.status and
        // reads readyToPlay almost at once, so it says little here.
        isLoaded: status?.isLoaded ?? null,
      };
    } catch {
      // A native read must never take the player down with it.
      return empty;
    }
  }

  getPlaybackState(): PlaybackState {
    return this.playbackState;
  }

  /**
   * Get last error if any
   */
  getLastError(): Error | null {
    return this.lastError;
  }

  // ========== STATE LISTENERS ==========

  /**
   * Subscribe to state changes
   */
  addStateListener(listener: StateListener): () => void {
    this.stateListeners.add(listener);
    return () => this.stateListeners.delete(listener);
  }

  private notifyListeners(): void {
    const state: ExpoAudioServiceState = {
      isInitialized: this.isInitialized,
      playbackState: this.playbackState,
      error: this.lastError,
    };
    this.stateListeners.forEach(listener => listener(state));
  }

  // ========== CLEANUP ==========

  /**
   * Clean up resources
   */
  cleanup(): void {
    this.player = null;
    this.currentUrl = null;
    this.playbackState = 'idle';
    this.lastError = null;
    this.loadTimedOut = false;
    this.stateListeners.clear();
    if (__DEV__) console.log('[ExpoAudioService] Cleaned up');
  }

  /**
   * Reset the service (useful for testing)
   */
  reset(): void {
    this.cleanup();
    this.isInitialized = false;
  }
}

// Export singleton instance
export const expoAudioService = ExpoAudioService.getInstance();

// Export class for testing
export {ExpoAudioService};

// Export types
export type {PlaybackState, ExpoAudioServiceState, StateListener};
