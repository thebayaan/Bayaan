/**
 * LockScreenService - Bridges playerStore state to system lock screen controls
 *
 * Uses expo-audio's built-in lock screen API (setActiveForLockScreen / updateLockScreenMetadata).
 * Remote commands (play, pause, seek, skip) are handled natively by expo-audio — no JS routing needed.
 *
 * This service only manages: which player is active for lock screen, and metadata updates.
 * The exception is adhkar's next / previous (patched expo-audio trackControls),
 * which the adhkar engine handles in JS.
 */

import {Platform} from 'react-native';
import type {AudioPlayer, AudioMetadata} from 'expo-audio';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {
  useMushafPlayerStore,
  type MushafPlayerStoreState, // @ai
} from '@/store/mushafPlayerStore';
import {expoAudioService} from './ExpoAudioService';
import {mushafAudioService} from './MushafAudioService';
import {audioCoordinator} from './AudioCoordinator';
import type {AdhkarSession} from '@/services/adhkar/playback/types';
import {
  cachedAdhkarArtworkUri,
  loadAdhkarArtworkUri,
} from '@/services/adhkar/playback/adhkarArtwork';
import {
  adhkarTrackControls,
  type AdhkarTrackControls,
} from '@/services/adhkar/playback/trackControls';
import branding from '@/config/branding';
import i18n from '@/i18n';
// @ai-start
import {Asset} from 'expo-asset';
import {getLocalReciterImage} from '@/utils/reciterImageLookup';
import {SURAHS} from '@/data/surahData';
import {
  getReciterDisplayName,
  getSurahDisplayName,
  getTrackArtistDisplay,
  getTrackDisplayTitle,
} from '@/i18n/format';

/**
 * An artwork url that the native now-playing layers can load.
 *
 * A track's `artwork` is not always one. A reciter whose photo ships with
 * the app has an asset reference there, which in an Android release build is
 * a bare drawable name; with no photo it is a `data:` url; an untagged
 * upload has ''. expo-audio on Android reads the field as a java.net.URL,
 * which rejects all three, and that rejects the whole call: the lock screen
 * and notification controls (and the playback service behind them) were
 * never set up for those tracks.
 */
const LOADABLE_ARTWORK = /^(https?|file):\/\//i;

/** Bundled reciter photos, as file urls, by reciter name. */
const bundledArtwork = new Map<string, string>();

/** Copies a reciter's bundled photo to a file the native layers can load. */
async function loadBundledArtwork(reciterName: string): Promise<string | null> {
  const cached = bundledArtwork.get(reciterName);
  if (cached) return cached;
  const assetId = getLocalReciterImage(reciterName);
  if (assetId === undefined) return null;
  const asset = Asset.fromModule(assetId);
  await asset.downloadAsync();
  const uri = asset.localUri ?? asset.uri;
  if (!uri || !LOADABLE_ARTWORK.test(uri)) return null;
  bundledArtwork.set(reciterName, uri);
  return uri;
}
// @ai-end

// @ai-start
function surahNameOf(surah: number): string | null {
  // The name the app shows: the Arabic one when the app is in Arabic.
  const data = SURAHS.find(s => s.id === surah);
  return data ? getSurahDisplayName(data) : null;
}

/**
 * The Mushaf reciter as the app shows it. The store keeps the English name;
 * in Arabic the lock screen showed it under an Arabic player bar.
 */
function mushafArtist(reciterName: string | null): string {
  return reciterName ? getReciterDisplayName({name: reciterName}) : 'Quran';
}

/**
 * Lock screen title for mushaf playback: "Al-Baqarah · 2:4", with the verse
 * in the numbering of the mushaf on screen (the player bar's label). The
 * surah name alone when the surah plays without verse tracking, or when what
 * is recited has no verse number in that mushaf. Null until the first verse
 * of a tracked surah is known (the title is left as it is meanwhile).
 */
export function mushafLockScreenTitle(
  state: Pick<
    MushafPlayerStoreState,
    'currentSurah' | 'currentVerseKey' | 'currentVerseLabel' | 'numberingMode'
  >,
  surahName: (surah: number) => string | null = surahNameOf,
): string | null {
  const {currentSurah, currentVerseKey, currentVerseLabel, numberingMode} =
    state;
  if (currentSurah <= 0) return null;
  const name = surahName(currentSurah);
  if (numberingMode === 'disabled') return name;
  if (!currentVerseKey) return null;
  if (!currentVerseLabel) return name;
  return name ? `${name} · ${currentVerseLabel}` : currentVerseLabel;
}
// @ai-end

