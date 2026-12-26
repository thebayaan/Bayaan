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
import com.bayaan.nativeapp.core.model.PlaybackState
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTimestampHit

/** Playback state, queue and players, driven by the Rust audio state machine. */
interface NativeAudioStore {
    fun audioPlayWord(verseKey: VerseKey, wordPosition: Int, urlOverride: String?): FfiUnifiedAudioTransition

    fun verseAtPositionMs(surahId: Int, reciterId: String, positionMs: Long): VerseTimestampHit?
    fun applyAudioCommand(command: AudioCommand): AudioTransition?
    fun audioState(): PlaybackState
    fun syncAudioPositionMs(source: AudioSourceKind, positionMs: Long)
    fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition
    fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition
    fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition
    fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition
    fun audioUnifiedOnTrackReady(source: AudioSourceKind, durationMs: Long): FfiUnifiedAudioTransition
    fun audioUnifiedOnBuffering(source: AudioSourceKind, buffering: Boolean): FfiUnifiedAudioTransition
    fun audioUnifiedOnExternalPause(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioUnifiedOnTrackEnded(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioUnifiedOnLoadFailed(source: AudioSourceKind, errorMessage: String): FfiUnifiedAudioTransition
    fun audioUnifiedSyncPositionMs(source: AudioSourceKind, positionMs: Long): FfiUnifiedAudioTransition
    fun setMicActive(active: Boolean): FfiUnifiedAudioTransition
    fun audioOnWordEnded(): FfiUnifiedAudioTransition
    fun audioStopWord(): FfiUnifiedAudioTransition

    fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot
    fun audioQueueAdd(source: AudioSourceKind, tracks: List<AudioTrack>): FfiUnifiedAudioTransition
    fun audioQueuePlayNext(source: AudioSourceKind, track: AudioTrack): FfiUnifiedAudioTransition
    fun audioQueueJumpTo(source: AudioSourceKind, index: Int, autoPlay: Boolean): FfiUnifiedAudioTransition
    fun audioQueueRemove(source: AudioSourceKind, index: Int): FfiUnifiedAudioTransition
    fun audioQueueReorder(source: AudioSourceKind, fromIndex: Int, toIndex: Int): FfiUnifiedAudioTransition
    fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioQueueShuffle(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    fun audioQueueShuffleUpNext(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioCycleRepeatMode(): FfiUnifiedAudioTransition
    fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition

    fun audioSetAmbient(soundId: FfiAmbientSoundId, volume: Float, enabled: Boolean): FfiUnifiedAudioTransition
    fun audioStopAllAmbient(): FfiUnifiedAudioTransition
    fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition
    fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition
    fun audioSleepTimerPresets(): FfiSleepTimerPresets
    fun audioSelectedSleepTimerOption(): String?
    fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets
    fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition
    fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition
    fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition?
    fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah
    fun audioReportSavedRewayahFallback(fromRewayah: RewayahId): FfiUnifiedAudioTransition

    fun audioRepeatStudioStart(req: FfiRepeatStudioRequest): FfiUnifiedAudioTransition
    fun audioRepeatStudioStop(): FfiUnifiedAudioTransition
    fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long?,
        enforceSeekSettle: Boolean,
    ): FfiUnifiedAudioTransition
    fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition
    fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot
    fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot

    fun mushafPlayerStart(req: FfiMushafPlaybackRequest): FfiUnifiedAudioTransition
    fun mushafPlayerPause(): FfiUnifiedAudioTransition
    fun mushafPlayerResume(): FfiUnifiedAudioTransition
    fun mushafPlayerStop(): FfiUnifiedAudioTransition
    fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition
    fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition
    fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition
    fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition
    fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition
    fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition
    fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition
    fun mushafPlayerSetRepeatCounts(verseRepeat: Int, rangeRepeat: Int): FfiUnifiedAudioTransition
    fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition
    fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition
    fun mushafPlayerProvideCachedTimestamps(rewayatId: String, surah: Int): FfiUnifiedAudioTransition?
    fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition
}
