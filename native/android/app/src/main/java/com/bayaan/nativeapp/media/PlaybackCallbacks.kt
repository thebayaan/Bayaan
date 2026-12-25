package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.WordClip
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.flow.update

internal suspend fun BayaanPlaybackController.handleTrackReady(durationMs: Long) {
    isPrimaryTrackLoading = false
    val current = _uiState.value
    val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
    val transition = repository.audioUnifiedOnTrackReady(activeSource, durationMs.coerceAtLeast(0L))
    applyUnifiedTransition(transition = transition, owned = true)
    persistListeningPositionIfEligible(force = true, overrideDurationMs = durationMs)
}

internal suspend fun BayaanPlaybackController.handleBufferingChanged(buffering: Boolean) {
    val current = _uiState.value
    val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
    val transition = repository.audioUnifiedOnBuffering(activeSource, buffering)
    applyUnifiedTransition(transition = transition, owned = true)
}

internal suspend fun BayaanPlaybackController.handleExternalPause() {
    val current = _uiState.value
    val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
    if (ExoPlayerPrimaryEngine.isWithinEndGuard(primaryEngine.currentPositionMs, primaryEngine.durationMs)) {
        return
    }
    val transition = repository.audioUnifiedOnExternalPause(activeSource)
    applyUnifiedTransition(transition = transition, owned = true)
    persistListeningPositionIfEligible(force = true)
}

internal suspend fun BayaanPlaybackController.handleLegacyPlaybackStateChanged(status: PlaybackStatus, durationMs: Long) {
    val current = _uiState.value
    val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
    when (status) {
        PlaybackStatus.PLAYING -> {
            if (current.status == PlaybackStatus.LOADING) {
                handleTrackReady(durationMs)
            } else if (current.status == PlaybackStatus.BUFFERING) {
                handleBufferingChanged(false)
            }
        }
        PlaybackStatus.BUFFERING -> {
            if (current.status == PlaybackStatus.PLAYING && primaryEngine.wantsToPlay) {
                handleBufferingChanged(true)
            }
        }
        PlaybackStatus.PAUSED -> {
            if (current.status == PlaybackStatus.PLAYING &&
                !ExoPlayerPrimaryEngine.isWithinEndGuard(primaryEngine.currentPositionMs, durationMs)
            ) {
                handleExternalPause()
            }
        }
        else -> Unit
    }
    // Keep observed duration updated even if status didn't transition.
    if (durationMs > 0L && durationMs != _uiState.value.durationMs && _uiState.value.activeSource == activeSource) {
        _uiState.update { state ->
            val updatedMini = state.miniPlayer.copy(durationMs = durationMs)
            _miniPlayerState.value = updatedMini
            state.copy(durationMs = durationMs, miniPlayer = updatedMini)
        }
    }
}

internal suspend fun BayaanPlaybackController.handleTrackEnded() {
    val current = _uiState.value
    persistListeningPositionIfEligible(force = true)
    if (current.isMainPlayer()) listenTracker?.onTrackEnded(current.durationMs)

    val transition = when {
        current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true -> {
            repository.mushafPlayerOnSurahEnded()
        }
        current.activeSource != null -> {
            repository.audioUnifiedOnTrackEnded(current.activeSource)
        }
        else -> return
    }

    applyUnifiedTransition(
        transition = transition,
        owned = true,
        fromTrackEnded = true,
        refreshQueue = true,
    )
}

internal suspend fun BayaanPlaybackController.handlePlaybackError(message: String) {
    val current = _uiState.value
    if (silentPrimaryLoad == primaryLoadCount && current.status == PlaybackStatus.PAUSED) {
        // Nobody asked for this load: it is tried again, and may fail aloud, once the user plays the track.
        loadedPrimaryTrackId = null
        loadedPrimarySource = null
        restoredTrackAwaitsLoad = true
        return
    }
    stopPositionSync()

    val transition = when {
        current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true -> {
            repository.mushafPlayerOnLoadFailed(message)
        }
        current.activeSource != null -> {
            repository.audioUnifiedOnLoadFailed(current.activeSource, message)
        }
        else -> {
            // Even if idle, surface debounced failure feedback without inventing audio state.
            _uiState.update { it.copy(errorMessage = message) }
            return
        }
    }

    applyUnifiedTransition(
        transition = transition,
        owned = true,
        refreshQueue = true,
    )
    if (current.isMushafSession()) showMushafPlaybackError(MushafPlaybackError.AUDIO_LOAD_FAILED)
}

internal fun BayaanPlaybackController.showMushafPlaybackError(error: MushafPlaybackError) {
    _uiState.update { it.copy(mushafPlaybackError = error) }
}

internal fun BayaanPlaybackController.showTrackingUnavailable(surah: Int?) {
    val notice = AudioNotice(
        kind = FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH,
        preset = FfiAudioNoticePreset.ERROR,
        title = "",
        surah = surah,
        dedupeKey = "tracking-unavailable|$surah",
        emittedAtMs = clockMs(),
    )
    _uiState.update { it.copy(activeNotice = playerText.notice(notice)) }
}

internal suspend fun BayaanPlaybackController.handleWordEnded() {
    val transition = repository.audioOnWordEnded()
    applyUnifiedTransition(transition = transition, owned = true)
}

internal suspend fun BayaanPlaybackController.handleWordFailed() {
    val failed = _uiState.value.wordClip ?: return
    handleWordEnded()
    _uiState.update { it.copy(wordClip = failed.copy(status = WordClipStatus.FAILED)) }
}

/** Rust knows only that a clip was asked for; [wordBackend] says when it plays or fails. */
internal fun BayaanPlaybackController.shownWordClip(transition: FfiUnifiedAudioTransition, previous: WordClip?): WordClip? {
    val word = transition.wordState ?: return previous?.takeIf { it.status == WordClipStatus.FAILED }
    val verseKey = word.verseKey.toAppModel()
    val position = word.position.toInt()
    val isNewPlay = transition.effects.any { it is FfiUnifiedAudioEffect.PlayWord }
    return previous?.takeIf { !isNewPlay && it.verseKey == verseKey && it.position == position }
        ?: WordClip(verseKey, position, WordClipStatus.LOADING)
}