/** Lock screen title for adhkar playback: "Morning Adhkar · 4 of 23". */
export function adhkarLockScreenTitle(
  session: AdhkarSession,
  position: (current: number, total: number) => string,
): string {
  return `${session.listTitle} · ${position(session.index + 1, session.items.length)}`;
}

// Lists recited by Alafasy (the credits: morning and evening adhkar and the
// Quranic duas). The rest of Hisn al-Muslim, and Saved, show the app name.
const ALAFASY_LISTS: ReadonlySet<string> = new Set([
  'morning-adhkar',
  'evening-adhkar',
  'quranic-duas',
]);

export interface AdhkarLockScreenLabels {
  position: (current: number, total: number) => string;
  alafasy: string;
  appName: string;
}

/**
 * Lock screen metadata for adhkar playback: the dhikr's place in the list,
 * the reciter (or the app name), the list as the album, and the list's
 * artwork once resolved.
 */
export function adhkarLockScreenMetadata(
  session: AdhkarSession,
  labels: AdhkarLockScreenLabels,
  artworkUrl?: string,
): AudioMetadata {
  const metadata: AudioMetadata = {
    title: adhkarLockScreenTitle(session, labels.position),
    artist: ALAFASY_LISTS.has(session.listId) ? labels.alafasy : labels.appName,
    albumTitle: session.listTitle,
  };
  if (artworkUrl) metadata.artworkUrl = artworkUrl;
  return metadata;
}

function sameTrackControls(
  a: AdhkarTrackControls | null,
  b: AdhkarTrackControls | null,
): boolean {
  if (!a || !b) return a === b;
  return a.previous === b.previous && a.next === b.next;
}

function adhkarLabels(): AdhkarLockScreenLabels {
  return {
    position: (current, total) =>
      i18n.t('home:adhkar.position', {current, total}),
    alafasy: i18n.t('settings:credits.items.alafasyTitle'),
    appName: branding.appName,
  };
}

class LockScreenService {
  private static instance: LockScreenService;
  private storeUnsubscribe: (() => void) | null = null;
  private mushafStoreUnsubscribe: (() => void) | null = null;
  private lastTrackId: string | null = null;
  private isMushafActive = false;
  private lastMushafTitle: string | null = null; // @ai
  private lastMushafArtist: string | null = null; // @ai
  // @ai The Mushaf player that holds the lock screen entry. A new one is
  // made for every surah.
  private lastMushafPlayer: AudioPlayer | null = null;
  private carMode = false;
  private carAyahLabel: string | null = null;
  private adhkarPlayer: AudioPlayer | null = null;
  private adhkarActive = false;
  private adhkarSession: AdhkarSession | null = null;
  // The next / previous last given to the adhkar entry; null when off.
  private adhkarTrackControls: AdhkarTrackControls | null = null;
  // Set when clearAdhkar() skips restoring main because the Mushaf is taking
  // over (e.g. 'loading'). Flushed if the Mushaf settles into 'idle'/'paused'
  // without claiming the lock screen.
  private restoreMainAfterMushafLoad = false;

  private constructor() {}

  static getInstance(): LockScreenService {
    if (!LockScreenService.instance) {
      LockScreenService.instance = new LockScreenService();
    }
    return LockScreenService.instance;
  }

  /**
   * Start syncing store state to lock screen metadata.
   * expo-audio handles remote commands and playback state natively.
   */
  async startSync(): Promise<void> {
    this.subscribeToStore();
    this.subscribeToMushafStore();
    if (!this.syncInitialMushafState()) {
      this.syncCurrentState();
    }

    if (__DEV__) console.log('[LockScreenService] Sync started');
  }

  /**
   * Stop all syncing and clear lock screen.
   */
  stopSync(): void {
    if (this.storeUnsubscribe) {
      this.storeUnsubscribe();
      this.storeUnsubscribe = null;
    }
    if (this.mushafStoreUnsubscribe) {
      this.mushafStoreUnsubscribe();
      this.mushafStoreUnsubscribe = null;
    }

    // Clear lock screen for both players
    this.clearPlayer(expoAudioService.getPlayer());
    this.clearPlayer(mushafAudioService.getPlayer());
    if (this.adhkarPlayer) {
      this.clearPlayer(this.adhkarPlayer);
      this.adhkarPlayer = null;
      this.adhkarSession = null;
      this.adhkarTrackControls = null;
      this.adhkarActive = false;
    }

    this.lastTrackId = null;
    this.restoreMainAfterMushafLoad = false;
    this.clearMushafState();

    if (__DEV__) console.log('[LockScreenService] Sync stopped');
  }

