package com.bayaan.nativeapp.hifz

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtException
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ScheduledExecutorService

/**
 * Compile-time factory compiled ONLY into opt-in Android recitation builds
 * (`-PbayaanEnableAndroidRecitation=true`).
 *
 * Binds directly against `com.microsoft.onnxruntime:onnxruntime-android:1.24.3` with ZERO
 * Java reflection, strictly isolated dual locks (`tilawaLock` & `judgeLock`), CPU-only 1-thread
 * no-arena `quran-asr-small` Judge, direct packed Little-Endian `ByteBuffer` I/O, and automatic
 * 5-minute idle unload matching iOS M3 (`BayaanOrtBridge.mm`).
 */
object PlatformRecitationInferenceFactory {
    /** `true` in opt-in recitation builds where `onnxruntime-android:1.24.3` is on the classpath. */
    const val IS_OPT_IN_COMPILED: Boolean = true

    fun create(
        config: OnnxInferenceConfig = OnnxInferenceConfig(),
    ): RecitationInferenceBackend = DirectOnnxRecitationInferenceBackend(
        initialIdleUnloadMs = config.idleUnloadMs,
    )

    fun create(
        idleUnloadMs: Long,
    ): RecitationInferenceBackend = DirectOnnxRecitationInferenceBackend(
        initialIdleUnloadMs = idleUnloadMs,
    )
}

/**
 * Direct `ai.onnxruntime` implementation of [RecitationInferenceBackend] (ZERO reflection).
 *
 * Lock isolation invariant (`ADR-005` / iOS `BayaanOrtBridge.mm` parity):
 * - [tilawaLock] guards exclusively the streaming Zipformer Tilawa session & state buffers.
 * - [judgeLock] guards exclusively the 36 MB `quran-asr-small` second-look Judge session.
 * - [timerLock] guards exclusively the 5-minute idle-unload scheduler.
 * - None of the three locks is ever nested inside another, so loading or executing the Judge
 *   NEVER stalls real-time 100 ms Tilawa streaming, and timer callbacks/evictions never deadlock.
 */
