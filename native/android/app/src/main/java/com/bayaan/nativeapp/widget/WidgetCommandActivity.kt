package com.bayaan.nativeapp.widget

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAmbientSound
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.resolveDefaultReciter
import com.bayaan.nativeapp.core.streamForSurah
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.media.BayaanAudioRuntime
import com.bayaan.nativeapp.media.BayaanMediaService
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.ui.adhkar.AdhkarPlaybackCoordinator
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.adhkar.RustAdhkarBackend
import com.bayaan.nativeapp.ui.adhkar.localizedAdhkarListTitle
import com.bayaan.nativeapp.ui.adhkar.stripAdhkarTrackPrefix
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.resolveUploadAudioFile
import com.bayaan.nativeapp.widget.continuelistening.ContinueListeningWidget
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.lang.ref.WeakReference

/**
 * Decoupled command executor seam used by [WidgetCommandActivity] and JVM/Robolectric tests.
 * Returns `true` when the command was handled natively in-process without needing to foreground
 * the main launcher activity.
 */
fun interface WidgetCommandDispatcher {
    suspend fun dispatch(context: Context, command: FfiWidgetCommand, rawJson: String): Boolean
}

/** Registry allowing tests to inject a deterministic [WidgetCommandDispatcher]. */
object WidgetCommandDispatcherRegistry {
    @Volatile
    private var overrideDispatcher: WidgetCommandDispatcher? = null

    fun current(): WidgetCommandDispatcher =
        overrideDispatcher ?: NativeBayaanWidgetCommandDispatcher

    fun setDispatcherForTesting(dispatcher: WidgetCommandDispatcher?) {
        overrideDispatcher = dispatcher
    }
}

/**
 * Translucent, touch-through Activity targeted by every widget playback action.
 *
 * On Android 14+, background activity & foreground-service launches from a widget
 * `BroadcastReceiver` are blocked. Staying briefly visible with
 * `FLAG_NOT_TOUCHABLE | FLAG_NOT_FOCUSABLE` and zero enter/exit animations gives the native
 * Kotlin + Rust `BayaanPlaybackController` and `BayaanMediaService` foreground-service exemption
 * while touches pass seamlessly to the home screen underneath.
 *
 * Every command payload is parsed and validated strictly by Rust `BayaanEngine.parseWidgetCommand`
 * and dispatched directly to native Media3 / Rust `UnifiedAudioState` (zero React Native headless
 * bridge).
 */
class WidgetCommandActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) {
            finishWithoutAnimation()
            return
        }
        window.addFlags(
            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
        )

        val raw = intent.getStringExtra(EXTRA_COMMAND)?.trim()
        if (raw.isNullOrEmpty()) {
            finishWithoutAnimation()
            return
        }

        scope.launch {
            try {
                handleRawCommand(applicationContext, raw)
            } catch (_: Exception) {
                // Next widget snapshot reconciles display state cleanly.
            } finally {
                finishWithoutAnimation()
            }
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private suspend fun handleRawCommand(context: Context, rawJson: String) {
        // Read first: once the engine is up it can rewrite the snapshot from a player that is still empty.
        val savedNowPlaying = withContext(Dispatchers.IO) { WidgetStorage.readSnapshot(context)?.nowPlaying }
        val parsed = withContext(Dispatchers.IO) {
            WidgetEngineGateway.parseWidgetCommand(context, rawJson)
        }
        if (parsed == null) {
            // Engine unavailable or malformed payload: queue valid JSON for app startup drain.
            val fallbackObj = runCatching { JSONObject(rawJson) }.getOrNull() ?: return
            withContext(Dispatchers.IO) { WidgetStorage.enqueueCommand(context, fallbackObj) }
            openLauncherApp(context)
            return
        }

        if (parsed is FfiWidgetCommand.SetPlayback) {
            withContext(Dispatchers.IO) {
                WidgetStorage.writePlaybackOverride(
                    context,
                    PlaybackOverride(parsed.playing, System.currentTimeMillis()),
                )
            }
            runCatching { ContinueListeningWidget.pushState(context) }
            runCatching { OverrideExpiryWorker.schedule(context) }
        }

        val dispatcher = WidgetCommandDispatcherRegistry.current()
        val handled = if (dispatcher === NativeBayaanWidgetCommandDispatcher) {
            NativeBayaanWidgetCommandDispatcher.dispatch(context, parsed, savedNowPlaying)
        } else {
            dispatcher.dispatch(context, parsed, rawJson)
        }
        if (!handled) {
            val fallbackObj = runCatching { JSONObject(rawJson) }.getOrNull()
            if (fallbackObj != null) {
                withContext(Dispatchers.IO) { WidgetStorage.enqueueCommand(context, fallbackObj) }
            }
            openLauncherApp(context)
        }
    }

    private fun openLauncherApp(context: Context) {
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launch ->
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { startActivity(launch) }
        }
    }

    private fun finishWithoutAnimation() {
        finish()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0)
        } else {
            @Suppress("DEPRECATION")
            overridePendingTransition(0, 0)
        }
    }

    companion object {
        const val EXTRA_COMMAND = "command"

        fun intent(context: Context, command: JSONObject): Intent =
            Intent(context, WidgetCommandActivity::class.java)
                .putExtra(EXTRA_COMMAND, command.toString())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
    }
}