  /**
   * Alias for stopSync — no separate native teardown needed with expo-audio.
   */
  async cleanup(): Promise<void> {
    this.stopSync();
    if (__DEV__) console.log('[LockScreenService] Cleaned up');
  }

  /**
   * While a car is connected, hide the 10s skip buttons so CarPlay shows
   * previous / next surah instead. Restored on disconnect. On Android this
   * only affects the phone notification.
   */
  setCarMode(enabled: boolean): void {
    if (this.carMode === enabled) return;
    this.carMode = enabled;
    if (this.adhkarPlayer && this.adhkarActive && this.adhkarSession) {
      this.applyAdhkarTrackControls(
        this.adhkarPlayer,
        this.trackControlsFor(this.adhkarSession),
      );
    }
    if (this.isMushafActive || this.adhkarPlayer) return;
    const {queue} = usePlayerStore.getState();
    const track = queue.tracks[queue.currentIndex];
    if (track) this.activateMainPlayer(track);
  }

  /**
   * Car mode only: the current ayah ("Ayah 12 of 110") shown after the
   * reciter on CarPlay's Now Playing, which reads the lock screen metadata.
   * iOS only: Android Auto reads the car bridge's now playing instead, and
   * expo-audio on Android reloads the artwork on every metadata update.
   * Null clears it.
   */
  setCarAyahLabel(label: string | null): void {
    if (Platform.OS !== 'ios') return;
    if (this.carAyahLabel === label) return;
    this.carAyahLabel = label;
    if (this.isMushafActive || this.adhkarPlayer) return;
    const player = expoAudioService.getPlayer();
    const {queue} = usePlayerStore.getState();
    const track = queue.tracks[queue.currentIndex];
    if (!player || !track) return;
    try {
      player.updateLockScreenMetadata(this.mainMetadata(track));
    } catch {
      // Player may not be active for the lock screen yet
    }
  }

  /** True while the adhkar session holds the lock screen entry. */
  isAdhkarHeld(): boolean {
    return this.adhkarPlayer !== null;
  }

  // @ai-start
  /**
   * Next / previous from the car while verse audio from the Mushaf holds the
   * entry: moves by verse there and returns true. They used to skip in the
   * surah queue underneath, which started another recitation over the one
   * the car was showing. False when the Mushaf does not hold the entry.
   * iOS only: CarPlay's Now Playing shows this entry, but Android Auto shows
   * the car bridge's now playing, the surah queue. There next / previous
   * stay with that queue, as moving verse audio it does not show (often
   * paused) left its screen as it was.
   */
  skipMushafVerseIfHeld(forward: boolean): boolean {
    if (Platform.OS !== 'ios') return false;
    if (this.lastMushafPlayer === null) return false;
    const mushaf = useMushafPlayerStore.getState();
    if (forward) mushaf.nextVerse();
    else mushaf.previousVerse();
    return true;
  }
  // @ai-end

  /** True while the adhkar entry shows its own next / previous. */
  hasAdhkarTrackControls(): boolean {
    return this.adhkarTrackControls !== null;
  }

  // ========== PRIVATE ==========

  private clearMushafState(): void {
    this.isMushafActive = false;
    this.lastMushafTitle = null;
    this.lastMushafArtist = null;
    this.lastMushafPlayer = null;
  }

  private clearPlayer(player: AudioPlayer | null): void {
    try {
      player?.clearLockScreenControls();
    } catch {
      // Player may already be removed
    }
  }

