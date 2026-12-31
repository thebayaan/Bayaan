package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.nativeapp.analytics.SkipDirection
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.isUploadIn
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.core.uploadId
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal suspend fun BayaanPlaybackController.handleCommand(command: AudioCommand) {
    val current = _uiState.value

    // Sync live engine position into Rust before transport transitions so Pause/Play/Skip/Rate
    // preserve accurate progress.
    val livePositionMs = livePositionMs(current)
    if (current.activeSource != null &&
        current.activeChannel != FfiAudioChannel.MUSHAF &&
        livePositionMs > 0L &&
        command !is AudioCommand.SeekTo &&
        command !is AudioCommand.SeekBy &&
        command !is AudioCommand.SetAmbient &&
        command !is AudioCommand.StopAllAmbient &&
        command !is AudioCommand.SetAmbientPauseWithMain &&
        command !is AudioCommand.StopAmbientSamplingIfPrimaryIdle &&
        command !is AudioCommand.DismissActiveNotice &&
        command !is AudioCommand.DismissPlaybackFailure
    ) {
        repository.audioUnifiedSyncPositionMs(current.activeSource, livePositionMs)
    }

    // Explicit user pause/stop/dismiss cancels any pending transient or delayed-focus auto-resume.
    val isExplicitPrimaryCancel = command is AudioCommand.Pause ||
        command is AudioCommand.Stop ||
        command is AudioCommand.Dismiss ||
        command is AudioCommand.MushafPause ||
        command is AudioCommand.MushafStop
    if (isExplicitPrimaryCancel) {
        resumeChannelAfterTransientLoss = null
    }

    reportToAnalytics(command, current, livePositionMs)

    when (command) {
        is AudioCommand.SeekBy -> {
            // Commands run one at a time and the player reports a seek's target at once, so quick
            // taps add up without keeping the last target.
            val duration = primaryEngine.durationMs.takeIf { it > 0L && playerHoldsCurrentTrack(current) }
                ?: current.durationMs
            val maxPos = if (duration > 0L) duration else Long.MAX_VALUE
            val targetMs = (livePositionMs + command.deltaMs).coerceIn(0L, maxPos)
            reportSeek(current, fromMs = livePositionMs, toMs = targetMs)
            val transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(targetMs))
            applyUnifiedTransition(transition = transition, owned = true)
            refreshFollowAlongAtPosition(targetMs)
            savePlaceIfPaused()
        }

        is AudioCommand.SeekToAyah -> {
            val targetMs = resolveAyahSeekPositionMs(command.ayah)
            if (targetMs != null) {
                reportSeek(current, fromMs = livePositionMs, toMs = targetMs)
                val transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(targetMs))
                applyUnifiedTransition(transition = transition, owned = true)
                refreshFollowAlongAtPosition(targetMs)
                savePlaceIfPaused()
                if (command.play && !_uiState.value.isActivelyPlaying && !_uiState.value.isLoadingTrack) {
                    applyUnifiedTransition(
                        transition = repository.audioUnifiedDispatch(AudioCommand.Play),
                        owned = true,
                    )
                }
            } else if (command.play) {
                showTrackingUnavailable(current.currentTrack?.surah)
            }
            // So that trying again can work.
            if (targetMs == null) retryFailedTimestamps()
        }

        is AudioCommand.SeekToRewayahUnit -> {
            val mappedTarget = currentSurahMapping
                ?.entries
                ?.firstOrNull { command.unitKey in it.unitKeys }
                ?.timestampFromMs
                ?.toLong()
            val targetMs = mappedTarget ?: resolveAyahSeekPositionMs(command.fallbackHafsAyah)
            if (targetMs != null) {
                reportSeek(current, fromMs = livePositionMs, toMs = targetMs)
                val transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(targetMs))
                applyUnifiedTransition(transition = transition, owned = true)
                refreshFollowAlongAtPosition(targetMs)
                savePlaceIfPaused()
            } else {
                retryFailedTimestamps()
            }
        }

        is AudioCommand.SetAmbientPauseWithMain -> {
            val wasAudible = ambientMixer.state.value.isAudible
            ambientMixer.setPauseWithMain(command.pauseWithMain)
            val ambient = ambientMixer.state.value
            if (!wasAudible && ambient.isAudible && ambient.sound != null) {
                // It plays by itself now, so it needs the audio focus.
                val transition = repository.audioUnifiedDispatch(
                    AudioCommand.SetAmbient(sound = ambient.sound, enabled = true, volume = ambient.volume),
                )
                applyUnifiedTransition(transition = transition, owned = true)
            }
            if (command.pauseWithMain && !current.isActivelyPlaying && !current.isLoadingTrack) {
                ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying = false, primaryDidEnd = false)
            }
        }

        AudioCommand.StopAmbientSamplingIfPrimaryIdle -> {
            resumeAmbientAfterTransientLoss = null
            val primaryActive = current.isActivelyPlaying ||
                current.isLoadingTrack ||
                (current.activeChannel == FfiAudioChannel.MUSHAF &&
                    current.mushafState?.active == true &&
                    !current.mushafState.paused)
            val selectedSound = ambientMixer.state.value.sound
            val stoppedSampling = ambientMixer.stopSamplingIfPrimaryIdle(
                isPrimaryActivelyPlaying = primaryActive,
            )
            if (stoppedSampling) {
                val transition = repository.audioStopAllAmbient()
                applyUnifiedTransition(
                    transition = transition,
                    owned = true,
                    preserveAmbientSelectedSound = selectedSound != null,
                )
            }
        }

        AudioCommand.DismissActiveNotice -> {
            _uiState.update { it.copy(activeNotice = null) }
        }

        AudioCommand.DismissPlaybackFailure -> {
            dismissedErrorMessage = current.errorMessage ?: dismissedErrorMessage
            _uiState.update {
                it.copy(playbackFailureNotice = null, errorMessage = null, mushafPlaybackError = null)
            }
        }

        is AudioCommand.StartRepeatStudio -> {
            if (current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true) {
                // A new range alone leaves the player where it is, which can be past the range's end.
                val session = lastMushafRequest?.takeIf { it.rewayatId == current.mushafState.rewayatId }
                if (command.request.seekToStart && session != null) {
                    startMushafPlayback(
                        session.copy(
                            surah = command.request.surah,
                            startAyah = command.request.fromAyah,
                            rangeStartSurah = command.request.surah,
                            rangeStartAyah = command.request.fromAyah,
                            rangeEndSurah = command.request.surah,
                            rangeEndAyah = command.request.toAyah,
                            verseRepeat = command.request.verseRepeatCount,
                            rangeRepeat = command.request.rangeRepeatCount,
                            rate = command.rate ?: current.mushafState.rate,
                            mushafRewayah = displayedMushafRewayah.toFfi(),
                            startUnit = command.request.rangeStartUnit,
                            rangeStartUnit = command.request.rangeStartUnit,
                            rangeEndUnit = command.request.rangeEndUnit,
                        ),
                    )
                    return
                }
                // Route Mushaf Repeat Studio directly through Rust MushafPlaybackController APIs
                // because Rust UnifiedAudioState skips Main RepeatStudio ticks while Mushaf is active.
                if (command.rate != null) {
                    val rateTransition = repository.mushafPlayerSetRate(command.rate)
                    applyUnifiedTransition(transition = rateTransition, owned = true)
                }
                val surah = command.request.surah.toInt()
                val fromAyah = command.request.fromAyah.toInt()
                val toAyah = command.request.toAyah.toInt()
                val rangeTransition = repository.mushafPlayerSetRange(
                    rangeStartSurah = surah,
                    rangeStartAyah = fromAyah,
                    rangeEndSurah = surah,
                    rangeEndAyah = toAyah,
                )
                applyUnifiedTransition(transition = rangeTransition, owned = true)
                val countsTransition = repository.mushafPlayerSetRepeatCounts(
                    verseRepeat = command.request.verseRepeatCount.toInt(),
                    rangeRepeat = command.request.rangeRepeatCount.toInt(),
                )
                applyUnifiedTransition(transition = countsTransition, owned = true)
                if (_uiState.value.mushafState?.paused == true) {
                    val resumeTransition = repository.mushafPlayerResume()
                    applyUnifiedTransition(transition = resumeTransition, owned = true)
                }
                return
            }
            if (command.rate != null) {
                val rateTransition = repository.audioUnifiedDispatch(AudioCommand.SetRate(command.rate))
                applyUnifiedTransition(transition = rateTransition, owned = true)
            }
            val repeatsActivePlayer = current.activeSource == command.request.source.toAppModel()
            // Play on an ended track goes on to the next one; a seek makes it a paused one again.
            if (repeatsActivePlayer && current.status == PlaybackStatus.ENDED) {
                applyUnifiedTransition(
                    transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(0L)),
                    owned = true,
                )
            }
            val transition = repository.audioRepeatStudioStart(command.request)
            applyUnifiedTransition(transition = transition, owned = true)
            if (repeatsActivePlayer && _uiState.value.status == PlaybackStatus.PAUSED) {
                applyUnifiedTransition(
                    transition = repository.audioUnifiedDispatch(AudioCommand.Play),
                    owned = true,
                )
            }
            val rsSnapshot = repository.audioRepeatStudioSnapshot()
            _uiState.update { it.copy(repeatStudio = RepeatStudioUiState.fromFfi(rsSnapshot)) }

            // Deferred fromAyah > 1 initial seek: if Rust reported pendingInitialSeek because
            // timings aren't cached yet, fetch offline/CDN timestamps and attach immediately.
            // NEVER pass track.subtitle (Arabic surah name) as reciterRewayahName (R1-BLOCKER-2).
            if (rsSnapshot.active && rsSnapshot.pendingInitialSeek) {
                val rewayatId = command.request.rewayatId
                    ?: _uiState.value.currentTrack?.rewayahId
                    ?: _uiState.value.currentTrack?.reciterId
                if (!rewayatId.isNullOrBlank()) {
                    scope.launch {
                        loadLiveTimestamps(
                            rewayatId = rewayatId,
                            surah = rsSnapshot.surah.toInt(),
                            reciterRewayahName = command.request.reciterRewayahName?.takeIf { it.isNotBlank() },
                            mushafRewayah = unitRewayah(),
                        )
                    }
                }
            }
        }

        AudioCommand.StopRepeatStudio -> {
            if (current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true) {
                val clearRange = repository.mushafPlayerSetRange(null, null, null, null)
                applyUnifiedTransition(transition = clearRange, owned = true)
                val resetCounts = repository.mushafPlayerSetRepeatCounts(verseRepeat = 1, rangeRepeat = 1)
                applyUnifiedTransition(transition = resetCounts, owned = true)
                return
            }
            val transition = repository.audioRepeatStudioStop()
            applyUnifiedTransition(transition = transition, owned = true)
            _uiState.update { it.copy(repeatStudio = RepeatStudioUiState()) }
        }

        is AudioCommand.LoadQueue -> {
            if (command.source == AudioSourceKind.MAIN) waitingPlace = null
            val transition = repository.audioUnifiedLoadQueue(
                source = command.source,
                tracks = command.tracks,
                startIndex = command.startIndex,
                autoPlay = command.autoPlay,
            )
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.StartAdhkarSession -> {
            val transition = repository.audioUnifiedStartAdhkarSession(
                categoryId = command.categoryId,
                categoryTitle = command.categoryTitle,
                items = command.items,
                startIndex = command.startIndex,
                autoPlay = command.autoPlay,
            )
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.PlayMushafFromVerse -> {
            val (request, rewayahLabel) = buildMushafPlaybackRequest(command) ?: return
            lastLoadedMushafReciterRewayahName = null
            lastLoadedMushafRewayahLabel = rewayahLabel
            startMushafPlayback(request)
            saveMushafPreferences { saved ->
                saved.copy(
                    rewayatId = if (command.rewayatId != null) request.rewayatId else saved.rewayatId,
                    reciterName = if (command.rewayatId != null) request.reciterName else saved.reciterName,
                    rate = command.rate?.let(PlaybackRates::clamp) ?: saved.rate,
                )
            }
        }

        is AudioCommand.StartMushafPlayback -> {
            lastLoadedMushafReciterRewayahName = command.request.reciterRewayahName?.takeIf { it.isNotBlank() }
            lastLoadedMushafRewayahLabel = lastLoadedMushafReciterRewayahName
            startMushafPlayback(command.request)
        }

        AudioCommand.MushafNextVerse -> {
            val transition = repository.mushafPlayerNextVerse()
            applyUnifiedTransition(transition = transition, owned = true)
        }

        AudioCommand.MushafPreviousVerse -> {
            val transition = repository.mushafPlayerPreviousVerse()
            applyUnifiedTransition(transition = transition, owned = true)
        }

        AudioCommand.MushafPause -> {
            val transition = repository.mushafPlayerPause()
            applyUnifiedTransition(transition = transition, owned = true)
        }

        AudioCommand.MushafResume -> {
            val transition = repository.mushafPlayerResume()
            applyUnifiedTransition(transition = transition, owned = true)
        }

        AudioCommand.MushafStop -> {
            _uiState.update { it.copy(mushafPlaybackError = null) }
            val transition = repository.mushafPlayerStop()
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.MushafSetRate -> {
            val transition = repository.mushafPlayerSetRate(command.rate)
            applyUnifiedTransition(transition = transition, owned = true)
        }

        is AudioCommand.MushafSetRepeatCounts -> {
            val transition = repository.mushafPlayerSetRepeatCounts(
                verseRepeat = command.verseRepeat,
                rangeRepeat = command.rangeRepeat,
            )
            applyUnifiedTransition(transition = transition, owned = true)
        }

        is AudioCommand.MushafSetRange -> {
            val transition = repository.mushafPlayerSetRange(
                rangeStartSurah = command.start?.surah,
                rangeStartAyah = command.start?.ayah,
                rangeEndSurah = command.end?.surah,
                rangeEndAyah = command.end?.ayah,
            )
            applyUnifiedTransition(transition = transition, owned = true)
        }

        is AudioCommand.MushafShowRewayah -> showRewayah(command)

        is AudioCommand.PlayWord -> {
            val transition = repository.audioPlayWord(
                verseKey = command.verseKey,
                wordPosition = command.wordPosition,
                urlOverride = command.urlOverride,
            )
            applyUnifiedTransition(transition = transition, owned = true)
        }

        AudioCommand.StopWord -> {
            val transition = repository.audioStopWord()
            applyUnifiedTransition(transition = transition, owned = true)
            // A failed clip is kept until it is stopped or another one starts.
            _uiState.update { it.copy(wordClip = null) }
        }

        AudioCommand.CycleRepeatMode -> {
            val transition = repository.audioCycleRepeatMode()
            applyUnifiedTransition(transition = transition, owned = true)
        }

        is AudioCommand.SelectQueueIndex -> {
            // Verse audio has no queue.
            if (current.isMushafSession()) return
            val source = current.activeSource ?: AudioSourceKind.MAIN
            val transition = repository.audioQueueJumpTo(source, command.index, autoPlay = true)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.RemoveQueueItem -> {
            // Verse audio has no queue.
            if (current.isMushafSession()) return
            val source = current.activeSource ?: AudioSourceKind.MAIN
            val transition = repository.audioQueueRemove(source, command.index)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.RemoveUploadsFromQueue -> removeUploadsFromMainQueue(command.uploadIds)

        is AudioCommand.MoveQueueItem -> {
            // Verse audio has no queue.
            if (current.isMushafSession()) return
            val source = current.activeSource ?: AudioSourceKind.MAIN
            val transition = repository.audioQueueReorder(source, command.fromIndex, command.toIndex)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.AddToQueue -> {
            val isFirst = command.resumeAtMs > 0L &&
                repository.audioQueueSnapshot(command.source).tracks.isEmpty()
            val transition = repository.audioQueueAdd(command.source, command.tracks)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            if (isFirst) waitingPlace = command.tracks.firstOrNull()?.let { it.id to command.resumeAtMs }
        }

        is AudioCommand.PlayNext -> {
            val transition = repository.audioQueuePlayNext(command.source, command.track)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.ClearQueue -> {
            if (command.source == AudioSourceKind.MAIN) waitingPlace = null
            val transition = repository.audioQueueClear(command.source)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.ClearUpNext -> {
            val transition = repository.audioQueueClearUpNext(command.source)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.ShuffleQueue -> {
            val seed = command.seed ?: clockMs()
            val transition = repository.audioQueueShuffle(command.source, seed)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.ShuffleUpNext -> {
            val seed = command.seed ?: clockMs()
            val transition = repository.audioQueueShuffleUpNext(command.source, seed)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.UnshuffleQueue -> {
            val transition = repository.audioQueueUnshuffle(command.source)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }

        is AudioCommand.SetAmbient -> {
            resumeAmbientAfterTransientLoss = null
            val ambient = ambientMixer.state.value
            if (command.enabled &&
                command.sound != null &&
                command.sound == ambient.sound &&
                command.volume != ambient.volume &&
                ambient.isEnabled &&
                ambient.isPausedWithMain
            ) {
                // A volume for a sound that waits for the recitation. Through Rust it would count
                // as a start and take the audio focus from another app.
                ambientMixer.setVolume(command.volume)
                return
            }
            // Delegate to audioUnifiedDispatch(SetAmbient) so UniFfiBayaanNativeEngine enforces
            // single-sound cleanup across all other Rust UnifiedAudioState ambient tracks (R1-MAJOR-3).
            val transition = if (command.sound == null) {
                repository.audioStopAllAmbient()
            } else {
                repository.audioUnifiedDispatch(command)
            }
            applyUnifiedTransition(transition = transition, owned = true)
            if ((command.sound == null || !command.enabled) &&
                audioFocusCoordinator.isFocusDelayed.value &&
                resumeChannelAfterTransientLoss == null &&
                resumeAmbientAfterTransientLoss == null
            ) {
                audioFocusCoordinator.abandonFocus()
            }
        }

        AudioCommand.StopAllAmbient -> {
            resumeAmbientAfterTransientLoss = null
            val transition = repository.audioStopAllAmbient()
            applyUnifiedTransition(transition = transition, owned = true)
            if (audioFocusCoordinator.isFocusDelayed.value &&
                resumeChannelAfterTransientLoss == null &&
                resumeAmbientAfterTransientLoss == null
            ) {
                audioFocusCoordinator.abandonFocus()
            }
        }

        is AudioCommand.SetSleepTimer -> {
            val mode: FfiSleepTimerMode? = when {
                command.stopAtEndOfSurah -> FfiSleepTimerMode.EndOfSurah
                command.durationMs != null && command.durationMs > 0L -> {
                    val minutes = ((command.durationMs + 59_999L) / 60_000L).toUInt().coerceAtLeast(1U)
                    FfiSleepTimerMode.Minutes(minutes)
                }
                else -> null
            }
            val transition = repository.audioSetSleepTimer(mode)
            sleepTimerCountedAtMs = clockMs()
            applyUnifiedTransition(transition = transition, owned = true)
            if (mode is FfiSleepTimerMode.Minutes) {
                val endAtMs = clockMs() + mode.minutes.toLong() * 60_000L
                hasSavedSleepTimerEnd = true
                saveSession { saveSleepTimerEnd(endAtMs) }
            } else {
                // Also covers an end saved by an earlier process that was not restored yet.
                hasSavedSleepTimerEnd = true
                clearSavedSleepTimer()
            }
        }

        is AudioCommand.SetCarMode -> {
            val transition = repository.audioSetCarMode(command.enabled)
            applyUnifiedTransition(transition = transition, owned = true)
        }

        is AudioCommand.SeekTo -> {
            reportSeek(current, fromMs = livePositionMs, toMs = command.positionMs)
            val transition = repository.audioUnifiedDispatch(command)
            applyUnifiedTransition(transition = transition, owned = true)
            refreshFollowAlongAtPosition(command.positionMs)
            persistListeningPositionIfEligible(force = true)
        }

        else -> {
            val needsQueueRefresh = command is AudioCommand.SkipNext ||
                command is AudioCommand.SkipPrevious ||
                command is AudioCommand.ActivateSource ||
                command is AudioCommand.ReleaseSource ||
                command is AudioCommand.Stop ||
                command is AudioCommand.Dismiss
            val transition = repository.audioUnifiedDispatch(command)
            applyUnifiedTransition(
                transition = transition,
                owned = true,
                refreshQueue = needsQueueRefresh,
            )
        }
    }

    // If user explicitly cancelled/paused playback while waiting on delayed focus and no ambient
    // sound is also queued for delayed focus, abandon the pending OS AudioFocusRequest cleanly.
    if (isExplicitPrimaryCancel &&
        audioFocusCoordinator.isFocusDelayed.value &&
        resumeChannelAfterTransientLoss == null &&
        resumeAmbientAfterTransientLoss == null
    ) {
        audioFocusCoordinator.abandonFocus()
    }
}

/**
 * Puts the track that an empty queue got at the place it was left at. Behind another channel it is not
 * loaded and has no place in Rust yet, so that waits until the main player is in front.
 */
internal suspend fun BayaanPlaybackController.placeWaitingTrack() {
    val (trackId, positionMs) = waitingPlace ?: return
    val state = _uiState.value
    if (state.activeSource != AudioSourceKind.MAIN || state.activeChannel != FfiAudioChannel.MAIN) return
    waitingPlace = null
    if (state.currentTrack?.id != trackId || state.positionMs > 0L) return
    applyUnifiedTransition(
        transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(positionMs)),
        owned = true,
    )
}

/** Where the current track stands. The shared player may still hold what another channel played. */
internal fun BayaanPlaybackController.livePositionMs(state: PlayerUiState): Long =
    primaryEngine.currentPositionMs.takeIf { it > 0L && playerHoldsCurrentTrack(state) } ?: state.positionMs

internal fun BayaanPlaybackController.playerHoldsCurrentTrack(state: PlayerUiState): Boolean =
    loadedPrimaryTrackId == state.currentTrack?.id && loadedPrimarySource == state.activeSource

internal suspend fun BayaanPlaybackController.removeUploadsFromMainQueue(uploadIds: Set<String>) {
    val queue = repository.audioQueueSnapshot(AudioSourceKind.MAIN)
    val currentIndex = queue.currentIndex.toInt()
    val removed = queue.tracks.indices.filter { queue.tracks[it].toAppModel().isUploadIn(uploadIds) }
    // The current track goes last, so the only track that loads is the one that stays.
    val order = removed.filter { it != currentIndex }.asReversed() +
        if (currentIndex in removed) listOf(currentIndex - removed.count { it < currentIndex }) else emptyList()
    for (index in order) {
        val transition = repository.audioQueueRemove(AudioSourceKind.MAIN, index)
        applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
    }
}

/** Commands come from the listener only; the player's own transitions do not pass here. */
internal fun BayaanPlaybackController.reportToAnalytics(command: AudioCommand, current: PlayerUiState, positionMs: Long) {
    when (command) {
        AudioCommand.SkipNext -> {
            val hasNext = current.queueIndex < current.queue.lastIndex || current.repeatMode == RepeatMode.ALL
            if (current.isMainPlayer() && hasNext) listenTracker?.onSkipped(SkipDirection.NEXT, positionMs)
        }
        AudioCommand.SkipPrevious -> {
            if (current.isMainPlayer()) listenTracker?.onSkipped(SkipDirection.PREVIOUS, positionMs)
        }
        is AudioCommand.SetRate -> {
            if (current.isMainPlayer()) analyticsEvents?.rateChanged(current.playbackRate, command.rate)
        }
        is AudioCommand.SetAmbient -> {
            reportAmbient(current, command.sound, isEnabled = command.enabled && command.sound != null)
        }
        AudioCommand.StopAllAmbient -> reportAmbient(current, sound = null, isEnabled = false)
        else -> Unit
    }
}

internal fun BayaanPlaybackController.reportAmbient(current: PlayerUiState, sound: AmbientSound?, isEnabled: Boolean) {
    if (current.ambient.isEnabled == isEnabled) return
    analyticsEvents?.ambientToggled((sound ?: current.ambient.sound)?.id ?: "unknown", isEnabled)
}

internal fun BayaanPlaybackController.reportSeek(current: PlayerUiState, fromMs: Long, toMs: Long) {
    // Screens resume a recitation with a load and a seek; the listener did not move the slider.
    if (isPrimaryTrackLoading) return
    val track = current.currentTrack ?: return
    if (!current.isMainPlayer() || track.uploadId != null) return
    track.surah?.let { analyticsEvents?.playbackSeeked(it, fromMs, toMs) }
}

internal suspend fun BayaanPlaybackController.startMushafPlayback(request: FfiMushafPlaybackRequest) {
    // What is playing stops at once: the new surah's timings can take a while to arrive.
    if (primaryEngine.wantsToPlay) primaryEngine.pause()
    lastMushafRequest = request
    _uiState.update { it.copy(mushafPlaybackError = null) }
    val transition = repository.mushafPlayerStart(request)
    applyUnifiedTransition(transition = transition, owned = true)
}
