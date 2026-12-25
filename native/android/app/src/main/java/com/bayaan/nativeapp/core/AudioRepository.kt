package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAudioQueueSnapshot
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiPlaybackSpeedPresets
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiRepeatStudioSnapshot
import com.bayaan.core.ffi.FfiResolvedTrackRewayah
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiSleepTimerPresets
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTimestampHit

/** The audio state machine, queue and players. */
interface AudioRepository {
    /** Dispatches single-word pronunciation playback through Rust `UnifiedAudioState`. */
    suspend fun audioPlayWord(
        verseKey: VerseKey,
        wordPosition: Int,
        urlOverride: String? = null,
    ): FfiUnifiedAudioTransition

    /**
     * Queries Rust `TimestampsDb` for the verse/word active at [positionMs] during
     * follow-along recitation (polled by `BayaanPlaybackController`).
     */
    suspend fun verseAtPositionMs(
        surahId: Int,
        reciterId: String,
        positionMs: Long,
    ): VerseTimestampHit?

    /**
     * Runs a command through Rust's deterministic `AudioCoordinator` state machine
     * and returns the backward-compatible transition projection.
     */
    suspend fun applyAudioCommand(command: AudioCommand): AudioTransition

    // ── M4 Unified Rust Audio State Machine (`UnifiedAudioState`) ─────────────

    /** Read-only unified snapshot across all channels, ambient mixer, sleep timer, and mic state. */
    suspend fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition

    /** Dispatches a core [AudioCommand] atomically into Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition

    /** Loads a track queue onto [source] atomically in Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int = 0,
        autoPlay: Boolean = true,
    ): FfiUnifiedAudioTransition

    /** Starts a structured Hisnul Muslim Adhkar playback session atomically in Rust. */
    suspend fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int = 0,
        autoPlay: Boolean = true,
    ): FfiUnifiedAudioTransition

    /** Reports native track readiness & observed duration (ms) to Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: Long,
    ): FfiUnifiedAudioTransition

    /** Reports native buffering transitions (`Playing <-> Buffering`) to Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Boolean,
    ): FfiUnifiedAudioTransition

    /** Records an external OS pause (headphones unplugged, focus loss, call) without echo loop. */
    suspend fun audioUnifiedOnExternalPause(source: AudioSourceKind): FfiUnifiedAudioTransition

    /** Reports natural end-of-track completion to Rust `UnifiedAudioState`. */
    suspend fun audioUnifiedOnTrackEnded(source: AudioSourceKind): FfiUnifiedAudioTransition

    /** Reports a native media load/playback error to Rust (`#503` handover + `PlaybackFailureNotice`). */
    suspend fun audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String,
    ): FfiUnifiedAudioTransition

    /** Syncs playback position (ms) into Rust (zero observer spam; evaluates Repeat Studio). */
    suspend fun audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: Long,
    ): FfiUnifiedAudioTransition

    /** Enters or exits exclusive Tilawa microphone capture atomically in Rust. */
    suspend fun setMicActive(active: Boolean): FfiUnifiedAudioTransition

    /** Marks the active Word Study pronunciation clip as finished in Rust. */
    suspend fun audioOnWordEnded(): FfiUnifiedAudioTransition

    /** Explicitly stops any active Word Study pronunciation clip in Rust. */
    suspend fun audioStopWord(): FfiUnifiedAudioTransition

    // ── Queue & Repeat Operations (Rust `UnifiedAudioState`) ──────────────────

    suspend fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot
    suspend fun audioQueueAdd(source: AudioSourceKind, tracks: List<AudioTrack>): FfiUnifiedAudioTransition
    suspend fun audioQueuePlayNext(source: AudioSourceKind, track: AudioTrack): FfiUnifiedAudioTransition
    suspend fun audioQueueJumpTo(
        source: AudioSourceKind,
        index: Int,
        autoPlay: Boolean = true,
    ): FfiUnifiedAudioTransition
    suspend fun audioQueueRemove(source: AudioSourceKind, index: Int): FfiUnifiedAudioTransition
    suspend fun audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: Int,
        toIndex: Int,
    ): FfiUnifiedAudioTransition
    suspend fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition
    suspend fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition
    suspend fun audioQueueShuffle(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    suspend fun audioQueueShuffleUpNext(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    suspend fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition
    suspend fun audioCycleRepeatMode(): FfiUnifiedAudioTransition
    suspend fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition

    // ── Ambient, Sleep Timer, Playback Speed, Car Mode & Rewayah Notices ──────

    suspend fun audioSetAmbient(
        soundId: FfiAmbientSoundId,
        volume: Float,
        enabled: Boolean,
    ): FfiUnifiedAudioTransition
    suspend fun audioStopAllAmbient(): FfiUnifiedAudioTransition
    suspend fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition
    suspend fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition
    fun audioSleepTimerPresets(): FfiSleepTimerPresets
    fun audioSelectedSleepTimerOption(): String?
    fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets
    suspend fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition
    suspend fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition
    suspend fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition?
    fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah
    suspend fun audioReportSavedRewayahFallback(fromRewayah: RewayahId): FfiUnifiedAudioTransition

    // ── Rust-Owned Repeat Studio Controller (incl. Deferred `fromAyah > 1`) ───

    suspend fun audioRepeatStudioStart(req: FfiRepeatStudioRequest): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioStop(): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long? = null,
        enforceSeekSettle: Boolean = true,
    ): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition
    suspend fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot
    suspend fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot

    // ── Mushaf Ayah-by-Ayah Player (`MushafPlaybackController`) ───────────────

    suspend fun mushafPlayerStart(req: FfiMushafPlaybackRequest): FfiUnifiedAudioTransition
    suspend fun mushafPlayerPause(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerResume(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerStop(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition
    suspend fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition
    suspend fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetRepeatCounts(
        verseRepeat: Int,
        rangeRepeat: Int,
    ): FfiUnifiedAudioTransition
    suspend fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition
    suspend fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition

    /**
     * Plays with the timings stored on the device, outdated ones included, and does not store them again
     * as current. `null` when there are none or the Mushaf player is not waiting for them.
     */
    suspend fun mushafPlayerProvideCachedTimestamps(rewayatId: String, surah: Int): FfiUnifiedAudioTransition?

    suspend fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition
}
