package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.ffi.FfiResolvedAdhkarQuranPassages
import com.bayaan.core.ffi.FfiSuperCategoryAdhkar
import com.bayaan.core.ffi.FfiSuperCategorySection
import com.bayaan.core.models.BayaanException
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.LanguageCode
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.updateAndGet
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.put

@Immutable
data class AdhkarUiState(
    val isLoaded: Boolean = false,
    val mainCategories: List<FfiAdhkarSuperCategory> = emptyList(),
    val otherCategories: List<FfiAdhkarSuperCategory> = emptyList(),
    val allCategories: List<FfiAdhkarSuperCategory> = emptyList(),
    val illustrations: Map<String, FfiAdhkarIllustrationSet> = emptyMap(),
    val favoriteIds: Set<String> = emptySet(),
    val favoriteOrder: List<String> = emptyList(),
    val countsByKey: Map<String, Int> = emptyMap(),
    /** Local day (`yyyy-MM-dd`) that [countsByKey] belongs to; always updated together with it. */
    val countsDayYmd: String = "",
    val heroTheme: FfiHeroColorTheme? = null,
    val layoutSettings: AdhkarLayoutSettings = AdhkarLayoutSettings(),
    val session: FfiAdhkarPlaybackSession? = null,
    val armedRepeatDhikrIds: Set<String> = emptySet(),
    val errorMessage: String? = null,
    val hasLoadError: Boolean = false,
) {
    val savedCount: Int get() = favoriteOrder.size

    /** Counts of [dayYmd]: a new day starts from zero. */
    internal fun countsOn(dayYmd: String): Map<String, Int> =
        if (countsDayYmd == dayYmd) countsByKey else emptyMap()

    /**
     * Per-dhikr repeat state matching `develop-ref/components/adhkar/AdhkarAudioControls.tsx:85-101`
     * and iOS `AdhkarPlaybackCoordinator.isRepeatActive`:
     * - When `(listId, dhikrId)` is the active card, reflects live `session.mode == SINGLE && loopSingle`.
     * - Otherwise reflects that card's own pre-armed repeat flag without leaking across cards.
     */
    fun isRepeatActive(listId: String, dhikrId: String): Boolean {
        val active = session
        if (active != null && active.listId == listId) {
            val currentDhikr = active.items.getOrNull(active.index.toInt())?.dhikrId
            if (currentDhikr == dhikrId) {
                return active.mode == FfiAdhkarPlaybackMode.SINGLE && active.loopSingle
            }
        }
        return dhikrId in armedRepeatDhikrIds
    }
}

/**
 * Thread-safe off-main cache for Rust `adhkarResolvedQuranPassages` lookups so scrolling through
 * `LazyColumn` cards or swiping `HorizontalPager` pages never executes SQLite reads on the Main thread.
 */
class AdhkarQuranPassagesCache {
    private data class Entry(val value: FfiResolvedAdhkarQuranPassages?)

    private val entries = ConcurrentHashMap<String, Entry>()

    fun contains(dhikrId: String): Boolean = entries.containsKey(dhikrId)

    fun get(dhikrId: String): FfiResolvedAdhkarQuranPassages? = entries[dhikrId]?.value

    /** Keeps [value] unless words are missing in it, as they are until the mushaf's database is open. */
    fun put(dhikrId: String, value: FfiResolvedAdhkarQuranPassages?) {
        val texts = value?.resolvedTexts.orEmpty()
        if (texts.size == value?.ranges.orEmpty().size && texts.none { it.isEmpty() }) {
            entries[dhikrId] = Entry(value)
        }
    }

    /** Pre-resolves any uncached dhikr IDs off-main so UI composition reads strictly from RAM. */
    fun prefetchBlocking(dhikrIds: Iterable<String>, backend: AdhkarBackend) {
        for (id in dhikrIds) {
            if (id.isNotBlank() && !entries.containsKey(id)) {
                runCatching { backend.resolvedQuranPassages(id) }.onSuccess { put(id, it) }
            }
        }
    }
}

/**
 * Pure Rust-backed state store for Adhkar & Tasbeeh UI surfaces, delegating cross-screen playback
 * session lifecycle to the shared app-scoped [AdhkarPlaybackCoordinator].
 *
 * - Hydrates all 29 super-categories / 134 subcategories / 412 items & 58 illustration keys
 *   strictly off-main on [ioDispatcher] from [backend] (`BayaanEngine`).
 * - Persists Tasbeeh counts, Saved Adhkar bookmarks, layout settings, and active audio session
 *   strictly in Rust `UserDb` off-main on [ioDispatcher] (ZERO `SharedPreferences`).
 */
