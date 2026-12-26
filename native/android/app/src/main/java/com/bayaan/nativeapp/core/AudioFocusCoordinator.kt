package com.bayaan.nativeapp.core

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import androidx.annotation.RequiresApi
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiAudioSessionMode
import com.bayaan.core.ffi.FfiMushafPlayerEffect
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.models.PlaybackStatus as FfiPlaybackStatus
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Android OS audio session / focus mode mirroring Rust `FfiAudioSessionMode`
 * (`INACTIVE`, `PLAYBACK`, `MIC_CAPTURE`).
 */
enum class AudioSessionMode {
    INACTIVE,
    PLAYBACK,
    MIC_CAPTURE;

    companion object {
        fun fromFfi(mode: FfiAudioSessionMode): AudioSessionMode = when (mode) {
            FfiAudioSessionMode.INACTIVE -> INACTIVE
            FfiAudioSessionMode.PLAYBACK -> PLAYBACK
            FfiAudioSessionMode.MIC_CAPTURE -> MIC_CAPTURE
        }
    }
}

/** Platform audio focus & route events observed by Media3 playback (A4) and dormant opt-in capture (A3). */
sealed interface AudioFocusEvent {
    data object FocusGained : AudioFocusEvent
    data object FocusLost : AudioFocusEvent
    data object FocusLostTransient : AudioFocusEvent
    data object FocusLostTransientCanDuck : AudioFocusEvent
    data object BecomingNoisy : AudioFocusEvent
}

/**
 * Decoupling seam bridging Rust's `UnifiedAudioState` (`ConfigureAudioSession` / `sessionMode`)
 * to Android `AudioManager` focus management (`minSdk = 24` through API 36) without circular
 * dependencies between `core/`, `media/` (A4), and dormant `hifz/` (A3).
 *
 * Zero playback arbitration or channel-priority business logic lives in Kotlin — Rust owns 100%
 * of channel arbitration and emits authoritative [FfiUnifiedAudioTransition] directives with
 * strictly monotonic [FfiUnifiedAudioTransition.transitionSeq].
 */
interface AudioFocusCoordinator {
    val currentMode: StateFlow<AudioSessionMode>
    val hasAudioFocus: StateFlow<Boolean>

    /**
     * `true` while an API 26+ `PLAYBACK` focus request (`setAcceptsDelayedFocusGain(true)`)
     * returned `AudioManager.AUDIOFOCUS_REQUEST_DELAYED` (e.g. playback requested during an
     * active phone call) and is awaiting the deferred `AUDIOFOCUS_GAIN` callback.
     */
    val isFocusDelayed: StateFlow<Boolean>
    val isDucked: StateFlow<Boolean>
    val lastAppliedTransitionSeq: StateFlow<Long>
    val events: SharedFlow<AudioFocusEvent>

    /** Requests or abandons Android OS audio focus matching [mode]. */
    fun applyMode(mode: AudioSessionMode): Boolean

    /** Applies an authoritative Rust [FfiAudioSessionMode]. */
    fun applyFfiMode(mode: FfiAudioSessionMode): Boolean = applyMode(AudioSessionMode.fromFfi(mode))

    /**
     * Resolves and applies any `ConfigureAudioSession` / `sessionMode` OS focus change first
     * (mapping idle `PLAYBACK` transitions with no active channel or playing ambient tracks to
     * [AudioSessionMode.INACTIVE] so Android abandons OS focus cleanly), then dispatches the
     * Rust [FfiUnifiedAudioTransition] to registered platform executors (`media/`, dormant
     * `hifz/`) so preemption listeners always observe the updated [currentMode].
     *
     * Deduplicates async observer echoes strictly via monotonic `transition.transitionSeq`
     * (when `transitionSeq > 0UL`).
     */
    fun applyTransition(transition: FfiUnifiedAudioTransition)

