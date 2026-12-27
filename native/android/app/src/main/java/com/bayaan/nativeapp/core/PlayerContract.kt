package com.bayaan.nativeapp.core

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.Stable
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioNotice
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiRepeatStudioSnapshot
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiTrackControls
import com.bayaan.core.ffi.FfiWordPlaybackState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackState
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/**
 * Shared UI <-> Media3 playback contract between the Compose app shell (`ui/player/`,
 * `ui/mushaf/`, `ui/adhkar/`, `ui/home/`, `ui/reciters/`, `ui/surahs/`, `ui/collection/`)
 * and the pure Rust-driven Media3 executor (`media/BayaanPlaybackController`).
 *
 * Portable audio arbitration, queue management, repeat studio, sleep timer, and
 * `TimingNumberingService` rules live 100% in shared Rust (`crates/bayaan-audio`).
 */

/**
 * Dynamic transport capabilities driven by Rust's `UnifiedAudioState` and advertised to
 * Android Media3 (`BayaanForwardingPlayer.getAvailableCommands()`), SystemUI, lock screen,
 * Bluetooth headsets, Wear OS, and Android Auto.
 */
@Immutable
data class RemoteCapabilities(
    val canPlay: Boolean = false,
    val canPause: Boolean = false,
    val canSeek: Boolean = false,
    val canSkipNext: Boolean = false,
    val canSkipPrevious: Boolean = false,
    val canStop: Boolean = false,
)

/**
 * Explicit Adhkar Play-All lock-screen Next/Previous controls (`LockScreenService.ts`).
 * `null` during single-dhikr playback or non-Adhkar channels so Media3 suppresses
 * `COMMAND_SEEK_TO_NEXT` / `COMMAND_SEEK_TO_PREVIOUS` for single-dhikr playback.
 */
@Immutable
data class AdhkarTrackControls(
    val previous: Boolean = false,
    val next: Boolean = false,
) {
    companion object {
        fun fromFfi(ffi: FfiTrackControls): AdhkarTrackControls =
            AdhkarTrackControls(previous = ffi.previous, next = ffi.next)
    }
}

/**
 * All 7 canonical bundled ambient soundscapes matching `audio_contract_reference.json`
 * (`types/ambient.ts`), Rust `FfiAmbientSoundId`, and `bayaan_data/audio/ambient/<sound>.mp3`.
 */
enum class AmbientSound(
    val id: String,
    val displayName: String,
    val bundledFileName: String,
    val assetUri: String,
) {
    RAIN("rain", "Rain", "rain.mp3", "asset:///audio/ambient/rain.mp3"),
    FOREST("forest", "Forest", "forest.mp3", "asset:///audio/ambient/forest.mp3"),
    OCEAN("ocean", "Ocean", "ocean.mp3", "asset:///audio/ambient/ocean.mp3"),
    STREAM("stream", "Stream", "stream.mp3", "asset:///audio/ambient/stream.mp3"),
    THUNDER("thunder", "Thunder", "thunder.mp3", "asset:///audio/ambient/thunder.mp3"),
    FIREPLACE("fireplace", "Fireplace", "fireplace.mp3", "asset:///audio/ambient/fireplace.mp3"),
    WIND("wind", "Wind", "wind.mp3", "asset:///audio/ambient/wind.mp3");

    fun toFfi(): FfiAmbientSoundId = when (this) {
        RAIN -> FfiAmbientSoundId.RAIN
        FOREST -> FfiAmbientSoundId.FOREST
        OCEAN -> FfiAmbientSoundId.OCEAN
        STREAM -> FfiAmbientSoundId.STREAM
        THUNDER -> FfiAmbientSoundId.THUNDER
        FIREPLACE -> FfiAmbientSoundId.FIREPLACE
        WIND -> FfiAmbientSoundId.WIND
    }

    companion object {
        /** Authoritative default ambient gain (`DEFAULT_AMBIENT_VOLUME = 0.3`). */
        const val DEFAULT_VOLUME: Float = 0.30f

        fun fromId(id: String?): AmbientSound? =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) }

        fun fromFfi(ffi: FfiAmbientSoundId): AmbientSound = when (ffi) {
            FfiAmbientSoundId.RAIN -> RAIN
            FfiAmbientSoundId.FOREST -> FOREST
            FfiAmbientSoundId.OCEAN -> OCEAN
            FfiAmbientSoundId.STREAM -> STREAM
            FfiAmbientSoundId.THUNDER -> THUNDER
            FfiAmbientSoundId.FIREPLACE -> FIREPLACE
            FfiAmbientSoundId.WIND -> WIND
        }
    }
}

/** Single-sound ambient playback state synchronized with Rust `FfiAmbientMixerState`. */
@Immutable
data class AmbientState(
    val sound: AmbientSound? = null,
    val isEnabled: Boolean = false,
    val volume: Float = AmbientSound.DEFAULT_VOLUME,
    val isDucked: Boolean = false,
    val pauseWithMain: Boolean = true,
    val isPausedWithMain: Boolean = false,
    val isPausedForMic: Boolean = false,
    val isFadingOut: Boolean = false,
) {
    val isAudible: Boolean
        get() = isEnabled && sound != null && !isPausedWithMain && !isPausedForMic
}

/** Rust-driven sleep timer state (`FfiSleepTimerState`). */
@Immutable
data class SleepTimerState(
    val isActive: Boolean = false,
    val remainingMs: Long = 0L,
    val stopAtEndOfSurah: Boolean = false,
    val durationMinutes: Int? = null,
    val selectedOptionKey: String? = null,
)

