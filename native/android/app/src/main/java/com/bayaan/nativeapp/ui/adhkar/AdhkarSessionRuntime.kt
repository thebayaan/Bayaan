package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.nativeapp.core.PlayerBridge
import java.util.Collections
import java.util.WeakHashMap
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers

/** Canonical list ID used by Rust's Adhkar session reducer & Play-All queue for Saved Adhkar. */
const val SAVED_ADHKAR_LIST_ID = "saved"

internal const val ADHKAR_SESSION_PREF_KEY = "adhkar-session-v1"
internal const val ADHKAR_TRACK_ID_PREFIX = "adhkar:"

/** Strips any defensive `"adhkar:"` Media3 track prefix so reader/navigation lookups always match raw dhikr IDs. */
internal fun stripAdhkarTrackPrefix(rawId: String?): String? =
    rawId?.trim()?.removePrefix(ADHKAR_TRACK_ID_PREFIX)?.takeIf { it.isNotEmpty() }

/**
 * Resolves a localized display title for an Adhkar playback session (`listId == "saved"` ->
 * `home:adhkar.saved`, super-category -> `arabicTitle` in RTL else `title`).
 */
internal fun localizedAdhkarListTitle(
    listId: String,
    fallbackTitle: String,
    categories: Collection<FfiAdhkarSuperCategory>,
    isRtl: Boolean,
    savedLabel: String,
): String {
    if (listId.equals(SAVED_ADHKAR_LIST_ID, ignoreCase = true)) {
        return savedLabel.ifBlank { fallbackTitle }
    }
    val category = categories.firstOrNull { it.id == listId }
    if (category != null) {
        return if (isRtl && category.arabicTitle.isNotBlank()) {
            category.arabicTitle
        } else {
            category.title.ifBlank { fallbackTitle }
        }
    }
    return fallbackTitle
}

/**
 * Process-wide registry binding a single shared [AdhkarPlaybackCoordinator] per [PlayerBridge]
 * instance so Home and Adhkar screens share exact session lifecycle, cold-launch restoration,
 * and continuous background `playerBridge.uiState` synchronization (matching iOS
 * `AdhkarPlaybackCoordinator.shared` and RN `useAdhkarSessionStore`), while isolated test
 * bridges automatically get independent coordinators with zero cross-test pollution.
 */
object AdhkarSessionRuntime {
    private val coordinators = Collections.synchronizedMap(WeakHashMap<PlayerBridge, AdhkarPlaybackCoordinator>())

    fun forBridge(
        playerBridge: PlayerBridge,
        backend: AdhkarBackend,
        clockMs: () -> Long = { System.currentTimeMillis() },
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    ): AdhkarPlaybackCoordinator {
        val coordinator = synchronized(coordinators) {
            coordinators.getOrPut(playerBridge) {
                AdhkarPlaybackCoordinator(
                    backend = backend,
                    playerBridge = playerBridge,
                    clockMs = clockMs,
                    ioDispatcher = ioDispatcher,
                )
            }
        }
        coordinator.attachBackend(backend)
        coordinator.ensureObservingPlayer()
        return coordinator
    }

    /** The coordinator already bound to [playerBridge], or null. Never creates one. */
    fun existingForBridge(playerBridge: PlayerBridge): AdhkarPlaybackCoordinator? =
        synchronized(coordinators) { coordinators[playerBridge] }

    /** Clears all active coordinators (strictly for deterministic unit tests). */
    fun clearForTesting() {
        synchronized(coordinators) {
            coordinators.values.forEach { it.close() }
            coordinators.clear()
        }
    }
}
