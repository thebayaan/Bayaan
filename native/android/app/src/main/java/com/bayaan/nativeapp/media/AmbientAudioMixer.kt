package com.bayaan.nativeapp.media

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.SystemClock
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AmbientState
import com.bayaan.nativeapp.core.AudioEffect
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import java.io.File
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlin.math.abs

/**
 * Low-level playback engine seam for [AmbientAudioMixer].
 *
 * Keeps ambient playback strictly isolated from the primary Quran/Mushaf/Adhkar
 * [androidx.media3.session.MediaLibraryService] session and enables deterministic
 * JVM unit testing without Android instrumentation.
 */
interface AmbientAudioBackend {
    /** Structural invariant: ambient mixer NEVER creates or attaches to a MediaSession. */
    val createsMediaSession: Boolean
        get() = false

    /** Structural invariant: ambient mixer NEVER requests OS audio focus from recitation. */
    val requestsAudioFocus: Boolean
        get() = false

    fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean)
    fun setVolume(volume: Float)
    fun pause()
    fun resume()
    fun stop()
    fun release()
}

/**
 * Resolves the playable URI for one of the 7 bundled ambient MP3 soundscapes
 * (`rain`, `forest`, `ocean`, `stream`, `thunder`, `fireplace`, `wind`):
 * 1. Extracted `bayaan_data/audio/ambient/<file>.mp3` on internal storage when present.
 * 2. Fallback APK asset URI `asset:///audio/ambient/<file>.mp3` read natively by Media3.
 */
fun interface AmbientUriResolver {
    fun resolveUri(sound: AmbientSound): String

    companion object {
        fun forAssetsRoot(assetsRootDir: File?): AmbientUriResolver = AmbientUriResolver { sound ->
            if (assetsRootDir != null) {
                val extracted = File(File(assetsRootDir, "audio/ambient"), sound.bundledFileName)
                if (extracted.isFile && extracted.length() > 0L) {
                    return@AmbientUriResolver Uri.fromFile(extracted).toString()
                }
            }
            sound.assetUri
        }
    }
}

/**
 * Lightweight secondary Media3 [ExoPlayer] pair dedicated exclusively to single-sound
 * looping of the 7 bundled ambient MP3 soundscapes. The files are not seamless, so each repeat
 * starts on the other player and blends in ([AmbientLoopCrossfade]).
 *
 * Configured with `handleAudioFocus = false` and `handleAudioBecomingNoisy = false`,
 * and NEVER registered with a [androidx.media3.session.MediaSession], guaranteeing
 * it can never steal audio focus or lock-screen ownership from Quran, Mushaf, or
 * Adhkar playback.
 */