/** Immutable UI projection over Rust-owned `RepeatStudioController` (`FfiRepeatStudioSnapshot`). */
@Immutable
data class RepeatStudioUiState(
    val isActive: Boolean = false,
    val source: AudioSourceKind = AudioSourceKind.MAIN,
    val surah: Int = 1,
    val fromAyah: Int = 1,
    val toAyah: Int = 1,
    val verseRepeatCount: Int = 1,
    val rangeRepeatCount: Int = 1,
    val versePlayCount: Int = 1,
    val rangePlayCount: Int = 1,
    val currentEntryAyah: Int = 0,
    val numberingMode: FfiTimingNumberingMode = FfiTimingNumberingMode.HAFS,
    val pendingSeekTargetMs: Long? = null,
    val pendingInitialSeek: Boolean = false,
) {
    companion object {
        fun fromFfi(snapshot: FfiRepeatStudioSnapshot): RepeatStudioUiState = RepeatStudioUiState(
            isActive = snapshot.active,
            source = snapshot.source.toAppModel(),
            surah = snapshot.surah.toInt(),
            fromAyah = snapshot.fromAyah.toInt(),
            toAyah = snapshot.toAyah.toInt(),
            verseRepeatCount = snapshot.verseRepeatCount.toInt(),
            rangeRepeatCount = snapshot.rangeRepeatCount.toInt(),
            versePlayCount = snapshot.versePlayCount.toInt(),
            rangePlayCount = snapshot.rangePlayCount.toInt(),
            currentEntryAyah = snapshot.currentEntryAyah.toInt(),
            numberingMode = snapshot.numberingMode,
            pendingSeekTargetMs = snapshot.pendingSeekTargetMs?.toLong(),
            pendingInitialSeek = snapshot.pendingInitialSeek,
        )
    }
}

/** Structured user-facing audio/rewayah/failure notice emitted by Rust `UnifiedAudioState`. */
@Immutable
data class AudioNotice(
    val kind: FfiAudioNoticeKind,
    val preset: FfiAudioNoticePreset,
    val title: String,
    val message: String? = null,
    val rewayah: RewayahId? = null,
    val surah: Int? = null,
    val dedupeKey: String,
    val emittedAtMs: Long = 0L,
) {
    companion object {
        fun fromFfi(ffi: FfiAudioNotice, emittedAtMs: Long = 0L): AudioNotice = AudioNotice(
            kind = ffi.kind,
            preset = ffi.preset,
            title = ffi.title,
            message = ffi.message,
            rewayah = ffi.rewayah?.toAppModel(),
            surah = ffi.surah?.toInt(),
            dedupeKey = ffi.dedupeKey,
            emittedAtMs = emittedAtMs,
        )
    }
}

/**
 * Why verse-by-verse playback in the Mushaf stopped (`isRetryablePlaybackError`,
 * `store/mushafPlayerStore.ts`). [canRetry]: playing again may work; else only another reciter helps.
 */
enum class MushafPlaybackError(val messageKey: String, val canRetry: Boolean) {
    TIMESTAMPS_UNAVAILABLE("reader:playback.timestampsUnavailable", canRetry = false),
    TIMESTAMPS_LOAD_FAILED("reader:playback.timestampsLoadFailed", canRetry = true),
    AUDIO_LOAD_FAILED("reader:playback.audioLoadFailed", canRetry = true),
    VERSE_TIMING_UNAVAILABLE("reader:playback.verseTimingUnavailable", canRetry = false),
}

/**
 * Compact state consumed by the persistent `MiniPlayerBar` and `TabletDockedPlayer`.
 *
 * Neither `MiniPlayerBar` nor `TabletDockedPlayer` renders a progress bar, so [equals] and
 * [hashCode] intentionally exclude [positionMs] and [durationMs]. This allows `StateFlow`
 * conflation and Compose structural skipping to suppress ~250 ms playback-tick recompositions
 * across `BayaanNavHost`, `MiniPlayerBar`, and `TabletDockedPlayer` while preserving [progress]
 * for any non-UI consumers/tests.
 */
@Immutable
data class MiniPlayerState(
    val isVisible: Boolean = false,
    val source: AudioSourceKind? = null,
    val title: String = "",
    val subtitle: String = "",
    val artist: String = "",
    val artworkUrl: String? = null,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val isLoading: Boolean = false,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val activeVerseKey: VerseKey? = null,
    val capabilities: RemoteCapabilities = RemoteCapabilities(),
    val canDismiss: Boolean = true,
) {
    val progress: Float
        get() = if (durationMs > 0L) {
            (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f)
        } else {
            0f
        }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is MiniPlayerState) return false
        return isVisible == other.isVisible &&
            source == other.source &&
            title == other.title &&
            subtitle == other.subtitle &&
            artist == other.artist &&
            artworkUrl == other.artworkUrl &&
            isPlaying == other.isPlaying &&
            isBuffering == other.isBuffering &&
            isLoading == other.isLoading &&
            activeVerseKey == other.activeVerseKey &&
            capabilities == other.capabilities &&
            canDismiss == other.canDismiss
    }

    override fun hashCode(): Int {
        var result = isVisible.hashCode()
        result = 31 * result + (source?.hashCode() ?: 0)
        result = 31 * result + title.hashCode()
        result = 31 * result + subtitle.hashCode()
        result = 31 * result + artist.hashCode()
        result = 31 * result + (artworkUrl?.hashCode() ?: 0)
        result = 31 * result + isPlaying.hashCode()
        result = 31 * result + isBuffering.hashCode()
        result = 31 * result + isLoading.hashCode()
        result = 31 * result + (activeVerseKey?.hashCode() ?: 0)
        result = 31 * result + capabilities.hashCode()
        result = 31 * result + canDismiss.hashCode()
        return result
    }
}

/** Where the verse timings of the main player's recitation stand. */
enum class TimingLoadStatus {
    /** Nothing to say: no recitation, follow-along off, or a reciter without verse timings. */
    IDLE,
    LOADING,
    READY,
    /** The reciter has verse timings, but none for this surah. */
    NOT_COVERED,
    FAILED,
}

enum class WordClipStatus { LOADING, PLAYING, FAILED }