class AdhkarStore(
    val backend: AdhkarBackend,
    private val playerBridge: PlayerBridge,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val onWidgetProgressChanged: ((superCategoryId: String, completed: Int, total: Int) -> Unit)? = null,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    val coordinator: AdhkarPlaybackCoordinator = AdhkarSessionRuntime.forBridge(
        playerBridge = playerBridge,
        backend = backend,
        clockMs = clockMs,
        ioDispatcher = ioDispatcher,
    ),
) {
    private val storeScope = CoroutineScope(
        SupervisorJob() + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )
    private val _state = MutableStateFlow(
        AdhkarUiState(
            session = coordinator.session.value,
            armedRepeatDhikrIds = coordinator.armedRepeatDhikrIds.value,
        ),
    )
    val state: StateFlow<AdhkarUiState> = _state.asStateFlow()

    internal val quranPassagesCache = AdhkarQuranPassagesCache()
    private val superCategoryCache = ConcurrentHashMap<String, FfiSuperCategoryAdhkar>()
    private val userDataMutex = Mutex()
    private val pendingLocalMutations = AtomicInteger(0)
    private val localMutationSeq = AtomicLong(0L)
    @Volatile private var activeLanguage: LanguageCode = LanguageCode.EN

    init {
        coordinator.attachBackend(backend)
        coordinator.ensureObservingPlayer()
        storeScope.launch(Dispatchers.Unconfined) {
            coordinator.session.collect { sess ->
                _state.update { it.copy(session = sess) }
            }
        }
        storeScope.launch(Dispatchers.Unconfined) {
            coordinator.armedRepeatDhikrIds.collect { armed ->
                _state.update { it.copy(armedRepeatDhikrIds = armed) }
            }
        }
    }

    /**
     * Hydrates the full Adhkar hub, daily Tasbeeh counts, favorites, layout settings, and restored session off-main.
     *
     * When [awaitingHydration] is `true` (Phase 1 `openFast()` before `AssetBootstrapManager` /
     * `reloadAssetsDir()` completes), transient [BayaanException.DatabaseNotOpen] failures keep the
     * store in its loading state (`isLoaded = false`, `hasLoadError = false`) instead of latching a
     * permanent error screen or prematurely triggering cold-start deep links.
     */
    suspend fun hydrate(
        language: LanguageCode,
        heroSeed: Long = clockMs(),
        awaitingHydration: Boolean = false,
    ) {
        activeLanguage = language
        if (_state.value.hasLoadError && _state.value.allCategories.isEmpty()) {
            _state.update { it.copy(isLoaded = false, hasLoadError = false, errorMessage = null) }
        }
        val seqBefore = localMutationSeq.get()
        val result = withContext(ioDispatcher) {
            runCatching {
                val all = backend.listSuperCategories()
                coordinator.cacheCategories(all)
                val main = backend.bentoInterleaved(FfiSuperCategorySection.MAIN)
                val other = backend.bentoInterleaved(FfiSuperCategorySection.OTHER)
                val illustrations = backend.allIllustrations().associateBy { it.superCategoryId }
                val favorites = backend.listFavoriteAdhkar().map { it.dhikrId }
                val nowMs = clockMs()
                val time = AdhkarLocalTime.now(nowMs)
                val summary = backend.getAdhkarDailySummary(time)
                val counts = summary.entries.associate { it.dhikrKey to it.count.toInt() }
                val layout = AdhkarLayoutSettingsPersistence.load(backend, language)
                val heroTheme = backend.pickHeroTheme(heroSeed)
                val restoredSession = coordinator.hydrateSessionIfNeeded()

                AdhkarUiState(
                    isLoaded = true,
                    mainCategories = main,
                    otherCategories = other,
                    allCategories = all,
                    illustrations = illustrations,
                    favoriteIds = favorites.toSet(),
                    favoriteOrder = favorites,
                    countsByKey = counts,
                    countsDayYmd = time.localYmd,
                    heroTheme = heroTheme,
                    layoutSettings = layout,
                    session = restoredSession,
                    armedRepeatDhikrIds = coordinator.armedRepeatDhikrIds.value,
                    errorMessage = null,
                    hasLoadError = false,
                )
            }
        }
        result.fold(
            onSuccess = { hydrated ->
                _state.update { current ->
                    val preserveOptimistic =
                        current.allCategories.isNotEmpty() &&
                            (pendingLocalMutations.get() > 0 || localMutationSeq.get() != seqBefore)
                    val keepCounts = if (current.countsDayYmd == hydrated.countsDayYmd) {
                        preserveOptimistic
                    } else {
                        // Midnight passed while loading: the state already holds the new day.
                        current.countsDayYmd == AdhkarLocalTime.now(clockMs()).localYmd
                    }
                    hydrated.copy(
                        favoriteIds = if (preserveOptimistic) current.favoriteIds else hydrated.favoriteIds,
                        favoriteOrder = if (preserveOptimistic) current.favoriteOrder else hydrated.favoriteOrder,
                        countsByKey = if (keepCounts) current.countsByKey else hydrated.countsByKey,
                        countsDayYmd = if (keepCounts) current.countsDayYmd else hydrated.countsDayYmd,
                        layoutSettings = if (preserveOptimistic) current.layoutSettings else hydrated.layoutSettings,
                        session = coordinator.session.value,
                        armedRepeatDhikrIds = coordinator.armedRepeatDhikrIds.value,
                    )
                }
            },
            onFailure = { err ->
                if (awaitingHydration && err.isDatabaseNotOpen()) {
                    _state.update { current ->
                        if (current.allCategories.isEmpty()) {
                            current.copy(
                                isLoaded = false,
                                errorMessage = null,
                                hasLoadError = false,
                            )
                        } else {
                            current
                        }
                    }
                } else {
                    _state.update { current ->
                        if (current.allCategories.isEmpty()) {
                            current.copy(
                                isLoaded = true,
                                errorMessage = err.message?.takeIf { msg -> msg.isNotBlank() },
                                hasLoadError = true,
                            )
                        } else {
                            current
                        }
                    }
                }
            },
        )
    }

    /** Re-resolves per-language defaults when UI language switches between EN and AR (off-main read). */
    fun onLanguageChanged(language: LanguageCode) {
        if (activeLanguage == language && _state.value.isLoaded) return
        activeLanguage = language
        _state.update { it.copy(layoutSettings = it.layoutSettings.resolvedFor(language)) }
        storeScope.launch(ioDispatcher) {
            val resolved = AdhkarLayoutSettingsPersistence.load(backend, language)
            _state.update { it.copy(layoutSettings = resolved) }
        }
    }

    /** Returns a previously cached super-category bundle without performing any disk/SQLite I/O. */
    fun cachedSuperCategory(superId: String): FfiSuperCategoryAdhkar? = superCategoryCache[superId]

    /** Loads all subcategory groups & dhikr entries (with evening audio overrides applied by Rust) and pre-resolves Quran passages. */
    fun loadSuperCategory(superId: String): FfiSuperCategoryAdhkar? {
        superCategoryCache[superId]?.let { cached ->
            quranPassagesCache.prefetchBlocking(
                cached.categoryGroups.asSequence().flatMap { it.adhkar.asSequence() }.map { it.id }.asIterable(),
                backend,
            )
            return cached
        }
        return runCatching {
            backend.getAdhkarForSuperCategory(superId).also { bundle ->
                quranPassagesCache.prefetchBlocking(
                    bundle.categoryGroups.asSequence().flatMap { it.adhkar.asSequence() }.map { it.id }.asIterable(),
                    backend,
                )
                superCategoryCache[superId] = bundle
            }
        }.getOrNull()
    }

    /** Off-main loader for Compose screens so catalog reads never block the Android Main Thread. */
    suspend fun loadSuperCategoryAsync(superId: String): FfiSuperCategoryAdhkar? {
        superCategoryCache[superId]?.let { return it }
        return withContext(ioDispatcher) { loadSuperCategory(superId) }
    }

    /** Loads full [FfiDhikrEntry] items for every favorited dhikr ID in Rust `UserDb` order and pre-resolves Quran passages. */
    fun loadSavedAdhkar(ids: List<String> = _state.value.favoriteOrder): List<FfiDhikrEntry> {
        if (ids.isEmpty()) return emptyList()
        return runCatching {
            val byId = backend.getAdhkarByIds(ids).associateBy { it.id }
            val ordered = ids.mapNotNull { byId[it] }
            quranPassagesCache.prefetchBlocking(ordered.map { it.id }, backend)
            ordered
        }.getOrDefault(emptyList())
    }

    /** Off-main loader for Saved Adhkar so `UserDb` / catalog reads never block Main. */
    suspend fun loadSavedAdhkarAsync(ids: List<String> = _state.value.favoriteOrder): List<FfiDhikrEntry> =
        withContext(ioDispatcher) { loadSavedAdhkar(ids) }

    /** Resolves canonical Rust count key (`"morning-adhkar:<id>"`, `"evening-adhkar:<id>"`, or `"<id>"`). */
    fun countKeyFor(dhikrId: String, superCategoryId: String?): String =
        runCatching { backend.countKey(dhikrId, superCategoryId) }.getOrDefault(dhikrId)

    /** Returns today's persisted Tasbeeh count for `(dhikrId, superCategoryId)`. */
    fun countFor(dhikrId: String, superCategoryId: String?): Int {
        val key = countKeyFor(dhikrId, superCategoryId)
        return _state.value.countsByKey[key] ?: 0
    }

    /** Foreground return: drops an expired paused session and yesterday's Tasbeeh counts. */
    fun onResume() {
        coordinator.dropStaleSession()
        refreshCountsForToday()
    }

    /** Replaces counts of an earlier day with today's persisted ones (off-main read). */
    fun refreshCountsForToday() {
        val time = AdhkarLocalTime.now(clockMs())
        val before = _state.value
        if (!before.isLoaded || before.countsDayYmd == time.localYmd) return
        _state.update { current ->
            current.copy(countsByKey = current.countsOn(time.localYmd), countsDayYmd = time.localYmd)
        }
        storeScope.launch(ioDispatcher) {
            val loaded = runCatching { backend.getAdhkarDailySummary(time) }.getOrNull()
                ?.entries?.associate { it.dhikrKey to it.count.toInt() }
                ?: return@launch
            _state.update { current ->
                // A tap made meanwhile wins over the loaded count.
                if (current.countsDayYmd == time.localYmd) {
                    current.copy(countsByKey = loaded + current.countsByKey)
                } else {
                    current
                }
            }
        }
    }

    /**
     * Optimistically increments Tasbeeh count for immediate UI response and persists strictly
     * inside Rust `UserDb` off-main on [ioDispatcher], returning the new count.
     */
    fun incrementTasbeeh(
        dhikrId: String,
        superCategoryId: String?,
        targetCount: Int,
    ): Int {
        val nowMs = clockMs()
        val time = AdhkarLocalTime.now(nowMs)
        val key = countKeyFor(dhikrId, superCategoryId)
        val token = localMutationSeq.incrementAndGet()
        pendingLocalMutations.incrementAndGet()
        val optimisticCount = _state.updateAndGet { current ->
            val counts = current.countsOn(time.localYmd)
            current.copy(
                countsByKey = counts + (key to (counts[key] ?: 0) + 1),
                countsDayYmd = time.localYmd,
            )
        }.countsByKey.getValue(key)
        storeScope.launch(ioDispatcher) {
            try {
                val entry = userDataMutex.withLock {
                    runCatching {
                        backend.incrementAdhkarProgress(
                            dhikrKey = key,
                            time = time,
                            targetCount = targetCount.coerceAtLeast(1).toUInt(),
                            wrapAtTarget = false,
                        )
                    }.getOrNull()
                }
                if (entry != null && localMutationSeq.get() == token) {
                    _state.update { current ->
                        if (current.countsDayYmd == time.localYmd) {
                            current.copy(countsByKey = current.countsByKey + (key to entry.count.toInt()))
                        } else {
                            current
                        }
                    }
                }
                notifyWidgetIfApplicable(superCategoryId, time.localYmd)
            } finally {
                pendingLocalMutations.decrementAndGet()
            }
        }
        return optimisticCount
    }

    /** Resets a single dhikr's daily Tasbeeh count to 0 strictly inside Rust `UserDb` off-main. */
    fun resetTasbeeh(dhikrId: String, superCategoryId: String?) {
        val nowMs = clockMs()
        val time = AdhkarLocalTime.now(nowMs)
        val key = countKeyFor(dhikrId, superCategoryId)
        localMutationSeq.incrementAndGet()
        pendingLocalMutations.incrementAndGet()
        _state.update { current ->
            current.copy(
                countsByKey = current.countsOn(time.localYmd) + (key to 0),
                countsDayYmd = time.localYmd,
            )
        }
        storeScope.launch(ioDispatcher) {
            try {
                userDataMutex.withLock {
                    runCatching { backend.resetAdhkarProgress(key, time) }
                }
                notifyWidgetIfApplicable(superCategoryId, time.localYmd)
            } finally {
                pendingLocalMutations.decrementAndGet()
            }
        }
    }

    /** Toggles a dhikr's Saved Adhkar bookmark strictly in Rust `UserDb` off-main. */
    fun toggleFavorite(dhikrId: String): Boolean {
        val nowMs = clockMs()
        val wasSaved = _state.value.favoriteIds.contains(dhikrId)
        val optimisticSaved = !wasSaved
        val token = localMutationSeq.incrementAndGet()
        pendingLocalMutations.incrementAndGet()
        _state.update { current ->
            val nextOrder = current.favoriteOrder.toMutableList()
            if (optimisticSaved) {
                if (dhikrId !in nextOrder) nextOrder.add(0, dhikrId)
            } else {
                nextOrder.remove(dhikrId)
            }
            current.copy(favoriteIds = nextOrder.toSet(), favoriteOrder = nextOrder)
        }
        storeScope.launch(ioDispatcher) {
            try {
                val freshIds = userDataMutex.withLock {
                    val persisted = runCatching { backend.toggleFavoriteDhikr(dhikrId, nowMs) }.getOrNull()
                    if (persisted != null) {
                        runCatching { backend.listFavoriteAdhkar().map { it.dhikrId } }.getOrNull()
                    } else {
                        null
                    }
                }
                if (freshIds != null && localMutationSeq.get() == token) {
                    _state.update { it.copy(favoriteIds = freshIds.toSet(), favoriteOrder = freshIds) }
                }
            } finally {
                pendingLocalMutations.decrementAndGet()
            }
        }
        return optimisticSaved
    }

    /** Persists reader layout settings strictly in Rust `UserDb` off-main. */
    fun updateLayoutSettings(transform: (AdhkarLayoutSettings) -> AdhkarLayoutSettings) {
        val updated = transform(_state.value.layoutSettings).resolvedFor(activeLanguage)
        localMutationSeq.incrementAndGet()
        pendingLocalMutations.incrementAndGet()
        _state.update { it.copy(layoutSettings = updated) }
        val nowMs = clockMs()
        storeScope.launch(ioDispatcher) {
            try {
                userDataMutex.withLock {
                    AdhkarLayoutSettingsPersistence.save(backend, updated, nowMs)
                }
            } finally {
                pendingLocalMutations.decrementAndGet()
            }
        }
    }

    // ── Delegated Audio Playback Coordination (Shared Coordinator) ────────────

    fun playAllButtonState(listId: String): FfiPlayAllButtonState =
        coordinator.playAllButtonState(listId)

    fun isRepeatActive(listId: String, dhikrId: String): Boolean =
        coordinator.isRepeatActive(listId, dhikrId)

    fun pressCard(
        listId: String,
        dhikrId: String,
        isSaved: Boolean,
        artistLabel: String,
        localizedListTitle: String? = null,
        fallbackDhikr: FfiDhikrEntry? = null,
    ) = coordinator.pressCard(listId, dhikrId, isSaved, artistLabel, localizedListTitle, fallbackDhikr)

    fun pressPlayAll(
        listId: String,
        isSaved: Boolean,
        artistLabel: String,
        localizedListTitle: String? = null,
    ) = coordinator.pressPlayAll(listId, isSaved, artistLabel, localizedListTitle)

    fun toggleSessionPlayback(
        artistLabel: String,
        localizedListTitle: String? = null,
    ) = coordinator.toggleSessionPlayback(artistLabel, localizedListTitle)

    fun stopSession() = coordinator.stopSession()

    fun toggleRepeat(listId: String, dhikrId: String) =
        coordinator.toggleRepeat(listId, dhikrId)

    fun clearArmedRepeat() = coordinator.clearArmedRepeat()

    fun onSwipedTo(
        listId: String,
        dhikrId: String,
        artistLabel: String = "",
        localizedListTitle: String? = null,
    ) = coordinator.onSwipedTo(listId, dhikrId, artistLabel, localizedListTitle)

    fun seekToMs(positionMs: Long) = coordinator.seekToMs(positionMs)

    fun syncFromPlayerState(playerState: PlayerUiState) =
        coordinator.syncFromPlayerState(playerState)

    /** Cancels only this screen store's mirror jobs (leaves the shared [coordinator] alive!). */
    fun disposeUiMirror() {
        storeScope.cancel()
    }

    private fun notifyWidgetIfApplicable(superCategoryId: String?, dateYmd: String) {
        val callback = onWidgetProgressChanged ?: return
        val superId = superCategoryId ?: return
        if (adhkarTimeWindowForCategory(superId) == null) return
        val progress = runCatching { backend.getTasbihDailyProgress(superId, dateYmd) }.getOrNull() ?: return
        callback(superId, progress.completedItems.toInt(), progress.totalItems.toInt())
    }
}

private fun Throwable.isDatabaseNotOpen(): Boolean {
    var cursor: Throwable? = this
    while (cursor != null) {
        if (cursor is BayaanException.DatabaseNotOpen) return true
        cursor = cursor.cause
    }
    return false
}
