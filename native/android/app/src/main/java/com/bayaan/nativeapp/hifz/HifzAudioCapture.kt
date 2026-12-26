package com.bayaan.nativeapp.hifz

import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/** Result of attempting to start offline microphone capture. */
sealed interface AudioCaptureStartResult {
    data object Started : AudioCaptureStartResult

    /** Returned fail-closed when recitation is disabled on this build. */
    data object Unavailable : AudioCaptureStartResult

    data object PermissionDenied : AudioCaptureStartResult
    data class HardwareError(val message: String) : AudioCaptureStartResult
}

/** Platform audio-focus and stream lifecycle events emitted during capture. */
sealed interface AudioCaptureEvent {
    data object FocusLost : AudioCaptureEvent
    data object FocusLostTransient : AudioCaptureEvent
    data object FocusGained : AudioCaptureEvent
    data class StreamError(val message: String) : AudioCaptureEvent
    data object Stopped : AudioCaptureEvent
}

/**
 * Injectable 16 kHz mono packed Little-Endian `i16` PCM capture seam
 * (compile-time-selected via `PlatformAudioCaptureFactory.create(...)` or deterministic test fake).
 *
 * Emits raw packed Little-Endian [ByteArray] frames (`size % 2 == 0`) with ZERO `Short` boxing.
 */
interface AudioCaptureSource : AutoCloseable {
    val isCapturing: Boolean

    /**
     * `true` when this capture instance manages [com.bayaan.nativeapp.core.AudioFocusCoordinator]
     * or Rust `setMicActive` directly in standalone mode.
     *
     * When coordinated by [HifzRecitationController], capture MUST be created without standalone
     * session hooks (`managesAudioSession == false`) so [HifzRecitationController] remains the
     * unambiguous single owner of audio focus and `setMicActive`.
     */
    val managesAudioSession: Boolean
        get() = false

    fun hasPermission(): Boolean
    fun start(
        onFrameLe: (ByteArray) -> Unit,
        onError: (String) -> Unit,
        onEvent: (AudioCaptureEvent) -> Unit = {},
    ): AudioCaptureStartResult

    fun stop()
    override fun close() = stop()
}

/**
 * Pure-Kotlin fail-closed [AudioCaptureSource] compiled into default production Android builds
 * (`bayaanEnableAndroidRecitation=false`).
 *
 * Contains ZERO microphone API calls and ZERO audio permission references.
 */
object DisabledAudioCaptureSource : AudioCaptureSource, DefaultLifecycleObserver {
    override val isCapturing: Boolean = false

    override fun hasPermission(): Boolean = false

    override fun start(
        onFrameLe: (ByteArray) -> Unit,
        onError: (String) -> Unit,
        onEvent: (AudioCaptureEvent) -> Unit,
    ): AudioCaptureStartResult = AudioCaptureStartResult.Unavailable

    override fun stop() = Unit

    override fun close() = Unit

    override fun onStop(owner: LifecycleOwner) = Unit

    override fun onDestroy(owner: LifecycleOwner) = Unit
}

/**
 * Packs a primitive [ShortArray] of 16-bit PCM samples into contiguous Little-Endian bytes
 * (`samples.size * 2` bytes) with zero `Short` boxing.
 */
fun packPcm16Le(samples: ShortArray): ByteArray {
    val out = ByteArray(samples.size * 2)
    var offset = 0
    for (i in samples.indices) {
        val sample = samples[i].toInt()
        out[offset] = (sample and 0xFF).toByte()
        out[offset + 1] = ((sample ushr 8) and 0xFF).toByte()
        offset += 2
    }
    return out
}
