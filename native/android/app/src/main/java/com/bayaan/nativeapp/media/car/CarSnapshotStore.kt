package com.bayaan.nativeapp.media.car

import android.content.Context
import android.os.SystemClock
import android.util.Log
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarCoverageReport
import com.bayaan.core.ffi.FfiCarItem
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Caches, persists, and refreshes the typed Rust [FfiCarSnapshot] powering Android Auto.
 *
 * Single source of truth:
 * - Calls Rust `carBuildSnapshot(time)` covering all **4 root tabs** (`Home`, `Library`,
 *   `Reciters` capped at `250`, `Surahs` grouped across 30 Juz), `6` search recents,
 *   voice-search aliases, download/completion status, and canonical `surahArtworkBase`.
 * - Atomically writes `snapshot.snapshotJson` to `<filesDir>/bayaan-car/snapshot.json`
 *   (exact RN v2 continuity path) so [CarArtworkProvider] can validate artwork URLs even
 *   during a cold binder wakeup before a session query runs.
 * - Coordinates `audioSetCarMode(enabled)` and `audioSetCarAyahLabel(label)` (via Rust i18n
 *   key `"player:car.ayahOf"`) across connect/disconnect transitions.
 */
class CarSnapshotStore(
    private val engine: CarEnginePort,
    private val snapshotDir: File? = null,
    private val scope: CoroutineScope? = null,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val timeProvider: () -> FfiLocalTimeContext = { CarLocalTimeContextFactory.now() },
    private val onAudioTransition: ((FfiUnifiedAudioTransition) -> Unit)? = null,
    private val elapsedMs: () -> Long = SystemClock::elapsedRealtime,
) {
    private val refreshLock = Any()
    private val debounceLock = Any()
    private val recentsLock = Any()
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    private val _snapshot = MutableStateFlow<FfiCarSnapshot?>(null)
    val snapshot: StateFlow<FfiCarSnapshot?> = _snapshot.asStateFlow()

    val latestSnapshot: FfiCarSnapshot?
        get() = _snapshot.value

    private val _isCarConnected = MutableStateFlow(false)
    val isCarConnected: StateFlow<Boolean> = _isCarConnected.asStateFlow()

    private val _searchRecents = MutableStateFlow<List<FfiCarItem>>(emptyList())
    val searchRecents: StateFlow<List<FfiCarItem>> = _searchRecents.asStateFlow()

    @Volatile
    var nowPlayingArtwork: FfiCarArtwork? = null

    @Volatile
    private var lastWrittenJson: String? = null

    private var lastSnapshotRecentIds: List<String> = emptyList()
    private var lastAyahLabel: String? = null
    private var debounceJob: Job? = null

    /** When the pending debounced refresh was first asked for. */
    private var pendingSinceMs: Long? = null
    private var periodicJob: Job? = null

    /** Registers a callback invoked whenever a fresh snapshot is published. */
    fun addSnapshotListener(listener: () -> Unit) {
        listeners.addIfAbsent(listener)
    }

    /** Unregisters a previously added snapshot listener. */
    fun removeSnapshotListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    /**
     * Returns the cached [FfiCarSnapshot], or synchronously builds one from Rust if none
     * is cached yet.
     */
    fun ensureLoaded(time: FfiLocalTimeContext = timeProvider()): FfiCarSnapshot? {
        _snapshot.value?.let { return it }
        return refresh(time = time, forceNotify = false)
    }

    /**
     * Rebuilds the typed snapshot from Rust `carBuildSnapshot(time)`, atomically persists
     * `<filesDir>/bayaan-car/snapshot.json`, updates the 6-item search recents ring buffer,
     * and notifies registered browse-tree observers.
     */
    fun refresh(
        time: FfiLocalTimeContext = timeProvider(),
        forceNotify: Boolean = false,
    ): FfiCarSnapshot? = synchronized(refreshLock) {
        val built = runCatching { engine.carBuildSnapshot(time) }
            .onFailure { err -> Log.w(TAG, "carBuildSnapshot failed", err) }
            .getOrNull()
            ?: return _snapshot.value

        val previousJson = _snapshot.value?.snapshotJson?.let(::withoutBuildTime)
        _snapshot.value = built
        mergeSearchRecents(built.searchRecents)

        val wroteNewBytes = persistAtomicallyIfChanged(built.snapshotJson)
        if (forceNotify || wroteNewBytes || withoutBuildTime(built.snapshotJson) != previousJson) {
            notifySnapshotChanged()
        }
        built
    }

    /** Runs Rust's `carValidateSnapshotCoverage` self-check for diagnostics and tests. */
    fun validateCoverage(time: FfiLocalTimeContext = timeProvider()): FfiCarCoverageReport =
        engine.carValidateSnapshotCoverage(time)

    /**
     * 2-second debounced refresh matching `develop-ref/services/car/CarSnapshotService.ts`
     * so rapid playback/library updates coalesce cleanly. A steady stream of updates cannot hold
     * the refresh back for more than [MAX_REFRESH_WAIT_MS]. Observers hear only of real changes.
     */
    fun scheduleRefresh(delayMs: Long = DEBOUNCE_REFRESH_MS) {
        val coroutineScope = scope ?: return
        synchronized(debounceLock) {
            val now = elapsedMs()
            val since = pendingSinceMs ?: now.also { pendingSinceMs = it }
            val waitMs = delayMs.coerceAtMost((since + MAX_REFRESH_WAIT_MS - now).coerceAtLeast(0L))
            debounceJob?.cancel()
            debounceJob = coroutineScope.launch(ioDispatcher) {
                if (waitMs > 0L) delay(waitMs)
                synchronized(debounceLock) { pendingSinceMs = null }
                refresh(forceNotify = false)
            }
        }
    }

    /**
     * Updates Android Auto connection state, forwarding `audioSetCarMode(connected)` to Rust
     * `UnifiedAudioState`, refreshing immediately on connect, and managing the 15-minute
     * periodic situational refresh timer (`Friday Al-Kahf`, `Bedtime Al-Mulk`).
     */
    fun setCarConnected(connected: Boolean) {
        val changed = _isCarConnected.value != connected
        _isCarConnected.value = connected
        if (!changed) return

        val coroutineScope = scope
        if (coroutineScope != null) {
            if (!connected) {
                periodicJob?.cancel()
                periodicJob = null
            }
            coroutineScope.launch(ioDispatcher) {
                runCatching { engine.audioSetCarMode(connected) }
                    .onSuccess { transition -> onAudioTransition?.invoke(transition) }
                    .onFailure { err -> Log.w(TAG, "audioSetCarMode($connected) failed", err) }
                if (connected) {
                    refresh(forceNotify = true)
                } else {
                    updateCarAyahLabel(ayah = null, totalVerses = null)
                }
            }
            if (connected) {
                startPeriodicRefresh()
            }
        } else {
            runCatching { engine.audioSetCarMode(connected) }
                .onSuccess { transition -> onAudioTransition?.invoke(transition) }
                .onFailure { err -> Log.w(TAG, "audioSetCarMode($connected) failed", err) }
            if (connected) {
                refresh(forceNotify = true)
            } else {
                periodicJob?.cancel()
                periodicJob = null
                updateCarAyahLabel(ayah = null, totalVerses = null)
            }
        }
    }

    /**
     * Formats and pushes `"Ayah X of Y"` (localized via Rust i18n key `"player:car.ayahOf"`
     * and Rust `formatNumber`) into Rust `audioSetCarAyahLabel`. Passing `null` clears it.
     */
    fun updateCarAyahLabel(ayah: Int?, totalVerses: Int?): String? {
        val formatted: String? = if (ayah != null && totalVerses != null && ayah > 0 && totalVerses > 0) {
            val ayahStr = engine.formatNumber(ayah.toLong())
            val totalStr = engine.formatNumber(totalVerses.toLong())
            val translated = engine.translateWith(
                CAR_AYAH_OF_KEY,
                listOf(
                    FfiTranslationParam("ayah", ayahStr),
                    FfiTranslationParam("total", totalStr),
                ),
            )
            translated.takeIf { it.isNotBlank() && it != CAR_AYAH_OF_KEY }
                ?: "Ayah $ayahStr of $totalStr"
        } else {
            null
        }
        if (formatted == lastAyahLabel) return formatted
        lastAyahLabel = formatted
        runCatching { engine.audioSetCarAyahLabel(formatted) }
            .onSuccess { transition -> onAudioTransition?.invoke(transition) }
            .onFailure { err -> Log.w(TAG, "audioSetCarAyahLabel failed", err) }
        return formatted
    }

    /** Records an item in the bounded 6-item search recents ring buffer (deduplicated by ID). */
    fun recordSearchRecent(item: FfiCarItem) {
        synchronized(recentsLock) {
            val updated = buildList(MAX_SEARCH_RECENTS) {
                add(item)
                for (existing in _searchRecents.value) {
                    if (existing.id != item.id && size < MAX_SEARCH_RECENTS) {
                        add(existing)
                    }
                }
            }
            _searchRecents.value = updated
        }
        notifySnapshotChanged()
    }

    /** Clears locally recorded search recents. */
    fun clearSearchRecents() {
        synchronized(recentsLock) {
            _searchRecents.value = emptyList()
        }
        notifySnapshotChanged()
    }

    /** Cancels background timers and clears listeners on service destruction. */
    fun close() {
        synchronized(debounceLock) {
            debounceJob?.cancel()
            debounceJob = null
            pendingSinceMs = null
        }
        periodicJob?.cancel()
        periodicJob = null
        listeners.clear()
    }

    private fun mergeSearchRecents(incoming: List<FfiCarItem>) {
        val capped = incoming.take(MAX_SEARCH_RECENTS)
        if (capped.isEmpty()) return
        val incomingIds = capped.map { it.id }
        synchronized(recentsLock) {
            if (_searchRecents.value.isEmpty() || incomingIds != lastSnapshotRecentIds) {
                lastSnapshotRecentIds = incomingIds
                val seen = HashSet<String>(MAX_SEARCH_RECENTS * 2)
                val merged = ArrayList<FfiCarItem>(MAX_SEARCH_RECENTS)
                for (item in capped) {
                    if (seen.add(item.id) && merged.size < MAX_SEARCH_RECENTS) {
                        merged.add(item)
                    }
                }
                for (existing in _searchRecents.value) {
                    if (seen.add(existing.id) && merged.size < MAX_SEARCH_RECENTS) {
                        merged.add(existing)
                    }
                }
                _searchRecents.value = merged
            }
        }
    }

    private fun persistAtomicallyIfChanged(snapshotJson: String): Boolean {
        val dir = snapshotDir ?: return false
        val content = withoutBuildTime(snapshotJson)
        if (snapshotJson.isBlank() || content == lastWrittenJson) return false
        return runCatching {
            if (!dir.exists()) dir.mkdirs()
            val target = File(dir, SNAPSHOT_FILENAME)
            val tmp = File(dir, "$SNAPSHOT_FILENAME.tmp")
            tmp.writeText(snapshotJson, Charsets.UTF_8)
            if (!tmp.renameTo(target)) {
                tmp.copyTo(target, overwrite = true)
                tmp.delete()
            }
            lastWrittenJson = content
            true
        }.onFailure { err ->
            Log.w(TAG, "Failed to persist car snapshot atomically", err)
        }.getOrDefault(false)
    }

    /** Every build stamps its own time, which says nothing about whether the car shows something new. */
    private fun withoutBuildTime(snapshotJson: String): String =
        snapshotJson.replaceFirst(buildTimePattern, "")

    private fun startPeriodicRefresh() {
        val coroutineScope = scope ?: return
        periodicJob?.cancel()
        periodicJob = coroutineScope.launch(ioDispatcher) {
            while (isActive && _isCarConnected.value) {
                delay(PERIODIC_REFRESH_MS)
                if (isActive && _isCarConnected.value) {
                    refresh(forceNotify = true)
                }
            }
        }
    }

    private fun notifySnapshotChanged() {
        listeners.forEach { listener ->
            runCatching { listener() }
        }
    }

    companion object {
        private const val TAG: String = "CarSnapshotStore"
        const val SNAPSHOT_DIR_NAME: String = "bayaan-car"
        const val SNAPSHOT_FILENAME: String = "snapshot.json"
        const val MAX_SEARCH_RECENTS: Int = 6
        const val DEBOUNCE_REFRESH_MS: Long = 2_000L
        const val MAX_REFRESH_WAIT_MS: Long = 10_000L
        const val PERIODIC_REFRESH_MS: Long = 15L * 60L * 1_000L

        /** Verified i18n key in both `en/player.json` and `ar/player.json`. */
        const val CAR_AYAH_OF_KEY: String = "player:car.ayahOf"

        private const val DISK_LOAD_RETRY_MS: Long = 5_000L
        private val buildTimePattern = Regex("\"generatedAtMs\":-?\\d+")

        /**
         * Process-wide active store published by `BayaanMediaService` so Android's
         * OS-instantiated [CarArtworkProvider] shares the live snapshot & SSRF allowlist.
         */
        @Volatile
        var active: CarSnapshotStore? = null

        private val diskLoadLock = Any()

        @Volatile
        private var cachedDiskMetadata: CarArtworkKeys.DiskSnapshotMetadata? = null

        @Volatile
        private var lastDiskAttemptMs: Long = 0L

        /** Canonical `<filesDir>/bayaan-car` directory matching RN v2 upgrade continuity. */
        fun snapshotDirectory(context: Context): File =
            File(context.filesDir, SNAPSHOT_DIR_NAME)

        /**
         * Reads `<filesDir>/bayaan-car/snapshot.json` on the calling binder thread when
         * [CarArtworkProvider] wakes in a cold process before [active] is attached.
         */
        fun loadDiskMetadataBlocking(context: Context): CarArtworkKeys.DiskSnapshotMetadata? {
            cachedDiskMetadata?.let { return it }
            synchronized(diskLoadLock) {
                cachedDiskMetadata?.let { return it }
                val now = SystemClock.elapsedRealtime()
                if (lastDiskAttemptMs != 0L && now - lastDiskAttemptMs < DISK_LOAD_RETRY_MS) {
                    return null
                }
                lastDiskAttemptMs = now
                val file = File(snapshotDirectory(context), SNAPSHOT_FILENAME)
                if (!file.isFile) return null
                val json = runCatching { file.readText(Charsets.UTF_8) }.getOrNull() ?: return null
                return CarArtworkKeys.extractDiskSnapshotMetadata(json).also {
                    cachedDiskMetadata = it
                }
            }
        }

        internal fun clearDiskCacheForTest() {
            synchronized(diskLoadLock) {
                cachedDiskMetadata = null
                lastDiskAttemptMs = 0L
            }
        }
    }
}