  /**
   * Restore the Mushaf lock screen entry if startSync() runs while verse audio
   * is already active (for example after an ExpoAudioProvider handover), so the
   * main player does not steal the entry.
   */
  private syncInitialMushafState(): boolean {
    if (typeof useMushafPlayerStore.getState !== 'function') return false;
    const mushaf = useMushafPlayerStore.getState();
    if (!mushaf) return false;
    const activeSource = audioCoordinator.getActiveSource?.();
    const mushafOwnsPlayback =
      (mushaf.playbackState === 'playing' &&
        activeSource !== 'main' &&
        activeSource !== 'adhkar') ||
      (mushaf.playbackState === 'paused' && activeSource === 'mushaf');
    if (!mushafOwnsPlayback) return false;

    const mushafPlayer = mushafAudioService.getPlayer();
    if (!mushafPlayer) return false;

    this.isMushafActive = true;
    const title = mushafLockScreenTitle(mushaf);
    const artist = mushafArtist(mushaf.reciterName);
    const initialTitle = title ?? surahNameOf(mushaf.currentSurah) ?? 'Quran';
    if (this.activateMushafPlayer(initialTitle, artist)) {
      this.lastMushafPlayer = mushafPlayer;
      this.lastMushafTitle = title;
      this.lastMushafArtist = artist;
    }
    return true;
  }

  private syncCurrentState(): void {
    const state = usePlayerStore.getState();
    const {queue} = state;
    const currentTrack = queue.tracks[queue.currentIndex];

    if (currentTrack) {
      this.lastTrackId = currentTrack.id;
      this.activateMainPlayer(currentTrack);
    }
  }

  private mainMetadata(track: {
    title: string;
    artist: string;
    artwork?: string;
    reciterName?: string; // @ai
    // @ai-start
    surahId?: string;
    reciterId?: string;
    isUserUpload?: boolean;
    // @ai-end
  }): AudioMetadata {
    const label = this.carMode ? this.carAyahLabel : null;
    // @ai-start
    // Only an artwork url that the native side can load (see
    // LOADABLE_ARTWORK): the track's own, or the bundled photo once it has
    // been copied to a file.
    const artworkUrl =
      track.artwork && LOADABLE_ARTWORK.test(track.artwork)
        ? track.artwork
        : track.reciterName
          ? bundledArtwork.get(track.reciterName)
          : undefined;
    // The names as the app shows them. Tracks are queued with the English
    // surah and reciter names, so in Arabic the lock screen and notification
    // said "Al-Baqarah" under a player that says "البقرة".
    const title = getTrackDisplayTitle(track);
    const artist = getTrackArtistDisplay(track);
    // @ai-end
    return {
      title, // @ai
      artist: label ? `${artist} · ${label}` : artist, // @ai
      ...(artworkUrl ? {artworkUrl} : {}), // @ai
    };
  }

  private activateMainPlayer(track: {
    id?: string; // @ai
    title: string;
    artist: string;
    artwork?: string;
    reciterName?: string; // @ai
    // @ai-start
    surahId?: string;
    reciterId?: string;
    isUserUpload?: boolean;
    // @ai-end
    duration?: number;
  }): void {
    const player = expoAudioService.getPlayer();
    if (!player) return;
    this.restoreMainAfterMushafLoad = false;

    const metadata = this.mainMetadata(track);
    const options = {
      showSeekForward: !this.carMode,
      showSeekBackward: !this.carMode,
    };

    try {
      player.setActiveForLockScreen(true, metadata, options);
    } catch (error) {
      // @ai-start
      // The controls matter more than the picture: try once without it.
      console.warn('[LockScreenService] Failed to activate main player:', error);
      try {
        player.setActiveForLockScreen(
          true,
          {title: metadata.title, artist: metadata.artist},
          options,
        );
      } catch (retryError) {
        console.warn(
          '[LockScreenService] Failed to activate main player without artwork:',
          retryError,
        );
      }
      // @ai-end
    }

    // @ai-start
    // A bundled photo is not a url yet. Copy it to a file and add it, if this
    // track still holds the lock screen by then.
    if (!metadata.artworkUrl && track.reciterName) {
      const {reciterName} = track;
      loadBundledArtwork(reciterName)
        .then(uri => {
          if (!uri || this.isMushafActive || this.adhkarPlayer) return;
          const {queue} = usePlayerStore.getState();
          const current = queue.tracks[queue.currentIndex];
          if (!current || current.reciterName !== reciterName) return;
          if (track.id !== undefined && current.id !== track.id) return;
          expoAudioService
            .getPlayer()
            ?.updateLockScreenMetadata(this.mainMetadata(current));
        })
        .catch(() => undefined);
    }
    // @ai-end
  }