    /**
     * Synchronously applies a caller-owned Rust [FfiUnifiedAudioTransition] (e.g. returned
     * directly from `audioUnifiedDispatch` or `setMicActive`) and advances the monotonic
     * [lastAppliedTransitionSeq] watermark so the subsequent async `FfiEngineEvent.AudioTransition`
     * observer echo is suppressed across OS audio focus and all listeners.
     *
     * @return `true` if [transition] was newly applied; `false` if already superseded/applied.
     */
    fun applyOwnedTransition(transition: FfiUnifiedAudioTransition): Boolean {
        applyTransition(transition)
        return true
    }

    /**
     * Registers a listener receiving Rust [FfiUnifiedAudioTransition] snapshots so downstream
     * executors react to cross-channel preemption (e.g. `setMicActive`, `PauseChannel`) cleanly.
     * Returns an idempotent unregister handle.
     */
    fun registerTransitionListener(listener: (FfiUnifiedAudioTransition) -> Unit): () -> Unit

    /** Emits a system becoming-noisy event (e.g. headphones unplugged) onto [events]. */
    fun notifyBecomingNoisy()

    /** Releases any held OS audio focus and transitions to [AudioSessionMode.INACTIVE]. */
    fun abandonFocus()
}

/**
 * Resolves the effective Android OS audio focus mode for a Rust [FfiUnifiedAudioTransition].
 *
 * Rust `UnifiedAudioState::set_mic_active(false)` restores `AudioSessionMode::Playback`
 * (matching iOS `AVAudioSession.Category.playback` reset without taking focus from other apps)
 * while `activeChannel == IDLE`, `micActive == false`, and zero ambient tracks are playing.
 * On Android, mapping that idle `PLAYBACK` transition to [AudioSessionMode.INACTIVE] ensures
 * `AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE` is abandoned cleanly on stop/background/permanent
 * `AUDIOFOCUS_LOSS` instead of requesting permanent `AUDIOFOCUS_GAIN`.
 */
internal fun resolveAndroidAudioSessionMode(
    transition: FfiUnifiedAudioTransition,
    explicitEffect: FfiUnifiedAudioEffect.ConfigureAudioSession? = transition.effects
        .filterIsInstance<FfiUnifiedAudioEffect.ConfigureAudioSession>()
        .lastOrNull(),
): AudioSessionMode {
    val requested = AudioSessionMode.fromFfi(explicitEffect?.mode ?: transition.sessionMode)
    val isIdle = transition.activeChannel == FfiAudioChannel.IDLE &&
        !transition.micActive &&
        transition.ambientMixer.tracks.none { it.playing }
    return if (requested == AudioSessionMode.PLAYBACK && isIdle) {
        AudioSessionMode.INACTIVE
    } else {
        requested
    }
}

/**
 * Returns `true` when [transition] actively requires Android OS audio focus (playing, buffering,
 * loading, Mushaf unpaused playback, word clip, an ambient sound that starts, or mic capture).
 *
 * Used to re-acquire `AUDIOFOCUS_GAIN` after a permanent `AUDIOFOCUS_LOSS` when playback later
 * resumes or starts even though Rust's `sessionMode` remained `PLAYBACK` (`R1-MAJOR-1`).
 */
