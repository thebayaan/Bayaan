package com.bayaan.nativeapp.media.car

import android.os.Bundle
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaLibraryService.LibraryParams
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionError
import androidx.media3.session.SessionResult
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarTabKind
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.media.BayaanAudioRuntime
import com.bayaan.nativeapp.media.RemoteCapabilitiesMapper
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.guava.future
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Production drop-in [MediaLibrarySession.Callback] implementing the complete Android Auto
 * experience for `BayaanMediaService`:
 * - Enforces [CarControllerPolicy] caller allowlist & custom command gating.
 * - Tracks connected car controllers & toggles Rust `audioSetCarMode(true/false)` via
 *   [CarSnapshotStore].
 * - Serves the full 4-tab browse tree via [CarBrowseTree] (`onGetLibraryRoot`, `onGetChildren`,
 *   `onGetItem`, `onSubscribe`/`onUnsubscribe`) and pushes `notifyChildrenChanged` when the
 *   Rust snapshot updates.
 * - Handles Android Auto voice & text search (`onSearch`, `onGetSearchResult`) via [CarSearch].
 * - Handles all 7 [FfiCarPlayRequest] playback requests (`onSetMediaItems`, `onPlaybackResumption`)
 *   and custom Now Playing commands (`bayaan.cycleRate`, `bayaan.toggleLove`, `bayaan.cycleRepeat`)
 *   via [CarPlaybackExecutor].
 */
