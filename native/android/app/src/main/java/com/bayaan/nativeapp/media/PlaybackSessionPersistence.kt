package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

internal suspend fun BayaanPlaybackController.restoreSavedSession() {
    // An upgrade can have written the old app's choice after this controller was created.
    loadAmbientPreferences()
    restoreSleepTimer()
    if (queueChosenByCommand) return
    val session = sessionStore.loadSession() ?: return
    transitionMutex.withLock {
        val state = _uiState.value
        if (queueChosenByCommand ||
            state.activeSource != null ||
            state.activeChannel != FfiAudioChannel.IDLE ||
            repository.audioUnifiedSnapshot().playbackState.toAppModel().currentTrack != null
        ) {
            return@withLock
        }
        isRestoringSession = true
        try {
            val loaded = repository.audioUnifiedLoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = session.tracks,
                startIndex = session.index,
                autoPlay = false,
            )
            applyUnifiedTransition(transition = loaded, owned = true, refreshQueue = true)
            if (session.positionMs > 0L) {
                val sought = repository.audioUnifiedDispatch(AudioCommand.SeekTo(session.positionMs))
                applyUnifiedTransition(transition = sought, owned = true)
            }
        } finally {
            isRestoringSession = false
        }
        applySavedTransport()
        saveMainSession(_uiState.value)
        loadRestoredTrackForCar()
    }
}

/** A car shows only what the media session holds, so there the restored track loads at once, paused. */
internal suspend fun BayaanPlaybackController.loadRestoredTrackForCar() {
    val state = _uiState.value
    if (!state.carMode || !restoredTrackAwaitsLoad || isRestoringSession) return
    // Without a service there is no media session yet; attachServiceBackends() loads the track.
    if (primaryEngine === NoOpPrimaryPlaybackEngine) return
    if (state.activeSource != AudioSourceKind.MAIN || state.status != PlaybackStatus.PAUSED) return
    val track = state.currentTrack ?: return
    val playable = trackForLoad(track)
    loadedPrimaryTrackId = track.id
    loadedPrimarySource = AudioSourceKind.MAIN
    loadOnPrimaryEngine(
        track = playable,
        startPositionMs = state.positionMs,
        autoPlay = false,
        playbackRate = state.playbackRate,
    )
}

internal suspend fun BayaanPlaybackController.restoreSleepTimer() {
    if (sleepTimerChosenByCommand) return
    val endAtMs = sessionStore.sleepTimerEndMs() ?: return
    transitionMutex.withLock {
        if (sleepTimerChosenByCommand || repository.audioUnifiedSnapshot().sleepTimer != null) return
        hasSavedSleepTimerEnd = true
        val remainingMs = endAtMs - clockMs()
        if (remainingMs <= 0L) {
            clearSavedSleepTimer()
            return
        }
        // Rust counts whole minutes: start with the next one and take the excess off.
        val minutes = (remainingMs + 59_999L) / 60_000L
        val started = repository.audioSetSleepTimer(FfiSleepTimerMode.Minutes(minutes.toUInt()))
        applyUnifiedTransition(transition = started, owned = true)
        val excessMs = minutes * 60_000L - remainingMs
        if (excessMs > 0L) {
            handleSleepTimerTickTransition(repository.audioOnSleepTimerTick(excessMs))
        }
    }
}

internal fun BayaanPlaybackController.clearSavedSleepTimer() {
    if (!hasSavedSleepTimerEnd) return
    hasSavedSleepTimerEnd = false
    saveSession { saveSleepTimerEnd(null) }
}

internal suspend fun BayaanPlaybackController.loadAmbientPreferences() {
    if (ambientChosenByCommand) return
    val (sound, volume) = sessionStore.ambient() ?: return
    if (ambientChosenByCommand || ambientMixer.state.value.isEnabled) return
    savedAmbientSound = sound
    ambientMixer.setAmbient(sound = sound, enabled = false, volume = volume)
}

internal fun BayaanPlaybackController.saveSession(write: suspend PlaybackSessionStore.() -> Unit) {
    scope.launch {
        sessionWriteMutex.withLock {
            runSuspendCatching { sessionStore.write() }
        }
    }
}

internal fun BayaanPlaybackController.saveMainSession(state: PlayerUiState) {
    if (isRestoringSession ||
        state.activeSource != AudioSourceKind.MAIN ||
        state.activeChannel != FfiAudioChannel.MAIN
    ) {
        return
    }
    val track = state.currentTrack ?: return
    val queue = queueAsQueued
    if (queue.isEmpty()) return
    if (queue != savedQueue) {
        savedQueue = queue
        saveSession { saveQueue(queue) }
    }
    val isSettled = state.status == PlaybackStatus.PAUSED || state.status == PlaybackStatus.ENDED
    val place = savedPlace
    if (isSettled || place == null || place.trackId != track.id || place.index != state.queueIndex) {
        saveMainPlace(state, track, state.positionMs, state.durationMs)
    }
}

internal fun BayaanPlaybackController.saveMainPlace(state: PlayerUiState, track: AudioTrack, positionMs: Long, durationMs: Long) {
    if (state.activeSource != AudioSourceKind.MAIN || state.activeChannel != FfiAudioChannel.MAIN) return
    val place = PlaybackPlace(
        trackId = track.id,
        index = state.queueIndex,
        positionMs = positionMs,
        durationMs = durationMs,
    )
    if (place == savedPlace) return
    savedPlace = place
    saveSession { savePlace(place) }
}

/**
 * Saves a change of the main queue while verse audio, an adhkar or a word clip owns the player:
 * [saveMainSession] looks only at a main player in front.
 */