internal fun transitionNeedsActiveAudioFocus(transition: FfiUnifiedAudioTransition): Boolean {
    if (transition.micActive) return true

    // 1. Explicit start/resume/play/load directives always require active OS audio focus.
    val hasStartOrResumeEffect = transition.effects.any { fx ->
        when (fx) {
            is FfiUnifiedAudioEffect.Coordinator -> when (fx.effect) {
                is FfiAudioEffect.LoadAndPlay,
                is FfiAudioEffect.Resume,
                -> true
                else -> false
            }
            is FfiUnifiedAudioEffect.MushafPlayer -> when (val me = fx.effect) {
                is FfiMushafPlayerEffect.LoadSurahAudio -> me.autoPlay && !transition.mushafState.paused
                is FfiMushafPlayerEffect.FetchTimestamps -> !transition.mushafState.paused
                FfiMushafPlayerEffect.ResumePlayer -> true
                else -> false
            }
            is FfiUnifiedAudioEffect.PlayWord -> true
            is FfiUnifiedAudioEffect.SetAmbientTrack -> fx.enabled && !transition.micActive
            else -> false
        }
    }
    if (hasStartOrResumeEffect) return true

    // 2. Pure pause/stop transitions (e.g. AUDIOFOCUS_LOSS / AUDIOFOCUS_LOSS_TRANSIENT teardown
    //    while another channel or ambient track is still stopping) must NEVER re-acquire focus.
    val hasPauseOrStopEffect = transition.effects.any { fx ->
        when (fx) {
            is FfiUnifiedAudioEffect.Coordinator -> when (fx.effect) {
                is FfiAudioEffect.Pause,
                is FfiAudioEffect.Stop,
                -> true
                else -> false
            }
            is FfiUnifiedAudioEffect.MushafPlayer -> when (fx.effect) {
                FfiMushafPlayerEffect.PausePlayer,
                FfiMushafPlayerEffect.StopPlayer,
                -> true
                else -> false
            }
            is FfiUnifiedAudioEffect.PauseChannel,
            FfiUnifiedAudioEffect.StopWord,
            FfiUnifiedAudioEffect.PauseAllAmbient,
            FfiUnifiedAudioEffect.StopAllAmbient,
            -> true
            else -> false
        }
    }
    if (hasPauseOrStopEffect) return false

    // 3. Fallback for effect-less snapshots.
    val status = transition.playbackState.status
    if (status == FfiPlaybackStatus.PLAYING ||
        status == FfiPlaybackStatus.BUFFERING ||
        status == FfiPlaybackStatus.LOADING
    ) {
        return true
    }
    if (transition.activeChannel == FfiAudioChannel.MUSHAF &&
        transition.mushafState.active &&
        !transition.mushafState.paused
    ) {
        return true
    }
    // Ambient sound starts through a SetAmbientTrack effect or with the recitation's own effects. Rust
    // counts it as playing while it only waits for a paused recitation, which needs no focus.
    return transition.activeChannel == FfiAudioChannel.WORD && transition.wordState != null
}

/**
 * Production Android [AudioFocusCoordinator] backed by [AudioManager]:
 * - [AudioSessionMode.PLAYBACK]: `AUDIOFOCUS_GAIN` with `USAGE_MEDIA` / `CONTENT_TYPE_SPEECH`.
 * - [AudioSessionMode.MIC_CAPTURE]: `AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE` with `USAGE_VOICE_COMMUNICATION` / `CONTENT_TYPE_SPEECH`.
 * - [AudioSessionMode.INACTIVE]: abandons audio focus cleanly.
 *
 * Compatible with `minSdk = 24` (uses `AudioFocusRequest` on API 26+ and legacy `AudioManager` focus APIs on API 24–25).
 * Sole OS `AudioManager` focus owner for the process (`ExoPlayer` runs with `handleAudioFocus = false`
 * so playback and mic capture never self-preempt).
 */