class ExoPlayerAmbientBackend(
    private val context: Context,
) : AmbientAudioBackend {
    private class LoopPlayers(var active: ExoPlayer, var standby: ExoPlayer) {
        val handler = Handler(active.applicationLooper)
    }

    private var players: LoopPlayers? = null
    private val crossfade = AmbientLoopCrossfade()

    /** The mixer's volume, which the crossfade splits between the two players. */
    private var masterGain: Float = 0f

    private val loopCheck = Runnable { checkLoop() }

    override val createsMediaSession: Boolean = false
    override val requestsAudioFocus: Boolean = false

    private fun ensurePlayers(): LoopPlayers =
        players ?: LoopPlayers(active = buildPlayer(), standby = buildPlayer()).also { players = it }

    private fun buildPlayer(): ExoPlayer {
        val attributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()

        return ExoPlayer.Builder(context.applicationContext)
            .setAudioAttributes(attributes, /* handleAudioFocus = */ false)
            .setHandleAudioBecomingNoisy(false)
            .build()
            .apply {
                repeatMode = Player.REPEAT_MODE_OFF
                addListener(
                    object : Player.Listener {
                        override fun onPlaybackStateChanged(playbackState: Int) {
                            if (playbackState == Player.STATE_ENDED) handleEnded(this@apply)
                        }
                    },
                )
            }
    }

    override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
        val pair = ensurePlayers()
        cancelLoopCheck(pair)
        masterGain = initialVolume.coerceIn(0f, 1f)
        val item = MediaItem.fromUri(uri)
        for (exo in listOf(pair.active, pair.standby)) {
            exo.playWhenReady = false
            exo.setMediaItem(item)
            exo.prepare()
        }
        applyGains(pair)
        if (playWhenReady) {
            pair.active.playWhenReady = true
            pair.handler.post(loopCheck)
        }
    }

    override fun setVolume(volume: Float) {
        masterGain = volume.coerceIn(0f, 1f)
        players?.let(::applyGains)
    }

    override fun pause() {
        val pair = players ?: return
        cancelLoopCheck(pair)
        pair.active.playWhenReady = false
        rewind(pair.standby)
        applyGains(pair)
    }

    override fun resume() {
        val pair = players ?: return
        if (pair.active.playWhenReady) return
        cancelLoopCheck(pair)
        applyGains(pair)
        pair.active.playWhenReady = true
        pair.handler.post(loopCheck)
    }

    override fun stop() {
        val pair = players ?: return
        cancelLoopCheck(pair)
        for (exo in listOf(pair.active, pair.standby)) {
            exo.playWhenReady = false
            exo.stop()
            exo.clearMediaItems()
        }
    }

    override fun release() {
        val pair = players ?: return
        cancelLoopCheck(pair)
        pair.active.release()
        pair.standby.release()
        players = null
    }

    private fun checkLoop() {
        val pair = players ?: return
        when (crossfade.tick(remainingMs(pair.active), SystemClock.elapsedRealtime())) {
            AmbientLoopCrossfade.Action.START_STANDBY -> pair.standby.playWhenReady = true
            AmbientLoopCrossfade.Action.SWAP -> swap(pair)
            AmbientLoopCrossfade.Action.NONE -> Unit
        }
        applyGains(pair)
        pair.handler.postDelayed(loopCheck, crossfade.nextTickDelayMs(remainingMs(pair.active)))
    }

    /** The active player ran out before a crossfade finished: continue on the standby at once. */
    private fun handleEnded(player: ExoPlayer) {
        val pair = players ?: return
        if (player !== pair.active || !player.playWhenReady) return
        pair.standby.playWhenReady = true
        swap(pair)
        applyGains(pair)
        pair.handler.removeCallbacks(loopCheck)
        pair.handler.post(loopCheck)
    }

    private fun swap(pair: LoopPlayers) {
        val finished = pair.active
        pair.active = pair.standby
        pair.standby = finished
        crossfade.reset()
        rewind(finished)
    }

    private fun rewind(player: ExoPlayer) {
        player.playWhenReady = false
        player.seekTo(0L)
    }

    private fun cancelLoopCheck(pair: LoopPlayers) {
        pair.handler.removeCallbacks(loopCheck)
        crossfade.reset()
    }

    private fun applyGains(pair: LoopPlayers) {
        pair.active.volume = masterGain * (1f - crossfade.progress)
        pair.standby.volume = masterGain * crossfade.progress
    }

    private fun remainingMs(player: ExoPlayer): Long? =
        player.duration.takeIf { it > 0L }?.let { (it - player.currentPosition).coerceAtLeast(0L) }
}

/**
 * Single-sound ambient audio mixer over the 7 bundled ambient MP3s (`rain`, `forest`,
 * `ocean`, `stream`, `thunder`, `fireplace`, `wind`), driven strictly by Rust
 * `FfiUnifiedAudioTransition` / `FfiUnifiedAudioEffect` directives.
 *
 * Guarantees (`audio_contract_reference.json`):
 * - Backed by separate secondary [ExoPlayer]s via [AmbientAudioBackend]; zero MediaSession,
 *   zero OS audio-focus requests.
 * - Single-sound parity matching `origin/develop` `ambientStore.ts` (`DEFAULT_VOLUME = 0.30f`,
 *   `500ms` / `25ms` fade curves).
 * - Honors `pauseWithMain` (default `true`): pauses hardware output alongside Quran or Mushaf
 *   playback without losing the user's chosen sound and fades back in when it resumes. Queue
 *   completion and sleep-timer expiry fade out first, then hold the sound the same way. The sound
 *   does not follow adhkar playback: it waits while adhkar play.
 * - Cleanly stops preview sampling when `AmbientMixerSheet` dismisses while primary audio is idle.
 * - Respects exclusive Tilawa `MicActive` gating (`isPausedForMic`) and transient OS focus ducking.
 */
