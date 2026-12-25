package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiSleepTimerState
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.media.BayaanPlaybackController.PendingPreBindPrimaryState
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext

internal suspend fun BayaanPlaybackController.resolveAyahSeekPositionMs(ayah: Int): Long? {
    val current = _uiState.value
    val surah = current.recitedSurah() ?: return null
    val rewayatId = current.recitedRewayatId() ?: return null
    val reciterRewayahName = if (current.activeChannel == FfiAudioChannel.MUSHAF) {
        lastLoadedMushafReciterRewayahName
    } else {
        activeReciterRewayahName
    }

    val startEntry = repository.timingStartEntryForHafsAyah(
        rewayatId = rewayatId,
        surah = surah,
        hafsAyah = ayah,
        reciterRewayahName = reciterRewayahName,
    )
    if (startEntry != null) {
        return startEntry.timestampFromMs.toLong()
    }
    return repository.positionForVerse(rewayatId, VerseKey(surah, ayah))
        ?.timestampFromMs
        ?.toLong()
}

internal suspend fun BayaanPlaybackController.buildMushafPlaybackRequest(
    command: AudioCommand.PlayMushafFromVerse,
): Pair<FfiMushafPlaybackRequest, String>? {
    val saved = MushafPlayerPreferences.load(repository)
    val savedStream = saved.rewayatId
        ?.takeIf { command.reciterId.isNullOrBlank() && command.rewayatId.isNullOrBlank() }
        ?.let { id -> repository.getReciters().flatMap { it.rewayat }.firstOrNull { it.id == id } }
    val reciterId = command.reciterId?.takeIf { it.isNotBlank() }
        ?: savedStream?.reciterId
        ?: repository.observePreferences().value.reciterId
    // Shares the stream choice of every other surah start (a rewayah that has this surah).
    val track = repository.buildSurahTrack(
        surahId = command.start.surah,
        reciterId = reciterId,
        rewayahId = command.rewayatId ?: savedStream?.id,
    )
    val resolvedReciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return null
    val rewayah = repository.getReciter(resolvedReciterId)
        ?.rewayat
        ?.firstOrNull { it.id == track.rewayahId }
        ?: return null
    val request = FfiMushafPlaybackRequest(
        rewayatId = rewayah.id,
        reciterName = track.artist,
        serverUrl = rewayah.serverUrl,
        surah = command.start.surah.toUShort(),
        startAyah = command.start.ayah.toUShort(),
        rangeStartSurah = command.rangeStart?.surah?.toUShort(),
        rangeStartAyah = command.rangeStart?.ayah?.toUShort(),
        rangeEndSurah = command.rangeEnd?.surah?.toUShort(),
        rangeEndAyah = command.rangeEnd?.ayah?.toUShort(),
        verseRepeat = command.verseRepeat.coerceAtLeast(0).toUInt(),
        rangeRepeat = command.rangeRepeat.coerceAtLeast(0).toUInt(),
        rate = command.rate ?: saved.rate ?: _uiState.value.mushafState?.rate ?: 1.0f,
        // Rust resolves the catalogue name from the stream id; `rewayah.name` is a display label.
        reciterRewayahName = null,
        mushafRewayah = displayedMushafRewayah.toFfi(),
        reciterId = resolvedReciterId,
        startUnit = command.startUnit,
        rangeStartUnit = command.rangeStartUnit,
        rangeEndUnit = command.rangeEndUnit,
    )
    return request to rewayah.name
}

internal fun BayaanPlaybackController.buildMushafSyntheticTrack(
    mushaf: FfiMushafPlaybackSnapshot,
    lockScreen: LockScreenMetadata?,
): AudioTrack {
    val surah = mushaf.currentSurah.toInt()
    val ayah = mushaf.currentVerseKeys.firstOrNull()?.let(VerseKey::parse)?.ayah
    return AudioTrack(
        id = "mushaf:${mushaf.rewayatId}:$surah",
        source = AudioSourceKind.MUSHAF,
        title = lockScreen?.title ?: "Surah $surah",
        subtitle = mushaf.currentVerseLabel ?: lastLoadedMushafRewayahLabel.orEmpty(),
        artist = mushaf.reciterName,
        url = lastLoadedMushafUrl.orEmpty(),
        artworkUrl = lockScreen?.artworkUrl,
        durationMs = mushaf.durationMs.toLong().takeIf { it > 0L },
        surah = surah,
        ayah = ayah,
        reciterId = mushaf.reciterId,
        rewayahId = mushaf.rewayatId,
    )
}