/** The word clip asked for last; gone once it ends or is stopped. */
@Immutable
data class WordClip(
    val verseKey: VerseKey,
    val position: Int,
    val status: WordClipStatus,
)

/** Complete authoritative playback UI state exposed by `BayaanPlaybackController`. */
@Immutable
data class PlayerUiState(
    val activeSource: AudioSourceKind? = null,
    val status: PlaybackStatus = PlaybackStatus.IDLE,
    val currentTrack: AudioTrack? = null,
    val queue: List<AudioTrack> = emptyList(),
    val queueIndex: Int = 0,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val playbackRate: Float = 1.0f,
    val repeatMode: RepeatMode = RepeatMode.OFF,
    val capabilities: RemoteCapabilities = RemoteCapabilities(),
    val lockScreen: LockScreenMetadata? = null,
    val activeVerseKey: VerseKey? = null,
    val activeWordPosition: Int? = null,
    val ambient: AmbientState = AmbientState(),
    val sleepTimer: SleepTimerState = SleepTimerState(),
    val miniPlayer: MiniPlayerState = MiniPlayerState(),
    val errorMessage: String? = null,
    // ── M4 Unified Rust Audio State ──────────────────────────────────────────
    val transitionSeq: Long = 0L,
    val activeChannel: FfiAudioChannel = FfiAudioChannel.IDLE,
    val isShuffled: Boolean = false,
    val isInBasmalaIntro: Boolean = false,
    val isFollowAlongAvailable: Boolean = false,
    val timingNumberingMode: FfiTimingNumberingMode = FfiTimingNumberingMode.HAFS,
    val activeMappedAyah: FfiMappedAyahTiming? = null,
    /**
     * The ayah the main player recites, for the car's label, in the numbers of [recitedRewayah] (Hafs if that
     * is null); kept there with follow-along off.
     */
    val recitedAyah: Int? = null,
    /**
     * The rewayah of the main player's recitation, which [activeMappedAyah]'s `unitKeys` are numbered
     * in. `null` when the main player is silent or the app has no text of that rewayah.
     */
    val recitedRewayah: RewayahId? = null,
    val mushafState: FfiMushafPlaybackSnapshot? = null,
    val adhkarSession: FfiAdhkarSessionState? = null,
    val adhkarTrackControls: AdhkarTrackControls? = null,
    val wordState: FfiWordPlaybackState? = null,
    val wordClip: WordClip? = null,
    val timingLoadStatus: TimingLoadStatus = TimingLoadStatus.IDLE,
    /** As [timingLoadStatus], but also while follow-along is off: playing from a verse needs the timings too. */
    val verseTimingStatus: TimingLoadStatus = TimingLoadStatus.IDLE,
    val repeatStudio: RepeatStudioUiState = RepeatStudioUiState(),
    val carMode: Boolean = false,
    val micActive: Boolean = false,
    val activeNotice: AudioNotice? = null,
    val playbackFailureNotice: AudioNotice? = null,
    val playbackFailureCount: Int = 0,
    /** Stays until the next Mushaf start, `MushafStop` or `DismissPlaybackFailure`. */
    val mushafPlaybackError: MushafPlaybackError? = null,
) {
    /**
     * Every Hafs verse being recited: one verse of another rewayah can cover several (Warsh 2:1 is
     * Hafs 2:1 and 2:2). [activeVerseKey] is the first of them.
     */
    val activeVerseKeys: Set<VerseKey>
        get() {
            val first = activeVerseKey ?: return emptySet()
            val keys = when (activeChannel) {
                FfiAudioChannel.MUSHAF -> mushafState?.currentVerseKeys
                FfiAudioChannel.MAIN -> activeMappedAyah?.hafsKeys
                else -> null
            }
            return keys.orEmpty().mapNotNullTo(linkedSetOf(first)) { VerseKey.parse(it) }
        }

    /** Follow-along is on and offered for this recitation, but this surah cannot be followed. */
    val isVerseTrackingUnavailable: Boolean
        get() = when (timingLoadStatus) {
            TimingLoadStatus.NOT_COVERED, TimingLoadStatus.FAILED -> true
            TimingLoadStatus.READY -> timingNumberingMode == FfiTimingNumberingMode.DISABLED
            TimingLoadStatus.IDLE, TimingLoadStatus.LOADING -> false
        }

    /** Matches `isActivelyPlaying.ts:16-18`: both `PLAYING` and `BUFFERING` render Pause and pause on first tap. */
    val isActivelyPlaying: Boolean
        get() = status == PlaybackStatus.PLAYING || status == PlaybackStatus.BUFFERING

    /** Matches `MiniPlayer`: `LOADING` shows spinner and locks transport buttons until ready. */
    val isLoadingTrack: Boolean
        get() = status == PlaybackStatus.LOADING
}

/** Imperative side effects emitted by Rust's `AudioCoordinator` for Media3 execution. */
@Immutable
sealed interface AudioEffect {
    @Immutable
    data class LoadAndPlay(
        val track: AudioTrack,
        val startPositionMs: Long = 0L,
        val autoPlay: Boolean = true,
        val playbackRate: Float = 1.0f,
    ) : AudioEffect

    @Immutable
    data object Pause : AudioEffect

    @Immutable
    data object Resume : AudioEffect

    @Immutable
    data class SeekToMs(val positionMs: Long) : AudioEffect

    @Immutable
    data object Stop : AudioEffect

    @Immutable
    data class SetPlaybackRate(val rate: Float) : AudioEffect

    @Immutable
    data class UpdateLockScreen(
        val metadata: LockScreenMetadata,
        val capabilities: RemoteCapabilities,
    ) : AudioEffect

    @Immutable
    data object ClearLockScreen : AudioEffect

    @Immutable
    data class SetAmbientVolume(
        val sound: AmbientSound?,
        val volume: Float,
        val enabled: Boolean,
    ) : AudioEffect
}