  private activateMushafPlayer(title: string, artist: string): boolean {
    const player = mushafAudioService.getPlayer();
    if (!player) return false;
    this.restoreMainAfterMushafLoad = false;

    // Deactivate main player first
    this.clearPlayer(expoAudioService.getPlayer());
    this.lastTrackId = null; // @ai The main entry is gone until it plays again.

    const metadata: AudioMetadata = {
      title,
      artist,
    };

    try {
      player.setActiveForLockScreen(true, metadata, {
        showSeekForward: false,
        showSeekBackward: false,
      });
      return true;
    } catch (error) {
      if (__DEV__)
        console.warn(
          '[LockScreenService] Failed to activate mushaf player:',
          error,
        );
      return false;
    }
  }

  /**
   * Adhkar keeps its lock screen entry while paused, so lock screen play can
   * resume it. Whenever the Quran or mushaf takes the lock screen, that entry
   * goes, because the engine never hears about a start on an already paused
   * session.
   */
  private dropAdhkarEntry(): void {
    if (!this.adhkarPlayer) return;
    this.clearPlayer(this.adhkarPlayer);
    this.adhkarPlayer = null;
    this.adhkarSession = null;
    this.adhkarTrackControls = null;
    this.adhkarActive = false;
    this.lastTrackId = null;
  }

  private subscribeToStore(): void {
    this.storeUnsubscribe = usePlayerStore.subscribe(state => {
      const {queue} = state;
      const currentTrack = queue.tracks[queue.currentIndex];

      // @ai The queue has no current track any more, for example after
      // playerStore.cleanup() (Settings -> Clear cache), which pauses the
      // main player before it resets the queue. Clear the main player's lock
      // screen and notification controls once. Without this, a remote Play
      // there resumed the old source while the app showed no player. This
      // comes before the Mushaf and adhkar returns: clearLockScreenControls()
      // is a native no-op unless the main player holds the entry. A track
      // change cannot get here: every queue write sets the tracks and the
      // index together.
      if (!currentTrack && this.lastTrackId !== null) {
        this.clearPlayer(expoAudioService.getPlayer());
        this.lastTrackId = null;
        return;
      }

      // @ai-start
      // The Mushaf keeps the lock screen only until the main player actually
      // plays, like the adhkar entry below. Its override was only dropped
      // when verse audio went idle (Stop), but starting a surah leaves it
      // paused, so after any use of verse audio the lock screen stopped
      // following the main player: it showed an old surah for the rest of
      // the session.
      if (this.isMushafActive) {
        if (
          state.playback?.state !== 'playing' ||
          audioCoordinator.getActiveSource?.() !== 'main'
        )
          return;
        this.clearMushafState();
        this.clearPlayer(mushafAudioService.getPlayer());
        this.lastTrackId = null;
      }
      // @ai-end
      // A held adhkar entry blocks main track changes only until the main
      // player actually plays; then the entry is dropped and main takes over.
      // The coordinator decides who plays: right after adhkarWillPlay paused
      // the main player, its store can still read 'playing' for a moment.
      if (this.adhkarPlayer) {
        const activeSource = audioCoordinator.getActiveSource?.();
        if (
          state.playback?.state !== 'playing' ||
          activeSource === 'adhkar' ||
          activeSource === 'mushaf'
        )
          return;
        this.dropAdhkarEntry();
      }

      // Update when track changes
      if (currentTrack && currentTrack.id !== this.lastTrackId) {
        this.lastTrackId = currentTrack.id;
        this.activateMainPlayer(currentTrack);
      }
    });
  }

