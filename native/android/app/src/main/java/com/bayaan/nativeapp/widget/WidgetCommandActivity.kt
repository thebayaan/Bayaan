package com.bayaan.nativeapp.widget

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAmbientSound
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.core.models.AudioTrack as FfiAudioTrack
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.media.BayaanAudioRuntime
import com.bayaan.nativeapp.media.BayaanMediaService
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.resolveUploadAudioFile
import com.bayaan.nativeapp.widget.continuelistening.ContinueListeningWidget
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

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

        val handled = WidgetCommandDispatcherRegistry.current().dispatch(context, parsed, rawJson)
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
    private const val CONTROLLER_TIMEOUT_MS = 3_000L
    private const val FOREGROUND_GRACE_MS = 450L

    override suspend fun dispatch(
        context: Context,
        command: FfiWidgetCommand,
        rawJson: String,
    ): Boolean {
        val appContext = context.applicationContext
        // Fast path for SetPlayback when a live Media3 session already holds a loaded item.
        if (command is FfiWidgetCommand.SetPlayback && controlLiveMediaSession(appContext, command.playing)) {
            refreshWidgetsAfterPlayback(appContext)
            return true
        }

        val app = appContext as? BayaanApplication
        val controller = BayaanAudioRuntime.controller ?: app?.playbackController
        val repository = BayaanAudioRuntime.repository ?: app?.repository
        val engine = WidgetEngineLocator.engineOrNull(appContext)

        if (controller == null || engine == null) return false

        // Bind BayaanMediaService while WidgetCommandActivity holds foreground exemption.
        controller.bindToMediaService(appContext)

        val dispatched = executeCommand(
            context = appContext,
            command = command,
            controller = controller,
            repository = repository,
            engine = engine,
        )
        if (!dispatched) return false

        // Give Media3 a brief window to promote its foreground service before activity closes.
        delay(FOREGROUND_GRACE_MS)
        refreshWidgetsAfterPlayback(appContext, engine)
        return true
    }

    /** Executes one validated Rust [FfiWidgetCommand] on [BayaanPlaybackController]. */
    suspend fun executeCommand(
        context: Context,
        command: FfiWidgetCommand,
        controller: BayaanPlaybackController,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): Boolean {
        return when (command) {
        is FfiWidgetCommand.SetPlayback -> {
            if (controller.uiState.value.currentTrack != null) {
                controller.dispatchSuspending(if (command.playing) AudioCommand.Play else AudioCommand.Pause)
                true
            } else if (command.playing) {
                val track = withContext(Dispatchers.IO) {
                    val saved = WidgetStorage.readSnapshot(context)?.nowPlaying?.track
                    if (saved != null) {
                        buildSurahAudioTrack(
                            surahId = saved.surahId,
                            reciterId = saved.reciterId,
                            rewayatId = saved.rewayatId,
                            repository = repository,
                            engine = engine,
                        )
                    } else {
                        null
                    }
                } ?: return false
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(
                        source = AudioSourceKind.MAIN,
                        tracks = listOf(track),
                        startIndex = 0,
                        autoPlay = true,
                    ),
                )
                true
            } else {
                controller.dispatchSuspending(AudioCommand.Pause)
                true
            }
        }

        is FfiWidgetCommand.PlayTrack -> {
            val track = withContext(Dispatchers.IO) {
                val resolvedReciterId = resolveReciterId(context, command.reciterId, engine) ?: return@withContext null
                buildSurahAudioTrack(
                    surahId = command.surahId.toInt(),
                    reciterId = resolvedReciterId,
                    rewayatId = command.rewayatId,
                    repository = repository,
                    engine = engine,
                )
            } ?: return false

            controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            command.ayah?.let { ayah ->
                controller.dispatchSuspending(AudioCommand.SeekToAyah(ayah.toInt()))
            }
            true
        }

        is FfiWidgetCommand.PlayReciter -> {
            val tracks = withContext(Dispatchers.IO) {
                val reciter = runCatching { engine.getReciter(command.reciterId) }.getOrNull()
                    ?: return@withContext emptyList()
                val rewayah = reciter.rewayat.firstOrNull()
                val surahIds = rewayah?.surahList?.map { it.toInt() }
                    ?.takeIf { it.isNotEmpty() }
                    ?: (1..114).toList()
                surahIds.mapNotNull { surahId ->
                    buildSurahAudioTrack(
                        surahId = surahId,
                        reciterId = reciter.id,
                        rewayatId = rewayah?.id,
                        repository = repository,
                        engine = engine,
                    )
                }
            }
            if (tracks.isEmpty()) return false
            controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = tracks,
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            true
        }

        is FfiWidgetCommand.PlayPlaylist -> {
            val (tracks, startIndex) = withContext(Dispatchers.IO) {
                resolvePlaylistTracks(context, command.playlistId, command.itemId, repository, engine)
            }
            if (tracks.isEmpty()) return false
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
                val resolvedReciterId = resolveReciterId(context, command.reciterId, engine) ?: return@withContext null
                buildSurahAudioTrack(
                    surahId = command.surahId.toInt(),
                    reciterId = resolvedReciterId,
                    rewayatId = null,
                    repository = repository,
                    engine = engine,
                )
            } ?: return false

            controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            val sleepMs = command.sleepMinutes.toLong().coerceAtLeast(1L) * 60_000L
            controller.dispatchSuspending(
                AudioCommand.SetSleepTimer(durationMs = sleepMs, stopAtEndOfSurah = false),
            )
            val ambientSound = command.ambient?.let(::mapAmbientSound)
            if (ambientSound != null) {
                controller.dispatchSuspending(
                    AudioCommand.SetAmbient(
                        sound = ambientSound,
                        enabled = true,
                        volume = AmbientSound.DEFAULT_VOLUME,
                    ),
                )
            }
            true
        }

        is FfiWidgetCommand.PlayAdhkar -> {
            val built = withContext(Dispatchers.IO) {
                val queue = runCatching {
                    engine.adhkarBuildPlayAllQueueForSuperCategory(command.superId)
                }.getOrNull() ?: return@withContext null
                val playable = queue.items.filter { it.playable }
                if (playable.isEmpty()) return@withContext null
                val specs = playable.map { item ->
                    val url = item.audioFile?.takeIf { it.isNotBlank() }
                        ?: item.remoteUrl?.takeIf { it.isNotBlank() }
                        ?: ""
                    FfiAdhkarItemSpec(
                        track = FfiAudioTrack(
                            id = "adhkar:${item.dhikrId}",
                            source = FfiAudioSourceKind.ADHKAR,
                            title = item.preview.ifBlank { queue.listTitle },
                            subtitle = queue.listTitle,
                            artist = queue.listTitle,
                            url = url,
                            localPath = null,
                            artworkUrl = null,
                            durationMs = null,
                            surah = null,
                            ayah = null,
                            reciterId = null,
                            rewayahId = null,
                        ),
                        repeatCount = item.repeatCount,
                    )
                }
                val startIdx = command.dhikrId?.let { wanted ->
                    playable.indexOfFirst { it.dhikrId == wanted }.takeIf { it >= 0 }
                } ?: 0
                Triple(queue.listId, queue.listTitle, specs to startIdx)
            } ?: return false

            val (listId, listTitle, specPair) = built
            controller.dispatchSuspending(
                AudioCommand.StartAdhkarSession(
                    categoryId = listId,
                    categoryTitle = listTitle,
                    items = specPair.first,
                    startIndex = specPair.second,
                    autoPlay = true,
                ),
            )
            true
        }

        is FfiWidgetCommand.SetAdhkarPlayback -> {
            val currentState = controller.uiState.value
            if (currentState.adhkarSession != null || !command.playing) {
                controller.dispatchSuspending(if (command.playing) AudioCommand.Play else AudioCommand.Pause)
                true
            } else {
                val period = WidgetStorage.readSituational(context)?.adhkarPeriod
                    ?: FfiWidgetAdhkarPeriodKind.MORNING
                val superId = if (period == FfiWidgetAdhkarPeriodKind.MORNING) {
                    "morning-adhkar"
                } else {
                    "evening-adhkar"
                }
                executeCommand(
                    context = context,
                    command = FfiWidgetCommand.PlayAdhkar(superId = superId, dhikrId = null),
                    controller = controller,
                    repository = repository,
                    engine = engine,
                )
            }
        }
        }
    }

    internal suspend fun resolvePlaylistTracks(
        context: Context,
        playlistId: String,
        itemId: String?,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): Pair<List<AudioTrack>, Int> = when (playlistId) {
        WidgetConfigJson.DOWNLOADS_SOURCE_ID -> {
            val downloaded = runCatching { repository?.getDownloadedTracks().orEmpty() }.getOrDefault(emptyList())
            val startIdx = itemId?.let { id -> downloaded.indexOfFirst { it.id == id }.takeIf { it >= 0 } } ?: 0
            downloaded to startIdx
        }

        "favorites", "loved" -> {
            val favs = runCatching { engine.listFavoriteSurahs() }.getOrDefault(emptyList())
            val defaultReciter = resolveReciterId(context, null, engine)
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
            val startIdx = itemId?.let { id -> mapped.indexOfFirst { it.first == id }.takeIf { it >= 0 } } ?: 0
            mapped.map { it.second } to startIdx
        }

        else -> {
            val playlistTracks = runCatching { engine.listPlaylistTracks(playlistId) }.getOrDefault(emptyList())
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
            val startIdx = itemId?.let { id -> mapped.indexOfFirst { it.first == id }.takeIf { it >= 0 } } ?: 0
            mapped.map { it.second } to startIdx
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

    private suspend fun buildSurahAudioTrack(
        surahId: Int,
        reciterId: String,
        rewayatId: String?,
        repository: BayaanRepository?,
        engine: BayaanEngine,
    ): AudioTrack? {
        if (surahId !in 1..114) return null
        if (repository != null) {
            runCatching {
                return repository.buildSurahTrack(
                    surahId = surahId,
                    reciterId = reciterId,
                    rewayahId = rewayatId,
                )
            }
        }
        val surah = runCatching { engine.surah(surahId.toUShort()) }.getOrNull() ?: return null
        val reciter = runCatching { engine.getReciter(reciterId) }.getOrNull()
        val chosenRewayah = rewayatId?.let { wanted -> reciter?.rewayat?.firstOrNull { it.id == wanted } }
            ?: reciter?.rewayat?.firstOrNull()
        val url = runCatching {
            engine.buildSurahAudioUrl(reciterId, chosenRewayah?.id ?: rewayatId, surahId.toUShort())
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: return null
        return AudioTrack(
            id = "surah:$reciterId:${chosenRewayah?.id ?: "default"}:$surahId",
            source = AudioSourceKind.MAIN,
            title = surah.name,
            subtitle = chosenRewayah?.displayName ?: surah.translatedNameEnglish,
            artist = reciter?.name ?: reciterId,
            url = url,
            artworkUrl = reciter?.imageUrl,
            surah = surahId,
            reciterId = reciterId,
            rewayahId = chosenRewayah?.id ?: rewayatId,
        )
    }

    private fun resolveReciterId(
        context: Context,
        explicitReciterId: String?,
        engine: BayaanEngine,
    ): String? {
        explicitReciterId?.takeIf { it.isNotBlank() }?.let { return it }
        WidgetStorage.readSnapshot(context)?.defaultReciter?.id?.takeIf { it.isNotBlank() }?.let { return it }
        runCatching { engine.getAppSettings().defaultReciterId }.getOrNull()
            ?.takeIf { it.isNotBlank() }?.let { return it }
        return runCatching {
            engine.searchReciters(null, null, null, false).firstOrNull()?.id
        }.getOrNull()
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

    private suspend fun controlLiveMediaSession(context: Context, playing: Boolean): Boolean {
        var controller: MediaController? = null
        return try {
            val token = SessionToken(context, ComponentName(context, BayaanMediaService::class.java))
            val future = MediaController.Builder(context, token).buildAsync()
            controller = withTimeoutOrNull(CONTROLLER_TIMEOUT_MS) { future.awaitResult() }
            if (controller == null) {
                future.addListener({ runCatching { future.get().release() } }, MoreExecutors.directExecutor())
                return false
            }
            if (controller.currentMediaItem == null) return false
            if (playing) controller.play() else controller.pause()
            true
        } catch (_: Exception) {
            false
        } finally {
            controller?.let { runCatching { it.release() } }
        }
    }

    private suspend fun refreshWidgetsAfterPlayback(
        context: Context,
        engine: BayaanEngine? = WidgetEngineLocator.engineOrNull(context),
    ) {
        runCatching {
            WidgetUpdater.syncFromEngine(
                context = context,
                engine = engine,
                changedKinds = listOf(FfiWidgetKind.CONTINUE_LISTENING),
            )
        }
    }

    private suspend fun <T> ListenableFuture<T>.awaitResult(): T = suspendCancellableCoroutine { cont ->
        addListener(
            {
                try {
                    cont.resume(get())
                } catch (e: Exception) {
                    cont.resumeWithException(e)
                }
            },
            MoreExecutors.directExecutor(),
        )
        cont.invokeOnCancellation { cancel(false) }
    }
}