class AndroidAudioFocusCoordinator(
    context: Context,
) : AudioFocusCoordinator {

    private val audioManager: AudioManager? =
        context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager

    private val lock = Any()
    private var activeFocusRequestApi26: Any? = null
    private var legacyFocusActive: Boolean = false
    private var lastAppliedSeq: ULong = 0UL
    private val transitionListeners = CopyOnWriteArrayList<(FfiUnifiedAudioTransition) -> Unit>()

    private val _currentMode = MutableStateFlow(AudioSessionMode.INACTIVE)
    override val currentMode: StateFlow<AudioSessionMode> = _currentMode.asStateFlow()

    private val _hasAudioFocus = MutableStateFlow(false)
    override val hasAudioFocus: StateFlow<Boolean> = _hasAudioFocus.asStateFlow()

    private val _isFocusDelayed = MutableStateFlow(false)
    override val isFocusDelayed: StateFlow<Boolean> = _isFocusDelayed.asStateFlow()

    private val _isDucked = MutableStateFlow(false)
    override val isDucked: StateFlow<Boolean> = _isDucked.asStateFlow()

    private val _lastAppliedTransitionSeq = MutableStateFlow(0L)
    override val lastAppliedTransitionSeq: StateFlow<Long> = _lastAppliedTransitionSeq.asStateFlow()

    private val _events = MutableSharedFlow<AudioFocusEvent>(
        extraBufferCapacity = 32,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
    )
    override val events: SharedFlow<AudioFocusEvent> = _events.asSharedFlow()

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        val event = synchronized(lock) {
            when (focusChange) {
                AudioManager.AUDIOFOCUS_GAIN -> {
                    _isDucked.value = false
                    _isFocusDelayed.value = false
                    _hasAudioFocus.value = true
                    AudioFocusEvent.FocusGained
                }
                AudioManager.AUDIOFOCUS_LOSS -> {
                    _isDucked.value = false
                    _isFocusDelayed.value = false
                    _hasAudioFocus.value = false
                    AudioFocusEvent.FocusLost
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    _isDucked.value = false
                    _isFocusDelayed.value = false
                    _hasAudioFocus.value = false
                    AudioFocusEvent.FocusLostTransient
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    _isDucked.value = true
                    AudioFocusEvent.FocusLostTransientCanDuck
                }
                else -> null
            }
        }
        if (event != null) {
            _events.tryEmit(event)
        }
    }

    override fun applyMode(mode: AudioSessionMode): Boolean = synchronized(lock) {
        applyModeLocked(mode)
    }

    override fun applyTransition(transition: FfiUnifiedAudioTransition) {
        applyTransitionInternal(transition)
    }

    override fun applyOwnedTransition(transition: FfiUnifiedAudioTransition): Boolean =
        applyTransitionInternal(transition)

    private fun applyTransitionInternal(transition: FfiUnifiedAudioTransition): Boolean {
        val explicitEffect = transition.effects
            .filterIsInstance<FfiUnifiedAudioEffect.ConfigureAudioSession>()
            .lastOrNull()
        val targetMode = resolveAndroidAudioSessionMode(transition, explicitEffect)
        synchronized(lock) {
            val seq = transition.transitionSeq
            if (seq > 0UL) {
                if (seq <= lastAppliedSeq) {
                    return false
                }
                lastAppliedSeq = seq
                _lastAppliedTransitionSeq.value = seq.toLong()
            }
            val needsActiveFocus = targetMode != AudioSessionMode.INACTIVE &&
                transitionNeedsActiveAudioFocus(transition)
            val needsFocusRequest = when {
                targetMode == AudioSessionMode.INACTIVE ->
                    explicitEffect != null || _currentMode.value != AudioSessionMode.INACTIVE || _hasAudioFocus.value
                explicitEffect != null ->
                    true
                needsActiveFocus ->
                    _currentMode.value != targetMode || (!_hasAudioFocus.value && !_isFocusDelayed.value)
                else ->
                    false
            }
            if (needsFocusRequest) {
                applyModeLocked(targetMode)
            }
        }
        // Notify listeners strictly AFTER OS focus & currentMode update so StopRecitation
        // preemption listeners always observe the new PLAYBACK mode.
        for (listener in transitionListeners) {
            listener(transition)
        }
        return true
    }

    private fun applyModeLocked(mode: AudioSessionMode): Boolean {
        if (mode == AudioSessionMode.INACTIVE) {
            abandonFocusLocked()
            return true
        }
        val manager = audioManager
        if (manager == null) {
            _currentMode.value = mode
            _hasAudioFocus.value = true
            _isFocusDelayed.value = false
            _isDucked.value = false
            return true
        }
        if (_currentMode.value == mode && _hasAudioFocus.value) {
            return true
        }
        // Keep an active delayed focus request queued with the OS rather than abandoning
        // and losing queue position while waiting for deferred AUDIOFOCUS_GAIN (R2-MINOR-3).
        if (_currentMode.value == mode && _isFocusDelayed.value) {
            return false
        }

        // Release any previous focus request before acquiring the new gain/usage profile.
        abandonFocusLocked()

        val focusGain = when (mode) {
            AudioSessionMode.PLAYBACK -> AudioManager.AUDIOFOCUS_GAIN
            AudioSessionMode.MIC_CAPTURE -> AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE
            AudioSessionMode.INACTIVE -> return true
        }

        val focusResult = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = Api26FocusHelper.buildRequest(
                focusGain = focusGain,
                isMicCapture = mode == AudioSessionMode.MIC_CAPTURE,
                acceptsDelayed = mode == AudioSessionMode.PLAYBACK,
                listener = focusChangeListener,
            )
            activeFocusRequestApi26 = request
            Api26FocusHelper.request(manager, request)
        } else {
            @Suppress("DEPRECATION")
            val streamType = if (mode == AudioSessionMode.MIC_CAPTURE) {
                AudioManager.STREAM_VOICE_CALL
            } else {
                AudioManager.STREAM_MUSIC
            }
            legacyFocusActive = true
            @Suppress("DEPRECATION")
            manager.requestAudioFocus(focusChangeListener, streamType, focusGain)
        }

        val granted = focusResult == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        val delayed = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            mode == AudioSessionMode.PLAYBACK &&
            focusResult == AudioManager.AUDIOFOCUS_REQUEST_DELAYED
        if (!granted && !delayed) {
            // Request failed cleanly — do not retain a dead request handle.
            activeFocusRequestApi26 = null
            legacyFocusActive = false
        }

        _currentMode.value = mode
        _hasAudioFocus.value = granted
        _isFocusDelayed.value = delayed
        _isDucked.value = false
        return granted
    }

    override fun registerTransitionListener(
        listener: (FfiUnifiedAudioTransition) -> Unit,
    ): () -> Unit {
        transitionListeners.add(listener)
        return { transitionListeners.remove(listener) }
    }

    override fun notifyBecomingNoisy() {
        _events.tryEmit(AudioFocusEvent.BecomingNoisy)
    }

    override fun abandonFocus() {
        synchronized(lock) {
            abandonFocusLocked()
        }
    }

    /** Zero-reflection test seam invoking the live [focusChangeListener] directly in Robolectric tests. */
    internal fun dispatchFocusChangeForTest(focusChange: Int) {
        focusChangeListener.onAudioFocusChange(focusChange)
    }

    private fun abandonFocusLocked() {
        val manager = audioManager
        if (manager != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                activeFocusRequestApi26?.let { req ->
                    runCatching { Api26FocusHelper.abandon(manager, req) }
                }
                activeFocusRequestApi26 = null
            } else if (legacyFocusActive) {
                @Suppress("DEPRECATION")
                runCatching { manager.abandonAudioFocus(focusChangeListener) }
                legacyFocusActive = false
            }
        }
        _isDucked.value = false
        _isFocusDelayed.value = false
        _hasAudioFocus.value = false
        _currentMode.value = AudioSessionMode.INACTIVE
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private object Api26FocusHelper {
        fun buildRequest(
            focusGain: Int,
            isMicCapture: Boolean,
            acceptsDelayed: Boolean,
            listener: AudioManager.OnAudioFocusChangeListener,
        ): AudioFocusRequest {
            val attrs = AudioAttributes.Builder()
                .setUsage(
                    if (isMicCapture) {
                        AudioAttributes.USAGE_VOICE_COMMUNICATION
                    } else {
                        AudioAttributes.USAGE_MEDIA
                    },
                )
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            return AudioFocusRequest.Builder(focusGain)
                .setAudioAttributes(attrs)
                .setAcceptsDelayedFocusGain(acceptsDelayed)
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(listener)
                .build()
        }

        fun request(manager: AudioManager, request: AudioFocusRequest): Int =
            manager.requestAudioFocus(request)

        fun abandon(manager: AudioManager, request: Any) {
            if (request is AudioFocusRequest) {
                manager.abandonAudioFocusRequest(request)
            }
        }
    }
}

