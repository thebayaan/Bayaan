package com.bayaan.nativeapp.media

import android.content.Context
import android.net.Uri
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
 * Lightweight secondary Media3 [ExoPlayer] dedicated exclusively to single-sound
 * looping of the 7 bundled ambient MP3 soundscapes.
 *
 * Configured with `handleAudioFocus = false` and `handleAudioBecomingNoisy = false`,
 * and NEVER registered with a [androidx.media3.session.MediaSession], guaranteeing
 * it can never steal audio focus or lock-screen ownership from Quran, Mushaf, or
 * Adhkar playback.
 */
class ExoPlayerAmbientBackend(
    private val context: Context,
) : AmbientAudioBackend {
    private var player: ExoPlayer? = null

    override val createsMediaSession: Boolean = false
    override val requestsAudioFocus: Boolean = false

    private fun ensurePlayer(): ExoPlayer {
        player?.let { return it }
        val attributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()

        return ExoPlayer.Builder(context.applicationContext)
            .setAudioAttributes(attributes, /* handleAudioFocus = */ false)
            .setHandleAudioBecomingNoisy(false)
            .build()
            .apply {
                repeatMode = Player.REPEAT_MODE_ONE
            }
            .also { player = it }
    }

    override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
        val exo = ensurePlayer()
        exo.volume = initialVolume.coerceIn(0f, 1f)
        exo.repeatMode = Player.REPEAT_MODE_ONE
        exo.setMediaItem(MediaItem.fromUri(uri))
        exo.prepare()
        exo.playWhenReady = playWhenReady
    }

    override fun setVolume(volume: Float) {
        player?.volume = volume.coerceIn(0f, 1f)
    }

    override fun pause() {
        player?.playWhenReady = false
    }

    override fun resume() {
        player?.playWhenReady = true
    }

    override fun stop() {
        player?.let { exo ->
            exo.playWhenReady = false
            exo.stop()
            exo.clearMediaItems()
        }
    }

    override fun release() {
        player?.release()
        player = null
    }
}

/**
 * Single-sound ambient audio mixer over the 7 bundled ambient MP3s (`rain`, `forest`,
 * `ocean`, `stream`, `thunder`, `fireplace`, `wind`), driven strictly by Rust
 * `FfiUnifiedAudioTransition` / `FfiUnifiedAudioEffect` directives.
 *
 * Guarantees (`audio_contract_reference.json`):
 * - Backed by a separate secondary [ExoPlayer] via [AmbientAudioBackend]; zero MediaSession,
 *   zero OS audio-focus requests.
 * - Single-sound parity matching `origin/develop` `ambientStore.ts` (`DEFAULT_VOLUME = 0.30f`,
 *   `500ms` / `25ms` fade curves).
 * - Honors `pauseWithMain` (default `true`): pauses hardware output alongside primary playback
 *   without losing the user's chosen sound, fades back in when primary playback resumes, and
 *   smoothly fades out on queue completion.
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
                        fadeOut(disableAfter = false)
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
     * Synchronizes ambient playback with primary Quran / Mushaf / Adhkar playback
     * (`ExpoAudioProvider.tsx:646-700`):
     * - Queue end (`primaryDidEnd == true`): fades ambient out cleanly.
     * - Primary playing: if paused-with-main, resumes ambient with a smooth fade-in.
     * - Primary paused/idle & `pauseWithMain == true`: pauses hardware output without
     *   clearing `sound` or `isEnabled` so resuming primary automatically resumes ambient.
     */
    fun syncWithPrimaryPlayback(isPrimaryPlaying: Boolean, primaryDidEnd: Boolean = false) {
        val current = _state.value
        if (current.isPausedForMic) return

        if (primaryDidEnd) {
            if (current.isEnabled && current.sound != null) {
                fadeOut(disableAfter = false)
            }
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

    /** Smoothly fades out active ambient output (used on sleep-timer expiry and queue completion). */
    fun fadeOut(
        durationMs: Long = fadeDurationMs,
        disableAfter: Boolean = false,
    ) {
        cancelFade()
        val current = _state.value
        if (!current.isEnabled || current.sound == null) {
            if (disableAfter) stop()
            return
        }

        if (durationMs <= 0L) {
            backend.stop()
            loadedSound = null
            currentAppliedVolume = 0f
            _state.update {
                it.copy(
                    sound = if (disableAfter) null else it.sound,
                    isEnabled = false,
                    isPausedWithMain = false,
                    isFadingOut = false,
                )
            }
            return
        }

        _state.update { it.copy(isFadingOut = true) }
        val startGain = currentAppliedVolume.coerceIn(0f, 1f)
        val steps = (durationMs / DEFAULT_FADE_STEP_MS).toInt().coerceAtLeast(1)
        fadeJob = scope.launch {
            for (step in 1..steps) {
                val fraction = 1f - (step.toFloat() / steps.toFloat())
                val level = (startGain * fraction).coerceIn(0f, 1f)
                currentAppliedVolume = level
                backend.setVolume(level)
                delay(DEFAULT_FADE_STEP_MS)
            }
            backend.stop()
            loadedSound = null
            currentAppliedVolume = 0f
            _state.update {
                it.copy(
                    sound = if (disableAfter) null else it.sound,
                    isEnabled = false,
                    isPausedWithMain = false,
                    isFadingOut = false,
                )
            }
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

    /** Releases the underlying lightweight [ExoPlayer] and cancels fade coroutines. */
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
                currentAppliedVolume = 0f
                backend.setVolume(0f)
                backend.resume()
                animateGain(from = 0f, to = targetEffective)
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
