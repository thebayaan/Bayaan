package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiTrackedPositionResult
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

internal fun BayaanPlaybackController.startPositionSync() {
    if (positionSyncJob?.isActive == true) return
    positionSyncJob = scope.launch {
        while (isActive) {
            delay(pollIntervalMs)
            // A running command moves the position on; ticks must not queue up behind it.
            if (!transitionMutex.tryLock()) continue
            try {
                pollPlaybackTick()
            } finally {
                transitionMutex.unlock()
            }
        }
    }
}

internal fun BayaanPlaybackController.stopPositionSync() {
    positionSyncJob?.cancel()
    positionSyncJob = null
}

internal fun BayaanPlaybackController.startSleepTimerTicker() {
    if (sleepTimerTickerJob?.isActive == true) return
    sleepTimerCountedAtMs = clockMs()
    sleepTimerTickerJob = scope.launch {
        while (isActive) {
            delay(sleepTimerTickIntervalMs)
            val goesOn = transitionMutex.withLock { countDownSleepTimer() }
            if (!goesOn) break
        }
        sleepTimerTickerJob = null
    }
}

/**
 * Takes the time since the last count off the sleep timer; `false` once no minutes are left to
 * count. By the clock, as the timer has a fixed end: this loop stands still while the phone sleeps.
 */
internal suspend fun BayaanPlaybackController.countDownSleepTimer(): Boolean {
    val now = clockMs()
    val elapsedMs = now - sleepTimerCountedAtMs
    sleepTimerCountedAtMs = now
    if (elapsedMs <= 0L) return true
    val transition = repository.audioOnSleepTimerTick(elapsedMs)
    handleSleepTimerTickTransition(transition)
    return transition.sleepTimer?.mode is FfiSleepTimerMode.Minutes
}

internal suspend fun BayaanPlaybackController.handleSleepTimerTickTransition(transition: FfiUnifiedAudioTransition) {
    if (transition.sleepTimer?.mode !is FfiSleepTimerMode.Minutes) {
        clearSavedSleepTimer()
        // Whoever slept through a call does not want the recitation back after it.
        resumeChannelAfterTransientLoss = null
        resumeAmbientAfterTransientLoss = null
    }
    if (transition.effects.isNotEmpty() || transition.transitionSeq > lastExecutedTransitionSeq) {
        applyUnifiedTransition(transition = transition, owned = true)
    } else {
        // Rust returns a non-incrementing snapshot for non-expiring countdown ticks:
        // project updated remainingMs into UI state without re-executing effects.
        val nextSleepTimer = mapSleepTimerState(
            ffi = transition.sleepTimer,
            selectedOptionKey = runSuspendCatching { repository.audioSelectedSleepTimerOption() }.getOrNull(),
        )
        if (nextSleepTimer != _uiState.value.sleepTimer) {
            _uiState.update { it.copy(sleepTimer = nextSleepTimer) }
        }
    }
}

internal fun BayaanPlaybackController.stopSleepTimerTicker() {
    sleepTimerTickerJob?.cancel()
    sleepTimerTickerJob = null
}

internal suspend fun BayaanPlaybackController.pollPlaybackTick() {
    val current = _uiState.value
    if (!shouldPollPosition(current.status, current.activeChannel)) {
        stopPositionSync()
        return
    }

    val positionMs = primaryEngine.currentPositionMs.coerceAtLeast(0L)
    val durationMs = primaryEngine.durationMs.takeIf { it > 0L } ?: current.durationMs

    if (current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true) {
        val transition = repository.mushafPlayerTick(positionMs)
        if (transition.effects.isNotEmpty() || transition.transitionSeq > lastExecutedTransitionSeq) {
            applyUnifiedTransition(transition = transition, owned = true)
        } else {
            publishPositionOnly(positionMs = positionMs, durationMs = durationMs)
        }
        return
    }

    val source = current.activeSource ?: return

    if (current.repeatStudio.isActive) {
        val rsTransition = repository.audioRepeatStudioTick(
            source = source,
            positionMs = positionMs,
            nowMs = clockMs(),
            enforceSeekSettle = true,
        )
        if (rsTransition.effects.isNotEmpty() || rsTransition.transitionSeq > lastExecutedTransitionSeq) {
            applyUnifiedTransition(transition = rsTransition, owned = true)
        }
        val refreshed = runSuspendCatching { repository.audioRepeatStudioSnapshot() }.getOrNull()
        if (refreshed != null) {
            val projected = RepeatStudioUiState.fromFfi(refreshed)
            if (projected != _uiState.value.repeatStudio) {
                _uiState.update { it.copy(repeatStudio = projected) }
            }
        }
    } else {
        repository.audioUnifiedSyncPositionMs(source, positionMs)
    }

    refreshFollowAlongAtPosition(positionMs, overrideDurationMs = durationMs)
    persistListeningPositionIfEligible(force = false, overrideDurationMs = durationMs)
}

