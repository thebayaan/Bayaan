package com.bayaan.nativeapp.hifz

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Process
import androidx.core.content.ContextCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Compile-time audio capture factory compiled ONLY into opt-in Android recitation builds
 * (`-PbayaanEnableAndroidRecitation=true`) alongside `src/recitationOptIn/AndroidManifest.xml`.
 *
 * Single-ownership rule (`R1-MAJOR-2` / Lock Hierarchy Rule 7):
 * - When capture is coordinated by [HifzRecitationController], pass `audioFocusCoordinator = null`
 *   and `onSetMicActive = null` so [HifzRecitationController] remains the sole owner of
 *   [AudioFocusCoordinator] (`AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE`), Rust `setMicActive(true/false)`
 *   (strictly outside `FfiHifzEngine` calls), focus interruptions, and `StopRecitation` preemption.
 * - [audioFocusCoordinator] and [onSetMicActive] exist strictly for standalone direct callers
 *   operating [AndroidAudioRecordCapture] outside [HifzRecitationController].
 */
object PlatformAudioCaptureFactory {
    /** `true` in opt-in builds where `RECORD_AUDIO` and [AndroidAudioRecordCapture] are enabled. */
    const val IS_OPT_IN_COMPILED: Boolean = true

    fun create(
        context: Context,
        audioFocusCoordinator: AudioFocusCoordinator? = null,
        onSetMicActive: ((Boolean) -> FfiUnifiedAudioTransition?)? = null,
        isRecitationAvailable: () -> Boolean = { RecitationAvailability.isRecitationAvailable },
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    ): AudioCaptureSource = AndroidAudioRecordCapture(
        context = context,
        audioFocusCoordinator = audioFocusCoordinator,
        onSetMicActive = onSetMicActive,
        isRecitationAvailable = isRecitationAvailable,
        ioDispatcher = ioDispatcher,
    )
}

/**
 * Internal zero-reflection hardware recorder seam wrapping Android's [AudioRecord] in production
 * while enabling deterministic concurrency/lifecycle verification in opt-in unit tests.
 */
internal interface PcmRecorderHandle {
    fun startRecording()
    fun read(buffer: ByteArray, offset: Int, size: Int): Int
    fun stop()
    fun release()
}

private class AndroidHardwarePcmRecorder(
    private val audioRecord: AudioRecord,
) : PcmRecorderHandle {
    override fun startRecording() {
        audioRecord.startRecording()
        // Refused by the system (a call or another app has the microphone), it does not throw.
        check(audioRecord.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "Microphone is in use" }
    }

    override fun read(buffer: ByteArray, offset: Int, size: Int): Int =
        audioRecord.read(buffer, offset, size)

    override fun stop() {
        if (audioRecord.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
            audioRecord.stop()
        }
    }

    override fun release() {
        try {
            if (audioRecord.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                audioRecord.stop()
            }
        } catch (_: Throwable) {
            // Already stopped or released.
        }
        audioRecord.release()
    }
}

/**
 * Low-latency 16 kHz mono `PCM_16BIT` [AudioRecord] capture manager (opt-in builds ONLY):
 * - Guarded fail-closed by [RecitationAvailability.isRecitationAvailable].
 * - Reads directly into a packed Little-Endian [ByteArray] (`3,200` bytes = 100 ms @ 16 kHz)
 *   with ZERO `ShortArray` intermediate copy and ZERO short-list boxing.
 * - Strictly owns each [AudioRecord] instance per generation: [stop] unblocks `read()` strictly
 *   via `AudioRecord.stop()` (NEVER calling `AudioRecord.release()` concurrently with `read()`),
 *   and `release()` executes strictly once after `read()` returns via the session's `finally` /
 *   `invokeOnCompletion` handoff.
 * - Generation-guards all `readerJob` cleanup so a stopping session can NEVER clobber a newly
 *   restarted capture session (e.g. `retryPractice` or mode switching).
 * - Optional standalone [audioFocusCoordinator] (`AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE` via
 *   [AudioSessionMode.MIC_CAPTURE]) and [onSetMicActive] hooks are strictly standalone-only and
 *   superseded-safe; when driven by [HifzRecitationController], leave both `null`.
 * - Implements [DefaultLifecycleObserver] so moving the app to the background immediately stops
 *   recording and releases the microphone.
 */