/**
 * Production native dispatcher mapping all 7 Rust [FfiWidgetCommand] variants directly to
 * [BayaanMediaService], [BayaanPlaybackController], [BayaanRepository], and Rust [BayaanEngine].
 */
object NativeBayaanWidgetCommandDispatcher : WidgetCommandDispatcher {
    private const val FOREGROUND_GRACE_MS = 450L
    private const val LOADING_TIMEOUT_MS = 1_500L
    private const val ADHKAR_START_TIMEOUT_MS = 3_000L
    private const val HYDRATION_TIMEOUT_MS = 5_000L
    private const val SESSION_RESTORE_TIMEOUT_MS = 3_000L
    private const val TIMINGS_TIMEOUT_MS = 5_000L
    private const val HISTORY_LIMIT = 50u

    /** A place this close to the end starts the surah over, like the Home cards. */
    private const val END_OF_TRACK_MS = 5_000L
    private const val DEFAULT_SURAH_FOR_RECITER = 1

    /** The player whose saved queue was already waited for: it is restored once, at its start. */
    @Volatile
    private var restoreAwaitedFor: WeakReference<BayaanPlaybackController>? = null

    override suspend fun dispatch(
        context: Context,
        command: FfiWidgetCommand,
        rawJson: String,
    ): Boolean = dispatch(context, command, savedNowPlaying = null)

    /** [savedNowPlaying] is what the widget showed when it was tapped, for a player that is empty by now. */
    suspend fun dispatch(
        context: Context,
        command: FfiWidgetCommand,
        savedNowPlaying: WidgetNowPlaying?,
    ): Boolean {
        val appContext = context.applicationContext
        val app = appContext as? BayaanApplication
        val controller = BayaanAudioRuntime.controller ?: app?.playbackController
        val repository = BayaanAudioRuntime.repository ?: app?.repository
        val engine = WidgetEngineLocator.engineOrNull(appContext)

        if (controller == null || engine == null) return false

        // Bind BayaanMediaService while WidgetCommandActivity holds foreground exemption.
        controller.bindToMediaService(appContext)

        // The tap may have started the process, and without the catalogue there are no recitations yet.
        if (repository != null) {
            withTimeoutOrNull(HYDRATION_TIMEOUT_MS) { repository.isHydrated.first { it } }
        }

        val dispatched = executeCommand(
            context = appContext,
            command = command,
            controller = controller,
            repository = repository,
            engine = engine,
            savedNowPlaying = savedNowPlaying,
        )
        if (!dispatched) return false

        // Give Media3 a brief window to promote its foreground service before activity closes.
        delay(FOREGROUND_GRACE_MS)
        // A track that still loads would be drawn as paused: leave that redraw to the playback observer.
        val settled = withTimeoutOrNull(LOADING_TIMEOUT_MS) {
            controller.uiState.first { !it.isLoadingTrack && it.status != PlaybackStatus.BUFFERING }
        }
        if (settled != null) refreshWidgetsAfterPlayback(appContext, engine)
        return true
    }