/** Backward-compatible projection of a Rust audio transition. */
@Immutable
data class AudioTransition(
    val state: PlaybackState,
    val capabilities: RemoteCapabilities,
    val lockScreen: LockScreenMetadata?,
    val effects: List<AudioEffect>,
)

/**
 * The user upload this track plays, or `null` for a catalogue recording. Both id prefixes are in use:
 * `UserUpload.trackIdFor` and the one of the Home and reciter screens.
 */
val AudioTrack.uploadId: String?
    get() = when {
        id.startsWith("upload-") -> id.removePrefix("upload-")
        id.startsWith("upload:") -> id.removePrefix("upload:")
        else -> null
    }?.takeIf { it.isNotBlank() }

/** Whether this track plays one of the uploads in [uploadIds]. */
fun AudioTrack.isUploadIn(uploadIds: Set<String>): Boolean = uploadId?.let { it in uploadIds } == true

/** Commands sent from Compose UI, Media3 session callbacks, or hardware buttons into Rust `UnifiedAudioState`. */
@Immutable
sealed interface AudioCommand {
    // ── Core Transport ────────────────────────────────────────────────────────
    @Immutable data object Play : AudioCommand
    @Immutable data object Pause : AudioCommand
    @Immutable data object TogglePlayPause : AudioCommand
    @Immutable data object Stop : AudioCommand
    @Immutable data class SeekTo(val positionMs: Long) : AudioCommand

    /** Relative seek from where the audio stands; quick ±15s taps add up (`seekBy.ts`). */
    @Immutable data class SeekBy(val deltaMs: Long) : AudioCommand

    @Immutable data object SkipNext : AudioCommand
    @Immutable data object SkipPrevious : AudioCommand
    @Immutable data class SetRate(val rate: Float) : AudioCommand
    @Immutable data class SetRepeatMode(val mode: RepeatMode) : AudioCommand

    /** Cycles Main/active repeat mode in Rust (`Off -> All -> One -> Off`). */
    @Immutable data object CycleRepeatMode : AudioCommand

    // ── Queue Management (Rust UnifiedAudioState) ─────────────────────────────
    @Immutable
    data class LoadQueue(
        val source: AudioSourceKind,
        val tracks: List<AudioTrack>,
        val startIndex: Int = 0,
        val autoPlay: Boolean = true,
    ) : AudioCommand

    @Immutable data class ActivateSource(val source: AudioSourceKind) : AudioCommand
    @Immutable data class ReleaseSource(val source: AudioSourceKind) : AudioCommand
    @Immutable data class SelectQueueIndex(val index: Int) : AudioCommand
    @Immutable data class RemoveQueueItem(val index: Int) : AudioCommand

    /**
     * Takes deleted uploads out of the main queue, whichever player is active. When one of them is
     * playing, playback goes on with the next track that is left.
     */
    @Immutable data class RemoveUploadsFromQueue(val uploadIds: Set<String>) : AudioCommand
    @Immutable data class MoveQueueItem(val fromIndex: Int, val toIndex: Int) : AudioCommand
    /** An empty queue gets its first track ready, paused at [resumeAtMs]; behind other tracks that has no meaning. */
    @Immutable
    data class AddToQueue(
        val source: AudioSourceKind = AudioSourceKind.MAIN,
        val tracks: List<AudioTrack>,
        val resumeAtMs: Long = 0L,
    ) : AudioCommand

    @Immutable
    data class PlayNext(
        val source: AudioSourceKind = AudioSourceKind.MAIN,
        val track: AudioTrack,
    ) : AudioCommand

    @Immutable data class ClearQueue(val source: AudioSourceKind = AudioSourceKind.MAIN) : AudioCommand
    @Immutable data class ClearUpNext(val source: AudioSourceKind = AudioSourceKind.MAIN) : AudioCommand
    @Immutable
    data class ShuffleQueue(
        val source: AudioSourceKind = AudioSourceKind.MAIN,
        val seed: Long? = null,
    ) : AudioCommand

    @Immutable
    data class ShuffleUpNext(
        val source: AudioSourceKind = AudioSourceKind.MAIN,
        val seed: Long? = null,
    ) : AudioCommand

    @Immutable data class UnshuffleQueue(val source: AudioSourceKind = AudioSourceKind.MAIN) : AudioCommand

    // ── Structured Adhkar, Mushaf Ayah-by-Ayah & Word Study Channels ──────────
    @Immutable
    data class StartAdhkarSession(
        val categoryId: String,
        val categoryTitle: String,
        val items: List<FfiAdhkarItemSpec>,
        val startIndex: Int = 0,
        val autoPlay: Boolean = true,
    ) : AudioCommand

    @Immutable data class StartMushafPlayback(val request: FfiMushafPlaybackRequest) : AudioCommand

    /**
     * Plays verse by verse in the Mushaf from [start] (a Hafs verse key), then on through the Quran
     * or within [rangeStart]..[rangeEnd]. Repeat counts: `0` loops, `1` plays once. The controller
     * resolves the audio stream, offline file and timings. Without [reciterId] and [rewayatId] the
     * Mushaf player's saved reciter reads, else the default one; [rate] defaults to the saved Mushaf
     * speed. A given [rewayatId] or [rate] is saved for the next time.
     *
     * A rewayah can divide a Hafs verse. [startUnit] and the range units then name its own verses:
     * the unit's first Hafs verse must be [start], and the range units (always both) replace
     * [rangeStart]..[rangeEnd].
     */
    @Immutable
    data class PlayMushafFromVerse(
        val start: VerseKey,
        val rangeStart: VerseKey? = null,
        val rangeEnd: VerseKey? = null,
        val verseRepeat: Int = 1,
        val rangeRepeat: Int = 1,
        val reciterId: String? = null,
        val rewayatId: String? = null,
        val rate: Float? = null,
        val startUnit: FfiAudioUnitTarget? = null,
        val rangeStartUnit: FfiAudioUnitTarget? = null,
        val rangeEndUnit: FfiAudioUnitTarget? = null,
    ) : AudioCommand