class AndroidAudioRecordCapture internal constructor(
    private val context: Context,
    private val audioFocusCoordinator: AudioFocusCoordinator?,
    private val onSetMicActive: ((Boolean) -> FfiUnifiedAudioTransition?)?,
    private val isRecitationAvailable: () -> Boolean,
    private val ioDispatcher: CoroutineDispatcher,
    private val permissionChecker: () -> Boolean,
    private val minBufferBytesProvider: () -> Int,
    private val recorderFactory: (bufferBytes: Int) -> PcmRecorderHandle?,
) : AudioCaptureSource, DefaultLifecycleObserver {

    constructor(
        context: Context,
        audioFocusCoordinator: AudioFocusCoordinator? = null,
        onSetMicActive: ((Boolean) -> FfiUnifiedAudioTransition?)? = null,
        isRecitationAvailable: () -> Boolean = { RecitationAvailability.isRecitationAvailable },
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    ) : this(
        context = context,
        audioFocusCoordinator = audioFocusCoordinator,
        onSetMicActive = onSetMicActive,
        isRecitationAvailable = isRecitationAvailable,
        ioDispatcher = ioDispatcher,
        permissionChecker = {
            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
        },
        minBufferBytesProvider = {
            AudioRecord.getMinBufferSize(SAMPLE_RATE_HZ, CHANNEL_CONFIG, AUDIO_FORMAT)
        },
        recorderFactory = { bufferBytes -> createHardwareRecorder(bufferBytes) },
    )

    private class CaptureSession(
        val generation: Long,
        val recorder: PcmRecorderHandle,
        val onEvent: (AudioCaptureEvent) -> Unit,
        val stopped: AtomicBoolean = AtomicBoolean(false),
        val released: AtomicBoolean = AtomicBoolean(false),
        @Volatile var readerJob: Job? = null,
        @Volatile var focusEventsJob: Job? = null,
    )

    companion object {
        const val SAMPLE_RATE_HZ: Int = 16_000
        const val BYTES_PER_SAMPLE: Int = 2
        const val FRAME_SAMPLES: Int = 1_600 // 100 ms @ 16 kHz
        const val FRAME_BYTES: Int = FRAME_SAMPLES * BYTES_PER_SAMPLE // 3,200 bytes
        private const val MAX_EMPTY_READS: Int = 10
        private const val EMPTY_READ_PAUSE_MS: Long = 50L
        private const val CHANNEL_CONFIG: Int = AudioFormat.CHANNEL_IN_MONO
        private const val AUDIO_FORMAT: Int = AudioFormat.ENCODING_PCM_16BIT
        private val NATIVE_IS_BIG_ENDIAN: Boolean = ByteOrder.nativeOrder() == ByteOrder.BIG_ENDIAN

        @SuppressLint("MissingPermission")
        private fun createHardwareRecorder(bufferBytes: Int): PcmRecorderHandle? {
            val sources = intArrayOf(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.MIC,
            )
            for (source in sources) {
                val candidate = try {
                    AudioRecord(source, SAMPLE_RATE_HZ, CHANNEL_CONFIG, AUDIO_FORMAT, bufferBytes)
                } catch (_: Throwable) {
                    null
                }
                if (candidate != null && candidate.state == AudioRecord.STATE_INITIALIZED) {
                    return AndroidHardwarePcmRecorder(candidate)
                }
                if (candidate != null) {
                    try {
                        candidate.release()
                    } catch (_: Throwable) {
                        // Best-effort cleanup of uninitialized AudioRecord.
                    }
                }
            }
            return null
        }
    }

    private val stateLock = Any()
    private val standaloneSessionGen = AtomicLong(0L)
    private val scope = CoroutineScope(SupervisorJob() + ioDispatcher)

    private var closed: Boolean = false
    private var startingGeneration: Long = 0L
    private var sessionGeneration: Long = 0L

    @Volatile
    private var activeSession: CaptureSession? = null

    override val isCapturing: Boolean
        get() = activeSession?.let { !it.stopped.get() } == true

    override val managesAudioSession: Boolean
        get() = audioFocusCoordinator != null || onSetMicActive != null

    override fun hasPermission(): Boolean {
        if (!isRecitationAvailable()) return false
        return permissionChecker()
    }

    @SuppressLint("MissingPermission")
    override fun start(
        onFrameLe: (ByteArray) -> Unit,
        onError: (String) -> Unit,
        onEvent: (AudioCaptureEvent) -> Unit,
    ): AudioCaptureStartResult {
        if (!isRecitationAvailable()) {
            return AudioCaptureStartResult.Unavailable
        }
        if (!hasPermission()) {
            return AudioCaptureStartResult.PermissionDenied
        }

        val gen: Long = synchronized(stateLock) {
            if (closed) return AudioCaptureStartResult.Unavailable
            if (activeSession != null) return AudioCaptureStartResult.Started
            if (startingGeneration != 0L) {
                return if (startingGeneration == sessionGeneration) {
                    AudioCaptureStartResult.Started
                } else {
                    AudioCaptureStartResult.HardwareError("Previous capture start is still stopping")
                }
            }
            sessionGeneration += 1L
            startingGeneration = sessionGeneration
            sessionGeneration
        }

        var handedOffToActive = false
        try {
            val minBufBytes = minBufferBytesProvider()
            if (minBufBytes <= 0) {
                return AudioCaptureStartResult.HardwareError("16 kHz mono PCM unsupported on this device")
            }
            // Buffer at least 400 ms (4 frames) so brief GC pauses on low-RAM phones never drop audio.
            val bufferBytes = maxOf(minBufBytes * 2, FRAME_BYTES * 4)

            val recorder = recorderFactory(bufferBytes)
                ?: return AudioCaptureStartResult.HardwareError("Unable to initialize microphone")

            val session = CaptureSession(
                generation = gen,
                recorder = recorder,
                onEvent = onEvent,
            )

            // Bail early if stop() or close() arrived while recorderFactory was running, before
            // touching OS audio focus or starting hardware capture.
            val abortedBeforeRecord: Boolean
            val closedBeforeRecord: Boolean
            synchronized(stateLock) {
                abortedBeforeRecord = closed || sessionGeneration != gen
                closedBeforeRecord = closed
            }
            if (abortedBeforeRecord) {
                session.stopped.set(true)
                releaseRecorderOnce(session)
                return if (closedBeforeRecord) {
                    AudioCaptureStartResult.Unavailable
                } else {
                    AudioCaptureStartResult.HardwareError("Capture stopped during start")
                }
            }

            try {
                acquireStandaloneAudioSession(gen)
                recorder.startRecording()
            } catch (_: SecurityException) {
                releaseRecorderOnce(session)
                releaseStandaloneAudioSession(gen)
                return AudioCaptureStartResult.PermissionDenied
            } catch (e: Throwable) {
                releaseRecorderOnce(session)
                releaseStandaloneAudioSession(gen)
                return AudioCaptureStartResult.HardwareError(e.message ?: "AudioRecord start failed")
            }

            var abortedByStopOrClose = false
            var wasClosed = false
            synchronized(stateLock) {
                if (closed || sessionGeneration != gen) {
                    abortedByStopOrClose = true
                    wasClosed = closed
                } else {
                    activeSession = session
                    if (startingGeneration == gen) {
                        startingGeneration = 0L
                    }
                    handedOffToActive = true
                    session.focusEventsJob = launchStandaloneFocusObserver(session)
                    val job = scope.launch {
                        runReaderLoop(session, onFrameLe, onError)
                    }
                    session.readerJob = job
                    // Fallback single-release guarantee if readerJob is cancelled before its body enters.
                    job.invokeOnCompletion {
                        releaseRecorderOnce(session)
                    }
                }
            }

            if (abortedByStopOrClose) {
                session.stopped.set(true)
                stopRecorderQuietly(session.recorder)
                releaseRecorderOnce(session)
                releaseStandaloneAudioSession(gen)
                return if (wasClosed) {
                    AudioCaptureStartResult.Unavailable
                } else {
                    AudioCaptureStartResult.HardwareError("Capture stopped during start")
                }
            }

            return AudioCaptureStartResult.Started
        } finally {
            if (!handedOffToActive) {
                synchronized(stateLock) {
                    if (startingGeneration == gen) {
                        startingGeneration = 0L
                    }
                }
            }
        }
    }

    override fun stop() {
        val sessionToStop: CaptureSession?
        val focusJobToCancel: Job?
        val readerJobToCancel: Job?
        synchronized(stateLock) {
            sessionGeneration += 1L
            sessionToStop = activeSession
            activeSession = null
            focusJobToCancel = sessionToStop?.focusEventsJob
            sessionToStop?.focusEventsJob = null
            readerJobToCancel = sessionToStop?.readerJob
        }
        if (sessionToStop != null) {
            sessionToStop.stopped.set(true)
            focusJobToCancel?.cancel()
            // Unblock native AudioRecord.read() strictly via stop() — NEVER call release() here
            // while readerJob may still be inside read(). readerJob's finally / invokeOnCompletion
            // invokes releaseRecorderOnce(session) strictly once after read() returns.
            stopRecorderQuietly(sessionToStop.recorder)
            readerJobToCancel?.cancel()
            releaseStandaloneAudioSession(sessionToStop.generation)
        }
    }

    override fun close() {
        val sessionToStop: CaptureSession?
        val focusJobToCancel: Job?
        val readerJobToCancel: Job?
        synchronized(stateLock) {
            closed = true
            sessionGeneration += 1L
            sessionToStop = activeSession
            activeSession = null
            focusJobToCancel = sessionToStop?.focusEventsJob
            sessionToStop?.focusEventsJob = null
            readerJobToCancel = sessionToStop?.readerJob
        }
        if (sessionToStop != null) {
            sessionToStop.stopped.set(true)
            focusJobToCancel?.cancel()
            stopRecorderQuietly(sessionToStop.recorder)
            readerJobToCancel?.cancel()
            releaseStandaloneAudioSession(sessionToStop.generation)
        }
        scope.cancel()
    }

    override fun onStop(owner: LifecycleOwner) {
        stop()
    }

    override fun onDestroy(owner: LifecycleOwner) {
        close()
    }

    private suspend fun runReaderLoop(
        session: CaptureSession,
        onFrameLe: (ByteArray) -> Unit,
        onError: (String) -> Unit,
    ) {
        try {
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            } catch (_: Throwable) {
                // Best-effort thread priority hint.
            }
            val readBuf = ByteArray(FRAME_BYTES)
            var carryLen = 0
            var emptyReads = 0
            while (currentCoroutineContext().isActive && !session.stopped.get()) {
                val bytesRead = try {
                    session.recorder.read(readBuf, carryLen, readBuf.size - carryLen)
                } catch (ce: CancellationException) {
                    throw ce
                } catch (e: Throwable) {
                    if (!session.stopped.get()) {
                        val msg = e.message ?: "Microphone read error"
                        session.onEvent(AudioCaptureEvent.StreamError(msg))
                        onError(msg)
                    }
                    break
                }
                if (session.stopped.get()) break
                when {
                    bytesRead > 0 -> {
                        emptyReads = 0
                        val totalBytes = carryLen + bytesRead
                        val evenBytes = totalBytes and 1.inv()
                        if (evenBytes > 0) {
                            val frameLe = readBuf.copyOf(evenBytes)
                            if (NATIVE_IS_BIG_ENDIAN) {
                                swapBytes16InPlace(frameLe)
                            }
                            if (!session.stopped.get()) {
                                onFrameLe(frameLe)
                            }
                        }
                        val remainder = totalBytes - evenBytes
                        if (remainder == 1) {
                            readBuf[0] = readBuf[evenBytes]
                            carryLen = 1
                        } else {
                            carryLen = 0
                        }
                    }
                    // A recorder that stopped by itself returns at once with nothing.
                    bytesRead == 0 && ++emptyReads < MAX_EMPTY_READS -> delay(EMPTY_READ_PAUSE_MS)
                    else -> {
                        if (!session.stopped.get()) {
                            val msg = "Microphone stream interrupted (code $bytesRead)"
                            session.onEvent(AudioCaptureEvent.StreamError(msg))
                            onError(msg)
                        }
                        break
                    }
                }
            }
        } finally {
            // Exclusively release this session's native AudioRecord strictly AFTER read() exits.
            releaseRecorderOnce(session)

            // Guard all shared state, audio session, and Stopped event mutations on matching
            // session generation so a stopping session NEVER clobbers a restarted session.
            var focusJobToCancel: Job? = null
            val isCurrentGeneration = synchronized(stateLock) {
                if (activeSession === session && sessionGeneration == session.generation) {
                    activeSession = null
                    focusJobToCancel = session.focusEventsJob
                    session.focusEventsJob = null
                    true
                } else {
                    false
                }
            }
            if (isCurrentGeneration) {
                session.stopped.set(true)
                focusJobToCancel?.cancel()
                releaseStandaloneAudioSession(session.generation)
                session.onEvent(AudioCaptureEvent.Stopped)
            }
        }
    }

    private fun launchStandaloneFocusObserver(session: CaptureSession): Job? {
        val coordinator = audioFocusCoordinator ?: return null
        return scope.launch {
            coordinator.events.collect { event ->
                if (session.stopped.get() || activeSession !== session) return@collect
                when (event) {
                    AudioFocusEvent.FocusLost -> session.onEvent(AudioCaptureEvent.FocusLost)
                    AudioFocusEvent.FocusLostTransient -> session.onEvent(AudioCaptureEvent.FocusLostTransient)
                    AudioFocusEvent.FocusGained -> session.onEvent(AudioCaptureEvent.FocusGained)
                    AudioFocusEvent.FocusLostTransientCanDuck,
                    AudioFocusEvent.BecomingNoisy,
                    -> Unit
                }
            }
        }
    }

    private fun acquireStandaloneAudioSession(generation: Long) {
        if (!managesAudioSession) return
        if (!standaloneSessionGen.compareAndSet(0L, generation)) return
        try {
            val transition = onSetMicActive?.invoke(true)
            if (transition != null) {
                audioFocusCoordinator?.applyTransition(transition)
            }
            if (audioFocusCoordinator != null &&
                audioFocusCoordinator.currentMode.value != AudioSessionMode.MIC_CAPTURE
            ) {
                audioFocusCoordinator.applyMode(AudioSessionMode.MIC_CAPTURE)
            }
        } catch (t: Throwable) {
            standaloneSessionGen.compareAndSet(generation, 0L)
            throw t
        }
    }

    private fun releaseStandaloneAudioSession(generation: Long) {
        if (!standaloneSessionGen.compareAndSet(generation, 0L)) return
        val coordinator = audioFocusCoordinator
        // Superseded-safe: if playback or another channel has already preempted AudioFocusCoordinator
        // out of MIC_CAPTURE, do NOT invoke onSetMicActive(false) or abandonFocus() and clobber it.
        if (coordinator != null && coordinator.currentMode.value != AudioSessionMode.MIC_CAPTURE) {
            return
        }
        val transition = try {
            onSetMicActive?.invoke(false)
        } catch (_: Throwable) {
            null
        }
        if (transition != null) {
            try {
                coordinator?.applyTransition(transition)
            } catch (_: Throwable) {
                // Best-effort transition cleanup.
            }
        } else if (coordinator?.currentMode?.value == AudioSessionMode.MIC_CAPTURE) {
            try {
                coordinator.abandonFocus()
            } catch (_: Throwable) {
                // Best-effort focus abandon.
            }
        }
    }

    private fun stopRecorderQuietly(recorder: PcmRecorderHandle) {
        try {
            recorder.stop()
        } catch (_: Throwable) {
            // Already stopped or not recording.
        }
    }

    private fun releaseRecorderOnce(session: CaptureSession) {
        if (!session.released.compareAndSet(false, true)) return
        try {
            session.recorder.release()
        } catch (_: Throwable) {
            // Best-effort release.
        }
    }

    private fun swapBytes16InPlace(bytes: ByteArray) {
        var i = 0
        while (i + 1 < bytes.size) {
            val tmp = bytes[i]
            bytes[i] = bytes[i + 1]
            bytes[i + 1] = tmp
            i += 2
        }
    }
}
