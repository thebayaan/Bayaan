package com.bayaan.nativeapp.ui.home

import androidx.annotation.VisibleForTesting
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

private const val PREF_RECITERS_VIEW_OPEN_COUNT = "home.reciters_view_open_count"

/**
 * Home state that lasts for one app launch (`heroThemes.ts` `SESSION_SEED`, `RecitersView.tsx`
 * `sessionSeed` and `incrementRecitersViewOpenCount`). Navigation disposes the Home composition on
 * every tab or page change, so neither value can live in `remember`.
 */
internal object HomeSession {
    private val mutex = Mutex()
    private var openCount: Int? = null

    /** Shuffle seed shared by every visit to Home in this launch. */
    val seed: Long by lazy { System.currentTimeMillis() / 1_000L }

    /**
     * Counts this launch once in the Rust `UserDb` and returns the count including it. When the
     * stored count cannot be read, nothing is written and the next visit tries again.
     */
    suspend fun countOpenOnce(engine: HomeFeedEngine, ioDispatcher: CoroutineDispatcher): Int =
        withContext(ioDispatcher) {
            mutex.withLock {
                openCount?.let { return@withLock it }
                val stored = runCatching { engine.getPreference(PREF_RECITERS_VIEW_OPEN_COUNT) }
                    .getOrElse { return@withLock 1 }
                val count = (stored?.toIntOrNull()?.coerceAtLeast(0) ?: 0) + 1
                runCatching {
                    engine.setPreference(
                        key = PREF_RECITERS_VIEW_OPEN_COUNT,
                        value = count.toString(),
                        updatedAtMs = System.currentTimeMillis(),
                    )
                }
                openCount = count
                count
            }
        }

    /** The stored count, without counting this launch. */
    suspend fun storedOpenCount(engine: HomeFeedEngine, ioDispatcher: CoroutineDispatcher): Int =
        withContext(ioDispatcher) {
            runCatching { engine.getPreference(PREF_RECITERS_VIEW_OPEN_COUNT) }
                .getOrNull()
                ?.toIntOrNull()
                ?.coerceAtLeast(0)
                ?: 0
        }

    /** Forgets that this launch was counted, as a new process would. */
    @VisibleForTesting
    fun resetForTest() {
        openCount = null
    }
}
