package com.bayaan.nativeapp.media.car

import android.content.Context
import android.net.Uri
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCarCoverageReport
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiCarVoiceMatch
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.models.SurahMeta
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.resolveUploadAudioFile
import java.io.File
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * App display brand name for Android Auto root & empty states (`develop-ref/CarBrand.kt`).
 * Reads the runtime application label so forks display their own brand name.
 */
object CarBrand {
    const val FALLBACK_NAME: String = "Bayaan"

    @Volatile
    var name: String = FALLBACK_NAME
        private set

    fun init(context: Context) {
        val loaded = runCatching {
            context.applicationInfo.loadLabel(context.packageManager).toString().trim()
        }.getOrNull()
        name = loaded?.ifEmpty { FALLBACK_NAME } ?: FALLBACK_NAME
    }

    internal fun setNameForTest(brandName: String) {
        name = brandName.trim().ifEmpty { FALLBACK_NAME }
    }

    fun unavailableMessage(appName: String = name): String =
        "Open $appName on your phone to get started"
}

/**
 * Builds canonical [FfiLocalTimeContext] instances matching Rust `LocalTimeContext`
 * (`weekday: 1 = Sun .. 7 = Sat`, exact match with [Calendar.DAY_OF_WEEK]).
 */
object CarLocalTimeContextFactory {
    fun now(
        nowUnixMs: Long = System.currentTimeMillis(),
        timeZone: TimeZone = TimeZone.getDefault(),
    ): FfiLocalTimeContext {
        val cal = Calendar.getInstance(timeZone, Locale.US).apply {
            timeInMillis = nowUnixMs
        }
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)
        val hour = cal.get(Calendar.HOUR_OF_DAY).coerceIn(0, 23)
        // Calendar.DAY_OF_WEEK is 1 (Sunday) .. 7 (Saturday), matching Rust LocalTimeContext.weekday.
        val weekday = cal.get(Calendar.DAY_OF_WEEK).coerceIn(1, 7)
        val tzOffsetMinutes = timeZone.getOffset(nowUnixMs) / 60_000
        return FfiLocalTimeContext(
            nowUnixMs = nowUnixMs,
            localYmd = String.format(Locale.US, "%04d-%02d-%02d", year, month, day),
            localHour = hour.toUByte(),
            localWeekday = weekday.toUByte(),
            tzOffsetMinutes = tzOffsetMinutes,
        )
    }
}

/**
 * Strictly thin typed port over shared Rust [BayaanEngine] for Android Auto.
 *
 * Keeps `media/car/` decoupled from `core/` internals so tests and `BayaanMediaService`
 * can bind directly to the live UniFFI engine or supply a scoped test double without
 * duplicating any Rust catalog, snapshot, voice-search, or playback-rate logic in Kotlin.
 */
interface CarEnginePort {
    fun carBuildSnapshot(time: FfiLocalTimeContext): FfiCarSnapshot

    fun carValidateSnapshotCoverage(time: FfiLocalTimeContext): FfiCarCoverageReport

    fun carVoiceSearch(
        query: String?,
        artistHint: String?,
        wantsPlaylist: Boolean,
        shuffle: Boolean,
        maxResults: UInt,
        time: FfiLocalTimeContext,
    ): List<FfiCarVoiceMatch>

    fun carNextPlaybackRate(current: Double): Double

    fun carBuildSurahArtworkUrl(baseOverride: String?, surahId: UShort): String?

    fun carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UShort,
        isLight: Boolean,
    ): String?

    fun carDownloadKey(reciterId: String, rewayatId: String, surahId: UShort): String

    fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition

    fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition

    fun surah(number: UShort): SurahMeta?

    fun getReciter(id: String): FfiCatalogReciter?

    fun buildSurahAudioUrlFromServer(
        serverUrl: String,
        rewayatId: String,
        surah: UShort,
    ): String

    fun listFavoriteSurahs(): List<FfiFavoriteSurah>

    fun isFavoriteSurah(surahNumber: UShort, reciterId: String?, rewayatId: String?): Boolean

    fun toggleFavoriteSurah(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean

    fun listDownloadedSurahs(): List<FfiDownloadedSurah>

    fun listUserUploads(): List<FfiUserUpload>

    fun listPlaylistTracks(playlistId: String): List<FfiPlaylistTrack>

    fun listListeningHistory(limit: UInt): List<FfiListeningHistoryEntry>

    fun translate(key: String): String

    fun translateWith(key: String, params: List<FfiTranslationParam>): String

    fun formatNumber(value: Long): String
}

