package com.bayaan.nativeapp.media

import androidx.media3.exoplayer.ExoPlayer
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiMushafPlayerEffect
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackState
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.media.BayaanPlaybackController.Companion.DUCKED_PRIMARY_VOLUME
import com.bayaan.nativeapp.media.BayaanPlaybackController.Companion.PLAYBACK_FAILURE_DEBOUNCE_MS
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

internal suspend fun BayaanPlaybackController.applyUnifiedTransition(
    transition: FfiUnifiedAudioTransition,
    owned: Boolean,
    fromTrackEnded: Boolean = false,
    refreshQueue: Boolean = false,
    preserveAmbientSelectedSound: Boolean = false,
) {
    // 1. Monotonic transitionSeq deduplication (suppresses stale/echo transitions).
    //    Direct owned Rust tick transitions (e.g., `audio_repeat_studio_tick` -> Rust
    //    `sync_position_ms_at` -> `build_snapshot(effects, ...)`) emit non-empty effects
    //    without incrementing `transitionSeq` and do not broadcast an async event echo;
    //    execute non-empty owned tick effect batches while still deduplicating observer echoes.
    val seq = transition.transitionSeq
    if (seq > 0UL) {
        val isOwnedSameSeqEffectBatch =
            owned && transition.effects.isNotEmpty() && seq == lastExecutedTransitionSeq
        if (seq <= lastExecutedTransitionSeq && !isOwnedSameSeqEffectBatch) {
            return
        }
        if (seq > lastExecutedTransitionSeq) {
            lastExecutedTransitionSeq = seq
        }
    }

    // 2. Synchronously apply OS audio focus & advance AudioFocusCoordinator seq watermark
    //    BEFORE executing effects so async Rust observer echoes are deduplicated cleanly.
    if (owned) {
        isApplyingOwnTransition = true
        try {
            audioFocusCoordinator.applyOwnedTransition(transition)
        } finally {
            isApplyingOwnTransition = false
        }
    }
    // No other app gives the volume back once the focus was let go while it was lowered.
    if (isTransientlyDucked && !audioFocusCoordinator.hasAudioFocus.value) {
        isTransientlyDucked = false
        primaryEngine.setVolume(1.0f)
        ambientMixer.setFocusDucked(false)
    }

    val previous = _uiState.value
    val playback = transition.playbackState.toAppModel()
    val capabilities = transition.capabilities.toAppModel()
    val adhkarControls = transition.adhkarTrackControls?.let(AdhkarTrackControls::fromFfi)
    val rawLockScreen = transition.lockScreen?.toAppModel()
    // The track that the lock screen describes, with the names it was queued with.
    val describedTrack = playback.currentTrack
        ?: transition.mushafState
            .takeIf { it.active && transition.activeChannel == FfiAudioChannel.MUSHAF }
            ?.let { buildMushafSyntheticTrack(it, rawLockScreen) }
    playerText.loadReciters(listOfNotNull(describedTrack))
    val lockScreenMeta = rawLockScreen?.let {
        presentLockScreen(it, describedTrack, transition.adhkarSession)
    }

    val resolvedSource = playback.activeSource ?: channelToSource(transition.activeChannel)

    // Pre-scan batch for #503 paused cross-surah cue invariant — strictly scoped to Mushaf!
    // Never treat Coordinator(Pause(MAIN/ADHKAR)) from a Main/Adhkar -> Mushaf handover as a
    // Mushaf pause (R1-BLOCKER-1).
    val keepPausedInBatch = transition.mushafState.paused ||
        transition.effects.any { fx ->
            (fx is FfiUnifiedAudioEffect.MushafPlayer && fx.effect is FfiMushafPlayerEffect.PausePlayer) ||
                (fx is FfiUnifiedAudioEffect.PauseChannel && fx.channel == FfiAudioChannel.MUSHAF) ||
                (fx is FfiUnifiedAudioEffect.Coordinator &&
                    fx.effect is FfiAudioEffect.Pause &&
                    fx.effect.source.toAppModel() == AudioSourceKind.MUSHAF)
        }

    val isFocusDelayed = audioFocusCoordinator.isFocusDelayed.value
    val holdPlaybackForFocus = isPlaybackBlockedByFocus()

    var pausedPrimaryInBatch = false
    var loadedOrResumedPrimaryInBatch = false
    var soughtInBatch = false
    var sawLockScreenUpdateInBatch = false
    var emittedMushafError: String? = null
    var loadedCoordinatorTrack: AudioTrack? = null
    var stoppedPrimaryInBatch = false
    var deferredFocusPauseChannel: FfiAudioChannel? = null
    var deferredFocusAmbientStart: Pair<AmbientSound, Float>? = null
    var deferredFocusWordStop = false
    var goesOnAfterSurahEnd = false

    // 3. Execute EVERY FfiUnifiedAudioEffect imperatively against Android backends.
    for (effect in transition.effects) {
        when (effect) {
            is FfiUnifiedAudioEffect.ConfigureAudioSession -> {
                // Already applied synchronously by audioFocusCoordinator above.
            }

            is FfiUnifiedAudioEffect.StopRecitation -> {
                // Consumed by dormant A3 HifzRecitationController via AudioFocusCoordinator listener.
            }

            is FfiUnifiedAudioEffect.PauseChannel -> {
                when (effect.channel) {
                    FfiAudioChannel.WORD -> wordBackend.stop()
                    FfiAudioChannel.MAIN,
                    FfiAudioChannel.MUSHAF,
                    FfiAudioChannel.ADHKAR,
                    -> {
                        if (pendingPreBindPrimaryState?.channel == effect.channel) {
                            pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(autoPlay = false)
                        }
                        // Single shared ExoPlayer ownership guard: pause only if the target
                        // channel owns (or previously owned) the shared player and no incoming
                        // channel has already taken over in this handover batch.
                        val pauseChannelOwnsSharedPlayer =
                            effect.channel == transition.activeChannel ||
                                transition.activeChannel == FfiAudioChannel.IDLE ||
                                transition.activeChannel == FfiAudioChannel.WORD ||
                                transition.activeChannel == FfiAudioChannel.MIC_ACTIVE ||
                                (effect.channel == previous.activeChannel && !loadedOrResumedPrimaryInBatch)
                        if (!pausedPrimaryInBatch && pauseChannelOwnsSharedPlayer) {
                            primaryEngine.pause()
                            pausedPrimaryInBatch = true
                        }
                    }
                    FfiAudioChannel.MIC_ACTIVE,
                    FfiAudioChannel.IDLE,
                    -> Unit
                }
            }

            is FfiUnifiedAudioEffect.Coordinator -> {
                when (val ce = effect.effect) {
                    is FfiAudioEffect.LoadAndPlay -> {
                        val effectSource = ce.source.toAppModel()
                        if (resolvedSource == null || effectSource == resolvedSource) {
                            val appTrack = ce.track.toAppModel()
                            val playable = trackForLoad(appTrack)
                            val effectiveAutoPlay = !holdPlaybackForFocus
                            loadedCoordinatorTrack = appTrack
                            loadedPrimaryTrackId = appTrack.id
                            loadedPrimarySource = effectSource
                            if (effectSource == AudioSourceKind.MAIN) unheardTrackId = null
                            if (effectiveAutoPlay) {
                                loadedOrResumedPrimaryInBatch = true
                            } else {
                                deferredFocusPauseChannel = transition.activeChannel
                            }
                            recordPendingPreBindIfDetached(
                                track = playable,
                                source = effectSource,
                                channel = transition.activeChannel,
                                startPositionMs = ce.startPositionMs.toLong(),
                                playbackRate = ce.playbackRate,
                                autoPlay = effectiveAutoPlay,
                            )
                            loadOnPrimaryEngine(
                                track = playable,
                                startPositionMs = ce.startPositionMs.toLong(),
                                autoPlay = effectiveAutoPlay,
                                playbackRate = ce.playbackRate,
                            )
                            primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                            recordListeningHistoryForTrack(
                                track = appTrack,
                                startPositionMs = ce.startPositionMs.toLong(),
                                incrementPlays = effectiveAutoPlay,
                            )
                            loadTimestampsForTrack(appTrack)
                        }
                    }

                    is FfiAudioEffect.LoadPaused -> {
                        val effectSource = ce.source.toAppModel()
                        if (effectSource == AudioSourceKind.MAIN && !isRestoringSession) {
                            unheardTrackId = ce.track.id.takeIf { ce.startPositionMs == 0uL }
                        }
                        // Single shared ExoPlayer channel ownership guard (R1-BLOCKER-3):
                        // never overwrite/stop an actively playing foreground channel when a
                        // paused background cue arrives for a different channel.
                        if (resolvedSource == null || effectSource == resolvedSource) {
                            val appTrack = ce.track.toAppModel()
                            loadedCoordinatorTrack = appTrack
                            if (isRestoringSession) {
                                restoredTrackAwaitsLoad = true
                                // The player shows its verses before it plays, and a car only resumes it.
                                loadTimestampsForTrack(appTrack)
                                continue
                            }
                            val playable = trackForLoad(appTrack)
                            loadedPrimaryTrackId = appTrack.id
                            loadedPrimarySource = effectSource
                            recordPendingPreBindIfDetached(
                                track = playable,
                                source = effectSource,
                                channel = transition.activeChannel,
                                startPositionMs = ce.startPositionMs.toLong(),
                                playbackRate = ce.playbackRate,
                                autoPlay = false,
                            )
                            loadOnPrimaryEngine(
                                track = playable,
                                startPositionMs = ce.startPositionMs.toLong(),
                                autoPlay = false,
                                playbackRate = ce.playbackRate,
                            )
                            if (unheardTrackId != appTrack.id) {
                                recordListeningHistoryForTrack(
                                    track = appTrack,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    incrementPlays = false,
                                )
                            }
                            loadTimestampsForTrack(appTrack)
                        }
                    }

                    is FfiAudioEffect.Pause -> {
                        val effectSource = ce.source.toAppModel()
                        val ownsSharedPlayer = resolvedSource == null ||
                            effectSource == resolvedSource ||
                            (effectSource == previous.activeSource && !loadedOrResumedPrimaryInBatch)
                        if (ownsSharedPlayer) {
                            if (pendingPreBindPrimaryState?.source == effectSource) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(autoPlay = false)
                            }
                            if (!pausedPrimaryInBatch) {
                                primaryEngine.pause()
                                pausedPrimaryInBatch = true
                            }
                            persistListeningPositionIfEligible(force = true)
                        }
                    }

                    is FfiAudioEffect.Resume -> {
                        val effectSource = ce.source.toAppModel()
                        if (resolvedSource == null || effectSource == resolvedSource) {
                            val effectiveAutoPlay = !holdPlaybackForFocus
                            if (effectiveAutoPlay) {
                                loadedOrResumedPrimaryInBatch = true
                            } else {
                                deferredFocusPauseChannel = transition.activeChannel
                            }
                            val targetTrack = playback.currentTrack
                            if (effectiveAutoPlay && targetTrack != null && targetTrack.id == unheardTrackId) {
                                // Heard for the first time now, so the listen begins here.
                                unheardTrackId = null
                                recordListeningHistoryForTrack(targetTrack, playback.positionMs, incrementPlays = true)
                            }
                            if (targetTrack != null &&
                                (loadedPrimaryTrackId != targetTrack.id ||
                                    loadedPrimarySource != effectSource ||
                                    primaryEngine === NoOpPrimaryPlaybackEngine)
                            ) {
                                // Single shared ExoPlayer reload: another channel previously
                                // owned or stopped ExoPlayer (e.g., after Mushaf handover,
                                // deferred paused cue, or service detach), so reload this
                                // channel's exact track at its saved Rust position and rate.
                                val playable = trackForLoad(targetTrack)
                                loadedCoordinatorTrack = targetTrack
                                loadedPrimaryTrackId = targetTrack.id
                                loadedPrimarySource = effectSource
                                recordPendingPreBindIfDetached(
                                    track = playable,
                                    source = effectSource,
                                    channel = transition.activeChannel,
                                    startPositionMs = playback.positionMs,
                                    playbackRate = playback.playbackRate,
                                    autoPlay = effectiveAutoPlay,
                                )
                                loadOnPrimaryEngine(
                                    track = playable,
                                    startPositionMs = playback.positionMs,
                                    autoPlay = effectiveAutoPlay,
                                    playbackRate = playback.playbackRate,
                                )
                                primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                                // The same listen goes on: its history entry keeps its place and play count.
                                loadTimestampsForTrack(targetTrack)
                            } else if (effectiveAutoPlay) {
                                primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                                primaryEngine.resume()
                            }
                        }
                    }

                    is FfiAudioEffect.SeekToMs -> {
                        val effectSource = ce.source.toAppModel()
                        if (resolvedSource == null || effectSource == resolvedSource) {
                            soughtInBatch = true
                            if (pendingPreBindPrimaryState?.source == effectSource) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(
                                    startPositionMs = ce.positionMs.toLong().coerceAtLeast(0L),
                                )
                            }
                            if (!restoredTrackAwaitsLoad) primaryEngine.seekTo(ce.positionMs.toLong())
                        }
                    }

                    is FfiAudioEffect.Stop -> {
                        val effectSource = ce.source.toAppModel()
                        // Channel-scoped Stop guard (R1-BLOCKER-3): never let a background
                        // channel Stop silence an active foreground channel, while still
                        // stopping a failing outgoing channel (e.g., Mushaf load failure
                        // restoring paused Main).
                        val ownsSharedPlayer = resolvedSource == null ||
                            effectSource == resolvedSource ||
                            (effectSource == previous.activeSource && !loadedOrResumedPrimaryInBatch)
                        if (ownsSharedPlayer) {
                            if (pendingPreBindPrimaryState?.source == effectSource) {
                                pendingPreBindPrimaryState = null
                            }
                            stopPrimaryEngine()
                            stoppedPrimaryInBatch = true
                            loadedPrimaryTrackId = null
                            loadedPrimarySource = null
                            pausedPrimaryInBatch = true
                            persistListeningPositionIfEligible(force = true)
                        }
                    }

                    is FfiAudioEffect.SetPlaybackRate -> {
                        val effectSource = ce.source.toAppModel()
                        if (resolvedSource == null || effectSource == resolvedSource) {
                            if (pendingPreBindPrimaryState?.source == effectSource) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(playbackRate = ce.rate)
                            }
                            primaryEngine.setPlaybackRate(ce.rate)
                        }
                    }

                    is FfiAudioEffect.SetAmbientVolume -> {
                        ambientMixer.setVolume(ce.volume)
                    }

                    is FfiAudioEffect.UpdateLockScreen -> {
                        sawLockScreenUpdateInBatch = true
                        lockScreenSink.updateLockScreen(
                            metadata = presentLockScreen(
                                metadata = ce.metadata.toAppModel(),
                                track = describedTrack,
                                adhkar = transition.adhkarSession,
                            ),
                            capabilities = ce.capabilities.toAppModel(),
                            channel = transition.activeChannel,
                            adhkarTrackControls = adhkarControls,
                            carMode = transition.carMode,
                        )
                    }

                    FfiAudioEffect.ClearLockScreen -> {
                        sawLockScreenUpdateInBatch = true
                        lockScreenSink.clearLockScreen()
                    }
                }
            }

            is FfiUnifiedAudioEffect.MushafPlayer -> {
                when (val me = effect.effect) {
                    is FfiMushafPlayerEffect.LoadSurahAudio -> {
                        val ownsPlayer = transition.activeChannel == FfiAudioChannel.MUSHAF
                        val surah = me.surah.toInt()
                        val ayah = me.ayah.toInt()
                        val wantsAutoPlay = me.autoPlay && !keepPausedInBatch
                        val effectiveAutoPlay = wantsAutoPlay && !holdPlaybackForFocus
                        val resolvedReciterId = me.reciterId?.takeIf { it.isNotBlank() }
                            ?: transition.mushafState.reciterId?.takeIf { it.isNotBlank() }
                        // A file downloaded before a recording was replaced (`?v=`) may hold the old one,
                        // which the verse timings do not fit, so those are streamed.
                        val localPath = if (resolvedReciterId != null && !BayaanAudioUrlResolver.hasCacheBustingQuery(me.url)) {
                            runSuspendCatching {
                                repository.resolveLocalSurahPath(
                                    reciterId = resolvedReciterId,
                                    rewayatId = transition.mushafState.rewayatId,
                                    surahId = surah,
                                )
                            }.getOrNull()
                        } else {
                            null
                        }
                        val mushafTrack = AudioTrack(
                            id = "mushaf:${transition.mushafState.rewayatId}:$surah",
                            source = AudioSourceKind.MUSHAF,
                            title = rawLockScreen?.title?.takeIf { ownsPlayer } ?: "Surah $surah",
                            subtitle = lastLoadedMushafRewayahLabel ?: "",
                            artist = me.reciterName,
                            url = me.url,
                            localPath = localPath,
                            artworkUrl = rawLockScreen?.artworkUrl?.takeIf { ownsPlayer },
                            surah = surah,
                            ayah = ayah,
                            reciterId = resolvedReciterId,
                            rewayahId = transition.mushafState.rewayatId,
                        )
                        lastLoadedMushafUrl = me.url
                        lastLoadedMushafSurah = surah
                        lastLoadedMushafRewayatId = transition.mushafState.rewayatId
                        lastLoadedMushafTrack = mushafTrack
                        // Another channel plays: resuming the Mushaf loads this track.
                        if (!ownsPlayer) continue
                        loadedPrimaryTrackId = mushafTrack.id
                        loadedPrimarySource = AudioSourceKind.MUSHAF
                        if (effectiveAutoPlay) {
                            loadedOrResumedPrimaryInBatch = true
                        } else if (wantsAutoPlay && holdPlaybackForFocus) {
                            deferredFocusPauseChannel = FfiAudioChannel.MUSHAF
                        }
                        recordPendingPreBindIfDetached(
                            track = mushafTrack,
                            source = AudioSourceKind.MUSHAF,
                            channel = FfiAudioChannel.MUSHAF,
                            startPositionMs = me.seekMs.toLong(),
                            playbackRate = me.rate,
                            autoPlay = effectiveAutoPlay,
                        )
                        loadOnPrimaryEngine(
                            track = mushafTrack,
                            startPositionMs = me.seekMs.toLong(),
                            autoPlay = effectiveAutoPlay,
                            playbackRate = me.rate,
                        )
                        primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                    }

                    is FfiMushafPlayerEffect.SeekToMs -> {
                        soughtInBatch = true
                        if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                            pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(
                                startPositionMs = me.positionMs.toLong().coerceAtLeast(0L),
                            )
                        }
                        primaryEngine.seekTo(me.positionMs.toLong())
                    }

                    is FfiMushafPlayerEffect.SetRate -> {
                        if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                            pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(playbackRate = me.rate)
                        }
                        if (transition.activeChannel == FfiAudioChannel.MUSHAF) {
                            primaryEngine.setPlaybackRate(me.rate)
                        }
                    }

                    FfiMushafPlayerEffect.PausePlayer -> {
                        val ownsSharedPlayer = transition.activeChannel == FfiAudioChannel.MUSHAF ||
                            (previous.activeChannel == FfiAudioChannel.MUSHAF && !loadedOrResumedPrimaryInBatch)
                        if (ownsSharedPlayer) {
                            if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(autoPlay = false)
                            }
                            if (!pausedPrimaryInBatch) {
                                primaryEngine.pause()
                                pausedPrimaryInBatch = true
                            }
                        }
                    }

                    FfiMushafPlayerEffect.ResumePlayer -> {
                        // Still loading: the player holds something older, and the surah starts
                        // by itself once its timings arrive.
                        if (!transition.mushafState.hasTimestamps) continue
                        val effectiveAutoPlay = !holdPlaybackForFocus
                        if (effectiveAutoPlay) {
                            loadedOrResumedPrimaryInBatch = true
                        } else {
                            deferredFocusPauseChannel = FfiAudioChannel.MUSHAF
                        }
                        val expectedTrack = lastLoadedMushafTrack
                        if (expectedTrack != null &&
                            (loadedPrimarySource != AudioSourceKind.MUSHAF ||
                                loadedPrimaryTrackId != expectedTrack.id ||
                                primaryEngine === NoOpPrimaryPlaybackEngine)
                        ) {
                            loadedPrimaryTrackId = expectedTrack.id
                            loadedPrimarySource = AudioSourceKind.MUSHAF
                            recordPendingPreBindIfDetached(
                                track = expectedTrack,
                                source = AudioSourceKind.MUSHAF,
                                channel = FfiAudioChannel.MUSHAF,
                                startPositionMs = transition.mushafState.positionMs.toLong(),
                                playbackRate = transition.mushafState.rate,
                                autoPlay = effectiveAutoPlay,
                            )
                            loadOnPrimaryEngine(
                                track = expectedTrack,
                                startPositionMs = transition.mushafState.positionMs.toLong(),
                                autoPlay = effectiveAutoPlay,
                                playbackRate = transition.mushafState.rate,
                            )
                            primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                        } else if (effectiveAutoPlay && primaryEngine.hasEnded && transition.mushafState.goesOnAfterSurah()) {
                            // The "End of surah" timer paused at the end: what follows plays now.
                            goesOnAfterSurahEnd = true
                        } else if (effectiveAutoPlay) {
                            primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                            primaryEngine.resume()
                        }
                    }

                    FfiMushafPlayerEffect.StopPlayer -> {
                        val ownsSharedPlayer = transition.activeChannel == FfiAudioChannel.MUSHAF ||
                            transition.activeChannel == FfiAudioChannel.IDLE ||
                            (previous.activeChannel == FfiAudioChannel.MUSHAF && !loadedOrResumedPrimaryInBatch)
                        if (ownsSharedPlayer) {
                            if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                                pendingPreBindPrimaryState = null
                            }
                            stopPrimaryEngine()
                            stoppedPrimaryInBatch = true
                            loadedPrimaryTrackId = null
                            loadedPrimarySource = null
                            pausedPrimaryInBatch = true
                        }
                    }

                    is FfiMushafPlayerEffect.FetchTimestamps -> {
                        mushafTimestampsFetchJob?.cancel()
                        mushafTimestampsFetchJob = scope.launch {
                            fetchAndProvideMushafTimestamps(
                                rewayatId = me.rewayatId,
                                surah = me.surah.toInt(),
                                cdnUrl = me.cdnUrl,
                                reciterId = transition.mushafState.reciterId,
                            )
                        }
                    }

                    is FfiMushafPlayerEffect.FetchTimingVoteSamples -> {
                        scope.launch {
                            fetchTimingVoteSamplesWithBackgroundCompletion(
                                rewayatId = me.rewayatId,
                                reciterRewayahName = lastLoadedMushafReciterRewayahName,
                                sampleSurahs = me.surahs.map { it.toInt() },
                                cdnUrls = me.cdnUrls,
                                forMushaf = true,
                            )
                        }
                    }

                    is FfiMushafPlayerEffect.EmitError -> {
                        emittedMushafError = me.message
                    }

                    is FfiMushafPlayerEffect.EmitState,
                    is FfiMushafPlayerEffect.EmitAyah,
                    is FfiMushafPlayerEffect.EmitBasmalaIntro,
                    -> Unit
                }
            }

            is FfiUnifiedAudioEffect.PlayWord -> {
                if (holdPlaybackForFocus) {
                    deferredFocusWordStop = true
                } else {
                    val resolvedWordUrl = urlResolver.resolveRawUrl(effect.url)
                    wordPlayCount += 1L
                    wordBackend.play(resolvedWordUrl)
                }
            }

            FfiUnifiedAudioEffect.StopWord -> {
                wordBackend.stop()
            }

            is FfiUnifiedAudioEffect.SetAmbientTrack -> {
                if (holdPlaybackForFocus && effect.enabled) {
                    deferredFocusAmbientStart = AmbientSound.fromFfi(effect.soundId) to
                        effect.volume.coerceIn(0f, 1f)
                }
            }

            FfiUnifiedAudioEffect.PauseAllAmbient,
            FfiUnifiedAudioEffect.StopAllAmbient,
            -> {
                // Handled atomically in step 5 via ambientMixer.applyUnifiedTransition(transition).
            }
        }
    }

    if (stoppedPrimaryInBatch && loadedPrimaryTrackId == null) {
        reloadPausedTrack(playback, channel = transition.activeChannel)
    }

    // 4. Sync lock-screen channel / Adhkar Play-All vs single-dhikr / carMode context in place
    //    whenever Rust updated channel/controls without emitting an explicit UpdateLockScreen.
    if (!sawLockScreenUpdateInBatch) {
        if (lockScreenMeta != null) {
            val metadataOrCapsChanged = lockScreenMeta != previous.lockScreen ||
                capabilities != previous.capabilities
            if (metadataOrCapsChanged) {
                lockScreenSink.updateLockScreen(
                    metadata = lockScreenMeta,
                    capabilities = capabilities,
                    channel = transition.activeChannel,
                    adhkarTrackControls = adhkarControls,
                    carMode = transition.carMode,
                )
            } else {
                lockScreenSink.updateLockScreenContext(
                    channel = transition.activeChannel,
                    adhkarTrackControls = adhkarControls,
                    carMode = transition.carMode,
                )
            }
        } else if (transition.activeChannel == FfiAudioChannel.IDLE && previous.lockScreen != null) {
            lockScreenSink.clearLockScreen()
        }
    }

    // 5. Execute ambient transitions + pauseWithMain synchronization.
    val sawExplicitAmbientEffect = ambientMixer.applyUnifiedTransition(
        transition = transition,
        preserveSelectedSoundOnStop = preserveAmbientSelectedSound,
        holdHardwareForFocus = holdPlaybackForFocus,
    )
    val effectiveStatus = playback.status
    // The ambient sound belongs to the Quran: a dhikr is heard alone, and the sound returns after it.
    val isQuranChannel = transition.activeChannel != FfiAudioChannel.ADHKAR
    val isPrimaryActivelyPlaying = !holdPlaybackForFocus && (
        effectiveStatus == PlaybackStatus.PLAYING ||
            effectiveStatus == PlaybackStatus.BUFFERING ||
            effectiveStatus == PlaybackStatus.LOADING ||
            (transition.activeChannel == FfiAudioChannel.MUSHAF &&
                transition.mushafState.active &&
                !transition.mushafState.paused)
        )
    val primaryDidEnd = effectiveStatus == PlaybackStatus.ENDED
    // As in RN, a surah that is still loading changes nothing: a sound that plays carries on through
    // a change of surah, and one that waits stays silent until the recitation is heard. The player
    // reports buffering during a load too, so that status counts as loading until the track is ready.
    val isSurahLoading = !holdPlaybackForFocus &&
        transition.activeChannel == FfiAudioChannel.MAIN &&
        (effectiveStatus == PlaybackStatus.LOADING ||
            (effectiveStatus == PlaybackStatus.BUFFERING && isPrimaryTrackLoading))
    if (!sawExplicitAmbientEffect && !isSurahLoading) {
        ambientMixer.syncWithPrimaryPlayback(
            isPrimaryPlaying = isPrimaryActivelyPlaying && isQuranChannel,
            primaryDidEnd = primaryDidEnd && isQuranChannel,
        )
    }

    // 6. Queue-end pause-before-seek invariant: when track ended naturally and Rust stopped
    //    at queue end (ENDED with no LoadAndPlay/Resume/SeekToMs), pause BEFORE seeking to 0 ms
    //    so ExoPlayer never restarts the ended track and never overwrites ENDED with PAUSED.
    if (fromTrackEnded &&
        effectiveStatus == PlaybackStatus.ENDED &&
        !loadedOrResumedPrimaryInBatch &&
        !soughtInBatch
    ) {
        primaryEngine.pauseAndResetToStart()
    }

    // 7. Refresh Rust queue snapshot when queue-mutating transitions or source switches occur.
    val shouldSyncQueue = refreshQueue ||
        resolvedSource != previous.activeSource ||
        (resolvedSource != null && playback.queueLen != previous.queue.size)
    val isMushafSession = transition.activeChannel == FfiAudioChannel.MUSHAF && transition.mushafState.active
    val hasNoQueue = resolvedSource == null || isMushafSession
    val updatedQueue = if (shouldSyncQueue && resolvedSource != null && !isMushafSession) {
        runSuspendCatching {
            repository.audioQueueSnapshot(resolvedSource)
        }.getOrNull()
    } else {
        null
    }
    val newQueue: List<AudioTrack>? = when {
        hasNoQueue -> emptyList()
        updatedQueue != null -> updatedQueue.tracks.map { it.toAppModel() }
        else -> null
    }
    if (newQueue != null) {
        queueAsQueued = newQueue
        playerText.loadReciters(newQueue)
    }
    val queueTracks = newQueue?.map(playerText::localize) ?: previous.queue
    val isShuffled = !hasNoQueue && (updatedQueue?.shuffled ?: previous.isShuffled)

    // 8. Synthesize AudioTrack when Mushaf owns playback (Rust playbackState.currentTrack is null for Mushaf).
    val effectiveTrack: AudioTrack? = when {
        playback.currentTrack != null -> playback.currentTrack
        loadedCoordinatorTrack != null -> loadedCoordinatorTrack
        transition.activeChannel == FfiAudioChannel.MUSHAF && transition.mushafState.active -> {
            buildMushafSyntheticTrack(transition.mushafState, rawLockScreen)
        }
        else -> null
    }
    val shownTrack = effectiveTrack?.let(playerText::localize)
    trackAsQueued = effectiveTrack
    lockScreenAsQueued = rawLockScreen

    // A word clip and the microphone only set the recitation aside: it goes on with a resume, which
    // loads no timings, so what is known about its verses stays.
    val recitationBefore = recitationChannel
    if (transition.activeChannel != FfiAudioChannel.WORD && transition.activeChannel != FfiAudioChannel.MIC_ACTIVE) {
        recitationChannel = transition.activeChannel
    }
    val trackOrChannelChanged = effectiveTrack?.id != previous.currentTrack?.id ||
        recitationChannel != recitationBefore

    if (trackOrChannelChanged) {
        currentSurahMapping = null
        activeReciterRewayahName = null
    }

    // 9. Resolve duration, position, verse key, numbering mode, and notices.
    val effectiveDuration = playback.durationMs.takeIf { it > 0L }
        ?: effectiveTrack?.durationMs?.takeIf { it > 0L }
        ?: primaryEngine.durationMs.takeIf { it > 0L }
        ?: if (trackOrChannelChanged) 0L else previous.durationMs

    val effectivePosition = when {
        resolvedSource == null || transition.activeChannel == FfiAudioChannel.IDLE -> 0L
        effectiveStatus == PlaybackStatus.ENDED && fromTrackEnded -> 0L
        soughtInBatch -> playback.positionMs
        trackOrChannelChanged -> playback.positionMs
        else -> playback.positionMs.takeIf { it > 0L }
            ?: primaryEngine.currentPositionMs.takeIf { it > 0L }
            ?: previous.positionMs
    }

    val mushafSnapshot = transition.mushafState.takeIf { it.active }
    val resolvedVerseKey = resolveVerseKey(
        channel = transition.activeChannel,
        mushafState = mushafSnapshot,
        track = effectiveTrack,
        trackOrChannelChanged = trackOrChannelChanged,
        previous = previous.activeVerseKey,
    )

    val resolvedBasmalaIntro = when {
        transition.activeChannel == FfiAudioChannel.MUSHAF && mushafSnapshot != null -> {
            mushafSnapshot.inBasmalaIntro
        }
        trackOrChannelChanged -> false
        else -> previous.isInBasmalaIntro
    }

    val resolvedNumberingMode = when {
        transition.activeChannel == FfiAudioChannel.MUSHAF && mushafSnapshot != null -> {
            mushafSnapshot.numberingMode
        }
        trackOrChannelChanged -> FfiTimingNumberingMode.HAFS
        else -> previous.timingNumberingMode
    }

    val resolvedFollowAlongAvailable = when {
        transition.activeChannel == FfiAudioChannel.MUSHAF && mushafSnapshot != null -> {
            mushafSnapshot.hasTimestamps && mushafSnapshot.numberingMode != FfiTimingNumberingMode.DISABLED
        }
        trackOrChannelChanged -> false
        else -> previous.isFollowAlongAvailable
    }

    // Process Rust notices with exact 4,000 ms PlaybackFailureNotice debounce.
    val nowMs = clockMs()
    var nextActiveNotice = previous.activeNotice
    var nextFailureNotice = previous.playbackFailureNotice
    var nextFailureCount = previous.playbackFailureCount
    val hasPlaybackFailure = transition.notices.any { it.kind == FfiAudioNoticeKind.PLAYBACK_FAILURE }
    if (hasPlaybackFailure || emittedMushafError != null) dismissedErrorMessage = null
    // A restore is not something the user started, so it stays silent.
    val notices = if (isRestoringSession) emptyList() else transition.notices
    for (ffiNotice in notices) {
        if (ffiNotice.kind == FfiAudioNoticeKind.PLAYBACK_FAILURE) {
            if (nowMs - lastPlaybackFailureNoticeMs >= PLAYBACK_FAILURE_DEBOUNCE_MS) {
                lastPlaybackFailureNoticeMs = nowMs
                nextFailureNotice = playerText.notice(AudioNotice.fromFfi(ffiNotice, emittedAtMs = nowMs))
                nextFailureCount += 1
            }
        } else {
            nextActiveNotice = playerText.notice(
                notice = AudioNotice.fromFfi(ffiNotice, emittedAtMs = nowMs),
                fromBeginning = transition.mushafState.ignoredStartVerseKey != null,
            )
        }
    }

    // Map Rust SleepTimerState cleanly (zero Kotlin countdown logic).
    val nextSleepTimer = mapSleepTimerState(
        ffi = transition.sleepTimer,
        selectedOptionKey = runSuspendCatching { repository.audioSelectedSleepTimerOption() }.getOrNull(),
    )

    // Sync Repeat Studio snapshot whenever active or recently stopped.
    val nextRepeatStudio = if (previous.repeatStudio.isActive || playback.repeatMode == RepeatMode.AYAH_RANGE) {
        runSuspendCatching { RepeatStudioUiState.fromFfi(repository.audioRepeatStudioSnapshot()) }
            .getOrDefault(previous.repeatStudio)
    } else {
        previous.repeatStudio
    }

    val nextMini = buildMiniPlayerState(
        source = resolvedSource,
        status = effectiveStatus,
        track = shownTrack,
        lockScreen = lockScreenMeta,
        positionMs = effectivePosition,
        durationMs = effectiveDuration,
        capabilities = capabilities,
        activeVerseKey = resolvedVerseKey,
    )

    val recitedRewayah = effectiveTrack
        ?.takeIf { transition.activeChannel == FfiAudioChannel.MAIN }
        ?.let { previous.recitedRewayah.takeUnless { trackOrChannelChanged } ?: streamRewayah(it) }

    // Read again: the ambient sound, word timings and notices can change during the reads above.
    val latest = _uiState.value
    val nextUiState = latest.copy(
        activeSource = resolvedSource,
        status = effectiveStatus,
        currentTrack = shownTrack,
        queue = queueTracks,
        queueIndex = playback.queueIndex,
        positionMs = effectivePosition,
        durationMs = effectiveDuration,
        playbackRate = playback.playbackRate,
        repeatMode = playback.repeatMode,
        capabilities = capabilities,
        lockScreen = lockScreenMeta,
        activeVerseKey = resolvedVerseKey,
        activeWordPosition = if (trackOrChannelChanged) null else latest.activeWordPosition,
        ambient = ambientMixer.state.value,
        sleepTimer = nextSleepTimer,
        miniPlayer = nextMini,
        errorMessage = (playback.errorMessage ?: emittedMushafError).takeIf { it != dismissedErrorMessage },
        transitionSeq = seq.toLong().takeIf { it > 0L } ?: previous.transitionSeq,
        activeChannel = transition.activeChannel,
        isShuffled = isShuffled,
        isInBasmalaIntro = resolvedBasmalaIntro,
        isFollowAlongAvailable = resolvedFollowAlongAvailable,
        timingNumberingMode = resolvedNumberingMode,
        activeMappedAyah = if (trackOrChannelChanged) null else latest.activeMappedAyah,
        recitedAyah = if (trackOrChannelChanged) null else latest.recitedAyah,
        recitedRewayah = recitedRewayah,
        mushafState = mushafSnapshot,
        adhkarSession = transition.adhkarSession,
        adhkarTrackControls = adhkarControls,
        wordState = transition.wordState,
        wordClip = shownWordClip(transition, latest.wordClip),
        timingLoadStatus = shownTimingStatus(effectiveTrack, transition.activeChannel),
        verseTimingStatus = verseTimingStatus(effectiveTrack, transition.activeChannel),
        repeatStudio = nextRepeatStudio,
        carMode = transition.carMode,
        micActive = transition.micActive,
        activeNotice = nextActiveNotice,
        playbackFailureNotice = nextFailureNotice,
        playbackFailureCount = nextFailureCount,
        mushafPlaybackError = when {
            emittedMushafError == null -> latest.mushafPlaybackError
            // Rust refuses repeats on a surah whose verses cannot be told apart.
            transition.mushafState.verseRepeatCount != 1u || transition.mushafState.rangeRepeatCount != 1u ->
                MushafPlaybackError.VERSE_TIMING_UNAVAILABLE
            else -> MushafPlaybackError.AUDIO_LOAD_FAILED
        },
    )

    publishState(nextUiState)
    saveMainSession(nextUiState)
    loadRestoredTrackForCar()

    // 10. Manage 20 Hz position polling and 1 Hz Rust sleep-timer ticker lifecycle.
    val hasDeferredFocusPause = deferredFocusPauseChannel != null || deferredFocusWordStop
    if (!hasDeferredFocusPause && shouldPollPosition(effectiveStatus, transition.activeChannel)) {
        startPositionSync()
    } else {
        stopPositionSync()
    }

    if (transition.sleepTimer?.mode is FfiSleepTimerMode.Minutes) {
        startSleepTimerTicker()
    } else {
        stopSleepTimerTicker()
    }

    // 11. Delayed / denied OS audio focus enforcement (R2-MINOR-3):
    //     Hold ExoPlayer paused while synchronizing Rust to PAUSED (keeping the OS delayed
    //     AudioFocusRequest registered) and arm auto-resume on AUDIOFOCUS_GAIN ONLY when
    //     focus is delayed (never on hard denial).
    if (deferredFocusPauseChannel != null) {
        if (isFocusDelayed) {
            resumeChannelAfterTransientLoss = deferredFocusPauseChannel
        }
        val pauseTransition = when (deferredFocusPauseChannel) {
            FfiAudioChannel.MUSHAF -> if (transition.mushafState.active) {
                repository.mushafPlayerPause()
            } else {
                repository.audioUnifiedDispatch(AudioCommand.Pause)
            }
            FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> repository.audioUnifiedDispatch(AudioCommand.Pause)
            else -> null
        }
        if (pauseTransition != null) {
            applyUnifiedTransition(transition = pauseTransition, owned = true)
        }
    }

    if (deferredFocusWordStop) {
        val stopWordTransition = repository.audioStopWord()
        applyUnifiedTransition(transition = stopWordTransition, owned = true)
    }

    if (deferredFocusAmbientStart != null) {
        if (isFocusDelayed) {
            resumeAmbientAfterTransientLoss = deferredFocusAmbientStart
        } else {
            val stopAmbientTransition = repository.audioStopAllAmbient()
            applyUnifiedTransition(
                transition = stopAmbientTransition,
                owned = true,
                preserveAmbientSelectedSound = true,
            )
        }
    }

    if (goesOnAfterSurahEnd) goOnAfterSurahEnd(transition.sleepTimer?.mode)
}