    /** Executes one validated Rust [FfiWidgetCommand] on [BayaanPlaybackController]. */
    suspend fun executeCommand(
        context: Context,
        command: FfiWidgetCommand,
        controller: BayaanPlaybackController,
        repository: BayaanRepository?,
        engine: BayaanEngine,
        savedNowPlaying: WidgetNowPlaying? = null,
    ): Boolean {
        return when (command) {
        is FfiWidgetCommand.SetPlayback -> {
            if (!command.playing) {
                // The widgets show recitations: adhkar that play meanwhile go on.
                if (controller.uiState.value.activeSource != AudioSourceKind.ADHKAR) {
                    controller.dispatchSuspending(AudioCommand.Pause)
                }
                return true
            }
            awaitRestoredSession(controller, engine)
            val wasTakenOver = controller.uiState.value.let { it.activeSource != null && !it.isMainPlayer() }
            if (wasTakenOver) controller.dispatchSuspending(AudioCommand.ActivateSource(AudioSourceKind.MAIN))
            val state = controller.uiState.value
            if (state.isMainPlayer() && state.currentTrack != null) {
                if (!state.isActivelyPlaying && !state.isLoadingTrack) {
                    controller.dispatchSuspending(AudioCommand.Play)
                    // Play reads the place off the shared player, which still holds the other audio.
                    if (wasTakenOver && state.positionMs > 0L) {
                        controller.dispatchSuspending(AudioCommand.SeekTo(state.positionMs))
                    }
                }
                true
            } else {
                resumeLastPlayed(context, savedNowPlaying, controller, repository, engine)
            }
        }

        is FfiWidgetCommand.PlayTrack -> {
            val surahId = command.surahId.toInt()
            val hafsAyah = command.ayah?.toInt()
            val reciterId = withContext(Dispatchers.IO) { resolveReciterId(command.reciterId, engine) }
                ?: return isCatalogReady(repository)
            // A row tap continues instead of restarting; a command with an ayah names its own start.
            if (hafsAyah == null) {
                awaitRestoredSession(controller, engine)
                val key = TrackKey(reciterId, surahId, command.rewayatId?.takeIf { it.isNotBlank() })
                if (continueTrack(key, controller, repository, engine)) return true
            }
            val track = withContext(Dispatchers.IO) {
                buildSurahAudioTrack(
                    surahId = surahId,
                    reciterId = reciterId,
                    rewayatId = command.rewayatId,
                    repository = repository,
                    engine = engine,
                    hafsAyah = hafsAyah != null,
                )
            } ?: return isCatalogReady(repository)
            // Ayah 1 is the start of the surah.
            val startMs = hafsAyah?.takeIf { it > 1 }
                ?.let { ayahStartMs(track, surahId, it, controller, repository) }
                ?: 0L
            loadMainQueue(controller, listOf(track), startMs)
            true
        }

        is FfiWidgetCommand.PlayReciter -> {
            val track = withContext(Dispatchers.IO) {
                val reciter = runCatching { engine.getReciter(command.reciterId) }.getOrNull()
                    ?: return@withContext null
                val lastSurahId = listeningHistory(engine)
                    .firstOrNull { !it.isUserUpload && it.reciterId == reciter.id && it.surahNumber != null }
                    ?.surahNumber
                    ?.toInt()
                // Some reciters have no Al-Fatihah: start with the first surah they do have.
                val firstSurahId = reciter.rewayat.maxByOrNull { it.surahTotal }?.surahList?.minOrNull()?.toInt()
                listOfNotNull(lastSurahId, DEFAULT_SURAH_FOR_RECITER, firstSurahId).distinct()
                    .firstNotNullOfOrNull { surahId ->
                        buildSurahAudioTrack(
                            surahId = surahId,
                            reciterId = reciter.id,
                            rewayatId = null,
                            repository = repository,
                            engine = engine,
                        )
                    }
            } ?: return isCatalogReady(repository)
            loadMainQueue(controller, listOf(track))
            true
        }

        is FfiWidgetCommand.PlayPlaylist -> {
            val (tracks, startIndex) = withContext(Dispatchers.IO) {
                resolvePlaylistTracks(context, command.playlistId, command.itemId, repository, engine)
            }
            if (tracks.isEmpty()) return isCatalogReady(repository)
            controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = tracks,
                    startIndex = startIndex.coerceIn(0, tracks.lastIndex),
                    autoPlay = true,
                ),
            )
            true
        }

