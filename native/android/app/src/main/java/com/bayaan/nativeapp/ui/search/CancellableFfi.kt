package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.models.BayaanException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Shared cooperative Rust FFI cancellation helper (`R2-M2`).
 *
 * Allocates [FfiCancellationToken] strictly inside `withContext(ioDispatcher)` so pre-dispatch
 * coroutine cancellation never leaks a native UniFFI handle, wires an undispatched child watcher
 * (`awaitCancellation()`) so in-flight blocking Rust calls immediately receive `token.cancel()`
 * the instant the calling coroutine enters the `Cancelling` state (unlike `Job.invokeOnCompletion`
 * which defaults to `onCancelling = false` and would wait for the blocking FFI call to finish),
 * and deterministically closes owned tokens under a lock in `finally`.
 */
internal suspend fun <T> withCancellableFfi(
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    externalToken: FfiCancellationToken? = null,
    block: (FfiCancellationToken) -> T,
): T = withContext(ioDispatcher) {
    val owned = externalToken == null
    val token = externalToken ?: FfiCancellationToken()
    val tokenLock = Any()
    var finished = false
    val watcher = launch(Dispatchers.Unconfined, start = CoroutineStart.UNDISPATCHED) {
        try {
            awaitCancellation()
        } finally {
            synchronized(tokenLock) {
                if (!finished) {
                    runCatching { token.cancel() }
                }
            }
        }
    }
    try {
        if (token.isCancelled()) {
            throw CancellationException("Rust FFI operation cancelled before start")
        }
        val result = block(token)
        coroutineContext.ensureActive()
        result
    } catch (cancelled: BayaanException.Cancelled) {
        throw CancellationException(cancelled.message ?: "Rust FFI operation cancelled")
    } finally {
        synchronized(tokenLock) {
            finished = true
        }
        watcher.cancel()
        synchronized(tokenLock) {
            if (owned) {
                runCatching { token.close() }
            }
        }
    }
}
