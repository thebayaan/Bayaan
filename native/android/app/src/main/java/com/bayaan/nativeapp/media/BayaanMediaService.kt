package com.bayaan.nativeapp.media

import android.app.ForegroundServiceStartNotAllowedException
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.media.AudioManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.AndroidAudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.media.car.CarArtworkForwardingPlayer
import com.bayaan.nativeapp.media.car.CarArtworkProvider
import com.bayaan.nativeapp.media.car.CarBrand
import com.bayaan.nativeapp.media.car.CarBrowseTree
import com.bayaan.nativeapp.media.car.CarMediaLibraryCallback
import com.bayaan.nativeapp.media.car.CarPlaybackExecutor
import com.bayaan.nativeapp.media.car.CarSearch
import com.bayaan.nativeapp.media.car.CarSessionCommands
import com.bayaan.nativeapp.media.car.CarSnapshotStore
import com.bayaan.nativeapp.media.car.UniFfiCarEnginePort
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Native Android Media3 [MediaLibraryService] for Bayaan 4.0.
 *
 * Permanently eliminates RN #468 (missing Android media notification, duplicate
 * MediaSession ID crashes, and broken Adhkar Next/Previous controls) and #503
 * (Mushaf lock-screen ownership races):
 * - Owns ONE long-lived [MediaLibrarySession] (`bayaan_playback_session`) that is
 *   never torn down or rebuilt on surah, reciter, Mushaf, or Adhkar transitions.
 * - Wraps a single speech-optimized [ExoPlayer] (`USAGE_MEDIA` + `AUDIO_CONTENT_TYPE_SPEECH`,
 *   `handleAudioFocus = false` so [com.bayaan.nativeapp.core.AudioFocusCoordinator] is the sole
 *   OS focus owner driven by Rust `ConfigureAudioSession`, `WAKE_MODE_LOCAL`) in
 *   [BayaanForwardingPlayer] so SystemUI, lock screen, Bluetooth, Wear OS, and Android Auto
 *   route transport commands cleanly to Rust's `UnifiedAudioState`.
 * - Registers an explicit [AudioManager.ACTION_AUDIO_BECOMING_NOISY] receiver routing
 *   unplugged-headphone pauses immediately into Rust `UnifiedAudioState`.
 * - Serves the full Rust-backed Android Auto 4-tab browse tree, voice search, Now Playing custom
 *   controls, and allowlisted [CarArtworkProvider] through [CarMediaLibraryCallback].
 * - Handles API 31+ [ForegroundServiceStartNotAllowedException] gracefully without crashing.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class BayaanMediaService : MediaLibraryService() {

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private var exoPlayer: ExoPlayer? = null
    private var primaryEngine: ExoPlayerPrimaryEngine? = null
    private var forwardingPlayer: BayaanForwardingPlayer? = null
    private var carArtworkPlayer: CarArtworkForwardingPlayer? = null
    private var ambientMixer: AmbientAudioMixer? = null
    private var mediaLibrarySession: MediaLibrarySession? = null

    private var carSnapshotStore: CarSnapshotStore? = null
    private var carLibraryCallback: CarMediaLibraryCallback? = null
    private var carStateSyncJob: Job? = null
    private var carConnectionSyncJob: Job? = null

    private var activeController: BayaanPlaybackController? = null
    private var ownsController: Boolean = false
    private var becomingNoisyReceiverRegistered: Boolean = false

    private val becomingNoisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != AudioManager.ACTION_AUDIO_BECOMING_NOISY) return
            val coordinator = (application as? BayaanApplication)?.audioFocusCoordinator
                ?: BayaanAudioRuntime.audioFocusCoordinator
            if (coordinator != null) {
                coordinator.notifyBecomingNoisy()
            } else {
                activeController?.handleBecomingNoisy()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        ensurePlaybackNotificationChannel()

        // Initialize Android Auto brand label, ContentProvider authority, and widget runtime sync.
        CarBrand.init(applicationContext)
        CarArtworkProvider.configureAuthority(packageName)
        runCatching { BayaanWidgetSyncManager.ensureRuntimeObserverRegistered(applicationContext) }

        val notificationProvider = DefaultMediaNotificationProvider.Builder(this)
            .setChannelId(NOTIFICATION_CHANNEL_ID)
            .setChannelName(R.string.playback_channel_name)
            .setNotificationId(NOTIFICATION_ID)
            .build()
        setMediaNotificationProvider(notificationProvider)
        setListener(ForegroundServiceResilienceListener())

        val app = application as? BayaanApplication
        val assetsRootDir = app?.assetBootstrapManager?.paths?.rootDir
            ?: File(filesDir, UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR)
        val urlResolver = BayaanAudioUrlResolver(
            documentsDir = filesDir,
            assetsRootDir = assetsRootDir,
        )

        val speechAudioAttributes = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
            .build()

        // Sole OS AudioManager focus owner is AudioFocusCoordinator (driven by Rust
        // ConfigureAudioSession), so ExoPlayer runs with handleAudioFocus = false and
        // handleAudioBecomingNoisy = false (handled via becomingNoisyReceiver -> Rust).
        val player = ExoPlayer.Builder(this)
            .setAudioAttributes(speechAudioAttributes, /* handleAudioFocus = */ false)
            .setHandleAudioBecomingNoisy(false)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .build()
        exoPlayer = player

        val engine = ExoPlayerPrimaryEngine(
            exoPlayer = player,
            urlResolver = urlResolver,
        )
        primaryEngine = engine

        val forwarding = BayaanForwardingPlayer(
            player = player,
            onRemoteCommand = { command ->
                activeController?.dispatch(command)
            },
        )
        forwardingPlayer = forwarding

        val repository = BayaanAudioRuntime.repository ?: app?.repository
        if (repository != null && BayaanAudioRuntime.repository == null) {
            BayaanAudioRuntime.repository = repository
        }

        val lockScreenSink = ForwardingPlayerLockScreenSink(forwarding)
        val existingController = BayaanAudioRuntime.controller
            ?: (app?.playerBridge as? BayaanPlaybackController)
        if (existingController != null) {
            existingController.attachServiceBackends(engine, lockScreenSink)
            BayaanAudioRuntime.controller = existingController
            activeController = existingController
            ownsController = false
        } else if (repository != null) {
            val mixer = AmbientAudioMixer(
                context = this,
                assetsRootDir = assetsRootDir,
            )
            ambientMixer = mixer
            val created = BayaanPlaybackController(
                repository = repository,
                primaryEngine = engine,
                lockScreenSink = lockScreenSink,
                ambientMixer = mixer,
                scope = serviceScope,
                ownsScope = false,
                audioFocusCoordinator = app?.audioFocusCoordinator
                    ?: BayaanAudioRuntime.audioFocusCoordinator
                    ?: AndroidAudioFocusCoordinator(this),
                wordBackend = ExoPlayerWordBackend(this),
                urlResolver = urlResolver,
                timestampsCdnFetcher = app?.okHttpClient?.let(::OkHttpTimestampsCdnFetcher),
            )
            BayaanAudioRuntime.controller = created
            app?.attachPlayerBridge(created)
            activeController = created
            ownsController = true
        }

        ContextCompat.registerReceiver(
            this,
            becomingNoisyReceiver,
            IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        becomingNoisyReceiverRegistered = true

        // Wire Rust-backed Android Auto stack (4-tab snapshot, voice search, playback executor,
        // allowlisted MediaLibrarySession.Callback, and 3 Now Playing custom command buttons).
        val carPort = UniFfiCarEnginePort {
            (application as? BayaanApplication)?.nativeEngine?.engine
                ?: error("BayaanApplication native engine is unavailable")
        }
        val snapshotStore = CarSnapshotStore(
            engine = carPort,
            snapshotDir = CarSnapshotStore.snapshotDirectory(this),
            scope = serviceScope,
            onAudioTransition = { transition ->
                (application as? BayaanApplication)?.audioFocusCoordinator?.applyTransition(transition)
            },
        )
        carSnapshotStore = snapshotStore
        CarSnapshotStore.active = snapshotStore

        val carSearch = CarSearch(carPort)
        val playbackExecutor = CarPlaybackExecutor(
            engine = carPort,
            snapshotStore = snapshotStore,
            playerBridgeProvider = { activeController },
            uploadsFilesDir = filesDir,
        )
        val libraryCallback = CarMediaLibraryCallback(
            ownPackage = packageName,
            snapshotStore = snapshotStore,
            carSearch = carSearch,
            playbackExecutor = playbackExecutor,
            playerBridgeProvider = { activeController },
            scope = serviceScope,
            isLightArtworkProvider = { !isNightModeConfiguration() },
            emptyMessageProvider = {
                val translated = carPort.translate("common:status.empty")
                translated.takeIf { it.isNotBlank() && it != "common:status.empty" } ?: "Nothing here yet"
            },
            tabTitleResolver = { tab -> CarBrowseTree.localizedTabTitle(tab, carPort::translate) },
        )
        carLibraryCallback = libraryCallback

        val sessionPlayer = CarArtworkForwardingPlayer(
            player = forwarding,
            isCarModeActive = { snapshotStore.isCarConnected.value },
            nowPlayingArtworkProvider = { snapshotStore.nowPlayingArtwork },
            isLightArtworkProvider = { !isNightModeConfiguration() },
        )
        carArtworkPlayer = sessionPlayer

        // Single long-lived MediaLibrarySession — never rebuilt on track or source switches.
        // Initial loved state is hydrated asynchronously off-main by `libraryCallback.attachSession`.
        val initialRepeatMode = activeController?.uiState?.value?.repeatMode ?: RepeatMode.OFF
        val sessionBuilder = MediaLibrarySession.Builder(
            this,
            sessionPlayer,
            libraryCallback,
        )
            .setId(SESSION_ID)
            .setMediaButtonPreferences(
                CarSessionCommands.buildMediaButtonPreferences(
                    isLoved = false,
                    repeatMode = initialRepeatMode,
                ),
            )

        buildSessionActivityPendingIntent()?.let(sessionBuilder::setSessionActivity)
        val session = sessionBuilder.build()
        mediaLibrarySession = session
        libraryCallback.attachSession(session)

        // Refresh Now Playing artwork URI (`content://` via CarArtworkProvider) whenever a car
        // head unit connects or disconnects while phone playback is active (`R1-MAJOR-1`).
        carConnectionSyncJob = serviceScope.launch {
            snapshotStore.isCarConnected.collect { connected ->
                sessionPlayer.notifyCarMetadataChanged()
                if (connected) {
                    val uiState = activeController?.uiState?.value ?: return@collect
                    val track = uiState.currentTrack
                    val surahNumber = uiState.activeVerseKey?.surah ?: track?.surah
                    val ayah = uiState.activeVerseKey?.ayah ?: track?.ayah
                    withContext(Dispatchers.IO) {
                        val totalVerses = surahNumber?.let { sid ->
                            RustQuranMetadata.surahById(sid)?.versesCount
                                ?: runCatching { carPort.surah(sid.toUShort())?.versesCount?.toInt() }.getOrNull()
                        }
                        snapshotStore.updateCarAyahLabel(ayah = ayah, totalVerses = totalVerses)
                    }
                }
            }
        }

        // Synchronize Android Auto Now Playing action buttons, allowlisted artwork, and
        // localized "Ayah X of Y" label off-main strictly when track/ayah/repeat metadata changes
        // (never on raw playback position ticks — `R1-MAJOR-2`).
        val controllerForSync = activeController
        if (controllerForSync != null) {
            carStateSyncJob = serviceScope.launch {
                controllerForSync.uiState
                    .map { uiState ->
                        val track = uiState.currentTrack
                        CarSyncFingerprint(
                            trackId = track?.id,
                            surahNumber = uiState.activeVerseKey?.surah ?: track?.surah,
                            ayah = uiState.activeVerseKey?.ayah ?: track?.ayah,
                            reciterId = track?.reciterId,
                            rewayahId = track?.rewayahId,
                            artworkUrl = track?.artworkUrl,
                            repeatMode = uiState.repeatMode,
                        )
                    }
                    .distinctUntilChanged()
                    .collect { state ->
                        val nextArtwork = when {
                            state.surahNumber != null && state.surahNumber in 1..114 ->
                                FfiCarArtwork.Surah(state.surahNumber.toUShort())
                            !state.artworkUrl.isNullOrBlank() ->
                                FfiCarArtwork.Url(state.artworkUrl)
                            else -> null
                        }
                        val artworkChanged = snapshotStore.nowPlayingArtwork != nextArtwork
                        snapshotStore.nowPlayingArtwork = nextArtwork
                        if (artworkChanged && snapshotStore.isCarConnected.value) {
                            sessionPlayer.notifyCarMetadataChanged()
                        }
                        val isLoved = withContext(Dispatchers.IO) {
                            val loved = playbackExecutor.isCurrentTrackLoved()
                            if (snapshotStore.isCarConnected.value) {
                                val totalVerses = state.surahNumber?.let { sid ->
                                    RustQuranMetadata.surahById(sid)?.versesCount
                                        ?: runCatching { carPort.surah(sid.toUShort())?.versesCount?.toInt() }.getOrNull()
                                }
                                snapshotStore.updateCarAyahLabel(ayah = state.ayah, totalVerses = totalVerses)
                            }
                            loved
                        }
                        libraryCallback.applyMediaButtonPreferences(
                            isLoved = isLoved,
                            repeatMode = state.repeatMode,
                        )
                    }
            }
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession? =
        mediaLibrarySession

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return try {
            super.onStartCommand(intent, flags, startId)
        } catch (error: IllegalStateException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                error is ForegroundServiceStartNotAllowedException
            ) {
                Log.w(TAG, "Foreground service start blocked by OS background policy", error)
                START_NOT_STICKY
            } else {
                throw error
            }
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        val player = mediaLibrarySession?.player
        if (player == null ||
            !player.playWhenReady ||
            player.mediaItemCount == 0 ||
            player.playbackState == Player.STATE_ENDED
        ) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        clearListener()

        carStateSyncJob?.cancel()
        carStateSyncJob = null
        carConnectionSyncJob?.cancel()
        carConnectionSyncJob = null
        carArtworkPlayer = null

        carLibraryCallback?.detachSession()
        carLibraryCallback = null

        carSnapshotStore?.let { store ->
            store.close()
            if (CarSnapshotStore.active === store) {
                CarSnapshotStore.active = null
            }
        }
        carSnapshotStore = null

        if (becomingNoisyReceiverRegistered) {
            runCatching { unregisterReceiver(becomingNoisyReceiver) }
            becomingNoisyReceiverRegistered = false
        }

        if (ownsController) {
            activeController?.release()
            if (BayaanAudioRuntime.controller === activeController) {
                BayaanAudioRuntime.controller = null
            }
        } else {
            activeController?.detachServiceBackends()
        }
        activeController = null

        mediaLibrarySession?.release()
        mediaLibrarySession = null

        primaryEngine?.release()
        primaryEngine = null

        exoPlayer?.release()
        exoPlayer = null

        if (!ownsController) {
            ambientMixer?.release()
        }
        ambientMixer = null

        forwardingPlayer = null
        serviceScope.cancel()
        super.onDestroy()
    }

    private fun isNightModeConfiguration(): Boolean {
        val uiMode = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        return uiMode != Configuration.UI_MODE_NIGHT_NO
    }

    private fun ensurePlaybackNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val existing = manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID)
        if (existing != null) return

        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            getString(R.string.playback_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = getString(R.string.playback_channel_description)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildSessionActivityPendingIntent(): PendingIntent? {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName) ?: return null
        launchIntent.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        return PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /**
     * Prevents Android 12+ (API 31+) crashes when a headset button or background
     * resumption attempts to promote the service while foreground starts are restricted.
     */
    private inner class ForegroundServiceResilienceListener : MediaSessionService.Listener {
        override fun onForegroundServiceStartNotAllowedException() {
            Log.w(
                TAG,
                "MediaSessionService could not start foreground service on API ${Build.VERSION.SDK_INT}; " +
                    "pausing gracefully instead of crashing.",
            )
            activeController?.dispatch(AudioCommand.Pause)
        }
    }

    private data class CarSyncFingerprint(
        val trackId: String?,
        val surahNumber: Int?,
        val ayah: Int?,
        val reciterId: String?,
        val rewayahId: String?,
        val artworkUrl: String?,
        val repeatMode: RepeatMode,
    )

    companion object {
        private const val TAG = "BayaanMediaService"

        /** Fixed long-lived MediaSession ID — never torn down or recreated across switches. */
        const val SESSION_ID: String = "bayaan_playback_session"

        /** Dedicated Android notification channel for Quran, Mushaf, and Adhkar playback. */
        const val NOTIFICATION_CHANNEL_ID: String = "bayaan_playback"

        const val NOTIFICATION_ID: Int = 4001
    }
}

/**
 * Pure media-tree builder and ID parser retained for shared media-ID helpers and JVM tests.
 */
object BayaanMediaTree {
    const val ROOT_ID: String = "bayaan_root"
    const val HOME_ID: String = "bayaan_home"
    const val RECITERS_ID: String = "bayaan_reciters"
    const val SURAHS_ID: String = "bayaan_surahs"
    const val DOWNLOADS_ID: String = "bayaan_downloads"

    const val RECITER_PREFIX: String = "reciter:"
    const val RECITER_SURAH_PREFIX: String = "reciter_surah:"
    const val SURAH_PREFIX: String = "surah:"
    const val DOWNLOAD_PREFIX: String = "download:"

    val FEATURED_SURAH_IDS: List<Int> = listOf(1, 18, 36, 55, 67, 112)

    fun reciterMediaId(reciterId: String): String = "$RECITER_PREFIX$reciterId"

    fun surahMediaId(surahId: Int): String = "$SURAH_PREFIX$surahId"

    fun reciterSurahMediaId(reciterId: String, surahId: Int): String =
        "$RECITER_SURAH_PREFIX$reciterId:$surahId"

    fun downloadMediaId(trackId: String): String = "$DOWNLOAD_PREFIX$trackId"

    fun parseReciterSurahMediaId(mediaId: String): Pair<String, Int>? {
        if (!mediaId.startsWith(RECITER_SURAH_PREFIX)) return null
        val payload = mediaId.removePrefix(RECITER_SURAH_PREFIX)
        val sepIndex = payload.lastIndexOf(':')
        if (sepIndex <= 0 || sepIndex >= payload.lastIndex) return null
        val reciterId = payload.substring(0, sepIndex)
        val surahId = payload.substring(sepIndex + 1).toIntOrNull() ?: return null
        return reciterId to surahId
    }

    fun buildFolderItem(
        mediaId: String,
        title: String,
        mediaType: Int,
        subtitle: String? = null,
        artworkUrl: String? = null,
    ): MediaItem {
        val metadata = MediaMetadata.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setArtworkUri(RemoteCapabilitiesMapper.sanitizeArtworkUri(artworkUrl))
            .setIsBrowsable(true)
            .setIsPlayable(false)
            .setMediaType(mediaType)
            .build()
        return MediaItem.Builder()
            .setMediaId(mediaId)
            .setMediaMetadata(metadata)
            .build()
    }

    fun toReciterFolderItem(reciter: Reciter): MediaItem = buildFolderItem(
        mediaId = reciterMediaId(reciter.id),
        title = reciter.name,
        subtitle = reciter.nameArabic,
        artworkUrl = reciter.imageUrl,
        mediaType = MediaMetadata.MEDIA_TYPE_ARTIST,
    )

    fun toPlayableMediaItem(mediaId: String, track: AudioTrack): MediaItem {
        val uri = track.localPath?.takeIf { it.isNotBlank() } ?: track.url
        val metadata = MediaMetadata.Builder()
            .setTitle(track.title)
            .setDisplayTitle(track.title)
            .setArtist(track.artist)
            .setAlbumTitle(track.subtitle)
            .setSubtitle(track.subtitle)
            .setArtworkUri(RemoteCapabilitiesMapper.sanitizeArtworkUri(track.artworkUrl))
            .setIsBrowsable(false)
            .setIsPlayable(true)
            .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
            .build()
        return MediaItem.Builder()
            .setMediaId(mediaId)
            .setUri(uri)
            .setMediaMetadata(metadata)
            .build()
    }

    fun <T> paginate(items: List<T>, page: Int, pageSize: Int): List<T> {
        if (items.isEmpty() || page < 0 || pageSize <= 0) return emptyList()
        val startLong = page.toLong() * pageSize.toLong()
        if (startLong >= items.size) return emptyList()
        val start = startLong.toInt()
        val end = (startLong + pageSize.toLong()).coerceAtMost(items.size.toLong()).toInt()
        return items.subList(start, end)
    }
}
