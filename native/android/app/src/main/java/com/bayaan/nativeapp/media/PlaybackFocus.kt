package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.media.BayaanPlaybackController.Companion.DUCKED_PRIMARY_VOLUME

internal suspend fun BayaanPlaybackController.handleAudioFocusEvent(event: AudioFocusEvent) {
    // The time a sleeping phone skipped counts before the recitation can return by itself.
    if (event == AudioFocusEvent.FocusGained && sleepTimerTickerJob?.isActive == true) countDownSleepTimer()
    val current = _uiState.value
    when (event) {
        AudioFocusEvent.BecomingNoisy -> {
            handleBecomingNoisyLocked()
        }

        AudioFocusEvent.FocusLostTransientCanDuck -> {
            isTransientlyDucked = true
            primaryEngine.setVolume(DUCKED_PRIMARY_VOLUME)
            ambientMixer.setFocusDucked(true)
        }

        AudioFocusEvent.FocusLostTransient -> {
            isTransientlyDucked = false
            primaryEngine.setVolume(1.0f)
            ambientMixer.setFocusDucked(false)

            when (current.activeChannel) {
                FfiAudioChannel.MUSHAF, FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> {
                    if (pausePrimaryForFocusLoss(current)) {
                        resumeChannelAfterTransientLoss = current.activeChannel
                    }
                }
                FfiAudioChannel.WORD -> {
                    val transition = repository.audioStopWord()
                    applyUnifiedTransition(transition = transition, owned = true)
                }
                FfiAudioChannel.MIC_ACTIVE, FfiAudioChannel.IDLE -> Unit
            }

            // Pause any standalone audible ambient (pauseWithMain == false or primary idle)
            // during transient focus loss and remember it for FocusGained restoration.
            val ambientSnapshot = ambientMixer.state.value
            val ambientSound = ambientSnapshot.sound
            if (ambientSnapshot.isAudible && ambientSound != null) {
                resumeAmbientAfterTransientLoss = ambientSound to ambientSnapshot.volume
                ambientMixer.pause()
                val ambientTransition = repository.audioStopAllAmbient()
                applyUnifiedTransition(
                    transition = ambientTransition,
                    owned = true,
                    preserveAmbientSelectedSound = true,
                )
            }
        }

        AudioFocusEvent.FocusLost -> {
            resumeChannelAfterTransientLoss = null
            resumeAmbientAfterTransientLoss = null
            isTransientlyDucked = false
            primaryEngine.setVolume(1.0f)
            ambientMixer.setFocusDucked(false)

            when (current.activeChannel) {
                FfiAudioChannel.MUSHAF, FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> {
                    pausePrimaryForFocusLoss(current)
                }
                FfiAudioChannel.WORD -> {
                    val transition = repository.audioStopWord()
                    applyUnifiedTransition(transition = transition, owned = true)
                }
                FfiAudioChannel.MIC_ACTIVE, FfiAudioChannel.IDLE -> Unit
            }

            // Stop standalone audible ambient on permanent AUDIOFOCUS_LOSS (preserving user's
            // chosen sound) so ambient never plays over another app or triggers focus re-acquire.
            val ambientSnapshot = ambientMixer.state.value
            if (ambientSnapshot.isAudible) {
                val selectedSound = ambientSnapshot.sound
                ambientMixer.pause()
                val ambientTransition = repository.audioStopAllAmbient()
                applyUnifiedTransition(
                    transition = ambientTransition,
                    owned = true,
                    preserveAmbientSelectedSound = selectedSound != null,
                )
            }
        }

        AudioFocusEvent.FocusGained -> {
            // Strict resume ordering:
            // 1. Restore full gain on primary & ambient FIRST.
            isTransientlyDucked = false
            primaryEngine.setVolume(1.0f)
            ambientMixer.setFocusDucked(false)

            // 2. Resume the transiently paused channel via Rust ONLY if still paused and not mic-active.
            val channelToResume = resumeChannelAfterTransientLoss
            val ambientToResume = resumeAmbientAfterTransientLoss
            resumeChannelAfterTransientLoss = null
            resumeAmbientAfterTransientLoss = null
            if (current.micActive) {
                return
            }
            if (channelToResume != null && current.activeChannel == channelToResume) {
                when (channelToResume) {
                    FfiAudioChannel.MUSHAF, FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> {
                        if (current.isMushafSession()) {
                            if (current.mushafState?.paused == true) {
                                val transition = repository.mushafPlayerResume()
                                applyUnifiedTransition(transition = transition, owned = true)
                            }
                        } else if (current.status == PlaybackStatus.PAUSED) {
                            val transition = repository.audioUnifiedDispatch(AudioCommand.Play)
                            applyUnifiedTransition(transition = transition, owned = true)
                        }
                    }
                    else -> Unit
                }
            }
            if (ambientToResume != null) {
                val (sound, volume) = ambientToResume
                val ambientTransition = repository.audioUnifiedDispatch(
                    AudioCommand.SetAmbient(sound = sound, enabled = true, volume = volume),
                )
                applyUnifiedTransition(transition = ambientTransition, owned = true)
            }
        }
    }
}

/** Pauses the primary player if it runs; `true` when it did. */
internal suspend fun BayaanPlaybackController.pausePrimaryForFocusLoss(current: PlayerUiState): Boolean {
    val transition = if (current.isMushafSession()) {
        if (current.mushafState?.paused == true) return false
        repository.mushafPlayerPause()
    } else {
        if (!current.isActivelyPlaying && !current.isLoadingTrack) return false
        repository.audioUnifiedDispatch(AudioCommand.Pause)
    }
    applyUnifiedTransition(transition = transition, owned = true)
    return true
}
