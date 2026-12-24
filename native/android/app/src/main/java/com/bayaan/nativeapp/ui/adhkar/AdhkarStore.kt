package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiActiveAdhkarSessionSummary
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAdhkarPlayAllItem
import com.bayaan.core.ffi.FfiAdhkarPlayAllQueue
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSessionEvent
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.ffi.FfiResolvedAdhkarQuranPassages
import com.bayaan.core.ffi.FfiSuperCategoryAdhkar
import com.bayaan.core.ffi.FfiSuperCategorySection
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.core.models.AudioTrack as FfiAudioTrack
import com.bayaan.core.models.BayaanException
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import java.util.Collections
import java.util.Locale
import java.util.WeakHashMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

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

/**
 * App-scoped Adhkar playback session coordinator synchronizing Rust's pure `adhkarReduceSession`
 * state machine with [PlayerBridge] (Media3/ExoPlayer) and Rust `UserDb` (`"adhkar-session-v1"`).
 *
 * Survives leaving `AdhkarScreen` so background Play-All auto-advances, Lock-Screen Next/Prev
 * skips, Quran (`MAIN` / `MUSHAF`) audio takeovers (`OtherAudioStarted`), and track completions
 * (`PlaybackStatus.ENDED`) remain synchronized across Home and Adhkar screens.
 */