/**
 * Production [CarEnginePort] delegating 100% directly to the live Rust UniFFI [BayaanEngine].
 */
class UniFfiCarEnginePort(
    private val engineProvider: () -> BayaanEngine,
) : CarEnginePort {

    constructor(engine: BayaanEngine) : this({ engine })

    override fun carBuildSnapshot(time: FfiLocalTimeContext): FfiCarSnapshot =
        engineProvider().carBuildSnapshot(time)

    override fun carValidateSnapshotCoverage(time: FfiLocalTimeContext): FfiCarCoverageReport =
        engineProvider().carValidateSnapshotCoverage(time)

    override fun carVoiceSearch(
        query: String?,
        artistHint: String?,
        wantsPlaylist: Boolean,
        shuffle: Boolean,
        maxResults: UInt,
        time: FfiLocalTimeContext,
    ): List<FfiCarVoiceMatch> =
        engineProvider().carVoiceSearch(
            query = query,
            artistHint = artistHint,
            wantsPlaylist = wantsPlaylist,
            shuffle = shuffle,
            maxResults = maxResults,
            time = time,
        )

    override fun carNextPlaybackRate(current: Double): Double =
        engineProvider().carNextPlaybackRate(current)

    override fun carBuildSurahArtworkUrl(baseOverride: String?, surahId: UShort): String? =
        engineProvider().carBuildSurahArtworkUrl(baseOverride, surahId)

    override fun carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UShort,
        isLight: Boolean,
    ): String? = engineProvider().carBuildSurahArtworkUrlForStyle(baseOverride, surahId, isLight)

    override fun carDownloadKey(reciterId: String, rewayatId: String, surahId: UShort): String =
        engineProvider().carDownloadKey(reciterId, rewayatId, surahId)

    override fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition =
        engineProvider().audioSetCarMode(enabled)

    override fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition =
        engineProvider().audioSetCarAyahLabel(label)

    override fun surah(number: UShort): SurahMeta? =
        runCatching { engineProvider().surah(number) }.getOrNull()

    override fun getReciter(id: String): FfiCatalogReciter? =
        runCatching { engineProvider().getReciter(id) }.getOrNull()

    override fun buildSurahAudioUrlFromServer(
        serverUrl: String,
        rewayatId: String,
        surah: UShort,
    ): String = engineProvider().buildSurahAudioUrlFromServer(serverUrl, rewayatId, surah)

    override fun listFavoriteSurahs(): List<FfiFavoriteSurah> =
        runCatching { engineProvider().listFavoriteSurahs() }.getOrDefault(emptyList())

    override fun isFavoriteSurah(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
    ): Boolean = runCatching {
        engineProvider().isFavoriteSurah(surahNumber, reciterId, rewayatId)
    }.getOrDefault(false)

    override fun toggleFavoriteSurah(
        surahNumber: UShort,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean = engineProvider().toggleFavoriteSurah(
        surahNumber = surahNumber,
        reciterId = reciterId,
        rewayatId = rewayatId,
        userRecitationId = userRecitationId,
        nowMs = nowMs,
    )

    override fun listDownloadedSurahs(): List<FfiDownloadedSurah> =
        runCatching { engineProvider().listDownloadedSurahs() }.getOrDefault(emptyList())

    override fun listUserUploads(): List<FfiUserUpload> =
        runCatching { engineProvider().listUserUploads() }.getOrDefault(emptyList())

    override fun listPlaylistTracks(playlistId: String): List<FfiPlaylistTrack> =
        runCatching { engineProvider().listPlaylistTracks(playlistId) }.getOrDefault(emptyList())

    override fun listListeningHistory(limit: UInt): List<FfiListeningHistoryEntry> =
        runCatching { engineProvider().listListeningHistory(limit) }.getOrDefault(emptyList())

    override fun translate(key: String): String =
        runCatching { engineProvider().translate(key) }.getOrDefault(key)

    override fun translateWith(key: String, params: List<FfiTranslationParam>): String =
        runCatching { engineProvider().translateWith(key, params) }.getOrDefault(key)

    override fun formatNumber(value: Long): String =
        runCatching { engineProvider().formatNumber(value) }.getOrDefault(value.toString())
}