internal fun BayaanPlaybackController.trackMainPosition(track: AudioTrack?, positionMs: Long): FfiTrackedPositionResult? {
    val surah = track?.surah ?: return null
    val rewayatId = (track.rewayahId ?: track.reciterId)?.takeIf { it.isNotBlank() } ?: return null
    return repository.timingTrackPositionCached(
        rewayatId = rewayatId,
        surah = surah,
        positionMs = positionMs,
        reciterRewayahName = activeReciterRewayahName,
        mushafRewayah = unitRewayah(),
    )
}

internal fun BayaanPlaybackController.refreshFollowAlongAtPosition(
    positionMs: Long,
    overrideDurationMs: Long? = null,
) {
    val latest = _uiState.value
    val track = latest.currentTrack
    val durationMs = overrideDurationMs?.takeIf { it > 0L } ?: latest.durationMs

    var nextVerseKey = latest.activeVerseKey
    var nextWordPos = latest.activeWordPosition
    var nextMappedAyah = latest.activeMappedAyah
    var nextBasmalaIntro = latest.isInBasmalaIntro
    var nextNumberingMode = latest.timingNumberingMode
    var nextRecitedAyah = latest.recitedAyah

    // The car names the verse whether or not follow-along is on.
    if (latest.activeChannel == FfiAudioChannel.MAIN && !followAlongEnabled) {
        nextRecitedAyah = if (latest.carMode) trackMainPosition(track, positionMs)?.recitedAyah() else null
        nextVerseKey = null
        nextWordPos = null
        nextMappedAyah = null
        nextBasmalaIntro = false
    } else if (track != null && track.surah != null && latest.activeChannel == FfiAudioChannel.MAIN) {
        val tracked = trackMainPosition(track, positionMs)
        if (tracked != null) {
            nextRecitedAyah = tracked.recitedAyah()
            nextNumberingMode = tracked.mode
            nextBasmalaIntro = tracked.inBasmalaIntro
            nextMappedAyah = tracked.activeAyah

            if (tracked.activeAyah != null) {
                val active = tracked.activeAyah!!
                nextVerseKey = VerseKey(active.surah.toInt(), active.primaryHafsAyah.toInt())
                val segments = wordTimingsByVerseKey[active.primaryHafsKey]
                nextWordPos = if (!segments.isNullOrEmpty()) {
                    repository.timingLookupWordAtPosition(segments, positionMs)?.wordPosition?.toInt()
                } else {
                    null
                }
            } else {
                nextVerseKey = null
                nextWordPos = null
            }
        }
    }

    val changed = positionMs != latest.positionMs ||
        durationMs != latest.durationMs ||
        nextVerseKey != latest.activeVerseKey ||
        nextWordPos != latest.activeWordPosition ||
        nextMappedAyah != latest.activeMappedAyah ||
        nextRecitedAyah != latest.recitedAyah ||
        nextBasmalaIntro != latest.isInBasmalaIntro ||
        nextNumberingMode != latest.timingNumberingMode

    if (changed) {
        val updated = latest.copy(
            positionMs = positionMs,
            durationMs = durationMs,
            activeVerseKey = nextVerseKey,
            activeWordPosition = nextWordPos,
            activeMappedAyah = nextMappedAyah,
            recitedAyah = nextRecitedAyah,
            isInBasmalaIntro = nextBasmalaIntro,
            timingNumberingMode = nextNumberingMode,
            miniPlayer = latest.miniPlayer.copy(
                positionMs = positionMs,
                durationMs = durationMs,
                activeVerseKey = nextVerseKey,
            ),
        )
        publishState(updated)
    }
}

internal fun BayaanPlaybackController.publishPositionOnly(positionMs: Long, durationMs: Long) {
    val latest = _uiState.value
    if (positionMs == latest.positionMs && durationMs == latest.durationMs) return
    publishState(
        latest.copy(
            positionMs = positionMs,
            durationMs = durationMs,
            miniPlayer = latest.miniPlayer.copy(
                positionMs = positionMs,
                durationMs = durationMs,
            ),
        ),
    )
}
