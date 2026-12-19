// The single adhkar player (spec 3.4). One expo-audio player for the whole
// app, made with keepAudioSessionActive so iOS keeps the audio session
// between clips (a new player per clip could not restart in the background).
// It follows useAdhkarSessionStore and reports player events back to it.
import {AppState, Platform} from 'react-native'; // @ai
import {createAudioPlayer} from 'expo-audio';
import type {AudioPlayer} from 'expo-audio';
import {useAdhkarSessionStore} from '@/store/adhkarSessionStore';
import {getAudioSource} from '@/utils/adhkarAudio';
import {currentItem} from './sessionReducer';
import {skipAdhkarTrack, type TrackDirection} from './trackControls';
import type {AdhkarSession} from './types';

const PLAY_CONFIRM_MS = 1500;
// @ai-start
// A "playing" update this soon after the engine paused the player left the
// player before the pause reached it. Taken for a resume from the lock
// screen, it started the adhkar again (and, since a starting clip ends a
// listening session, closed the microphone that had just paused it).
const STALE_PLAYING_MS = 400;
// @ai-end
// @ai: how often a clip that is still starting is looked at again (iOS)
const STARTING_RECHECK_MS = 250;

interface PlayerStatus {
  playing: boolean;
  didJustFinish: boolean;
  isLoaded: boolean;
  currentTime: number;
}

// A restored position further than this from where the clip reports it is
// re-applied once the clip has loaded.
const SEEK_TOLERANCE_SEC = 1;

export interface EnginePlayer {
  loop: boolean;
  currentTime: number;
  duration: number;
  // @ai-start
  // What the player is doing right now, read live. A status update can be
  // older than the last command sent to the player.
  readonly playing: boolean;
  readonly isBuffering: boolean;
  // @ai-end
  replace(source: number): void;
  play(): void;
  pause(): void;
  seekTo(seconds: number): unknown;
  addListener(
    event: 'playbackStatusUpdate',
    listener: (status: PlayerStatus) => void,
  ): {remove(): void};
  // The lock screen's next / previous (patched expo-audio, trackControls).
  addListener(
    event: 'lockScreenTrackCommand',
    listener: (event: {command: TrackDirection}) => void,
  ): {remove(): void};
}

export interface EngineDeps {
  createPlayer: () => EnginePlayer;
  getSource: (audioFile: string | null) => number | null;
  coordinator: {
    adhkarWillPlay(): void;
    sourceDidStop(source: 'adhkar'): void;
    getActiveSource(): string;
  };
  // The default wiring ignores the player argument and uses the runtime's real
  // expo-audio AudioPlayer (EnginePlayer is a narrower type than AudioPlayer).
  lockScreen: {
    activate(player: EnginePlayer, session: AdhkarSession): void;
    clear(player: EnginePlayer): void;
  };
  // @ai-start
  /** Quran Foundation listening time (adhkar_listening_time). */
  listening?: {
    start(props: () => AdhkarListeningProps, key: string): void;
    stop(): void;
    progress(): void;
  };
  // @ai-end
}

// @ai-start
interface AdhkarListeningProps {
  dhikr_id: string;
  category: string;
  playback_speed: string;
}
// @ai-end

function defaultDeps(): EngineDeps {
  // Lazy requires, resolved at call time: the coordinator and lock screen
  // import player stores, and tests that inject their own deps never load them.
  const coordinator =
    (): typeof import('@/services/audio/AudioCoordinator').audioCoordinator =>
      require('@/services/audio/AudioCoordinator').audioCoordinator;
  const lockScreen =
    (): typeof import('@/services/audio/LockScreenService').lockScreenService =>
      require('@/services/audio/LockScreenService').lockScreenService;
  return {
    createPlayer: () => {
      const made = createAudioPlayer(null, {
        keepAudioSessionActive: true,
        updateInterval: 250,
      });
      realPlayer = made;
      return made;
    },
    getSource: getAudioSource,
    coordinator: {
      adhkarWillPlay: () => coordinator().adhkarWillPlay(),
      sourceDidStop: source => coordinator().sourceDidStop(source),
      getActiveSource: () => coordinator().getActiveSource(),
    },
    lockScreen: {
      activate: (_player, session) => {
        if (realPlayer) lockScreen().activateAdhkar(realPlayer, session);
      },
      clear: () => {
        if (realPlayer) lockScreen().clearAdhkar(realPlayer);
      },
    },
    // @ai-start
    listening: {
      start: (props, key) => qf()?.adhkarListening.start(props, key),
      stop: () => qf()?.adhkarListening.stop(),
      progress: () => qf()?.adhkarListening.progress(),
    },
    // @ai-end
  };
}