/** Whether anything is left to recite after this surah: the next one, or another pass of the range. */
private fun FfiMushafPlaybackSnapshot.goesOnAfterSurah(): Boolean {
    val lastSurah = rangeEndSurah ?: 114u
    val repeatsVerse = verseRepeatCount == 0u || versePlayCount < verseRepeatCount
    val repeatsRange = rangeEndSurah != null && (rangeRepeatCount == 0u || rangePlayCount < rangeRepeatCount)
    return currentSurah < lastSurah || repeatsVerse || repeatsRange
}

/** Goes on after a surah whose end was reported already. A timer set since then counts for the next surah. */
private suspend fun BayaanPlaybackController.goOnAfterSurahEnd(timer: FfiSleepTimerMode?) {
    val isTimedAgain = timer is FfiSleepTimerMode.EndOfSurah
    if (isTimedAgain) repository.audioSetSleepTimer(null)
    handleTrackEnded()
    if (isTimedAgain) {
        applyUnifiedTransition(transition = repository.audioSetSleepTimer(FfiSleepTimerMode.EndOfSurah), owned = true)
    }
}

/**
 * Another channel stopped the shared player and left it empty, while [playback] is a track that was
 * paused before. The media session shows only what the player holds, so without the track the
 * notification and the lock screen could not resume it.
 */
private suspend fun BayaanPlaybackController.reloadPausedTrack(
    playback: PlaybackState,
    channel: FfiAudioChannel,
) {
    if (channel != FfiAudioChannel.MAIN && channel != FfiAudioChannel.ADHKAR) return
    if (playback.status != PlaybackStatus.PAUSED || isRestoringSession) return
    if (primaryEngine === NoOpPrimaryPlaybackEngine) return
    val track = playback.currentTrack ?: return
    val playable = trackForLoad(track)
    loadedPrimaryTrackId = track.id
    loadedPrimarySource = channelToSource(channel)
    loadOnPrimaryEngine(
        track = playable,
        startPositionMs = playback.positionMs,
        autoPlay = false,
        playbackRate = playback.playbackRate,
    )
    silentPrimaryLoad = primaryLoadCount
    primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
    // The same listen goes on: its history entry keeps its place and play count.
    loadTimestampsForTrack(track)
}