  private subscribeToMushafStore(): void {
    this.mushafStoreUnsubscribe = useMushafPlayerStore.subscribe(state => {
      const {playbackState, reciterName} = state; // @ai
      const activeSource = audioCoordinator.getActiveSource?.();

      // A held adhkar entry blocks mushaf updates until verse audio actually
      // plays and has taken the coordinator (same rule as subscribeToStore).
      if (this.adhkarPlayer) {
        if (
          playbackState !== 'playing' ||
          activeSource === 'adhkar' ||
          activeSource === 'main'
        )
          return;
        this.dropAdhkarEntry();
      }

      // Detect mushaf becoming active. Only 'playing' claims the lock screen
      // when the Mushaf does not already hold it: 'loading' alone (e.g. Next on
      // the last verse while paused, or a start awaiting timings while another
      // player plays) must not flip isMushafActive or steal lock screen controls.
      if (
        playbackState === 'playing' &&
        activeSource !== 'main' &&
        activeSource !== 'adhkar'
      ) {
        this.restoreMainAfterMushafLoad = false;
        if (!this.isMushafActive) {
          this.isMushafActive = true;
          if (__DEV__)
            console.log('[LockScreenService] Mushaf override activated');
        }
      }

      if (!this.isMushafActive) {
        if (
          this.restoreMainAfterMushafLoad &&
          (playbackState === 'idle' || playbackState === 'paused')
        ) {
          this.restoreMainAfterMushafLoad = false;
          if (!this.adhkarPlayer) this.syncCurrentState();
        }
        return;
      }

      // Detect mushaf becoming idle — revert to main player
      if (playbackState === 'idle') {
        this.clearMushafState();

        // Clear mushaf lock screen and restore main player, unless adhkar
        // holds the lock screen.
        this.clearPlayer(mushafAudioService.getPlayer());
        this.lastTrackId = null;
        if (!this.adhkarPlayer) this.syncCurrentState();

        if (__DEV__) console.log('[LockScreenService] Mushaf override cleared');
        return;
      }

      // @ai-start
      // Update metadata when the title or artist changes: a new verse, a new
      // surah even when it has no verse tracking (it must not keep the previous
      // surah's title), or a reciter/language change.
      const title = mushafLockScreenTitle(state);
      const artist = mushafArtist(reciterName);
      // Verse audio that is playing takes the lock screen. Before this the
      // Mushaf player only ever had its metadata updated, which does nothing
      // on a player that does not hold the entry: the lock screen kept
      // showing the main player's last surah, its play button started that
      // surah, and its pause button did nothing to the verse audio. A new
      // player is made for every surah, so each one claims the entry.
      // A new player that stays paused claims it too: Next on the last verse
      // while paused cues the next surah without playing it, and releasing
      // the old player cleared the entry on iOS, so the lock screen and
      // headphone buttons did nothing until Play was tapped in the app.
      const mushafPlayer = mushafAudioService.getPlayer();
      if (
        (playbackState === 'playing' || playbackState === 'paused') &&
        activeSource !== 'main' &&
        activeSource !== 'adhkar' &&
        mushafPlayer &&
        mushafPlayer !== this.lastMushafPlayer
      ) {
        const initialTitle =
          title ?? surahNameOf(state.currentSurah) ?? 'Quran';
        if (this.activateMushafPlayer(initialTitle, artist)) {
          this.lastMushafPlayer = mushafPlayer;
          this.lastMushafTitle = title;
          this.lastMushafArtist = artist;
          return;
        }
        this.lastMushafPlayer = null;
      }
      // Wait until a newly created surah player claims the lock screen before
      // pushing metadata updates to it (updateLockScreenMetadata is a no-op
      // while a player does not hold the entry).
      if (
        this.lastMushafPlayer !== null &&
        mushafPlayer !== this.lastMushafPlayer
      ) {
        return;
      }
      if (
        title &&
        (title !== this.lastMushafTitle || artist !== this.lastMushafArtist)
      ) {
        this.lastMushafTitle = title;
        this.lastMushafArtist = artist;
        try {
          if (mushafPlayer) {
            mushafPlayer.updateLockScreenMetadata({
              title,
              artist,
            });
          }
        } catch {
          // Silently ignore metadata update failures
        }
      }
      // @ai-end
    });
  }