internal suspend fun BayaanPlaybackController.saveQueueSetAside(command: AudioCommand) {
    when (command) {
        is AudioCommand.AddToQueue,
        is AudioCommand.PlayNext,
        is AudioCommand.RemoveQueueItem,
        is AudioCommand.RemoveUploadsFromQueue,
        is AudioCommand.MoveQueueItem,
        is AudioCommand.ClearUpNext,
        is AudioCommand.ShuffleQueue,
        is AudioCommand.ShuffleUpNext,
        is AudioCommand.UnshuffleQueue,
        -> Unit
        else -> return
    }
    if (_uiState.value.activeChannel == FfiAudioChannel.MAIN) return
    val snapshot = runSuspendCatching { repository.audioQueueSnapshot(AudioSourceKind.MAIN) }.getOrNull() ?: return
    val queue = snapshot.tracks.map { it.toAppModel() }
    if (queue == savedQueue) return
    val index = snapshot.currentIndex.toInt()
    val track = queue.getOrNull(index)
    if (track == null) {
        if (savedQueue == null) return
        savedQueue = null
        savedPlace = null
        saveSession { clearQueue() }
        return
    }
    val place = savedPlace?.takeIf { it.trackId == track.id }?.copy(index = index)
        ?: PlaybackPlace(
            trackId = track.id,
            index = index,
            positionMs = (command as? AudioCommand.AddToQueue)?.takeIf { queue.size == it.tracks.size }?.resumeAtMs ?: 0L,
            durationMs = track.durationMs ?: 0L,
        )
    savedQueue = queue
    savedPlace = place
    saveSession {
        saveQueue(queue)
        savePlace(place)
    }
}

internal fun BayaanPlaybackController.noteCommand(command: AudioCommand) {
    when (command) {
        is AudioCommand.LoadQueue,
        is AudioCommand.AddToQueue,
        is AudioCommand.PlayNext,
        is AudioCommand.ClearQueue,
        is AudioCommand.StartAdhkarSession,
        is AudioCommand.StartMushafPlayback,
        is AudioCommand.PlayMushafFromVerse,
        AudioCommand.Stop,
        AudioCommand.Dismiss,
        -> queueChosenByCommand = true
        is AudioCommand.SetSleepTimer -> sleepTimerChosenByCommand = true
        is AudioCommand.SetAmbient -> ambientChosenByCommand = true
        else -> Unit
    }
}

/**
 * Gives the main player the saved speed and repeat mode once it holds its first queue: Rust
 * ignores both while nothing is loaded, and keeps them for the rest of the process.
 */
internal suspend fun BayaanPlaybackController.applySavedTransport() {
    if (savedTransportApplied) return
    val state = _uiState.value
    if (state.activeSource != AudioSourceKind.MAIN || state.activeChannel != FfiAudioChannel.MAIN) return
    savedTransportApplied = true
    val rate = repository.observeAppSettings().value.playbackSpeed
    if (state.playbackRate == 1.0f && rate.isFinite() && rate > 0f && rate != 1.0f) {
        val transition = repository.audioUnifiedDispatch(AudioCommand.SetRate(PlaybackRates.clamp(rate)))
        applyUnifiedTransition(transition = transition, owned = true)
    }
    val repeatMode = sessionStore.repeatMode()
    if (state.repeatMode == RepeatMode.OFF && repeatMode != RepeatMode.OFF) {
        val transition = repository.audioUnifiedDispatch(AudioCommand.SetRepeatMode(repeatMode))
        applyUnifiedTransition(transition = transition, owned = true)
    }
}

internal fun BayaanPlaybackController.saveAfterCommand(command: AudioCommand, sourceBefore: AudioSourceKind?) {
    val state = _uiState.value
    val isMainActive = state.activeSource == AudioSourceKind.MAIN && state.activeChannel == FfiAudioChannel.MAIN
    when (command) {
        is AudioCommand.SetRate, is AudioCommand.StartRepeatStudio, is AudioCommand.MushafSetRate -> {
            val mushafRate = when {
                command is AudioCommand.MushafSetRate -> PlaybackRates.clamp(command.rate)
                state.activeChannel == FfiAudioChannel.MUSHAF -> state.mushafState?.rate
                else -> null
            }
            if (mushafRate != null) {
                saveMushafPreferences { it.copy(rate = mushafRate) }
            } else if (isMainActive) {
                val rate = state.playbackRate
                scope.launch {
                    sessionWriteMutex.withLock {
                        if (repository.observeAppSettings().value.playbackSpeed != rate) {
                            runSuspendCatching {
                                repository.updatePreferences { it.copy(playbackSpeed = rate) }
                            }
                        }
                    }
                }
            }
        }
        is AudioCommand.SetRepeatMode, AudioCommand.CycleRepeatMode -> {
            val mode = state.repeatMode
            if (isMainActive) saveSession { saveRepeatMode(mode) }
        }
        is AudioCommand.ClearQueue,
        is AudioCommand.RemoveQueueItem,
        is AudioCommand.RemoveUploadsFromQueue,
        AudioCommand.Dismiss,
        -> {
            val clearsMain = if (command is AudioCommand.ClearQueue) {
                command.source == AudioSourceKind.MAIN
            } else {
                // Closing an adhkar or the Mushaf player must not forget the main queue.
                sourceBefore == AudioSourceKind.MAIN && state.activeSource == null
            }
            if (clearsMain) {
                savedQueue = null
                savedPlace = null
                saveSession { clearQueue() }
            }
        }
        else -> Unit
    }
}

internal fun BayaanPlaybackController.saveMushafPreferences(transform: (MushafPlayerPreferences) -> MushafPlayerPreferences) {
    scope.launch {
        sessionWriteMutex.withLock {
            runSuspendCatching { MushafPlayerPreferences.update(repository, transform) }
        }
    }
}