class AmbientAudioMixer(
    private val backend: AmbientAudioBackend,
    private val scope: CoroutineScope,
    private val ownsScope: Boolean = false,
    private val fadeDurationMs: Long = DEFAULT_FADE_DURATION_MS,
    private val uriResolver: AmbientUriResolver = AmbientUriResolver { it.assetUri },
) {
    constructor(
        context: Context,
        dispatcher: CoroutineDispatcher = Dispatchers.Main.immediate,
        assetsRootDir: File? = File(context.applicationContext.filesDir, UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR),
    ) : this(
        backend = ExoPlayerAmbientBackend(context),
        scope = CoroutineScope(
            SupervisorJob() + dispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
        ),
        ownsScope = true,
        uriResolver = AmbientUriResolver.forAssetsRoot(assetsRootDir),
    )

    private val _state = MutableStateFlow(AmbientState())
    val state: StateFlow<AmbientState> = _state.asStateFlow()

    private var fadeJob: Job? = null
    private var loadedSound: AmbientSound? = null
    private var currentAppliedVolume: Float = 0f

    /** Structural invariant exposed for diagnostics and unit tests. */
    val hasMediaSession: Boolean
        get() = backend.createsMediaSession

    /** Structural invariant exposed for diagnostics and unit tests. */
    val requestsAudioFocus: Boolean
        get() = backend.requestsAudioFocus

    /**
     * Executes ambient-related directives from an authoritative Rust [FfiUnifiedAudioTransition].
     *
     * @param preserveSelectedSoundOnStop When `true`, `StopAllAmbient` stops hardware playback
     *   and marks `isEnabled = false` while preserving [AmbientState.sound] (used for preview
     *   sampling dismiss and becoming-noisy pauses so user selection survives cleanly).
     * @param holdHardwareForFocus When `true`, OS audio focus is delayed or denied (`R2-MINOR-3`),
     *   so user selection & volume are preserved without starting audible hardware playback.
     * @return `true` if [transition] carried an explicit ambient or mic-gating directive.
     */
    fun applyUnifiedTransition(
        transition: FfiUnifiedAudioTransition,
        preserveSelectedSoundOnStop: Boolean = false,
        holdHardwareForFocus: Boolean = false,
    ): Boolean {
        val previous = _state.value
        val wasPausedForMic = previous.isPausedForMic
        val nextPausedForMic = transition.micActive || transition.ambientMixer.pausedForMic
        var sawExplicitAmbientEffect = false

        if (nextPausedForMic != wasPausedForMic) {
            _state.update { it.copy(isPausedForMic = nextPausedForMic) }
            if (nextPausedForMic) {
                cancelFade()
                backend.pause()
                currentAppliedVolume = 0f
                sawExplicitAmbientEffect = true
            } else {
                // Exiting MicActive: Rust leaves `tracks[i].playing == false` so ambient MUST NOT
                // auto-resume over silence unless Rust explicitly marks a track playing.
                val rustAnyPlaying = transition.ambientMixer.tracks.any { it.playing }
                val latest = _state.value
                if (rustAnyPlaying && !holdHardwareForFocus && latest.isEnabled && latest.sound != null && !latest.isPausedWithMain) {
                    resumeHardware(fadeIn = true)
                } else if (latest.isEnabled && latest.sound != null) {
                    _state.update { it.copy(isPausedWithMain = true) }
                    backend.pause()
                    currentAppliedVolume = 0f
                }
            }
        }

        for (effect in transition.effects) {
            when (effect) {
                is FfiUnifiedAudioEffect.SetAmbientTrack -> {
                    sawExplicitAmbientEffect = true
                    val mapped = AmbientSound.fromFfi(effect.soundId)
                    if (effect.enabled) {
                        if (holdHardwareForFocus) {
                            cancelFade()
                            backend.pause()
                            currentAppliedVolume = 0f
                            _state.update {
                                it.copy(
                                    sound = mapped,
                                    isEnabled = false,
                                    volume = effect.volume.coerceIn(0f, 1f),
                                    isPausedWithMain = false,
                                    isFadingOut = false,
                                )
                            }
                        } else {
                            setAmbient(
                                sound = mapped,
                                enabled = true,
                                volume = effect.volume,
                            )
                        }
                    } else if (_state.value.sound == mapped || _state.value.sound == null) {
                        // Preserve any other active track reported by Rust if one exists.
                        val fallbackActive = transition.ambientMixer.tracks
                            .firstOrNull { it.enabled && it.playing }
                        if (fallbackActive != null && !holdHardwareForFocus) {
                            setAmbient(
                                sound = AmbientSound.fromFfi(fallbackActive.soundId),
                                enabled = true,
                                volume = fallbackActive.volume,
                            )
                        } else {
                            setAmbient(
                                sound = mapped,
                                enabled = false,
                                volume = effect.volume,
                            )
                        }
                    }
                }
                FfiUnifiedAudioEffect.PauseAllAmbient -> {
                    sawExplicitAmbientEffect = true
                    if (nextPausedForMic) {
                        cancelFade()
                        backend.pause()
                        currentAppliedVolume = 0f
                        _state.update { it.copy(isPausedForMic = true) }
                    } else if (_state.value.isEnabled) {
                        fadeOutAndHold()
                    }
                }
                FfiUnifiedAudioEffect.StopAllAmbient -> {
                    sawExplicitAmbientEffect = true
                    stop(preserveSelectedSound = preserveSelectedSoundOnStop)
                }
                else -> Unit
            }
        }

        return sawExplicitAmbientEffect
    }

    /** Executes legacy [AudioEffect.SetAmbientVolume] emitted by the audio coordinator. */
    fun applyEffect(effect: AudioEffect.SetAmbientVolume) {
        setAmbient(
            sound = effect.sound,
            enabled = effect.enabled,
            volume = effect.volume,
        )
    }

    /** Configures single-sound ambient playback, enabled toggle, and user volume (`0f..1f`). */
    fun setAmbient(
        sound: AmbientSound?,
        enabled: Boolean,
        volume: Float = _state.value.volume,
    ) {
        val clampedVolume = volume.coerceIn(0f, 1f)
        val previous = _state.value

        if (!enabled || sound == null) {
            cancelFade()
            backend.stop()
            loadedSound = null
            currentAppliedVolume = 0f
            _state.value = previous.copy(
                sound = sound,
                isEnabled = false,
                volume = clampedVolume,
                isPausedWithMain = false,
                isFadingOut = false,
            )
            return
        }

        // The slider sends the whole selection for each step. While ambient waits for the
        // recitation to resume, a new volume is only stored; choosing the sound itself starts it.
        if (previous.isEnabled &&
            previous.isPausedWithMain &&
            previous.sound == sound &&
            previous.volume != clampedVolume
        ) {
            _state.value = previous.copy(volume = clampedVolume)
            return
        }

        val nextState = previous.copy(
            sound = sound,
            isEnabled = true,
            volume = clampedVolume,
            isPausedWithMain = false,
            isFadingOut = false,
        )
        _state.value = nextState

        if (nextState.isPausedForMic) {
            cancelFade()
            backend.pause()
            currentAppliedVolume = 0f
            return
        }

        val targetEffective = computeEffectiveVolume(clampedVolume, nextState.isDucked)
        val soundChanged = loadedSound != sound || !previous.isEnabled || previous.isPausedWithMain

        if (soundChanged) {
            cancelFade()
            val startVolume = if (fadeDurationMs > 0L) 0f else targetEffective
            currentAppliedVolume = startVolume
            loadedSound = sound
            backend.loadAndLoop(
                uri = uriResolver.resolveUri(sound),
                initialVolume = startVolume,
                playWhenReady = true,
            )
            if (fadeDurationMs > 0L && targetEffective > 0f) {
                animateGain(from = 0f, to = targetEffective)
            }
        } else {
            applyGainTransition(targetEffective)
        }
    }

    /** Updates user-selected ambient volume (`0f..1f`), preserving active transient focus ducking. */
    fun setVolume(volume: Float) {
        val clamped = volume.coerceIn(0f, 1f)
        val current = _state.value
        _state.update { it.copy(volume = clamped) }
        if (current.isAudible) {
            applyGainTransition(computeEffectiveVolume(clamped, current.isDucked))
        }
    }

    /**
     * Controls `pauseWithMain` (`ExpoAudioProvider.tsx:646-700`).
     * When toggled off while paused alongside primary playback, resumes ambient cleanly.
     */
    fun setPauseWithMain(pauseWithMain: Boolean) {
        val current = _state.value
        if (current.pauseWithMain == pauseWithMain) return
        if (!pauseWithMain && current.isPausedWithMain) {
            _state.update { it.copy(pauseWithMain = false, isPausedWithMain = false) }
            if (current.isEnabled && current.sound != null && !current.isPausedForMic) {
                resumeHardware(fadeIn = true)
            }
        } else {
            _state.update { it.copy(pauseWithMain = pauseWithMain) }
        }
    }

    /**
     * Synchronizes ambient playback with Quran and Mushaf playback
     * (`ExpoAudioProvider.tsx:646-700`). The caller reports adhkar as not playing, so a sound that
     * pauses with the recitation also waits while they play:
     * - Queue end (`primaryDidEnd == true`): fades ambient out, ready to resume with the next play.
     * - Primary playing: if paused-with-main, resumes ambient with a smooth fade-in.
     * - Primary paused/idle & `pauseWithMain == true`: pauses hardware output without
     *   clearing `sound` or `isEnabled` so resuming primary automatically resumes ambient.
     */
    fun syncWithPrimaryPlayback(isPrimaryPlaying: Boolean, primaryDidEnd: Boolean = false) {
        val current = _state.value
        if (current.isPausedForMic) return

        if (primaryDidEnd) {
            fadeOutAndHold()
            return
        }

        if (isPrimaryPlaying) {
            if (current.isPausedWithMain && current.isEnabled && current.sound != null) {
                _state.update { it.copy(isPausedWithMain = false, isFadingOut = false) }
                resumeHardware(fadeIn = true)
            }
            return
        }

        if (!current.pauseWithMain) return

        if (current.isEnabled && current.sound != null && !current.isPausedWithMain) {
            cancelFade()
            backend.pause()
            currentAppliedVolume = 0f
            _state.update { it.copy(isPausedWithMain = true, isFadingOut = false) }
        }
    }

    /**
     * Matches `AmbientSoundsPanel.stopAmbientSampling()`: when `AmbientMixerSheet` dismisses
     * while primary audio is idle/paused (`!isPrimaryActivelyPlaying`), stops ambient preview
     * sampling immediately.
     *
     * @return `true` if active preview sampling was stopped (caller should mirror `audioStopAllAmbient()` to Rust).
     */
    fun stopSamplingIfPrimaryIdle(isPrimaryActivelyPlaying: Boolean): Boolean {
        val current = _state.value
        if (!isPrimaryActivelyPlaying && current.isEnabled) {
            stop(preserveSelectedSound = true)
            return true
        }
        return false
    }

    /**
     * Applies or lifts transient OS audio-focus ducking (`AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK`)
     * without mutating the user's slider volume in [AmbientState.volume].
     */
    fun setFocusDucked(ducked: Boolean) = setDucked(ducked)

    /** Applies or lifts gain ducking without mutating [AmbientState.volume]. */
    fun setDucked(ducked: Boolean) {
        val current = _state.value
        if (current.isDucked == ducked) return
        _state.update { it.copy(isDucked = ducked) }
        if (current.isAudible) {
            applyGainTransition(computeEffectiveVolume(current.volume, ducked))
        }
    }

    /**
     * Fades ambient out (sleep-timer expiry, queue completion) and leaves it paused with the
     * recitation: the sound stays enabled and comes back when primary playback resumes, also in
     * the middle of the fade.
     */
    private fun fadeOutAndHold() {
        val current = _state.value
        if (!current.isEnabled || current.sound == null || current.isPausedWithMain) return
        cancelFade()

        if (fadeDurationMs <= 0L) {
            _state.update { it.copy(isPausedWithMain = true) }
            backend.pause()
            currentAppliedVolume = 0f
            return
        }

        _state.update { it.copy(isPausedWithMain = true, isFadingOut = true) }
        val startGain = currentAppliedVolume.coerceIn(0f, 1f)
        val steps = (fadeDurationMs / DEFAULT_FADE_STEP_MS).toInt().coerceAtLeast(1)
        fadeJob = scope.launch {
            for (step in 1..steps) {
                val fraction = 1f - (step.toFloat() / steps.toFloat())
                val level = (startGain * fraction).coerceIn(0f, 1f)
                currentAppliedVolume = level
                backend.setVolume(level)
                delay(DEFAULT_FADE_STEP_MS)
            }
            backend.pause()
            currentAppliedVolume = 0f
            _state.update { it.copy(isFadingOut = false) }
        }
    }

    /** Pauses ambient output without clearing the user's selected soundscape. */
    fun pause() {
        val current = _state.value
        if (!current.isEnabled) return
        cancelFade()
        backend.pause()
        currentAppliedVolume = 0f
        _state.update { it.copy(isEnabled = false, isPausedWithMain = false, isFadingOut = false) }
    }

    /** Stops ambient playback cleanly (optionally preserving the last selected sound for UI). */
    fun stop(preserveSelectedSound: Boolean = false) {
        cancelFade()
        backend.stop()
        loadedSound = null
        currentAppliedVolume = 0f
        _state.update {
            it.copy(
                sound = if (preserveSelectedSound) it.sound else null,
                isEnabled = false,
                isPausedWithMain = false,
                isFadingOut = false,
            )
        }
    }

    /** Releases the underlying lightweight [ExoPlayer] pair and cancels fade coroutines. */
    fun release() {
        cancelFade()
        backend.release()
        loadedSound = null
        currentAppliedVolume = 0f
        _state.value = AmbientState()
        if (ownsScope) {
            scope.cancel()
        }
    }

    private fun resumeHardware(fadeIn: Boolean) {
        val current = _state.value
        val sound = current.sound ?: return
        val targetEffective = computeEffectiveVolume(current.volume, current.isDucked)
        cancelFade()
        if (loadedSound == sound) {
            if (fadeIn && fadeDurationMs > 0L && targetEffective > 0f) {
                // Zero after a pause; still above it when playback resumes during a fade-out.
                val startGain = currentAppliedVolume
                backend.setVolume(startGain)
                backend.resume()
                animateGain(from = startGain, to = targetEffective)
            } else {
                currentAppliedVolume = targetEffective
                backend.setVolume(targetEffective)
                backend.resume()
            }
        } else {
            val startVolume = if (fadeIn && fadeDurationMs > 0L) 0f else targetEffective
            currentAppliedVolume = startVolume
            loadedSound = sound
            backend.loadAndLoop(
                uri = uriResolver.resolveUri(sound),
                initialVolume = startVolume,
                playWhenReady = true,
            )
            if (fadeIn && fadeDurationMs > 0L && targetEffective > 0f) {
                animateGain(from = 0f, to = targetEffective)
            }
        }
    }

    private fun applyGainTransition(targetEffective: Float) {
        if (fadeDurationMs > 0L && abs(currentAppliedVolume - targetEffective) > 0.05f) {
            animateGain(from = currentAppliedVolume, to = targetEffective)
        } else {
            cancelFade()
            currentAppliedVolume = targetEffective
            backend.setVolume(targetEffective)
        }
    }

    private fun animateGain(from: Float, to: Float) {
        cancelFade()
        fadeJob = scope.launch {
            val steps = (fadeDurationMs / DEFAULT_FADE_STEP_MS).toInt().coerceAtLeast(1)
            for (step in 1..steps) {
                val fraction = step.toFloat() / steps.toFloat()
                val level = (from + (to - from) * fraction).coerceIn(0f, 1f)
                currentAppliedVolume = level
                backend.setVolume(level)
                delay(DEFAULT_FADE_STEP_MS)
            }
            currentAppliedVolume = to.coerceIn(0f, 1f)
            backend.setVolume(currentAppliedVolume)
        }
    }

    private fun cancelFade() {
        fadeJob?.cancel()
        fadeJob = null
        if (_state.value.isFadingOut) {
            _state.update { it.copy(isFadingOut = false) }
        }
    }

    companion object {
        /** Matches `AMBIENT_FADE_DURATION_MS = 500` in `audio_contract_reference.json:276`. */
        const val DEFAULT_FADE_DURATION_MS: Long = 500L

        /** Matches `AMBIENT_FADE_STEP_MS = 25` in `audio_contract_reference.json:277`. */
        const val DEFAULT_FADE_STEP_MS: Long = 25L

        /** Gain multiplier applied during Android transient focus duck (`AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK`). */
        const val DUCK_MULTIPLIER: Float = 0.40f

        fun computeEffectiveVolume(userVolume: Float, ducked: Boolean): Float {
            val clamped = userVolume.coerceIn(0f, 1f)
            return if (ducked) (clamped * DUCK_MULTIPLIER).coerceIn(0f, 1f) else clamped
        }
    }
}