    @Immutable data object MushafNextVerse : AudioCommand
    @Immutable data object MushafPreviousVerse : AudioCommand
    @Immutable data object MushafPause : AudioCommand
    @Immutable data object MushafResume : AudioCommand
    @Immutable data object MushafStop : AudioCommand
    @Immutable data class MushafSetRate(val rate: Float) : AudioCommand
    @Immutable data class MushafSetRepeatCounts(val verseRepeat: Int, val rangeRepeat: Int) : AudioCommand
    @Immutable data class MushafSetRange(val start: VerseKey?, val end: VerseKey?) : AudioCommand

    /**
     * The rewayah the reader [readerId] shows while it is not the saved one, so that verses are numbered
     * as on its page; null once it shows the saved one or closes. A reader that closes after the next
     * one opened takes nothing away from it.
     */
    @Immutable data class MushafShowRewayah(val readerId: String, val rewayah: RewayahId?) : AudioCommand

    @Immutable
    data class PlayWord(
        val verseKey: VerseKey,
        val wordPosition: Int,
        val urlOverride: String? = null,
    ) : AudioCommand

    @Immutable data object StopWord : AudioCommand

    // ── Rust-Owned Repeat Studio (incl. Deferred `fromAyah > 1` Seek) ─────────
    @Immutable
    data class StartRepeatStudio(
        val request: FfiRepeatStudioRequest,
        val rate: Float? = null,
    ) : AudioCommand

    @Immutable data object StopRepeatStudio : AudioCommand

    // ── Follow-Along Ayah / Rewayah-Unit Seek ─────────────────────────────────
    /** With [play], a paused player starts from the verse, and says so when it cannot find it. */
    @Immutable data class SeekToAyah(val ayah: Int, val play: Boolean = false) : AudioCommand
    @Immutable
    data class SeekToRewayahUnit(
        val unitKey: String,
        val rewayah: RewayahId,
        val fallbackHafsAyah: Int,
    ) : AudioCommand

    // ── Ambient Single-Sound Overlay ──────────────────────────────────────────
    @Immutable
    data class SetAmbient(
        val sound: AmbientSound?,
        val enabled: Boolean,
        val volume: Float,
    ) : AudioCommand

    @Immutable data object StopAllAmbient : AudioCommand
    @Immutable data class SetAmbientPauseWithMain(val pauseWithMain: Boolean) : AudioCommand

    /** Stops ambient preview sampling when `AmbientMixerSheet` dismisses while primary audio is idle. */
    @Immutable data object StopAmbientSamplingIfPrimaryIdle : AudioCommand

    // ── Rust-Owned Sleep Timer, Car Mode & Notices ────────────────────────────
    @Immutable
    data class SetSleepTimer(
        val durationMs: Long?,
        val stopAtEndOfSurah: Boolean = false,
    ) : AudioCommand

    @Immutable data class SetCarMode(val enabled: Boolean) : AudioCommand
    @Immutable data object DismissActiveNotice : AudioCommand
    @Immutable data object DismissPlaybackFailure : AudioCommand
    @Immutable data object Dismiss : AudioCommand
}

/** Pure Compose callback surface passed into `MiniPlayerBar`, `FullPlayerSheet`, `TabletDockedPlayer`, and sheets. */
@Immutable
data class PlayerActions(
    val onTogglePlayPause: () -> Unit = {},
    val onSkipNext: () -> Unit = {},
    val onSkipPrevious: () -> Unit = {},
    val onSeekTo: (Long) -> Unit = {},
    val onSeekBy: (Long) -> Unit = {},
    val onSetPlaybackRate: (Float) -> Unit = {},
    val onSetRepeatMode: (RepeatMode) -> Unit = {},
    val onCycleRepeatMode: () -> Unit = {},
    val onSelectQueueItem: (Int) -> Unit = {},
    val onRemoveQueueItem: (Int) -> Unit = {},
    val onMoveQueueItem: (fromIndex: Int, toIndex: Int) -> Unit = { _, _ -> },
    val onClearUpNext: () -> Unit = {},
    val onShuffleUpNext: () -> Unit = {},
    val onPlayNext: (AudioTrack) -> Unit = {},
    val onStartRepeatStudio: (FfiRepeatStudioRequest, Float?) -> Unit = { _, _ -> },
    val onStopRepeatStudio: () -> Unit = {},
    val onSeekToAyah: (Int) -> Unit = {},
    val onPlayFromAyah: (Int) -> Unit = {},
    val onSeekToRewayahUnit: (unitKey: String, rewayah: RewayahId, fallbackHafsAyah: Int) -> Unit = { _, _, _ -> },
    val onSetAmbient: (sound: AmbientSound?, enabled: Boolean, volume: Float) -> Unit = { _, _, _ -> },
    val onStopAllAmbient: () -> Unit = {},
    val onSetAmbientPauseWithMain: (Boolean) -> Unit = {},
    val onAmbientSheetDismissed: () -> Unit = {},
    val onSetSleepTimer: (durationMs: Long?, stopAtEndOfSurah: Boolean) -> Unit = { _, _ -> },
    val onDismissActiveNotice: () -> Unit = {},
    val onDismissPlaybackFailure: () -> Unit = {},
    val onDismiss: () -> Unit = {},
    val onOpenFullPlayer: () -> Unit = {},
    val onOpenQueue: () -> Unit = {},
    val onJumpToMushaf: (surah: Int, ayah: Int) -> Unit = { _, _ -> },
    val onDispatch: (AudioCommand) -> Unit = {},
)

/**
 * Primary bridge implemented by `BayaanPlaybackController` (in `media/`) and consumed
 * by the single-stack Navigation host and all Compose screens.
 */
