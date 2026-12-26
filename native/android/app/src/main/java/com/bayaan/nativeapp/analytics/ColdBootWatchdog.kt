package com.bayaan.nativeapp.analytics

import android.os.Looper
import android.util.Log
import java.io.Closeable
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Diagnostic report emitted if cold boot stalls beyond the 8-second watchdog threshold. */
data class ColdBootTimeoutReport(
    val elapsedMs: Long,
    val timeoutMs: Long,
    val lastPhase: String,
    val mainThreadStackSummary: String,
)

/**
 * 8-second cold-boot watchdog (`ANDROID_SPEC.md` & `ANDROID_FEATURE_PARITY_MATRIX.md`):
 *
 * Arms on process cold launch (`Application.onCreate`), or with [armOnUiLaunch] when the first
 * activity mounts, because a process started for a widget, a download or the car never draws a
 * frame and would always look stalled. Cancels as soon as the first
 * interactive Compose frame renders (`markBootCompleted()`). If startup stalls past
 * [timeoutMs] (`8_000L` ms), records a diagnostic report and forwards a fail-closed Sentry
 * message (dropped automatically if analytics/Sentry consent is not yet hydrated or opted out).
 */
class ColdBootWatchdog(
    val timeoutMs: Long = DEFAULT_TIMEOUT_MS,
    private val dispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val sentryReporter: ((ColdBootTimeoutReport) -> Unit)? = null,
    private val onTimeout: (ColdBootTimeoutReport) -> Unit = {},
    private val armOnUiLaunch: Boolean = false,
) : Closeable {

    private val scope = CoroutineScope(
        SupervisorJob() + dispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )
    private val completed = AtomicBoolean(false)
    private val timedOut = AtomicBoolean(false)

    @Volatile
    private var startedAtMs: Long = 0L

    @Volatile
    private var currentPhase: String = PHASE_INIT

    private var timerJob: Job? = null
    private var uiLaunched: Boolean = false

    val isCompleted: Boolean get() = completed.get()
    val didTimeout: Boolean get() = timedOut.get()
    val lastPhase: String get() = currentPhase

    /** Arms the watchdog timer (idempotent if already started or already completed). */
    @Synchronized
    fun start(initialPhase: String = PHASE_OPEN_FAST) {
        if (completed.get() || timerJob != null) return
        currentPhase = initialPhase
        if (armOnUiLaunch && !uiLaunched) return
        startedAtMs = clockMs()
        timerJob = scope.launch {
            delay(timeoutMs)
            if (completed.get()) return@launch
            if (!timedOut.compareAndSet(false, true)) return@launch
            val elapsed = (clockMs() - startedAtMs).coerceAtLeast(timeoutMs)
            val report = ColdBootTimeoutReport(
                elapsedMs = elapsed,
                timeoutMs = timeoutMs,
                lastPhase = currentPhase,
                mainThreadStackSummary = captureMainThreadStackSummary(),
            )
            Log.w(TAG, "Cold boot exceeded ${timeoutMs}ms watchdog in phase '${report.lastPhase}'")
            runCatching { sentryReporter?.invoke(report) }
            runCatching { onTimeout(report) }
        }
    }

    /** The first activity mounted, so a first frame is due. Repeated calls do nothing. */
    @Synchronized
    fun onUiLaunched() {
        if (uiLaunched) return
        uiLaunched = true
        start(currentPhase)
    }

    /** Records forward boot progress (`openFast` -> `assetBootstrap` -> `rustHydrate` -> `firstFrame`). */
    fun updatePhase(phase: String) {
        if (completed.get()) return
        currentPhase = phase
    }

    /** Marks cold boot finished, cancelling the 8-second watchdog timer cleanly. */
    @Synchronized
    fun markBootCompleted() {
        if (!completed.compareAndSet(false, true)) return
        currentPhase = PHASE_COMPLETE
        timerJob?.cancel()
        timerJob = null
    }

    override fun close() {
        timerJob?.cancel()
        timerJob = null
        scope.cancel()
    }

    private fun captureMainThreadStackSummary(): String = runCatching {
        val mainThread = Looper.getMainLooper()?.thread ?: return@runCatching "main-looper-unavailable"
        mainThread.stackTrace.take(8).joinToString(" <- ") { "${it.className}.${it.methodName}:${it.lineNumber}" }
    }.getOrDefault("stack-unavailable")

    companion object {
        private const val TAG = "ColdBootWatchdog"
        const val DEFAULT_TIMEOUT_MS: Long = 8_000L
        const val PHASE_INIT = "init"
        const val PHASE_OPEN_FAST = "openFast"
        const val PHASE_ASSET_BOOTSTRAP = "assetBootstrap"
        const val PHASE_RUST_HYDRATE = "rustHydrate"
        const val PHASE_FIRST_FRAME = "firstFrame"
        const val PHASE_COMPLETE = "complete"
    }
}
