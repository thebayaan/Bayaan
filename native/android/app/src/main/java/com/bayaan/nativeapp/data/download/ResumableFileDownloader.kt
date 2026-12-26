package com.bayaan.nativeapp.data.download

import android.system.ErrnoException
import android.system.OsConstants
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import kotlin.coroutines.coroutineContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

/** Pure byte-transport result returned by [ResumableFileDownloader.downloadToPart]. */
sealed interface TransferResult {
    /**
     * Bytes finished streaming and were flushed/synced into [partFile].
     * Caller hands off directly to Rust `BayaanEngine.downloadOnCompleted(taskId, headerExpectedBytes)`
     * which verifies byte length + pure-Rust SHA-256 and atomically promotes `partPath -> finalPath`.
     */
    data class Staged(
        val partFile: File,
        val bytesWritten: Long,
        val headerExpectedBytes: Long?,
    ) : TransferResult

    /** Cooperative pause; [partFile] is preserved for HTTP `Range` continuation on resume. */
    data class Paused(
        val partFile: File,
        val bytesDownloaded: Long,
        val totalBytes: Long?,
    ) : TransferResult

    /**
     * Transport or HTTP error handed off to Rust `BayaanEngine.downloadOnFailed`
     * so Rust's exponential retry/backoff policy decides `Retry(delayMs)` vs `GiveUp`.
     */
    data class Failed(
        val errorCode: String,
        val message: String,
        val httpStatusCode: Int? = null,
    ) : TransferResult
}

/**
 * Strictly thin OkHttp streaming byte transport writing into a Rust-directed `.part` file.
 *
 * Architectural boundary (`crates/bayaan-content/src/downloads.rs`):
 * - **Rust owns:** URLs, R2 `?v=2` cache-busting, destination & `.part` paths, pure-Rust
 *   SHA-256 & byte-length verification, atomic rename (`part_path -> final_path`), retry
 *   backoff policy, and orphan cleanup planning.
 * - **Kotlin owns strictly:** OkHttp byte streaming, HTTP `Range: bytes=N-` resume,
 *   cooperative pause/cancel checks, and forwarding byte progress / HTTP status back to Rust.
 */
