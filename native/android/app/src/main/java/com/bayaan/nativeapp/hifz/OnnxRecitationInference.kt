package com.bayaan.nativeapp.hifz

import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Exact tensor dimensions, I/O names, and idle-eviction timing constants matching
 * Tilawa v1 (`c16-l128`) and 2-pass `secondLook` (`quran-asr-small.int8.onnx`).
 */
object TilawaTensorSpec {
    const val SAMPLE_RATE: Int = 16_000
    const val PCM_BYTES_PER_SAMPLE: Int = 2
    const val FRAME_SAMPLES: Int = 1_600 // 100 ms @ 16 kHz
    const val FRAME_PCM_LE_BYTES: Int = FRAME_SAMPLES * PCM_BYTES_PER_SAMPLE // 3,200 bytes
    const val FBANK_MELS: Int = 80
    const val FLOAT_BYTES: Int = 4
    const val TILAWA_WINDOW_FRAMES: Int = 45
    const val TILAWA_SHIFT_FRAMES: Int = 32
    const val TILAWA_WINDOW_FLOATS: Int = TILAWA_WINDOW_FRAMES * FBANK_MELS // 3,600 floats
    const val TILAWA_WINDOW_BYTES: Int = TILAWA_WINDOW_FLOATS * FLOAT_BYTES // 14,400 bytes
    const val TILAWA_VOCAB_SIZE: Int = 38
    const val JUDGE_VOCAB_SIZE: Int = 31

    const val TILAWA_INPUT_X: String = "x"
    const val TILAWA_OUTPUT_LOG_PROBS: String = "log_probs"
    const val JUDGE_INPUT_X: String = "x"
    const val JUDGE_INPUT_LENS: String = "x_lens"
    const val JUDGE_OUTPUT_LOG_PROBS: String = "log_probs"
    const val JUDGE_OUTPUT_LENS: String = "log_probs_len"

    /** Default 5-minute idle ORT session eviction window (`300_000` ms). */
    const val DEFAULT_IDLE_UNLOAD_MS: Long = 300_000L

    /** Shorter 60-second idle ORT eviction window after leaving Mushaf (`LEAVE_MUSHAF_UNLOAD_MS`). */
    const val LEAVE_MUSHAF_UNLOAD_MS: Long = 60_000L

    /** Required packed Little-Endian `f32` byte length for `windowCount` Tilawa windows. */
    fun tilawaBatchBytes(windowCount: Int): Int =
        if (windowCount <= 0) 0 else windowCount * TILAWA_WINDOW_BYTES

    /** Required packed Little-Endian `f32` byte length for `frames` Judge fbank frames (`[1, frames, 80]`). */
    fun judgeFeatureBytes(frames: Int): Int =
        if (frames <= 0) 0 else frames * FBANK_MELS * FLOAT_BYTES
}

/**
 * Budget-phone-tuned ONNX Runtime options for opt-in recitation builds
 * (`-PbayaanEnableAndroidRecitation=true`).
 *
 * - Tilawa streaming Zipformer: intra-op threads clamped to `1..2`, XNNPACK enabled by default.
 * - Second-look judge (`quran-asr-small`): pinned strictly to CPU EP, `1` intra/inter thread,
 *   CPU memory arena disabled, and memory pattern optimization disabled (~11 MB peak RSS savings).
 * - Independent Tilawa and Judge mutexes ensure the 36 MB judge NEVER blocks real-time streaming.
 */
data class OnnxInferenceConfig(
    /** Thread cap for Tilawa streaming inference (hard-clamped to `1..2`). */
    val tilawaThreads: Int = 2,
    /** Thread cap for the optional `quran-asr-small` judge (`1` is fastest & lowest-RAM). */
    val judgeThreads: Int = 1,
    /** Enable NNAPI execution provider for Tilawa when supported (CPU/XNNPACK is default). */
    val useNnapi: Boolean = false,
    /** Enable XNNPACK execution provider for Tilawa when supported by the opt-in ORT AAR. */
    val useXnnpack: Boolean = true,
    /** Disable ORT CPU arena so idle/peak RAM stays low on 2 GB devices. */
    val enableCpuMemArena: Boolean = false,
    /** Disable ORT memory pattern pre-allocation to avoid RSS spikes on variable-length judge crops. */
    val enableMemPattern: Boolean = false,
    /** Expected Tilawa CTC vocabulary dimension (`38`). */
    val tilawaVocabSize: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
    /** Idle eviction timeout in milliseconds (`300_000` ms = 5 minutes). */
    val idleUnloadMs: Long = TilawaTensorSpec.DEFAULT_IDLE_UNLOAD_MS,
) {
    val safeTilawaThreads: Int
        get() = tilawaThreads.coerceIn(1, 2)

    val safeJudgeThreads: Int
        get() = judgeThreads.coerceIn(1, 1)
}

