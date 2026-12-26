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
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** [AudioRepository] over [BayaanNativeEngine]. */
internal class RustAudioRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val ioDispatcher: CoroutineDispatcher,
) : AudioRepository {

    override suspend fun audioPlayWord(
        verseKey: VerseKey,
        wordPosition: Int,
        urlOverride: String?,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioPlayWord(verseKey, wordPosition, urlOverride)
    }

    override suspend fun verseAtPositionMs(
        surahId: Int,
        reciterId: String,
        positionMs: Long,
    ): VerseTimestampHit? = withContext(ioDispatcher) {
        nativeEngine.verseAtPositionMs(surahId, reciterId, positionMs)
    }

    override suspend fun applyAudioCommand(command: AudioCommand): AudioTransition =
        withContext(ioDispatcher) {
            nativeEngine.applyAudioCommand(command) ?: AudioTransition(
                state = nativeEngine.audioState(),
                capabilities = RemoteCapabilities(),
                lockScreen = null,
                effects = emptyList(),
            )
        }

    // ── M4 Unified Rust Audio State Machine (`UnifiedAudioState`) ─────────────

    override suspend fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioUnifiedSnapshot() }

    override suspend fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioUnifiedDispatch(command) }

    override suspend fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedLoadQueue(source, tracks, startIndex, autoPlay)
    }

    override suspend fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedStartAdhkarSession(categoryId, categoryTitle, items, startIndex, autoPlay)
    }

    override suspend fun audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnTrackReady(source, durationMs)
    }

    override suspend fun audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnBuffering(source, buffering)
    }

    override suspend fun audioUnifiedOnExternalPause(
        source: AudioSourceKind,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnExternalPause(source)
    }

    override suspend fun audioUnifiedOnTrackEnded(
        source: AudioSourceKind,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnTrackEnded(source)
    }

    override suspend fun audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnLoadFailed(source, errorMessage)
    }

    override suspend fun audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedSyncPositionMs(source, positionMs)
    }

    override suspend fun setMicActive(active: Boolean): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.setMicActive(active) }

    override suspend fun audioOnWordEnded(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioOnWordEnded() }

    override suspend fun audioStopWord(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioStopWord() }

    // ── Queue & Repeat Operations ─────────────────────────────────────────────

    override suspend fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot =
        withContext(ioDispatcher) { nativeEngine.audioQueueSnapshot(source) }

    override suspend fun audioQueueAdd(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueAdd(source, tracks)
    }

    override suspend fun audioQueuePlayNext(
        source: AudioSourceKind,
        track: AudioTrack,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueuePlayNext(source, track)
    }

    override suspend fun audioQueueJumpTo(
        source: AudioSourceKind,
        index: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueJumpTo(source, index, autoPlay)
    }

    override suspend fun audioQueueRemove(
        source: AudioSourceKind,
        index: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueRemove(source, index)
    }

    override suspend fun audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: Int,
        toIndex: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueReorder(source, fromIndex, toIndex)
    }

    override suspend fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioQueueClear(source) }

    override suspend fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioQueueClearUpNext(source) }

    override suspend fun audioQueueShuffle(
        source: AudioSourceKind,
        seed: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueShuffle(source, seed)
    }

    override suspend fun audioQueueShuffleUpNext(
        source: AudioSourceKind,
        seed: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueShuffleUpNext(source, seed)
    }

    override suspend fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioQueueUnshuffle(source) }

    override suspend fun audioCycleRepeatMode(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioCycleRepeatMode() }

    override suspend fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioSetVerseRepeatRange(source, start, end, remainingRepeats)
    }

    // ── Ambient, Sleep Timer, Playback Speed, Car Mode & Rewayah Notices ──────

    override suspend fun audioSetAmbient(
        soundId: FfiAmbientSoundId,
        volume: Float,
        enabled: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioSetAmbient(soundId, volume, enabled)
    }

    override suspend fun audioStopAllAmbient(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioStopAllAmbient() }

    override suspend fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioSetSleepTimer(mode) }

    override suspend fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioOnSleepTimerTick(elapsedMs) }

    override fun audioSleepTimerPresets(): FfiSleepTimerPresets =
        nativeEngine.audioSleepTimerPresets()

    override fun audioSelectedSleepTimerOption(): String? =
        nativeEngine.audioSelectedSleepTimerOption()

    override fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets =
        nativeEngine.audioPlaybackSpeedPresets()

    override suspend fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioSetCarMode(enabled) }

    override suspend fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioSetCarAyahLabel(label) }

    override suspend fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition? =
        withContext(ioDispatcher) { nativeEngine.audioSkipMushafVerseIfHeld(forward) }

    override fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah =
        nativeEngine.audioResolveTrackRewayah(rewayahName, rawRewayahId, hadExplicitRewayah)

    override suspend fun audioReportSavedRewayahFallback(
        fromRewayah: RewayahId,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioReportSavedRewayahFallback(fromRewayah)
    }

    // ── Rust-Owned Repeat Studio Controller ───────────────────────────────────

    override suspend fun audioRepeatStudioStart(
        req: FfiRepeatStudioRequest,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioStart(req)
    }

    override suspend fun audioRepeatStudioStop(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioRepeatStudioStop() }

    override suspend fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long?,
        enforceSeekSettle: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioTick(source, positionMs, nowMs, enforceSeekSettle)
    }

    override suspend fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioAttachTimings(surah, rewayatId, reciterRewayahName, rawTimings)
    }

    override suspend fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioSetTimings(surah, rewayatId, reciterRewayahName, rawTimings)
    }

    override suspend fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot =
        withContext(ioDispatcher) { nativeEngine.audioRepeatStudioSnapshot() }

    // ── Mushaf Ayah-by-Ayah Player ────────────────────────────────────────────

    override suspend fun mushafPlayerStart(
        req: FfiMushafPlaybackRequest,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerStart(req)
    }

    override suspend fun mushafPlayerPause(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerPause() }

    override suspend fun mushafPlayerResume(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerResume() }

    override suspend fun mushafPlayerStop(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerStop() }

    override suspend fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerNextVerse() }

    override suspend fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerPreviousVerse() }

    override suspend fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerTick(positionMs) }

    override suspend fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerOnSurahEnded() }

    override suspend fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerOnLoadFailed(errorMessage) }

    override suspend fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerSetRate(rate) }

    override suspend fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerSetDisplayedRewayah(rewayah) }

    override suspend fun mushafPlayerSetRepeatCounts(
        verseRepeat: Int,
        rangeRepeat: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerSetRepeatCounts(verseRepeat, rangeRepeat)
    }

    override suspend fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerSetRange(
            rangeStartSurah,
            rangeStartAyah,
            rangeEndSurah,
            rangeEndAyah,
        )
    }

    override suspend fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerProvideTimestampsJson(rewayatId, surah, json)
    }

    override suspend fun mushafPlayerProvideCachedTimestamps(
        rewayatId: String,
        surah: Int,
    ): FfiUnifiedAudioTransition? = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerProvideCachedTimestamps(rewayatId, surah)
    }

    override suspend fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerCompleteTimingVote(rewayatId, timedOut)
    }
}