internal fun BayaanPlaybackController.resolveVerseKey(
    channel: FfiAudioChannel,
    mushafState: FfiMushafPlaybackSnapshot?,
    track: AudioTrack?,
    trackOrChannelChanged: Boolean,
    previous: VerseKey?,
): VerseKey? {
    if (channel == FfiAudioChannel.MUSHAF && mushafState != null) {
        if (mushafState.inBasmalaIntro) return null
        // `currentAyah` counts in the reciter's own numbering; the keys are Hafs keys.
        return mushafState.currentVerseKeys.firstOrNull()?.let(VerseKey::parse)
    }
    if (channel == FfiAudioChannel.IDLE || channel == FfiAudioChannel.ADHKAR) {
        return null
    }
    if (track == null || (track.source == AudioSourceKind.MAIN && !followAlongEnabled)) return null
    return if (trackOrChannelChanged) {
        // A whole surah may carry verse 1, which says nothing about what is recited.
        if (track.source != AudioSourceKind.MAIN && track.surah != null && track.ayah != null) VerseKey(track.surah, track.ayah) else null
    } else {
        // Without a verse here, follow-along found none: the track's first verse is no answer.
        previous
    }
}

internal fun BayaanPlaybackController.mapSleepTimerState(
    ffi: FfiSleepTimerState?,
    selectedOptionKey: String?,
): SleepTimerState {
    if (ffi == null) return SleepTimerState()
    return when (val mode = ffi.mode) {
        FfiSleepTimerMode.EndOfSurah -> SleepTimerState(
            isActive = true,
            remainingMs = 0L,
            stopAtEndOfSurah = true,
            durationMinutes = null,
            selectedOptionKey = selectedOptionKey ?: "endOfSurah",
        )
        is FfiSleepTimerMode.Minutes -> SleepTimerState(
            isActive = true,
            remainingMs = ffi.remainingMs?.toLong() ?: (mode.minutes.toLong() * 60_000L),
            stopAtEndOfSurah = false,
            durationMinutes = mode.minutes.toInt(),
            // Null between two offered lengths: the menu marks the one that is nearly left.
            selectedOptionKey = selectedOptionKey,
        )
    }
}

internal fun BayaanPlaybackController.buildMiniPlayerState(
    source: AudioSourceKind?,
    status: PlaybackStatus,
    track: AudioTrack?,
    lockScreen: LockScreenMetadata?,
    positionMs: Long,
    durationMs: Long,
    capabilities: RemoteCapabilities,
    activeVerseKey: VerseKey?,
): MiniPlayerState {
    val visible = source != null &&
        source != AudioSourceKind.AMBIENT &&
        track != null &&
        status != PlaybackStatus.IDLE
    return MiniPlayerState(
        isVisible = visible,
        source = source,
        title = track?.title ?: lockScreen?.title.orEmpty(),
        subtitle = track?.subtitle ?: lockScreen?.album.orEmpty(),
        artist = track?.artist ?: lockScreen?.artist.orEmpty(),
        artworkUrl = track?.artworkUrl ?: lockScreen?.artworkUrl,
        isPlaying = status == PlaybackStatus.PLAYING,
        isBuffering = status == PlaybackStatus.BUFFERING || status == PlaybackStatus.LOADING,
        isLoading = status == PlaybackStatus.LOADING,
        positionMs = positionMs,
        durationMs = durationMs,
        activeVerseKey = activeVerseKey,
        capabilities = capabilities,
        canDismiss = visible,
    )
}