/**
 * Packed Little-Endian `f32` Tilawa CTC log-probabilities (`[frames, vocab]`) returned directly
 * from ONNX Runtime for zero-boxing submission to Rust `FfiHifzEngine.feedCtcLogitsLe*`.
 */
data class TilawaLogitsLe(
    val logitsF32Le: ByteArray,
    val frames: Int,
    val vocab: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is TilawaLogitsLe) return false
        return frames == other.frames &&
            vocab == other.vocab &&
            logitsF32Le.contentEquals(other.logitsF32Le)
    }

    override fun hashCode(): Int {
        var result = frames
        result = 31 * result + vocab
        result = 31 * result + logitsF32Le.contentHashCode()
        return result
    }
}

/**
 * Packed Little-Endian `f32` second-look judge log-probabilities (`[frames, 31]`) returned directly
 * from ONNX Runtime for zero-boxing submission to Rust `FfiHifzEngine.submitJudgeLogits*Le`.
 */
data class JudgeLogitsLe(
    val logProbsF32Le: ByteArray,
    val frames: Int,
    val vocab: Int = TilawaTensorSpec.JUDGE_VOCAB_SIZE,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is JudgeLogitsLe) return false
        return frames == other.frames &&
            vocab == other.vocab &&
            logProbsF32Le.contentEquals(other.logProbsF32Le)
    }

    override fun hashCode(): Int {
        var result = frames
        result = 31 * result + vocab
        result = 31 * result + logProbsF32Le.contentHashCode()
        return result
    }
}

/**
 * Compile-time-selected packed Little-Endian neural inference backend contract.
 *
 * Concrete implementations live in build-flag-selected sourceSets created by
 * `PlatformRecitationInferenceFactory.create(...)`:
 * - Default production Release (`bayaanEnableAndroidRecitation=false`, `src/recitationOff/`):
 *   returns a disabled no-op backend with ZERO ONNX Runtime imports and ZERO native `.so` bloat.
 * - Opt-in recitation build (`-PbayaanEnableAndroidRecitation=true`, `src/recitationOptIn/`):
 *   direct ONNX Runtime `OrtEnvironment` / `OrtSession` implementation with ZERO Java reflection,
 *   independent Tilawa & Judge locks, CPU 1-thread no-arena Judge, direct Little-Endian
 *   `FloatBuffer` views, and 5-minute idle session eviction.
 */
interface RecitationInferenceBackend : AutoCloseable {
    /** Whether ONNX Runtime inference is compiled into this build (`false` in production Release). */
    val isAvailable: Boolean
    val isTilawaLoaded: Boolean
    val isJudgeLoaded: Boolean

    /** Loads Tilawa streaming Zipformer ONNX session under an independent Tilawa lock. */
    fun loadTilawa(
        modelPath: String,
        config: OnnxInferenceConfig = OnnxInferenceConfig(),
    ): Boolean

    /** Zeroes all streaming Zipformer state tensors for a fresh recitation take. */
    fun resetTilawaStates()

    /**
     * Infers `[frames, 38]` packed Little-Endian `f32` CTC log-probabilities from
     * `[windowCount, 45, 80]` packed Little-Endian `f32` fbank windows emitted by Rust
     * `FfiHifzEngine`, updating streaming Zipformer states with zero float-list boxing.
     */
    fun inferTilawaLe(
        fbankWindowsF32Le: ByteArray,
        windowCount: Int,
    ): TilawaLogitsLe?

    /**
     * Loads `quran-asr-small` second-look judge session under an independent Judge lock
     * (pinned strictly to CPU EP, 1 intra/inter thread, no CPU memory arena / no memory pattern).
     */
    fun loadJudge(
        modelPath: String,
        config: OnnxInferenceConfig = OnnxInferenceConfig(),
    ): Boolean

    /**
     * Infers `[outputFrames, 31]` packed Little-Endian `f32` judge log-probabilities from
     * `[1, frames, 80]` packed Little-Endian `f32` fbank features emitted by Rust
     * `FfiHifzEngine` with zero float-list boxing.
     */
    fun inferJudgeLe(
        fbankFeaturesF32Le: ByteArray,
        frames: Int,
    ): JudgeLogitsLe?

    /** Schedules idle session eviction (default 5 minutes; 60 s after leaving Mushaf). */
    fun scheduleIdleUnload(afterMs: Long = DEFAULT_IDLE_UNLOAD_MS) {}