/**
 * Resolves all 7 canonical [FfiCarPlayRequest] variants and custom car transport commands
 * against Rust [CarEnginePort] + [CarSnapshotStore] and dispatches directly to [PlayerBridge].
 */
class CarPlaybackExecutor(
    private val engine: CarEnginePort,
    private val snapshotStore: CarSnapshotStore,
    private val playerBridgeProvider: () -> PlayerBridge?,
    private val clockMs: () -> Long = System::currentTimeMillis,
    private val uploadsFilesDir: File? = null,
) {
    /** Executes a typed [FfiCarPlayRequest] returned by [CarBrowseTree] or [CarSearch]. */
    fun execute(request: FfiCarPlayRequest): Boolean {
        val player = playerBridgeProvider() ?: return false
        val executed = when (request) {
            is FfiCarPlayRequest.Surah -> playSurah(
                reciterId = request.reciterId,
                rewayatId = request.rewayatId,
                surahId = request.surahId,
                startAtSec = request.startAt,
                player = player,
            )

            is FfiCarPlayRequest.Playlist -> playPlaylist(
                playlistId = request.playlistId,
                isSystem = request.system,
                startIndex = request.startIndex?.toInt() ?: 0,
                player = player,
            )

            is FfiCarPlayRequest.Loved -> playLoved(
                shuffle = request.shuffle == true,
                startIndex = request.startIndex?.toInt() ?: 0,
                player = player,
            )

            is FfiCarPlayRequest.Downloads -> playDownloads(
                startIndex = request.startIndex?.toInt() ?: 0,
                player = player,
            )

            is FfiCarPlayRequest.Uploads -> playUploads(
                startIndex = request.startIndex?.toInt() ?: 0,
                player = player,
            )

            is FfiCarPlayRequest.Resume -> playResume(
                recitationId = request.recitationId,
                player = player,
            )

            FfiCarPlayRequest.Random -> playRandom(player)
        }
        if (executed) {
            snapshotStore.scheduleRefresh()
        }
        return executed
    }

    /** Cycles playback rate via Rust `carNextPlaybackRate` (`0.75 -> 1.0 -> 1.25 -> 1.5 -> 0.75`). */
    fun cyclePlaybackRate(): Float? {
        val player = playerBridgeProvider() ?: return null
        val current = player.uiState.value.playbackRate.toDouble()
        val next = engine.carNextPlaybackRate(current).toFloat()
        player.dispatch(AudioCommand.SetRate(next))
        return next
    }

    /** Cycles repeat mode via Rust `UnifiedAudioState`. */
    fun cycleRepeatMode(): Boolean {
        val player = playerBridgeProvider() ?: return false
        player.dispatch(AudioCommand.CycleRepeatMode)
        return true
    }

    /** Toggles Loved state for the currently playing recitation (catalog surah or user upload) via Rust `UserDb`. */
    fun toggleCurrentTrackLove(): Boolean? {
        val player = playerBridgeProvider() ?: return null
        val track = player.uiState.value.currentTrack ?: return null
        val uploadId = extractUploadId(track.id)
        if (uploadId != null) {
            val surahNumber = (track.surah?.takeIf { it in 1..114 } ?: 0).toUShort()
            val loved = engine.toggleFavoriteSurah(
                surahNumber = surahNumber,
                reciterId = track.reciterId,
                rewayatId = track.rewayahId,
                userRecitationId = uploadId,
                nowMs = clockMs(),
            )
            snapshotStore.scheduleRefresh()
            return loved
        }
        val surahId = track.surah?.takeIf { it in 1..114 }?.toUShort() ?: return null
        val loved = engine.toggleFavoriteSurah(
            surahNumber = surahId,
            reciterId = track.reciterId,
            rewayatId = track.rewayahId,
            userRecitationId = null,
            nowMs = clockMs(),
        )
        snapshotStore.scheduleRefresh()
        return loved
    }

    /** Returns whether the currently playing track (catalog surah or user upload) is loved in Rust `UserDb`. */
    fun isCurrentTrackLoved(): Boolean {
        val track = playerBridgeProvider()?.uiState?.value?.currentTrack ?: return false
        val uploadId = extractUploadId(track.id)
        if (uploadId != null) {
            return engine.listFavoriteSurahs().any { it.userRecitationId == uploadId }
        }
        val surahId = track.surah?.takeIf { it in 1..114 }?.toUShort() ?: return false
        return engine.isFavoriteSurah(
            surahNumber = surahId,
            reciterId = track.reciterId,
            rewayatId = track.rewayahId,
        )
    }

    private fun playSurah(
        reciterId: String,
        rewayatId: String,
        surahId: UShort,
        startAtSec: Double?,
        player: PlayerBridge,
    ): Boolean {
        val snapshot = snapshotStore.ensureLoaded()
        val resolvedReciterId = reciterId.ifBlank {
            snapshot?.topReciterId ?: snapshot?.reciters?.firstOrNull()?.id ?: return false
        }
        val reciter = engine.getReciter(resolvedReciterId) ?: return false
        val rewayah = reciter.rewayat.firstOrNull { it.id == rewayatId }
            ?: reciter.rewayat.firstOrNull { it.surahList.isEmpty() || surahId in it.surahList }
            ?: reciter.rewayat.firstOrNull()
            ?: return false

        val availableSurahs: List<UShort> = rewayah.surahList.ifEmpty {
            (1..114).map { it.toUShort() }
        }
        val orderedSurahs = if (surahId in availableSurahs) {
            val idx = availableSurahs.indexOf(surahId)
            availableSurahs.subList(idx, availableSurahs.size) + availableSurahs.subList(0, idx)
        } else {
            listOf(surahId)
        }

        val tracks = orderedSurahs.mapNotNull { sid ->
            buildCatalogTrack(reciter = reciter, rewayatId = rewayah.id, surahId = sid)
        }
        if (tracks.isEmpty()) return false

        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = 0,
                autoPlay = true,
            ),
        )
        if (startAtSec != null && startAtSec.isFinite() && startAtSec > 0.0) {
            player.dispatch(AudioCommand.SeekTo((startAtSec * 1000.0).toLong()))
        }
        return true
    }

    private fun playPlaylist(
        playlistId: String,
        isSystem: Boolean,
        startIndex: Int,
        player: PlayerBridge,
    ): Boolean {
        val snapshot = snapshotStore.ensureLoaded() ?: return false
        val tracks: List<AudioTrack> = if (isSystem) {
            val spec = snapshot.systemPlaylists.firstOrNull { it.id == playlistId } ?: return false
            val reciterId = snapshot.topReciterId ?: snapshot.reciters.firstOrNull()?.id ?: return false
            val reciter = engine.getReciter(reciterId) ?: return false
            spec.surahIds.mapNotNull { sid ->
                buildCatalogTrack(reciter = reciter, rewayatId = null, surahId = sid)
            }
        } else {
            val uploadsById by lazy {
                engine.listUserUploads()
                    .filter { it.localPath.isNotBlank() }
                    .associateBy { it.id }
            }
            engine.listPlaylistTracks(playlistId)
                .sortedBy { it.orderIndex }
                .mapNotNull { item ->
                    val uploadId = item.userRecitationId?.takeIf { it.isNotBlank() }
                    if (uploadId != null) {
                        uploadsById[uploadId]?.let(::buildUploadTrack)
                    } else {
                        val reciter = engine.getReciter(item.reciterId) ?: return@mapNotNull null
                        buildCatalogTrack(reciter = reciter, rewayatId = item.rewayatId, surahId = item.surahNumber)
                    }
                }
        }
        if (tracks.isEmpty()) return false
        val clampedIndex = startIndex.coerceIn(0, tracks.lastIndex)
        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = clampedIndex,
                autoPlay = true,
            ),
        )
        return true
    }

    private fun playLoved(shuffle: Boolean, startIndex: Int, player: PlayerBridge): Boolean {
        val favorites = engine.listFavoriteSurahs()
            .sortedByDescending { it.createdAtMs }
        val uploadsById by lazy {
            engine.listUserUploads()
                .filter { it.localPath.isNotBlank() }
                .associateBy { it.id }
        }
        val built = favorites.mapNotNull { fav ->
            val uploadId = fav.userRecitationId?.takeIf { it.isNotBlank() }
            if (uploadId != null) {
                uploadsById[uploadId]?.let(::buildUploadTrack)
            } else {
                val reciter = fav.reciterId?.let(engine::getReciter) ?: return@mapNotNull null
                buildCatalogTrack(reciter = reciter, rewayatId = fav.rewayatId, surahId = fav.surahNumber)
            }
        }
        if (built.isEmpty()) return false
        val tracks = if (shuffle) built.shuffled() else built
        val clamped = if (shuffle) 0 else startIndex.coerceIn(0, tracks.lastIndex)
        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = clamped,
                autoPlay = true,
            ),
        )
        return true
    }

    private fun playDownloads(startIndex: Int, player: PlayerBridge): Boolean {
        val tracks = engine.listDownloadedSurahs().mapNotNull { dl ->
            val reciter = engine.getReciter(dl.reciterId) ?: return@mapNotNull null
            buildCatalogTrack(
                reciter = reciter,
                rewayatId = dl.rewayatId,
                surahId = dl.surahNumber,
                localPath = dl.localPath,
            )
        }
        if (tracks.isEmpty()) return false
        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = startIndex.coerceIn(0, tracks.lastIndex),
                autoPlay = true,
            ),
        )
        return true
    }

    private fun playUploads(startIndex: Int, player: PlayerBridge): Boolean {
        val uploads = engine.listUserUploads().filter { it.localPath.isNotBlank() }
        if (uploads.isEmpty()) return false
        val tracks = uploads.map(::buildUploadTrack)
        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = startIndex.coerceIn(0, tracks.lastIndex),
                autoPlay = true,
            ),
        )
        return true
    }

    private fun buildUploadTrack(upload: FfiUserUpload): AudioTrack {
        val surahMeta = upload.surahNumber?.let(engine::surah)
        val reciterName = upload.reciterId?.let(engine::getReciter)?.name
        val resolvedFile = uploadsFilesDir?.let { resolveUploadAudioFile(it, upload.localPath) }
        val resolvedUrl = resolvedFile?.let { Uri.fromFile(it).toString() } ?: upload.localPath
        val resolvedLocalPath = resolvedFile?.absolutePath ?: upload.localPath
        return AudioTrack(
            id = UserUpload.trackIdFor(upload.id),
            source = AudioSourceKind.MAIN,
            title = upload.title?.takeIf { it.isNotBlank() }
                ?: surahMeta?.name
                ?: upload.originalFilename,
            subtitle = upload.rewayah?.takeIf { it.isNotBlank() } ?: "Upload",
            artist = reciterName ?: upload.rewayah ?: "",
            url = resolvedUrl,
            localPath = resolvedLocalPath,
            artworkUrl = upload.surahNumber?.let {
                CarArtworkProvider.uriFor(com.bayaan.core.ffi.FfiCarArtwork.Surah(it))?.toString()
            },
            durationMs = upload.durationMs?.toLong(),
            surah = upload.surahNumber?.toInt(),
            reciterId = upload.reciterId,
            rewayahId = upload.rewayah,
        )
    }

    private fun extractUploadId(trackId: String): String? = when {
        trackId.startsWith(UPLOAD_ID_PREFIX) ->
            trackId.removePrefix(UPLOAD_ID_PREFIX).takeIf { it.isNotBlank() }
        trackId.startsWith(LEGACY_UPLOAD_ID_PREFIX) ->
            trackId.removePrefix(LEGACY_UPLOAD_ID_PREFIX).takeIf { it.isNotBlank() }
        else -> null
    }

    private fun playResume(recitationId: String?, player: PlayerBridge): Boolean {
        if (recitationId.isNullOrBlank() && player.uiState.value.currentTrack != null) {
            player.dispatch(AudioCommand.Play)
            return true
        }
        val history = engine.listListeningHistory(20u)
        val matched = if (!recitationId.isNullOrBlank()) {
            history.firstOrNull {
                it.userRecitationId == recitationId || it.id == recitationId
            } ?: history.firstOrNull()
        } else {
            history.firstOrNull()
        } ?: return playRandom(player)

        if (matched.isUserUpload && !matched.userRecitationId.isNullOrBlank()) {
            val uploads = engine.listUserUploads().filter { it.localPath.isNotBlank() }
            val idx = uploads.indexOfFirst { it.id == matched.userRecitationId }
            if (idx >= 0) {
                playUploads(idx, player)
                if (matched.positionMs > 0uL) {
                    player.dispatch(AudioCommand.SeekTo(matched.positionMs.toLong()))
                }
                return true
            }
        }
        val surahId = matched.surahNumber ?: return playRandom(player)
        val startSec = if (matched.positionMs > 0uL) matched.positionMs.toDouble() / 1000.0 else null
        return playSurah(
            reciterId = matched.reciterId,
            rewayatId = matched.rewayatId.orEmpty(),
            surahId = surahId,
            startAtSec = startSec,
            player = player,
        )
    }

    private fun playRandom(player: PlayerBridge): Boolean {
        val snapshot = snapshotStore.ensureLoaded() ?: return false
        val reciters = snapshot.reciters.filter { it.rewayat.isNotEmpty() }
        if (reciters.isEmpty()) return false
        val picks = (0 until RANDOM_QUEUE_LENGTH).mapNotNull {
            val reciter = reciters.random()
            val rw = reciter.rewayat.random()
            val surahId = rw.surahIds.randomOrNull() ?: snapshot.surahOfTheDay
            val fullReciter = engine.getReciter(reciter.id) ?: return@mapNotNull null
            buildCatalogTrack(reciter = fullReciter, rewayatId = rw.id, surahId = surahId)
        }
        if (picks.isEmpty()) return false
        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = picks,
                startIndex = 0,
                autoPlay = true,
            ),
        )
        return true
    }

    private fun buildCatalogTrack(
        reciter: FfiCatalogReciter,
        rewayatId: String?,
        surahId: UShort,
        localPath: String? = null,
    ): AudioTrack? {
        val surah = engine.surah(surahId) ?: return null
        val rewayah = reciter.rewayat.firstOrNull {
            !rewayatId.isNullOrBlank() && it.id == rewayatId
        } ?: reciter.rewayat.firstOrNull {
            it.surahList.isEmpty() || surahId in it.surahList
        } ?: reciter.rewayat.firstOrNull() ?: return null

        val remoteUrl = runCatching {
            engine.buildSurahAudioUrlFromServer(rewayah.serverUrl, rewayah.id, surah.id)
        }.getOrElse {
            "${rewayah.serverUrl.trimEnd('/')}/${String.format(Locale.US, "%03d", surah.id.toInt())}.mp3"
        }

        return AudioTrack(
            id = "${reciter.id}-${rewayah.id}-${surah.id}",
            source = AudioSourceKind.MAIN,
            title = surah.name,
            subtitle = rewayah.displayName.ifBlank { surah.nameArabic },
            artist = reciter.name,
            url = remoteUrl,
            localPath = localPath,
            artworkUrl = CarArtworkProvider.uriFor(
                com.bayaan.core.ffi.FfiCarArtwork.Surah(surah.id),
            )?.toString() ?: engine.carBuildSurahArtworkUrl(
                baseOverride = snapshotStore.latestSnapshot?.surahArtworkBase,
                surahId = surah.id,
            ),
            surah = surah.id.toInt(),
            ayah = 1,
            reciterId = reciter.id,
            rewayahId = rewayah.id,
        )
    }

    companion object {
        private const val RANDOM_QUEUE_LENGTH: Int = 15
        private const val UPLOAD_ID_PREFIX: String = "upload-"
        private const val LEGACY_UPLOAD_ID_PREFIX: String = "upload:"
    }
}