// @ai-start
// The analytics facade, loaded on first use like the coordinator.
function qf() {
  try {
    return (
      require('@/services/analytics/qf') as typeof import('@/services/analytics/qf')
    ).qfAnalytics;
  } catch {
    return undefined;
  }
}
// @ai-end

// One player per JS runtime, created lazily and never released: a car-root
// provider handover restarts the engine mid-playback, and the clip that is
// playing must keep advancing.
let activePlayer: EnginePlayer | null = null;
let realPlayer: AudioPlayer | null = null;
let loadedToken: number | null = null;
// The token that has reported playing: true. A didJustFinish before that is
// left over from the previous clip.
let confirmedToken: number | null = null;
// A restored position to re-apply once the loaded clip reports isLoaded:
// a seek sent right after replace() can land before the clip is ready.
let pendingSeek: {token: number; seconds: number} | null = null;
// @ai: when the loaded clip was put in the player (epoch ms)
let loadedAt = 0;

export function resetAdhkarEngineForTests(): void {
  activePlayer = null;
  realPlayer = null;
  loadedToken = null;
  confirmedToken = null;
  pendingSeek = null;
  loadedAt = 0; // @ai
}

// @ai-start
// False while the player still holds the previous clip (the reader was swiped
// while paused) or holds nothing yet (a restored session). The player's time
// and length then belong to another dhikr, or to none.
function isSessionClipLoaded(session: AdhkarSession | null): boolean {
  return !!activePlayer && !!session && loadedToken === session.trackToken;
}

export function getAdhkarPlaybackPosition(): {
  currentTime: number;
  duration: number;
} {
  const session = useAdhkarSessionStore.getState().session;
  if (activePlayer && isSessionClipLoaded(session)) {
    return {
      currentTime: activePlayer.currentTime,
      duration: activePlayer.duration,
    };
  }
  // Where Play will start. Reading the player here showed the previous
  // dhikr's progress on a dhikr that had not played, and an empty bar for a
  // restored session that resumes mid-clip.
  return {
    currentTime: session?.positionSec ?? 0,
    duration: session?.durationSec ?? 0,
  };
}

export function seekAdhkarPlayback(seconds: number): void {
  const {session, dispatch} = useAdhkarSessionStore.getState();
  if (!isSessionClipLoaded(session)) {
    // Seeking the player would move the previous clip and the drag would be
    // lost. Keep it as the session's position: load() starts from it.
    if (session) dispatch({type: 'positionSaved', positionSec: seconds});
    return;
  }
  // @ai-end
  pendingSeek = null;
  try {
    activePlayer?.seekTo(seconds);
  } catch (error) {
    if (__DEV__) console.warn('[AdhkarEngine] seek failed', error);
  }
}