        is FfiWidgetCommand.StartBedtime -> {
            val track = withContext(Dispatchers.IO) {
                // The widget names the default reciter when the chosen one is gone.
                val resolvedReciterId = resolveReciterId(command.reciterId, engine, unknownAsDefault = true)
                    ?: return@withContext null
                buildSurahAudioTrack(
                    surahId = command.surahId.toInt(),
                    reciterId = resolvedReciterId,
                    rewayatId = null,
                    repository = repository,
                    engine = engine,
                )
            } ?: return isCatalogReady(repository)

            loadMainQueue(controller, listOf(track))
            val sleepMs = command.sleepMinutes.toLong().coerceAtLeast(1L) * 60_000L
            controller.dispatchSuspending(
                AudioCommand.SetSleepTimer(durationMs = sleepMs, stopAtEndOfSurah = false),
            )
            val ambientSound = command.ambient?.let(::mapAmbientSound)
            if (ambientSound != null) {
                controller.awaitAmbientPreferences()
                controller.dispatchSuspending(
                    AudioCommand.SetAmbient(
                        sound = ambientSound,
                        enabled = true,
                        volume = controller.uiState.value.ambient.volume,
                    ),
                )
            }
            true
        }

        is FfiWidgetCommand.PlayAdhkar ->
            playAdhkar(command.superId, command.dhikrId, controller, repository, engine)