/** [metadata] in the app's language, with a picture from the app when it has no address of its own. */
internal suspend fun BayaanPlaybackController.presentLockScreen(
    metadata: LockScreenMetadata,
    track: AudioTrack?,
    adhkar: FfiAdhkarSessionState?,
): LockScreenMetadata {
    val adhkarPlace = adhkar?.let {
        AdhkarSessionRuntime.existingForBridge(this)?.listPosition(it.categoryId, track?.id)
    }
    val shown = playerText.lockScreen(metadata, track, adhkar, adhkarPlace)
    val resolver = lockScreenArtwork ?: return shown
    if (RemoteCapabilitiesMapper.sanitizeArtworkUriString(shown.artworkUrl) != null) return shown
    val url = when (metadata.source) {
        AudioSourceKind.MAIN -> {
            val recitation = track?.takeIf { it.source == AudioSourceKind.MAIN && it.uploadId == null }
            recitation?.reciterId?.takeIf { it.isNotBlank() }?.let { id ->
                localArtworkUrl("reciter:$id") {
                    resolver.reciter(playerText.englishReciterName(id) ?: recitation.artist)
                }
            }
        }
        AudioSourceKind.ADHKAR -> adhkar?.categoryId?.let { listId ->
            localArtworkUrl("adhkar:$listId") { resolver.adhkar(listId) }
        }
        AudioSourceKind.MUSHAF, AudioSourceKind.AMBIENT -> null
    }
    return if (url == null) shown else shown.copy(artworkUrl = url)
}

/** A picture that is missing is looked for again: the app's files may still be unpacked. */
internal suspend fun BayaanPlaybackController.localArtworkUrl(key: String, find: suspend () -> String?): String? =
    localArtworkUrls[key]
        ?: withContext(ioDispatcher) { runSuspendCatching { find() }.getOrNull() }
            ?.also { localArtworkUrls[key] = it }

/** Repeats what is on screen and on the lock screen after a change of language. */
internal suspend fun BayaanPlaybackController.showInCurrentLanguage() {
    val track = trackAsQueued ?: return
    playerText.loadReciters(queueAsQueued + track)
    val shownTrack = playerText.localize(track)
    val lockScreen = lockScreenAsQueued?.let {
        presentLockScreen(it, track, _uiState.value.adhkarSession)
    }
    val state = _uiState.value
    publishState(
        state.copy(
            currentTrack = shownTrack,
            queue = queueAsQueued.map(playerText::localize),
            lockScreen = lockScreen,
            miniPlayer = state.miniPlayer.copy(title = shownTrack.title, artist = shownTrack.artist),
        ),
    )
    if (lockScreen != null) {
        lockScreenSink.updateLockScreen(
            metadata = lockScreen,
            capabilities = state.capabilities,
            channel = state.activeChannel,
            adhkarTrackControls = state.adhkarTrackControls,
            carMode = state.carMode,
        )
    }
}

internal fun BayaanPlaybackController.publishState(state: PlayerUiState) {
    _uiState.value = state
    _miniPlayerState.value = state.miniPlayer
    _activeVerseKey.value = state.activeVerseKey
}

internal fun BayaanPlaybackController.isPlaybackBlockedByFocus(): Boolean =
    audioFocusCoordinator.isFocusDelayed.value ||
        (audioFocusCoordinator.currentMode.value == AudioSessionMode.PLAYBACK &&
            !audioFocusCoordinator.hasAudioFocus.value)

internal fun BayaanPlaybackController.recordPendingPreBindIfDetached(
    track: AudioTrack,
    source: AudioSourceKind,
    channel: FfiAudioChannel,
    startPositionMs: Long,
    playbackRate: Float,
    autoPlay: Boolean,
) {
    if (primaryEngine === NoOpPrimaryPlaybackEngine) {
        pendingPreBindPrimaryState = PendingPreBindPrimaryState(
            track = track,
            source = source,
            channel = channel,
            startPositionMs = startPositionMs.coerceAtLeast(0L),
            playbackRate = playbackRate,
            autoPlay = autoPlay,
        )
        serviceBindContext?.let(::bindToMediaService)
    } else {
        pendingPreBindPrimaryState = null
    }
}