@Stable
interface PlayerBridge {
    val uiState: StateFlow<PlayerUiState>
    val miniPlayerState: StateFlow<MiniPlayerState>
    val activeVerseKey: StateFlow<VerseKey?>

    fun dispatch(command: AudioCommand)

    /**
     * Waits until the queue of the last process is back, for a caller that acts right after a cold
     * start. Returns whether the player holds a track.
     */
    suspend fun awaitRestoredSession(): Boolean = uiState.value.currentTrack != null

    fun createActions(
        onOpenFullPlayer: () -> Unit = {},
        onOpenQueue: () -> Unit = {},
        onJumpToMushaf: (surah: Int, ayah: Int) -> Unit = { _, _ -> },
    ): PlayerActions = PlayerActions(
        onTogglePlayPause = { dispatch(AudioCommand.TogglePlayPause) },
        onSkipNext = { dispatch(AudioCommand.SkipNext) },
        onSkipPrevious = { dispatch(AudioCommand.SkipPrevious) },
        onSeekTo = { dispatch(AudioCommand.SeekTo(it)) },
        onSeekBy = { dispatch(AudioCommand.SeekBy(it)) },
        onSetPlaybackRate = { dispatch(AudioCommand.SetRate(it)) },
        onSetRepeatMode = { dispatch(AudioCommand.SetRepeatMode(it)) },
        onCycleRepeatMode = { dispatch(AudioCommand.CycleRepeatMode) },
        onSelectQueueItem = { dispatch(AudioCommand.SelectQueueIndex(it)) },
        onRemoveQueueItem = { dispatch(AudioCommand.RemoveQueueItem(it)) },
        onMoveQueueItem = { from, to -> dispatch(AudioCommand.MoveQueueItem(from, to)) },
        onClearUpNext = { dispatch(AudioCommand.ClearUpNext(uiState.value.activeSource ?: AudioSourceKind.MAIN)) },
        onShuffleUpNext = {
            dispatch(AudioCommand.ShuffleUpNext(uiState.value.activeSource ?: AudioSourceKind.MAIN))
        },
        onPlayNext = { dispatch(AudioCommand.PlayNext(track = it)) },
        onStartRepeatStudio = { req, rate -> dispatch(AudioCommand.StartRepeatStudio(req, rate)) },
        onStopRepeatStudio = { dispatch(AudioCommand.StopRepeatStudio) },
        onSeekToAyah = { dispatch(AudioCommand.SeekToAyah(it)) },
        onPlayFromAyah = { dispatch(AudioCommand.SeekToAyah(it, play = true)) },
        onSeekToRewayahUnit = { unitKey, rewayah, fallbackHafsAyah ->
            dispatch(AudioCommand.SeekToRewayahUnit(unitKey, rewayah, fallbackHafsAyah))
        },
        onSetAmbient = { sound, enabled, volume ->
            dispatch(AudioCommand.SetAmbient(sound, enabled, volume))
        },
        onStopAllAmbient = { dispatch(AudioCommand.StopAllAmbient) },
        onSetAmbientPauseWithMain = { dispatch(AudioCommand.SetAmbientPauseWithMain(it)) },
        onAmbientSheetDismissed = { dispatch(AudioCommand.StopAmbientSamplingIfPrimaryIdle) },
        onSetSleepTimer = { durationMs, endOfSurah ->
            dispatch(AudioCommand.SetSleepTimer(durationMs, endOfSurah))
        },
        onDismissActiveNotice = { dispatch(AudioCommand.DismissActiveNotice) },
        onDismissPlaybackFailure = { dispatch(AudioCommand.DismissPlaybackFailure) },
        onDismiss = { dispatch(AudioCommand.Dismiss) },
        onOpenFullPlayer = onOpenFullPlayer,
        onOpenQueue = onOpenQueue,
        onJumpToMushaf = onJumpToMushaf,
        onDispatch = ::dispatch,
    )
}

/**
 * Lightweight preview/test [PlayerBridge] used exclusively in Compose `@Preview`s and isolated
 * UI unit tests (production always runs `BayaanPlaybackController` over Rust `UnifiedAudioState`).
 */