class ResumableFileDownloader(
    okHttpClient: OkHttpClient,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val progressEmitIntervalMs: Long = 100L,
    private val clockMs: () -> Long = System::currentTimeMillis,
) {
    // The file on disk is the copy to keep; the shared HTTP cache would store every byte twice.
    private val transferClient: OkHttpClient =
        if (okHttpClient.cache == null) okHttpClient else okHttpClient.newBuilder().cache(null).build()

    /**
     * Streams [url] into [partFile] (supporting HTTP `Range` resume when [partFile] already holds
     * bytes). Never verifies SHA-256 and never promotes to the final path — Rust `DownloadCoordinator`
     * owns verification and atomic commit via `downloadOnCompleted`.
     */
    suspend fun downloadToPart(
        url: String,
        partFile: File,
        isPaused: () -> Boolean = { false },
        onProgress: suspend (bytesDownloaded: Long, totalBytes: Long?) -> Unit = { _, _ -> },
    ): TransferResult = withContext(ioDispatcher) {
        partFile.parentFile?.mkdirs()

        // Attempt once with Range resume if `.part` exists; if server returns 416, reset `.part` once.
        var resetAfter416 = false
        for (attempt in 0..1) {
            coroutineContext.ensureActive()
            if (isPaused()) {
                return@withContext TransferResult.Paused(
                    partFile = partFile,
                    bytesDownloaded = if (partFile.isFile) partFile.length() else 0L,
                    totalBytes = null,
                )
            }

            val existingBytes = if (partFile.isFile) partFile.length().coerceAtLeast(0L) else 0L
            // Marks the file as in use for BayaanDownloadExecutor.sweepOrphans.
            if (existingBytes > 0L) partFile.setLastModified(System.currentTimeMillis())
            val request = try {
                Request.Builder()
                    .url(url)
                    .header("User-Agent", USER_AGENT)
                    .apply {
                        if (existingBytes > 0L) {
                            header("Range", "bytes=$existingBytes-")
                        }
                    }
                    .get()
                    .build()
            } catch (err: IllegalArgumentException) {
                return@withContext TransferResult.Failed(
                    errorCode = "invalid_url",
                    message = err.message ?: "Invalid download URL",
                )
            }

            val call = transferClient.newCall(request)
            // A read that waits for the network does not see coroutine cancellation by itself.
            val abortOnCancel = launch(start = CoroutineStart.UNDISPATCHED) {
                try {
                    awaitCancellation()
                } finally {
                    call.cancel()
                }
            }
            try {
                val response = call.awaitResponse()
                val outcome = response.use { res ->
                    if (res.code == HTTP_RANGE_NOT_SATISFIABLE && existingBytes > 0L && !resetAfter416) {
                        partFile.delete()
                        resetAfter416 = true
                        return@use null
                    }

                    if (res.code != HTTP_OK && res.code != HTTP_PARTIAL_CONTENT) {
                        return@use TransferResult.Failed(
                            errorCode = errorCodeForHttpStatus(res.code),
                            message = "HTTP ${res.code} ${res.message}".trim(),
                            httpStatusCode = res.code,
                        )
                    }

                    val body = res.body ?: return@use TransferResult.Failed(
                        errorCode = "empty_response",
                        message = "Empty HTTP response body",
                        httpStatusCode = res.code,
                    )

                    val isResumed206 = res.code == HTTP_PARTIAL_CONTENT && existingBytes > 0L
                    if (isResumed206 && partFile.length() != existingBytes && !resetAfter416) {
                        // The kept bytes changed since the request; this range no longer fits them.
                        partFile.delete()
                        resetAfter416 = true
                        return@use null
                    }
                    val startOffset = if (isResumed206) existingBytes else 0L
                    if (!isResumed206 && partFile.exists()) {
                        partFile.delete()
                    }

                    val contentEncoding = res.header("Content-Encoding")
                    val isUncompressed = contentEncoding.isNullOrBlank() ||
                        contentEncoding.equals("identity", ignoreCase = true)
                    val responseContentLength = if (isUncompressed) {
                        body.contentLength().takeIf { it > 0L }
                    } else {
                        null
                    }
                    val expectedTotalBytes = parseTotalBytesFromContentRange(res.header("Content-Range"))
                        ?: responseContentLength?.let { startOffset + it }

                    var downloadedBytes = startOffset
                    var lastProgressEmit = 0L
                    var pausedResult: TransferResult.Paused? = null
                    val buffer = ByteArray(BUFFER_SIZE)

                    body.byteStream().use { input ->
                        FileOutputStream(partFile, isResumed206).use { output ->
                            while (true) {
                                if (isPaused()) {
                                    output.flush()
                                    runCatching { output.fd.sync() }
                                    pausedResult = TransferResult.Paused(
                                        partFile = partFile,
                                        bytesDownloaded = downloadedBytes,
                                        totalBytes = expectedTotalBytes,
                                    )
                                    break
                                }
                                coroutineContext.ensureActive()

                                val read = input.read(buffer)
                                if (read < 0) break
                                if (read > 0) {
                                    output.write(buffer, 0, read)
                                    downloadedBytes += read
                                    val now = clockMs()
                                    if (now - lastProgressEmit >= progressEmitIntervalMs) {
                                        lastProgressEmit = now
                                        onProgress(downloadedBytes, expectedTotalBytes)
                                    }
                                }
                            }
                            output.flush()
                            runCatching { output.fd.sync() }
                        }
                    }

                    pausedResult?.let { return@use it }

                    onProgress(downloadedBytes, expectedTotalBytes)

                    val actualSize = partFile.length()
                    if (actualSize <= 0L) {
                        partFile.delete()
                        return@use TransferResult.Failed(
                            errorCode = "empty_response",
                            message = "Download incomplete: 0 bytes written",
                        )
                    }

                    if (expectedTotalBytes != null && expectedTotalBytes > 0L && actualSize != expectedTotalBytes) {
                        // Keep partial file when truncated so next retry resumes via Range; delete if oversized.
                        if (actualSize > expectedTotalBytes) {
                            partFile.delete()
                        }
                        return@use TransferResult.Failed(
                            errorCode = "truncated_body",
                            message = "Download incomplete: $actualSize of $expectedTotalBytes bytes",
                        )
                    }

                    TransferResult.Staged(
                        partFile = partFile,
                        bytesWritten = actualSize,
                        headerExpectedBytes = expectedTotalBytes,
                    )
                }

                if (outcome != null) {
                    return@withContext outcome
                }
            } catch (cancelled: CancellationException) {
                if (isPaused()) {
                    return@withContext TransferResult.Paused(
                        partFile = partFile,
                        bytesDownloaded = if (partFile.isFile) partFile.length() else 0L,
                        totalBytes = null,
                    )
                }
                throw cancelled
            } catch (err: IOException) {
                if (isPaused()) {
                    return@withContext TransferResult.Paused(
                        partFile = partFile,
                        bytesDownloaded = if (partFile.isFile) partFile.length() else 0L,
                        totalBytes = null,
                    )
                }
                // Propagate coroutine cancellation (e.g. WorkManager preemption/cancel racing with
                // a closed socket) instead of misclassifying as a transient transfer failure.
                coroutineContext.ensureActive()
                return@withContext TransferResult.Failed(
                    errorCode = if (isDiskFull(err)) DISK_FULL else "network_io",
                    message = err.message ?: "Network error during download",
                )
            } finally {
                abortOnCancel.cancel()
            }
        }

        TransferResult.Failed(
            errorCode = "http_416",
            message = "Download failed after HTTP 416 range retry",
            httpStatusCode = HTTP_RANGE_NOT_SATISFIABLE,
        )
    }

    private suspend fun Call.awaitResponse(): Response = suspendCancellableCoroutine { cont ->
        cont.invokeOnCancellation {
            runCatching { cancel() }
        }
        enqueue(
            object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (cont.isActive) {
                        cont.resumeWithException(e)
                    }
                }

                override fun onResponse(call: Call, response: Response) {
                    if (cont.isActive) {
                        cont.resume(response)
                    } else {
                        response.close()
                    }
                }
            },
        )
    }

    companion object {
        private const val USER_AGENT: String = "Bayaan-Android/4.0"
        private const val BUFFER_SIZE: Int = 64 * 1024
        private const val HTTP_OK: Int = 200
        private const val HTTP_PARTIAL_CONTENT: Int = 206
        private const val HTTP_RANGE_NOT_SATISFIABLE: Int = 416

        /** Maps HTTP status codes to Rust `DownloadCoordinator::is_retryable_failure` error codes. */
        internal fun errorCodeForHttpStatus(status: Int): String = when (status) {
            403 -> "forbidden"
            404 -> "not_found"
            else -> "http_$status"
        }

        /** Parses total size from `Content-Range: bytes 100-199/500`. */
        internal fun parseTotalBytesFromContentRange(header: String?): Long? {
            if (header.isNullOrBlank()) return null
            val slashIdx = header.lastIndexOf('/')
            if (slashIdx < 0 || slashIdx + 1 >= header.length) return null
            val totalPart = header.substring(slashIdx + 1).trim()
            if (totalPart == "*") return null
            return totalPart.toLongOrNull()?.takeIf { it > 0L }
        }
    }
}

/** The failure Rust does not retry: trying again makes no room. */
internal const val DISK_FULL = "disk_full"

internal fun isDiskFull(error: Throwable): Boolean =
    generateSequence(error) { it.cause }.take(8).any { cause ->
        (cause as? ErrnoException)?.errno == OsConstants.ENOSPC ||
            cause.message.orEmpty().contains("ENOSPC") ||
            cause.message.orEmpty().contains("No space left")
    }