        is FfiWidgetCommand.SetAdhkarPlayback -> {
            if (!command.playing) {
                if (controller.uiState.value.activeSource == AudioSourceKind.ADHKAR) {
                    controller.dispatchSuspending(AudioCommand.Pause)
                }
                return true
            }
            val coordinator = adhkarCoordinator(controller, engine)
            val session = coordinator.hydrateSessionIfNeeded()
            if (session != null) {
                if (session.status == FfiAdhkarPlaybackStatus.PAUSED) {
                    coordinator.toggleSessionPlayback(artistLabel = "")
                    session.items.getOrNull(session.index.toInt())?.let { awaitAdhkarStart(controller, it.dhikrId) }
                }
                return true
            }
            val period = withContext(Dispatchers.IO) { WidgetStorage.readSituational(context)?.adhkarPeriod }
            val superId = if (period == FfiWidgetAdhkarPeriodKind.EVENING) "evening-adhkar" else "morning-adhkar"
            playAdhkar(superId, null, controller, repository, engine)
        }
        }
    }

    /** The one adhkar session the app's screens show, so that they follow what a widget starts. */
    private fun adhkarCoordinator(
        controller: BayaanPlaybackController,
        engine: BayaanEngine,
    ): AdhkarPlaybackCoordinator = AdhkarSessionRuntime.forBridge(controller, RustAdhkarBackend(engine))

    /**
     * Plays the list from [dhikrId] (null: from its start), or goes on with a session of that list,
     * like `widgetPlayEvents` in `services/adhkar/playback/widgetPlay.ts`. It never pauses.
     */
    private suspend fun playAdhkar(
        superId: String,
        dhikrId: String?,
        controller: BayaanPlaybackController,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): Boolean {
        val queue = withContext(Dispatchers.IO) {
            runCatching { engine.adhkarBuildPlayAllQueueForSuperCategory(superId) }.getOrNull()
        } ?: return isCatalogReady(repository)
        val requested = queue.items.indexOfFirst { it.dhikrId == dhikrId }.coerceAtLeast(0)
        // A dhikr without audio starts from the next one that has some.
        val targetId = queue.items.drop(requested).firstOrNull { it.playable }?.dhikrId ?: return true

        val coordinator = adhkarCoordinator(controller, engine)
        val session = coordinator.hydrateSessionIfNeeded()
        val title = localizedAdhkarListTitle(
            listId = queue.listId,
            fallbackTitle = queue.listTitle,
            categories = coordinator.categoriesById.value.values,
            isRtl = repository?.observePreferences()?.value?.language?.textDirection == TextDirection.RTL,
            savedLabel = queue.listTitle,
        )
        val currentId = if (session?.mode == FfiAdhkarPlaybackMode.ALL && session.listId == queue.listId) {
            // Play All would toggle a session of this list, so resume it instead.
            if (session.status == FfiAdhkarPlaybackStatus.PAUSED) {
                coordinator.toggleSessionPlayback(artistLabel = "", localizedListTitle = title)
            }
            session.items.getOrNull(session.index.toInt())?.dhikrId
        } else {
            val firstId = queue.items.first { it.playable }.dhikrId
            val seqBefore = controller.uiState.value.transitionSeq
            coordinator.pressPlayAll(queue.listId, isSaved = false, artistLabel = "", localizedListTitle = title)
            // It starts in the background: moving on before that would be undone by it.
            awaitAdhkarStart(controller, firstId, afterSeq = seqBefore)
            firstId
        }
        if (currentId != targetId) {
            coordinator.onSwipedTo(queue.listId, targetId, artistLabel = "", localizedListTitle = title)
        }
        awaitAdhkarStart(controller, targetId)
        return true
    }

    /** The coordinator hands its commands over without waiting for the player. */
    private suspend fun awaitAdhkarStart(
        controller: BayaanPlaybackController,
        dhikrId: String,
        afterSeq: Long = -1L,
    ) {
        withTimeoutOrNull(ADHKAR_START_TIMEOUT_MS) {
            controller.uiState.first {
                it.transitionSeq > afterSeq &&
                    it.activeSource == AudioSourceKind.ADHKAR &&
                    stripAdhkarTrackPrefix(it.currentTrack?.id) == dhikrId &&
                    (it.isActivelyPlaying || it.isLoadingTrack)
            }
        }
    }

    /**
     * A command that names something unknown is dropped, as in the React Native app. Before the
     * catalogue has loaded nothing is known yet, so then the app is opened and tries again.
     */
    private fun isCatalogReady(repository: BayaanRepository?): Boolean =
        repository?.isHydrated?.value != false

    private fun PlayerUiState.isMainPlayer(): Boolean =
        activeSource == AudioSourceKind.MAIN && activeChannel != FfiAudioChannel.MUSHAF

    private data class TrackKey(val reciterId: String, val surahId: Int, val rewayatId: String?) {
        fun matches(track: AudioTrack): Boolean =
            !track.id.startsWith("upload") &&
                track.reciterId == reciterId &&
                track.surah == surahId &&
                track.rewayahId?.takeIf { it.isNotBlank() } == rewayatId

        fun matches(entry: FfiListeningHistoryEntry): Boolean =
            !entry.isUserUpload &&
                entry.reciterId == reciterId &&
                entry.surahNumber?.toInt() == surahId &&
                entry.rewayatId?.takeIf { it.isNotBlank() } == rewayatId
    }

    private suspend fun loadMainQueue(
        controller: BayaanPlaybackController,
        tracks: List<AudioTrack>,
        startPositionMs: Long = 0L,
        startIndex: Int = 0,
    ) {
        controller.dispatchSuspending(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = startIndex,
                autoPlay = true,
            ),
        )
        if (startPositionMs > 0L) controller.dispatchSuspending(AudioCommand.SeekTo(startPositionMs))
    }

    /**
     * Gives a player that has just started time to bring back the user's own queue, so that a tap
     * continues that queue instead of replacing it. Without a listening history there is none.
     */
    private suspend fun awaitRestoredSession(controller: BayaanPlaybackController, engine: BayaanEngine) {
        if (restoreAwaitedFor?.get() === controller) return
        restoreAwaitedFor = WeakReference(controller)
        val state = controller.uiState.value
        if (state.currentTrack != null || state.activeChannel != FfiAudioChannel.IDLE) return
        if (withContext(Dispatchers.IO) { listeningHistory(engine) }.isEmpty()) return
        withTimeoutOrNull(SESSION_RESTORE_TIMEOUT_MS) {
            controller.uiState.first { it.currentTrack != null }
        }
    }

    /** Newest first. */
    private fun listeningHistory(engine: BayaanEngine): List<FfiListeningHistoryEntry> =
        runCatching { engine.listListeningHistory(HISTORY_LIMIT) }.getOrDefault(emptyList())

    private fun resumablePositionMs(positionMs: Long, durationMs: Long): Long =
        if (positionMs > 0L && (durationMs <= 0L || positionMs < durationMs - END_OF_TRACK_MS)) positionMs else 0L

    private fun FfiListeningHistoryEntry.resumablePositionMs(): Long =
        resumablePositionMs(positionMs.toLong(), durationMs.toLong())

    /**
     * Continues [key] where it was left: jumps to it when it is up next, keeping the queue, or
     * resumes a recently played one with its rewayah queued after it. False when it is neither.
     */
    private suspend fun continueTrack(
        key: TrackKey,
        controller: BayaanPlaybackController,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): Boolean {
        val (queue, recent) = withContext(Dispatchers.IO) {
            val main = runCatching { engine.audioQueueSnapshot(FfiAudioSourceKind.MAIN) }.getOrNull()
            main to listeningHistory(engine).firstOrNull(key::matches)
        }
        val state = controller.uiState.value
        val isCurrent = state.currentTrack?.let { it.source == AudioSourceKind.MAIN && key.matches(it) } == true
        val startMs = when {
            recent == null -> 0L
            // A queue that was only just restored may not stand at its saved place yet.
            isCurrent -> state.positionMs.takeIf { it > 0L } ?: recent.resumablePositionMs()
            else -> recent.resumablePositionMs()
        }

        val queuedTracks = queue?.tracks.orEmpty().map { it.toAppModel() }
        val currentIndex = queue?.currentIndex?.toInt() ?: 0
        val queuedIndex = queuedTracks.indices.firstOrNull { it > currentIndex && key.matches(queuedTracks[it]) }
        if (queuedIndex != null) {
            if (state.activeSource == AudioSourceKind.MAIN) {
                controller.dispatchSuspending(AudioCommand.SelectQueueIndex(queuedIndex))
                if (startMs > 0L) controller.dispatchSuspending(AudioCommand.SeekTo(startMs))
            } else {
                loadMainQueue(controller, queuedTracks, startMs, queuedIndex)
            }
            return true
        }

        if (recent == null) return false
        val tracks = withContext(Dispatchers.IO) { buildRewayahQueue(key, repository, engine) }
        if (tracks.isEmpty()) return false
        loadMainQueue(controller, tracks, startMs)
        return true
    }

    /** The whole rewayah of [key] starting at its surah, wrapping around to the ones before it. */
    private suspend fun buildRewayahQueue(
        key: TrackKey,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): List<AudioTrack> {
        val first = buildSurahAudioTrack(key.surahId, key.reciterId, key.rewayatId, repository, engine)
            ?: return emptyList()
        val stream = runCatching { engine.getReciter(key.reciterId) }.getOrNull()
            ?.rewayat
            ?.firstOrNull { it.id == first.rewayahId }
            ?: return listOf(first)
        val surahIds = stream.surahList.map { it.toInt() }.distinct().sorted().ifEmpty { (1..114).toList() }
        val start = surahIds.indexOf(key.surahId)
        if (start < 0) return listOf(first)
        val rest = surahIds.drop(start + 1) + surahIds.take(start)
        return listOf(first) + rest.mapNotNull {
            buildSurahAudioTrack(it, key.reciterId, stream.id, repository, engine)
        }
    }

    /**
     * Play on a widget whose paused track is no longer in the player, because Android closed the
     * app since: picks up the track in the widget's snapshot, or else the one played last.
     */
    private suspend fun resumeLastPlayed(
        context: Context,
        savedNowPlaying: WidgetNowPlaying?,
        controller: BayaanPlaybackController,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): Boolean {
        val (tracks, startMs) = withContext(Dispatchers.IO) {
            val saved = savedNowPlaying ?: WidgetStorage.readSnapshot(context)?.nowPlaying
            val history = listeningHistory(engine)
            val savedKey = saved?.track?.takeIf { !it.isUserUpload }
                ?.let { TrackKey(it.reciterId, it.surahId, it.rewayatId?.takeIf { id -> id.isNotBlank() }) }
            if (saved != null && savedKey != null) {
                // The history is written during playback, so it can be ahead of the snapshot.
                val startMs = history.firstOrNull(savedKey::matches)?.resumablePositionMs()?.takeIf { it > 0L }
                    ?: resumablePositionMs(
                        (saved.positionSec * 1_000.0).toLong(),
                        (saved.durationSec * 1_000.0).toLong(),
                    )
                return@withContext buildRewayahQueue(savedKey, repository, engine) to startMs
            }

            val entry = history.firstOrNull { saved == null || it.isUserUpload }
                ?: return@withContext emptyList<AudioTrack>() to 0L
            val surahId = entry.surahNumber?.toInt()
            val entryTracks = when {
                entry.isUserUpload -> listOfNotNull(
                    entry.userRecitationId
                        ?.let { loadPlayableUploadsById(engine)[it] }
                        ?.let { buildUploadAudioTrack(context, it, engine) },
                )
                surahId != null -> buildRewayahQueue(
                    TrackKey(entry.reciterId, surahId, entry.rewayatId?.takeIf { it.isNotBlank() }),
                    repository,
                    engine,
                )
                else -> emptyList()
            }
            entryTracks to entry.resumablePositionMs()
        }
        if (tracks.isEmpty()) return false
        loadMainQueue(controller, tracks, startMs)
        return true
    }

    /**
     * Where the Hafs verse [ayah] starts in [track], downloading the surah's timings when they are
     * not on the phone yet. Null when there are none, and then the surah plays from its start.
     */
    private suspend fun ayahStartMs(
        track: AudioTrack,
        surahId: Int,
        ayah: Int,
        controller: BayaanPlaybackController,
        repository: BayaanRepository?,
    ): Long? {
        val rewayatId = track.rewayahId?.takeIf { it.isNotBlank() } ?: return null
        if (repository == null) return null
        withTimeoutOrNull(TIMINGS_TIMEOUT_MS) { controller.loadLiveTimestamps(rewayatId, surahId) }
        return runCatching {
            repository.timingStartEntryForHafsAyah(rewayatId, surahId, ayah, reciterRewayahName = null)
        }.getOrNull()?.timestampFromMs?.toLong()
    }

    /** Puts the tapped item first and wraps the rest behind it. */
    private fun rotateToItem(items: List<Pair<String, AudioTrack>>, itemId: String?): List<AudioTrack> {
        val start = items.indexOfFirst { it.first == itemId }.coerceAtLeast(0)
        return (items.drop(start) + items.take(start)).map { it.second }
    }

    /** The tracks in the order they should play, with the index to start at. */
    internal suspend fun resolvePlaylistTracks(
        context: Context,
        playlistId: String,
        itemId: String?,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): Pair<List<AudioTrack>, Int> = when (playlistId) {
        WidgetConfigJson.DOWNLOADS_SOURCE_ID -> {
            val downloaded = runCatching { repository?.getDownloadedTracks().orEmpty() }.getOrDefault(emptyList())
            rotateToItem(downloaded.map { it.id to it }, itemId) to 0
        }

        "favorites", "loved" -> {
            val favs = runCatching { engine.listFavoriteSurahs() }.getOrDefault(emptyList())
            val defaultReciter = resolveReciterId(null, engine)
            val uploadsById by lazy { loadPlayableUploadsById(engine) }
            val mapped = favs.mapNotNull { fav ->
                val uploadId = fav.userRecitationId?.takeIf { it.isNotBlank() }
                val track = if (uploadId != null) {
                    uploadsById[uploadId]?.let { buildUploadAudioTrack(context, it, engine) }
                } else {
                    val reciterId = fav.reciterId ?: defaultReciter ?: return@mapNotNull null
                    buildSurahAudioTrack(
                        surahId = fav.surahNumber.toInt(),
                        reciterId = reciterId,
                        rewayatId = fav.rewayatId,
                        repository = repository,
                        engine = engine,
                    )
                } ?: return@mapNotNull null
                fav.id to track
            }
            rotateToItem(mapped, itemId) to 0
        }

        else -> {
            // The engine lists the newest first; the widget's tiles follow the playlist's own order.
            val playlistTracks = runCatching { engine.listPlaylistTracks(playlistId) }.getOrDefault(emptyList())
                .sortedBy { it.orderIndex }
            val uploadsById by lazy { loadPlayableUploadsById(engine) }
            val mapped = playlistTracks.mapNotNull { pt ->
                val uploadId = pt.userRecitationId?.takeIf { it.isNotBlank() }
                val track = if (uploadId != null) {
                    uploadsById[uploadId]?.let { buildUploadAudioTrack(context, it, engine) }
                } else {
                    buildSurahAudioTrack(
                        surahId = pt.surahNumber.toInt(),
                        reciterId = pt.reciterId,
                        rewayatId = pt.rewayatId,
                        repository = repository,
                        engine = engine,
                    )
                } ?: return@mapNotNull null
                pt.id to track
            }
            rotateToItem(mapped, itemId) to 0
        }
    }

    private fun loadPlayableUploadsById(engine: BayaanEngine): Map<String, FfiUserUpload> =
        runCatching { engine.listUserUploads() }
            .getOrDefault(emptyList())
            .filter { it.localPath.isNotBlank() }
            .associateBy { it.id }

    private fun buildUploadAudioTrack(
        context: Context,
        upload: FfiUserUpload,
        engine: BayaanEngine,
    ): AudioTrack {
        val surahId = upload.surahNumber?.toInt()?.takeIf { it in 1..114 }
        val surahName = surahId?.let { runCatching { engine.surah(it.toUShort()) }.getOrNull()?.name }
        val reciter = upload.reciterId?.let { runCatching { engine.getReciter(it) }.getOrNull() }
        val resolvedFile = resolveUploadAudioFile(context.applicationContext.filesDir, upload.localPath)
        return AudioTrack(
            id = UserUpload.trackIdFor(upload.id),
            source = AudioSourceKind.MAIN,
            title = upload.title?.takeIf { it.isNotBlank() } ?: surahName ?: upload.originalFilename,
            subtitle = upload.rewayah?.takeIf { it.isNotBlank() } ?: "",
            artist = reciter?.name ?: upload.rewayah ?: "",
            url = Uri.fromFile(resolvedFile).toString(),
            localPath = resolvedFile.absolutePath,
            artworkUrl = reciter?.imageUrl,
            durationMs = upload.durationMs?.toLong(),
            surah = surahId,
            reciterId = upload.reciterId ?: upload.customReciterId,
            rewayahId = upload.rewayah,
        )
    }

    /**
     * Without a [rewayatId] this plays the reciter's fullest recitation that has the surah, as the RN
     * widgets do. [hafsAyah] says that the command carries a Hafs verse number, so Hafs comes first.
     */
    private suspend fun buildSurahAudioTrack(
        surahId: Int,
        reciterId: String,
        rewayatId: String?,
        repository: BayaanRepository?,
        engine: BayaanEngine,
        hafsAyah: Boolean = false,
    ): AudioTrack? {
        if (surahId !in 1..114) return null
        val reciter = runCatching { engine.getReciter(reciterId) }.getOrNull()
        val requestedId = rewayatId?.takeIf { it.isNotBlank() }
            ?: runCatching {
                engine.widgetRewayatIdForSurah(surahId.toUShort(), reciterId, hasAyah = hafsAyah)
            }.getOrNull()
        if (repository != null) {
            runCatching {
                repository.buildSurahTrack(
                    surahId = surahId,
                    reciterId = reciterId,
                    rewayahId = requestedId,
                )
            }.getOrNull()?.let { track ->
                return track.takeIf { it.url.isNotBlank() || !it.localPath.isNullOrBlank() }
            }
        }
        val surah = runCatching { engine.surah(surahId.toUShort()) }.getOrNull() ?: return null
        val chosenRewayah = reciter?.streamForSurah(surahId, requestedId)
        if (reciter != null && chosenRewayah == null) return null
        val chosenId = chosenRewayah?.id ?: requestedId
        val url = runCatching {
            engine.buildSurahAudioUrl(reciterId, chosenId, surahId.toUShort())
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: return null
        return AudioTrack(
            id = "surah:$reciterId:${chosenId ?: "default"}:$surahId",
            source = AudioSourceKind.MAIN,
            title = surah.name,
            subtitle = chosenRewayah?.displayName ?: surah.translatedNameEnglish,
            artist = reciter?.name ?: reciterId,
            url = url,
            artworkUrl = reciter?.imageUrl,
            surah = surahId,
            reciterId = reciterId,
            rewayahId = chosenId,
        )
    }

    /** Null for a reciter that is not in the catalogue, unless [unknownAsDefault]. */
    private fun resolveReciterId(
        explicitReciterId: String?,
        engine: BayaanEngine,
        unknownAsDefault: Boolean = false,
    ): String? {
        explicitReciterId?.takeIf { it.isNotBlank() }?.let { id ->
            if (runCatching { engine.getReciter(id) }.getOrNull() != null) return id
            if (!unknownAsDefault) return null
        }
        val pickedId = runCatching { engine.getAppSettings().defaultReciterId }.getOrNull()
        return resolveDefaultReciter(engine, pickedId)?.id
    }

    private fun mapAmbientSound(sound: FfiWidgetAmbientSound): AmbientSound = when (sound) {
        FfiWidgetAmbientSound.RAIN -> AmbientSound.RAIN
        FfiWidgetAmbientSound.FOREST -> AmbientSound.FOREST
        FfiWidgetAmbientSound.OCEAN -> AmbientSound.OCEAN
        FfiWidgetAmbientSound.STREAM -> AmbientSound.STREAM
        FfiWidgetAmbientSound.THUNDER -> AmbientSound.THUNDER
        FfiWidgetAmbientSound.FIREPLACE -> AmbientSound.FIREPLACE
        FfiWidgetAmbientSound.WIND -> AmbientSound.WIND
    }

    private suspend fun refreshWidgetsAfterPlayback(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ) {
        runCatching {
            WidgetUpdater.syncFromEngine(
                context = context,
                engine = engine,
                changedKinds = BayaanWidgetSyncManager.PLAYBACK_WIDGET_KINDS + FfiWidgetKind.ADHKAR,
            )
        }
    }
}
