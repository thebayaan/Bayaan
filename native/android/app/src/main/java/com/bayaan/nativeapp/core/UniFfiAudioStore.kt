package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.BayaanEngine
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
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackState
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTimestampHit

/** [NativeAudioStore] over the Rust engine. */
internal class UniFfiAudioStore(
    private val engine: BayaanEngine,
) : NativeAudioStore {

    override fun audioPlayWord(
        verseKey: VerseKey,
        wordPosition: Int,
        urlOverride: String?,
    ): FfiUnifiedAudioTransition = engine.audioPlayWord(
        verseKey = verseKey.toFfi(),
        position = wordPosition.coerceAtLeast(1).toUShort(),
        urlOverride = urlOverride,
    )

    // ── Follow-Along Timestamps & Deterministic Audio Coordinator ─────────────

    override fun verseAtPositionMs(
        surahId: Int,
        reciterId: String,
        positionMs: Long,
    ): VerseTimestampHit? = optionalDbCall {
        engine.verseAtPositionMs(
            reciterId = reciterId,
            surah = surahId.coerceIn(1, TOTAL_SURAHS).toUShort(),
            positionMs = positionMs.coerceAtLeast(0L).toULong(),
        )?.let { timing ->
            VerseTimestampHit(
                verseKey = timing.verseKey.toAppModel(),
                wordPosition = null,
                startMs = timing.timestampFromMs.toLong(),
                endMs = timing.timestampToMs.toLong(),
            )
        }
    }

    override fun applyAudioCommand(command: AudioCommand): AudioTransition? {
        val ffiCommand = command.toFfiOrNull() ?: return null
        return runCatching { engine.audioDispatch(ffiCommand).toAppModel() }.getOrNull()
    }

    override fun audioState(): PlaybackState =
        engine.audioState().toAppModel()

    override fun syncAudioPositionMs(source: AudioSourceKind, positionMs: Long) {
        runCatching {
            engine.audioSyncPositionMs(source.toFfi(), positionMs.coerceAtLeast(0L).toULong())
        }
    }

    override fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition = engine.audioUnifiedSnapshot()

    override fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition {
        val coreCommand = command.toFfiOrNull()
        if (coreCommand != null) {
            return engine.audioUnifiedDispatch(coreCommand)
        }
        return when (command) {
            is AudioCommand.SelectQueueIndex -> audioQueueJumpTo(
                source = activeQueueSource(),
                index = command.index,
                autoPlay = true,
            )
            is AudioCommand.RemoveQueueItem -> audioQueueRemove(
                source = activeQueueSource(),
                index = command.index,
            )
            is AudioCommand.MoveQueueItem -> audioQueueReorder(
                source = activeQueueSource(),
                fromIndex = command.fromIndex,
                toIndex = command.toIndex,
            )
            is AudioCommand.AddToQueue -> audioQueueAdd(command.source, command.tracks)
            is AudioCommand.PlayNext -> audioQueuePlayNext(command.source, command.track)
            is AudioCommand.ClearQueue -> audioQueueClear(command.source)
            is AudioCommand.ClearUpNext -> audioQueueClearUpNext(command.source)
            is AudioCommand.ShuffleQueue -> audioQueueShuffle(
                source = command.source,
                seed = command.seed ?: System.nanoTime(),
            )
            is AudioCommand.ShuffleUpNext -> audioQueueShuffleUpNext(
                source = command.source,
                seed = command.seed ?: System.nanoTime(),
            )
            is AudioCommand.UnshuffleQueue -> audioQueueUnshuffle(command.source)
            AudioCommand.CycleRepeatMode -> audioCycleRepeatMode()
            is AudioCommand.StartAdhkarSession -> audioUnifiedStartAdhkarSession(
                categoryId = command.categoryId,
                categoryTitle = command.categoryTitle,
                items = command.items,
                startIndex = command.startIndex,
                autoPlay = command.autoPlay,
            )
            is AudioCommand.StartMushafPlayback -> mushafPlayerStart(command.request)
            // Resolved into a StartMushafPlayback request by the playback controller.
            is AudioCommand.PlayMushafFromVerse -> audioUnifiedSnapshot()
            // Kept by the playback controller, which knows the saved rewayah.
            is AudioCommand.MushafShowRewayah -> audioUnifiedSnapshot()
            AudioCommand.MushafNextVerse -> mushafPlayerNextVerse()
            AudioCommand.MushafPreviousVerse -> mushafPlayerPreviousVerse()
            AudioCommand.MushafPause -> mushafPlayerPause()
            AudioCommand.MushafResume -> mushafPlayerResume()
            AudioCommand.MushafStop -> mushafPlayerStop()
            is AudioCommand.MushafSetRate -> mushafPlayerSetRate(command.rate)
            is AudioCommand.MushafSetRepeatCounts -> mushafPlayerSetRepeatCounts(
                verseRepeat = command.verseRepeat,
                rangeRepeat = command.rangeRepeat,
            )
            is AudioCommand.MushafSetRange -> mushafPlayerSetRange(
                rangeStartSurah = command.start?.surah,
                rangeStartAyah = command.start?.ayah,
                rangeEndSurah = command.end?.surah,
                rangeEndAyah = command.end?.ayah,
            )
            is AudioCommand.PlayWord -> audioPlayWord(
                verseKey = command.verseKey,
                wordPosition = command.wordPosition,
                urlOverride = command.urlOverride,
            )
            AudioCommand.StopWord -> audioStopWord()
            is AudioCommand.StartRepeatStudio -> audioRepeatStudioStart(command.request)
            AudioCommand.StopRepeatStudio -> audioRepeatStudioStop()
            is AudioCommand.SetAmbient -> {
                val targetSound = command.sound
                if (targetSound == null) {
                    audioStopAllAmbient()
                } else {
                    val targetFfi = targetSound.toFfi()
                    // Enforce single-sound parity in Rust UnifiedAudioState so switching sounds
                    // never leaves an older ambient track marked playing in Rust.
                    val currentTracks = engine.audioUnifiedSnapshot().ambientMixer.tracks
                    for (track in currentTracks) {
                        if (track.soundId != targetFfi && (track.enabled || track.playing)) {
                            engine.audioSetAmbient(track.soundId, track.volume, false)
                        }
                    }
                    audioSetAmbient(
                        soundId = targetFfi,
                        volume = command.volume,
                        enabled = command.enabled,
                    )
                }
            }
            AudioCommand.StopAllAmbient -> audioStopAllAmbient()
            is AudioCommand.SetSleepTimer -> {
                val mode: FfiSleepTimerMode? = when {
                    command.stopAtEndOfSurah -> FfiSleepTimerMode.EndOfSurah
                    command.durationMs != null && command.durationMs > 0L -> {
                        val minutes = ((command.durationMs + 59_999L) / 60_000L)
                            .coerceIn(1L, 720L)
                            .toUInt()
                        FfiSleepTimerMode.Minutes(minutes)
                    }
                    else -> null
                }
                audioSetSleepTimer(mode)
            }
            is AudioCommand.SetCarMode -> audioSetCarMode(command.enabled)
            else -> engine.audioUnifiedSnapshot()
        }
    }

    private fun activeQueueSource(): AudioSourceKind =
        when (engine.audioState().activeSource) {
            FfiAudioSourceKind.MUSHAF -> AudioSourceKind.MUSHAF
            else -> AudioSourceKind.MAIN
        }

    override fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedLoadQueue(
        source = source.toFfi(),
        tracks = tracks.map { it.toFfi() },
        startIndex = startIndex.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )

    override fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedStartAdhkarSession(
        categoryId = categoryId,
        categoryTitle = categoryTitle,
        items = items,
        startIndex = startIndex.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )

    override fun audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: Long,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedOnTrackReady(
        source = source.toFfi(),
        durationMs = durationMs.coerceAtLeast(0L).toULong(),
    )

    override fun audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedOnBuffering(
        source = source.toFfi(),
        buffering = buffering,
    )

    override fun audioUnifiedOnExternalPause(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioUnifiedOnExternalPause(source.toFfi())

    override fun audioUnifiedOnTrackEnded(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioUnifiedOnTrackEnded(source.toFfi())

    override fun audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedOnLoadFailed(
        source = source.toFfi(),
        errorMessage = errorMessage,
    )

    override fun audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: Long,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedSyncPositionMs(
        source = source.toFfi(),
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
    )

    override fun setMicActive(active: Boolean): FfiUnifiedAudioTransition = engine.setMicActive(active)

    override fun audioOnWordEnded(): FfiUnifiedAudioTransition = engine.audioOnWordEnded()

    override fun audioStopWord(): FfiUnifiedAudioTransition = engine.audioStopWord()

    // ── Queue & Repeat Operations ─────────────────────────────────────────────

    override fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot =
        engine.audioQueueSnapshot(source.toFfi())

    override fun audioQueueAdd(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
    ): FfiUnifiedAudioTransition = engine.audioQueueAdd(
        source = source.toFfi(),
        tracks = tracks.map { it.toFfi() },
    )

    override fun audioQueuePlayNext(
        source: AudioSourceKind,
        track: AudioTrack,
    ): FfiUnifiedAudioTransition = engine.audioQueuePlayNext(
        source = source.toFfi(),
        track = track.toFfi(),
    )

    override fun audioQueueJumpTo(
        source: AudioSourceKind,
        index: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioQueueJumpTo(
        source = source.toFfi(),
        index = index.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )

    override fun audioQueueRemove(source: AudioSourceKind, index: Int): FfiUnifiedAudioTransition =
        engine.audioQueueRemove(source.toFfi(), index.coerceAtLeast(0).toUInt())

    override fun audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: Int,
        toIndex: Int,
    ): FfiUnifiedAudioTransition = engine.audioQueueReorder(
        source = source.toFfi(),
        fromIndex = fromIndex.coerceAtLeast(0).toUInt(),
        toIndex = toIndex.coerceAtLeast(0).toUInt(),
    )

    override fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioQueueClear(source.toFfi())

    override fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioQueueClearUpNext(source.toFfi())

    override fun audioQueueShuffle(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition =
        engine.audioQueueShuffle(source.toFfi(), seed.toULong())

    override fun audioQueueShuffleUpNext(
        source: AudioSourceKind,
        seed: Long,
    ): FfiUnifiedAudioTransition = engine.audioQueueShuffleUpNext(source.toFfi(), seed.toULong())

    override fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioQueueUnshuffle(source.toFfi())

    override fun audioCycleRepeatMode(): FfiUnifiedAudioTransition = engine.audioCycleRepeatMode()

    override fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition = engine.audioSetVerseRepeatRange(
        source = source.toFfi(),
        start = start.toFfi(),
        end = end.toFfi(),
        remainingRepeats = remainingRepeats.coerceAtLeast(0).toUInt(),
    )

    // ── Ambient, Sleep Timer, Speed, Car Mode & Rewayah Notices ───────────────

    override fun audioSetAmbient(
        soundId: FfiAmbientSoundId,
        volume: Float,
        enabled: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioSetAmbient(
        soundId = soundId,
        volume = volume.coerceIn(0f, 1f),
        enabled = enabled,
    )

    override fun audioStopAllAmbient(): FfiUnifiedAudioTransition = engine.audioStopAllAmbient()

    override fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition =
        engine.audioSetSleepTimer(mode)

    override fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition =
        engine.audioOnSleepTimerTick(elapsedMs.coerceAtLeast(0L).toULong())

    override fun audioSleepTimerPresets(): FfiSleepTimerPresets = engine.audioSleepTimerPresets()

    override fun audioSelectedSleepTimerOption(): String? = engine.audioSelectedSleepTimerOption()

    override fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets =
        engine.audioPlaybackSpeedPresets()

    override fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition =
        engine.audioSetCarMode(enabled)

    override fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition =
        engine.audioSetCarAyahLabel(label)

    override fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition? =
        engine.audioSkipMushafVerseIfHeld(forward)

    override fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah = engine.audioResolveTrackRewayah(
        rewayahName = rewayahName,
        rawRewayahId = rawRewayahId,
        hadExplicitRewayah = hadExplicitRewayah,
    )

    override fun audioReportSavedRewayahFallback(
        fromRewayah: RewayahId,
    ): FfiUnifiedAudioTransition = engine.audioReportSavedRewayahFallback(fromRewayah.toFfi())

    // ── Repeat Studio Controller ──────────────────────────────────────────────

    override fun audioRepeatStudioStart(req: FfiRepeatStudioRequest): FfiUnifiedAudioTransition =
        engine.audioRepeatStudioStart(req)

    override fun audioRepeatStudioStop(): FfiUnifiedAudioTransition =
        engine.audioRepeatStudioStop()

    override fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long?,
        enforceSeekSettle: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioRepeatStudioTick(
        source = source.toFfi(),
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
        nowMs = nowMs?.coerceAtLeast(0L)?.toULong(),
        enforceSeekSettle = enforceSeekSettle,
    )

    override fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition = engine.audioRepeatStudioAttachTimings(
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        rawTimings = rawTimings,
    )

    override fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot = engine.audioRepeatStudioSetTimings(
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        rawTimings = rawTimings,
    )

    override fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot =
        engine.audioRepeatStudioSnapshot()

    // ── Mushaf Ayah-by-Ayah Player ────────────────────────────────────────────

    override fun mushafPlayerStart(req: FfiMushafPlaybackRequest): FfiUnifiedAudioTransition =
        engine.mushafPlayerStart(req)

    override fun mushafPlayerPause(): FfiUnifiedAudioTransition = engine.mushafPlayerPause()

    override fun mushafPlayerResume(): FfiUnifiedAudioTransition = engine.mushafPlayerResume()

    override fun mushafPlayerStop(): FfiUnifiedAudioTransition = engine.mushafPlayerStop()

    override fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition = engine.mushafPlayerNextVerse()

    override fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition =
        engine.mushafPlayerPreviousVerse()

    override fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition =
        engine.mushafPlayerTick(positionMs.coerceAtLeast(0L).toULong())

    override fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition =
        engine.mushafPlayerOnSurahEnded()

    override fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition =
        engine.mushafPlayerOnLoadFailed(errorMessage)

    override fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition =
        engine.mushafPlayerSetRate(rate.coerceIn(0.5f, 2.0f))

    override fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition =
        engine.mushafPlayerSetDisplayedRewayah(rewayah.toFfi())

    override fun mushafPlayerSetRepeatCounts(
        verseRepeat: Int,
        rangeRepeat: Int,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerSetRepeatCounts(
        verseRepeat = verseRepeat.coerceAtLeast(0).toUInt(),
        rangeRepeat = rangeRepeat.coerceAtLeast(0).toUInt(),
    )

    override fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerSetRange(
        rangeStartSurah = rangeStartSurah?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
        rangeStartAyah = rangeStartAyah?.coerceAtLeast(1)?.toUShort(),
        rangeEndSurah = rangeEndSurah?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
        rangeEndAyah = rangeEndAyah?.coerceAtLeast(1)?.toUShort(),
    )

    override fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerProvideTimestampsJson(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        json = json,
    )

    override fun mushafPlayerProvideCachedTimestamps(rewayatId: String, surah: Int): FfiUnifiedAudioTransition? =
        engine.mushafPlayerProvideCachedTimestamps(rewayatId, surah.coerceIn(1, TOTAL_SURAHS).toUShort())

    override fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerCompleteTimingVote(
        rewayatId = rewayatId,
        timedOut = timedOut,
    )
}
