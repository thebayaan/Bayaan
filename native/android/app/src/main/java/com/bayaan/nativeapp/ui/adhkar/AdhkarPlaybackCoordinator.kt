package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.FfiActiveAdhkarSessionSummary
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAdhkarPlayAllItem
import com.bayaan.core.ffi.FfiAdhkarPlayAllQueue
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSessionEvent
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.core.models.AudioTrack as FfiAudioTrack
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** How often the place in a playing dhikr is saved, like Quran playback. */
private const val POSITION_SAVE_INTERVAL_MS = 10_000L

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

    /** Held from a user's play intent until its player commands are sent, so quick taps stay in order. */
    private val intentMutex = Mutex()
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
    @Volatile private var lastObservedSource: AudioSourceKind? = null
    @Volatile private var lastPeriodicSaveMs: Long = 0L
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

    /**
     * Where the dhikr of [trackId] stands in the whole list [listId] and how long that list is, or
     * null. The player's own queue holds one clip for a single card and leaves out rows without
     * audio, so the lock screen's "4 of 23" comes from here (`LockScreenService.ts:116-121`).
     */
    internal fun listPosition(listId: String, trackId: String?): Pair<Int, Int>? {
        val items = _session.value?.takeIf { it.listId == listId }?.items ?: return null
        val dhikrId = stripAdhkarTrackPrefix(trackId) ?: return null
        val index = items.indexOfFirst { it.dhikrId == dhikrId }
        return if (index < 0) null else (index + 1) to items.size
    }

    /** Runs [block] on [ioDispatcher], strictly in the order the callers asked for it. */
    private fun launchIntent(block: () -> Unit) {
        // Undispatched: the caller takes its place in the mutex queue before this returns.
        scope.launch(Dispatchers.Unconfined, start = CoroutineStart.UNDISPATCHED) {
            intentMutex.withLock {
                withContext(ioDispatcher) { block() }
            }
        }
    }

    /** Runs [block] right away, or after the intents that are still being carried out. */
    private fun runIntent(block: () -> Unit) {
        if (!intentMutex.tryLock()) {
            launchIntent(block)
            return
        }
        try {
            block()
        } finally {
            intentMutex.unlock()
        }
    }

    /**
     * Handles Play/Pause tap on an individual dhikr card inside [DhikrReaderScreen].
     *
     * [fallbackDhikr] is the dhikr on the card. The Saved reader keeps showing a dhikr that was
     * unsaved in it, and that dhikr is no longer in the stored Saved list.
     */
    fun pressCard(
        listId: String,
        dhikrId: String,
        isSaved: Boolean,
        artistLabel: String,
        localizedListTitle: String? = null,
        fallbackDhikr: FfiDhikrEntry? = null,
    ) {
        rememberMediaLabels(listId, artistLabel, localizedListTitle)
        launchIntent {
            val toggled = synchronized(stateLock) { toggleCurrentDhikrLocked(listId, dhikrId) }
            if (toggled != null) {
                val (previous, next) = toggled
                persistSessionBlocking(next, clockMs())
                executeSessionDiff(previous, next, artistLabel, localizedListTitle, resumeRestored = true)
                return@launchIntent
            }
            val queue = queueWithDhikr(listId, dhikrId, isSaved, localizedListTitle, fallbackDhikr)
                ?: return@launchIntent
            val index = queue.items.indexOfFirst { it.dhikrId == dhikrId }
            if (index < 0) return@launchIntent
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

    /** Pauses or resumes the session when [dhikrId] of [listId] is its current dhikr, else null. */
    private fun toggleCurrentDhikrLocked(
        listId: String,
        dhikrId: String,
    ): Pair<FfiAdhkarPlaybackSession, FfiAdhkarPlaybackSession?>? {
        val previous = _session.value?.takeIf { it.listId == listId } ?: return null
        val current = previous.items.getOrNull(previous.index.toInt()) ?: return null
        if (current.dhikrId != dhikrId || !current.playable) return null
        val updated = saveLivePositionIfPausedLocked(previous, reduceLocked(FfiAdhkarSessionEvent.Toggle))
        sessionHydrationCompleted = true
        _armedRepeatDhikrIds.update { it - dhikrId }
        return previous to updated
    }

    /** The queue of [listId] that contains [dhikrId], also when it was just removed from Saved. */
    private fun queueWithDhikr(
        listId: String,
        dhikrId: String,
        isSaved: Boolean,
        localizedListTitle: String?,
        fallbackDhikr: FfiDhikrEntry?,
    ): FfiAdhkarPlayAllQueue? {
        val stored = buildQueue(listId, isSaved)
        if (stored != null && stored.items.any { it.dhikrId == dhikrId }) return stored

        val live = _session.value
        if (live != null && live.listId == listId && live.items.any { it.dhikrId == dhikrId }) {
            return queueOf(listId, live.listTitle, live.items)
        }

        if (fallbackDhikr == null || !(isSaved || listId == SAVED_ADHKAR_LIST_ID)) return stored
        val storedItems = stored?.items.orEmpty()
        val item = FfiAdhkarPlayAllItem(
            index = storedItems.size.toUInt(),
            dhikrId = fallbackDhikr.id,
            categoryId = fallbackDhikr.categoryId,
            audioFile = fallbackDhikr.audioFile,
            remoteUrl = fallbackDhikr.audioUrl,
            playable = !fallbackDhikr.audioFile.isNullOrBlank() || !fallbackDhikr.audioUrl.isNullOrBlank(),
            repeatCount = fallbackDhikr.repeatCount,
            preview = runCatching { backend.previewText(fallbackDhikr.arabic) }.getOrDefault(""),
        )
        return queueOf(
            listId = SAVED_ADHKAR_LIST_ID,
            listTitle = stored?.listTitle ?: localizedListTitle.orEmpty(),
            items = storedItems + item,
        )
    }

    private fun queueOf(
        listId: String,
        listTitle: String,
        items: List<FfiAdhkarPlayAllItem>,
    ) = FfiAdhkarPlayAllQueue(
        listId = listId,
        listTitle = listTitle,
        listArabicTitle = null,
        items = items,
        playableCount = items.count { it.playable }.toUInt(),
        firstPlayableIndex = items.indexOfFirst { it.playable }.takeIf { it >= 0 }?.toUInt(),
    )

    /**
     * The Adhkar widget's play button (`services/adhkar/playback/widgetPlay.ts:9-62`). It always
     * plays, never pauses: it starts Play All of [superId] at [dhikrId] (null: from the start), or
     * resumes a session of that list and moves it there. A dhikr without audio starts from the next
     * one that has some. Returns false when there is nothing to play.
     */
    suspend fun playFromWidget(
        superId: String,
        dhikrId: String?,
        artistLabel: String = "",
        localizedListTitle: String? = null,
    ): Boolean {
        hydrateSessionIfNeeded()
        return intentMutex.withLock {
            withContext(ioDispatcher) {
                val queue = buildQueue(superId, isSaved = false) ?: return@withContext false
                val requested = dhikrId?.let { id -> queue.items.indexOfFirst { it.dhikrId == id } } ?: -1
                val target = queue.items.drop(requested.coerceAtLeast(0)).firstOrNull { it.playable }
                    ?: return@withContext false
                rememberMediaLabels(queue.listId, artistLabel, localizedListTitle)
                val (previous, next) = synchronized(stateLock) {
                    val prev = _session.value
                    // Play All on this list would toggle it, so resume it instead.
                    if (prev.isPlayAllOf(queue.listId) && prev?.status == FfiAdhkarPlaybackStatus.PAUSED) {
                        reduceLocked(FfiAdhkarSessionEvent.Toggle)
                    }
                    if (!_session.value.isPlayAllOf(queue.listId)) {
                        reduceLocked(FfiAdhkarSessionEvent.PressPlayAll(queue = queue))
                    }
                    val started = _session.value
                    if (started?.items?.getOrNull(started.index.toInt())?.dhikrId != target.dhikrId) {
                        reduceLocked(FfiAdhkarSessionEvent.SwipedTo(queue.listId, target.dhikrId))
                    }
                    sessionHydrationCompleted = true
                    prev to _session.value
                }
                persistSessionBlocking(next, clockMs())
                executeSessionDiff(previous, next, artistLabel, localizedListTitle, resumeRestored = true)
                true
            }
        }
    }

    private fun FfiAdhkarPlaybackSession?.isPlayAllOf(listId: String): Boolean =
        this != null && mode == FfiAdhkarPlaybackMode.ALL && this.listId == listId

    /** Handles Play-All / Pause / Resume CTA on Category Detail or Saved Adhkar screens. */
    fun pressPlayAll(
        listId: String,
        isSaved: Boolean,
        artistLabel: String,
        localizedListTitle: String? = null,
    ) {
        rememberMediaLabels(listId, artistLabel, localizedListTitle)
        launchIntent {
            val queue = buildQueue(listId, isSaved) ?: return@launchIntent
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
        runIntent {
            val (previous, next) = synchronized(stateLock) {
                val prev = _session.value ?: return@runIntent
                val reduced = reduceLocked(FfiAdhkarSessionEvent.Toggle)
                val updated = saveLivePositionIfPausedLocked(prev, reduced)
                sessionHydrationCompleted = true
                prev to updated
            }
            persistSessionAsync(next, clockMs())
            executeSessionDiff(previous, next, artistLabel, localizedListTitle, resumeRestored = true)
        }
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
        // The player goes idle because of this stop; that must not pause a session started since.
        if (lastObservedSource == AudioSourceKind.ADHKAR) lastObservedSource = null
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
     *   and updates Media3 repeat mode strictly on the Adhkar channel. The session carries it then,
     *   so the dhikr is not armed as well: Repeat ends with its session.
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
                _armedRepeatDhikrIds.update { it - dhikrId }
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

    /** Forgets Repeat switched on before playing; it lasts only as long as the reader is open. */
    fun clearArmedRepeat() {
        _armedRepeatDhikrIds.value = emptySet()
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
        runIntent {
            val (previous, next) = synchronized(stateLock) {
                val prev = _session.value ?: return@runIntent
                if (prev.listId != listId || prev.mode != FfiAdhkarPlaybackMode.ALL) return@runIntent
                val updated = reduceLocked(FfiAdhkarSessionEvent.SwipedTo(listId = listId, dhikrId = dhikrId))
                prev to updated
            }
            if (previous == next) return@runIntent
            persistSessionAsync(next, clockMs())
            executeSessionDiff(previous, next, artistLabel, localizedListTitle)
        }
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
     * - Detects another audio source (Quran `MAIN` / `MUSHAF`) taking over (`OtherAudioStarted`), but
     *   not its remaining ticks while an adhkar start is still on its way to the player
     * - Pauses the session when the player was stopped from outside the adhkar screens
     * - Detects track auto-advance / lock-screen Next/Previous (`TrackSkipped`) BEFORE status checks
     * - Handles `PlaybackStatus.ENDED` (`TrackEnded`) and routes through `executeSessionDiff`
     * - Transitions `LOADING -> PLAYING` (`PlayStarted`) even when `playerState.status` stays `PLAYING`
     *   across consecutive tracks (preventing infinite loading spinner traps!)
     * - Saves `PositionSaved` on pause and every 10 s while playing, and handles `PlaybackStatus.ERROR` (`PlayFailed`).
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
            val prevSource = lastObservedSource
            lastObservedPlayerStatus = status
            lastObservedTrackId = trackId
            lastObservedSource = activeSource

            var current = _session.value ?: return

            // 1. Another audio channel claimed focus -> pause Adhkar session & preserve mid-clip position
            if (activeSource != null && activeSource != AudioSourceKind.ADHKAR) {
                val tookOver = prevSource != activeSource ||
                    trackId != prevTrackId ||
                    (status.isRunning() && !prevStatus.isRunning())
                if (tookOver && current.status != FfiAdhkarPlaybackStatus.PAUSED) {
                    val paused = reduceLocked(FfiAdhkarSessionEvent.OtherAudioStarted)
                    val saved = saveLivePositionIfPausedLocked(current, paused)
                    sessionToPersist = saved
                    shouldPersist = true
                }
                return@synchronized
            }

            // Stopped or dismissed from outside. Only the step away from ADHKAR counts: before it, a
            // new session's start may still be on its way.
            if (activeSource == null) {
                if (prevSource == AudioSourceKind.ADHKAR &&
                    status != PlaybackStatus.PAUSED &&
                    current.status != FfiAdhkarPlaybackStatus.PAUSED
                ) {
                    val paused = reduceLocked(FfiAdhkarSessionEvent.OtherAudioStarted)
                    sessionToPersist = saveLivePositionIfPausedLocked(current, paused)
                    shouldPersist = true
                }
                return@synchronized
            }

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
                    lastPeriodicSaveMs = clockMs()
                    sessionToPersist = started
                    shouldPersist = true
                } else if (current.status == FfiAdhkarPlaybackStatus.PAUSED &&
                    (prevStatus != PlaybackStatus.PLAYING || prevSource != AudioSourceKind.ADHKAR)
                ) {
                    val resumed = reduceLocked(FfiAdhkarSessionEvent.PlayerResumed)
                    lastPeriodicSaveMs = clockMs()
                    sessionToPersist = resumed
                    shouldPersist = true
                } else if (current.status == FfiAdhkarPlaybackStatus.PLAYING && liveTrackMatches) {
                    // The app can be killed while it plays, without a pause to save the place.
                    val nowMs = clockMs()
                    if (nowMs - lastPeriodicSaveMs !in 0L until POSITION_SAVE_INTERVAL_MS) {
                        lastPeriodicSaveMs = nowMs
                        sessionToPersist = reduceLocked(
                            FfiAdhkarSessionEvent.PositionSaved(
                                positionSec = playerState.positionMs.coerceAtLeast(0L).toDouble() / 1_000.0,
                                durationSec = playerState.durationMs.takeIf { it > 0L }?.let { it.toDouble() / 1_000.0 },
                            ),
                        )
                        shouldPersist = true
                    }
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

    private fun PlaybackStatus.isRunning(): Boolean =
        this == PlaybackStatus.PLAYING || this == PlaybackStatus.LOADING || this == PlaybackStatus.BUFFERING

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
                    // Paused before the player applied the start: it must still get the pause.
                    val startInFlight = previous.status == FfiAdhkarPlaybackStatus.LOADING &&
                        lastDispatchedTrackToken == next.trackToken
                    if (isAdhkarChannel || startInFlight) {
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