/** Deterministic in-memory [AudioFocusCoordinator] for pure-JVM unit tests. */
class NoOpAudioFocusCoordinator : AudioFocusCoordinator {
    private val lock = Any()
    private var lastAppliedSeq: ULong = 0UL
    private val transitionListeners = CopyOnWriteArrayList<(FfiUnifiedAudioTransition) -> Unit>()

    private val _currentMode = MutableStateFlow(AudioSessionMode.INACTIVE)
    override val currentMode: StateFlow<AudioSessionMode> = _currentMode.asStateFlow()

    private val _hasAudioFocus = MutableStateFlow(false)
    override val hasAudioFocus: StateFlow<Boolean> = _hasAudioFocus.asStateFlow()

    private val _isFocusDelayed = MutableStateFlow(false)
    override val isFocusDelayed: StateFlow<Boolean> = _isFocusDelayed.asStateFlow()

    private val _isDucked = MutableStateFlow(false)
    override val isDucked: StateFlow<Boolean> = _isDucked.asStateFlow()

    private val _lastAppliedTransitionSeq = MutableStateFlow(0L)
    override val lastAppliedTransitionSeq: StateFlow<Long> = _lastAppliedTransitionSeq.asStateFlow()

    private val _events = MutableSharedFlow<AudioFocusEvent>(
        extraBufferCapacity = 32,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
    )
    override val events: SharedFlow<AudioFocusEvent> = _events.asSharedFlow()