  /**
   * Show the adhkar session on the lock screen. Called once per track; the
   * same player already active only gets new metadata.
   */
  activateAdhkar(player: AudioPlayer, session: AdhkarSession): void {
    const cachedArtwork = cachedAdhkarArtworkUri(session.listId);
    const artworkUrl =
      cachedArtwork && LOADABLE_ARTWORK.test(cachedArtwork)
        ? cachedArtwork
        : undefined;
    const labels = adhkarLabels();
    const metadata = adhkarLockScreenMetadata(session, labels, artworkUrl);
    const metadataWithoutArtwork = artworkUrl
      ? adhkarLockScreenMetadata(session, labels)
      : metadata;
    const trackControls = this.trackControlsFor(session);

    if (this.adhkarPlayer === player && this.adhkarActive) {
      this.adhkarSession = session;
      try {
        player.updateLockScreenMetadata(metadata);
      } catch (error) {
        console.warn(
          '[LockScreenService] Failed to update adhkar metadata:',
          error,
        );
        if (artworkUrl) {
          try {
            player.updateLockScreenMetadata(metadataWithoutArtwork);
          } catch (retryError) {
            console.warn(
              '[LockScreenService] Failed to update adhkar metadata without artwork:',
              retryError,
            );
          }
        }
      }
      this.applyAdhkarTrackControls(player, trackControls);
    } else {
      this.adhkarPlayer = player;
      this.adhkarSession = session;
      this.restoreMainAfterMushafLoad = false;
      // adhkarWillPlay leaves the mushaf 'paused', not 'idle', so its
      // override would otherwise outlive it and restore main on a later stop.
      this.clearMushafState();
      this.clearPlayer(expoAudioService.getPlayer());
      this.clearPlayer(mushafAudioService.getPlayer());
      const options = {
        showSeekForward: false,
        showSeekBackward: false,
        ...(trackControls ? {trackControls} : {}),
      };
      let activated = false;
      try {
        player.setActiveForLockScreen(true, metadata, options);
        activated = true;
      } catch (error) {
        console.warn(
          '[LockScreenService] Failed to activate adhkar player:',
          error,
        );
        if (artworkUrl) {
          try {
            player.setActiveForLockScreen(
              true,
              metadataWithoutArtwork,
              options,
            );
            activated = true;
          } catch (retryError) {
            console.warn(
              '[LockScreenService] Failed to activate adhkar player without artwork:',
              retryError,
            );
          }
        }
      }
      if (!activated) return;
      this.adhkarActive = true;
      this.adhkarTrackControls = trackControls;
    }
    if (!artworkUrl) this.loadAdhkarArtwork(player, session.listId);
  }

  /**
   * The adhkar entry's next / previous. Off on iOS while a car is connected:
   * CarPlay registers its own next / previous on the shared remote command
   * center and sends them through the car bridge, which routes them to the
   * session (two targets would skip twice).
   */
  private trackControlsFor(session: AdhkarSession): AdhkarTrackControls | null {
    if (this.carMode && Platform.OS === 'ios') return null;
    return adhkarTrackControls(session);
  }

  /** Updates the entry's next / previous when they change. */
  private applyAdhkarTrackControls(
    player: AudioPlayer,
    controls: AdhkarTrackControls | null,
  ): void {
    if (sameTrackControls(this.adhkarTrackControls, controls)) return;
    this.adhkarTrackControls = controls;
    try {
      // Absent on binaries built without the expo-audio patch.
      player.setLockScreenTrackControls?.(controls);
    } catch (error) {
      if (__DEV__)
        console.warn(
          '[LockScreenService] Adhkar track controls failed:',
          error,
        );
    }
  }

  /**
   * Adds the list's artwork once its file is ready, if the same player still
   * holds the lock screen for the same list.
   */
  private loadAdhkarArtwork(player: AudioPlayer, listId: string): void {
    loadAdhkarArtworkUri(listId)
      .then(uri => {
        const session = this.adhkarSession;
        if (
          !uri ||
          !LOADABLE_ARTWORK.test(uri) ||
          this.adhkarPlayer !== player ||
          !this.adhkarActive ||
          session?.listId !== listId
        )
          return;
        player.updateLockScreenMetadata(
          adhkarLockScreenMetadata(session, adhkarLabels(), uri),
        );
      })
      .catch(error => {
        console.warn('[LockScreenService] Adhkar artwork failed:', error);
      });
  }

  private isMushafTakingOver(): boolean {
    if (audioCoordinator.getActiveSource?.() === 'mushaf') return true;
    const playbackState =
      typeof useMushafPlayerStore.getState === 'function'
        ? useMushafPlayerStore.getState()?.playbackState
        : undefined;
    return playbackState === 'playing' || playbackState === 'loading';
  }

  /**
   * Remove the adhkar entry and restore the main player's. A no-op when the
   * entry already went to another source, and main is not restored over a
   * playing mushaf.
   */
  clearAdhkar(player: AudioPlayer): void {
    if (this.adhkarPlayer !== player) return;
    this.clearPlayer(player);
    this.adhkarPlayer = null;
    this.adhkarSession = null;
    this.adhkarTrackControls = null;
    this.adhkarActive = false;
    this.lastTrackId = null;
    if (!this.isMushafActive) {
      if (this.isMushafTakingOver()) {
        this.restoreMainAfterMushafLoad = true;
      } else {
        this.syncCurrentState();
      }
    }
  }
}

export const lockScreenService = LockScreenService.getInstance();
