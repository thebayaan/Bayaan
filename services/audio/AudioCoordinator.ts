/**
 * AudioCoordinator - Mutual exclusion between main player and mushaf player
 *
 * Ensures only one audio source plays at a time. When one source starts,
 * the other is paused automatically.
 */

import {usePlayerStore} from '@/services/player/store/playerStore';

type AudioSource = 'main' | 'mushaf' | 'adhkar' | 'none';

// @ai The main player's states in which it is playing or about to.
const MAIN_ACTIVE_STATES = ['playing', 'buffering', 'loading'];

class AudioCoordinator {
  private static instance: AudioCoordinator;
  private activeSource: AudioSource = 'none';
  private listeners = new Set<() => void>();

  // Private and empty: getInstance() makes the one instance.
  // eslint-disable-next-line @typescript-eslint/no-empty-function
  private constructor() {}

  static getInstance(): AudioCoordinator {
    if (!AudioCoordinator.instance) {
      AudioCoordinator.instance = new AudioCoordinator();
    }
    return AudioCoordinator.instance;
  }

  getActiveSource(): AudioSource {
    return this.activeSource;
  }

  /** Called after every change of the active source. Returns an unsubscribe function. */
  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private setActiveSource(next: AudioSource): void {
    if (this.activeSource === next) return;
    this.activeSource = next;
    this.listeners.forEach(listener => listener());
  }

  /**
   * Called before mushaf player starts playing.
   * Pauses the main player if it's currently playing.
   */
  mushafWillPlay(): void {
    this.stopRecitation();
    this.pauseAdhkarIfActive('mushaf');
    if (this.activeSource === 'main') {
      const store = usePlayerStore.getState();
      // @ai 'loading' too: a track that is still loading would start
      // playing over the verse audio when its load finished. pause() holds
      // it back.
      if (MAIN_ACTIVE_STATES.includes(store.playback.state)) {
        store.pause();
        if (__DEV__)
          console.log('[AudioCoordinator] Paused main player for mushaf');
      }
    }
    this.setActiveSource('mushaf');
  }

  /**
   * Called before main player starts playing.
   * Pauses the mushaf player if it's currently playing.
   */
  mainWillPlay(): void {
    this.stopRecitation();
    this.pauseAdhkarIfActive('main');
    if (this.activeSource === 'mushaf') {
      // Lazy import to avoid circular dependency
      const {mushafAudioService} = require('./MushafAudioService');
      if (mushafAudioService.getIsPlaying()) {
        mushafAudioService.pause();
        if (__DEV__)
          console.log('[AudioCoordinator] Paused mushaf player for main');
      }

      // Update mushaf store state
      const {useMushafPlayerStore} = require('@/store/mushafPlayerStore');
      const mushafState = useMushafPlayerStore.getState();
      if (mushafState.playbackState === 'playing') {
        mushafState.setPlaybackState('paused');
      }
    }
    this.setActiveSource('main');
  }

  /**
   * Called before the adhkar player plays. Pauses the main and mushaf players.
   */
  adhkarWillPlay(): void {
    // @ai Like the other two: nothing of ours plays into an open mic.
    this.stopRecitation();
    const store = usePlayerStore.getState();
    // @ai 'loading' too, as in mushafWillPlay().
    if (MAIN_ACTIVE_STATES.includes(store.playback.state)) {
      store.pause();
    }
    this.pauseMushaf(); // @ai
    this.setActiveSource('adhkar');
  }

  // @ai-start
  /**
   * Pauses verse audio in the Mushaf if it is playing, and tells its store.
   * Used when adhkar takes over, when a word of Word Study plays and when
   * the sleep timer ends.
   */
  pauseMushaf(): void {
    // Lazy imports to avoid a circular dependency.
    const {mushafAudioService} = require('./MushafAudioService');
    if (!mushafAudioService.getIsPlaying()) return;
    mushafAudioService.pause();
    const {useMushafPlayerStore} = require('@/store/mushafPlayerStore');
    useMushafPlayerStore.getState().setPlaybackState('paused');
  }
  // @ai-end

  /**
   * Called before the recording of one word plays (Word Study, which has a
   * player of its own). Pauses the main and mushaf players and adhkar,
   * whichever plays, and stops a recitation session, as any Quran audio
   * does. The word lasts a second or two: it takes no active source of its
   * own, and nothing resumes after it.
   */
  wordWillPlay(): void {
    this.stopRecitation();
    this.pauseAdhkarIfActive();
    const store = usePlayerStore.getState();
    if (MAIN_ACTIVE_STATES.includes(store.playback.state)) {
      store.pause();
    }
    this.pauseMushaf();
  }

  private pauseAdhkarIfActive(nextSource: AudioSource = 'none'): void {
    if (this.activeSource !== 'adhkar') return;
    // Set the incoming source before dispatching so listeners (such as the
    // adhkar engine and LockScreenService.clearAdhkar) know which source took
    // over instead of transiently restoring the main player.
    this.setActiveSource(nextSource);
    const {useAdhkarSessionStore} = require('@/store/adhkarSessionStore');
    useAdhkarSessionStore.getState().dispatch({type: 'otherAudioStarted'});
  }

  /**
   * Quran audio must never play into the mic: playback stops any recitation
   * session (follow-along or identify).
   */
  private stopRecitation(): void {
    // Lazy imports: the check is cheap, and the session runner (which loads
    // the model and the mic) is only required when a session runs.
    const {
      activeSessionPurpose,
    } = require('@/services/recitation/activeSession');
    if (activeSessionPurpose() === null) return;
    const {stopSession} = require('@/services/recitation/sessionRunner');
    void stopSession('playback_started');
  }

  /**
   * Called when a source stops completely (not just pauses).
   */
  sourceDidStop(source: AudioSource): void {
    if (this.activeSource === source) {
      this.setActiveSource('none');
    }
  }
}

export const audioCoordinator = AudioCoordinator.getInstance();
export type {AudioSource};
