package com.bayaan.nativeapp.analytics

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi

/** Ways the process can die without running the uncaught-exception handler. */
enum class ProcessExitReason(val title: String) {
    ANR("App not responding"),
    NATIVE_CRASH("Native crash"),
}

/** One earlier death of this app, as Android recorded it. */
data class ProcessExitRecord(
    val reason: ProcessExitReason,
    val timestampMs: Long,
    val processName: String,
    val description: String,
    val importance: Int,
    val pssKb: Long,
    /** Thread dump of an ANR. Read only when the record is reported. */
    val readTrace: () -> String? = { null },
)

/** The records Android added after [lastSeenMs], oldest first. */
internal fun newProcessExits(
    records: List<ProcessExitRecord>,
    lastSeenMs: Long,
): List<ProcessExitRecord> = records
    .filter { it.timestampMs > lastSeenMs }
    .sortedBy { it.timestampMs }

/** Cuts an ANR dump down to its main thread, which shows what the app was stuck on. */
internal fun mainThreadTrace(dump: String): String {
    val start = dump.indexOf("\"main\" ").coerceAtLeast(0)
    return dump.substring(start).take(MAX_TRACE_CHARS)
}

/** Reads the ANRs and native crashes Android kept for this app (API 30+). Runs off the main thread. */
internal fun readProcessExits(context: Context): List<ProcessExitRecord> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
    return runCatching { readProcessExitsApi30(context) }
        .onFailure { err -> Log.w("ProcessExitReports", "Could not read earlier process exits", err) }
        .getOrDefault(emptyList())
}

@RequiresApi(Build.VERSION_CODES.R)
private fun readProcessExitsApi30(context: Context): List<ProcessExitRecord> {
    val activityManager = context.getSystemService(ActivityManager::class.java) ?: return emptyList()
    return activityManager.getHistoricalProcessExitReasons(context.packageName, 0, MAX_RECORDS)
        .mapNotNull { info ->
            val reason = when (info.reason) {
                ApplicationExitInfo.REASON_ANR -> ProcessExitReason.ANR
                ApplicationExitInfo.REASON_CRASH_NATIVE -> ProcessExitReason.NATIVE_CRASH
                else -> return@mapNotNull null
            }
            ProcessExitRecord(
                reason = reason,
                timestampMs = info.timestamp,
                processName = info.processName.orEmpty(),
                description = info.description.orEmpty(),
                importance = info.importance,
                pssKb = info.pss,
                // The trace of a native crash is a binary tombstone.
                readTrace = { if (reason == ProcessExitReason.ANR) readAnrTrace(info) else null },
            )
        }
}

@RequiresApi(Build.VERSION_CODES.R)
private fun readAnrTrace(info: ApplicationExitInfo): String? = runCatching {
    info.traceInputStream?.use { stream ->
        val buffer = ByteArray(MAX_DUMP_BYTES)
        var size = 0
        while (size < buffer.size) {
            val count = stream.read(buffer, size, buffer.size - size)
            if (count < 0) break
            size += count
        }
        mainThreadTrace(String(buffer, 0, size, Charsets.UTF_8))
    }
}.getOrNull()

private const val MAX_RECORDS = 10
private const val MAX_DUMP_BYTES = 256 * 1024
private const val MAX_TRACE_CHARS = 16 * 1024