export function startAdhkarPlaybackEngine(
  overrides: Partial<EngineDeps> = {},
): () => void {
  const deps: EngineDeps = {...defaultDeps(), ...overrides};
  const store = useAdhkarSessionStore;
  let subscription: {remove(): void} | null = null;
  let trackSubscription: {remove(): void} | null = null;
  let confirmTimer: ReturnType<typeof setTimeout> | null = null;
  // @ai When the engine last paused the player itself (see STALE_PLAYING_MS).
  let pausedAt = 0; // @ai
  let startingTimer: ReturnType<typeof setTimeout> | null = null; // @ai
  let retried = false;
  let lockScreenToken: number | null = null;

  function ensurePlayer(): EnginePlayer {
    if (!activePlayer) activePlayer = deps.createPlayer();
    attach();
    return activePlayer;
  }

  function attach(): void {
    if (!activePlayer || subscription) return;
    subscription = activePlayer.addListener('playbackStatusUpdate', onStatus);
    trackSubscription = activePlayer.addListener(
      'lockScreenTrackCommand',
      ({command}) => skipAdhkarTrack(command),
    );
  }

  function clearConfirm(): void {
    if (confirmTimer) clearTimeout(confirmTimer);
    confirmTimer = null;
  }

  function armConfirm(token: number): void {
    clearConfirm();
    confirmTimer = setTimeout(() => {
      const s = store.getState().session;
      if (!s || s.trackToken !== token || s.status !== 'loading') return;
      if (!retried) {
        retried = true;
        tryPlay(token);
        return;
      }
      store.getState().dispatch({type: 'playFailed', token});
    }, PLAY_CONFIRM_MS);
  }

  function tryPlay(token: number): void {
    const p = ensurePlayer();
    try {
      deps.coordinator.adhkarWillPlay();
      p.play();
    } catch (error) {
      if (__DEV__) console.warn('[AdhkarEngine] play failed', error);
    }
    armConfirm(token);
  }

  function load(session: AdhkarSession): boolean {
    const item = currentItem(session);
    const source = deps.getSource(item?.audioFile ?? null);
    if (source === null) {
      store
        .getState()
        .dispatch({type: 'playFailed', token: session.trackToken});
      return false;
    }
    const p = ensurePlayer();
    p.replace(source);
    loadedToken = session.trackToken;
    // @ai-start
    loadedAt = Date.now();
    clearStartingCheck();
    // @ai-end
    confirmedToken = null;
    pendingSeek = null;
    if (session.positionSec > 0) {
      p.seekTo(session.positionSec);
      pendingSeek = {token: session.trackToken, seconds: session.positionSec};
    }
    return true;
  }

  function savePosition(): void {
    // The loaded clip must be the session's current one, or a stale time
    // would land on a dhikr that was swiped to while paused.
    if (!activePlayer || loadedToken !== store.getState().session?.trackToken)
      return;
    // @ai-start
    // The clip's length goes with it, when the player knows it: a position
    // alone cannot be drawn on the progress bar after a restart.
    const duration = activePlayer.duration;
    store.getState().dispatch({
      type: 'positionSaved',
      positionSec: activePlayer.currentTime,
      durationSec:
        Number.isFinite(duration) && duration > 0 ? duration : undefined,
    });
    // @ai-end
  }

  function applyPendingSeek(status: PlayerStatus, token: number): void {
    if (!pendingSeek || !status.isLoaded) return;
    const {token: seekToken, seconds} = pendingSeek;
    pendingSeek = null;
    if (seekToken !== token) return;
    if (Math.abs(status.currentTime - seconds) <= SEEK_TOLERANCE_SEC) return;
    try {
      activePlayer?.seekTo(seconds);
    } catch (error) {
      if (__DEV__) console.warn('[AdhkarEngine] seek failed', error);
    }
  }

  // @ai-start
  function clearStartingCheck(): void {
    if (startingTimer) clearTimeout(startingTimer);
    startingTimer = null;
  }

  // The player reported "not playing" while the session plays.
  function onNotPlaying(token: number): void {
    // iOS: that is only a pause from outside (lock screen, headphones, a
    // phone call) when the player is paused right now. After a swipe or
    // skip during playback it is not: an update of the previous clip that
    // was already on its way reports playing and confirms the new clip too
    // early, and the swap's own "not playing" updates follow. Taking those
    // as a pause made the engine really pause the new dhikr, which then
    // showed Play and stayed silent. Android reports playing through a swap.
    if (Platform.OS === 'ios' && activePlayer) {
      if (activePlayer.playing) return;
      // Still getting the new clip ready: look again shortly, for as long
      // as a first play is given to start.
      if (activePlayer.isBuffering && Date.now() - loadedAt < PLAY_CONFIRM_MS) {
        clearStartingCheck();
        startingTimer = setTimeout(() => {
          startingTimer = null;
          const s = store.getState().session;
          if (s && s.trackToken === token && s.status === 'playing')
            onNotPlaying(token);
        }, STARTING_RECHECK_MS);
        return;
      }
    }
    savePosition();
    store.getState().dispatch({type: 'playerPaused'});
  }
  // @ai-end

  // Another source took over and our pause has not reached the player yet:
  // its playing updates are stale, not a remote resume.
  function otherSourceOwnsPlayback(): boolean {
    const active = deps.coordinator.getActiveSource();
    return active === 'main' || active === 'mushaf';
  }

  // @ai-start
  // Listening time runs while the session's own clip plays: not a stale
  // clip the engine is about to stop, not while the session is paused.
  function noteListening(status: PlayerStatus): void {
    const s = store.getState().session;
    const item = s ? currentItem(s) : undefined;
    try {
      if (
        s &&
        item &&
        s.status !== 'paused' &&
        loadedToken === s.trackToken &&
        status.isLoaded &&
        status.playing
      ) {
        deps.listening?.start(
          () => ({
            dhikr_id: item.dhikrId,
            category: s.listId,
            playback_speed: '1x',
          }),
          `${s.listId}:${s.trackToken}`,
        );
        deps.listening?.progress();
      } else {
        deps.listening?.stop();
      }
    } catch (error) {
      if (__DEV__) console.warn('[AdhkarEngine] listening time failed', error);
    }
  }
  // @ai-end

  function onStatus(status: PlayerStatus): void {
    noteListening(status); // @ai
    const s = store.getState().session;
    if (!s) return;
    // @ai-start
    if (
      status.playing &&
      s.status === 'paused' &&
      (otherSourceOwnsPlayback() || Date.now() - pausedAt < STALE_PLAYING_MS)
    ) {
      // @ai-end
      activePlayer?.pause();
      return;
    }
    if (loadedToken !== s.trackToken) {
      // The loaded clip is no longer the session's dhikr (swiped while
      // paused). Lock screen or headphone play must not play it unseen:
      // stop it and play the session's current dhikr instead.
      if (status.playing && activePlayer) {
        activePlayer.pause();
        // Not after a failed load: that would retry on every status tick.
        if (s.status === 'paused' && !s.error)
          store.getState().dispatch({type: 'toggle'});
      }
      return;
    }
    applyPendingSeek(status, s.trackToken);
    if (status.playing) {
      confirmedToken = loadedToken;
      if (s.status === 'loading') {
        clearConfirm();
        store.getState().dispatch({type: 'playStarted', token: s.trackToken});
      } else if (s.status === 'paused') {
        // Play from the lock screen, headphones or Control Center.
        deps.coordinator.adhkarWillPlay();
        store.getState().dispatch({type: 'playerResumed'});
      }
      return;
    }
    if (status.didJustFinish) {
      if (confirmedToken !== loadedToken || activePlayer?.loop) return;
      store.getState().dispatch({type: 'trackEnded', token: s.trackToken});
      return;
    }
    if (s.status === 'playing') onNotPlaying(s.trackToken); // @ai
  }

  function follow(
    session: AdhkarSession | null,
    prev: AdhkarSession | null,
  ): void {
    if (!session) {
      clearConfirm();
      clearStartingCheck(); // @ai
      deps.listening?.stop(); // @ai
      if (prev && activePlayer) {
        activePlayer.pause();
        deps.lockScreen.clear(activePlayer);
        deps.coordinator.sourceDidStop('adhkar');
      }
      loadedToken = null;
      confirmedToken = null;
      lockScreenToken = null;
      return;
    }
    if (activePlayer)
      activePlayer.loop = session.mode === 'single' && session.loop;
    if (session.status === 'loading') {
      const isNewRequest =
        !prev ||
        prev.status !== 'loading' ||
        prev.trackToken !== session.trackToken;
      if (!isNewRequest) return;
      retried = false;
      if (loadedToken !== session.trackToken && !load(session)) return;
      if (activePlayer)
        activePlayer.loop = session.mode === 'single' && session.loop;
      tryPlay(session.trackToken);
      return;
    }
    if (session.status === 'playing') {
      // Also on a resume of the same track: the lock screen service may have
      // dropped the entry while paused (Quran or mushaf took over). It only
      // updates the metadata when the entry is still there.
      if (
        activePlayer &&
        (lockScreenToken !== session.trackToken || prev?.status !== 'playing')
      ) {
        lockScreenToken = session.trackToken;
        deps.lockScreen.activate(activePlayer, session);
      }
      return;
    }
    // paused
    clearConfirm();
    if (prev && prev.trackToken !== session.trackToken) {
      // Swiped while paused: the loaded clip is not the session's dhikr any
      // more. Drop it so a later play loads the new one.
      loadedToken = null;
      confirmedToken = null;
      pendingSeek = null;
      if (activePlayer && lockScreenToken !== null) {
        if (deps.coordinator.getActiveSource() === 'adhkar') {
          lockScreenToken = session.trackToken;
          deps.lockScreen.activate(activePlayer, session);
        } else {
          deps.lockScreen.clear(activePlayer);
          lockScreenToken = null;
        }
      }
    }
    if (prev && prev.status !== 'paused' && activePlayer) {
      savePosition();
      pausedAt = Date.now(); // @ai
      activePlayer.pause();
      // Keep the lock screen entry for a plain pause. Clear it only when
      // another source took over.
      if (deps.coordinator.getActiveSource() !== 'adhkar') {
        deps.lockScreen.clear(activePlayer);
        lockScreenToken = null;
      }
    }
  }

  attach();
  // A provider handover restarts the engine mid-playback, and stopSync took
  // the lock screen entry with it.
  const initial = store.getState().session;
  if (initial?.status === 'playing') follow(initial, null);

  const unsubscribe = store.subscribe((state, prevState) => {
    if (state.session !== prevState.session)
      follow(state.session, prevState.session);
  });

  // Spec 3.5: keep the position when the app leaves the foreground.
  const appStateSubscription = AppState.addEventListener(
    'change',
    nextState => {
      if (nextState === 'background' || nextState === 'inactive')
        savePosition();
    },
  );

  return () => {
    unsubscribe();
    appStateSubscription.remove();
    subscription?.remove();
    subscription = null;
    trackSubscription?.remove();
    trackSubscription = null;
    clearConfirm();
    clearStartingCheck(); // @ai
  };
}