internal fun BayaanPlaybackController.resolvePreBindReplayTarget(
    current: PlayerUiState,
    pending: PendingPreBindPrimaryState?,
): PendingPreBindPrimaryState? {
    if (restoredTrackAwaitsLoad && current.status == PlaybackStatus.PAUSED) return null
    val channel = current.activeChannel
    if (channel != FfiAudioChannel.MAIN &&
        channel != FfiAudioChannel.MUSHAF &&
        channel != FfiAudioChannel.ADHKAR
    ) {
        return null
    }
    if (current.status == PlaybackStatus.IDLE ||
        current.status == PlaybackStatus.ENDED ||
        current.status == PlaybackStatus.ERROR
    ) {
        return null
    }
    val effectiveRate = if (channel == FfiAudioChannel.MUSHAF) {
        current.mushafState?.rate ?: current.playbackRate
    } else {
        current.playbackRate
    }
    if (pending != null && pending.channel == channel) {
        val trackHasMedia = pending.track.url.isNotBlank() || !pending.track.localPath.isNullOrBlank()
        if (!trackHasMedia) return null
        val effectiveAutoPlay = when (channel) {
            FfiAudioChannel.MUSHAF -> pending.autoPlay && current.mushafState?.paused != true
            else -> pending.autoPlay && current.status != PlaybackStatus.PAUSED
        }
        return pending.copy(
            startPositionMs = pending.startPositionMs.coerceAtLeast(0L),
            playbackRate = effectiveRate,
            autoPlay = effectiveAutoPlay,
        )
    }

    val fallbackSource = channelToSource(channel) ?: return null
    val fallbackTrack = when (channel) {
        FfiAudioChannel.MUSHAF -> {
            val mushaf = current.mushafState ?: return null
            if (!mushaf.active || !mushaf.hasTimestamps) return null
            lastLoadedMushafTrack?.takeIf {
                it.surah == mushaf.currentSurah.toInt() && it.rewayahId == mushaf.rewayatId
            }
        }
        // The state names the track as it was queued; a download is only known from its last load.
        else -> current.currentTrack?.let { track ->
            lastLoadedQueueTrack?.takeIf { it.id == track.id && it.source == track.source } ?: track
        }
    } ?: return null
    val trackHasMedia = fallbackTrack.url.isNotBlank() || !fallbackTrack.localPath.isNullOrBlank()
    if (!trackHasMedia) return null

    val shouldAutoPlay = when (channel) {
        FfiAudioChannel.MUSHAF -> current.mushafState?.paused != true
        else -> current.status == PlaybackStatus.PLAYING ||
            current.status == PlaybackStatus.BUFFERING ||
            current.status == PlaybackStatus.LOADING
    }
    val fallbackPos = when (channel) {
        FfiAudioChannel.MUSHAF -> current.mushafState?.positionMs?.toLong() ?: current.positionMs
        else -> current.positionMs
    }
    return PendingPreBindPrimaryState(
        track = fallbackTrack,
        source = fallbackSource,
        channel = channel,
        startPositionMs = fallbackPos.coerceAtLeast(0L),
        playbackRate = effectiveRate,
        autoPlay = shouldAutoPlay,
    )
}

internal fun BayaanPlaybackController.shouldPollPosition(status: PlaybackStatus, channel: FfiAudioChannel): Boolean =
    channel != FfiAudioChannel.IDLE &&
        channel != FfiAudioChannel.WORD &&
        channel != FfiAudioChannel.MIC_ACTIVE &&
        (status == PlaybackStatus.PLAYING || status == PlaybackStatus.BUFFERING)

internal fun BayaanPlaybackController.channelToSource(channel: FfiAudioChannel): AudioSourceKind? = when (channel) {
    FfiAudioChannel.MAIN -> AudioSourceKind.MAIN
    FfiAudioChannel.MUSHAF -> AudioSourceKind.MUSHAF
    FfiAudioChannel.ADHKAR -> AudioSourceKind.ADHKAR
    FfiAudioChannel.IDLE, FfiAudioChannel.WORD, FfiAudioChannel.MIC_ACTIVE -> null
}

internal inline fun <T> BayaanPlaybackController.runSuspendCatching(block: () -> T): Result<T> = try {
    Result.success(block())
} catch (cancel: CancellationException) {
    throw cancel
} catch (err: Throwable) {
    Result.failure(err)
}
