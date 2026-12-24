package com.bayaan.nativeapp.media

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import androidx.core.graphics.drawable.toBitmap
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiMushafPlayerEffect
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiSleepTimerState
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiTrackedPositionResult
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.PlaybackListenTracker
import com.bayaan.nativeapp.analytics.SkipDirection
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioEffect
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.TimingLoadStatus
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.WordClip
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.isUploadIn
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.google.common.util.concurrent.ListenableFuture
import java.io.File
import kotlin.coroutines.ContinuationInterceptor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.yield
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * Local-first audio URI resolver:
 * 1. Valid explicit `track.localPath` (or `file://` / `content://` / `asset://` URI).
 * 2. Bundled Hisnul Muslim Adhkar MP3s (`<assetsRootDir>/audio/adhkar/<file>` -> `asset:///audio/adhkar/<file>`).
 * 3. User uploads by file name under `<documentsDir>/user-recitations`.
 * 4. Remote CDN URL as-is.
 *
 * It never looks for a downloaded surah by its file name: only the download records say which
 * recording a file holds and whether it is complete. [BayaanPlaybackController] asks them each time it
 * loads a track and passes the file as `track.localPath`.
 */
class BayaanAudioUrlResolver(
    private val documentsDir: File? = null,
    private val assetsRootDir: File? = null,
) {
    fun resolveTrackUri(track: AudioTrack): String {
        val explicitLocal = track.localPath?.trim()?.takeIf { it.isNotEmpty() }
        if (explicitLocal != null) {
            if (isDirectSchemeUri(explicitLocal)) return explicitLocal
            val localFile = File(explicitLocal)
            if (localFile.isFile && localFile.length() > 0L) {
                return Uri.fromFile(localFile).toString()
            }
        }

        return resolveRawUrl(rawUrl = track.url, source = track.source)
    }

    fun resolveRawUrl(
        rawUrl: String,
        source: AudioSourceKind = AudioSourceKind.MAIN,
    ): String {
        val trimmed = rawUrl.trim()
        if (trimmed.isEmpty()) return trimmed
        if (isDirectSchemeUri(trimmed)) return trimmed

        // 1. Bundled Adhkar audio files (relative filename like "dhikr_001.mp3" or "audio/adhkar/...").
        if (source == AudioSourceKind.ADHKAR && !isHttpUrl(trimmed)) {
            val fileName = trimmed.substringAfterLast('/')
            if (assetsRootDir != null) {
                val extracted = File(File(assetsRootDir, "audio/adhkar"), fileName)
                if (extracted.isFile && extracted.length() > 0L) {
                    return Uri.fromFile(extracted).toString()
                }
            }
            return "asset:///audio/adhkar/$fileName"
        }

        // 2. Local file path or user-recitations upload under documentsDir.
        if (!isHttpUrl(trimmed)) {
            val directFile = File(trimmed)
            if (directFile.isFile && directFile.length() > 0L) {
                return Uri.fromFile(directFile).toString()
            }
            if (documentsDir != null) {
                val userUpload = File(File(documentsDir, "user-recitations"), trimmed.substringAfterLast('/'))
                if (userUpload.isFile && userUpload.length() > 0L) {
                    return Uri.fromFile(userUpload).toString()
                }
            }
            return trimmed
        }

        return trimmed
    }

    companion object {
        fun isDirectSchemeUri(url: String): Boolean =
            url.startsWith("file://", ignoreCase = true) ||
                url.startsWith("content://", ignoreCase = true) ||
                url.startsWith("asset://", ignoreCase = true)

        fun isHttpUrl(url: String): Boolean =
            url.startsWith("https://", ignoreCase = true) ||
                url.startsWith("http://", ignoreCase = true)

        fun hasCacheBustingQuery(url: String): Boolean =
            url.contains("?v=", ignoreCase = true) || url.contains("&v=", ignoreCase = true)

        /** Matches Rust `crates/bayaan-content/src/downloads.rs::sanitize_path_token`. */
        fun sanitizePathToken(raw: String): String? {
            val clean = buildString(raw.length) {
                for (ch in raw) {
                    val isAsciiAlnum = (ch in '0'..'9') || (ch in 'A'..'Z') || (ch in 'a'..'z')
                    if (isAsciiAlnum || ch == '-' || ch == '_' || ch == '.') {
                        append(ch)
                    }
                }
            }
            return if (clean.isEmpty() || clean == "." || clean == ".." || clean.contains("..")) {
                null
            } else {
                clean
            }
        }
    }
}

/**
 * Low-level primary audio engine seam executed by [BayaanPlaybackController].
 *
 * Production binds directly to [BayaanMediaService]'s single primary [ExoPlayer]
 * (bypassing [BayaanForwardingPlayer] to prevent command recursion). JVM tests
 * substitute a deterministic fake.
 */
interface PrimaryPlaybackEngine {
    interface Listener {
        fun onTrackReady(durationMs: Long) {}
        fun onBufferingChanged(buffering: Boolean) {}
        fun onExternalPause() {}
        fun onPlaybackStateChanged(status: PlaybackStatus, durationMs: Long) {}
        fun onTrackEnded() {}
        fun onPlaybackError(message: String) {}
    }

    val currentPositionMs: Long
    val durationMs: Long
    val isPlaying: Boolean
    val wantsToPlay: Boolean
        get() = isPlaying

    fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean)

    fun loadAndPlay(
        track: AudioTrack,
        startPositionMs: Long,
        autoPlay: Boolean,
        playbackRate: Float,
    ) {
        loadAndPlay(track, startPositionMs, autoPlay)
        setPlaybackRate(playbackRate)
    }

    fun pause()

    /**
     * Queue-end pause-before-seek invariant: pauses hardware playback BEFORE seeking to 0 ms
     * so ExoPlayer never auto-restarts an ended track or emits a spurious `PAUSED` overwrite.
     */
    fun pauseAndResetToStart() {
        pause()
        seekTo(0L)
    }

    fun resume()
    fun seekTo(positionMs: Long)
    fun stop()
    fun setPlaybackRate(rate: Float)
    fun setVolume(volume: Float) {}
    fun setListener(listener: Listener?)
    fun release()
}

/**
 * Sink receiving authoritative lock-screen updates from Rust's `UnifiedAudioState`
 * (`FfiAudioEffect.UpdateLockScreen` and `FfiAudioEffect.ClearLockScreen`).
 */
interface LockScreenSink {
    fun updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities)

    fun updateLockScreen(
        metadata: LockScreenMetadata,
        capabilities: RemoteCapabilities,
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {
        updateLockScreen(metadata, capabilities)
    }

    fun updateLockScreenContext(
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {}

    fun clearLockScreen()
}

/**
 * Isolated secondary audio player for ephemeral single-word pronunciation clips
 * (`FfiUnifiedAudioEffect.PlayWord` / `StopWord`). Never registers a `MediaSession`
 * and never requests OS audio focus independently.
 */
interface WordPlaybackBackend {
    fun play(uri: String)
    fun stop()
    fun setOnWordEndedListener(listener: (() -> Unit)?)
    fun setOnWordPlayingListener(listener: (() -> Unit)?) = Unit
    /** Without this listener a clip that fails counts as ended. */
    fun setOnWordFailedListener(listener: (() -> Unit)?) = Unit
    fun release()
}

/** Thin CDN HTTP fetcher passing raw timestamp JSON straight into Rust `TimestampsDb`. */
fun interface TimestampsCdnFetcher {
    suspend fun fetchJson(url: String): String?
}

/** OkHttp-backed [TimestampsCdnFetcher] reusing the process-wide [OkHttpClient]. */
class OkHttpTimestampsCdnFetcher(
    private val client: OkHttpClient,
) : TimestampsCdnFetcher {
    override suspend fun fetchJson(url: String): String? = withContext(Dispatchers.IO) {
        try {
            val request = Request.Builder().url(url).get().build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) return@use null
                response.body?.string()?.takeIf { it.isNotBlank() }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            null
        }
    }
}

/** No-op engine used safely before [BayaanMediaService] attaches its live [ExoPlayer]. */
object NoOpPrimaryPlaybackEngine : PrimaryPlaybackEngine {
    override val currentPositionMs: Long = 0L
    override val durationMs: Long = 0L
    override val isPlaying: Boolean = false
    override val wantsToPlay: Boolean = false
    override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) = Unit
    override fun pause() = Unit
    override fun pauseAndResetToStart() = Unit
    override fun resume() = Unit
    override fun seekTo(positionMs: Long) = Unit
    override fun stop() = Unit
    override fun setPlaybackRate(rate: Float) = Unit
    override fun setVolume(volume: Float) = Unit
    override fun setListener(listener: PrimaryPlaybackEngine.Listener?) = Unit
    override fun release() = Unit
}

/** No-op lock-screen sink used safely before [BayaanMediaService] attaches. */
object NoOpLockScreenSink : LockScreenSink {
    override fun updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) = Unit
    override fun clearLockScreen() = Unit
}

/** No-op word playback backend for pure-JVM tests. */
object NoOpWordPlaybackBackend : WordPlaybackBackend {
    override fun play(uri: String) = Unit
    override fun stop() = Unit
    override fun setOnWordEndedListener(listener: (() -> Unit)?) = Unit
    override fun release() = Unit
}

/**
 * Production secondary [ExoPlayer] dedicated strictly to single-word pronunciation clips
 * (`handleAudioFocus = false`, `handleAudioBecomingNoisy = false`, zero `MediaSession`).
 */
class ExoPlayerWordBackend(
    private val context: Context,
) : WordPlaybackBackend {
    private var player: ExoPlayer? = null
    private var onWordEnded: (() -> Unit)? = null
    private var onWordPlaying: (() -> Unit)? = null
    private var onWordFailed: (() -> Unit)? = null

    private val listener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (playbackState == Player.STATE_ENDED) {
                onWordEnded?.invoke()
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (isPlaying) onWordPlaying?.invoke()
        }

        override fun onPlayerError(error: PlaybackException) {
            (onWordFailed ?: onWordEnded)?.invoke()
        }
    }

    private fun ensurePlayer(): ExoPlayer {
        player?.let { return it }
        val attrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
            .build()
        return ExoPlayer.Builder(context.applicationContext)
            .setAudioAttributes(attrs, /* handleAudioFocus = */ false)
            .setHandleAudioBecomingNoisy(false)
            .build()
            .apply { addListener(listener) }
            .also { player = it }
    }

    override fun play(uri: String) {
        val exo = ensurePlayer()
        exo.setMediaItem(MediaItem.fromUri(uri))
        exo.prepare()
        exo.playWhenReady = true
    }

    override fun stop() {
        player?.let { exo ->
            exo.playWhenReady = false
            exo.stop()
            exo.clearMediaItems()
        }
    }

    override fun setOnWordEndedListener(listener: (() -> Unit)?) {
        onWordEnded = listener
    }

    override fun setOnWordPlayingListener(listener: (() -> Unit)?) {
        onWordPlaying = listener
    }

    override fun setOnWordFailedListener(listener: (() -> Unit)?) {
        onWordFailed = listener
    }

    override fun release() {
        player?.removeListener(listener)
        player?.release()
        player = null
        onWordEnded = null
        onWordPlaying = null
        onWordFailed = null
    }
}

/**
 * Production [PrimaryPlaybackEngine] backed directly by [BayaanMediaService]'s
 * single speech-optimized [ExoPlayer].
 *
 * Enforces exact Android ExoPlayer platform invariants:
 * - Preserves [wantsToPlay] across buffering stalls (`STATE_BUFFERING` only emits buffering when
 *   `wantsToPlay == true`; paused/cued tracks preparing in background never appear buffering).
 * - Enforces queue-end pause-before-seek (`pauseAndResetToStart` calls `exoPlayer.pause()` BEFORE
 *   `exoPlayer.seekTo(0L)` and suppresses the transient reset callback so ended tracks never restart).
 * - Enforces EOF `END_GUARD_MS` (`500L` ms) guard preventing false external pause right before track end.
 * - Re-applies desired playback rate on `STATE_READY` if ExoPlayer reset parameters during prepare.
 */
class ExoPlayerPrimaryEngine(
    private val exoPlayer: ExoPlayer,
    private val urlResolver: BayaanAudioUrlResolver = BayaanAudioUrlResolver(),
) : PrimaryPlaybackEngine {

    private var engineListener: PrimaryPlaybackEngine.Listener? = null

    @Volatile
    private var _wantsToPlay: Boolean = false

    private var desiredPlaybackRate: Float = 1.0f
    private var loadGeneration: Long = 0L
    private var reportedReadyForGeneration: Boolean = false
    private var reportedEndedForGeneration: Boolean = false
    private var suppressingEndedResetCallback: Boolean = false
    private var lastReportedBuffering: Boolean = false

    private val playerListener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            when (playbackState) {
                Player.STATE_ENDED -> {
                    _wantsToPlay = false
                    if (lastReportedBuffering) {
                        lastReportedBuffering = false
                        engineListener?.onBufferingChanged(false)
                    }
                    if (!reportedEndedForGeneration) {
                        reportedEndedForGeneration = true
                        engineListener?.onTrackEnded()
                    }
                }

                Player.STATE_BUFFERING -> {
                    if (suppressingEndedResetCallback) return
                    // Preserve wantsToPlay: only signal buffering when playback intends to play.
                    if (_wantsToPlay && !lastReportedBuffering) {
                        lastReportedBuffering = true
                        engineListener?.onBufferingChanged(true)
                    }
                }

                Player.STATE_READY -> {
                    if (suppressingEndedResetCallback) return
                    if (lastReportedBuffering) {
                        lastReportedBuffering = false
                        engineListener?.onBufferingChanged(false)
                    }
                    if (exoPlayer.playbackParameters.speed != desiredPlaybackRate) {
                        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
                    }
                    if (!reportedReadyForGeneration) {
                        reportedReadyForGeneration = true
                        engineListener?.onTrackReady(durationMs)
                    }
                }

                Player.STATE_IDLE -> {
                    lastReportedBuffering = false
                }
            }
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (suppressingEndedResetCallback) return
            if (!playWhenReady && _wantsToPlay) {
                // EOF END_GUARD_MS (0.5s) guard: never emit a false external pause right before track end.
                if (exoPlayer.playbackState == Player.STATE_ENDED ||
                    isWithinEndGuard(currentPositionMs, durationMs)
                ) {
                    return
                }
                _wantsToPlay = false
                if (lastReportedBuffering) {
                    lastReportedBuffering = false
                    engineListener?.onBufferingChanged(false)
                }
                engineListener?.onExternalPause()
            } else if (playWhenReady) {
                _wantsToPlay = true
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (suppressingEndedResetCallback) return
            if (isPlaying && lastReportedBuffering) {
                lastReportedBuffering = false
                engineListener?.onBufferingChanged(false)
            } else if (!isPlaying &&
                exoPlayer.playbackState == Player.STATE_BUFFERING &&
                _wantsToPlay &&
                !lastReportedBuffering
            ) {
                lastReportedBuffering = true
                engineListener?.onBufferingChanged(true)
            }
        }

        override fun onPlayerError(error: PlaybackException) {
            _wantsToPlay = false
            lastReportedBuffering = false
            val detail = error.localizedMessage ?: error.errorCodeName
            engineListener?.onPlaybackError(detail)
        }
    }

    init {
        exoPlayer.addListener(playerListener)
    }

    override val currentPositionMs: Long
        get() = exoPlayer.currentPosition.coerceAtLeast(0L)

    override val durationMs: Long
        get() = exoPlayer.duration.takeIf { it > 0L } ?: 0L

    override val isPlaying: Boolean
        get() = exoPlayer.isPlaying

    override val wantsToPlay: Boolean
        get() = _wantsToPlay

    override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
        loadAndPlay(track, startPositionMs, autoPlay, desiredPlaybackRate)
    }

    override fun loadAndPlay(
        track: AudioTrack,
        startPositionMs: Long,
        autoPlay: Boolean,
        playbackRate: Float,
    ) {
        loadGeneration += 1L
        reportedReadyForGeneration = false
        reportedEndedForGeneration = false
        suppressingEndedResetCallback = false
        lastReportedBuffering = false
        _wantsToPlay = autoPlay
        desiredPlaybackRate = playbackRate.coerceIn(0.5f, 2.0f)

        val resolvedUri = urlResolver.resolveTrackUri(track)
        val metadata = MediaMetadata.Builder()
            .setTitle(track.title)
            .setDisplayTitle(track.title)
            .setArtist(track.artist)
            .setAlbumTitle(track.subtitle)
            .setSubtitle(track.subtitle)
            .setArtworkUri(RemoteCapabilitiesMapper.sanitizeArtworkUri(track.artworkUrl))
            .build()

        val mediaItem = MediaItem.Builder()
            .setMediaId(track.id)
            .setUri(resolvedUri)
            .setMediaMetadata(metadata)
            .build()

        exoPlayer.setMediaItem(mediaItem, startPositionMs.coerceAtLeast(0L))
        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
        exoPlayer.prepare()
        exoPlayer.playWhenReady = autoPlay
    }

    override fun pause() {
        _wantsToPlay = false
        lastReportedBuffering = false
        exoPlayer.pause()
    }

    override fun pauseAndResetToStart() {
        // Strict queue-end invariant: pause BEFORE seeking to 0 ms so ExoPlayer never restarts
        // the finished track, and suppress the resulting STATE_READY(paused) callback.
        _wantsToPlay = false
        lastReportedBuffering = false
        suppressingEndedResetCallback = true
        exoPlayer.pause()
        exoPlayer.seekTo(0L)
    }

    override fun resume() {
        _wantsToPlay = true
        suppressingEndedResetCallback = false
        reportedEndedForGeneration = false
        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
        if (exoPlayer.playbackState == Player.STATE_ENDED) {
            exoPlayer.seekTo(0L)
        }
        exoPlayer.play()
        // A player that was already buffering while paused sends no new state callback.
        if (exoPlayer.playbackState == Player.STATE_BUFFERING && !lastReportedBuffering) {
            lastReportedBuffering = true
            engineListener?.onBufferingChanged(true)
        }
    }

    override fun seekTo(positionMs: Long) {
        reportedEndedForGeneration = false
        exoPlayer.seekTo(positionMs.coerceAtLeast(0L))
    }

    override fun stop() {
        _wantsToPlay = false
        lastReportedBuffering = false
        suppressingEndedResetCallback = false
        reportedEndedForGeneration = false
        exoPlayer.stop()
        exoPlayer.clearMediaItems()
    }

    override fun setPlaybackRate(rate: Float) {
        desiredPlaybackRate = rate.coerceIn(0.5f, 2.0f)
        exoPlayer.setPlaybackSpeed(desiredPlaybackRate)
    }

    override fun setVolume(volume: Float) {
        exoPlayer.volume = volume.coerceIn(0f, 1f)
    }

    override fun setListener(listener: PrimaryPlaybackEngine.Listener?) {
        engineListener = listener
    }

    override fun release() {
        exoPlayer.removeListener(playerListener)
        engineListener = null
    }

    companion object {
        /** Authoritative EOF guard matching `END_GUARD_S = 0.5` in `audio_contract_reference.json`. */
        const val END_GUARD_MS: Long = 500L

        fun isWithinEndGuard(positionMs: Long, durationMs: Long): Boolean =
            durationMs > 0L && positionMs >= (durationMs - END_GUARD_MS).coerceAtLeast(0L)
    }
}