class InMemoryPlayerBridge(
    initialState: PlayerUiState = PlayerUiState(),
) : PlayerBridge {
    private val _uiState = MutableStateFlow(initialState)
    override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()

    private val _miniPlayerState = MutableStateFlow(initialState.miniPlayer)
    override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()

    private val _activeVerseKey = MutableStateFlow(initialState.activeVerseKey)
    override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()

    override fun dispatch(command: AudioCommand) {
        _uiState.update { current ->
            val next = reduce(current, command)
            _miniPlayerState.value = next.miniPlayer
            _activeVerseKey.value = next.activeVerseKey
            next
        }
    }

    private fun reduce(state: PlayerUiState, command: AudioCommand): PlayerUiState {
        return when (command) {
        AudioCommand.Play -> state.withStatus(PlaybackStatus.PLAYING)
        AudioCommand.Pause -> state.withStatus(PlaybackStatus.PAUSED)
        AudioCommand.TogglePlayPause -> {
            val nextStatus = when {
                state.isActivelyPlaying -> PlaybackStatus.PAUSED
                state.currentTrack != null -> PlaybackStatus.PLAYING
                else -> PlaybackStatus.IDLE
            }
            state.withStatus(nextStatus)
        }
        AudioCommand.Stop, AudioCommand.Dismiss -> PlayerUiState(ambient = state.ambient)
        is AudioCommand.SeekTo -> {
            val clamped = if (state.durationMs > 0L) {
                command.positionMs.coerceIn(0L, state.durationMs)
            } else {
                command.positionMs.coerceAtLeast(0L)
            }
            state.copy(
                positionMs = clamped,
                miniPlayer = state.miniPlayer.copy(positionMs = clamped),
            )
        }
        is AudioCommand.SeekBy -> {
            val raw = state.positionMs + command.deltaMs
            val target = if (state.durationMs > 0L) {
                raw.coerceIn(0L, state.durationMs)
            } else {
                raw.coerceAtLeast(0L)
            }
            state.copy(
                positionMs = target,
                miniPlayer = state.miniPlayer.copy(positionMs = target),
            )
        }
        AudioCommand.SkipNext -> {
            val nextIdx = (state.queueIndex + 1).takeIf { it < state.queue.size } ?: return state
            state.selectTrackAt(nextIdx)
        }
        AudioCommand.SkipPrevious -> {
            val prevIdx = (state.queueIndex - 1).takeIf { it >= 0 } ?: return state
            state.selectTrackAt(prevIdx)
        }
        is AudioCommand.SetRate -> state.copy(playbackRate = PlaybackRates.clamp(command.rate))
        is AudioCommand.SetRepeatMode -> state.copy(repeatMode = command.mode)
        AudioCommand.CycleRepeatMode -> {
            val next = when (state.repeatMode) {
                RepeatMode.OFF -> RepeatMode.ALL
                RepeatMode.ALL -> RepeatMode.ONE
                RepeatMode.ONE, RepeatMode.AYAH_RANGE -> RepeatMode.OFF
            }
            state.copy(repeatMode = next)
        }
        is AudioCommand.LoadQueue -> {
            if (command.tracks.isEmpty()) return state
            val index = command.startIndex.coerceIn(0, command.tracks.lastIndex)
            val track = command.tracks[index]
            val status = if (command.autoPlay) PlaybackStatus.PLAYING else PlaybackStatus.PAUSED
            val caps = RemoteCapabilities(
                canPlay = !command.autoPlay,
                canPause = command.autoPlay,
                canSeek = true,
                canSkipNext = index < command.tracks.lastIndex,
                canSkipPrevious = index > 0,
                canStop = true,
            )
            val verseKey = if (track.surah != null && track.ayah != null) {
                VerseKey(track.surah, track.ayah)
            } else {
                null
            }
            val channel = when (command.source) {
                AudioSourceKind.MAIN -> FfiAudioChannel.MAIN
                AudioSourceKind.MUSHAF -> FfiAudioChannel.MUSHAF
                AudioSourceKind.ADHKAR -> FfiAudioChannel.ADHKAR
                AudioSourceKind.AMBIENT -> state.activeChannel
            }
            state.copy(
                activeSource = command.source,
                activeChannel = channel,
                status = status,
                currentTrack = track,
                queue = command.tracks,
                queueIndex = index,
                positionMs = 0L,
                durationMs = track.durationMs ?: 0L,
                capabilities = caps,
                activeVerseKey = verseKey,
                miniPlayer = MiniPlayerState(
                    isVisible = true,
                    source = command.source,
                    title = track.title,
                    subtitle = track.subtitle,
                    artist = track.artist,
                    artworkUrl = track.artworkUrl,
                    isPlaying = status == PlaybackStatus.PLAYING,
                    isBuffering = false,
                    isLoading = false,
                    positionMs = 0L,
                    durationMs = track.durationMs ?: 0L,
                    activeVerseKey = verseKey,
                    capabilities = caps,
                ),
            )
        }
        is AudioCommand.ActivateSource -> state.copy(activeSource = command.source)
        is AudioCommand.PlayMushafFromVerse -> PlayerUiState(
            activeSource = AudioSourceKind.MUSHAF,
            activeChannel = FfiAudioChannel.MUSHAF,
            activeVerseKey = command.start,
            ambient = state.ambient,
            miniPlayer = MiniPlayerState(
                isVisible = true,
                source = AudioSourceKind.MUSHAF,
                activeVerseKey = command.start,
                canDismiss = true,
            ),
        ).withStatus(PlaybackStatus.PLAYING)
        AudioCommand.MushafStop -> PlayerUiState(ambient = state.ambient)
        AudioCommand.MushafNextVerse -> state.moveVerseBy(1)
        AudioCommand.MushafPreviousVerse -> state.moveVerseBy(-1)
        is AudioCommand.ReleaseSource -> {
            if (state.activeSource == command.source) PlayerUiState(ambient = state.ambient) else state
        }
        is AudioCommand.SelectQueueIndex -> {
            if (command.index !in state.queue.indices) state else state.selectTrackAt(command.index)
        }
        is AudioCommand.RemoveQueueItem -> {
            if (command.index !in state.queue.indices) return state
            val updated = state.queue.toMutableList().apply { removeAt(command.index) }
            if (updated.isEmpty()) return PlayerUiState(ambient = state.ambient)
            val newIndex = state.queueIndex.coerceAtMost(updated.lastIndex)
            state.copy(queue = updated).selectTrackAt(newIndex)
        }
        is AudioCommand.RemoveUploadsFromQueue -> {
            val kept = state.queue.filterNot { it.isUploadIn(command.uploadIds) }
            if (kept.size == state.queue.size) return state
            if (kept.isEmpty()) return PlayerUiState(ambient = state.ambient)
            val keptBefore = state.queue.take(state.queueIndex).count { !it.isUploadIn(command.uploadIds) }
            val isCurrentKept = state.queue.getOrNull(state.queueIndex)?.isUploadIn(command.uploadIds) == false
            if (isCurrentKept) {
                state.copy(queue = kept, queueIndex = keptBefore)
            } else {
                state.copy(queue = kept).selectTrackAt(keptBefore.coerceAtMost(kept.lastIndex))
            }
        }
        is AudioCommand.MoveQueueItem -> {
            if (command.fromIndex !in state.queue.indices || command.toIndex !in state.queue.indices) {
                return state
            }
            val updated = state.queue.toMutableList().apply {
                val moved = removeAt(command.fromIndex)
                add(command.toIndex, moved)
            }
            val newIndex = when (state.queueIndex) {
                command.fromIndex -> command.toIndex
                in (command.fromIndex + 1)..command.toIndex -> state.queueIndex - 1
                in command.toIndex until command.fromIndex -> state.queueIndex + 1
                else -> state.queueIndex
            }
            state.copy(queue = updated, queueIndex = newIndex)
        }
        is AudioCommand.AddToQueue -> state.copy(queue = state.queue + command.tracks)
        is AudioCommand.PlayNext -> {
            val insertAt = (state.queueIndex + 1).coerceIn(0, state.queue.size)
            val updated = state.queue.toMutableList().apply { add(insertAt, command.track) }
            state.copy(queue = updated)
        }
        is AudioCommand.ClearQueue -> PlayerUiState(ambient = state.ambient)
        is AudioCommand.ClearUpNext -> {
            if (state.queue.isEmpty()) {
                state
            } else {
                state.copy(queue = state.queue.take((state.queueIndex + 1).coerceAtMost(state.queue.size)))
            }
        }
        is AudioCommand.ShuffleQueue -> state.copy(isShuffled = true)
        is AudioCommand.ShuffleUpNext -> state
        is AudioCommand.UnshuffleQueue -> state.copy(isShuffled = false)
        is AudioCommand.SetAmbient -> state.copy(
            ambient = state.ambient.copy(
                sound = command.sound,
                isEnabled = command.enabled && command.sound != null,
                volume = command.volume.coerceIn(0f, 1f),
            ),
        )
        AudioCommand.StopAllAmbient -> state.copy(
            ambient = state.ambient.copy(isEnabled = false, isPausedWithMain = false),
        )
        is AudioCommand.SetAmbientPauseWithMain -> state.copy(
            ambient = state.ambient.copy(pauseWithMain = command.pauseWithMain),
        )
        AudioCommand.StopAmbientSamplingIfPrimaryIdle -> {
            if (!state.isActivelyPlaying && !state.isLoadingTrack && state.ambient.isEnabled) {
                state.copy(ambient = state.ambient.copy(isEnabled = false, isPausedWithMain = false))
            } else {
                state
            }
        }
        is AudioCommand.SetSleepTimer -> state.copy(
            sleepTimer = SleepTimerState(
                isActive = (command.durationMs != null && command.durationMs > 0L) || command.stopAtEndOfSurah,
                remainingMs = command.durationMs?.coerceAtLeast(0L) ?: 0L,
                stopAtEndOfSurah = command.stopAtEndOfSurah,
            ),
        )
        is AudioCommand.StartRepeatStudio -> state.copy(
            repeatMode = RepeatMode.AYAH_RANGE,
            playbackRate = command.rate?.let(PlaybackRates::clamp) ?: state.playbackRate,
            repeatStudio = RepeatStudioUiState(
                isActive = true,
                source = command.request.source.toAppModel(),
                surah = command.request.surah.toInt(),
                fromAyah = command.request.fromAyah.toInt(),
                toAyah = command.request.toAyah.toInt(),
                verseRepeatCount = command.request.verseRepeatCount.toInt(),
                rangeRepeatCount = command.request.rangeRepeatCount.toInt(),
            ),
        )
        AudioCommand.StopRepeatStudio -> state.copy(
            repeatMode = if (state.repeatMode == RepeatMode.AYAH_RANGE) RepeatMode.OFF else state.repeatMode,
            repeatStudio = RepeatStudioUiState(),
        )
        is AudioCommand.SetCarMode -> state.copy(carMode = command.enabled)
        AudioCommand.DismissActiveNotice -> state.copy(activeNotice = null)
        AudioCommand.DismissPlaybackFailure ->
            state.copy(playbackFailureNotice = null, mushafPlaybackError = null)
        is AudioCommand.StartAdhkarSession,
        is AudioCommand.StartMushafPlayback,
        AudioCommand.MushafPause,
        AudioCommand.MushafResume,
        is AudioCommand.MushafSetRate,
        is AudioCommand.MushafSetRepeatCounts,
        is AudioCommand.MushafSetRange,
        is AudioCommand.MushafShowRewayah,
        is AudioCommand.PlayWord,
        AudioCommand.StopWord,
        is AudioCommand.SeekToAyah,
        is AudioCommand.SeekToRewayahUnit,
        -> state
        }
    }

    private fun PlayerUiState.moveVerseBy(delta: Int): PlayerUiState {
        val verse = activeVerseKey ?: return this
        val moved = VerseKey(verse.surah, (verse.ayah + delta).coerceAtLeast(1))
        return copy(activeVerseKey = moved, miniPlayer = miniPlayer.copy(activeVerseKey = moved))
    }

    private fun PlayerUiState.withStatus(status: PlaybackStatus): PlayerUiState = copy(
        status = status,
        miniPlayer = miniPlayer.copy(
            isPlaying = status == PlaybackStatus.PLAYING,
            isBuffering = status == PlaybackStatus.BUFFERING || status == PlaybackStatus.LOADING,
            isLoading = status == PlaybackStatus.LOADING,
        ),
    )

    private fun PlayerUiState.selectTrackAt(index: Int): PlayerUiState {
        val track = queue[index]
        val caps = capabilities.copy(
            canSkipNext = index < queue.lastIndex,
            canSkipPrevious = index > 0,
        )
        val verseKey = if (track.surah != null && track.ayah != null) {
            VerseKey(track.surah, track.ayah)
        } else {
            null
        }
        return copy(
            currentTrack = track,
            queueIndex = index,
            positionMs = 0L,
            durationMs = track.durationMs ?: 0L,
            capabilities = caps,
            activeVerseKey = verseKey,
            miniPlayer = miniPlayer.copy(
                isVisible = true,
                title = track.title,
                subtitle = track.subtitle,
                artist = track.artist,
                artworkUrl = track.artworkUrl,
                positionMs = 0L,
                durationMs = track.durationMs ?: 0L,
                activeVerseKey = verseKey,
                capabilities = caps,
            ),
        )
    }
}