@androidx.annotation.OptIn(UnstableApi::class)
class CarMediaLibraryCallback(
    private val ownPackage: String,
    private val snapshotStore: CarSnapshotStore,
    private val carSearch: CarSearch,
    private val playbackExecutor: CarPlaybackExecutor,
    private val playerBridgeProvider: () -> PlayerBridge?,
    private val scope: CoroutineScope,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val isLightArtworkProvider: () -> Boolean = { false },
    private val emptyMessageProvider: () -> String = { "Nothing here yet" },
    private val tabTitleResolver: ((FfiCarTabKind) -> String)? = null,
    private val defaultDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val engineEventsProvider: () -> Flow<FfiEngineEvent>? = {
        BayaanAudioRuntime.repository?.engineEvents
    },
) : MediaLibrarySession.Callback {

    private val carControllers = Collections.newSetFromMap(
        ConcurrentHashMap<MediaSession.ControllerInfo, Boolean>(),
    )
    private val subscriptions = Collections.newSetFromMap(
        ConcurrentHashMap<Pair<MediaSession.ControllerInfo, String>, Boolean>(),
    )

    @Volatile
    private var attachedSession: MediaLibrarySession? = null

    private var lastButtonState: ButtonState? = null

    /** Localized names of the 10-second buttons; read off the main thread by the first sync. */
    private var skipButtonLabels: Pair<String, String>? = null

    private var libraryChangesJob: Job? = null
    private var buttonContextJob: Job? = null

    private val snapshotListener: () -> Unit = {
        scope.launch {
            notifyAllSubscribedNodes()
        }
    }

    /** Binds this callback to the live [MediaLibrarySession] so snapshot/state pushes update Auto. */
    fun attachSession(session: MediaLibrarySession) {
        attachedSession = session
        snapshotStore.addSnapshotListener(snapshotListener)
        libraryChangesJob?.cancel()
        libraryChangesJob = scope.launch { refreshOnChangesWhileConnected() }
        syncMediaButtonPreferencesAsync(force = true)
        buttonContextJob?.cancel()
        buttonContextJob = scope.launch {
            val channels = (playerBridgeProvider()?.uiState ?: flowOf(PlayerUiState()))
                .map { it.activeChannel }
                .distinctUntilChanged()
            combine(snapshotStore.isCarConnected, channels) { connected, channel -> connected to channel }
                .collect { syncMediaButtonPreferencesSuspended() }
        }
    }

    /** Detaches from the session cleanly on service destruction. */
    fun detachSession() {
        snapshotStore.removeSnapshotListener(snapshotListener)
        libraryChangesJob?.cancel()
        libraryChangesJob = null
        buttonContextJob?.cancel()
        buttonContextJob = null
        if (carControllers.isNotEmpty()) {
            carControllers.clear()
            snapshotStore.setCarConnected(false)
        }
        subscriptions.clear()
        attachedSession = null
        lastButtonState = null
    }

    /**
     * Keeps the car's lists current while driving, as `CarSnapshotService.ts` does: rebuilds when
     * the user's library changes and at each tenth of the surah being played (saving a playback
     * position emits no engine event). Connecting already refreshes, so nothing runs before that.
     */
    internal suspend fun refreshOnChangesWhileConnected() {
        snapshotStore.isCarConnected.collectLatest { connected ->
            if (!connected) return@collectLatest
            val libraryChanges = (engineEventsProvider() ?: emptyFlow<FfiEngineEvent>())
                .filter { changesCarLists(it) }
                .map { }
            val progressSteps = (playerBridgeProvider()?.uiState ?: emptyFlow<PlayerUiState>())
                .map { it.currentTrack?.id to progressStep(it.positionMs, it.durationMs) }
                .distinctUntilChanged()
                .drop(1)
                .map { }
            merge(libraryChanges, progressSteps).collect { snapshotStore.scheduleRefresh() }
        }
    }

    private fun changesCarLists(event: FfiEngineEvent): Boolean = when (event) {
        is FfiEngineEvent.UserDataChanged -> event.domains.any { it in CAR_LIST_DOMAINS }
        is FfiEngineEvent.AssetsHydrated, is FfiEngineEvent.CatalogUpdated -> true
        else -> false
    }

    private fun progressStep(positionMs: Long, durationMs: Long): Long =
        if (durationMs > 0L) (positionMs * PROGRESS_STEPS / durationMs).coerceIn(0L, PROGRESS_STEPS) else 0L

    /** Refreshes the session's action buttons off the main thread (`R1-MAJOR-2`). */
    fun syncMediaButtonPreferencesAsync(force: Boolean = false) {
        scope.launch {
            syncMediaButtonPreferencesSuspended(force = force)
        }
    }

    /** Suspends to read `isCurrentTrackLoved` on [ioDispatcher], then updates session buttons on Main. */
    suspend fun syncMediaButtonPreferencesSuspended(force: Boolean = false) {
        val (isLoved, labels) = withContext(ioDispatcher) {
            playbackExecutor.isCurrentTrackLoved() to playbackExecutor.skipButtonLabels()
        }
        skipButtonLabels = labels
        val repeatMode = playerBridgeProvider()?.uiState?.value?.repeatMode ?: RepeatMode.OFF
        applyMediaButtonPreferences(isLoved = isLoved, repeatMode = repeatMode, force = force)
    }

    /**
     * Applies already-computed button preferences directly on the Main thread (zero SQLite/JNI).
     *
     * Android Auto and the phone's media controls read the same platform session, so it carries
     * Speed, Repeat and Love while a car is connected and the 10-second buttons otherwise.
     */
    fun applyMediaButtonPreferences(
        isLoved: Boolean,
        repeatMode: RepeatMode,
        force: Boolean = false,
    ) {
        val session = attachedSession ?: return
        val next = ButtonState(
            carConnected = snapshotStore.isCarConnected.value,
            channel = playerBridgeProvider()?.uiState?.value?.activeChannel ?: FfiAudioChannel.IDLE,
            isLoved = isLoved,
            repeatMode = repeatMode,
            skipLabels = skipButtonLabels,
        )
        if (!force && next == lastButtonState) return
        lastButtonState = next
        val labels = next.skipLabels
        val buttons: ImmutableList<CommandButton> = when {
            next.carConnected -> CarSessionCommands.buildMediaButtonPreferences(
                isLoved = isLoved,
                repeatMode = repeatMode,
                channel = next.channel,
            )
            labels != null -> CarSessionCommands.buildPhoneMediaButtonPreferences(
                channel = next.channel,
                skipBackLabel = labels.first,
                skipForwardLabel = labels.second,
            )
            else -> ImmutableList.of()
        }
        session.setMediaButtonPreferences(buttons)
    }

    /** Schedules an off-main refresh of the session's action buttons. */
    fun syncMediaButtonPreferences(force: Boolean = false) {
        syncMediaButtonPreferencesAsync(force = force)
    }

    /** Returns how many Android Auto / AAOS controllers are currently connected. */
    fun connectedCarControllerCount(): Int = carControllers.size

    override fun onConnect(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
    ): MediaSession.ConnectionResult {
        val result = CarControllerPolicy.evaluateConnection(
            session = session,
            controller = controller,
            ownPackage = ownPackage,
        )
        if (result.isAccepted && CarControllerPolicy.isCarController(session, controller)) {
            if (carControllers.add(controller) && carControllers.size == 1) {
                snapshotStore.setCarConnected(true)
            }
        }
        return result
    }

    override fun onDisconnected(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
    ) {
        subscriptions.removeAll { it.first == controller }
        if (carControllers.remove(controller) && carControllers.isEmpty()) {
            snapshotStore.setCarConnected(false)
        }
    }

    /** Executes one of the [CarSessionCommands] custom commands. */
    fun executeCustomAction(action: String): SessionResult {
        val (result, shouldSync) = executeCustomActionWorker(action)
        if (shouldSync) {
            syncMediaButtonPreferencesAsync(force = true)
        }
        return result
    }

    private fun executeCustomActionWorker(action: String): Pair<SessionResult, Boolean> {
        var shouldSync = false
        val handled = when (action) {
            CarSessionCommands.ACTION_CYCLE_RATE -> playbackExecutor.cyclePlaybackRate() != null
            CarSessionCommands.ACTION_TOGGLE_LOVE -> {
                shouldSync = true
                playbackExecutor.toggleCurrentTrackLove() != null
            }
            CarSessionCommands.ACTION_CYCLE_REPEAT -> {
                shouldSync = true
                playbackExecutor.cycleRepeatMode()
            }
            CarSessionCommands.ACTION_SEEK_BACK ->
                playbackExecutor.seekBy(-RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS)
            CarSessionCommands.ACTION_SEEK_FORWARD ->
                playbackExecutor.seekBy(RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS)
            else -> false
        }
        val result = if (handled) {
            SessionResult(SessionResult.RESULT_SUCCESS)
        } else {
            SessionResult(SessionError.ERROR_NOT_SUPPORTED)
        }
        return result to shouldSync
    }

    override fun onCustomCommand(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
        customCommand: SessionCommand,
        args: Bundle,
    ): ListenableFuture<SessionResult> = scope.future {
        val (result, shouldSync) = withContext(ioDispatcher) {
            executeCustomActionWorker(customCommand.customAction)
        }
        if (shouldSync) {
            syncMediaButtonPreferencesSuspended(force = true)
        }
        result
    }

    override fun onGetLibraryRoot(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        params: LibraryParams?,
    ): ListenableFuture<LibraryResult<MediaItem>> =
        Futures.immediateFuture(LibraryResult.ofItem(CarBrowseTree.root(), params))

    override fun onSubscribe(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        parentId: String,
        params: LibraryParams?,
    ): ListenableFuture<LibraryResult<Void>> {
        subscriptions.add(browser to parentId)
        return Futures.immediateFuture(LibraryResult.ofVoid())
    }

    override fun onUnsubscribe(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        parentId: String,
    ): ListenableFuture<LibraryResult<Void>> {
        subscriptions.remove(browser to parentId)
        return Futures.immediateFuture(LibraryResult.ofVoid())
    }

    override fun onGetChildren(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        parentId: String,
        page: Int,
        pageSize: Int,
        params: LibraryParams?,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> = scope.future {
        val paged = withContext(ioDispatcher) {
            val snapshot = snapshotStore.ensureLoaded()
            val all = CarBrowseTree.children(
                parentId = parentId,
                snapshot = snapshot,
                isLightArtwork = isLightArtworkProvider(),
                emptyMessage = emptyMessageProvider(),
                tabTitleResolver = tabTitleResolver,
            )
            CarBrowseTree.slice(all, page = page, pageSize = pageSize)
        }
        LibraryResult.ofItemList(ImmutableList.copyOf(paged), params)
    }

    override fun onGetItem(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        mediaId: String,
    ): ListenableFuture<LibraryResult<MediaItem>> = scope.future {
        val item = withContext(ioDispatcher) {
            val snapshot = snapshotStore.ensureLoaded()
            CarBrowseTree.getItem(
                mediaId = mediaId,
                snapshot = snapshot,
                isLightArtwork = isLightArtworkProvider(),
                tabTitleResolver = tabTitleResolver,
            )
        } ?: return@future LibraryResult.ofError(
            SessionError(SessionError.ERROR_BAD_VALUE, "Media item not found: $mediaId"),
        )
        LibraryResult.ofItem(item, null)
    }

    override fun onSearch(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        query: String,
        params: LibraryParams?,
    ): ListenableFuture<LibraryResult<Void>> = scope.future {
        val count = withContext(ioDispatcher) {
            carSearch.searchMediaItems(
                query = query,
                extras = params?.extras,
                isLightArtwork = isLightArtworkProvider(),
            ).size
        }
        session.notifySearchResultChanged(browser, query, count, params)
        LibraryResult.ofVoid(params)
    }

    override fun onGetSearchResult(
        session: MediaLibrarySession,
        browser: MediaSession.ControllerInfo,
        query: String,
        page: Int,
        pageSize: Int,
        params: LibraryParams?,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> = scope.future {
        val paged = withContext(ioDispatcher) {
            val results = carSearch.searchMediaItems(
                query = query,
                extras = params?.extras,
                isLightArtwork = isLightArtworkProvider(),
            )
            CarBrowseTree.slice(results, page = page, pageSize = pageSize)
        }
        LibraryResult.ofItemList(ImmutableList.copyOf(paged), params)
    }

    override fun onSetMediaItems(
        mediaSession: MediaSession,
        controller: MediaSession.ControllerInfo,
        mediaItems: MutableList<MediaItem>,
        startIndex: Int,
        startPositionMs: Long,
    ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> = scope.future {
        val chosen = mediaItems.getOrNull(maxOf(startIndex, 0)) ?: mediaItems.firstOrNull()
        val request = withContext(ioDispatcher) {
            chosen?.let(carSearch::resolvePlayRequest)
        } ?: throw UnsupportedOperationException("No playable Android Auto request in selection")
        if (request is FfiCarPlayRequest.Resume) awaitRestoredQueue()
        withContext(ioDispatcher) {
            playbackExecutor.execute(
                request = request,
                spoken = chosen?.let { CarBrowseTree.playRequestFromPlayId(it.mediaId) } == null,
            )
        }
        syncMediaButtonPreferencesSuspended(force = true)
        // Return an empty MediaItemsWithStartPosition so BayaanForwardingPlayer / Rust
        // UnifiedAudioState remains the single ExoPlayer owner without a double-load race.
        MediaSession.MediaItemsWithStartPosition(ImmutableList.of(), 0, 0L)
    }

    override fun onPlaybackResumption(
        mediaSession: MediaSession,
        controller: MediaSession.ControllerInfo,
    ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> = scope.future {
        awaitRestoredQueue()
        withContext(ioDispatcher) {
            playbackExecutor.execute(FfiCarPlayRequest.Resume(recitationId = null))
        }
        syncMediaButtonPreferencesSuspended(force = true)
        MediaSession.MediaItemsWithStartPosition(ImmutableList.of(), 0, 0L)
    }

    /** A resume that starts the process goes on with the saved queue, not with a new one in its place. */
    private suspend fun awaitRestoredQueue() {
        withTimeoutOrNull(SESSION_RESTORE_TIMEOUT_MS) { playerBridgeProvider()?.awaitRestoredSession() }
    }

    private suspend fun notifyAllSubscribedNodes() {
        val session = attachedSession ?: return
        val snapshot = snapshotStore.latestSnapshot
        val subscribedIds = subscriptions.mapTo(LinkedHashSet()) { it.second }
        val isLight = isLightArtworkProvider()
        val emptyMsg = emptyMessageProvider()
        val countsById = withContext(defaultDispatcher) {
            val ids = buildSet {
                add(CarBrowseTree.ROOT_ID)
                CarBrowseTree.rootTabs(snapshot, tabTitleResolver).forEach { add(it.first) }
                addAll(subscribedIds)
            }
            ids.map { id ->
                id to CarBrowseTree.children(
                    parentId = id,
                    snapshot = snapshot,
                    isLightArtwork = isLight,
                    emptyMessage = emptyMsg,
                    tabTitleResolver = tabTitleResolver,
                ).size
            }
        }
        val activeSession = attachedSession ?: return
        if (activeSession !== session) return
        for ((id, count) in countsById) {
            activeSession.notifyChildrenChanged(id, count, null)
        }
    }

    private data class ButtonState(
        val carConnected: Boolean,
        val channel: FfiAudioChannel,
        val isLoved: Boolean,
        val repeatMode: RepeatMode,
        val skipLabels: Pair<String, String>?,
    )

    private companion object {
        const val PROGRESS_STEPS: Long = 10L

        /** As `CarPlaybackBridge.ts`. */
        const val SESSION_RESTORE_TIMEOUT_MS: Long = 5_000L

        /** `SETTINGS` holds the default reciter. */
        val CAR_LIST_DOMAINS: Set<FfiUserDataDomain> = setOf(
            FfiUserDataDomain.RECENTLY_PLAYED,
            FfiUserDataDomain.LOVED_TRACKS,
            FfiUserDataDomain.DOWNLOADS,
            FfiUserDataDomain.FAVORITE_RECITERS,
            FfiUserDataDomain.PLAYLISTS,
            FfiUserDataDomain.UPLOADS,
            FfiUserDataDomain.SETTINGS,
        )
    }
}