class AdhkarPlaybackCoordinator(
    @Volatile private var backend: AdhkarBackend,
    private val playerBridge: PlayerBridge,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    private val stateLock = Any()
    private val hydrationMutex = Mutex()
    private val scope = CoroutineScope(
        SupervisorJob() + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )
    private val observing = AtomicBoolean(false)
    @Volatile private var sessionHydrationCompleted = false
    @Volatile private var categoriesHydrated = false

    private val _session = MutableStateFlow<FfiAdhkarPlaybackSession?>(null)
    val session: StateFlow<FfiAdhkarPlaybackSession?> = _session.asStateFlow()

    private val _armedRepeatDhikrIds = MutableStateFlow<Set<String>>(emptySet())
    val armedRepeatDhikrIds: StateFlow<Set<String>> = _armedRepeatDhikrIds.asStateFlow()

    private val _categoriesById = MutableStateFlow<Map<String, FfiAdhkarSuperCategory>>(emptyMap())
    val categoriesById: StateFlow<Map<String, FfiAdhkarSuperCategory>> = _categoriesById.asStateFlow()

    @Volatile private var lastDispatchedTrackToken: ULong = 0uL
    @Volatile private var lastSkipResumeToken: ULong = 0uL
    @Volatile private var lastObservedPlayerStatus: PlaybackStatus = PlaybackStatus.IDLE
    @Volatile private var lastObservedTrackId: String? = null
    @Volatile private var lastAdhkarPositionToken: ULong = 0uL
    @Volatile private var lastAdhkarPositionMs: Long = 0L
    @Volatile private var lastAdhkarDurationMs: Long = 0L
    @Volatile private var lastArtistLabel: String = ""
    @Volatile private var lastTitleOverrideByListId: MutableMap<String, String> = ConcurrentHashMap()

    private sealed interface RestoreSessionOutcome {
        data class Restored(val session: FfiAdhkarPlaybackSession) : RestoreSessionOutcome
        data object EmptyOrExpired : RestoreSessionOutcome
        data object TransientFailure : RestoreSessionOutcome
    }

    internal fun attachBackend(newBackend: AdhkarBackend) {
        backend = newBackend
    }

    internal fun cacheCategories(categories: List<FfiAdhkarSuperCategory>) {
        if (categories.isNotEmpty()) {
            _categoriesById.value = categories.associateBy { it.id }
            categoriesHydrated = true
        }
    }

    /** Begins continuously observing [playerBridge.uiState] across the entire app lifecycle. */
    fun ensureObservingPlayer() {
        if (observing.compareAndSet(false, true)) {
            scope.launch {
                playerBridge.uiState.collect { playerState ->
                    syncFromPlayerState(playerState)
                }
            }
        }
    }

    /**
     * Hydrates the persisted `"adhkar-session-v1"` session via Rust `adhkarRestoreSession`
     * off-main on [ioDispatcher] (safe for concurrent cold-start callers from `HomeScreen` and
     * `AdhkarScreen`):
     * - Concurrent callers await the in-flight [hydrationMutex] instead of receiving stale `null`.
     * - Transient pre-hydration failures (e.g. `DatabaseNotOpen("adhkar.json")` during Phase 1
     *   `openFast()`) NEVER delete `"adhkar-session-v1"` and allow automatic retry once Phase 2
     *   catalog hydration completes.
     */
    suspend fun hydrateSessionIfNeeded(): FfiAdhkarPlaybackSession? {
        if (sessionHydrationCompleted && categoriesHydrated) {
            dropStaleSession()
            return _session.value
        }
        return hydrationMutex.withLock {
            if (sessionHydrationCompleted && categoriesHydrated) {
                dropStaleSession()
                return@withLock _session.value
            }
            withContext(ioDispatcher) {
                if (!categoriesHydrated) {
                    val cats = runCatching { backend.listSuperCategories() }.getOrNull().orEmpty()
                    if (cats.isNotEmpty()) {
                        _categoriesById.value = cats.associateBy { it.id }
                        categoriesHydrated = true
                    }
                }
                if (!sessionHydrationCompleted) {
                    val nowMs = clockMs()
                    when (val outcome = restorePersistedSessionBlocking(nowMs)) {
                        is RestoreSessionOutcome.Restored -> {
                            synchronized(stateLock) {
                                sessionHydrationCompleted = true
                                if (_session.value == null) {
                                    _session.value = outcome.session
                                }
                            }
                        }
                        RestoreSessionOutcome.EmptyOrExpired -> {
                            sessionHydrationCompleted = true
                        }
                        RestoreSessionOutcome.TransientFailure -> {
                            // Preserve `"adhkar-session-v1"` in UserDb so retry after `isHydrated == true` succeeds.
                        }
                    }
                }
                dropStaleSession()
                synchronized(stateLock) { _session.value }
            }
        }
    }

    /**
     * Ends the live session when it is paused and expired (`sessionPersistence.ts:180-185`), e.g. a
     * Morning session paused at 7:00 and seen again in the evening. Call it on foreground return.
     */
    fun dropStaleSession(nowMs: Long = clockMs()) {
        val dropped = synchronized(stateLock) {
            val current = _session.value ?: return
            if (current.status != FfiAdhkarPlaybackStatus.PAUSED) return
            val expired = runCatching {
                backend.isSessionExpired(
                    listId = current.listId,
                    lastActiveAtMs = current.lastActiveAtMs,
                    tzOffsetSeconds = AdhkarLocalTime.tzOffsetSeconds(nowMs),
                    nowMs = nowMs,
                )
            }.getOrDefault(false)
            if (!expired) return
            stopLocked()
        }
        finishStop(dropped)
    }

    /** True ONLY when the Adhkar audio channel is actively playing or loading in Media3. */
    fun isSessionActivelyPlaying(playerState: PlayerUiState = playerBridge.uiState.value): Boolean {
        val current = _session.value ?: return false
        if (playerState.activeSource != AudioSourceKind.ADHKAR) return false
        return current.status == FfiAdhkarPlaybackStatus.PLAYING ||
            current.status == FfiAdhkarPlaybackStatus.LOADING ||
            playerState.isActivelyPlaying
    }

    /** Builds the Rust [FfiActiveAdhkarSessionSummary] for Home feed hydration with stripped `dhikrId`. */
    fun activeSummaryForHome(
        isRtl: Boolean,
        savedLabel: String,
        playerState: PlayerUiState = playerBridge.uiState.value,
    ): FfiActiveAdhkarSessionSummary? {
        val current = _session.value ?: return null
        if (current.items.isEmpty()) return null
        val safeIdx = current.index.toInt().coerceIn(0, current.items.lastIndex)
        val rawDhikrId = current.items[safeIdx].dhikrId
        val cleanDhikrId = stripAdhkarTrackPrefix(rawDhikrId).orEmpty()
        val localizedTitle = localizedAdhkarListTitle(
            listId = current.listId,
            fallbackTitle = current.listTitle,
            categories = _categoriesById.value.values,
            isRtl = isRtl,
            savedLabel = savedLabel,
        )
        return FfiActiveAdhkarSessionSummary(
            listId = current.listId,
            listTitle = localizedTitle,
            dhikrId = cleanDhikrId,
            currentIndex = safeIdx.toUInt(),
            totalItems = current.items.size.toUInt(),
            isPlaying = isSessionActivelyPlaying(playerState),
        )
    }

    fun playAllButtonState(listId: String): FfiPlayAllButtonState =
        runCatching { backend.playAllButtonState(_session.value, listId) }
            .getOrDefault(FfiPlayAllButtonState.IDLE)

    fun isRepeatActive(listId: String, dhikrId: String): Boolean {
        val active = _session.value
        if (active != null && active.listId == listId) {
            val currentDhikr = active.items.getOrNull(active.index.toInt())?.dhikrId
            if (currentDhikr == dhikrId) {
                return active.mode == FfiAdhkarPlaybackMode.SINGLE && active.loopSingle
            }
        }
        return dhikrId in _armedRepeatDhikrIds.value
    }

    /** Handles Play/Pause tap on an individual dhikr card inside [DhikrReaderScreen]. */
    fun pressCard(
        listId: String,
        dhikrId: String,
        isSaved: Boolean,
        artistLabel: String,
        localizedListTitle: String? = null,
    ) {
        rememberMediaLabels(listId, artistLabel, localizedListTitle)
        scope.launch(ioDispatcher) {
            val queue = buildQueue(listId, isSaved) ?: return@launch
            val index = queue.items.indexOfFirst { it.dhikrId == dhikrId }
            if (index < 0) return@launch
            val armed = dhikrId in _armedRepeatDhikrIds.value
            val (previous, next) = synchronized(stateLock) {
                val prev = _session.value
                val reduced = reduceLocked(
                    FfiAdhkarSessionEvent.PressCard(
                        queue = queue,
                        index = index.toUInt(),
                        loopSingle = armed,
                    ),
                )
                val updated = saveLivePositionIfPausedLocked(prev, reduced)
                sessionHydrationCompleted = true
                if (armed) {
                    _armedRepeatDhikrIds.update { it - dhikrId }
                }
                prev to updated
            }
            persistSessionBlocking(next, clockMs())
            executeSessionDiff(previous, next, artistLabel, localizedListTitle)
        }
    }

    /** Handles Play-All / Pause / Resume CTA on Category Detail or Saved Adhkar screens. */
    fun pressPlayAll(
        listId: String,
        isSaved: Boolean,
        artistLabel: String,
        localizedListTitle: String? = null,
    ) {
        rememberMediaLabels(listId, artistLabel, localizedListTitle)
        scope.launch(ioDispatcher) {
            val queue = buildQueue(listId, isSaved) ?: return@launch
            val (previous, next) = synchronized(stateLock) {
                val prev = _session.value
                val reduced = reduceLocked(FfiAdhkarSessionEvent.PressPlayAll(queue = queue))
                val updated = saveLivePositionIfPausedLocked(prev, reduced)
                sessionHydrationCompleted = true
                prev to updated
            }
            persistSessionBlocking(next, clockMs())
            executeSessionDiff(previous, next, artistLabel, localizedListTitle)
        }
    }

    /** Toggles Play / Pause on the active session (from `AdhkarSessionPlayer` or `HomeAdhkarSessionCard`). */
    fun toggleSessionPlayback(
        artistLabel: String,
        localizedListTitle: String? = null,
    ) {
        val currentListId = _session.value?.listId ?: return
        rememberMediaLabels(currentListId, artistLabel, localizedListTitle)
        val (previous, next) = synchronized(stateLock) {
            val prev = _session.value ?: return
            val reduced = reduceLocked(FfiAdhkarSessionEvent.Toggle)
            val updated = saveLivePositionIfPausedLocked(prev, reduced)
            sessionHydrationCompleted = true
            prev to updated
        }
        persistSessionAsync(next, clockMs())
        executeSessionDiff(previous, next, artistLabel, localizedListTitle, resumeRestored = true)
    }

    /**
     * Stops and dismisses the active Adhkar audio session cleanly:
     * - Clears `"adhkar-session-v1"` from Rust `UserDb` (preventing zombie resurrection).
     * - Dispatches `AudioCommand.Stop` ONLY if `activeSource == AudioSourceKind.ADHKAR`
     *   (never hijacks or stops active Quran / Mushaf playback!).
     */
    fun stopSession() {
        finishStop(synchronized(stateLock) { stopLocked() })
    }

    /** Clears the live session and returns the one that was stopped. */
    private fun stopLocked(): FfiAdhkarPlaybackSession? {
        val previous = _session.value
        reduceLocked(FfiAdhkarSessionEvent.Stop)
        sessionHydrationCompleted = true
        lastDispatchedTrackToken = 0uL
        lastSkipResumeToken = 0uL
        lastAdhkarPositionToken = 0uL
        lastAdhkarPositionMs = 0L
        lastAdhkarDurationMs = 0L
        return previous
    }

    private fun finishStop(previous: FfiAdhkarPlaybackSession?) {
        persistSessionAsync(null, clockMs())
        if (previous != null && playerBridge.uiState.value.activeSource == AudioSourceKind.ADHKAR) {
            playerBridge.dispatch(AudioCommand.Stop)
        }
    }

    /**
     * Toggles per-dhikr repeat (`AdhkarAudioControls.tsx:85-101`):
     * - If `(listId, dhikrId)` is currently active in `SINGLE` mode, dispatches Rust `ToggleLoop`
     *   and updates Media3 repeat mode strictly on the Adhkar channel.
     * - Otherwise toggles ONLY `dhikrId` in `armedRepeatDhikrIds` without leaking onto other cards
     *   or mutating another active dhikr's repeat mode.
     */
    fun toggleRepeat(listId: String, dhikrId: String) {
        var dispatchRepeat: RepeatMode? = null
        var updatedSession: FfiAdhkarPlaybackSession? = null
        var shouldPersist = false

        synchronized(stateLock) {
            val previous = _session.value
            val currentDhikrId = previous?.items?.getOrNull(previous.index.toInt())?.dhikrId
            if (previous != null &&
                previous.listId == listId &&
                currentDhikrId == dhikrId &&
                previous.mode == FfiAdhkarPlaybackMode.SINGLE
            ) {
                val next = reduceLocked(FfiAdhkarSessionEvent.ToggleLoop)
                updatedSession = next
                shouldPersist = true
                val loopEnabled = next?.loopSingle ?: false
                _armedRepeatDhikrIds.update { set ->
                    if (loopEnabled) set + dhikrId else set - dhikrId
                }
                if (playerBridge.uiState.value.activeSource == AudioSourceKind.ADHKAR) {
                    dispatchRepeat = if (loopEnabled) RepeatMode.ONE else RepeatMode.OFF
                }
            } else {
                _armedRepeatDhikrIds.update { set ->
                    if (dhikrId in set) set - dhikrId else set + dhikrId
                }
            }
        }

        if (shouldPersist) {
            persistSessionAsync(updatedSession, clockMs())
        }
        dispatchRepeat?.let { mode ->
            playerBridge.dispatch(AudioCommand.SetRepeatMode(mode))
        }
    }

    /**
     * Notifies Rust reducer when the user manually swipes the `DhikrReaderScreen` pager to another
     * dhikr, and dispatches the resulting track switch to Media3 (`autoPlay = true` when playing,
     * `autoPlay = false` when paused).
     */
    fun onSwipedTo(
        listId: String,
        dhikrId: String,
        artistLabel: String = lastArtistLabel,
        localizedListTitle: String? = null,
    ) {
        rememberMediaLabels(listId, artistLabel, localizedListTitle)
        val (previous, next) = synchronized(stateLock) {
            val prev = _session.value ?: return
            if (prev.listId != listId || prev.mode != FfiAdhkarPlaybackMode.ALL) return
            val updated = reduceLocked(FfiAdhkarSessionEvent.SwipedTo(listId = listId, dhikrId = dhikrId))
            prev to updated
        }
        if (previous == next) return
        persistSessionAsync(next, clockMs())
        executeSessionDiff(previous, next, artistLabel, localizedListTitle)
    }

    /** Seeks within the active Adhkar track and persists `PositionSaved` in Rust `UserDb`. */
    fun seekToMs(positionMs: Long) {
        val clampedMs = positionMs.coerceAtLeast(0L)
        val playerState = playerBridge.uiState.value
        if (playerState.activeSource == AudioSourceKind.ADHKAR) {
            playerBridge.dispatch(AudioCommand.SeekTo(clampedMs))
        }
        val updated = synchronized(stateLock) {
            val prev = _session.value ?: return
            val durationSec = if (playerState.activeSource == AudioSourceKind.ADHKAR && playerState.durationMs > 0L) {
                playerState.durationMs.toDouble() / 1_000.0
            } else {
                prev.durationSec
            }
            reduceLocked(
                FfiAdhkarSessionEvent.PositionSaved(
                    positionSec = clampedMs.toDouble() / 1_000.0,
                    durationSec = durationSec,
                ),
            )
        }
        persistSessionAsync(updated, clockMs())
    }

    /**
     * Synchronizes live Media3 [PlayerUiState] back into Rust's Adhkar session reducer:
     * - Detects another audio source (Quran `MAIN` / `MUSHAF`) taking over (`OtherAudioStarted`)
     * - Detects track auto-advance / lock-screen Next/Previous (`TrackSkipped`) BEFORE status checks
     * - Handles `PlaybackStatus.ENDED` (`TrackEnded`) and routes through `executeSessionDiff`
     * - Transitions `LOADING -> PLAYING` (`PlayStarted`) even when `playerState.status` stays `PLAYING`
     *   across consecutive tracks (preventing infinite loading spinner traps!)
     * - Saves `PositionSaved` on pause and handles `PlaybackStatus.ERROR` (`PlayFailed`).
     */
    fun syncFromPlayerState(playerState: PlayerUiState) {
        var sessionToPersist: FfiAdhkarPlaybackSession? = null
        var shouldPersist = false
        var endedTransition: Pair<FfiAdhkarPlaybackSession, FfiAdhkarPlaybackSession?>? = null
        var shouldResumeSkipped = false

        synchronized(stateLock) {
            val status = playerState.status
            val activeSource = playerState.activeSource
            val trackId = playerState.currentTrack?.id

            val prevStatus = lastObservedPlayerStatus
            val prevTrackId = lastObservedTrackId
            lastObservedPlayerStatus = status
            lastObservedTrackId = trackId

            var current = _session.value ?: return

            // 1. Another audio channel claimed focus -> pause Adhkar session & preserve mid-clip position
            if (activeSource != null && activeSource != AudioSourceKind.ADHKAR) {
                if (current.status != FfiAdhkarPlaybackStatus.PAUSED) {
                    val paused = reduceLocked(FfiAdhkarSessionEvent.OtherAudioStarted)
                    val saved = saveLivePositionIfPausedLocked(current, paused)
                    sessionToPersist = saved
                    shouldPersist = true
                }
                return@synchronized
            }

            if (activeSource != AudioSourceKind.ADHKAR) return@synchronized

            // Record live Adhkar clip position/duration so in-app pauses & Quran takeovers preserve progress
            val liveExpectedDhikrId = current.items.getOrNull(current.index.toInt())?.dhikrId
            val liveTrackMatches = liveExpectedDhikrId != null &&
                (trackId == null || stripAdhkarTrackPrefix(trackId) == liveExpectedDhikrId)
            if (liveTrackMatches && (playerState.positionMs > 0L || playerState.durationMs > 0L)) {
                lastAdhkarPositionToken = current.trackToken
                lastAdhkarPositionMs = playerState.positionMs.coerceAtLeast(0L)
                lastAdhkarDurationMs = playerState.durationMs.coerceAtLeast(0L)
            }

            // 2. Track change / lock-screen Next/Prev BEFORE status transitions
            if (trackId != null && trackId != prevTrackId && trackId.startsWith(ADHKAR_TRACK_ID_PREFIX)) {
                val skippedDhikrId = trackId.removePrefix(ADHKAR_TRACK_ID_PREFIX)
                val currentSessionDhikrId = current.items.getOrNull(current.index.toInt())?.dhikrId
                if (skippedDhikrId != currentSessionDhikrId) {
                    val skipped = reduceLocked(
                        FfiAdhkarSessionEvent.TrackSkipped(current.listId, skippedDhikrId),
                    )
                    if (skipped != null) {
                        current = skipped
                        lastDispatchedTrackToken = skipped.trackToken
                        sessionToPersist = skipped
                        shouldPersist = true
                        if (skipped.status == FfiAdhkarPlaybackStatus.LOADING &&
                            status == PlaybackStatus.PAUSED &&
                            lastSkipResumeToken != skipped.trackToken
                        ) {
                            lastSkipResumeToken = skipped.trackToken
                            shouldResumeSkipped = true
                            return@synchronized
                        }
                    }
                }
            }

            // 3. Natural track completion (`PlaybackStatus.ENDED`) -> advance Play-All or end SINGLE
            if (status == PlaybackStatus.ENDED && prevStatus != PlaybackStatus.ENDED) {
                val next = reduceLocked(FfiAdhkarSessionEvent.TrackEnded(current.trackToken))
                sessionToPersist = next
                shouldPersist = true
                endedTransition = current to next
                return@synchronized
            }

            // 4. Playing: NEVER gate `LOADING -> PLAYING` on `status != prevStatus`, because switching
            //    directly between two playing tracks leaves Media3 status == PLAYING!
            if (status == PlaybackStatus.PLAYING) {
                val expectedDhikrId = current.items.getOrNull(current.index.toInt())?.dhikrId
                val trackMatches = trackId == null ||
                    expectedDhikrId == null ||
                    trackId == "$ADHKAR_TRACK_ID_PREFIX$expectedDhikrId"
                if (current.status == FfiAdhkarPlaybackStatus.LOADING && trackMatches) {
                    val started = reduceLocked(FfiAdhkarSessionEvent.PlayStarted(current.trackToken))
                    sessionToPersist = started
                    shouldPersist = true
                } else if (current.status == FfiAdhkarPlaybackStatus.PAUSED && prevStatus != PlaybackStatus.PLAYING) {
                    val resumed = reduceLocked(FfiAdhkarSessionEvent.PlayerResumed)
                    sessionToPersist = resumed
                    shouldPersist = true
                }
                return@synchronized
            }

            // 5. Paused: persist position & duration so cold-start resume seeks back cleanly
            if (status == PlaybackStatus.PAUSED &&
                (current.status == FfiAdhkarPlaybackStatus.PLAYING ||
                    (current.status == FfiAdhkarPlaybackStatus.LOADING &&
                        prevStatus != PlaybackStatus.PAUSED &&
                        lastSkipResumeToken != current.trackToken))
            ) {
                val pauseEvent = if (current.status == FfiAdhkarPlaybackStatus.PLAYING) {
                    FfiAdhkarSessionEvent.PlayerPaused
                } else {
                    FfiAdhkarSessionEvent.OtherAudioStarted
                }
                val paused = reduceLocked(pauseEvent)
                val posSec = (playerState.positionMs.coerceAtLeast(0L)).toDouble() / 1_000.0
                val durSec = if (playerState.durationMs > 0L) {
                    playerState.durationMs.toDouble() / 1_000.0
                } else {
                    paused?.durationSec
                }
                val saved = if (paused != null) {
                    reduceLocked(
                        FfiAdhkarSessionEvent.PositionSaved(
                            positionSec = posSec,
                            durationSec = durSec,
                        ),
                    )
                } else {
                    null
                }
                sessionToPersist = saved
                shouldPersist = true
                return@synchronized
            }

            // 6. Playback failure
            if (status == PlaybackStatus.ERROR && prevStatus != PlaybackStatus.ERROR) {
                val failed = reduceLocked(FfiAdhkarSessionEvent.PlayFailed(current.trackToken))
                sessionToPersist = failed
                shouldPersist = true
            }
        }

        if (shouldPersist) {
            persistSessionAsync(sessionToPersist, clockMs())
        }
        if (shouldResumeSkipped) {
            playerBridge.dispatch(AudioCommand.Play)
            return
        }
        endedTransition?.let { (prev, next) ->
            executeSessionDiff(
                previous = prev,
                next = next,
                artistLabel = lastArtistLabel,
                localizedListTitle = lastTitleOverrideByListId[prev.listId],
            )
        }
    }

    fun close() {
        scope.cancel()
    }

    private fun rememberMediaLabels(
        listId: String,
        artistLabel: String,
        localizedListTitle: String?,
    ) {
        if (artistLabel.isNotBlank()) {
            lastArtistLabel = artistLabel
        }
        if (!localizedListTitle.isNullOrBlank()) {
            lastTitleOverrideByListId[listId] = localizedListTitle
        }
    }

    private fun buildQueue(listId: String, isSaved: Boolean): FfiAdhkarPlayAllQueue? =
        runCatching {
            if (isSaved || listId == SAVED_ADHKAR_LIST_ID) {
                backend.buildPlayAllQueueForSaved()
            } else {
                backend.buildPlayAllQueueForSuperCategory(listId)
            }
        }.getOrNull()

    private fun reduceLocked(event: FfiAdhkarSessionEvent): FfiAdhkarPlaybackSession? {
        val nowMs = clockMs()
        val next = runCatching {
            backend.reduceSession(_session.value, event, nowMs)
        }.getOrElse { _session.value }
        _session.value = next
        return next
    }

    /**
     * Captures and dispatches `PositionSaved` whenever an active Adhkar clip transitions from
     * non-paused (`PLAYING` / `LOADING`) to `PAUSED` on the same `trackToken` (`adhkarPlaybackEngine.ts:265-281,447-450`).
     */
    private fun saveLivePositionIfPausedLocked(
        previous: FfiAdhkarPlaybackSession?,
        next: FfiAdhkarPlaybackSession?,
    ): FfiAdhkarPlaybackSession? {
        if (previous == null || next == null) return next
        if (previous.status == FfiAdhkarPlaybackStatus.PAUSED || next.status != FfiAdhkarPlaybackStatus.PAUSED) {
            return next
        }
        if (previous.trackToken != next.trackToken) return next
        val expectedDhikrId = next.items.getOrNull(next.index.toInt())?.dhikrId ?: return next
        val playerState = playerBridge.uiState.value
        val isLiveMatchingAdhkar = playerState.activeSource == AudioSourceKind.ADHKAR &&
            (playerState.currentTrack == null || stripAdhkarTrackPrefix(playerState.currentTrack?.id) == expectedDhikrId)
        val posMs: Long
        val durMs: Long
        if (isLiveMatchingAdhkar && (playerState.positionMs > 0L || playerState.durationMs > 0L)) {
            posMs = playerState.positionMs.coerceAtLeast(0L)
            durMs = playerState.durationMs.coerceAtLeast(0L)
        } else if (lastAdhkarPositionToken == next.trackToken && (lastAdhkarPositionMs > 0L || lastAdhkarDurationMs > 0L)) {
            posMs = lastAdhkarPositionMs.coerceAtLeast(0L)
            durMs = lastAdhkarDurationMs.coerceAtLeast(0L)
        } else {
            return next
        }
        val posSec = posMs.toDouble() / 1_000.0
        val durSec = if (durMs > 0L) durMs.toDouble() / 1_000.0 else next.durationSec
        return reduceLocked(
            FfiAdhkarSessionEvent.PositionSaved(
                positionSec = posSec,
                durationSec = durSec,
            ),
        )
    }

    private fun executeSessionDiff(
        previous: FfiAdhkarPlaybackSession?,
        next: FfiAdhkarPlaybackSession?,
        artistLabel: String,
        localizedListTitle: String?,
        resumeRestored: Boolean = false,
    ) {
        if (next == null) {
            lastDispatchedTrackToken = 0uL
            lastSkipResumeToken = 0uL
            if (previous != null && playerBridge.uiState.value.activeSource == AudioSourceKind.ADHKAR) {
                playerBridge.dispatch(AudioCommand.Stop)
            }
            return
        }

        val tokenChanged = previous == null ||
            previous.trackToken != next.trackToken ||
            next.trackToken != lastDispatchedTrackToken ||
            previous.listId != next.listId ||
            previous.mode != next.mode ||
            previous.index != next.index
        val activeState = playerBridge.uiState.value
        val isAdhkarChannel = activeState.activeSource == AudioSourceKind.ADHKAR
        val wantsPlayback = next.status == FfiAdhkarPlaybackStatus.LOADING ||
            next.status == FfiAdhkarPlaybackStatus.PLAYING

        if (tokenChanged) {
            if (wantsPlayback) {
                dispatchStartSession(next, artistLabel, localizedListTitle, autoPlay = true)
            } else if (isAdhkarChannel) {
                // Swiping while paused cues the target dhikr paused without auto-playing!
                dispatchStartSession(next, artistLabel, localizedListTitle, autoPlay = false)
            }
            return
        }

        if (resumeRestored && !isAdhkarChannel && wantsPlayback) {
            dispatchStartSession(next, artistLabel, localizedListTitle, autoPlay = true)
            return
        }

        if (previous.status != next.status) {
            when (next.status) {
                FfiAdhkarPlaybackStatus.PAUSED -> {
                    if (isAdhkarChannel) {
                        playerBridge.dispatch(AudioCommand.Pause)
                    }
                }
                FfiAdhkarPlaybackStatus.PLAYING, FfiAdhkarPlaybackStatus.LOADING -> {
                    val expectedDhikrId = next.items.getOrNull(next.index.toInt())?.dhikrId
                    val trackMatches = expectedDhikrId != null &&
                        activeState.currentTrack?.id == "$ADHKAR_TRACK_ID_PREFIX$expectedDhikrId"
                    if (isAdhkarChannel && trackMatches) {
                        playerBridge.dispatch(AudioCommand.Play)
                    } else {
                        dispatchStartSession(next, artistLabel, localizedListTitle, autoPlay = true)
                    }
                }
            }
        }
    }

    private fun dispatchStartSession(
        session: FfiAdhkarPlaybackSession,
        artistLabel: String,
        localizedListTitle: String?,
        autoPlay: Boolean,
    ) {
        val activeItem = session.items.getOrNull(session.index.toInt()) ?: return
        val resolvedTitle = localizedListTitle?.takeIf { it.isNotBlank() }
            ?: lastTitleOverrideByListId[session.listId]?.takeIf { it.isNotBlank() }
            ?: session.listTitle
        val resolvedArtist = artistLabel.takeIf { it.isNotBlank() }
            ?: lastArtistLabel.takeIf { it.isNotBlank() }
            ?: resolvedTitle
        val specs: List<FfiAdhkarItemSpec>
        val startIndex: Int

        if (session.mode == FfiAdhkarPlaybackMode.ALL) {
            val playableItems = session.items.filter { it.playable && !resolvedAudioPath(it).isNullOrBlank() }
            if (playableItems.isEmpty()) return
            specs = playableItems.map { item -> buildItemSpec(resolvedTitle, item, resolvedArtist) }
            startIndex = playableItems.indexOfFirst { it.dhikrId == activeItem.dhikrId }.coerceAtLeast(0)
        } else {
            val audio = resolvedAudioPath(activeItem)
            if (!activeItem.playable || audio.isNullOrBlank()) return
            specs = listOf(buildItemSpec(resolvedTitle, activeItem, resolvedArtist))
            startIndex = 0
        }

        lastDispatchedTrackToken = session.trackToken
        playerBridge.dispatch(
            AudioCommand.StartAdhkarSession(
                categoryId = session.listId,
                categoryTitle = resolvedTitle,
                items = specs,
                startIndex = startIndex,
                autoPlay = autoPlay,
            ),
        )
        if (autoPlay && session.positionSec > 0.5) {
            playerBridge.dispatch(AudioCommand.SeekTo((session.positionSec * 1_000.0).toLong()))
        }
        if (session.mode == FfiAdhkarPlaybackMode.SINGLE) {
            playerBridge.dispatch(
                AudioCommand.SetRepeatMode(if (session.loopSingle) RepeatMode.ONE else RepeatMode.OFF),
            )
        } else {
            playerBridge.dispatch(AudioCommand.SetRepeatMode(RepeatMode.OFF))
        }
    }

    private fun buildItemSpec(
        resolvedTitle: String,
        item: FfiAdhkarPlayAllItem,
        resolvedArtist: String,
    ): FfiAdhkarItemSpec {
        val rawUrl = resolvedAudioPath(item).orEmpty()
        return FfiAdhkarItemSpec(
            track = FfiAudioTrack(
                id = "$ADHKAR_TRACK_ID_PREFIX${item.dhikrId}",
                source = FfiAudioSourceKind.ADHKAR,
                title = resolvedTitle,
                subtitle = item.preview.ifBlank { resolvedTitle },
                artist = resolvedArtist,
                url = rawUrl,
                localPath = item.audioFile,
                artworkUrl = null,
                durationMs = null,
                surah = null,
                ayah = null,
                reciterId = null,
                rewayahId = null,
            ),
            repeatCount = 1u.toUShort(),
        )
    }

    private fun resolvedAudioPath(item: FfiAdhkarPlayAllItem): String? =
        item.audioFile?.takeIf { it.isNotBlank() } ?: item.remoteUrl?.takeIf { it.isNotBlank() }

    private fun restorePersistedSessionBlocking(nowMs: Long): RestoreSessionOutcome {
        val rawResult = runCatching { backend.getPreference(ADHKAR_SESSION_PREF_KEY) }
        if (rawResult.isFailure) return RestoreSessionOutcome.TransientFailure
        val raw = rawResult.getOrNull() ?: return RestoreSessionOutcome.EmptyOrExpired
        val decoded = AdhkarSessionJson.decode(raw)
        if (decoded == null) {
            runCatching { backend.deletePreference(ADHKAR_SESSION_PREF_KEY) }
            return RestoreSessionOutcome.EmptyOrExpired
        }
        val tzOffsetSeconds = AdhkarLocalTime.tzOffsetSeconds(nowMs)
        val restoredResult = runCatching { backend.restoreSession(decoded, tzOffsetSeconds, nowMs) }
        if (restoredResult.isFailure) {
            // Transient error (e.g. `DatabaseNotOpen("adhkar.json")` during Phase 1 `openFast()`):
            // NEVER delete `"adhkar-session-v1"`; preserve for retry once catalog hydration finishes.
            return RestoreSessionOutcome.TransientFailure
        }
        val restored = restoredResult.getOrNull()
        return if (restored != null) {
            RestoreSessionOutcome.Restored(restored)
        } else {
            runCatching { backend.deletePreference(ADHKAR_SESSION_PREF_KEY) }
            RestoreSessionOutcome.EmptyOrExpired
        }
    }

    private fun persistSessionAsync(session: FfiAdhkarPlaybackSession?, nowMs: Long) {
        scope.launch(ioDispatcher) {
            persistSessionBlocking(session, nowMs)
        }
    }

    private fun persistSessionBlocking(session: FfiAdhkarPlaybackSession?, nowMs: Long) {
        if (session == null) {
            runCatching { backend.deletePreference(ADHKAR_SESSION_PREF_KEY) }
        } else {
            runCatching {
                backend.setPreference(ADHKAR_SESSION_PREF_KEY, AdhkarSessionJson.encode(session), nowMs)
            }
        }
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

    fun put(dhikrId: String, value: FfiResolvedAdhkarQuranPassages?) {
        entries[dhikrId] = Entry(value)
    }

    /** Pre-resolves any uncached dhikr IDs off-main so UI composition reads strictly from RAM. */
    fun prefetchBlocking(dhikrIds: Iterable<String>, backend: AdhkarBackend) {
        for (id in dhikrIds) {
            if (id.isNotBlank() && !entries.containsKey(id)) {
                val resolved = runCatching { backend.resolvedQuranPassages(id) }.getOrNull()
                entries[id] = Entry(resolved)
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
    ) = coordinator.pressCard(listId, dhikrId, isSaved, artistLabel, localizedListTitle)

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

/**
 * Lossless JSON codec persisting [FfiAdhkarPlaybackSession] in Rust `UserDb` (`adhkar-session-v1`),
 * 100% schema-compatible with Rust A10 migration (`crates/bayaan-db/src/user_migrate.rs:6265-6408`)
 * and iOS `Codable` (lowercase `"all"`/`"single"` and `"paused"`/`"playing"`/`"loading"`, while
 * decoding both lowercase and uppercase enum values case-insensitively).
 */
internal object AdhkarSessionJson {
    fun encode(session: FfiAdhkarPlaybackSession): String = buildJsonObject {
        put("listId", session.listId)
        put("listTitle", session.listTitle)
        put("index", session.index.toInt())
        put(
            "mode",
            when (session.mode) {
                FfiAdhkarPlaybackMode.ALL -> "all"
                FfiAdhkarPlaybackMode.SINGLE -> "single"
            },
        )
        put("loopSingle", session.loopSingle)
        put(
            "status",
            when (session.status) {
                FfiAdhkarPlaybackStatus.PLAYING -> "playing"
                FfiAdhkarPlaybackStatus.PAUSED -> "paused"
                FfiAdhkarPlaybackStatus.LOADING -> "loading"
            },
        )
        put("error", session.error)
        put("trackToken", session.trackToken.toLong())
        put("positionSec", session.positionSec)
        if (session.durationSec != null) put("durationSec", session.durationSec)
        put("lastActiveAtMs", session.lastActiveAtMs)
        put(
            "items",
            buildJsonArray {
                for (item in session.items) {
                    add(
                        buildJsonObject {
                            put("index", item.index.toInt())
                            put("dhikrId", item.dhikrId)
                            put("categoryId", item.categoryId)
                            if (item.audioFile != null) put("audioFile", item.audioFile)
                            if (item.remoteUrl != null) put("remoteUrl", item.remoteUrl)
                            put("playable", item.playable)
                            put("repeatCount", item.repeatCount.toInt())
                            put("preview", item.preview)
                        },
                    )
                }
            },
        )
    }.toString()

    fun decode(raw: String): FfiAdhkarPlaybackSession? = runCatching {
        val obj = Json.parseToJsonElement(raw).jsonObject
        val arr = obj["items"] as? JsonArray ?: return@runCatching null
        val listId = obj["listId"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
            ?: return@runCatching null
        val items = ArrayList<FfiAdhkarPlayAllItem>(arr.size)
        for (i in 0 until arr.size) {
            val it = arr[i] as? JsonObject ?: continue
            val dhikrId = it["dhikrId"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s.isNotBlank() }
                ?: continue
            items += FfiAdhkarPlayAllItem(
                index = (it["index"]?.jsonPrimitive?.intOrNull ?: i).coerceAtLeast(0).toUInt(),
                dhikrId = dhikrId,
                categoryId = it["categoryId"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                audioFile = it["audioFile"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s.isNotEmpty() },
                remoteUrl = it["remoteUrl"]?.jsonPrimitive?.contentOrNull?.takeIf { s -> s.isNotEmpty() },
                playable = it["playable"]?.jsonPrimitive?.booleanOrNull ?: true,
                repeatCount = (it["repeatCount"]?.jsonPrimitive?.intOrNull ?: 1).coerceAtLeast(1).toUShort(),
                preview = it["preview"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            )
        }
        val modeRaw = obj["mode"]?.jsonPrimitive?.contentOrNull?.trim()?.lowercase(Locale.ROOT) ?: "all"
        val mode = when (modeRaw) {
            "single" -> FfiAdhkarPlaybackMode.SINGLE
            "all" -> FfiAdhkarPlaybackMode.ALL
            else -> FfiAdhkarPlaybackMode.valueOf(modeRaw.uppercase(Locale.ROOT))
        }
        val statusRaw = obj["status"]?.jsonPrimitive?.contentOrNull?.trim()?.lowercase(Locale.ROOT) ?: "paused"
        val status = when (statusRaw) {
            "playing" -> FfiAdhkarPlaybackStatus.PLAYING
            "loading" -> FfiAdhkarPlaybackStatus.LOADING
            "paused" -> FfiAdhkarPlaybackStatus.PAUSED
            else -> FfiAdhkarPlaybackStatus.valueOf(statusRaw.uppercase(Locale.ROOT))
        }
        val rawIndex = (obj["index"]?.jsonPrimitive?.intOrNull ?: 0).coerceAtLeast(0)
        val clampedIndex = if (items.isEmpty()) 0 else rawIndex.coerceAtMost(items.lastIndex)
        FfiAdhkarPlaybackSession(
            listId = listId,
            listTitle = obj["listTitle"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            items = items,
            index = clampedIndex.toUInt(),
            mode = mode,
            loopSingle = obj["loopSingle"]?.jsonPrimitive?.booleanOrNull ?: false,
            status = status,
            error = obj["error"]?.jsonPrimitive?.booleanOrNull ?: false,
            trackToken = (obj["trackToken"]?.jsonPrimitive?.longOrNull ?: 1L).coerceAtLeast(0L).toULong(),
            positionSec = (obj["positionSec"]?.jsonPrimitive?.doubleOrNull ?: 0.0)
                .let { if (it.isFinite() && it >= 0.0) it else 0.0 },
            durationSec = obj["durationSec"]?.jsonPrimitive?.doubleOrNull
                ?.takeIf { it.isFinite() && it >= 0.0 },
            lastActiveAtMs = obj["lastActiveAtMs"]?.jsonPrimitive?.longOrNull ?: System.currentTimeMillis(),
        )
    }.getOrNull()
}