    /** Immediately unloads idle sessions in response to OS memory pressure (`onTrimMemory`). */
    fun handleMemoryPressure() {}

    override fun close()

    companion object {
        /** Default 5-minute idle ORT session eviction window (`300_000` ms). */
        const val DEFAULT_IDLE_UNLOAD_MS: Long = TilawaTensorSpec.DEFAULT_IDLE_UNLOAD_MS

        /** Shorter 60-second idle ORT eviction window after leaving Mushaf (`LEAVE_MUSHAF_UNLOAD_MS`). */
        const val LEAVE_MUSHAF_UNLOAD_MS: Long = TilawaTensorSpec.LEAVE_MUSHAF_UNLOAD_MS
    }
}

/**
 * Pure-Kotlin fail-closed [RecitationInferenceBackend] used when Android recitation is disabled
 * (`RECITATION_AVAILABLE = false`) and as a baseline for tests.
 *
 * Contains ZERO Java reflection and ZERO ONNX Runtime references.
 */
object DisabledRecitationInferenceBackend : RecitationInferenceBackend {
    override val isAvailable: Boolean = false
    override val isTilawaLoaded: Boolean = false
    override val isJudgeLoaded: Boolean = false

    override fun loadTilawa(modelPath: String, config: OnnxInferenceConfig): Boolean = false

    override fun resetTilawaStates() = Unit

    override fun inferTilawaLe(fbankWindowsF32Le: ByteArray, windowCount: Int): TilawaLogitsLe? = null

    override fun loadJudge(modelPath: String, config: OnnxInferenceConfig): Boolean = false

    override fun inferJudgeLe(fbankFeaturesF32Le: ByteArray, frames: Int): JudgeLogitsLe? = null

    override fun scheduleIdleUnload(afterMs: Long) = Unit

    override fun handleMemoryPressure() = Unit

    override fun close() = Unit
}

/**
 * Generation-guarded daemon idle-unload timer shared by opt-in ORT inference sessions
 * (default 5-minute window / 60-second leave-Mushaf eviction matching iOS `BayaanOrtBridge.mm`).
 *
 * Lock isolation invariant:
 * - [lock] guards ONLY [generation], [future], and [ownedExecutor].
 * - [onUnload] is ALWAYS invoked strictly outside [lock] so downstream Tilawa/Judge locks
 *   can never deadlock with timer rescheduling or cancellation.
 */
internal class RecitationIdleUnloadTimer(
    private val onUnload: () -> Unit,
    private val externalScheduler: ScheduledExecutorService? = null,
) : AutoCloseable {

    private val lock = Any()
    private var ownedExecutor: ScheduledExecutorService? = null
    private var future: ScheduledFuture<*>? = null
    private var generation: Long = 0L

    @Volatile
    private var closed: Boolean = false

    fun schedule(afterMs: Long) {
        val clamped = afterMs.coerceAtLeast(0L)
        val previous: ScheduledFuture<*>?
        synchronized(lock) {
            previous = future
            future = null
            generation += 1L
            val gen = generation
            if (!closed && clamped > 0L) {
                val exec = externalScheduler ?: ownedExecutor ?: Executors.newSingleThreadScheduledExecutor { r ->
                    Thread(r, "bayaan-ort-idle-unload").apply {
                        isDaemon = true
                    }
                }.also { ownedExecutor = it }
                if (!exec.isShutdown) {
                    future = exec.schedule(
                        { onTimerFired(gen) },
                        clamped,
                        TimeUnit.MILLISECONDS,
                    )
                }
            }
        }
        previous?.cancel(false)
    }

    fun cancel() {
        val previous: ScheduledFuture<*>?
        synchronized(lock) {
            generation += 1L
            previous = future
            future = null
        }
        previous?.cancel(false)
    }

    fun hasScheduled(): Boolean = synchronized(lock) {
        future?.let { !it.isDone && !it.isCancelled } == true
    }

    override fun close() {
        closed = true
        val previous: ScheduledFuture<*>?
        val executorToShutdown: ScheduledExecutorService?
        synchronized(lock) {
            generation += 1L
            previous = future
            future = null
            executorToShutdown = ownedExecutor
            ownedExecutor = null
        }
        previous?.cancel(false)
        executorToShutdown?.shutdownNow()
    }

    private fun onTimerFired(firedGeneration: Long) {
        val matched = synchronized(lock) {
            if (!closed && generation == firedGeneration) {
                future = null
                true
            } else {
                false
            }
        }
        if (matched) {
            onUnload()
        }
    }
}