/** Bridges [LockScreenSink] directly to [BayaanForwardingPlayer] with full channel/Adhkar/Car context. */
class ForwardingPlayerLockScreenSink(
    private val forwardingPlayer: BayaanForwardingPlayer,
) : LockScreenSink {
    override fun updateLockScreen(metadata: LockScreenMetadata, capabilities: RemoteCapabilities) {
        forwardingPlayer.updateLockScreen(metadata, capabilities)
    }

    override fun updateLockScreen(
        metadata: LockScreenMetadata,
        capabilities: RemoteCapabilities,
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {
        forwardingPlayer.updateLockScreen(
            metadata = metadata,
            newCapabilities = capabilities,
            channel = channel,
            newAdhkarTrackControls = adhkarTrackControls,
            newCarMode = carMode,
        )
    }

    override fun updateLockScreenContext(
        channel: FfiAudioChannel,
        adhkarTrackControls: AdhkarTrackControls?,
        carMode: Boolean,
    ) {
        forwardingPlayer.updateLockScreenContext(
            channel = channel,
            newAdhkarTrackControls = adhkarTrackControls,
            newCarMode = carMode,
        )
    }

    override fun clearLockScreen() {
        forwardingPlayer.clearLockScreen()
    }
}

/**
 * Process-scoped holder allowing [BayaanMediaService] (instantiated by Android OS)
 * and the Compose UI layer to share one authoritative [BayaanPlaybackController]
 * and [BayaanRepository] without duplicating Media3 sessions.
 */
object BayaanAudioRuntime {
    @Volatile
    var repository: BayaanRepository? = null

    @Volatile
    var controller: BayaanPlaybackController? = null

    @Volatile
    var audioFocusCoordinator: AudioFocusCoordinator? = null

    fun configure(
        repository: BayaanRepository,
        controller: BayaanPlaybackController? = null,
        audioFocusCoordinator: AudioFocusCoordinator? = null,
    ) {
        this.repository = repository
        if (controller != null) {
            this.controller = controller
        }
        if (audioFocusCoordinator != null) {
            this.audioFocusCoordinator = audioFocusCoordinator
        }
    }
}

/**
 * Pure lock-free Android Media3 effect executor implementing [PlayerBridge].
 *
 * Strictly zero portable audio arbitration, queue management, repeat-studio math,
 * sleep-timer countdown, or timestamp binary search lives in Kotlin:
 * - Every command dispatches directly into Rust's `UnifiedAudioState` via [BayaanRepository].
 * - Every returned [FfiUnifiedAudioTransition] is guarded by monotonic [FfiUnifiedAudioTransition.transitionSeq]
 *   and executed once on [BayaanMediaService]'s single primary [ExoPlayer], [BayaanForwardingPlayer],
 *   isolated [AmbientAudioMixer], isolated [WordPlaybackBackend], and [AudioFocusCoordinator].
 * - Handles all Android platform edge cases: queue-end pause-before-seek, buffering `wantsToPlay`
 *   preservation, `ACTION_AUDIO_BECOMING_NOISY`, Adhkar Play-All vs single-dhikr lock-screen controls,
 *   `#503` Main/Mushaf/Adhkar lock-screen handover, transient audio-focus duck/pause + resume ordering,
 *   EOF `END_GUARD_MS` (500 ms), offline cross-surah `timestamps_v5.db` lookup, non-blocking 5,000 ms
 *   timing-vote timeout with post-timeout background completion, deferred Repeat Studio `fromAyah > 1`
 *   initial seek, 4,000 ms `PlaybackFailureNotice` debounce, and Rust `UserDb` listening history sync.
 */
class BayaanPlaybackController(
    private val repository: BayaanRepository,
    primaryEngine: PrimaryPlaybackEngine = NoOpPrimaryPlaybackEngine,
    lockScreenSink: LockScreenSink = NoOpLockScreenSink,
    private val ambientMixer: AmbientAudioMixer,
    private val scope: CoroutineScope,
    private val ownsScope: Boolean = false,
    private val audioFocusCoordinator: AudioFocusCoordinator = NoOpAudioFocusCoordinator(),
    private val wordBackend: WordPlaybackBackend = NoOpWordPlaybackBackend,
    private val urlResolver: BayaanAudioUrlResolver = BayaanAudioUrlResolver(),
    private val timestampsCdnFetcher: TimestampsCdnFetcher? = null,
    private val pollIntervalMs: Long = DEFAULT_POLL_INTERVAL_MS,
    private val sleepTimerTickIntervalMs: Long = SLEEP_TIMER_TICK_INTERVAL_MS,
    private val timingVoteTimeoutMs: Long = SET_CLASS_VOTE_TIMEOUT_MS,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val clockMs: () -> Long = System::currentTimeMillis,
    sessionHistory: PlaybackHistorySource? = null,
    private val playerText: PlayerTextLocalizer = PlayerTextLocalizer(repository),
    private val lockScreenArtwork: LockScreenArtworkResolver? = null,
    /** When set, [restoreSession] runs by itself as soon as this returns. */
    awaitSessionRestoreReady: (suspend () -> Unit)? = null,
) : PlayerBridge {

    constructor(
        context: Context,
        repository: BayaanRepository,
        dispatcher: CoroutineDispatcher = Dispatchers.Main.immediate,
    ) : this(
        repository = repository,
        ambientMixer = AmbientAudioMixer(
            context = context,
            dispatcher = dispatcher,
            assetsRootDir = resolveAssetsRootDir(context),
        ),
        scope = CoroutineScope(
            SupervisorJob() + dispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
        ),
        ownsScope = true,
        audioFocusCoordinator = resolveBayaanApplication(context)?.audioFocusCoordinator
            ?: NoOpAudioFocusCoordinator(),
        wordBackend = ExoPlayerWordBackend(context),
        urlResolver = BayaanAudioUrlResolver(
            documentsDir = (context.applicationContext ?: context).filesDir,
            assetsRootDir = resolveAssetsRootDir(context),
        ),
        timestampsCdnFetcher = resolveBayaanApplication(context)
            ?.okHttpClient
            ?.let(::OkHttpTimestampsCdnFetcher),
        sessionHistory = resolveBayaanApplication(context)?.let { app ->
            EnginePlaybackHistorySource(Dispatchers.IO) { app.nativeEngine.engine }
        },
        playerText = createPlayerText(context, repository),
        lockScreenArtwork = LockScreenArtworkResolver(
            assetsRootDir = resolveAssetsRootDir(context),
            appIcon = { appIconFile(context) },
        ),
        awaitSessionRestoreReady = {
            // The controller is created while the application is still starting.
            yield()
            // The catalogue names the current audio servers, and an upgrade writes the saved queue.
            repository.isHydrated.first { it }
            resolveBayaanApplication(context)?.upgradeMigrator?.state?.first { state ->
                state !is AndroidUpgradeState.Migrating && state !is AndroidUpgradeState.Failed
            }
        },
    )

    private val executionDispatcher: CoroutineDispatcher =
        (scope.coroutineContext[ContinuationInterceptor] as? CoroutineDispatcher)
            ?: Dispatchers.Main.immediate

    /**
     * Held from reading the state, through the Rust call, to the end of [applyUnifiedTransition], so
     * commands and player callbacks run one at a time in the order they arrived. Never taken twice
     * by one coroutine and never held over a download or a delay.
     */
    private val transitionMutex = Mutex()

    /** Keep database writes in the order they were made. */
    private val historyWriteMutex = Mutex()
    private val sessionWriteMutex = Mutex()

    private val sessionStore = PlaybackSessionStore(
        repository = repository,
        ioDispatcher = ioDispatcher,
        history = sessionHistory,
    )
    private var sessionRestoreStarted: Boolean = false
    private val restoresSessionByItself: Boolean = awaitSessionRestoreReady != null
    private val sessionRestored = CompletableDeferred<Unit>()
    private var isRestoringSession: Boolean = false

    /** The restored track stays unloaded until it is played, so an offline launch reports no error. */
    private var restoredTrackAwaitsLoad: Boolean = false

    /** A command already chose what the player holds, so an older session must not replace it. */
    private var queueChosenByCommand: Boolean = false
    private var sleepTimerChosenByCommand: Boolean = false
    private var hasSavedSleepTimerEnd: Boolean = false
    private var savedTransportApplied: Boolean = false
    private var savedQueue: List<AudioTrack>? = null
    private var savedPlace: PlaybackPlace? = null
    private var savedAmbientSound: AmbientSound? = null
    private var ambientChosenByCommand: Boolean = false
    private val ambientPreferencesLoaded = CompletableDeferred<Unit>()

    /** Error text the user closed; Rust repeats it in every transition until the next play. */
    private var dismissedErrorMessage: String? = null

    /** Counts what the shared player was given, so a callback of an earlier track is not applied to it. */
    private var primaryLoadCount: Long = 0L

    /** The shared player got a track that it has not reported ready yet. */
    private var isPrimaryTrackLoading: Boolean = false

    /** What the player state shows, with the names Rust was given and before [playerText]. */
    private var queueAsQueued: List<AudioTrack> = emptyList()
    private var trackAsQueued: AudioTrack? = null
    private var lockScreenAsQueued: LockScreenMetadata? = null

    private val localArtworkUrls = mutableMapOf<String, String>()

    /** The queue track loaded last, with the file or address it was played from. */
    private var lastLoadedQueueTrack: AudioTrack? = null

    private var primaryEngine: PrimaryPlaybackEngine = primaryEngine
    private var lockScreenSink: LockScreenSink = lockScreenSink

    private var lastExecutedTransitionSeq: ULong = 0UL
    private var isApplyingOwnTransition: Boolean = false
    private var isTransientlyDucked: Boolean = false
    private var resumeChannelAfterTransientLoss: FfiAudioChannel? = null
    private var resumeAmbientAfterTransientLoss: Pair<AmbientSound, Float>? = null

    private data class PendingPreBindPrimaryState(
        val track: AudioTrack,
        val source: AudioSourceKind,
        val channel: FfiAudioChannel,
        val startPositionMs: Long,
        val playbackRate: Float,
        val autoPlay: Boolean,
    )

    private var loadedPrimaryTrackId: String? = null
    private var loadedPrimarySource: AudioSourceKind? = null
    private var pendingPreBindPrimaryState: PendingPreBindPrimaryState? = null
    private var serviceBindContext: Context? = null

    /**
     * Told about what the player state does not show: a main track that ended or was skipped, before the
     * player moves on.
     */
    @Volatile
    var listenTracker: PlaybackListenTracker? = null

    /** Receives the seeks, speed changes and ambient switches the listener makes. */
    @Volatile
    var analyticsEvents: BayaanAnalyticsEvents? = null

    private var displayedMushafRewayah: RewayahId = RewayahId.HAFS
    private var followAlongEnabled: Boolean = true
    private var lastLoadedMushafUrl: String? = null
    private var lastLoadedMushafSurah: Int? = null
    private var lastLoadedMushafRewayatId: String? = null
    private var lastLoadedMushafReciterRewayahName: String? = null

    /** Reciter's rewayah as shown to the user; timing calls resolve theirs from the stream id. */
    private var lastLoadedMushafRewayahLabel: String? = null
    private var lastLoadedMushafTrack: AudioTrack? = null
    private var lastMushafRequest: FfiMushafPlaybackRequest? = null

    private var currentSurahMapping: FfiSurahTimingMapping? = null
    private var activeReciterRewayahName: String? = null
    private var wordTimingsByVerseKey: Map<String, List<FfiWordTimingSegment>> = emptyMap()
    private val inFlightTimingVotes: MutableSet<String> = mutableSetOf()
    /** Running fetches by stream and surah; a second caller waits for the first one's result. */
    private val inFlightSurahTimestampFetches: MutableMap<String, CompletableDeferred<Unit>> = mutableMapOf()

    /** Both keyed by [timingKey]. */
    private val timingStatuses: MutableMap<String, TimingLoadStatus> = mutableMapOf()
    private val failedTimingLoads: MutableSet<String> = mutableSetOf()

    /** Counts the clips given to [wordBackend], so a callback of an earlier one is not applied to the next. */
    private var wordPlayCount: Long = 0L

    private var pendingSeekTargetMs: Long? = null
    private var pendingSeekExpiresAtMs: Long = 0L

    private var lastPlaybackFailureNoticeMs: Long = Long.MIN_VALUE / 2
    private var lastPersistedPositionAtMs: Long = 0L
    private var lastPersistedTrackId: String? = null

    private var positionSyncJob: Job? = null
    private var sleepTimerTickerJob: Job? = null

    /** Up to when the sleep timer has counted down. */
    private var sleepTimerCountedAtMs: Long = 0L
    private var mushafTimestampsFetchJob: Job? = null
    private var unregisterFocusTransitionListener: (() -> Unit)? = null
    private var mediaControllerFuture: ListenableFuture<MediaController>? = null
    private var mediaController: MediaController? = null

    /** Zero-reflection Robolectric test seam inspecting the active MediaController bind future. */
    internal val activeMediaControllerFutureForTest: ListenableFuture<MediaController>?
        get() = mediaControllerFuture

    private val _uiState = MutableStateFlow(PlayerUiState())
    override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()

    private val _miniPlayerState = MutableStateFlow(MiniPlayerState())
    override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()

    private val _activeVerseKey = MutableStateFlow<VerseKey?>(null)
    override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()

    private val engineListener = object : PrimaryPlaybackEngine.Listener {
        override fun onTrackReady(durationMs: Long) {
            launchPlayerCallback { handleTrackReady(durationMs) }
        }

        override fun onBufferingChanged(buffering: Boolean) {
            launchPlayerCallback { handleBufferingChanged(buffering) }
        }

        override fun onExternalPause() {
            launchPlayerCallback { handleExternalPause() }
        }

        override fun onPlaybackStateChanged(status: PlaybackStatus, durationMs: Long) {
            // Legacy compatibility bridge for unit-test fakes emitting coarse status callbacks.
            launchPlayerCallback { handleLegacyPlaybackStateChanged(status, durationMs) }
        }

        override fun onTrackEnded() {
            launchPlayerCallback { handleTrackEnded() }
        }

        override fun onPlaybackError(message: String) {
            launchPlayerCallback { handlePlaybackError(message) }
        }
    }

    init {
        this.primaryEngine.setListener(engineListener)
        this.wordBackend.setOnWordEndedListener { launchWordCallback { handleWordEnded() } }
        this.wordBackend.setOnWordPlayingListener {
            launchWordCallback {
                _uiState.update { it.copy(wordClip = it.wordClip?.copy(status = WordClipStatus.PLAYING)) }
            }
        }
        this.wordBackend.setOnWordFailedListener { launchWordCallback { handleWordFailed() } }

        // Keep UI ambient projection synced with single-sound AmbientAudioMixer.
        scope.launch {
            ambientMixer.state.collect { ambientState ->
                _uiState.update { it.copy(ambient = ambientState) }
            }
        }

        scope.launch {
            loadAmbientPreferences()
            ambientPreferencesLoaded.complete(Unit)
            ambientMixer.state
                .map { it.sound to it.volume }
                .distinctUntilChanged()
                .filter { ambientChosenByCommand }
                .collectLatest { (sound, volume) ->
                    // The volume slider sends many values.
                    delay(AMBIENT_SAVE_DELAY_MS)
                    if (sound != null) savedAmbientSound = sound
                    saveSession { saveAmbient(savedAmbientSound, volume) }
                }
        }

        // Verse labels and follow-along use the numbering of the Mushaf on screen.
        scope.launch {
            repository.observePreferences().collect { preferences ->
                displayedMushafRewayah = preferences.rewayah
                if (followAlongEnabled != preferences.followAlongEnabled) {
                    transitionMutex.withLock {
                        followAlongEnabled = preferences.followAlongEnabled
                        refreshFollowAlongAtPosition(_uiState.value.positionMs)
                        publishTimingStatus()
                    }
                }
            }
        }

        scope.launch {
            playerText.languages.distinctUntilChanged().drop(1).collect {
                transitionMutex.withLock { showInCurrentLanguage() }
            }
        }

        // Observe Android OS audio-focus & becoming-noisy events from AudioFocusCoordinator.
        scope.launch {
            audioFocusCoordinator.events.collect { event ->
                transitionMutex.withLock { handleAudioFocusEvent(event) }
            }
        }

        // Observe externally initiated Rust UnifiedAudioTransitions (e.g. A3 setMicActive / PlayWord).
        unregisterFocusTransitionListener = audioFocusCoordinator.registerTransitionListener { transition ->
            if (isApplyingOwnTransition) return@registerTransitionListener
            val seq = transition.transitionSeq
            if (seq > 0UL && seq <= lastExecutedTransitionSeq) return@registerTransitionListener
            scope.launch {
                transitionMutex.withLock {
                    applyUnifiedTransition(transition = transition, owned = false)
                }
            }
        }

        awaitSessionRestoreReady?.let { awaitReady ->
            scope.launch {
                try {
                    awaitReady()
                    restoreSession()
                } finally {
                    sessionRestored.complete(Unit)
                }
            }
        }
    }

    private fun launchPlayerCallback(handle: suspend () -> Unit) {
        val loadCount = primaryLoadCount
        scope.launch {
            transitionMutex.withLock {
                if (loadCount == primaryLoadCount) handle()
            }
        }
    }

    private fun launchWordCallback(handle: suspend () -> Unit) {
        val playCount = wordPlayCount
        scope.launch {
            transitionMutex.withLock {
                if (playCount == wordPlayCount) handle()
            }
        }
    }

    private fun loadOnPrimaryEngine(
        track: AudioTrack,
        startPositionMs: Long,
        autoPlay: Boolean,
        playbackRate: Float,
    ) {
        primaryLoadCount += 1L
        isPrimaryTrackLoading = true
        restoredTrackAwaitsLoad = false
        primaryEngine.loadAndPlay(
            track = playerText.localize(track),
            startPositionMs = startPositionMs,
            autoPlay = autoPlay,
            playbackRate = playbackRate,
        )
    }

    private fun stopPrimaryEngine() {
        primaryLoadCount += 1L
        isPrimaryTrackLoading = false
        restoredTrackAwaitsLoad = false
        primaryEngine.stop()
    }

    /**
     * Attaches the live [BayaanMediaService] backends (`ExoPlayerPrimaryEngine` and
     * `ForwardingPlayerLockScreenSink`) to this controller, replaying authoritative lock-screen
     * metadata AND any in-flight primary track dispatched during a cold-start pre-bind race or
     * while detached after service teardown (`R2-MINOR-2`).
     */
    fun attachServiceBackends(
        engine: PrimaryPlaybackEngine,
        sink: LockScreenSink,
    ) {
        primaryEngine.setListener(null)
        primaryEngine = engine
        lockScreenSink = sink
        loadedPrimaryTrackId = null
        loadedPrimarySource = null
        primaryEngine.setListener(engineListener)

        val current = _uiState.value
        val desiredVolume = if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f
        primaryEngine.setVolume(desiredVolume)

        // Replay authoritative Rust lock-screen snapshot & channel context onto the live session.
        val metadata = current.lockScreen
        if (metadata != null) {
            lockScreenSink.updateLockScreen(
                metadata = metadata,
                capabilities = current.capabilities,
                channel = current.activeChannel,
                adhkarTrackControls = current.adhkarTrackControls,
                carMode = current.carMode,
            )
        } else {
            lockScreenSink.updateLockScreenContext(
                channel = current.activeChannel,
                adhkarTrackControls = current.adhkarTrackControls,
                carMode = current.carMode,
            )
        }

        // Replay any in-flight primary track dispatched before BayaanMediaService completed
        // onCreate() (or after a prior detachServiceBackends() teardown; R2-MINOR-2).
        val pending = pendingPreBindPrimaryState
        pendingPreBindPrimaryState = null
        if (engine !== NoOpPrimaryPlaybackEngine) {
            val replay = resolvePreBindReplayTarget(current = current, pending = pending)
            if (replay != null) {
                if (pending?.channel == replay.channel) {
                    // Looked up when it was recorded.
                    replayOnAttachedEngine(replay)
                } else {
                    val loadCount = primaryLoadCount
                    // Undispatched: a lookup that has nothing to wait for loads before this returns.
                    scope.launch(start = CoroutineStart.UNDISPATCHED) {
                        transitionMutex.withLock { replayWithCurrentFile(engine, loadCount) }
                    }
                }
            }
            if (restoredTrackAwaitsLoad) {
                scope.launch { transitionMutex.withLock { loadRestoredTrackForCar() } }
            }
        }
    }

    /** A download can have been added or removed since the held track was loaded. */
    private suspend fun replayWithCurrentFile(engine: PrimaryPlaybackEngine, loadCount: Long) {
        fun isSuperseded() = primaryEngine !== engine || primaryLoadCount != loadCount
        if (isSuperseded()) return
        val replay = resolvePreBindReplayTarget(current = _uiState.value, pending = null) ?: return
        val track = trackForLoad(replay.track)
        if (!isSuperseded()) replayOnAttachedEngine(replay.copy(track = track))
    }

    private fun replayOnAttachedEngine(replay: PendingPreBindPrimaryState) {
        val effectiveAutoPlay = replay.autoPlay && !isPlaybackBlockedByFocus()
        loadedPrimaryTrackId = replay.track.id
        loadedPrimarySource = replay.source
        loadOnPrimaryEngine(
            track = replay.track,
            startPositionMs = replay.startPositionMs.coerceAtLeast(0L),
            autoPlay = effectiveAutoPlay,
            playbackRate = replay.playbackRate,
        )
        primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
        val state = _uiState.value
        if (effectiveAutoPlay && shouldPollPosition(state.status, state.activeChannel)) {
            startPositionSync()
        }
    }

    /** Detaches service backends cleanly when [BayaanMediaService] is destroyed. */
    fun detachServiceBackends() {
        primaryEngine.setListener(null)
        primaryEngine = NoOpPrimaryPlaybackEngine
        lockScreenSink = NoOpLockScreenSink
        loadedPrimaryTrackId = null
        loadedPrimarySource = null
        pendingPreBindPrimaryState = null
        stopPositionSync()

        // Release and clear the MediaController bind future so the next MainActivity.onCreate()
        // or playback dispatch cleanly rebinds BayaanMediaService while the process stays alive (R2-MINOR-2).
        val previousFuture = mediaControllerFuture
        mediaControllerFuture = null
        mediaController = null
        previousFuture?.let { future ->
            runCatching { MediaController.releaseFuture(future) }
        }
    }

    /**
     * Connects a Media3 [MediaController] to [BayaanMediaService] so Android binds
     * the playback service while the UI is active.
     */
    fun bindToMediaService(context: Context) {
        val appContext = context.applicationContext ?: context
        serviceBindContext = appContext

        val existingController = mediaController
        if (existingController != null && existingController.isConnected) return
        val existingFuture = mediaControllerFuture
        if (existingFuture != null && !existingFuture.isDone) return
        if (existingFuture != null) {
            mediaControllerFuture = null
            mediaController = null
            runCatching { MediaController.releaseFuture(existingFuture) }
        }

        val sessionToken = SessionToken(
            appContext,
            ComponentName(appContext, BayaanMediaService::class.java),
        )
        val future = MediaController.Builder(appContext, sessionToken).buildAsync()
        mediaControllerFuture = future
        scope.launch {
            runSuspendCatching { future.await() }
                .onSuccess { controller ->
                    if (mediaControllerFuture === future) {
                        mediaController = controller
                    } else {
                        runCatching { controller.release() }
                    }
                }
                .onFailure {
                    if (mediaControllerFuture === future) {
                        mediaControllerFuture = null
                        mediaController = null
                        runCatching { MediaController.releaseFuture(future) }
                    }
                }
        }
    }

    /** Updates the Mushaf display rewayah used by Rust `TimingNumberingService` follow-along projection. */
    fun setDisplayedMushafRewayah(rewayah: RewayahId) {
        displayedMushafRewayah = rewayah
    }

    /** The numbering to ask verse units in: the main player's own rewayah, else the Mushaf on screen. */
    private fun unitRewayah(): RewayahId {
        val state = _uiState.value
        return if (state.activeChannel == FfiAudioChannel.MAIN) {
            state.recitedRewayah ?: RewayahId.HAFS
        } else {
            displayedMushafRewayah
        }
    }

    /** The rewayah of the catalogue stream that [track] plays; `null` when the app has no text of it. */
    private suspend fun streamRewayah(track: AudioTrack): RewayahId? {
        val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return null
        return runSuspendCatching { repository.getReciter(reciterId) }.getOrNull()
            ?.rewayat
            ?.firstOrNull { it.id == track.rewayahId }
            ?.rewayahId
    }

    /** Supplies per-word timing segments for Rust `timingLookupWordAtPosition` (zero Kotlin search). */
    fun setWordTimings(timingsByVerseKey: Map<String, List<FfiWordTimingSegment>>) {
        wordTimingsByVerseKey = timingsByVerseKey
    }

    /** Clears cached per-word timing segments. */
    fun clearWordTimings() {
        wordTimingsByVerseKey = emptyMap()
        _uiState.update { it.copy(activeWordPosition = null) }
    }

    /** Dispatches an [AudioCommand] from Compose UI, Media3 notification, or hardware buttons. */
    override fun dispatch(command: AudioCommand) {
        scope.launch {
            dispatchSuspending(command)
        }
    }

    /** Suspending sequential entry point for dispatching an [AudioCommand] through Rust `UnifiedAudioState`. */
    suspend fun dispatchSuspending(command: AudioCommand) = withContext(executionDispatcher) {
        transitionMutex.withLock {
            // The time a sleeping phone skipped counts before a command can start playback again.
            if (sleepTimerTickerJob?.isActive == true && !_uiState.value.isActivelyPlaying) countDownSleepTimer()
            noteCommand(command)
            val sourceBefore = _uiState.value.activeSource
            handleCommand(command)
            applySavedTransport()
            saveAfterCommand(command, sourceBefore)
        }
    }

    /** Handles `AudioManager.ACTION_AUDIO_BECOMING_NOISY` immediately via Rust. */
    fun handleBecomingNoisy() {
        scope.launch { handleBecomingNoisySuspending() }
    }

    /** Suspending becoming-noisy handler for deterministic tests and service receiver delivery. */
    suspend fun handleBecomingNoisySuspending() = withContext(executionDispatcher) {
        transitionMutex.withLock { handleBecomingNoisyLocked() }
    }

    private suspend fun handleBecomingNoisyLocked() {
        resumeChannelAfterTransientLoss = null
        resumeAmbientAfterTransientLoss = null
        val current = _uiState.value
        when {
            current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true -> {
                if (!current.mushafState.paused) {
                    val transition = repository.mushafPlayerPause()
                    applyUnifiedTransition(transition = transition, owned = true)
                }
            }
            current.activeChannel == FfiAudioChannel.WORD -> {
                val transition = repository.audioStopWord()
                applyUnifiedTransition(transition = transition, owned = true)
            }
            current.activeSource != null && (current.isActivelyPlaying || current.isLoadingTrack) -> {
                val transition = repository.audioUnifiedDispatch(AudioCommand.Pause)
                applyUnifiedTransition(transition = transition, owned = true)
            }
        }
        // Pause standalone audible ambient playback on headphone unplug too (`R1-MINOR-3`)
        // without discarding the user's selected soundscape.
        if (ambientMixer.state.value.isAudible) {
            val selectedSound = ambientMixer.state.value.sound
            ambientMixer.pause()
            val ambientTransition = repository.audioStopAllAmbient()
            applyUnifiedTransition(
                transition = ambientTransition,
                owned = true,
                preserveAmbientSelectedSound = selectedSound != null,
            )
        }
    }

    /**
     * Loads follow-along timestamps offline-first (`timestamps_v5.db` -> CDN only if missing/stale),
     * resolves numbering via Rust `TimingNumberingService`, starts a non-blocking 5,000 ms timing
     * vote with post-timeout background completion if `needsSetClass`, and fulfills any deferred
     * Repeat Studio `fromAyah > 1` initial seek.
     */
    suspend fun loadLiveTimestamps(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String? = null,
        mushafRewayah: RewayahId = unitRewayah(),
        reciterId: String? = null,
    ) = withContext(executionDispatcher) {
        if (rewayatId.isBlank() || surah !in 1..114) return@withContext
        val fetchKey = "$rewayatId:$surah"
        val streamReciterId = reciterId
            ?: _uiState.value.currentTrack?.takeIf { timingKey(it) == fetchKey }?.reciterId
        setTimingStatus(fetchKey, TimingLoadStatus.LOADING)
        val localStatus = repository.timestampsLocalSurahStatus(rewayatId, surah)
        if (localStatus.isCached) {
            val localMapping = repository.timingResolveLocalSurahNumbering(
                rewayatId = rewayatId,
                surah = surah,
                reciterRewayahName = reciterRewayahName,
                mushafRewayah = mushafRewayah,
            )
            if (localMapping != null) {
                val rawTimings = repository.timestampsRawForSurah(rewayatId, surah)
                applyResolvedSurahMapping(
                    rewayatId = rewayatId,
                    surah = surah,
                    reciterRewayahName = reciterRewayahName,
                    mushafRewayah = mushafRewayah,
                    mapping = localMapping,
                    rawTimings = rawTimings,
                )
            } else {
                // Held, but its verses cannot be numbered.
                setTimingStatus(fetchKey, TimingLoadStatus.READY)
            }
        }

        // Only hit CDN when missing or stale locally (offline-first).
        if (localStatus.isFresh) return@withContext
        val fetcher = timestampsCdnFetcher
        if (fetcher == null) {
            noteMissingTimings(streamReciterId, rewayatId, surah)
            return@withContext
        }
        inFlightSurahTimestampFetches[fetchKey]?.let { running ->
            running.await()
            return@withContext
        }
        inFlightSurahTimestampFetches[fetchKey] = CompletableDeferred()

        try {
            val cdnUrl = repository.buildTimestampsCdnUrl(rewayatId, surah)
            val json = fetcher.fetchJson(cdnUrl)
            if (!json.isNullOrBlank()) {
                applyCdnTimestampsJson(
                    rewayatId = rewayatId,
                    surah = surah,
                    json = json,
                    reciterRewayahName = reciterRewayahName,
                    mushafRewayah = mushafRewayah,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            // Non-fatal on follow-along: malformed CDN payloads (e.g., 502 HTML) or transient
            // network failures degrade gracefully without crashing the controller scope.
        } finally {
            inFlightSurahTimestampFetches.remove(fetchKey)?.complete(Unit)
        }
        noteMissingTimings(streamReciterId, rewayatId, surah)
    }

    /** Loads the current recitation's verse timings again if that failed, as once the device is back online. */
    fun retryFailedTimestamps() {
        scope.launch {
            val track = trackAsQueued?.takeIf { _uiState.value.activeChannel == FfiAudioChannel.MAIN }
                ?: return@launch
            val key = timingKey(track) ?: return@launch
            if (failedTimingLoads.remove(key)) loadTimestampsForTrack(track)
        }
    }

    /** After a load: notes why there are no timings, when there are none. */
    private suspend fun noteMissingTimings(reciterId: String?, rewayatId: String, surah: Int) {
        if (repository.timestampsLocalSurahStatus(rewayatId, surah).isCached) return
        val stream = catalogueStream(reciterId, rewayatId)
        val status = when {
            // RN says nothing for a recitation it offers no follow-along for.
            stream == null || !stream.hasTimestamps -> TimingLoadStatus.IDLE
            !stream.coversTimings(surah) -> TimingLoadStatus.NOT_COVERED
            else -> TimingLoadStatus.FAILED
        }
        val key = "$rewayatId:$surah"
        if (status != TimingLoadStatus.NOT_COVERED) failedTimingLoads.add(key)
        setTimingStatus(key, status)
    }

    private fun timingKey(track: AudioTrack?): String? {
        if (track?.source != AudioSourceKind.MAIN) return null
        val surah = track.surah ?: return null
        val rewayatId = track.rewayahId ?: track.reciterId
        return rewayatId?.takeIf { it.isNotBlank() }?.let { "$it:$surah" }
    }

    private fun shownTimingStatus(track: AudioTrack?, channel: FfiAudioChannel): TimingLoadStatus {
        if (channel != FfiAudioChannel.MAIN || !followAlongEnabled) return TimingLoadStatus.IDLE
        return timingKey(track)?.let(timingStatuses::get) ?: TimingLoadStatus.IDLE
    }

    private fun setTimingStatus(key: String, status: TimingLoadStatus) {
        timingStatuses[key] = status
        publishTimingStatus()
    }

    private fun publishTimingStatus() {
        _uiState.update { it.copy(timingLoadStatus = shownTimingStatus(it.currentTrack, it.activeChannel)) }
    }

    /**
     * Ingests raw CDN timestamp JSON into Rust `timestamps_v5.db`, resolves numbering, fulfills
     * Mushaf player timestamps (ONLY when Mushaf is active on [rewayatId]), and attaches timings
     * to Repeat Studio (triggering any deferred `fromAyah > 1` initial seek).
     */
    suspend fun applyCdnTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
        reciterRewayahName: String? = null,
        mushafRewayah: RewayahId = unitRewayah(),
    ) = withContext(executionDispatcher) {
        ingestCdnTimestampsJson(
            rewayatId = rewayatId,
            surah = surah,
            json = json,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
            cancelPendingMushafFetch = true,
        )
    }

    private suspend fun ingestCdnTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
        cancelPendingMushafFetch: Boolean,
    ) {
        if (rewayatId.isBlank() || surah !in 1..114 || json.isBlank()) return
        repository.timestampsCacheSurahJson(rewayatId = rewayatId, surah = surah, json = json, source = "r2")

        transitionMutex.withLock {
            if (mushafWantsTimestamps(rewayatId, surah)) {
                // The fetch itself calls this when its download arrives and must not cancel itself.
                if (cancelPendingMushafFetch) mushafTimestampsFetchJob?.cancel()
                mushafTimestampsFetchJob = null
                feedMushafPlayer {
                    repository.mushafPlayerProvideTimestampsJson(
                        rewayatId = rewayatId,
                        surah = surah,
                        json = json,
                    )
                }
            }
        }

        val mapping = repository.timingResolveSurahNumbering(
            rewayatId = rewayatId,
            surah = surah,
            timingsJson = json,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
        )
        val rawTimings = repository.timestampsRawForSurah(rewayatId, surah)
        applyResolvedSurahMapping(
            rewayatId = rewayatId,
            surah = surah,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
            mapping = mapping,
            rawTimings = rawTimings,
        )
    }

    /**
     * Whether the Mushaf session can use timings of [surah]. A session that a word clip or another
     * player interrupted while it loaded still takes them: nothing would fetch them again.
     */
    private fun mushafWantsTimestamps(rewayatId: String, surah: Int): Boolean {
        val state = _uiState.value
        val mushaf = state.mushafState ?: return false
        return mushaf.active &&
            mushaf.rewayatId == rewayatId &&
            mushaf.currentSurah.toInt() == surah &&
            (state.activeChannel == FfiAudioChannel.MUSHAF || !mushaf.hasTimestamps)
    }

    /**
     * Applies timings or a vote verdict, either of which starts a loading Mushaf session. One that was
     * paused, or lost the player, while it loaded gets ready but stays paused.
     */
    private suspend fun feedMushafPlayer(feed: suspend () -> FfiUnifiedAudioTransition) {
        val before = _uiState.value
        val staysPaused = before.activeChannel != FfiAudioChannel.MUSHAF || before.mushafState?.paused == true
        val fed = feed()
        val transition = if (staysPaused) {
            val paused = repository.mushafPlayerPause()
            paused.copy(effects = fed.effects + paused.effects, notices = fed.notices + paused.notices)
        } else {
            fed
        }
        applyUnifiedTransition(transition = transition, owned = true)
    }

    /**
     * Attaches pre-parsed raw surah timings directly to Rust Repeat Studio (triggering any
     * deferred `fromAyah > 1` initial seek) — ideal for offline caches and deterministic tests.
     */
    suspend fun setRawTimingsForSurah(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ) = withContext(executionDispatcher) {
        transitionMutex.withLock {
            attachRepeatStudioTimingsIfActive(
                surah = surah,
                rewayatId = rewayatId,
                reciterRewayahName = reciterRewayahName,
                rawTimings = rawTimings,
            )
        }
    }

    /** Forces a single position/follow-along/Repeat-Studio poll immediately (useful in deterministic tests). */
    suspend fun syncPositionNow() = withContext(executionDispatcher) {
        transitionMutex.withLock { pollPlaybackTick() }
    }

    /** Forces a single Rust sleep-timer tick immediately (useful in deterministic tests). */
    suspend fun tickSleepTimerNow(elapsedMs: Long = sleepTimerTickIntervalMs) = withContext(executionDispatcher) {
        transitionMutex.withLock {
            val transition = repository.audioOnSleepTimerTick(elapsedMs.coerceAtLeast(1L))
            handleSleepTimerTickTransition(transition)
        }
    }

    // ── Saved Session ────────────────────────────────────────────────────────

    /**
     * Shows the last main queue again, paused where it stood, and lets a sleep timer that still has
     * time left go on (`restoreSession.ts`). Runs once per controller; does nothing to a player that
     * already holds something.
     */
    suspend fun restoreSession() = withContext(executionDispatcher) {
        if (sessionRestoreStarted) return@withContext
        sessionRestoreStarted = true
        try {
            restoreSavedSession()
        } finally {
            sessionRestored.complete(Unit)
        }
    }

    override suspend fun awaitRestoredSession(): Boolean {
        if (restoresSessionByItself || sessionRestoreStarted) sessionRestored.await()
        return _uiState.value.currentTrack != null
    }

    private suspend fun restoreSavedSession() {
        // An upgrade can have written the old app's choice after this controller was created.
        loadAmbientPreferences()
        restoreSleepTimer()
        if (queueChosenByCommand) return
        val session = sessionStore.loadSession() ?: return
        transitionMutex.withLock {
            val state = _uiState.value
            if (queueChosenByCommand ||
                state.activeSource != null ||
                state.activeChannel != FfiAudioChannel.IDLE ||
                repository.audioUnifiedSnapshot().playbackState.toAppModel().currentTrack != null
            ) {
                return@withLock
            }
            isRestoringSession = true
            try {
                val loaded = repository.audioUnifiedLoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = session.tracks,
                    startIndex = session.index,
                    autoPlay = false,
                )
                applyUnifiedTransition(transition = loaded, owned = true, refreshQueue = true)
                if (session.positionMs > 0L) {
                    val sought = repository.audioUnifiedDispatch(AudioCommand.SeekTo(session.positionMs))
                    applyUnifiedTransition(transition = sought, owned = true)
                }
            } finally {
                isRestoringSession = false
            }
            applySavedTransport()
            saveMainSession(_uiState.value)
            loadRestoredTrackForCar()
        }
    }

    /** A car shows only what the media session holds, so there the restored track loads at once, paused. */
    private suspend fun loadRestoredTrackForCar() {
        val state = _uiState.value
        if (!state.carMode || !restoredTrackAwaitsLoad || isRestoringSession) return
        // Without a service there is no media session yet; attachServiceBackends() loads the track.
        if (primaryEngine === NoOpPrimaryPlaybackEngine) return
        if (state.activeSource != AudioSourceKind.MAIN || state.status != PlaybackStatus.PAUSED) return
        val track = state.currentTrack ?: return
        val playable = trackForLoad(track)
        loadedPrimaryTrackId = track.id
        loadedPrimarySource = AudioSourceKind.MAIN
        loadOnPrimaryEngine(
            track = playable,
            startPositionMs = state.positionMs,
            autoPlay = false,
            playbackRate = state.playbackRate,
        )
    }

    private suspend fun restoreSleepTimer() {
        if (sleepTimerChosenByCommand) return
        val endAtMs = sessionStore.sleepTimerEndMs() ?: return
        transitionMutex.withLock {
            if (sleepTimerChosenByCommand || repository.audioUnifiedSnapshot().sleepTimer != null) return
            hasSavedSleepTimerEnd = true
            val remainingMs = endAtMs - clockMs()
            if (remainingMs <= 0L) {
                clearSavedSleepTimer()
                return
            }
            // Rust counts whole minutes: start with the next one and take the excess off.
            val minutes = (remainingMs + 59_999L) / 60_000L
            val started = repository.audioSetSleepTimer(FfiSleepTimerMode.Minutes(minutes.toUInt()))
            applyUnifiedTransition(transition = started, owned = true)
            val excessMs = minutes * 60_000L - remainingMs
            if (excessMs > 0L) {
                handleSleepTimerTickTransition(repository.audioOnSleepTimerTick(excessMs))
            }
        }
    }

    private fun clearSavedSleepTimer() {
        if (!hasSavedSleepTimerEnd) return
        hasSavedSleepTimerEnd = false
        saveSession { saveSleepTimerEnd(null) }
    }

    /** Returns once `uiState.ambient` holds the saved volume, for a caller that starts the process. */
    suspend fun awaitAmbientPreferences() = ambientPreferencesLoaded.await()

    private suspend fun loadAmbientPreferences() {
        if (ambientChosenByCommand) return
        val (sound, volume) = sessionStore.ambient() ?: return
        if (ambientChosenByCommand || ambientMixer.state.value.isEnabled) return
        savedAmbientSound = sound
        ambientMixer.setAmbient(sound = sound, enabled = false, volume = volume)
    }

    private fun saveSession(write: suspend PlaybackSessionStore.() -> Unit) {
        scope.launch {
            sessionWriteMutex.withLock {
                runSuspendCatching { sessionStore.write() }
            }
        }
    }

    private fun saveMainSession(state: PlayerUiState) {
        if (isRestoringSession ||
            state.activeSource != AudioSourceKind.MAIN ||
            state.activeChannel != FfiAudioChannel.MAIN
        ) {
            return
        }
        val track = state.currentTrack ?: return
        val queue = queueAsQueued
        if (queue.isEmpty()) return
        if (queue != savedQueue) {
            savedQueue = queue
            saveSession { saveQueue(queue) }
        }
        val isSettled = state.status == PlaybackStatus.PAUSED || state.status == PlaybackStatus.ENDED
        val place = savedPlace
        if (isSettled || place == null || place.trackId != track.id || place.index != state.queueIndex) {
            saveMainPlace(state, track, state.positionMs, state.durationMs)
        }
    }

    private fun saveMainPlace(state: PlayerUiState, track: AudioTrack, positionMs: Long, durationMs: Long) {
        if (state.activeSource != AudioSourceKind.MAIN || state.activeChannel != FfiAudioChannel.MAIN) return
        val place = PlaybackPlace(
            trackId = track.id,
            index = state.queueIndex,
            positionMs = positionMs,
            durationMs = durationMs,
        )
        if (place == savedPlace) return
        savedPlace = place
        saveSession { savePlace(place) }
    }

    private fun noteCommand(command: AudioCommand) {
        when (command) {
            is AudioCommand.LoadQueue,
            is AudioCommand.AddToQueue,
            is AudioCommand.PlayNext,
            is AudioCommand.ClearQueue,
            is AudioCommand.StartAdhkarSession,
            is AudioCommand.StartMushafPlayback,
            is AudioCommand.PlayMushafFromVerse,
            AudioCommand.Stop,
            AudioCommand.Dismiss,
            -> queueChosenByCommand = true
            is AudioCommand.SetSleepTimer -> sleepTimerChosenByCommand = true
            is AudioCommand.SetAmbient -> ambientChosenByCommand = true
            else -> Unit
        }
    }

    /**
     * Gives the main player the saved speed and repeat mode once it holds its first queue: Rust
     * ignores both while nothing is loaded, and keeps them for the rest of the process.
     */
    private suspend fun applySavedTransport() {
        if (savedTransportApplied) return
        val state = _uiState.value
        if (state.activeSource != AudioSourceKind.MAIN || state.activeChannel != FfiAudioChannel.MAIN) return
        savedTransportApplied = true
        val rate = repository.observeAppSettings().value.playbackSpeed
        if (state.playbackRate == 1.0f && rate.isFinite() && rate > 0f && rate != 1.0f) {
            val transition = repository.audioUnifiedDispatch(AudioCommand.SetRate(rate.coerceIn(0.5f, 2.0f)))
            applyUnifiedTransition(transition = transition, owned = true)
        }
        val repeatMode = sessionStore.repeatMode()
        if (state.repeatMode == RepeatMode.OFF && repeatMode != RepeatMode.OFF) {
            val transition = repository.audioUnifiedDispatch(AudioCommand.SetRepeatMode(repeatMode))
            applyUnifiedTransition(transition = transition, owned = true)
        }
    }

    private fun saveAfterCommand(command: AudioCommand, sourceBefore: AudioSourceKind?) {
        val state = _uiState.value
        val isMainActive = state.activeSource == AudioSourceKind.MAIN && state.activeChannel == FfiAudioChannel.MAIN
        when (command) {
            is AudioCommand.SetRate, is AudioCommand.StartRepeatStudio, is AudioCommand.MushafSetRate -> {
                val mushafRate = when {
                    command is AudioCommand.MushafSetRate -> command.rate.coerceIn(0.5f, 2.0f)
                    state.activeChannel == FfiAudioChannel.MUSHAF -> state.mushafState?.rate
                    else -> null
                }
                if (mushafRate != null) {
                    saveMushafPreferences { it.copy(rate = mushafRate) }
                } else if (isMainActive) {
                    val rate = state.playbackRate
                    scope.launch {
                        sessionWriteMutex.withLock {
                            if (repository.observeAppSettings().value.playbackSpeed != rate) {
                                runSuspendCatching {
                                    repository.updatePreferences { it.copy(playbackSpeed = rate) }
                                }
                            }
                        }
                    }
                }
            }
            is AudioCommand.SetRepeatMode, AudioCommand.CycleRepeatMode -> {
                val mode = state.repeatMode
                if (isMainActive) saveSession { saveRepeatMode(mode) }
            }
            is AudioCommand.ClearQueue,
            is AudioCommand.RemoveQueueItem,
            is AudioCommand.RemoveUploadsFromQueue,
            AudioCommand.Dismiss,
            -> {
                val clearsMain = if (command is AudioCommand.ClearQueue) {
                    command.source == AudioSourceKind.MAIN
                } else {
                    // Closing an adhkar or the Mushaf player must not forget the main queue.
                    sourceBefore == AudioSourceKind.MAIN && state.activeSource == null
                }
                if (clearsMain) {
                    savedQueue = null
                    savedPlace = null
                    saveSession { clearQueue() }
                }
            }
            else -> Unit
        }
    }

    private fun saveMushafPreferences(transform: (MushafPlayerPreferences) -> MushafPlayerPreferences) {
        scope.launch {
            sessionWriteMutex.withLock {
                runSuspendCatching { MushafPlayerPreferences.update(repository, transform) }
            }
        }
    }

    /** Executes legacy [AudioEffect]s directly (retained for thin unit-test verification). */
    fun executeEffects(effects: List<AudioEffect>) {
        for (effect in effects) {
            when (effect) {
                is AudioEffect.LoadAndPlay -> {
                    loadedPrimaryTrackId = effect.track.id
                    loadedPrimarySource = effect.track.source
                    loadOnPrimaryEngine(
                        track = effect.track,
                        startPositionMs = effect.startPositionMs,
                        autoPlay = effect.autoPlay,
                        playbackRate = effect.playbackRate,
                    )
                }
                AudioEffect.Pause -> primaryEngine.pause()
                AudioEffect.Resume -> primaryEngine.resume()
                is AudioEffect.SeekToMs -> primaryEngine.seekTo(effect.positionMs)
                AudioEffect.Stop -> {
                    loadedPrimaryTrackId = null
                    loadedPrimarySource = null
                    stopPrimaryEngine()
                }
                is AudioEffect.SetPlaybackRate -> primaryEngine.setPlaybackRate(effect.rate)
                is AudioEffect.UpdateLockScreen -> lockScreenSink.updateLockScreen(
                    metadata = effect.metadata,
                    capabilities = effect.capabilities,
                    channel = _uiState.value.activeChannel,
                    adhkarTrackControls = _uiState.value.adhkarTrackControls,
                    carMode = _uiState.value.carMode,
                )
                AudioEffect.ClearLockScreen -> lockScreenSink.clearLockScreen()
                is AudioEffect.SetAmbientVolume -> ambientMixer.applyEffect(effect)
            }
        }
    }

    /** Releases timers, listeners, MediaController binding, secondary backends, and owned coroutine scope. */
    fun release() {
        stopPositionSync()
        stopSleepTimerTicker()
        mushafTimestampsFetchJob?.cancel()
        mushafTimestampsFetchJob = null
        unregisterFocusTransitionListener?.invoke()
        unregisterFocusTransitionListener = null
        primaryEngine.setListener(null)
        wordBackend.setOnWordEndedListener(null)
        wordBackend.setOnWordPlayingListener(null)
        wordBackend.setOnWordFailedListener(null)
        wordBackend.release()
        mediaControllerFuture?.let { future ->
            runCatching { MediaController.releaseFuture(future) }
        }
        mediaControllerFuture = null
        mediaController = null
        pendingPreBindPrimaryState = null
        serviceBindContext = null
        ambientMixer.release()
        if (ownsScope) {
            scope.cancel()
        }
    }

    // ── Command Dispatch -> Rust UnifiedAudioState ───────────────────────────

    private suspend fun handleCommand(command: AudioCommand) {
        val current = _uiState.value

        // Sync live engine position into Rust before transport transitions so Pause/Play/Skip/Rate
        // preserve accurate progress.
        val livePositionMs = livePositionMs(current)
        if (current.activeSource != null &&
            current.activeChannel != FfiAudioChannel.MUSHAF &&
            livePositionMs > 0L &&
            command !is AudioCommand.SeekTo &&
            command !is AudioCommand.SeekBy &&
            command !is AudioCommand.SetAmbient &&
            command !is AudioCommand.StopAllAmbient &&
            command !is AudioCommand.SetAmbientPauseWithMain &&
            command !is AudioCommand.StopAmbientSamplingIfPrimaryIdle &&
            command !is AudioCommand.DismissActiveNotice &&
            command !is AudioCommand.DismissPlaybackFailure
        ) {
            repository.audioUnifiedSyncPositionMs(current.activeSource, livePositionMs)
        }

        // Clear accumulated relative-seek window on non-SeekBy transport changes.
        if (command !is AudioCommand.SeekBy) {
            clearPendingSeekWindow()
        }

        // Explicit user pause/stop/dismiss cancels any pending transient or delayed-focus auto-resume.
        val isExplicitPrimaryCancel = command is AudioCommand.Pause ||
            command is AudioCommand.Stop ||
            command is AudioCommand.Dismiss ||
            command is AudioCommand.MushafPause ||
            command is AudioCommand.MushafStop
        if (isExplicitPrimaryCancel) {
            resumeChannelAfterTransientLoss = null
        }

        reportToAnalytics(command, current, livePositionMs)

        when (command) {
            is AudioCommand.SeekBy -> {
                val now = clockMs()
                val basePosition = if (pendingSeekTargetMs != null && now < pendingSeekExpiresAtMs) {
                    pendingSeekTargetMs!!
                } else {
                    livePositionMs
                }
                val duration = primaryEngine.durationMs.takeIf { it > 0L && playerHoldsCurrentTrack(current) }
                    ?: current.durationMs
                val maxPos = if (duration > 0L) duration else Long.MAX_VALUE
                val targetMs = (basePosition + command.deltaMs).coerceIn(0L, maxPos)
                pendingSeekTargetMs = targetMs
                pendingSeekExpiresAtMs = now + PENDING_SEEK_WINDOW_MS
                reportSeek(current, fromMs = livePositionMs, toMs = targetMs)
                val transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(targetMs))
                applyUnifiedTransition(transition = transition, owned = true)
                refreshFollowAlongAtPosition(targetMs)
                savePlaceIfPaused()
            }

            is AudioCommand.SeekToAyah -> {
                val targetMs = resolveAyahSeekPositionMs(command.ayah)
                if (targetMs != null) {
                    reportSeek(current, fromMs = livePositionMs, toMs = targetMs)
                    val transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(targetMs))
                    applyUnifiedTransition(transition = transition, owned = true)
                    refreshFollowAlongAtPosition(targetMs)
                    savePlaceIfPaused()
                    if (command.play && !_uiState.value.isActivelyPlaying && !_uiState.value.isLoadingTrack) {
                        applyUnifiedTransition(
                            transition = repository.audioUnifiedDispatch(AudioCommand.Play),
                            owned = true,
                        )
                    }
                } else if (command.play) {
                    showTrackingUnavailable(current.currentTrack?.surah)
                }
                // So that trying again can work.
                if (targetMs == null) retryFailedTimestamps()
            }

            is AudioCommand.SeekToRewayahUnit -> {
                val mappedTarget = currentSurahMapping
                    ?.entries
                    ?.firstOrNull { command.unitKey in it.unitKeys }
                    ?.timestampFromMs
                    ?.toLong()
                val targetMs = mappedTarget ?: resolveAyahSeekPositionMs(command.fallbackHafsAyah)
                if (targetMs != null) {
                    reportSeek(current, fromMs = livePositionMs, toMs = targetMs)
                    val transition = repository.audioUnifiedDispatch(AudioCommand.SeekTo(targetMs))
                    applyUnifiedTransition(transition = transition, owned = true)
                    refreshFollowAlongAtPosition(targetMs)
                    savePlaceIfPaused()
                } else {
                    retryFailedTimestamps()
                }
            }

            is AudioCommand.SetAmbientPauseWithMain -> {
                val wasAudible = ambientMixer.state.value.isAudible
                ambientMixer.setPauseWithMain(command.pauseWithMain)
                val ambient = ambientMixer.state.value
                if (!wasAudible && ambient.isAudible && ambient.sound != null) {
                    // It plays by itself now, so it needs the audio focus.
                    val transition = repository.audioUnifiedDispatch(
                        AudioCommand.SetAmbient(sound = ambient.sound, enabled = true, volume = ambient.volume),
                    )
                    applyUnifiedTransition(transition = transition, owned = true)
                }
                if (command.pauseWithMain && !current.isActivelyPlaying && !current.isLoadingTrack) {
                    ambientMixer.syncWithPrimaryPlayback(isPrimaryPlaying = false, primaryDidEnd = false)
                }
            }

            AudioCommand.StopAmbientSamplingIfPrimaryIdle -> {
                resumeAmbientAfterTransientLoss = null
                val primaryActive = current.isActivelyPlaying ||
                    current.isLoadingTrack ||
                    (current.activeChannel == FfiAudioChannel.MUSHAF &&
                        current.mushafState?.active == true &&
                        !current.mushafState.paused)
                val selectedSound = ambientMixer.state.value.sound
                val stoppedSampling = ambientMixer.stopSamplingIfPrimaryIdle(
                    isPrimaryActivelyPlaying = primaryActive,
                )
                if (stoppedSampling) {
                    val transition = repository.audioStopAllAmbient()
                    applyUnifiedTransition(
                        transition = transition,
                        owned = true,
                        preserveAmbientSelectedSound = selectedSound != null,
                    )
                }
            }

            AudioCommand.DismissActiveNotice -> {
                _uiState.update { it.copy(activeNotice = null) }
            }

            AudioCommand.DismissPlaybackFailure -> {
                dismissedErrorMessage = current.errorMessage ?: dismissedErrorMessage
                _uiState.update {
                    it.copy(playbackFailureNotice = null, errorMessage = null, mushafPlaybackError = null)
                }
            }

            is AudioCommand.StartRepeatStudio -> {
                if (current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true) {
                    // A new range alone leaves the player where it is, which can be past the range's end.
                    val session = lastMushafRequest?.takeIf { it.rewayatId == current.mushafState.rewayatId }
                    if (command.request.seekToStart && session != null) {
                        startMushafPlayback(
                            session.copy(
                                surah = command.request.surah,
                                startAyah = command.request.fromAyah,
                                rangeStartSurah = command.request.surah,
                                rangeStartAyah = command.request.fromAyah,
                                rangeEndSurah = command.request.surah,
                                rangeEndAyah = command.request.toAyah,
                                verseRepeat = command.request.verseRepeatCount,
                                rangeRepeat = command.request.rangeRepeatCount,
                                rate = command.rate ?: current.mushafState.rate,
                                mushafRewayah = displayedMushafRewayah.toFfi(),
                            ),
                        )
                        return
                    }
                    // Route Mushaf Repeat Studio directly through Rust MushafPlaybackController APIs
                    // because Rust UnifiedAudioState skips Main RepeatStudio ticks while Mushaf is active.
                    if (command.rate != null) {
                        val rateTransition = repository.mushafPlayerSetRate(command.rate)
                        applyUnifiedTransition(transition = rateTransition, owned = true)
                    }
                    val surah = command.request.surah.toInt()
                    val fromAyah = command.request.fromAyah.toInt()
                    val toAyah = command.request.toAyah.toInt()
                    val rangeTransition = repository.mushafPlayerSetRange(
                        rangeStartSurah = surah,
                        rangeStartAyah = fromAyah,
                        rangeEndSurah = surah,
                        rangeEndAyah = toAyah,
                    )
                    applyUnifiedTransition(transition = rangeTransition, owned = true)
                    val countsTransition = repository.mushafPlayerSetRepeatCounts(
                        verseRepeat = command.request.verseRepeatCount.toInt(),
                        rangeRepeat = command.request.rangeRepeatCount.toInt(),
                    )
                    applyUnifiedTransition(transition = countsTransition, owned = true)
                    if (_uiState.value.mushafState?.paused == true) {
                        val resumeTransition = repository.mushafPlayerResume()
                        applyUnifiedTransition(transition = resumeTransition, owned = true)
                    }
                    return
                }
                if (command.rate != null) {
                    val rateTransition = repository.audioUnifiedDispatch(AudioCommand.SetRate(command.rate))
                    applyUnifiedTransition(transition = rateTransition, owned = true)
                }
                val repeatsActivePlayer = current.activeSource == command.request.source.toAppModel()
                // An ended track starts over when it is played, so that comes before the jump to the range.
                if (repeatsActivePlayer && current.status == PlaybackStatus.ENDED) {
                    applyUnifiedTransition(
                        transition = repository.audioUnifiedDispatch(AudioCommand.Play),
                        owned = true,
                    )
                }
                val transition = repository.audioRepeatStudioStart(command.request)
                applyUnifiedTransition(transition = transition, owned = true)
                if (repeatsActivePlayer && _uiState.value.status == PlaybackStatus.PAUSED) {
                    applyUnifiedTransition(
                        transition = repository.audioUnifiedDispatch(AudioCommand.Play),
                        owned = true,
                    )
                }
                val rsSnapshot = repository.audioRepeatStudioSnapshot()
                _uiState.update { it.copy(repeatStudio = RepeatStudioUiState.fromFfi(rsSnapshot)) }

                // Deferred fromAyah > 1 initial seek: if Rust reported pendingInitialSeek because
                // timings aren't cached yet, fetch offline/CDN timestamps and attach immediately.
                // NEVER pass track.subtitle (Arabic surah name) as reciterRewayahName (R1-BLOCKER-2).
                if (rsSnapshot.active && rsSnapshot.pendingInitialSeek) {
                    val rewayatId = command.request.rewayatId
                        ?: _uiState.value.currentTrack?.rewayahId
                        ?: _uiState.value.currentTrack?.reciterId
                    if (!rewayatId.isNullOrBlank()) {
                        scope.launch {
                            loadLiveTimestamps(
                                rewayatId = rewayatId,
                                surah = rsSnapshot.surah.toInt(),
                                reciterRewayahName = command.request.reciterRewayahName?.takeIf { it.isNotBlank() },
                                mushafRewayah = unitRewayah(),
                            )
                        }
                    }
                }
            }

            AudioCommand.StopRepeatStudio -> {
                if (current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true) {
                    val clearRange = repository.mushafPlayerSetRange(null, null, null, null)
                    applyUnifiedTransition(transition = clearRange, owned = true)
                    val resetCounts = repository.mushafPlayerSetRepeatCounts(verseRepeat = 1, rangeRepeat = 1)
                    applyUnifiedTransition(transition = resetCounts, owned = true)
                    return
                }
                val transition = repository.audioRepeatStudioStop()
                applyUnifiedTransition(transition = transition, owned = true)
                _uiState.update { it.copy(repeatStudio = RepeatStudioUiState()) }
            }

            is AudioCommand.LoadQueue -> {
                val transition = repository.audioUnifiedLoadQueue(
                    source = command.source,
                    tracks = command.tracks,
                    startIndex = command.startIndex,
                    autoPlay = command.autoPlay,
                )
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.StartAdhkarSession -> {
                val transition = repository.audioUnifiedStartAdhkarSession(
                    categoryId = command.categoryId,
                    categoryTitle = command.categoryTitle,
                    items = command.items,
                    startIndex = command.startIndex,
                    autoPlay = command.autoPlay,
                )
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.PlayMushafFromVerse -> {
                val (request, rewayahLabel) = buildMushafPlaybackRequest(command) ?: return
                lastLoadedMushafReciterRewayahName = null
                lastLoadedMushafRewayahLabel = rewayahLabel
                startMushafPlayback(request)
                saveMushafPreferences { saved ->
                    saved.copy(
                        rewayatId = if (command.rewayatId != null) request.rewayatId else saved.rewayatId,
                        reciterName = if (command.rewayatId != null) request.reciterName else saved.reciterName,
                        rate = command.rate?.coerceIn(0.5f, 2.0f) ?: saved.rate,
                    )
                }
            }

            is AudioCommand.StartMushafPlayback -> {
                lastLoadedMushafReciterRewayahName = command.request.reciterRewayahName?.takeIf { it.isNotBlank() }
                lastLoadedMushafRewayahLabel = lastLoadedMushafReciterRewayahName
                startMushafPlayback(command.request)
            }

            AudioCommand.MushafNextVerse -> {
                val transition = repository.mushafPlayerNextVerse()
                applyUnifiedTransition(transition = transition, owned = true)
            }

            AudioCommand.MushafPreviousVerse -> {
                val transition = repository.mushafPlayerPreviousVerse()
                applyUnifiedTransition(transition = transition, owned = true)
            }

            AudioCommand.MushafPause -> {
                val transition = repository.mushafPlayerPause()
                applyUnifiedTransition(transition = transition, owned = true)
            }

            AudioCommand.MushafResume -> {
                val transition = repository.mushafPlayerResume()
                applyUnifiedTransition(transition = transition, owned = true)
            }

            AudioCommand.MushafStop -> {
                _uiState.update { it.copy(mushafPlaybackError = null) }
                val transition = repository.mushafPlayerStop()
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.MushafSetRate -> {
                val transition = repository.mushafPlayerSetRate(command.rate)
                applyUnifiedTransition(transition = transition, owned = true)
            }

            is AudioCommand.MushafSetRepeatCounts -> {
                val transition = repository.mushafPlayerSetRepeatCounts(
                    verseRepeat = command.verseRepeat,
                    rangeRepeat = command.rangeRepeat,
                )
                applyUnifiedTransition(transition = transition, owned = true)
            }

            is AudioCommand.MushafSetRange -> {
                val transition = repository.mushafPlayerSetRange(
                    rangeStartSurah = command.start?.surah,
                    rangeStartAyah = command.start?.ayah,
                    rangeEndSurah = command.end?.surah,
                    rangeEndAyah = command.end?.ayah,
                )
                applyUnifiedTransition(transition = transition, owned = true)
            }

            is AudioCommand.PlayWord -> {
                val transition = repository.audioPlayWord(
                    verseKey = command.verseKey,
                    wordPosition = command.wordPosition,
                    urlOverride = command.urlOverride,
                )
                applyUnifiedTransition(transition = transition, owned = true)
            }

            AudioCommand.StopWord -> {
                val transition = repository.audioStopWord()
                applyUnifiedTransition(transition = transition, owned = true)
                // A failed clip is kept until it is stopped or another one starts.
                _uiState.update { it.copy(wordClip = null) }
            }

            AudioCommand.CycleRepeatMode -> {
                val transition = repository.audioCycleRepeatMode()
                applyUnifiedTransition(transition = transition, owned = true)
            }

            is AudioCommand.SelectQueueIndex -> {
                // Verse audio has no queue.
                if (current.isMushafSession()) return
                val source = current.activeSource ?: AudioSourceKind.MAIN
                val transition = repository.audioQueueJumpTo(source, command.index, autoPlay = true)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.RemoveQueueItem -> {
                // Verse audio has no queue.
                if (current.isMushafSession()) return
                val source = current.activeSource ?: AudioSourceKind.MAIN
                val transition = repository.audioQueueRemove(source, command.index)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.RemoveUploadsFromQueue -> removeUploadsFromMainQueue(command.uploadIds)

            is AudioCommand.MoveQueueItem -> {
                // Verse audio has no queue.
                if (current.isMushafSession()) return
                val source = current.activeSource ?: AudioSourceKind.MAIN
                val transition = repository.audioQueueReorder(source, command.fromIndex, command.toIndex)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.AddToQueue -> {
                val transition = repository.audioQueueAdd(command.source, command.tracks)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.PlayNext -> {
                val transition = repository.audioQueuePlayNext(command.source, command.track)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.ClearQueue -> {
                val transition = repository.audioQueueClear(command.source)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.ClearUpNext -> {
                val transition = repository.audioQueueClearUpNext(command.source)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.ShuffleQueue -> {
                val seed = command.seed ?: clockMs()
                val transition = repository.audioQueueShuffle(command.source, seed)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.ShuffleUpNext -> {
                val seed = command.seed ?: clockMs()
                val transition = repository.audioQueueShuffleUpNext(command.source, seed)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.UnshuffleQueue -> {
                val transition = repository.audioQueueUnshuffle(command.source)
                applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
            }

            is AudioCommand.SetAmbient -> {
                resumeAmbientAfterTransientLoss = null
                val ambient = ambientMixer.state.value
                if (command.enabled &&
                    command.sound != null &&
                    command.sound == ambient.sound &&
                    command.volume != ambient.volume &&
                    ambient.isEnabled &&
                    ambient.isPausedWithMain
                ) {
                    // A volume for a sound that waits for the recitation. Through Rust it would count
                    // as a start and take the audio focus from another app.
                    ambientMixer.setVolume(command.volume)
                    return
                }
                // Delegate to audioUnifiedDispatch(SetAmbient) so UniFfiBayaanNativeEngine enforces
                // single-sound cleanup across all other Rust UnifiedAudioState ambient tracks (R1-MAJOR-3).
                val transition = if (command.sound == null) {
                    repository.audioStopAllAmbient()
                } else {
                    repository.audioUnifiedDispatch(command)
                }
                applyUnifiedTransition(transition = transition, owned = true)
                if ((command.sound == null || !command.enabled) &&
                    audioFocusCoordinator.isFocusDelayed.value &&
                    resumeChannelAfterTransientLoss == null &&
                    resumeAmbientAfterTransientLoss == null
                ) {
                    audioFocusCoordinator.abandonFocus()
                }
            }

            AudioCommand.StopAllAmbient -> {
                resumeAmbientAfterTransientLoss = null
                val transition = repository.audioStopAllAmbient()
                applyUnifiedTransition(transition = transition, owned = true)
                if (audioFocusCoordinator.isFocusDelayed.value &&
                    resumeChannelAfterTransientLoss == null &&
                    resumeAmbientAfterTransientLoss == null
                ) {
                    audioFocusCoordinator.abandonFocus()
                }
            }

            is AudioCommand.SetSleepTimer -> {
                val mode: FfiSleepTimerMode? = when {
                    command.stopAtEndOfSurah -> FfiSleepTimerMode.EndOfSurah
                    command.durationMs != null && command.durationMs > 0L -> {
                        val minutes = ((command.durationMs + 59_999L) / 60_000L).toUInt().coerceAtLeast(1U)
                        FfiSleepTimerMode.Minutes(minutes)
                    }
                    else -> null
                }
                val transition = repository.audioSetSleepTimer(mode)
                sleepTimerCountedAtMs = clockMs()
                applyUnifiedTransition(transition = transition, owned = true)
                if (mode is FfiSleepTimerMode.Minutes) {
                    val endAtMs = clockMs() + mode.minutes.toLong() * 60_000L
                    hasSavedSleepTimerEnd = true
                    saveSession { saveSleepTimerEnd(endAtMs) }
                } else {
                    // Also covers an end saved by an earlier process that was not restored yet.
                    hasSavedSleepTimerEnd = true
                    clearSavedSleepTimer()
                }
            }

            is AudioCommand.SetCarMode -> {
                val transition = repository.audioSetCarMode(command.enabled)
                applyUnifiedTransition(transition = transition, owned = true)
            }

            is AudioCommand.SeekTo -> {
                reportSeek(current, fromMs = livePositionMs, toMs = command.positionMs)
                val transition = repository.audioUnifiedDispatch(command)
                applyUnifiedTransition(transition = transition, owned = true)
                refreshFollowAlongAtPosition(command.positionMs)
                persistListeningPositionIfEligible(force = true)
            }

            else -> {
                val needsQueueRefresh = command is AudioCommand.SkipNext ||
                    command is AudioCommand.SkipPrevious ||
                    command is AudioCommand.ActivateSource ||
                    command is AudioCommand.ReleaseSource ||
                    command is AudioCommand.Stop ||
                    command is AudioCommand.Dismiss
                val transition = repository.audioUnifiedDispatch(command)
                applyUnifiedTransition(
                    transition = transition,
                    owned = true,
                    refreshQueue = needsQueueRefresh,
                )
            }
        }

        // If user explicitly cancelled/paused playback while waiting on delayed focus and no ambient
        // sound is also queued for delayed focus, abandon the pending OS AudioFocusRequest cleanly.
        if (isExplicitPrimaryCancel &&
            audioFocusCoordinator.isFocusDelayed.value &&
            resumeChannelAfterTransientLoss == null &&
            resumeAmbientAfterTransientLoss == null
        ) {
            audioFocusCoordinator.abandonFocus()
        }
    }

    /** Where the current track stands. The shared player may still hold what another channel played. */
    private fun livePositionMs(state: PlayerUiState): Long =
        primaryEngine.currentPositionMs.takeIf { it > 0L && playerHoldsCurrentTrack(state) } ?: state.positionMs

    private fun playerHoldsCurrentTrack(state: PlayerUiState): Boolean =
        loadedPrimaryTrackId == state.currentTrack?.id && loadedPrimarySource == state.activeSource

    private fun PlayerUiState.isMainPlayer(): Boolean =
        activeSource == AudioSourceKind.MAIN && activeChannel == FfiAudioChannel.MAIN

    private suspend fun removeUploadsFromMainQueue(uploadIds: Set<String>) {
        val queue = repository.audioQueueSnapshot(AudioSourceKind.MAIN)
        val currentIndex = queue.currentIndex.toInt()
        val removed = queue.tracks.indices.filter { queue.tracks[it].toAppModel().isUploadIn(uploadIds) }
        // The current track goes last, so the only track that loads is the one that stays.
        val order = removed.filter { it != currentIndex }.asReversed() +
            if (currentIndex in removed) listOf(currentIndex - removed.count { it < currentIndex }) else emptyList()
        for (index in order) {
            val transition = repository.audioQueueRemove(AudioSourceKind.MAIN, index)
            applyUnifiedTransition(transition = transition, owned = true, refreshQueue = true)
        }
    }

    /** Commands come from the listener only; the player's own transitions do not pass here. */
    private fun reportToAnalytics(command: AudioCommand, current: PlayerUiState, positionMs: Long) {
        when (command) {
            AudioCommand.SkipNext -> {
                val hasNext = current.queueIndex < current.queue.lastIndex || current.repeatMode == RepeatMode.ALL
                if (current.isMainPlayer() && hasNext) listenTracker?.onSkipped(SkipDirection.NEXT, positionMs)
            }
            AudioCommand.SkipPrevious -> {
                if (current.isMainPlayer()) listenTracker?.onSkipped(SkipDirection.PREVIOUS, positionMs)
            }
            is AudioCommand.SetRate -> {
                if (current.isMainPlayer()) analyticsEvents?.rateChanged(current.playbackRate, command.rate)
            }
            is AudioCommand.SetAmbient -> {
                reportAmbient(current, command.sound, isEnabled = command.enabled && command.sound != null)
            }
            AudioCommand.StopAllAmbient -> reportAmbient(current, sound = null, isEnabled = false)
            else -> Unit
        }
    }

    private fun reportAmbient(current: PlayerUiState, sound: AmbientSound?, isEnabled: Boolean) {
        if (current.ambient.isEnabled == isEnabled) return
        analyticsEvents?.ambientToggled((sound ?: current.ambient.sound)?.id ?: "unknown", isEnabled)
    }

    private fun reportSeek(current: PlayerUiState, fromMs: Long, toMs: Long) {
        // Screens resume a recitation with a load and a seek; the listener did not move the slider.
        if (isPrimaryTrackLoading) return
        val track = current.currentTrack ?: return
        if (!current.isMainPlayer() || track.uploadId != null) return
        track.surah?.let { analyticsEvents?.playbackSeeked(it, fromMs, toMs) }
    }

    private suspend fun startMushafPlayback(request: FfiMushafPlaybackRequest) {
        // What is playing stops at once: the new surah's timings can take a while to arrive.
        if (primaryEngine.wantsToPlay) primaryEngine.pause()
        lastMushafRequest = request
        _uiState.update { it.copy(mushafPlaybackError = null) }
        val transition = repository.mushafPlayerStart(request)
        applyUnifiedTransition(transition = transition, owned = true)
    }

    // ── Primary Engine & Word Callbacks -> Rust UnifiedAudioState ────────────

    private suspend fun handleTrackReady(durationMs: Long) {
        isPrimaryTrackLoading = false
        val current = _uiState.value
        val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
        val transition = repository.audioUnifiedOnTrackReady(activeSource, durationMs.coerceAtLeast(0L))
        applyUnifiedTransition(transition = transition, owned = true)
        persistListeningPositionIfEligible(force = true, overrideDurationMs = durationMs)
    }

    private suspend fun handleBufferingChanged(buffering: Boolean) {
        val current = _uiState.value
        val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
        val transition = repository.audioUnifiedOnBuffering(activeSource, buffering)
        applyUnifiedTransition(transition = transition, owned = true)
    }

    private suspend fun handleExternalPause() {
        val current = _uiState.value
        val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
        if (ExoPlayerPrimaryEngine.isWithinEndGuard(primaryEngine.currentPositionMs, primaryEngine.durationMs)) {
            return
        }
        val transition = repository.audioUnifiedOnExternalPause(activeSource)
        applyUnifiedTransition(transition = transition, owned = true)
        persistListeningPositionIfEligible(force = true)
    }

    private suspend fun handleLegacyPlaybackStateChanged(status: PlaybackStatus, durationMs: Long) {
        val current = _uiState.value
        val activeSource = current.activeSource ?: channelToSource(current.activeChannel) ?: return
        when (status) {
            PlaybackStatus.PLAYING -> {
                if (current.status == PlaybackStatus.LOADING) {
                    handleTrackReady(durationMs)
                } else if (current.status == PlaybackStatus.BUFFERING) {
                    handleBufferingChanged(false)
                }
            }
            PlaybackStatus.BUFFERING -> {
                if (current.status == PlaybackStatus.PLAYING && primaryEngine.wantsToPlay) {
                    handleBufferingChanged(true)
                }
            }
            PlaybackStatus.PAUSED -> {
                if (current.status == PlaybackStatus.PLAYING &&
                    !ExoPlayerPrimaryEngine.isWithinEndGuard(primaryEngine.currentPositionMs, durationMs)
                ) {
                    handleExternalPause()
                }
            }
            else -> Unit
        }
        // Keep observed duration updated even if status didn't transition.
        if (durationMs > 0L && durationMs != _uiState.value.durationMs && _uiState.value.activeSource == activeSource) {
            _uiState.update { state ->
                val updatedMini = state.miniPlayer.copy(durationMs = durationMs)
                _miniPlayerState.value = updatedMini
                state.copy(durationMs = durationMs, miniPlayer = updatedMini)
            }
        }
    }

    private suspend fun handleTrackEnded() {
        val current = _uiState.value
        persistListeningPositionIfEligible(force = true)
        if (current.isMainPlayer()) listenTracker?.onTrackEnded(current.durationMs)

        val transition = when {
            current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true -> {
                repository.mushafPlayerOnSurahEnded()
            }
            current.activeSource != null -> {
                repository.audioUnifiedOnTrackEnded(current.activeSource)
            }
            else -> return
        }

        applyUnifiedTransition(
            transition = transition,
            owned = true,
            fromTrackEnded = true,
            refreshQueue = true,
        )
    }

    private suspend fun handlePlaybackError(message: String) {
        val current = _uiState.value
        stopPositionSync()

        val transition = when {
            current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true -> {
                repository.mushafPlayerOnLoadFailed(message)
            }
            current.activeSource != null -> {
                repository.audioUnifiedOnLoadFailed(current.activeSource, message)
            }
            else -> {
                // Even if idle, surface debounced failure feedback without inventing audio state.
                _uiState.update { it.copy(errorMessage = message) }
                return
            }
        }

        applyUnifiedTransition(
            transition = transition,
            owned = true,
            refreshQueue = true,
        )
        if (current.isMushafSession()) showMushafPlaybackError(MushafPlaybackError.AUDIO_LOAD_FAILED)
    }

    private fun showMushafPlaybackError(error: MushafPlaybackError) {
        _uiState.update { it.copy(mushafPlaybackError = error) }
    }

    private fun showTrackingUnavailable(surah: Int?) {
        val notice = AudioNotice(
            kind = FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH,
            preset = FfiAudioNoticePreset.ERROR,
            title = "",
            surah = surah,
            dedupeKey = "tracking-unavailable|$surah",
            emittedAtMs = clockMs(),
        )
        _uiState.update { it.copy(activeNotice = playerText.notice(notice)) }
    }

    private suspend fun handleWordEnded() {
        val transition = repository.audioOnWordEnded()
        applyUnifiedTransition(transition = transition, owned = true)
    }

    private suspend fun handleWordFailed() {
        val failed = _uiState.value.wordClip ?: return
        handleWordEnded()
        _uiState.update { it.copy(wordClip = failed.copy(status = WordClipStatus.FAILED)) }
    }

    /** Rust knows only that a clip was asked for; [wordBackend] says when it plays or fails. */
    private fun shownWordClip(transition: FfiUnifiedAudioTransition, previous: WordClip?): WordClip? {
        val word = transition.wordState ?: return previous?.takeIf { it.status == WordClipStatus.FAILED }
        val verseKey = word.verseKey.toAppModel()
        val position = word.position.toInt()
        val isNewPlay = transition.effects.any { it is FfiUnifiedAudioEffect.PlayWord }
        return previous?.takeIf { !isNewPlay && it.verseKey == verseKey && it.position == position }
            ?: WordClip(verseKey, position, WordClipStatus.LOADING)
    }

    // ── AudioFocusCoordinator Event Ordering ─────────────────────────────────

    private suspend fun handleAudioFocusEvent(event: AudioFocusEvent) {
        val current = _uiState.value
        when (event) {
            AudioFocusEvent.BecomingNoisy -> {
                handleBecomingNoisyLocked()
            }

            AudioFocusEvent.FocusLostTransientCanDuck -> {
                isTransientlyDucked = true
                primaryEngine.setVolume(DUCKED_PRIMARY_VOLUME)
                ambientMixer.setFocusDucked(true)
            }

            AudioFocusEvent.FocusLostTransient -> {
                isTransientlyDucked = false
                primaryEngine.setVolume(1.0f)
                ambientMixer.setFocusDucked(false)

                when (current.activeChannel) {
                    FfiAudioChannel.MUSHAF, FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> {
                        if (pausePrimaryForFocusLoss(current)) {
                            resumeChannelAfterTransientLoss = current.activeChannel
                        }
                    }
                    FfiAudioChannel.WORD -> {
                        val transition = repository.audioStopWord()
                        applyUnifiedTransition(transition = transition, owned = true)
                    }
                    FfiAudioChannel.MIC_ACTIVE, FfiAudioChannel.IDLE -> Unit
                }

                // Pause any standalone audible ambient (pauseWithMain == false or primary idle)
                // during transient focus loss and remember it for FocusGained restoration.
                val ambientSnapshot = ambientMixer.state.value
                val ambientSound = ambientSnapshot.sound
                if (ambientSnapshot.isAudible && ambientSound != null) {
                    resumeAmbientAfterTransientLoss = ambientSound to ambientSnapshot.volume
                    ambientMixer.pause()
                    val ambientTransition = repository.audioStopAllAmbient()
                    applyUnifiedTransition(
                        transition = ambientTransition,
                        owned = true,
                        preserveAmbientSelectedSound = true,
                    )
                }
            }

            AudioFocusEvent.FocusLost -> {
                resumeChannelAfterTransientLoss = null
                resumeAmbientAfterTransientLoss = null
                isTransientlyDucked = false
                primaryEngine.setVolume(1.0f)
                ambientMixer.setFocusDucked(false)

                when (current.activeChannel) {
                    FfiAudioChannel.MUSHAF, FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> {
                        pausePrimaryForFocusLoss(current)
                    }
                    FfiAudioChannel.WORD -> {
                        val transition = repository.audioStopWord()
                        applyUnifiedTransition(transition = transition, owned = true)
                    }
                    FfiAudioChannel.MIC_ACTIVE, FfiAudioChannel.IDLE -> Unit
                }

                // Stop standalone audible ambient on permanent AUDIOFOCUS_LOSS (preserving user's
                // chosen sound) so ambient never plays over another app or triggers focus re-acquire.
                val ambientSnapshot = ambientMixer.state.value
                if (ambientSnapshot.isAudible) {
                    val selectedSound = ambientSnapshot.sound
                    ambientMixer.pause()
                    val ambientTransition = repository.audioStopAllAmbient()
                    applyUnifiedTransition(
                        transition = ambientTransition,
                        owned = true,
                        preserveAmbientSelectedSound = selectedSound != null,
                    )
                }
            }

            AudioFocusEvent.FocusGained -> {
                // Strict resume ordering:
                // 1. Restore full gain on primary & ambient FIRST.
                isTransientlyDucked = false
                primaryEngine.setVolume(1.0f)
                ambientMixer.setFocusDucked(false)

                // 2. Resume the transiently paused channel via Rust ONLY if still paused and not mic-active.
                val channelToResume = resumeChannelAfterTransientLoss
                val ambientToResume = resumeAmbientAfterTransientLoss
                resumeChannelAfterTransientLoss = null
                resumeAmbientAfterTransientLoss = null
                if (current.micActive) {
                    return
                }
                if (channelToResume != null && current.activeChannel == channelToResume) {
                    when (channelToResume) {
                        FfiAudioChannel.MUSHAF, FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> {
                            if (current.isMushafSession()) {
                                if (current.mushafState?.paused == true) {
                                    val transition = repository.mushafPlayerResume()
                                    applyUnifiedTransition(transition = transition, owned = true)
                                }
                            } else if (current.status == PlaybackStatus.PAUSED) {
                                val transition = repository.audioUnifiedDispatch(AudioCommand.Play)
                                applyUnifiedTransition(transition = transition, owned = true)
                            }
                        }
                        else -> Unit
                    }
                }
                if (ambientToResume != null) {
                    val (sound, volume) = ambientToResume
                    val ambientTransition = repository.audioUnifiedDispatch(
                        AudioCommand.SetAmbient(sound = sound, enabled = true, volume = volume),
                    )
                    applyUnifiedTransition(transition = ambientTransition, owned = true)
                }
            }
        }
    }

    /** The Mushaf channel also plays plain queues, which have no verse-by-verse session. */
    private fun PlayerUiState.isMushafSession(): Boolean =
        activeChannel == FfiAudioChannel.MUSHAF && mushafState?.active == true

    /** The verse session, unless the main player or an adhkar took over: it stays open behind them. */
    private fun PlayerUiState.mushafInFront(): FfiMushafPlaybackSnapshot? = mushafState?.takeIf {
        activeChannel != FfiAudioChannel.MAIN && activeChannel != FfiAudioChannel.ADHKAR
    }

    private fun PlayerUiState.recitedSurah(): Int? =
        mushafInFront()?.currentSurah?.toInt() ?: currentTrack?.surah

    private fun PlayerUiState.recitedRewayatId(): String? =
        mushafInFront()?.rewayatId ?: currentTrack?.rewayahId ?: currentTrack?.reciterId

    /** Pauses the primary player if it runs; `true` when it did. */
    private suspend fun pausePrimaryForFocusLoss(current: PlayerUiState): Boolean {
        val transition = if (current.isMushafSession()) {
            if (current.mushafState?.paused == true) return false
            repository.mushafPlayerPause()
        } else {
            if (!current.isActivelyPlaying && !current.isLoadingTrack) return false
            repository.audioUnifiedDispatch(AudioCommand.Pause)
        }
        applyUnifiedTransition(transition = transition, owned = true)
        return true
    }

    // ── Pure Authoritative Rust Effect Executor ──────────────────────────────

    private suspend fun applyUnifiedTransition(
        transition: FfiUnifiedAudioTransition,
        owned: Boolean,
        fromTrackEnded: Boolean = false,
        refreshQueue: Boolean = false,
        preserveAmbientSelectedSound: Boolean = false,
    ) {
        // 1. Monotonic transitionSeq deduplication (suppresses stale/echo transitions).
        //    Direct owned Rust tick transitions (e.g., `audio_repeat_studio_tick` -> Rust
        //    `sync_position_ms_at` -> `build_snapshot(effects, ...)`) emit non-empty effects
        //    without incrementing `transitionSeq` and do not broadcast an async event echo;
        //    execute non-empty owned tick effect batches while still deduplicating observer echoes.
        val seq = transition.transitionSeq
        if (seq > 0UL) {
            val isOwnedSameSeqEffectBatch =
                owned && transition.effects.isNotEmpty() && seq == lastExecutedTransitionSeq
            if (seq <= lastExecutedTransitionSeq && !isOwnedSameSeqEffectBatch) {
                return
            }
            if (seq > lastExecutedTransitionSeq) {
                lastExecutedTransitionSeq = seq
            }
        }

        // 2. Synchronously apply OS audio focus & advance AudioFocusCoordinator seq watermark
        //    BEFORE executing effects so async Rust observer echoes are deduplicated cleanly.
        if (owned) {
            isApplyingOwnTransition = true
            try {
                audioFocusCoordinator.applyOwnedTransition(transition)
            } finally {
                isApplyingOwnTransition = false
            }
        }

        val previous = _uiState.value
        val playback = transition.playbackState.toAppModel()
        val capabilities = transition.capabilities.toAppModel()
        val adhkarControls = transition.adhkarTrackControls?.let(AdhkarTrackControls::fromFfi)
        val rawLockScreen = transition.lockScreen?.toAppModel()
        // The track that the lock screen describes, with the names it was queued with.
        val describedTrack = playback.currentTrack
            ?: transition.mushafState
                .takeIf { it.active && transition.activeChannel == FfiAudioChannel.MUSHAF }
                ?.let { buildMushafSyntheticTrack(it, rawLockScreen) }
        playerText.loadReciters(listOfNotNull(describedTrack))
        val lockScreenMeta = rawLockScreen?.let {
            presentLockScreen(it, describedTrack, transition.adhkarSession)
        }

        val resolvedSource = playback.activeSource ?: channelToSource(transition.activeChannel)

        // Pre-scan batch for #503 paused cross-surah cue invariant — strictly scoped to Mushaf!
        // Never treat Coordinator(Pause(MAIN/ADHKAR)) from a Main/Adhkar -> Mushaf handover as a
        // Mushaf pause (R1-BLOCKER-1).
        val keepPausedInBatch = transition.mushafState.paused ||
            transition.effects.any { fx ->
                (fx is FfiUnifiedAudioEffect.MushafPlayer && fx.effect is FfiMushafPlayerEffect.PausePlayer) ||
                    (fx is FfiUnifiedAudioEffect.PauseChannel && fx.channel == FfiAudioChannel.MUSHAF) ||
                    (fx is FfiUnifiedAudioEffect.Coordinator &&
                        fx.effect is FfiAudioEffect.Pause &&
                        fx.effect.source.toAppModel() == AudioSourceKind.MUSHAF)
            }

        val isFocusDelayed = audioFocusCoordinator.isFocusDelayed.value
        val holdPlaybackForFocus = isPlaybackBlockedByFocus()

        var pausedPrimaryInBatch = false
        var loadedOrResumedPrimaryInBatch = false
        var soughtInBatch = false
        var sawLockScreenUpdateInBatch = false
        var emittedMushafError: String? = null
        var loadedCoordinatorTrack: AudioTrack? = null
        var deferredFocusPauseChannel: FfiAudioChannel? = null
        var deferredFocusAmbientStart: Pair<AmbientSound, Float>? = null
        var deferredFocusWordStop = false

        // 3. Execute EVERY FfiUnifiedAudioEffect imperatively against Android backends.
        for (effect in transition.effects) {
            when (effect) {
                is FfiUnifiedAudioEffect.ConfigureAudioSession -> {
                    // Already applied synchronously by audioFocusCoordinator above.
                }

                is FfiUnifiedAudioEffect.StopRecitation -> {
                    // Consumed by dormant A3 HifzRecitationController via AudioFocusCoordinator listener.
                }

                is FfiUnifiedAudioEffect.PauseChannel -> {
                    when (effect.channel) {
                        FfiAudioChannel.WORD -> wordBackend.stop()
                        FfiAudioChannel.MAIN,
                        FfiAudioChannel.MUSHAF,
                        FfiAudioChannel.ADHKAR,
                        -> {
                            if (pendingPreBindPrimaryState?.channel == effect.channel) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(autoPlay = false)
                            }
                            // Single shared ExoPlayer ownership guard: pause only if the target
                            // channel owns (or previously owned) the shared player and no incoming
                            // channel has already taken over in this handover batch.
                            val pauseChannelOwnsSharedPlayer =
                                effect.channel == transition.activeChannel ||
                                    transition.activeChannel == FfiAudioChannel.IDLE ||
                                    transition.activeChannel == FfiAudioChannel.WORD ||
                                    transition.activeChannel == FfiAudioChannel.MIC_ACTIVE ||
                                    (effect.channel == previous.activeChannel && !loadedOrResumedPrimaryInBatch)
                            if (!pausedPrimaryInBatch && pauseChannelOwnsSharedPlayer) {
                                primaryEngine.pause()
                                pausedPrimaryInBatch = true
                            }
                        }
                        FfiAudioChannel.MIC_ACTIVE,
                        FfiAudioChannel.IDLE,
                        -> Unit
                    }
                }

                is FfiUnifiedAudioEffect.Coordinator -> {
                    when (val ce = effect.effect) {
                        is FfiAudioEffect.LoadAndPlay -> {
                            val effectSource = ce.source.toAppModel()
                            if (resolvedSource == null || effectSource == resolvedSource) {
                                val appTrack = ce.track.toAppModel()
                                val playable = trackForLoad(appTrack)
                                val effectiveAutoPlay = !holdPlaybackForFocus
                                loadedCoordinatorTrack = appTrack
                                loadedPrimaryTrackId = appTrack.id
                                loadedPrimarySource = effectSource
                                if (effectiveAutoPlay) {
                                    loadedOrResumedPrimaryInBatch = true
                                } else {
                                    deferredFocusPauseChannel = transition.activeChannel
                                }
                                recordPendingPreBindIfDetached(
                                    track = playable,
                                    source = effectSource,
                                    channel = transition.activeChannel,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    playbackRate = ce.playbackRate,
                                    autoPlay = effectiveAutoPlay,
                                )
                                loadOnPrimaryEngine(
                                    track = playable,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    autoPlay = effectiveAutoPlay,
                                    playbackRate = ce.playbackRate,
                                )
                                primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                                recordListeningHistoryForTrack(
                                    track = appTrack,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    incrementPlays = effectiveAutoPlay,
                                )
                                loadTimestampsForTrack(appTrack)
                            }
                        }

                        is FfiAudioEffect.LoadPaused -> {
                            val effectSource = ce.source.toAppModel()
                            // Single shared ExoPlayer channel ownership guard (R1-BLOCKER-3):
                            // never overwrite/stop an actively playing foreground channel when a
                            // paused background cue arrives for a different channel.
                            if (resolvedSource == null || effectSource == resolvedSource) {
                                val appTrack = ce.track.toAppModel()
                                loadedCoordinatorTrack = appTrack
                                if (isRestoringSession) {
                                    restoredTrackAwaitsLoad = true
                                    continue
                                }
                                val playable = trackForLoad(appTrack)
                                loadedPrimaryTrackId = appTrack.id
                                loadedPrimarySource = effectSource
                                recordPendingPreBindIfDetached(
                                    track = playable,
                                    source = effectSource,
                                    channel = transition.activeChannel,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    playbackRate = ce.playbackRate,
                                    autoPlay = false,
                                )
                                loadOnPrimaryEngine(
                                    track = playable,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    autoPlay = false,
                                    playbackRate = ce.playbackRate,
                                )
                                recordListeningHistoryForTrack(
                                    track = appTrack,
                                    startPositionMs = ce.startPositionMs.toLong(),
                                    incrementPlays = false,
                                )
                                loadTimestampsForTrack(appTrack)
                            }
                        }

                        is FfiAudioEffect.Pause -> {
                            val effectSource = ce.source.toAppModel()
                            val ownsSharedPlayer = resolvedSource == null ||
                                effectSource == resolvedSource ||
                                (effectSource == previous.activeSource && !loadedOrResumedPrimaryInBatch)
                            if (ownsSharedPlayer) {
                                if (pendingPreBindPrimaryState?.source == effectSource) {
                                    pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(autoPlay = false)
                                }
                                if (!pausedPrimaryInBatch) {
                                    primaryEngine.pause()
                                    pausedPrimaryInBatch = true
                                }
                                persistListeningPositionIfEligible(force = true)
                            }
                        }

                        is FfiAudioEffect.Resume -> {
                            val effectSource = ce.source.toAppModel()
                            if (resolvedSource == null || effectSource == resolvedSource) {
                                val effectiveAutoPlay = !holdPlaybackForFocus
                                if (effectiveAutoPlay) {
                                    loadedOrResumedPrimaryInBatch = true
                                } else {
                                    deferredFocusPauseChannel = transition.activeChannel
                                }
                                val targetTrack = playback.currentTrack
                                if (targetTrack != null &&
                                    (loadedPrimaryTrackId != targetTrack.id ||
                                        loadedPrimarySource != effectSource ||
                                        primaryEngine === NoOpPrimaryPlaybackEngine)
                                ) {
                                    // Single shared ExoPlayer reload: another channel previously
                                    // owned or stopped ExoPlayer (e.g., after Mushaf handover,
                                    // deferred paused cue, or service detach), so reload this
                                    // channel's exact track at its saved Rust position and rate.
                                    val playable = trackForLoad(targetTrack)
                                    loadedCoordinatorTrack = targetTrack
                                    loadedPrimaryTrackId = targetTrack.id
                                    loadedPrimarySource = effectSource
                                    recordPendingPreBindIfDetached(
                                        track = playable,
                                        source = effectSource,
                                        channel = transition.activeChannel,
                                        startPositionMs = playback.positionMs,
                                        playbackRate = playback.playbackRate,
                                        autoPlay = effectiveAutoPlay,
                                    )
                                    loadOnPrimaryEngine(
                                        track = playable,
                                        startPositionMs = playback.positionMs,
                                        autoPlay = effectiveAutoPlay,
                                        playbackRate = playback.playbackRate,
                                    )
                                    primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                                    // The same listen goes on: its history entry keeps its place and play count.
                                    loadTimestampsForTrack(targetTrack)
                                } else if (effectiveAutoPlay) {
                                    primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                                    primaryEngine.resume()
                                }
                            }
                        }

                        is FfiAudioEffect.SeekToMs -> {
                            val effectSource = ce.source.toAppModel()
                            if (resolvedSource == null || effectSource == resolvedSource) {
                                soughtInBatch = true
                                if (pendingPreBindPrimaryState?.source == effectSource) {
                                    pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(
                                        startPositionMs = ce.positionMs.toLong().coerceAtLeast(0L),
                                    )
                                }
                                if (!restoredTrackAwaitsLoad) primaryEngine.seekTo(ce.positionMs.toLong())
                            }
                        }

                        is FfiAudioEffect.Stop -> {
                            val effectSource = ce.source.toAppModel()
                            // Channel-scoped Stop guard (R1-BLOCKER-3): never let a background
                            // channel Stop silence an active foreground channel, while still
                            // stopping a failing outgoing channel (e.g., Mushaf load failure
                            // restoring paused Main).
                            val ownsSharedPlayer = resolvedSource == null ||
                                effectSource == resolvedSource ||
                                (effectSource == previous.activeSource && !loadedOrResumedPrimaryInBatch)
                            if (ownsSharedPlayer) {
                                if (pendingPreBindPrimaryState?.source == effectSource) {
                                    pendingPreBindPrimaryState = null
                                }
                                stopPrimaryEngine()
                                loadedPrimaryTrackId = null
                                loadedPrimarySource = null
                                pausedPrimaryInBatch = true
                                persistListeningPositionIfEligible(force = true)
                            }
                        }

                        is FfiAudioEffect.SetPlaybackRate -> {
                            val effectSource = ce.source.toAppModel()
                            if (resolvedSource == null || effectSource == resolvedSource) {
                                if (pendingPreBindPrimaryState?.source == effectSource) {
                                    pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(playbackRate = ce.rate)
                                }
                                primaryEngine.setPlaybackRate(ce.rate)
                            }
                        }

                        is FfiAudioEffect.SetAmbientVolume -> {
                            ambientMixer.setVolume(ce.volume)
                        }

                        is FfiAudioEffect.UpdateLockScreen -> {
                            sawLockScreenUpdateInBatch = true
                            lockScreenSink.updateLockScreen(
                                metadata = presentLockScreen(
                                    metadata = ce.metadata.toAppModel(),
                                    track = describedTrack,
                                    adhkar = transition.adhkarSession,
                                ),
                                capabilities = ce.capabilities.toAppModel(),
                                channel = transition.activeChannel,
                                adhkarTrackControls = adhkarControls,
                                carMode = transition.carMode,
                            )
                        }

                        FfiAudioEffect.ClearLockScreen -> {
                            sawLockScreenUpdateInBatch = true
                            lockScreenSink.clearLockScreen()
                        }
                    }
                }

                is FfiUnifiedAudioEffect.MushafPlayer -> {
                    when (val me = effect.effect) {
                        is FfiMushafPlayerEffect.LoadSurahAudio -> {
                            val ownsPlayer = transition.activeChannel == FfiAudioChannel.MUSHAF
                            val surah = me.surah.toInt()
                            val ayah = me.ayah.toInt()
                            val wantsAutoPlay = me.autoPlay && !keepPausedInBatch
                            val effectiveAutoPlay = wantsAutoPlay && !holdPlaybackForFocus
                            val resolvedReciterId = me.reciterId?.takeIf { it.isNotBlank() }
                                ?: transition.mushafState.reciterId?.takeIf { it.isNotBlank() }
                            // A file downloaded before a recording was replaced (`?v=`) may hold the old one,
                            // which the verse timings do not fit, so those are streamed.
                            val localPath = if (resolvedReciterId != null && !BayaanAudioUrlResolver.hasCacheBustingQuery(me.url)) {
                                runSuspendCatching {
                                    repository.resolveLocalSurahPath(
                                        reciterId = resolvedReciterId,
                                        rewayatId = transition.mushafState.rewayatId,
                                        surahId = surah,
                                    )
                                }.getOrNull()
                            } else {
                                null
                            }
                            val mushafTrack = AudioTrack(
                                id = "mushaf:${transition.mushafState.rewayatId}:$surah",
                                source = AudioSourceKind.MUSHAF,
                                title = rawLockScreen?.title?.takeIf { ownsPlayer } ?: "Surah $surah",
                                subtitle = lastLoadedMushafRewayahLabel ?: "",
                                artist = me.reciterName,
                                url = me.url,
                                localPath = localPath,
                                artworkUrl = rawLockScreen?.artworkUrl?.takeIf { ownsPlayer },
                                surah = surah,
                                ayah = ayah,
                                reciterId = resolvedReciterId,
                                rewayahId = transition.mushafState.rewayatId,
                            )
                            lastLoadedMushafUrl = me.url
                            lastLoadedMushafSurah = surah
                            lastLoadedMushafRewayatId = transition.mushafState.rewayatId
                            lastLoadedMushafTrack = mushafTrack
                            // Another channel plays: resuming the Mushaf loads this track.
                            if (!ownsPlayer) continue
                            loadedPrimaryTrackId = mushafTrack.id
                            loadedPrimarySource = AudioSourceKind.MUSHAF
                            if (effectiveAutoPlay) {
                                loadedOrResumedPrimaryInBatch = true
                            } else if (wantsAutoPlay && holdPlaybackForFocus) {
                                deferredFocusPauseChannel = FfiAudioChannel.MUSHAF
                            }
                            recordPendingPreBindIfDetached(
                                track = mushafTrack,
                                source = AudioSourceKind.MUSHAF,
                                channel = FfiAudioChannel.MUSHAF,
                                startPositionMs = me.seekMs.toLong(),
                                playbackRate = me.rate,
                                autoPlay = effectiveAutoPlay,
                            )
                            loadOnPrimaryEngine(
                                track = mushafTrack,
                                startPositionMs = me.seekMs.toLong(),
                                autoPlay = effectiveAutoPlay,
                                playbackRate = me.rate,
                            )
                            primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                        }

                        is FfiMushafPlayerEffect.SeekToMs -> {
                            soughtInBatch = true
                            if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(
                                    startPositionMs = me.positionMs.toLong().coerceAtLeast(0L),
                                )
                            }
                            primaryEngine.seekTo(me.positionMs.toLong())
                        }

                        is FfiMushafPlayerEffect.SetRate -> {
                            if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                                pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(playbackRate = me.rate)
                            }
                            if (transition.activeChannel == FfiAudioChannel.MUSHAF) {
                                primaryEngine.setPlaybackRate(me.rate)
                            }
                        }

                        FfiMushafPlayerEffect.PausePlayer -> {
                            val ownsSharedPlayer = transition.activeChannel == FfiAudioChannel.MUSHAF ||
                                (previous.activeChannel == FfiAudioChannel.MUSHAF && !loadedOrResumedPrimaryInBatch)
                            if (ownsSharedPlayer) {
                                if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                                    pendingPreBindPrimaryState = pendingPreBindPrimaryState?.copy(autoPlay = false)
                                }
                                if (!pausedPrimaryInBatch) {
                                    primaryEngine.pause()
                                    pausedPrimaryInBatch = true
                                }
                            }
                        }

                        FfiMushafPlayerEffect.ResumePlayer -> {
                            // Still loading: the player holds something older, and the surah starts
                            // by itself once its timings arrive.
                            if (!transition.mushafState.hasTimestamps) continue
                            val effectiveAutoPlay = !holdPlaybackForFocus
                            if (effectiveAutoPlay) {
                                loadedOrResumedPrimaryInBatch = true
                            } else {
                                deferredFocusPauseChannel = FfiAudioChannel.MUSHAF
                            }
                            val expectedTrack = lastLoadedMushafTrack
                            if (expectedTrack != null &&
                                (loadedPrimarySource != AudioSourceKind.MUSHAF ||
                                    loadedPrimaryTrackId != expectedTrack.id ||
                                    primaryEngine === NoOpPrimaryPlaybackEngine)
                            ) {
                                loadedPrimaryTrackId = expectedTrack.id
                                loadedPrimarySource = AudioSourceKind.MUSHAF
                                recordPendingPreBindIfDetached(
                                    track = expectedTrack,
                                    source = AudioSourceKind.MUSHAF,
                                    channel = FfiAudioChannel.MUSHAF,
                                    startPositionMs = transition.mushafState.positionMs.toLong(),
                                    playbackRate = transition.mushafState.rate,
                                    autoPlay = effectiveAutoPlay,
                                )
                                loadOnPrimaryEngine(
                                    track = expectedTrack,
                                    startPositionMs = transition.mushafState.positionMs.toLong(),
                                    autoPlay = effectiveAutoPlay,
                                    playbackRate = transition.mushafState.rate,
                                )
                                primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                            } else if (effectiveAutoPlay) {
                                primaryEngine.setVolume(if (isTransientlyDucked) DUCKED_PRIMARY_VOLUME else 1.0f)
                                primaryEngine.resume()
                            }
                        }

                        FfiMushafPlayerEffect.StopPlayer -> {
                            val ownsSharedPlayer = transition.activeChannel == FfiAudioChannel.MUSHAF ||
                                transition.activeChannel == FfiAudioChannel.IDLE ||
                                (previous.activeChannel == FfiAudioChannel.MUSHAF && !loadedOrResumedPrimaryInBatch)
                            if (ownsSharedPlayer) {
                                if (pendingPreBindPrimaryState?.source == AudioSourceKind.MUSHAF) {
                                    pendingPreBindPrimaryState = null
                                }
                                stopPrimaryEngine()
                                loadedPrimaryTrackId = null
                                loadedPrimarySource = null
                                pausedPrimaryInBatch = true
                            }
                        }

                        is FfiMushafPlayerEffect.FetchTimestamps -> {
                            mushafTimestampsFetchJob?.cancel()
                            mushafTimestampsFetchJob = scope.launch {
                                fetchAndProvideMushafTimestamps(
                                    rewayatId = me.rewayatId,
                                    surah = me.surah.toInt(),
                                    cdnUrl = me.cdnUrl,
                                )
                            }
                        }

                        is FfiMushafPlayerEffect.FetchTimingVoteSamples -> {
                            scope.launch {
                                fetchTimingVoteSamplesWithBackgroundCompletion(
                                    rewayatId = me.rewayatId,
                                    reciterRewayahName = lastLoadedMushafReciterRewayahName,
                                    sampleSurahs = me.surahs.map { it.toInt() },
                                    cdnUrls = me.cdnUrls,
                                    forMushaf = true,
                                )
                            }
                        }

                        is FfiMushafPlayerEffect.EmitError -> {
                            emittedMushafError = me.message
                        }

                        is FfiMushafPlayerEffect.EmitState,
                        is FfiMushafPlayerEffect.EmitAyah,
                        is FfiMushafPlayerEffect.EmitBasmalaIntro,
                        -> Unit
                    }
                }

                is FfiUnifiedAudioEffect.PlayWord -> {
                    if (holdPlaybackForFocus) {
                        deferredFocusWordStop = true
                    } else {
                        val resolvedWordUrl = urlResolver.resolveRawUrl(effect.url)
                        wordPlayCount += 1L
                        wordBackend.play(resolvedWordUrl)
                    }
                }

                FfiUnifiedAudioEffect.StopWord -> {
                    wordBackend.stop()
                }

                is FfiUnifiedAudioEffect.SetAmbientTrack -> {
                    if (holdPlaybackForFocus && effect.enabled) {
                        deferredFocusAmbientStart = AmbientSound.fromFfi(effect.soundId) to
                            effect.volume.coerceIn(0f, 1f)
                    }
                }

                FfiUnifiedAudioEffect.PauseAllAmbient,
                FfiUnifiedAudioEffect.StopAllAmbient,
                -> {
                    // Handled atomically in step 5 via ambientMixer.applyUnifiedTransition(transition).
                }
            }
        }

        // 4. Sync lock-screen channel / Adhkar Play-All vs single-dhikr / carMode context in place
        //    whenever Rust updated channel/controls without emitting an explicit UpdateLockScreen.
        if (!sawLockScreenUpdateInBatch) {
            if (lockScreenMeta != null) {
                val metadataOrCapsChanged = lockScreenMeta != previous.lockScreen ||
                    capabilities != previous.capabilities
                if (metadataOrCapsChanged) {
                    lockScreenSink.updateLockScreen(
                        metadata = lockScreenMeta,
                        capabilities = capabilities,
                        channel = transition.activeChannel,
                        adhkarTrackControls = adhkarControls,
                        carMode = transition.carMode,
                    )
                } else {
                    lockScreenSink.updateLockScreenContext(
                        channel = transition.activeChannel,
                        adhkarTrackControls = adhkarControls,
                        carMode = transition.carMode,
                    )
                }
            } else if (transition.activeChannel == FfiAudioChannel.IDLE && previous.lockScreen != null) {
                lockScreenSink.clearLockScreen()
            }
        }

        // 5. Execute ambient transitions + pauseWithMain synchronization.
        val sawExplicitAmbientEffect = ambientMixer.applyUnifiedTransition(
            transition = transition,
            preserveSelectedSoundOnStop = preserveAmbientSelectedSound,
            holdHardwareForFocus = holdPlaybackForFocus,
        )
        val effectiveStatus = playback.status
        // The ambient sound belongs to the Quran: a dhikr is heard alone, and the sound returns after it.
        val isQuranChannel = transition.activeChannel != FfiAudioChannel.ADHKAR
        val isPrimaryActivelyPlaying = !holdPlaybackForFocus && (
            effectiveStatus == PlaybackStatus.PLAYING ||
                effectiveStatus == PlaybackStatus.BUFFERING ||
                effectiveStatus == PlaybackStatus.LOADING ||
                (transition.activeChannel == FfiAudioChannel.MUSHAF &&
                    transition.mushafState.active &&
                    !transition.mushafState.paused)
            )
        val primaryDidEnd = effectiveStatus == PlaybackStatus.ENDED
        if (!sawExplicitAmbientEffect) {
            ambientMixer.syncWithPrimaryPlayback(
                isPrimaryPlaying = isPrimaryActivelyPlaying && isQuranChannel,
                primaryDidEnd = primaryDidEnd && isQuranChannel,
            )
        }

        // 6. Queue-end pause-before-seek invariant: when track ended naturally and Rust stopped
        //    at queue end (ENDED with no LoadAndPlay/Resume/SeekToMs), pause BEFORE seeking to 0 ms
        //    so ExoPlayer never restarts the ended track and never overwrites ENDED with PAUSED.
        if (fromTrackEnded &&
            effectiveStatus == PlaybackStatus.ENDED &&
            !loadedOrResumedPrimaryInBatch &&
            !soughtInBatch
        ) {
            primaryEngine.pauseAndResetToStart()
        }

        // 7. Refresh Rust queue snapshot when queue-mutating transitions or source switches occur.
        val shouldSyncQueue = refreshQueue ||
            resolvedSource != previous.activeSource ||
            (resolvedSource != null && playback.queueLen != previous.queue.size)
        val isMushafSession = transition.activeChannel == FfiAudioChannel.MUSHAF && transition.mushafState.active
        val hasNoQueue = resolvedSource == null || isMushafSession
        val updatedQueue = if (shouldSyncQueue && resolvedSource != null && !isMushafSession) {
            runSuspendCatching {
                repository.audioQueueSnapshot(resolvedSource)
            }.getOrNull()
        } else {
            null
        }
        val newQueue: List<AudioTrack>? = when {
            hasNoQueue -> emptyList()
            updatedQueue != null -> updatedQueue.tracks.map { it.toAppModel() }
            else -> null
        }
        if (newQueue != null) {
            queueAsQueued = newQueue
            playerText.loadReciters(newQueue)
        }
        val queueTracks = newQueue?.map(playerText::localize) ?: previous.queue
        val isShuffled = !hasNoQueue && (updatedQueue?.shuffled ?: previous.isShuffled)

        // 8. Synthesize AudioTrack when Mushaf owns playback (Rust playbackState.currentTrack is null for Mushaf).
        val effectiveTrack: AudioTrack? = when {
            playback.currentTrack != null -> playback.currentTrack
            loadedCoordinatorTrack != null -> loadedCoordinatorTrack
            transition.activeChannel == FfiAudioChannel.MUSHAF && transition.mushafState.active -> {
                buildMushafSyntheticTrack(transition.mushafState, rawLockScreen)
            }
            else -> null
        }
        val shownTrack = effectiveTrack?.let(playerText::localize)
        trackAsQueued = effectiveTrack
        lockScreenAsQueued = rawLockScreen

        val trackOrChannelChanged = effectiveTrack?.id != previous.currentTrack?.id ||
            transition.activeChannel != previous.activeChannel

        if (trackOrChannelChanged) {
            currentSurahMapping = null
            activeReciterRewayahName = null
            clearPendingSeekWindow()
        }

        // 9. Resolve duration, position, verse key, numbering mode, and notices.
        val effectiveDuration = playback.durationMs.takeIf { it > 0L }
            ?: effectiveTrack?.durationMs?.takeIf { it > 0L }
            ?: primaryEngine.durationMs.takeIf { it > 0L }
            ?: if (trackOrChannelChanged) 0L else previous.durationMs

        val effectivePosition = when {
            resolvedSource == null || transition.activeChannel == FfiAudioChannel.IDLE -> 0L
            effectiveStatus == PlaybackStatus.ENDED && fromTrackEnded -> 0L
            soughtInBatch -> playback.positionMs
            trackOrChannelChanged -> playback.positionMs
            else -> playback.positionMs.takeIf { it > 0L }
                ?: primaryEngine.currentPositionMs.takeIf { it > 0L }
                ?: previous.positionMs
        }

        val mushafSnapshot = transition.mushafState.takeIf { it.active }
        val resolvedVerseKey = resolveVerseKey(
            channel = transition.activeChannel,
            mushafState = mushafSnapshot,
            track = effectiveTrack,
            trackOrChannelChanged = trackOrChannelChanged,
            previous = previous.activeVerseKey,
        )

        val resolvedBasmalaIntro = when {
            transition.activeChannel == FfiAudioChannel.MUSHAF && mushafSnapshot != null -> {
                mushafSnapshot.inBasmalaIntro
            }
            trackOrChannelChanged -> false
            else -> previous.isInBasmalaIntro
        }

        val resolvedNumberingMode = when {
            transition.activeChannel == FfiAudioChannel.MUSHAF && mushafSnapshot != null -> {
                mushafSnapshot.numberingMode
            }
            trackOrChannelChanged -> FfiTimingNumberingMode.HAFS
            else -> previous.timingNumberingMode
        }

        val resolvedFollowAlongAvailable = when {
            transition.activeChannel == FfiAudioChannel.MUSHAF && mushafSnapshot != null -> {
                mushafSnapshot.hasTimestamps && mushafSnapshot.numberingMode != FfiTimingNumberingMode.DISABLED
            }
            trackOrChannelChanged -> false
            else -> previous.isFollowAlongAvailable
        }

        // Process Rust notices with exact 4,000 ms PlaybackFailureNotice debounce.
        val nowMs = clockMs()
        var nextActiveNotice = previous.activeNotice
        var nextFailureNotice = previous.playbackFailureNotice
        var nextFailureCount = previous.playbackFailureCount
        val hasPlaybackFailure = transition.notices.any { it.kind == FfiAudioNoticeKind.PLAYBACK_FAILURE }
        if (hasPlaybackFailure || emittedMushafError != null) dismissedErrorMessage = null
        // A restore is not something the user started, so it stays silent.
        val notices = if (isRestoringSession) emptyList() else transition.notices
        for (ffiNotice in notices) {
            if (ffiNotice.kind == FfiAudioNoticeKind.PLAYBACK_FAILURE) {
                if (nowMs - lastPlaybackFailureNoticeMs >= PLAYBACK_FAILURE_DEBOUNCE_MS) {
                    lastPlaybackFailureNoticeMs = nowMs
                    nextFailureNotice = playerText.notice(AudioNotice.fromFfi(ffiNotice, emittedAtMs = nowMs))
                    nextFailureCount += 1
                }
            } else {
                nextActiveNotice = playerText.notice(
                    notice = AudioNotice.fromFfi(ffiNotice, emittedAtMs = nowMs),
                    fromBeginning = transition.mushafState.ignoredStartVerseKey != null,
                )
            }
        }

        // Map Rust SleepTimerState cleanly (zero Kotlin countdown logic).
        val nextSleepTimer = mapSleepTimerState(
            ffi = transition.sleepTimer,
            selectedOptionKey = runSuspendCatching { repository.audioSelectedSleepTimerOption() }.getOrNull(),
        )

        // Sync Repeat Studio snapshot whenever active or recently stopped.
        val nextRepeatStudio = if (previous.repeatStudio.isActive || playback.repeatMode == RepeatMode.AYAH_RANGE) {
            runSuspendCatching { RepeatStudioUiState.fromFfi(repository.audioRepeatStudioSnapshot()) }
                .getOrDefault(previous.repeatStudio)
        } else {
            previous.repeatStudio
        }

        val nextMini = buildMiniPlayerState(
            source = resolvedSource,
            status = effectiveStatus,
            track = shownTrack,
            lockScreen = lockScreenMeta,
            positionMs = effectivePosition,
            durationMs = effectiveDuration,
            capabilities = capabilities,
            activeVerseKey = resolvedVerseKey,
        )

        val recitedRewayah = effectiveTrack
            ?.takeIf { transition.activeChannel == FfiAudioChannel.MAIN }
            ?.let { previous.recitedRewayah.takeUnless { trackOrChannelChanged } ?: streamRewayah(it) }

        // Read again: the ambient sound, word timings and notices can change during the reads above.
        val latest = _uiState.value
        val nextUiState = latest.copy(
            activeSource = resolvedSource,
            status = effectiveStatus,
            currentTrack = shownTrack,
            queue = queueTracks,
            queueIndex = playback.queueIndex,
            positionMs = effectivePosition,
            durationMs = effectiveDuration,
            playbackRate = playback.playbackRate,
            repeatMode = playback.repeatMode,
            capabilities = capabilities,
            lockScreen = lockScreenMeta,
            activeVerseKey = resolvedVerseKey,
            activeWordPosition = if (trackOrChannelChanged) null else latest.activeWordPosition,
            ambient = ambientMixer.state.value,
            sleepTimer = nextSleepTimer,
            miniPlayer = nextMini,
            errorMessage = (playback.errorMessage ?: emittedMushafError).takeIf { it != dismissedErrorMessage },
            transitionSeq = seq.toLong().takeIf { it > 0L } ?: previous.transitionSeq,
            activeChannel = transition.activeChannel,
            isShuffled = isShuffled,
            isInBasmalaIntro = resolvedBasmalaIntro,
            isFollowAlongAvailable = resolvedFollowAlongAvailable,
            timingNumberingMode = resolvedNumberingMode,
            activeMappedAyah = if (trackOrChannelChanged) null else latest.activeMappedAyah,
            recitedAyah = if (trackOrChannelChanged) null else latest.recitedAyah,
            recitedRewayah = recitedRewayah,
            mushafState = mushafSnapshot,
            adhkarSession = transition.adhkarSession,
            adhkarTrackControls = adhkarControls,
            wordState = transition.wordState,
            wordClip = shownWordClip(transition, latest.wordClip),
            timingLoadStatus = shownTimingStatus(effectiveTrack, transition.activeChannel),
            repeatStudio = nextRepeatStudio,
            carMode = transition.carMode,
            micActive = transition.micActive,
            activeNotice = nextActiveNotice,
            playbackFailureNotice = nextFailureNotice,
            playbackFailureCount = nextFailureCount,
            mushafPlaybackError = when {
                emittedMushafError == null -> latest.mushafPlaybackError
                // Rust refuses repeats on a surah whose verses cannot be told apart.
                transition.mushafState.verseRepeatCount != 1u || transition.mushafState.rangeRepeatCount != 1u ->
                    MushafPlaybackError.VERSE_TIMING_UNAVAILABLE
                else -> MushafPlaybackError.AUDIO_LOAD_FAILED
            },
        )

        publishState(nextUiState)
        saveMainSession(nextUiState)
        loadRestoredTrackForCar()

        // 10. Manage 20 Hz position polling and 1 Hz Rust sleep-timer ticker lifecycle.
        val hasDeferredFocusPause = deferredFocusPauseChannel != null || deferredFocusWordStop
        if (!hasDeferredFocusPause && shouldPollPosition(effectiveStatus, transition.activeChannel)) {
            startPositionSync()
        } else {
            stopPositionSync()
        }

        if (transition.sleepTimer?.mode is FfiSleepTimerMode.Minutes) {
            startSleepTimerTicker()
        } else {
            stopSleepTimerTicker()
        }

        // 11. Delayed / denied OS audio focus enforcement (R2-MINOR-3):
        //     Hold ExoPlayer paused while synchronizing Rust to PAUSED (keeping the OS delayed
        //     AudioFocusRequest registered) and arm auto-resume on AUDIOFOCUS_GAIN ONLY when
        //     focus is delayed (never on hard denial).
        if (deferredFocusPauseChannel != null) {
            if (isFocusDelayed) {
                resumeChannelAfterTransientLoss = deferredFocusPauseChannel
            }
            val pauseTransition = when (deferredFocusPauseChannel) {
                FfiAudioChannel.MUSHAF -> if (transition.mushafState.active) {
                    repository.mushafPlayerPause()
                } else {
                    repository.audioUnifiedDispatch(AudioCommand.Pause)
                }
                FfiAudioChannel.MAIN, FfiAudioChannel.ADHKAR -> repository.audioUnifiedDispatch(AudioCommand.Pause)
                else -> null
            }
            if (pauseTransition != null) {
                applyUnifiedTransition(transition = pauseTransition, owned = true)
            }
        }

        if (deferredFocusWordStop) {
            val stopWordTransition = repository.audioStopWord()
            applyUnifiedTransition(transition = stopWordTransition, owned = true)
        }

        if (deferredFocusAmbientStart != null) {
            if (isFocusDelayed) {
                resumeAmbientAfterTransientLoss = deferredFocusAmbientStart
            } else {
                val stopAmbientTransition = repository.audioStopAllAmbient()
                applyUnifiedTransition(
                    transition = stopAmbientTransition,
                    owned = true,
                    preserveAmbientSelectedSound = true,
                )
            }
        }
    }

    // ── Offline-First Timestamps & Post-Timeout Background Vote Completion ───

    /**
     * [track] with the file or address to play it from now. Queues live long, and a surah can be
     * downloaded, or its download removed, after its queue was built (`trackUrl.ts`). A remote address
     * is never replaced by another one: that could be another recording.
     */
    private suspend fun trackForLoad(track: AudioTrack): AudioTrack =
        chooseFileOrAddress(track).also { lastLoadedQueueTrack = it }

    private suspend fun chooseFileOrAddress(track: AudioTrack): AudioTrack {
        val surah = track.surah ?: return track
        val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return track
        if (track.uploadId != null) return track
        if (track.source != AudioSourceKind.MAIN && track.source != AudioSourceKind.MUSHAF) return track
        val isRemote = BayaanAudioUrlResolver.isHttpUrl(track.url.trim())
        // Same rule as verse-by-verse playback: the timings fit only the replaced recording.
        val streamsOnly = track.source == AudioSourceKind.MUSHAF &&
            BayaanAudioUrlResolver.hasCacheBustingQuery(track.url)
        return runSuspendCatching {
            val localPath = if (streamsOnly) {
                null
            } else {
                repository.resolveLocalSurahPath(reciterId, track.rewayahId, surah)
            }
            when {
                localPath != null -> track.copy(localPath = localPath)
                isRemote -> track.copy(localPath = null)
                else -> {
                    val fresh = repository.buildSurahTrack(surah, reciterId, track.rewayahId)
                    val isSameRecording = track.rewayahId.isNullOrBlank() || fresh.rewayahId == track.rewayahId
                    if (isSameRecording && BayaanAudioUrlResolver.isHttpUrl(fresh.url)) {
                        track.copy(url = fresh.url, localPath = null)
                    } else {
                        track
                    }
                }
            }
        }.getOrDefault(track)
    }

    private fun loadTimestampsForTrack(track: AudioTrack) {
        if (track.source == AudioSourceKind.MAIN && track.surah != null) {
            val rewayatId = track.rewayahId ?: track.reciterId
            if (!rewayatId.isNullOrBlank()) {
                // Pass null reciterRewayahName so Rust TimingNumberingService resolves authoritatively
                // via ReciterCatalog + RewayahMemory without being poisoned by track.subtitle (R1-BLOCKER-2).
                scope.launch {
                    loadLiveTimestamps(
                        rewayatId = rewayatId,
                        surah = track.surah,
                        reciterRewayahName = null,
                        mushafRewayah = streamRewayah(track) ?: RewayahId.HAFS,
                        reciterId = track.reciterId,
                    )
                }
            }
        }
    }

    private suspend fun fetchAndProvideMushafTimestamps(
        rewayatId: String,
        surah: Int,
        cdnUrl: String,
    ) {
        val localStatus = repository.timestampsLocalSurahStatus(rewayatId, surah)
        val localRaw = if (localStatus.isCached) {
            repository.timestampsRawForSurah(rewayatId, surah)
        } else {
            emptyList()
        }
        if (localRaw.isNotEmpty() && localStatus.isFresh) {
            // Local timestamps_v5.db became fresh concurrently: still provide payload into
            // MushafPlaybackController so Rust transitions out of LOADING (R1-MAJOR-2).
            provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
            return
        }

        val fetcher = timestampsCdnFetcher
        if (fetcher == null) {
            if (localRaw.isNotEmpty()) {
                provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
                return
            }
            // Yield once so callers that inject applyCdnTimestampsJson synchronously can cancel
            // this fetch cleanly, then fail out of LOADING per #503 Invariant 5 (R1-MAJOR-2).
            yield()
            failMushafTimestampsLoadIfStillWaiting(
                rewayatId = rewayatId,
                surah = surah,
                reason = "Couldn't load the verse timings. Download service unavailable.",
            )
            return
        }

        val json = try {
            fetcher.fetchJson(cdnUrl)
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (err: Throwable) {
            if (localRaw.isNotEmpty()) {
                provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
                return
            }
            failMushafTimestampsLoadIfStillWaiting(
                rewayatId = rewayatId,
                surah = surah,
                reason = err.localizedMessage ?: "Couldn't load the verse timings.",
            )
            return
        }

        if (json.isNullOrBlank()) {
            if (localRaw.isNotEmpty()) {
                provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
                return
            }
            failMushafTimestampsLoadIfStillWaiting(
                rewayatId = rewayatId,
                surah = surah,
                reason = "Couldn't load the verse timings for surah $surah.",
            )
            return
        }

        try {
            ingestCdnTimestampsJson(
                rewayatId = rewayatId,
                surah = surah,
                json = json,
                reciterRewayahName = lastLoadedMushafReciterRewayahName,
                mushafRewayah = unitRewayah(),
                cancelPendingMushafFetch = false,
            )
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (err: Throwable) {
            if (localRaw.isNotEmpty()) {
                provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
                return
            }
            failMushafTimestampsLoadIfStillWaiting(
                rewayatId = rewayatId,
                surah = surah,
                reason = err.localizedMessage ?: "Couldn't parse the verse timings for surah $surah.",
            )
        }
    }

    private suspend fun provideLocalRawTimestampsToMushaf(
        rewayatId: String,
        surah: Int,
        raw: List<FfiRawAyahTiming>,
    ) {
        try {
            val localJson = serializeRawTimingsToJson(raw)
            transitionMutex.withLock {
                if (mushafWantsTimestamps(rewayatId, surah)) {
                    feedMushafPlayer {
                        repository.mushafPlayerProvideTimestampsJson(
                            rewayatId = rewayatId,
                            surah = surah,
                            json = localJson,
                        )
                    }
                }
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (err: Throwable) {
            failMushafTimestampsLoadIfStillWaiting(
                rewayatId = rewayatId,
                surah = surah,
                reason = err.localizedMessage ?: "Couldn't apply cached verse timings for surah $surah.",
            )
            return
        }
        val mapping = repository.timingResolveLocalSurahNumbering(
            rewayatId = rewayatId,
            surah = surah,
            reciterRewayahName = lastLoadedMushafReciterRewayahName,
            mushafRewayah = unitRewayah(),
        )
        if (mapping != null) {
            applyResolvedSurahMapping(
                rewayatId = rewayatId,
                surah = surah,
                reciterRewayahName = lastLoadedMushafReciterRewayahName,
                mushafRewayah = unitRewayah(),
                mapping = mapping,
                rawTimings = raw,
            )
        }
    }

    private suspend fun failMushafTimestampsLoadIfStillWaiting(
        rewayatId: String,
        surah: Int,
        reason: String,
    ) = transitionMutex.withLock {
        val state = _uiState.value
        val mushaf = state.mushafState
        if (state.activeChannel == FfiAudioChannel.MUSHAF &&
            mushaf?.active == true &&
            mushaf.rewayatId == rewayatId &&
            mushaf.currentSurah.toInt() == surah &&
            !mushaf.hasTimestamps
        ) {
            val hasTimings = isTimedSurah(mushaf.reciterId, rewayatId, surah)
            val failed = repository.mushafPlayerOnLoadFailed(reason)
            applyUnifiedTransition(transition = failed, owned = true, refreshQueue = true)
            showMushafPlaybackError(
                if (hasTimings) {
                    MushafPlaybackError.TIMESTAMPS_LOAD_FAILED
                } else {
                    MushafPlaybackError.TIMESTAMPS_UNAVAILABLE
                },
            )
        }
    }

    /** Whether the catalogue lists verse timings for [surah]; `true` for a stream it does not know. */
    private suspend fun isTimedSurah(reciterId: String?, rewayatId: String, surah: Int): Boolean {
        val stream = catalogueStream(reciterId, rewayatId) ?: return true
        return stream.hasTimestamps && stream.coversTimings(surah)
    }

    private suspend fun catalogueStream(reciterId: String?, rewayatId: String): ReciterRewayah? =
        runSuspendCatching { reciterId?.let { repository.getReciter(it) } }.getOrNull()
            ?.rewayat
            ?.firstOrNull { it.id == rewayatId }

    private fun ReciterRewayah.coversTimings(surah: Int): Boolean =
        timestampsSurahList.isEmpty() || surah in timestampsSurahList

    private fun serializeRawTimingsToJson(raw: List<FfiRawAyahTiming>): String =
        raw.joinToString(separator = ",", prefix = "[", postfix = "]") { entry ->
            """{"surahNumber":${entry.surah},"ayah":${entry.ayah},"timestamp_from":${entry.timestampFromMs},"timestamp_to":${entry.timestampToMs}}"""
        }

    private suspend fun applyResolvedSurahMapping(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
        mapping: FfiSurahTimingMapping,
        rawTimings: List<FfiRawAyahTiming>,
    ) {
        transitionMutex.withLock {
            attachSurahMappingLocked(rewayatId, surah, reciterRewayahName, mapping, rawTimings)
        }

        // If Rust needs discriminating cross-surah vote samples, start non-blocking 5,000 ms vote
        // with post-timeout background completion.
        if (mapping.needsSetClass) {
            val missingSurahs = repository.timingMissingSampleSurahs(rewayatId, reciterRewayahName)
            if (missingSurahs.isEmpty()) {
                repository.timingCompleteSetVote(rewayatId, reciterRewayahName, timedOut = false)
                reResolveActiveSurahAfterVote(rewayatId, reciterRewayahName, mushafRewayah)
            } else {
                val urls = missingSurahs.map { sampleSurah ->
                    repository.buildTimestampsCdnUrl(rewayatId, sampleSurah)
                }
                scope.launch {
                    fetchTimingVoteSamplesWithBackgroundCompletion(
                        rewayatId = rewayatId,
                        reciterRewayahName = reciterRewayahName,
                        sampleSurahs = missingSurahs,
                        cdnUrls = urls,
                        forMushaf = false,
                    )
                }
            }
        }
    }

    private suspend fun attachSurahMappingLocked(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mapping: FfiSurahTimingMapping,
        rawTimings: List<FfiRawAyahTiming>,
    ) {
        val current = _uiState.value
        if (current.recitedSurah() == surah && current.recitedRewayatId() == rewayatId) {
            currentSurahMapping = mapping
            if (!reciterRewayahName.isNullOrBlank()) {
                activeReciterRewayahName = reciterRewayahName
            }
            val followAlongAvailable = mapping.entries.isNotEmpty() &&
                mapping.mode != FfiTimingNumberingMode.DISABLED
            _uiState.update { state ->
                state.copy(
                    timingNumberingMode = mapping.mode,
                    isFollowAlongAvailable = followAlongAvailable,
                )
            }
            refreshFollowAlongAtPosition(livePositionMs(current))
        }

        if (rawTimings.isNotEmpty()) {
            val key = "$rewayatId:$surah"
            failedTimingLoads.remove(key)
            // Until the vote is over, unknown numbering is not yet a failure.
            val awaitsVote = mapping.needsSetClass && mapping.mode == FfiTimingNumberingMode.DISABLED
            setTimingStatus(key, if (awaitsVote) TimingLoadStatus.LOADING else TimingLoadStatus.READY)
        }

        // Attach timings to Repeat Studio if active on this surah (executes deferred fromAyah > 1 seek).
        if (rawTimings.isNotEmpty()) {
            attachRepeatStudioTimingsIfActive(
                surah = surah,
                rewayatId = rewayatId,
                reciterRewayahName = reciterRewayahName,
                rawTimings = rawTimings,
            )
        }
    }

    /**
     * Parallel discriminating sample-surah downloader with non-blocking `SET_CLASS_VOTE_TIMEOUT_MS`
     * (`5_000L` ms) foreground race AND post-timeout background vote completion (`MAJOR-1`).
     *
     * Never uses `withTimeout` so slow networks finish caching into `timestamps_v5.db` in the
     * background and upgrade the rewayat's timing set class once all sample surahs settle.
     */
    private suspend fun fetchTimingVoteSamplesWithBackgroundCompletion(
        rewayatId: String,
        reciterRewayahName: String?,
        sampleSurahs: List<Int>,
        cdnUrls: List<String>,
        forMushaf: Boolean,
    ) {
        if (rewayatId.isBlank() || sampleSurahs.isEmpty()) return
        if (!inFlightTimingVotes.add(rewayatId)) {
            // The running vote answers the Mushaf player too, but may take longer than a start can wait.
            if (forMushaf) {
                delay(timingVoteTimeoutMs)
                completeMushafTimingVote(rewayatId = rewayatId, timedOut = true, onlyIfWaiting = true)
            }
            return
        }

        val fetcher = timestampsCdnFetcher
        if (fetcher == null) {
            inFlightTimingVotes.remove(rewayatId)
            completeTimingVoteForeground(
                rewayatId = rewayatId,
                reciterRewayahName = reciterRewayahName,
                timedOut = true,
            )
            return
        }

        val raceResult = CompletableDeferred<Boolean>()
        val timeoutJob = scope.launch {
            delay(timingVoteTimeoutMs)
            raceResult.complete(false)
        }

        // Launch background download job that survives timeout and upgrades the vote on completion.
        scope.launch {
            try {
                val pairs = sampleSurahs.mapIndexed { idx, surah ->
                    val url = cdnUrls.getOrNull(idx) ?: repository.buildTimestampsCdnUrl(rewayatId, surah)
                    surah to url
                }
                val fetchedPairs = pairs.map { (surah, url) ->
                    async(ioDispatcher) {
                        val json = fetcher.fetchJson(url)
                        surah to json
                    }
                }.awaitAll()

                var cachedCount = 0
                for ((surah, json) in fetchedPairs) {
                    if (!json.isNullOrBlank()) {
                        val cached = runSuspendCatching {
                            repository.timestampsCacheSurahJson(
                                rewayatId = rewayatId,
                                surah = surah,
                                json = json,
                                source = "r2",
                            )
                        }.isSuccess
                        if (cached) {
                            cachedCount += 1
                        }
                    }
                }

                // Only report completedInTime = true when at least one sample succeeded (R1-MINOR-5).
                val finishedBeforeTimeout = raceResult.complete(cachedCount > 0)
                timeoutJob.cancel()

                if (!finishedBeforeTimeout && cachedCount > 0) {
                    // Post-timeout background completion: upgrade vote & re-resolve active surah!
                    repository.timingCompleteSetVote(
                        rewayatId = rewayatId,
                        reciterRewayahName = reciterRewayahName,
                        timedOut = false,
                    )
                    completeMushafTimingVote(rewayatId = rewayatId, timedOut = false)
                    reResolveActiveSurahAfterVote(
                        rewayatId = rewayatId,
                        reciterRewayahName = reciterRewayahName,
                        mushafRewayah = unitRewayah(),
                    )
                }
            } finally {
                timeoutJob.cancel()
                raceResult.complete(false)
                inFlightTimingVotes.remove(rewayatId)
            }
        }

        val completedInTime = raceResult.await()
        completeTimingVoteForeground(
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            timedOut = !completedInTime,
        )
    }

    private suspend fun completeTimingVoteForeground(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ) {
        repository.timingCompleteSetVote(
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            timedOut = timedOut,
        )
        // Also when the main player asked: a Mushaf session started meanwhile waits for the same vote.
        completeMushafTimingVote(rewayatId = rewayatId, timedOut = timedOut)
        reResolveActiveSurahAfterVote(
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = unitRewayah(),
        )
    }

    private suspend fun completeMushafTimingVote(
        rewayatId: String,
        timedOut: Boolean,
        onlyIfWaiting: Boolean = false,
    ) = transitionMutex.withLock {
        val state = _uiState.value
        val mushaf = state.mushafState
        if (mushaf?.active == true &&
            mushaf.rewayatId == rewayatId &&
            (!mushaf.hasTimestamps || (state.activeChannel == FfiAudioChannel.MUSHAF && !onlyIfWaiting))
        ) {
            feedMushafPlayer {
                repository.mushafPlayerCompleteTimingVote(rewayatId = rewayatId, timedOut = timedOut)
            }
        }
    }

    private suspend fun reResolveActiveSurahAfterVote(
        rewayatId: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ) = transitionMutex.withLock {
        reResolveActiveSurahLocked(rewayatId, reciterRewayahName, mushafRewayah)
    }

    private suspend fun reResolveActiveSurahLocked(
        rewayatId: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ) {
        val current = _uiState.value
        val activeSurah = current.recitedSurah() ?: return
        if (current.recitedRewayatId() != rewayatId) return

        val updatedMapping = repository.timingResolveLocalSurahNumbering(
            rewayatId = rewayatId,
            surah = activeSurah,
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah,
        )
        if (updatedMapping != null) {
            currentSurahMapping = updatedMapping
            val followAlongAvailable = updatedMapping.entries.isNotEmpty() &&
                updatedMapping.mode != FfiTimingNumberingMode.DISABLED
            _uiState.update { state ->
                state.copy(
                    timingNumberingMode = updatedMapping.mode,
                    isFollowAlongAvailable = followAlongAvailable,
                )
            }
            refreshFollowAlongAtPosition(livePositionMs(current))
            setTimingStatus("$rewayatId:$activeSurah", TimingLoadStatus.READY)
        }

        val rawTimings = repository.timestampsRawForSurah(rewayatId, activeSurah)
        if (rawTimings.isNotEmpty()) {
            attachRepeatStudioTimingsIfActive(
                surah = activeSurah,
                rewayatId = rewayatId,
                reciterRewayahName = reciterRewayahName,
                rawTimings = rawTimings,
            )
        }
    }

    private suspend fun attachRepeatStudioTimingsIfActive(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ) {
        val rsSnapshot = runSuspendCatching { repository.audioRepeatStudioSnapshot() }.getOrNull() ?: return
        if (!rsSnapshot.active || rsSnapshot.surah.toInt() != surah) return
        val attachTransition = repository.audioRepeatStudioAttachTimings(
            surah = surah,
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            rawTimings = rawTimings,
        )
        applyUnifiedTransition(transition = attachTransition, owned = true)
        val refreshed = runSuspendCatching { repository.audioRepeatStudioSnapshot() }.getOrNull()
        if (refreshed != null) {
            _uiState.update { it.copy(repeatStudio = RepeatStudioUiState.fromFfi(refreshed)) }
        }
    }

    // ── 20 Hz Position Polling & 1 Hz Rust Sleep-Timer Ticker ────────────────

    private fun startPositionSync() {
        if (positionSyncJob?.isActive == true) return
        positionSyncJob = scope.launch {
            while (isActive) {
                delay(pollIntervalMs)
                // A running command moves the position on; ticks must not queue up behind it.
                if (!transitionMutex.tryLock()) continue
                try {
                    pollPlaybackTick()
                } finally {
                    transitionMutex.unlock()
                }
            }
        }
    }

    private fun stopPositionSync() {
        positionSyncJob?.cancel()
        positionSyncJob = null
    }

    private fun startSleepTimerTicker() {
        if (sleepTimerTickerJob?.isActive == true) return
        sleepTimerCountedAtMs = clockMs()
        sleepTimerTickerJob = scope.launch {
            while (isActive) {
                delay(sleepTimerTickIntervalMs)
                val goesOn = transitionMutex.withLock { countDownSleepTimer() }
                if (!goesOn) break
            }
            sleepTimerTickerJob = null
        }
    }

    /**
     * Takes the time since the last count off the sleep timer; `false` once no minutes are left to
     * count. By the clock, as the timer has a fixed end: this loop stands still while the phone sleeps.
     */
    private suspend fun countDownSleepTimer(): Boolean {
        val now = clockMs()
        val elapsedMs = now - sleepTimerCountedAtMs
        sleepTimerCountedAtMs = now
        if (elapsedMs <= 0L) return true
        val transition = repository.audioOnSleepTimerTick(elapsedMs)
        handleSleepTimerTickTransition(transition)
        return transition.sleepTimer?.mode is FfiSleepTimerMode.Minutes
    }

    private suspend fun handleSleepTimerTickTransition(transition: FfiUnifiedAudioTransition) {
        if (transition.sleepTimer?.mode !is FfiSleepTimerMode.Minutes) clearSavedSleepTimer()
        if (transition.effects.isNotEmpty() || transition.transitionSeq > lastExecutedTransitionSeq) {
            applyUnifiedTransition(transition = transition, owned = true)
        } else {
            // Rust returns a non-incrementing snapshot for non-expiring countdown ticks:
            // project updated remainingMs into UI state without re-executing effects.
            val nextSleepTimer = mapSleepTimerState(
                ffi = transition.sleepTimer,
                selectedOptionKey = runSuspendCatching { repository.audioSelectedSleepTimerOption() }.getOrNull(),
            )
            if (nextSleepTimer != _uiState.value.sleepTimer) {
                _uiState.update { it.copy(sleepTimer = nextSleepTimer) }
            }
        }
    }

    private fun stopSleepTimerTicker() {
        sleepTimerTickerJob?.cancel()
        sleepTimerTickerJob = null
    }

    private suspend fun pollPlaybackTick() {
        val current = _uiState.value
        if (!shouldPollPosition(current.status, current.activeChannel)) {
            stopPositionSync()
            return
        }

        val positionMs = primaryEngine.currentPositionMs.coerceAtLeast(0L)
        val durationMs = primaryEngine.durationMs.takeIf { it > 0L } ?: current.durationMs

        if (current.activeChannel == FfiAudioChannel.MUSHAF && current.mushafState?.active == true) {
            val transition = repository.mushafPlayerTick(positionMs)
            if (transition.effects.isNotEmpty() || transition.transitionSeq > lastExecutedTransitionSeq) {
                applyUnifiedTransition(transition = transition, owned = true)
            } else {
                publishPositionOnly(positionMs = positionMs, durationMs = durationMs)
            }
            return
        }

        val source = current.activeSource ?: return

        if (current.repeatStudio.isActive) {
            val rsTransition = repository.audioRepeatStudioTick(
                source = source,
                positionMs = positionMs,
                nowMs = clockMs(),
                enforceSeekSettle = true,
            )
            if (rsTransition.effects.isNotEmpty() || rsTransition.transitionSeq > lastExecutedTransitionSeq) {
                applyUnifiedTransition(transition = rsTransition, owned = true)
            }
            val refreshed = runSuspendCatching { repository.audioRepeatStudioSnapshot() }.getOrNull()
            if (refreshed != null) {
                val projected = RepeatStudioUiState.fromFfi(refreshed)
                if (projected != _uiState.value.repeatStudio) {
                    _uiState.update { it.copy(repeatStudio = projected) }
                }
            }
        } else {
            repository.audioUnifiedSyncPositionMs(source, positionMs)
        }

        refreshFollowAlongAtPosition(positionMs, overrideDurationMs = durationMs)
        persistListeningPositionIfEligible(force = false, overrideDurationMs = durationMs)
    }

    private fun trackMainPosition(track: AudioTrack?, positionMs: Long): FfiTrackedPositionResult? {
        val surah = track?.surah ?: return null
        val rewayatId = (track.rewayahId ?: track.reciterId)?.takeIf { it.isNotBlank() } ?: return null
        return repository.timingTrackPositionCached(
            rewayatId = rewayatId,
            surah = surah,
            positionMs = positionMs,
            reciterRewayahName = activeReciterRewayahName,
            mushafRewayah = unitRewayah(),
        )
    }

    private fun FfiTrackedPositionResult.recitedAyah(): Int? =
        activeAyah?.takeUnless { inBasmalaIntro }?.primaryHafsAyah?.toInt()

    private fun refreshFollowAlongAtPosition(
        positionMs: Long,
        overrideDurationMs: Long? = null,
    ) {
        val latest = _uiState.value
        val track = latest.currentTrack
        val durationMs = overrideDurationMs?.takeIf { it > 0L } ?: latest.durationMs

        var nextVerseKey = latest.activeVerseKey
        var nextWordPos = latest.activeWordPosition
        var nextMappedAyah = latest.activeMappedAyah
        var nextBasmalaIntro = latest.isInBasmalaIntro
        var nextNumberingMode = latest.timingNumberingMode
        var nextRecitedAyah = latest.recitedAyah

        // The car names the verse whether or not follow-along is on.
        if (latest.activeChannel == FfiAudioChannel.MAIN && !followAlongEnabled) {
            nextRecitedAyah = if (latest.carMode) trackMainPosition(track, positionMs)?.recitedAyah() else null
            nextVerseKey = null
            nextWordPos = null
            nextMappedAyah = null
            nextBasmalaIntro = false
        } else if (track != null && track.surah != null && latest.activeChannel == FfiAudioChannel.MAIN) {
            val tracked = trackMainPosition(track, positionMs)
            if (tracked != null) {
                nextRecitedAyah = tracked.recitedAyah()
                nextNumberingMode = tracked.mode
                nextBasmalaIntro = tracked.inBasmalaIntro
                nextMappedAyah = tracked.activeAyah

                if (tracked.activeAyah != null) {
                    val active = tracked.activeAyah!!
                    nextVerseKey = VerseKey(active.surah.toInt(), active.primaryHafsAyah.toInt())
                    val segments = wordTimingsByVerseKey[active.primaryHafsKey]
                    nextWordPos = if (!segments.isNullOrEmpty()) {
                        repository.timingLookupWordAtPosition(segments, positionMs)?.wordPosition?.toInt()
                    } else {
                        null
                    }
                } else {
                    nextVerseKey = null
                    nextWordPos = null
                }
            }
        }

        val changed = positionMs != latest.positionMs ||
            durationMs != latest.durationMs ||
            nextVerseKey != latest.activeVerseKey ||
            nextWordPos != latest.activeWordPosition ||
            nextMappedAyah != latest.activeMappedAyah ||
            nextRecitedAyah != latest.recitedAyah ||
            nextBasmalaIntro != latest.isInBasmalaIntro ||
            nextNumberingMode != latest.timingNumberingMode

        if (changed) {
            val updated = latest.copy(
                positionMs = positionMs,
                durationMs = durationMs,
                activeVerseKey = nextVerseKey,
                activeWordPosition = nextWordPos,
                activeMappedAyah = nextMappedAyah,
                recitedAyah = nextRecitedAyah,
                isInBasmalaIntro = nextBasmalaIntro,
                timingNumberingMode = nextNumberingMode,
                miniPlayer = latest.miniPlayer.copy(
                    positionMs = positionMs,
                    durationMs = durationMs,
                    activeVerseKey = nextVerseKey,
                ),
            )
            publishState(updated)
        }
    }

    private fun publishPositionOnly(positionMs: Long, durationMs: Long) {
        val latest = _uiState.value
        if (positionMs == latest.positionMs && durationMs == latest.durationMs) return
        publishState(
            latest.copy(
                positionMs = positionMs,
                durationMs = durationMs,
                miniPlayer = latest.miniPlayer.copy(
                    positionMs = positionMs,
                    durationMs = durationMs,
                ),
            ),
        )
    }

    // ── Listening History Sync (Rust UserDb) ─────────────────────────────────

    private fun recordListeningHistoryForTrack(
        track: AudioTrack,
        startPositionMs: Long,
        incrementPlays: Boolean,
    ) {
        // An upload's entry is written by the screen that plays it.
        if (track.source != AudioSourceKind.MAIN || track.uploadId != null) return
        val surah = track.surah ?: return
        val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return

        val now = clockMs()
        val entry = FfiListeningHistoryEntry(
            // The id Rust's `update_listening_position` builds.
            id = "$reciterId:${track.rewayahId.orEmpty()}:$surah",
            reciterId = reciterId,
            rewayatId = track.rewayahId,
            surahNumber = surah.toUShort(),
            positionMs = startPositionMs.coerceAtLeast(0L).toULong(),
            durationMs = (track.durationMs ?: 0L).coerceAtLeast(0L).toULong(),
            isUserUpload = false,
            userRecitationId = null,
            titleOverride = track.title,
            artistOverride = track.artist,
            playCount = if (incrementPlays) 1U else 0U,
            updatedAtMs = now,
        )
        lastPersistedTrackId = track.id
        lastPersistedPositionAtMs = now
        scope.launch {
            historyWriteMutex.withLock {
                runSuspendCatching { repository.recordListeningHistory(entry, incrementPlays = incrementPlays) }
            }
        }
    }

    private fun savePlaceIfPaused() {
        if (_uiState.value.status == PlaybackStatus.PAUSED) persistListeningPositionIfEligible(force = true)
    }

    private fun persistListeningPositionIfEligible(
        force: Boolean,
        overrideDurationMs: Long? = null,
    ) {
        val current = _uiState.value
        val track = current.currentTrack ?: return
        // Reading along in the Mushaf leaves the main player's place alone.
        if (track.source != AudioSourceKind.MAIN || current.activeChannel == FfiAudioChannel.MUSHAF) return

        val now = clockMs()
        if (!force &&
            lastPersistedTrackId == track.id &&
            now - lastPersistedPositionAtMs < POSITION_PERSIST_INTERVAL_MS
        ) {
            return
        }

        val posMs = livePositionMs(current)
        val durMs = overrideDurationMs?.takeIf { it > 0L }
            ?: primaryEngine.durationMs.takeIf { it > 0L && playerHoldsCurrentTrack(current) }
            ?: current.durationMs
        // A finished queue leaves its last track rewound; that is not "nothing heard".
        if (current.status == PlaybackStatus.ENDED && posMs < durMs) return

        lastPersistedTrackId = track.id
        lastPersistedPositionAtMs = now
        saveMainPlace(current, track, posMs, durMs)

        val uploadId = track.uploadId
        if (uploadId != null) {
            scope.launch {
                historyWriteMutex.withLock {
                    runSuspendCatching { repository.updateUploadListeningPosition(uploadId, posMs, durMs) }
                }
            }
            return
        }

        val surah = track.surah ?: return
        val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return
        scope.launch {
            historyWriteMutex.withLock {
                runSuspendCatching {
                    repository.updateListeningPosition(
                        reciterId = reciterId,
                        rewayatId = track.rewayahId,
                        surahNumber = surah,
                        positionMs = posMs,
                        durationMs = durMs,
                        updatedAtMs = now,
                    )
                }
            }
        }
    }

    // ── Helpers & State Projection ───────────────────────────────────────────

    private suspend fun resolveAyahSeekPositionMs(ayah: Int): Long? {
        val current = _uiState.value
        val surah = current.recitedSurah() ?: return null
        val rewayatId = current.recitedRewayatId() ?: return null
        val reciterRewayahName = if (current.activeChannel == FfiAudioChannel.MUSHAF) {
            lastLoadedMushafReciterRewayahName
        } else {
            activeReciterRewayahName
        }

        val startEntry = repository.timingStartEntryForHafsAyah(
            rewayatId = rewayatId,
            surah = surah,
            hafsAyah = ayah,
            reciterRewayahName = reciterRewayahName,
        )
        if (startEntry != null) {
            return startEntry.timestampFromMs.toLong()
        }
        return repository.positionForVerse(rewayatId, VerseKey(surah, ayah))
            ?.timestampFromMs
            ?.toLong()
    }

    private suspend fun buildMushafPlaybackRequest(
        command: AudioCommand.PlayMushafFromVerse,
    ): Pair<FfiMushafPlaybackRequest, String>? {
        val saved = MushafPlayerPreferences.load(repository)
        val savedStream = saved.rewayatId
            ?.takeIf { command.reciterId.isNullOrBlank() && command.rewayatId.isNullOrBlank() }
            ?.let { id -> repository.getReciters().flatMap { it.rewayat }.firstOrNull { it.id == id } }
        val reciterId = command.reciterId?.takeIf { it.isNotBlank() }
            ?: savedStream?.reciterId
            ?: repository.observePreferences().value.reciterId
        // Shares the stream choice of every other surah start (a rewayah that has this surah).
        val track = repository.buildSurahTrack(
            surahId = command.start.surah,
            reciterId = reciterId,
            rewayahId = command.rewayatId ?: savedStream?.id,
        )
        val resolvedReciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return null
        val rewayah = repository.getReciter(resolvedReciterId)
            ?.rewayat
            ?.firstOrNull { it.id == track.rewayahId }
            ?: return null
        val request = FfiMushafPlaybackRequest(
            rewayatId = rewayah.id,
            reciterName = track.artist,
            serverUrl = rewayah.serverUrl,
            surah = command.start.surah.toUShort(),
            startAyah = command.start.ayah.toUShort(),
            rangeStartSurah = command.rangeStart?.surah?.toUShort(),
            rangeStartAyah = command.rangeStart?.ayah?.toUShort(),
            rangeEndSurah = command.rangeEnd?.surah?.toUShort(),
            rangeEndAyah = command.rangeEnd?.ayah?.toUShort(),
            verseRepeat = command.verseRepeat.coerceAtLeast(0).toUInt(),
            rangeRepeat = command.rangeRepeat.coerceAtLeast(0).toUInt(),
            rate = command.rate ?: saved.rate ?: _uiState.value.mushafState?.rate ?: 1.0f,
            // Rust resolves the catalogue name from the stream id; `rewayah.name` is a display label.
            reciterRewayahName = null,
            mushafRewayah = displayedMushafRewayah.toFfi(),
            reciterId = resolvedReciterId,
        )
        return request to rewayah.name
    }

    private fun buildMushafSyntheticTrack(
        mushaf: FfiMushafPlaybackSnapshot,
        lockScreen: LockScreenMetadata?,
    ): AudioTrack {
        val surah = mushaf.currentSurah.toInt()
        val ayah = mushaf.currentVerseKeys.firstOrNull()?.let(VerseKey::parse)?.ayah
        return AudioTrack(
            id = "mushaf:${mushaf.rewayatId}:$surah",
            source = AudioSourceKind.MUSHAF,
            title = lockScreen?.title ?: "Surah $surah",
            subtitle = mushaf.currentVerseLabel ?: lastLoadedMushafRewayahLabel.orEmpty(),
            artist = mushaf.reciterName,
            url = lastLoadedMushafUrl.orEmpty(),
            artworkUrl = lockScreen?.artworkUrl,
            durationMs = mushaf.durationMs.toLong().takeIf { it > 0L },
            surah = surah,
            ayah = ayah,
            reciterId = mushaf.reciterId,
            rewayahId = mushaf.rewayatId,
        )
    }

    private fun resolveVerseKey(
        channel: FfiAudioChannel,
        mushafState: FfiMushafPlaybackSnapshot?,
        track: AudioTrack?,
        trackOrChannelChanged: Boolean,
        previous: VerseKey?,
    ): VerseKey? {
        if (channel == FfiAudioChannel.MUSHAF && mushafState != null) {
            if (mushafState.inBasmalaIntro) return null
            // `currentAyah` counts in the reciter's own numbering; the keys are Hafs keys.
            return mushafState.currentVerseKeys.firstOrNull()?.let(VerseKey::parse)
        }
        if (channel == FfiAudioChannel.IDLE || channel == FfiAudioChannel.ADHKAR) {
            return null
        }
        if (track == null || (track.source == AudioSourceKind.MAIN && !followAlongEnabled)) return null
        return if (trackOrChannelChanged) {
            // A whole surah may carry verse 1, which says nothing about what is recited.
            if (track.source != AudioSourceKind.MAIN && track.surah != null && track.ayah != null) VerseKey(track.surah, track.ayah) else null
        } else {
            // Without a verse here, follow-along found none: the track's first verse is no answer.
            previous
        }
    }

    private fun mapSleepTimerState(
        ffi: FfiSleepTimerState?,
        selectedOptionKey: String?,
    ): SleepTimerState {
        if (ffi == null) return SleepTimerState()
        return when (val mode = ffi.mode) {
            FfiSleepTimerMode.EndOfSurah -> SleepTimerState(
                isActive = true,
                remainingMs = 0L,
                stopAtEndOfSurah = true,
                durationMinutes = null,
                selectedOptionKey = selectedOptionKey ?: "endOfSurah",
            )
            is FfiSleepTimerMode.Minutes -> SleepTimerState(
                isActive = true,
                remainingMs = ffi.remainingMs?.toLong() ?: (mode.minutes.toLong() * 60_000L),
                stopAtEndOfSurah = false,
                durationMinutes = mode.minutes.toInt(),
                // Null between two offered lengths: the menu marks the one that is nearly left.
                selectedOptionKey = selectedOptionKey,
            )
        }
    }

    private fun buildMiniPlayerState(
        source: AudioSourceKind?,
        status: PlaybackStatus,
        track: AudioTrack?,
        lockScreen: LockScreenMetadata?,
        positionMs: Long,
        durationMs: Long,
        capabilities: RemoteCapabilities,
        activeVerseKey: VerseKey?,
    ): MiniPlayerState {
        val visible = source != null &&
            source != AudioSourceKind.AMBIENT &&
            track != null &&
            status != PlaybackStatus.IDLE
        return MiniPlayerState(
            isVisible = visible,
            source = source,
            title = track?.title ?: lockScreen?.title.orEmpty(),
            subtitle = track?.subtitle ?: lockScreen?.album.orEmpty(),
            artist = track?.artist ?: lockScreen?.artist.orEmpty(),
            artworkUrl = track?.artworkUrl ?: lockScreen?.artworkUrl,
            isPlaying = status == PlaybackStatus.PLAYING,
            isBuffering = status == PlaybackStatus.BUFFERING || status == PlaybackStatus.LOADING,
            isLoading = status == PlaybackStatus.LOADING,
            positionMs = positionMs,
            durationMs = durationMs,
            activeVerseKey = activeVerseKey,
            capabilities = capabilities,
            canDismiss = visible,
        )
    }

    /** [metadata] in the app's language, with a picture from the app when it has no address of its own. */
    private suspend fun presentLockScreen(
        metadata: LockScreenMetadata,
        track: AudioTrack?,
        adhkar: FfiAdhkarSessionState?,
    ): LockScreenMetadata {
        val shown = playerText.lockScreen(metadata, track, adhkar)
        val resolver = lockScreenArtwork ?: return shown
        if (RemoteCapabilitiesMapper.sanitizeArtworkUriString(shown.artworkUrl) != null) return shown
        val url = when (metadata.source) {
            AudioSourceKind.MAIN -> {
                val recitation = track?.takeIf { it.source == AudioSourceKind.MAIN && it.uploadId == null }
                recitation?.reciterId?.takeIf { it.isNotBlank() }?.let { id ->
                    localArtworkUrl("reciter:$id") {
                        resolver.reciter(playerText.englishReciterName(id) ?: recitation.artist)
                    }
                }
            }
            AudioSourceKind.ADHKAR -> adhkar?.categoryId?.let { listId ->
                localArtworkUrl("adhkar:$listId") { resolver.adhkar(listId) }
            }
            AudioSourceKind.MUSHAF, AudioSourceKind.AMBIENT -> null
        }
        return if (url == null) shown else shown.copy(artworkUrl = url)
    }

    /** A picture that is missing is looked for again: the app's files may still be unpacked. */
    private suspend fun localArtworkUrl(key: String, find: suspend () -> String?): String? =
        localArtworkUrls[key]
            ?: withContext(ioDispatcher) { runSuspendCatching { find() }.getOrNull() }
                ?.also { localArtworkUrls[key] = it }

    /** Repeats what is on screen and on the lock screen after a change of language. */
    private suspend fun showInCurrentLanguage() {
        val track = trackAsQueued ?: return
        playerText.loadReciters(queueAsQueued + track)
        val shownTrack = playerText.localize(track)
        val lockScreen = lockScreenAsQueued?.let {
            presentLockScreen(it, track, _uiState.value.adhkarSession)
        }
        val state = _uiState.value
        publishState(
            state.copy(
                currentTrack = shownTrack,
                queue = queueAsQueued.map(playerText::localize),
                lockScreen = lockScreen,
                miniPlayer = state.miniPlayer.copy(title = shownTrack.title, artist = shownTrack.artist),
            ),
        )
        if (lockScreen != null) {
            lockScreenSink.updateLockScreen(
                metadata = lockScreen,
                capabilities = state.capabilities,
                channel = state.activeChannel,
                adhkarTrackControls = state.adhkarTrackControls,
                carMode = state.carMode,
            )
        }
    }

    private fun publishState(state: PlayerUiState) {
        _uiState.value = state
        _miniPlayerState.value = state.miniPlayer
        _activeVerseKey.value = state.activeVerseKey
    }

    private fun isPlaybackBlockedByFocus(): Boolean =
        audioFocusCoordinator.isFocusDelayed.value ||
            (audioFocusCoordinator.currentMode.value == AudioSessionMode.PLAYBACK &&
                !audioFocusCoordinator.hasAudioFocus.value)

    private fun recordPendingPreBindIfDetached(
        track: AudioTrack,
        source: AudioSourceKind,
        channel: FfiAudioChannel,
        startPositionMs: Long,
        playbackRate: Float,
        autoPlay: Boolean,
    ) {
        if (primaryEngine === NoOpPrimaryPlaybackEngine) {
            pendingPreBindPrimaryState = PendingPreBindPrimaryState(
                track = track,
                source = source,
                channel = channel,
                startPositionMs = startPositionMs.coerceAtLeast(0L),
                playbackRate = playbackRate,
                autoPlay = autoPlay,
            )
            serviceBindContext?.let(::bindToMediaService)
        } else {
            pendingPreBindPrimaryState = null
        }
    }

    private fun resolvePreBindReplayTarget(
        current: PlayerUiState,
        pending: PendingPreBindPrimaryState?,
    ): PendingPreBindPrimaryState? {
        if (restoredTrackAwaitsLoad && current.status == PlaybackStatus.PAUSED) return null
        val channel = current.activeChannel
        if (channel != FfiAudioChannel.MAIN &&
            channel != FfiAudioChannel.MUSHAF &&
            channel != FfiAudioChannel.ADHKAR
        ) {
            return null
        }
        if (current.status == PlaybackStatus.IDLE ||
            current.status == PlaybackStatus.ENDED ||
            current.status == PlaybackStatus.ERROR
        ) {
            return null
        }
        val effectiveRate = if (channel == FfiAudioChannel.MUSHAF) {
            current.mushafState?.rate ?: current.playbackRate
        } else {
            current.playbackRate
        }
        if (pending != null && pending.channel == channel) {
            val trackHasMedia = pending.track.url.isNotBlank() || !pending.track.localPath.isNullOrBlank()
            if (!trackHasMedia) return null
            val effectiveAutoPlay = when (channel) {
                FfiAudioChannel.MUSHAF -> pending.autoPlay && current.mushafState?.paused != true
                else -> pending.autoPlay && current.status != PlaybackStatus.PAUSED
            }
            return pending.copy(
                startPositionMs = pending.startPositionMs.coerceAtLeast(0L),
                playbackRate = effectiveRate,
                autoPlay = effectiveAutoPlay,
            )
        }

        val fallbackSource = channelToSource(channel) ?: return null
        val fallbackTrack = when (channel) {
            FfiAudioChannel.MUSHAF -> {
                val mushaf = current.mushafState ?: return null
                if (!mushaf.active || !mushaf.hasTimestamps) return null
                lastLoadedMushafTrack?.takeIf {
                    it.surah == mushaf.currentSurah.toInt() && it.rewayahId == mushaf.rewayatId
                }
            }
            // The state names the track as it was queued; a download is only known from its last load.
            else -> current.currentTrack?.let { track ->
                lastLoadedQueueTrack?.takeIf { it.id == track.id && it.source == track.source } ?: track
            }
        } ?: return null
        val trackHasMedia = fallbackTrack.url.isNotBlank() || !fallbackTrack.localPath.isNullOrBlank()
        if (!trackHasMedia) return null

        val shouldAutoPlay = when (channel) {
            FfiAudioChannel.MUSHAF -> current.mushafState?.paused != true
            else -> current.status == PlaybackStatus.PLAYING ||
                current.status == PlaybackStatus.BUFFERING ||
                current.status == PlaybackStatus.LOADING
        }
        val fallbackPos = when (channel) {
            FfiAudioChannel.MUSHAF -> current.mushafState?.positionMs?.toLong() ?: current.positionMs
            else -> current.positionMs
        }
        return PendingPreBindPrimaryState(
            track = fallbackTrack,
            source = fallbackSource,
            channel = channel,
            startPositionMs = fallbackPos.coerceAtLeast(0L),
            playbackRate = effectiveRate,
            autoPlay = shouldAutoPlay,
        )
    }

    private fun clearPendingSeekWindow() {
        pendingSeekTargetMs = null
        pendingSeekExpiresAtMs = 0L
    }

    private fun shouldPollPosition(status: PlaybackStatus, channel: FfiAudioChannel): Boolean =
        channel != FfiAudioChannel.IDLE &&
            channel != FfiAudioChannel.WORD &&
            channel != FfiAudioChannel.MIC_ACTIVE &&
            (status == PlaybackStatus.PLAYING || status == PlaybackStatus.BUFFERING)

    private fun channelToSource(channel: FfiAudioChannel): AudioSourceKind? = when (channel) {
        FfiAudioChannel.MAIN -> AudioSourceKind.MAIN
        FfiAudioChannel.MUSHAF -> AudioSourceKind.MUSHAF
        FfiAudioChannel.ADHKAR -> AudioSourceKind.ADHKAR
        FfiAudioChannel.IDLE, FfiAudioChannel.WORD, FfiAudioChannel.MIC_ACTIVE -> null
    }

    private inline fun <T> runSuspendCatching(block: () -> T): Result<T> = try {
        Result.success(block())
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (err: Throwable) {
        Result.failure(err)
    }

    companion object {
        /** 20 Hz follow-along & Repeat Studio position polling interval (`50 ms`). */
        const val DEFAULT_POLL_INTERVAL_MS: Long = 50L

        /** 1 Hz Rust sleep-timer tick interval (`1_000 ms`). */
        const val SLEEP_TIMER_TICK_INTERVAL_MS: Long = 1_000L

        /** Matches `SET_CLASS_VOTE_TIMEOUT_MS = 5000` in `audio_contract_reference.json`. */
        const val SET_CLASS_VOTE_TIMEOUT_MS: Long = 5_000L

        /** Matches `PENDING_SEEK_MS = 3000` (`seekBy.ts`) rapid-tap accumulation window. */
        const val PENDING_SEEK_WINDOW_MS: Long = 3_000L

        /** Exact `PlaybackFailureNotice` debounce window (`4_000 ms`). */
        const val PLAYBACK_FAILURE_DEBOUNCE_MS: Long = 4_000L

        /** Periodic Rust `UserDb` listening position persistence interval (`10 s`). */
        const val POSITION_PERSIST_INTERVAL_MS: Long = 10_000L

        /** Quiet time after the last volume change before the ambient choice is saved. */
        const val AMBIENT_SAVE_DELAY_MS: Long = 500L

        /** Transient OS audio-focus ducking gain for primary speech player (`20%`). */
        const val DUCKED_PRIMARY_VOLUME: Float = 0.20f

        private fun resolveBayaanApplication(context: Context): BayaanApplication? =
            (context as? BayaanApplication) ?: (context.applicationContext as? BayaanApplication)

        private fun createPlayerText(context: Context, repository: BayaanRepository): PlayerTextLocalizer {
            val appName = { context.getString(R.string.app_name) }
            val app = resolveBayaanApplication(context) ?: return PlayerTextLocalizer(repository, appName)
            return PlayerTextLocalizer(
                repository = repository,
                appName = appName,
                languages = flow {
                    // The controller is created while the application is still starting.
                    yield()
                    emitAll(app.localizationController.activeLanguage)
                },
                isArabic = { app.localizationController.activeLanguage.value == LanguageCode.AR },
                reciterName = { id, arabic ->
                    withContext(Dispatchers.IO) { app.nativeEngine.engine.reciterDisplayName(id, arabic) }
                },
            )
        }

        /** The launcher icon as a file, which is what a media session can show. */
        private fun appIconFile(context: Context): File? = runCatching {
            val file = File(context.cacheDir, "lock-screen-app-icon.png")
            if (!file.isFile || file.length() == 0L) {
                val icon = context.packageManager.getApplicationIcon(context.packageName)
                file.outputStream().use { output ->
                    icon.toBitmap(APP_ICON_SIZE_PX, APP_ICON_SIZE_PX).compress(Bitmap.CompressFormat.PNG, 100, output)
                }
            }
            file
        }.getOrNull()

        private const val APP_ICON_SIZE_PX = 512

        private fun resolveAssetsRootDir(context: Context): File {
            val app = resolveBayaanApplication(context)
            val baseFilesDir = (context.applicationContext ?: context).filesDir
            return app?.assetBootstrapManager?.paths?.rootDir
                ?: File(baseFilesDir, UniFfiBayaanNativeEngine.BAYAAN_DATA_DIR)
        }
    }
}