    override fun applyMode(mode: AudioSessionMode): Boolean = synchronized(lock) {
        _currentMode.value = mode
        _hasAudioFocus.value = mode != AudioSessionMode.INACTIVE
        _isFocusDelayed.value = false
        _isDucked.value = false
        true
    }

    override fun applyTransition(transition: FfiUnifiedAudioTransition) {
        applyTransitionInternal(transition)
    }

    override fun applyOwnedTransition(transition: FfiUnifiedAudioTransition): Boolean =
        applyTransitionInternal(transition)

    private fun applyTransitionInternal(transition: FfiUnifiedAudioTransition): Boolean {
        val explicitEffect = transition.effects
            .filterIsInstance<FfiUnifiedAudioEffect.ConfigureAudioSession>()
            .lastOrNull()
        val targetMode = resolveAndroidAudioSessionMode(transition, explicitEffect)
        synchronized(lock) {
            val seq = transition.transitionSeq
            if (seq > 0UL) {
                if (seq <= lastAppliedSeq) {
                    return false
                }
                lastAppliedSeq = seq
                _lastAppliedTransitionSeq.value = seq.toLong()
            }
            val needsActiveFocus = targetMode != AudioSessionMode.INACTIVE &&
                transitionNeedsActiveAudioFocus(transition)
            val needsFocusRequest = when {
                targetMode == AudioSessionMode.INACTIVE ->
                    explicitEffect != null || _currentMode.value != AudioSessionMode.INACTIVE || _hasAudioFocus.value
                explicitEffect != null ->
                    true
                needsActiveFocus ->
                    _currentMode.value != targetMode || (!_hasAudioFocus.value && !_isFocusDelayed.value)
                else ->
                    false
            }
            if (needsFocusRequest) {
                _currentMode.value = targetMode
                _hasAudioFocus.value = targetMode != AudioSessionMode.INACTIVE
                _isFocusDelayed.value = false
                _isDucked.value = false
            }
        }
        for (listener in transitionListeners) {
            listener(transition)
        }
        return true
    }

    override fun registerTransitionListener(
        listener: (FfiUnifiedAudioTransition) -> Unit,
    ): () -> Unit {
        transitionListeners.add(listener)
        return { transitionListeners.remove(listener) }
    }

    override fun notifyBecomingNoisy() {
        _events.tryEmit(AudioFocusEvent.BecomingNoisy)
    }

    override fun abandonFocus() {
        synchronized(lock) {
            _isDucked.value = false
            _isFocusDelayed.value = false
            _hasAudioFocus.value = false
            _currentMode.value = AudioSessionMode.INACTIVE
        }
    }

    fun emitTestEvent(event: AudioFocusEvent) {
        when (event) {
            AudioFocusEvent.FocusGained -> {
                _isDucked.value = false
                _isFocusDelayed.value = false
                _hasAudioFocus.value = true
            }
            AudioFocusEvent.FocusLost, AudioFocusEvent.FocusLostTransient -> {
                _isDucked.value = false
                _isFocusDelayed.value = false
                _hasAudioFocus.value = false
            }
            AudioFocusEvent.FocusLostTransientCanDuck -> {
                _isDucked.value = true
            }
            AudioFocusEvent.BecomingNoisy -> Unit
        }
        _events.tryEmit(event)
    }
}