class DirectOnnxRecitationInferenceBackend(
    initialIdleUnloadMs: Long = TilawaTensorSpec.DEFAULT_IDLE_UNLOAD_MS,
    private val externalScheduler: ScheduledExecutorService? = null,
) : RecitationInferenceBackend {

    private class StateSlot(
        val name: String,
        val outputName: String,
        var shape: LongArray,
        val isInt64: Boolean,
        val initialShape: LongArray,
        val initialByteLen: Int,
        var buffer: ByteBuffer,
    )

    // Strictly isolated mutexes (never nested).
    private val tilawaLock = Any()
    private val judgeLock = Any()

    // Process-wide singleton resolved lazily; never closed by an individual backend instance.
    private val ortEnvironment: OrtEnvironment? by lazy {
        try {
            OrtEnvironment.getEnvironment()
        } catch (_: Throwable) {
            // Native libonnxruntime4j_jni.so is Android-only; host JVM unit tests safely observe
            // isAvailable == false without crashing on UnsatisfiedLinkError.
            null
        }
    }

    // Tilawa streaming state (guarded strictly by tilawaLock).
    private var tilawaSession: OrtSession? = null
    private var tilawaStateSlots: List<StateSlot> = emptyList()
    private var tilawaXBuffer: ByteBuffer? = null
    private var tilawaVocabSize: Int = TilawaTensorSpec.TILAWA_VOCAB_SIZE

    // Second-look Judge state (guarded strictly by judgeLock).
    private var judgeSession: OrtSession? = null

    // Generation-guarded idle unload scheduler (invokes unloadTilawa/unloadJudge strictly outside its own lock).
    private val idleUnloadTimer = RecitationIdleUnloadTimer(
        onUnload = {
            unloadTilawa()
            unloadJudge()
        },
        externalScheduler = externalScheduler,
    )

    @Volatile
    private var idleUnloadMs: Long = initialIdleUnloadMs.coerceAtLeast(0L)

    @Volatile
    private var closed: Boolean = false

    override val isAvailable: Boolean
        get() = !closed && ortEnvironment != null

    override val isTilawaLoaded: Boolean
        get() = synchronized(tilawaLock) { !closed && tilawaSession != null }

    override val isJudgeLoaded: Boolean
        get() = synchronized(judgeLock) { !closed && judgeSession != null }

    override fun loadTilawa(modelPath: String, config: OnnxInferenceConfig): Boolean {
        if (closed || modelPath.isBlank()) return false
        val env = ortEnvironment ?: return false
        idleUnloadMs = config.idleUnloadMs.coerceAtLeast(0L)
        val loaded = synchronized(tilawaLock) {
            if (closed) return@synchronized false
            closeTilawaLocked()
            val session = createTilawaSession(env, modelPath, config)
                ?: return@synchronized false
            val slots = try {
                discoverStateSlots(session)
            } catch (_: Throwable) {
                closeQuietly(session)
                return@synchronized false
            }
            tilawaSession = session
            tilawaStateSlots = slots
            tilawaVocabSize = config.tilawaVocabSize.coerceAtLeast(1)
            true
        }
        if (loaded) {
            touchIdleTimer()
        }
        return loaded
    }

    override fun resetTilawaStates() {
        synchronized(tilawaLock) {
            resetTilawaStatesLocked()
        }
    }

    override fun inferTilawaLe(
        fbankWindowsF32Le: ByteArray,
        windowCount: Int,
    ): TilawaLogitsLe? {
        if (closed || windowCount <= 0) return null
        val xByteLen = TilawaTensorSpec.TILAWA_WINDOW_BYTES
        val requiredBytes = windowCount.toLong() * xByteLen.toLong()
        if (requiredBytes <= 0L || fbankWindowsF32Le.size.toLong() < requiredBytes) return null

        val env = ortEnvironment ?: return null
        val result: TilawaLogitsLe? = synchronized(tilawaLock) {
            val session = tilawaSession
            if (closed || session == null) return@synchronized null

            val vocab = tilawaVocabSize.coerceAtLeast(1)
            val xBuf = ensureTilawaXBufferLocked(xByteLen)
            val xShape = longArrayOf(
                1L,
                TilawaTensorSpec.TILAWA_WINDOW_FRAMES.toLong(),
                TilawaTensorSpec.FBANK_MELS.toLong(),
            )
            val allLogProbs = ByteArrayOutputStream(
                windowCount * DEFAULT_TILAWA_OUT_FRAMES_PER_WINDOW * vocab * TilawaTensorSpec.FLOAT_BYTES,
            )
            var totalFrames = 0

            for (w in 0 until windowCount) {
                val windowOffset = w * xByteLen
                val createdInputs = ArrayList<OnnxTensor>(tilawaStateSlots.size + 1)
                val inputMap = LinkedHashMap<String, OnnxTensor>(tilawaStateSlots.size + 1)
                try {
                    copyLeFloatBytesIntoDirectBuffer(
                        sourceLe = fbankWindowsF32Le,
                        offset = windowOffset,
                        byteLength = xByteLen,
                        dest = xBuf,
                    )
                    val xTensor = OnnxTensor.createTensor(env, xBuf.asFloatBuffer(), xShape)
                    createdInputs.add(xTensor)
                    inputMap[TilawaTensorSpec.TILAWA_INPUT_X] = xTensor

                    for (slot in tilawaStateSlots) {
                        slot.buffer.rewind()
                        val stateTensor = if (slot.isInt64) {
                            OnnxTensor.createTensor(env, slot.buffer.asLongBuffer(), slot.shape)
                        } else {
                            OnnxTensor.createTensor(env, slot.buffer.asFloatBuffer(), slot.shape)
                        }
                        createdInputs.add(stateTensor)
                        inputMap[slot.name] = stateTensor
                    }

                    val ortResult = session.run(inputMap)
                    try {
                        val lpOpt = ortResult.get(TilawaTensorSpec.TILAWA_OUTPUT_LOG_PROBS)
                        val lpTensor = if (lpOpt.isPresent) lpOpt.get() as? OnnxTensor else null
                        val lpBytes = extractFloatTensorLeBytes(lpTensor)
                        if (lpBytes.isNotEmpty()) {
                            allLogProbs.write(lpBytes)
                            val elems = lpBytes.size / TilawaTensorSpec.FLOAT_BYTES
                            totalFrames += elems / vocab
                        }

                        // Persist updated Zipformer streaming states into owned direct buffers.
                        for (slot in tilawaStateSlots) {
                            val outOpt = ortResult.get(slot.outputName)
                            val outTensor = if (outOpt.isPresent) outOpt.get() as? OnnxTensor else null
                            if (outTensor != null) {
                                updateStateSlotFromTensor(slot, outTensor)
                            }
                        }
                    } finally {
                        closeQuietly(ortResult)
                    }
                } catch (_: Throwable) {
                    return@synchronized null
                } finally {
                    for (tensor in createdInputs) {
                        closeQuietly(tensor)
                    }
                }
            }

            val bytes = allLogProbs.toByteArray()
            if (bytes.isEmpty() || totalFrames <= 0) {
                null
            } else {
                TilawaLogitsLe(
                    logitsF32Le = bytes,
                    frames = totalFrames,
                    vocab = vocab,
                )
            }
        }

        if (result != null) {
            touchIdleTimer()
        }
        return result
    }

    override fun loadJudge(modelPath: String, config: OnnxInferenceConfig): Boolean {
        if (closed || modelPath.isBlank()) return false
        val env = ortEnvironment ?: return false
        idleUnloadMs = config.idleUnloadMs.coerceAtLeast(0L)
        val loaded = synchronized(judgeLock) {
            if (closed) return@synchronized false
            closeQuietly(judgeSession)
            judgeSession = createJudgeCpuSession(env, modelPath, config)
            judgeSession != null
        }
        if (loaded) {
            touchIdleTimer()
        }
        return loaded
    }

    override fun inferJudgeLe(
        fbankFeaturesF32Le: ByteArray,
        frames: Int,
    ): JudgeLogitsLe? {
        if (closed || frames <= 0) return null
        val xByteLenLong =
            frames.toLong() * TilawaTensorSpec.FBANK_MELS.toLong() * TilawaTensorSpec.FLOAT_BYTES.toLong()
        if (xByteLenLong <= 0L || xByteLenLong > Int.MAX_VALUE.toLong()) return null
        val xByteLen = xByteLenLong.toInt()
        if (fbankFeaturesF32Le.size < xByteLen) return null

        val env = ortEnvironment ?: return null
        val result: JudgeLogitsLe? = synchronized(judgeLock) {
            val session = judgeSession
            if (closed || session == null) return@synchronized null

            var xTensor: OnnxTensor? = null
            var lenTensor: OnnxTensor? = null
            try {
                val xBuf = ByteBuffer.allocateDirect(xByteLen).order(ByteOrder.nativeOrder())
                copyLeFloatBytesIntoDirectBuffer(
                    sourceLe = fbankFeaturesF32Le,
                    offset = 0,
                    byteLength = xByteLen,
                    dest = xBuf,
                )
                xTensor = OnnxTensor.createTensor(
                    env,
                    xBuf.asFloatBuffer(),
                    longArrayOf(1L, frames.toLong(), TilawaTensorSpec.FBANK_MELS.toLong()),
                )

                val lenBuf = ByteBuffer.allocateDirect(Long.SIZE_BYTES).order(ByteOrder.nativeOrder())
                lenBuf.asLongBuffer().put(0, frames.toLong())
                lenTensor = OnnxTensor.createTensor(env, lenBuf.asLongBuffer(), longArrayOf(1L))

                val inputs = mapOf(
                    TilawaTensorSpec.JUDGE_INPUT_X to xTensor,
                    TilawaTensorSpec.JUDGE_INPUT_LENS to lenTensor,
                )
                val ortResult = session.run(inputs)
                try {
                    val lpOpt = ortResult.get(TilawaTensorSpec.JUDGE_OUTPUT_LOG_PROBS)
                    val lenOpt = ortResult.get(TilawaTensorSpec.JUDGE_OUTPUT_LENS)
                    val lpTensor = if (lpOpt.isPresent) lpOpt.get() as? OnnxTensor else null
                    val lenOutTensor = if (lenOpt.isPresent) lenOpt.get() as? OnnxTensor else null

                    val rawBytes = extractFloatTensorLeBytes(lpTensor)
                    val rawElems = rawBytes.size / TilawaTensorSpec.FLOAT_BYTES
                    val reportedFrames = lenOutTensor?.longBuffer?.let { lb ->
                        if (lb.remaining() > 0) lb.get(0).coerceIn(0L, Int.MAX_VALUE.toLong()).toInt() else null
                    }
                    val outFrames = reportedFrames?.takeIf { it > 0 }
                        ?: (rawElems / TilawaTensorSpec.JUDGE_VOCAB_SIZE)
                    val neededBytesLong =
                        outFrames.toLong() * TilawaTensorSpec.JUDGE_VOCAB_SIZE.toLong() * TilawaTensorSpec.FLOAT_BYTES.toLong()
                    if (outFrames <= 0 || neededBytesLong <= 0L || neededBytesLong > rawBytes.size.toLong()) {
                        null
                    } else {
                        val neededBytes = neededBytesLong.toInt()
                        JudgeLogitsLe(
                            logProbsF32Le = if (rawBytes.size == neededBytes) rawBytes else rawBytes.copyOf(neededBytes),
                            frames = outFrames,
                            vocab = TilawaTensorSpec.JUDGE_VOCAB_SIZE,
                        )
                    }
                } finally {
                    closeQuietly(ortResult)
                }
            } catch (_: Throwable) {
                null
            } finally {
                closeQuietly(xTensor)
                closeQuietly(lenTensor)
            }
        }

        if (result != null) {
            touchIdleTimer()
        }
        return result
    }

    override fun scheduleIdleUnload(afterMs: Long) {
        if (!closed) {
            idleUnloadTimer.schedule(afterMs)
        }
    }

    /** Unloads the Tilawa streaming session and clears its state buffers (`tilawaLock` only). */
    fun unloadTilawa() {
        synchronized(tilawaLock) {
            closeTilawaLocked()
        }
    }

    /** Unloads the `quran-asr-small` judge session (`judgeLock` only). */
    fun unloadJudge() {
        synchronized(judgeLock) {
            closeQuietly(judgeSession)
            judgeSession = null
        }
    }

    override fun handleMemoryPressure() {
        idleUnloadTimer.cancel()
        unloadTilawa()
        unloadJudge()
    }

    override fun close() {
        closed = true
        idleUnloadTimer.close()
        unloadTilawa()
        unloadJudge()
    }

    /** Internal inspection seam for unit tests verifying 5-minute idle timer arming/cancellation. */
    internal fun hasScheduledIdleUnload(): Boolean = idleUnloadTimer.hasScheduled()

    /**
     * Zero-reflection internal test seam executing [block] while holding the real [judgeLock],
     * enabling multi-threaded tests to verify Tilawa operations remain strictly unblocked.
     */
    internal fun <T> withJudgeLockForTest(block: () -> T): T = synchronized(judgeLock, block)

    /**
     * Zero-reflection internal test seam executing [block] while holding the real [tilawaLock],
     * enabling multi-threaded tests to verify Judge operations remain strictly unblocked.
     */
    internal fun <T> withTilawaLockForTest(block: () -> T): T = synchronized(tilawaLock, block)

    private fun touchIdleTimer() {
        val delay = idleUnloadMs
        if (delay > 0L) {
            scheduleIdleUnload(delay)
        }
    }

    private fun closeTilawaLocked() {
        tilawaStateSlots = emptyList()
        tilawaXBuffer = null
        closeQuietly(tilawaSession)
        tilawaSession = null
    }

    private fun resetTilawaStatesLocked() {
        for (slot in tilawaStateSlots) {
            slot.shape = slot.initialShape.copyOf()
            slot.buffer = ByteBuffer.allocateDirect(slot.initialByteLen).order(ByteOrder.nativeOrder())
        }
    }

    private fun ensureTilawaXBufferLocked(byteLen: Int): ByteBuffer {
        val existing = tilawaXBuffer
        if (existing != null && existing.capacity() == byteLen) {
            return existing
        }
        val created = ByteBuffer.allocateDirect(byteLen).order(ByteOrder.nativeOrder())
        tilawaXBuffer = created
        return created
    }

    private fun createTilawaSession(
        env: OrtEnvironment,
        modelPath: String,
        config: OnnxInferenceConfig,
    ): OrtSession? {
        val threads = config.safeTilawaThreads
        val useHardwareEp = config.useXnnpack || config.useNnapi
        val primary = createTilawaSessionInternal(
            env = env,
            modelPath = modelPath,
            threads = threads,
            config = config,
            allowHardwareEp = useHardwareEp,
        )
        if (primary != null || !useHardwareEp) {
            return primary
        }
        // Fallback to pure CPU EP if XNNPACK/NNAPI session initialization fails on this device.
        return createTilawaSessionInternal(
            env = env,
            modelPath = modelPath,
            threads = threads,
            config = config,
            allowHardwareEp = false,
        )
    }

    private fun createTilawaSessionInternal(
        env: OrtEnvironment,
        modelPath: String,
        threads: Int,
        config: OnnxInferenceConfig,
        allowHardwareEp: Boolean,
    ): OrtSession? {
        val options = OrtSession.SessionOptions()
        return try {
            options.setIntraOpNumThreads(threads)
            options.setInterOpNumThreads(1)
            options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            options.setCPUArenaAllocator(config.enableCpuMemArena)
            options.setMemoryPatternOptimization(config.enableMemPattern)
            if (allowHardwareEp) {
                if (config.useXnnpack) {
                    try {
                        options.addXnnpack(mapOf("intra_op_num_threads" to threads.toString()))
                    } catch (_: OrtException) {
                        // XNNPACK EP unavailable; proceed with CPU EP.
                    }
                }
                if (config.useNnapi) {
                    try {
                        options.addNnapi()
                    } catch (_: OrtException) {
                        // NNAPI EP unavailable; proceed with CPU EP.
                    }
                }
            }
            env.createSession(modelPath, options)
        } catch (_: Throwable) {
            null
        } finally {
            closeQuietly(options)
        }
    }

    /**
     * Strictly CPU-only, 1 intra-op / 1 inter-op thread, no CPU memory arena, no memory pattern
     * session for `quran-asr-small.int8.onnx` matching `develop-ref/services/recitation/secondLook/model.ts`
     * and iOS `BayaanOrtBridge.mm`.
     */
    private fun createJudgeCpuSession(
        env: OrtEnvironment,
        modelPath: String,
        config: OnnxInferenceConfig,
    ): OrtSession? {
        val options = OrtSession.SessionOptions()
        return try {
            options.setIntraOpNumThreads(config.safeJudgeThreads)
            options.setInterOpNumThreads(1)
            options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            options.setCPUArenaAllocator(false)
            options.setMemoryPatternOptimization(false)
            env.createSession(modelPath, options)
        } catch (_: Throwable) {
            null
        } finally {
            closeQuietly(options)
        }
    }

    private fun discoverStateSlots(session: OrtSession): List<StateSlot> {
        val inputInfoMap = session.inputInfo
        val slots = ArrayList<StateSlot>(inputInfoMap.size)
        for ((name, nodeInfo) in inputInfoMap) {
            if (name == TilawaTensorSpec.TILAWA_INPUT_X) continue
            val tensorInfo = nodeInfo.info as? TensorInfo ?: continue
            val rawShape = tensorInfo.shape
            val resolvedShape = LongArray(rawShape.size) { idx ->
                val dim = rawShape[idx]
                if (dim <= 0L) 1L else dim
            }
            val isInt64 = tensorInfo.type == OnnxJavaType.INT64
            var count = 1L
            for (d in resolvedShape) {
                count *= d
            }
            val elemSize = if (isInt64) Long.SIZE_BYTES else TilawaTensorSpec.FLOAT_BYTES
            val byteLen = (count * elemSize.toLong()).coerceIn(elemSize.toLong(), Int.MAX_VALUE.toLong()).toInt()
            slots.add(
                StateSlot(
                    name = name,
                    outputName = "new_$name",
                    shape = resolvedShape.copyOf(),
                    isInt64 = isInt64,
                    initialShape = resolvedShape.copyOf(),
                    initialByteLen = byteLen,
                    buffer = ByteBuffer.allocateDirect(byteLen).order(ByteOrder.nativeOrder()),
                ),
            )
        }
        return slots
    }

    private fun updateStateSlotFromTensor(slot: StateSlot, outTensor: OnnxTensor) {
        val outBytes = outTensor.byteBuffer ?: return
        val remaining = outBytes.remaining()
        if (remaining <= 0) return
        val outShape = outTensor.info.shape
        if (outShape.isNotEmpty() && outShape.all { it > 0L } && !outShape.contentEquals(slot.shape)) {
            slot.shape = outShape.copyOf()
        }
        var target = slot.buffer
        if (target.capacity() != remaining) {
            target = ByteBuffer.allocateDirect(remaining).order(ByteOrder.nativeOrder())
            slot.buffer = target
        }
        target.clear()
        target.put(outBytes)
        target.flip()
    }

    private fun copyLeFloatBytesIntoDirectBuffer(
        sourceLe: ByteArray,
        offset: Int,
        byteLength: Int,
        dest: ByteBuffer,
    ) {
        dest.clear()
        if (ByteOrder.nativeOrder() == ByteOrder.LITTLE_ENDIAN) {
            dest.put(sourceLe, offset, byteLength)
            dest.flip()
        } else {
            val srcFloats = ByteBuffer.wrap(sourceLe, offset, byteLength)
                .order(ByteOrder.LITTLE_ENDIAN)
                .asFloatBuffer()
            val dstFloats = dest.asFloatBuffer()
            dstFloats.put(srcFloats)
            dest.position(0)
            dest.limit(byteLength)
        }
    }

    private fun extractFloatTensorLeBytes(tensor: OnnxTensor?): ByteArray {
        if (tensor == null) return ByteArray(0)
        return if (ByteOrder.nativeOrder() == ByteOrder.LITTLE_ENDIAN && tensor.info.type == OnnxJavaType.FLOAT) {
            val bb = tensor.byteBuffer ?: return ByteArray(0)
            val out = ByteArray(bb.remaining())
            bb.get(out)
            out
        } else {
            val fb = tensor.floatBuffer ?: return ByteArray(0)
            val count = fb.remaining()
            if (count <= 0) return ByteArray(0)
            val out = ByteArray(count * TilawaTensorSpec.FLOAT_BYTES)
            ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().put(fb)
            out
        }
    }

    private fun closeQuietly(resource: AutoCloseable?) {
        if (resource == null) return
        try {
            resource.close()
        } catch (_: Throwable) {
            // Non-fatal cleanup.
        }
    }

    private companion object {
        const val DEFAULT_TILAWA_OUT_FRAMES_PER_WINDOW: Int = 8
    }
}
