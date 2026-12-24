package com.bayaan.nativeapp.media.car

import android.content.Context
import android.net.Uri
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCarCoverageReport
import com.bayaan.core.ffi.FfiCarItem
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiCarVoiceMatch
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiRandomRecitationPick
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.models.SurahMeta
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.media.RemoteCapabilitiesMapper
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

    fun listCustomReciters(): List<FfiCustomReciter>

    fun listPlaylistTracks(playlistId: String): List<FfiPlaylistTrack>

    fun listListeningHistory(limit: UInt): List<FfiListeningHistoryEntry>

    fun recordListeningHistory(entry: FfiListeningHistoryEntry, incrementPlays: Boolean)
    fun removeListeningHistoryEntry(id: String)

    fun pickRandomRecitations(count: UInt, seed: Long): List<FfiRandomRecitationPick>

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

    override fun listCustomReciters(): List<FfiCustomReciter> =
        runCatching { engineProvider().listCustomReciters() }.getOrDefault(emptyList())

    override fun listPlaylistTracks(playlistId: String): List<FfiPlaylistTrack> =
        runCatching { engineProvider().listPlaylistTracks(playlistId) }.getOrDefault(emptyList())

    override fun listListeningHistory(limit: UInt): List<FfiListeningHistoryEntry> =
        runCatching { engineProvider().listListeningHistory(limit) }.getOrDefault(emptyList())

    override fun removeListeningHistoryEntry(id: String) {
        runCatching { engineProvider().removeListeningHistoryEntry(id) }
    }

    override fun recordListeningHistory(entry: FfiListeningHistoryEntry, incrementPlays: Boolean) {
        runCatching { engineProvider().recordListeningHistory(entry, incrementPlays) }
    }

    override fun pickRandomRecitations(count: UInt, seed: Long): List<FfiRandomRecitationPick> =
        runCatching { engineProvider().pickRandomRecitations(count, seed) }.getOrDefault(emptyList())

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
    /**
     * Executes a typed [FfiCarPlayRequest] returned by [CarBrowseTree] or [CarSearch].
     *
     * A [spoken] request names no row on a screen, so it plays the library as it is now. The cached
     * lists follow the library only while a car is connected, and Assistant also works without one.
     */
    fun execute(request: FfiCarPlayRequest, spoken: Boolean = false): Boolean {
        val player = playerBridgeProvider() ?: return false
        if (spoken) snapshotStore.refresh()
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

    /** Moves the playing track by [deltaMs], as the phone notification's 10-second buttons do. */
    fun seekBy(deltaMs: Long): Boolean {
        val player = playerBridgeProvider() ?: return false
        player.dispatch(AudioCommand.SeekBy(deltaMs))
        return true
    }

    /** Localized names of the notification's back and forward buttons. */
    fun skipButtonLabels(): Pair<String, String> {
        val seconds = engine.formatNumber(RemoteCapabilitiesMapper.LOCK_SCREEN_SEEK_INCREMENT_MS / 1_000L)
        val params = listOf(FfiTranslationParam("seconds", seconds))
        return engine.translateWith("player:a11y.skipBack", params) to
            engine.translateWith("player:a11y.skipForward", params)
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
            ?: fullest(reciter.rewayat.filter { it.holds(surahId) })
            ?: return false

        val availableSurahs: List<UShort> = rewayah.surahList.ifEmpty {
            (1..114).map { it.toUShort() }
        }
        val idx = availableSurahs.indexOf(surahId)
        if (idx < 0) return false
        val orderedSurahs = availableSurahs.subList(idx, availableSurahs.size) + availableSurahs.subList(0, idx)

        val tracks = orderedSurahs.mapNotNull { sid ->
            buildCatalogTrack(reciter = reciter, rewayatId = rewayah.id, surahId = sid)
        }
        // Read before the load, which writes its own history entry.
        val startPositionMs = startAtSec?.let { planned ->
            livePositionMs(player, reciter.id, setOf(rewayatId, rewayah.id), surahId)
                ?: planned.takeIf { it.isFinite() }?.let { (it * 1000.0).toLong() }
        }
        loadRows(tracks, startIndex = 0, player = player) ?: return false
        if (startPositionMs != null && startPositionMs > 0L) {
            player.dispatch(AudioCommand.SeekTo(startPositionMs))
        }
        return true
    }

    /**
     * Where the listener really is in a recitation. A row's own position dates from when the list
     * was built, so the player's position wins, then the saved one.
     */
    private fun livePositionMs(
        player: PlayerBridge,
        reciterId: String,
        rewayatIds: Set<String>,
        surahId: UShort,
    ): Long? {
        if (rewayatIds.any { loadedMainTrack(player).isRecitation(reciterId, it, surahId) }) {
            return player.uiState.value.positionMs
        }
        return engine.listListeningHistory(HISTORY_LIMIT).firstOrNull {
            !it.isUserUpload &&
                it.durationMs > 0uL &&
                it.reciterId == reciterId &&
                it.surahNumber == surahId &&
                it.rewayatId.orEmpty() in rewayatIds
        }?.positionMs?.toLong()
    }

    private fun loadedMainTrack(player: PlayerBridge): AudioTrack? =
        player.uiState.value.let { state ->
            state.currentTrack?.takeIf { state.activeSource == AudioSourceKind.MAIN }
        }

    private fun AudioTrack?.isRecitation(reciterId: String, rewayatId: String?, surahId: UShort?): Boolean =
        this != null &&
            extractUploadId(id) == null &&
            this.reciterId == reciterId &&
            rewayahId.orEmpty() == rewayatId.orEmpty() &&
            surah == surahId?.toInt()

    private fun playPlaylist(
        playlistId: String,
        isSystem: Boolean,
        startIndex: Int,
        player: PlayerBridge,
    ): Boolean {
        val (snapshot, rows) = shownList(if (isSystem) "system:$playlistId" else "playlist:$playlistId")
            ?: return false
        val tracks: List<AudioTrack?> = if (isSystem) {
            val reciter = snapshot.topReciterId?.let(engine::getReciter) ?: return false
            val surahIds = rows.map { it.id.substringAfterLast(':').toUShortOrNull() }
            val rewayah = topRewayah(snapshot, reciter, surahIds.filterNotNull()) ?: return false
            surahIds.map { sid ->
                sid?.let { buildCatalogTrack(reciter = reciter, rewayatId = rewayah.id, surahId = it) }
            }
        } else {
            val itemsByRowId = engine.listPlaylistTracks(playlistId).associateBy { "pl:$playlistId:${it.id}" }
            rows.map { row ->
                val item = itemsByRowId[row.id] ?: return@map null
                val reciter = engine.getReciter(item.reciterId) ?: return@map null
                buildCatalogTrack(reciter = reciter, rewayatId = item.rewayatId, surahId = item.surahNumber)
            }
        }
        return loadRows(tracks, startIndex, player) != null
    }

    private fun playLoved(shuffle: Boolean, startIndex: Int, player: PlayerBridge): Boolean {
        val (_, rows) = shownList("loved") ?: return false
        val tracks = rows.map { buildRowTrack(it.id, prefix = "loved:") }
        val started = if (shuffle) {
            loadRows(tracks.shuffled(), startIndex = 0, player = player)
        } else {
            loadRows(tracks, startIndex, player)
        }
        return started != null
    }

    private fun playDownloads(startIndex: Int, player: PlayerBridge): Boolean {
        val (_, rows) = shownList("downloads") ?: return false
        val localPathsByRowId = engine.listDownloadedSurahs()
            .associate { "download:${it.reciterId}:${it.rewayatId}:${it.surahNumber}" to it.localPath }
        val tracks = rows.map { row ->
            buildRowTrack(row.id, prefix = "download:", localPath = localPathsByRowId[row.id])
        }
        return loadRows(tracks, startIndex, player) != null
    }

    private fun playUploads(startIndex: Int, player: PlayerBridge): Boolean {
        val (_, rows) = shownList("uploads") ?: return false
        val uploadsByRowId = playableUploads().associateBy { "upload:${it.id}" }
        val tracks = rows.map { row -> uploadsByRowId[row.id]?.let(::buildUploadTrack) }
        val started = loadRows(tracks, startIndex, player) ?: return false
        uploadsByRowId["upload:${extractUploadId(started.id)}"]?.let { recordUploadPlayback(it, started) }
        return true
    }

    /** The player records catalog recitations itself; an upload's own entry is written by its caller. */
    private fun recordUploadPlayback(upload: FfiUserUpload, track: AudioTrack, positionMs: Long = 0L) {
        // The upgrade from the RN app stores the same upload under this id.
        val importedId = "upload:${upload.id}"
        if (track.id != importedId) engine.removeListeningHistoryEntry(importedId)
        engine.recordListeningHistory(
            entry = FfiListeningHistoryEntry(
                id = track.id,
                reciterId = upload.reciterId ?: upload.customReciterId ?: UPLOAD_RECITER_ID,
                rewayatId = upload.rewayah,
                surahNumber = upload.surahNumber?.takeIf { it.toInt() in 1..SURAH_COUNT },
                positionMs = positionMs.coerceAtLeast(0L).toULong(),
                durationMs = upload.durationMs ?: 0uL,
                isUserUpload = true,
                userRecitationId = upload.id,
                titleOverride = track.title,
                artistOverride = track.artist.ifBlank { null },
                playCount = 1u,
                updatedAtMs = clockMs(),
            ),
            incrementPlays = true,
        )
    }

    private fun playableUploads(): List<FfiUserUpload> =
        engine.listUserUploads().filter { it.localPath.isNotBlank() }

    /**
     * The rows of [listId] the car is showing, with the snapshot they belong to. Queues are built
     * from these rows, so a request's `startIndex` always names the row that was tapped even when
     * the library changed since the list was served.
     */
    private fun shownList(listId: String): Pair<FfiCarSnapshot, List<FfiCarItem>>? {
        fun rowsIn(snapshot: FfiCarSnapshot?): Pair<FfiCarSnapshot, List<FfiCarItem>>? {
            if (snapshot == null) return null
            val rows = snapshot.lists.firstOrNull { it.id == listId }?.items.orEmpty()
            return if (rows.isEmpty()) null else snapshot to rows
        }
        // A voice request can name a list that was still empty when the shown snapshot was built.
        return rowsIn(snapshotStore.ensureLoaded()) ?: rowsIn(snapshotStore.refresh())
    }

    /** Builds the track of a `<prefix><reciterId>:<rewayatId>:<surahId>` row. */
    private fun buildRowTrack(rowId: String, prefix: String, localPath: String? = null): AudioTrack? {
        val key = rowId.removePrefix(prefix)
        val surahId = key.substringAfterLast(':').toUShortOrNull() ?: return null
        val stream = key.substringBeforeLast(':')
        val reciter = engine.getReciter(stream.substringBefore(':')) ?: return null
        return buildCatalogTrack(
            reciter = reciter,
            rewayatId = stream.substringAfter(':', missingDelimiterValue = ""),
            surahId = surahId,
            localPath = localPath,
        )
    }

    /**
     * Queues [tracks], one per shown row; `null` marks a row that can no longer be played.
     * Returns the track that starts, or `null` when there is nothing to play.
     */
    private fun loadRows(tracks: List<AudioTrack?>, startIndex: Int, player: PlayerBridge): AudioTrack? {
        val queue = tracks.filterNotNull()
        if (queue.isEmpty()) return null
        val row = startIndex.takeIf { it in tracks.indices } ?: 0
        val droppedBeforeRow = tracks.take(row).count { it == null }
        val queueIndex = (row - droppedBeforeRow).coerceAtMost(queue.lastIndex)
        player.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = queue,
                startIndex = queueIndex,
                autoPlay = true,
            ),
        )
        return queue[queueIndex]
    }

    /**
     * The rewayah of the top reciter's system playlists: the one the snapshot names, whose surahs
     * its rows list. Without one that holds every surah of [shownSurahIds], as when the catalogue
     * has changed since, the one last listened to, else the fullest.
     */
    private fun topRewayah(
        snapshot: FfiCarSnapshot,
        reciter: FfiCatalogReciter,
        shownSurahIds: List<UShort>,
    ): FfiCatalogRewayahStream? {
        reciter.rewayat
            .firstOrNull { rw -> rw.id == snapshot.topRewayatId && shownSurahIds.all { rw.holds(it) } }
            ?.let { return it }
        val candidates = reciter.rewayat
            .filter { rw -> shownSurahIds.all { rw.holds(it) } }
            .ifEmpty { reciter.rewayat }
        // The snapshot's own recents come first: the live history may have moved on since it was built.
        val lastPlayed = snapshot.recents.firstOrNull { !it.isUserUpload }
            ?: engine.listListeningHistory(HISTORY_LIMIT).firstOrNull { !it.isUserUpload }
        val lastPlayedId = lastPlayed?.takeIf { it.reciterId == reciter.id }?.rewayatId
        return candidates.firstOrNull { it.id == lastPlayedId } ?: fullest(candidates)
    }

    private fun FfiCatalogRewayahStream.holds(surahId: UShort): Boolean =
        surahList.isEmpty() || surahId in surahList

    /** An empty `surahList` means all 114 surahs; the first rewayah wins a tie. */
    private fun fullest(rewayat: List<FfiCatalogRewayahStream>): FfiCatalogRewayahStream? =
        rewayat.maxByOrNull { if (it.surahList.isEmpty()) SURAH_COUNT else it.surahList.size }

    private fun buildUploadTrack(upload: FfiUserUpload): AudioTrack {
        val surahMeta = upload.surahNumber?.let(engine::surah)
        val reciterName = upload.reciterId?.let(engine::getReciter)?.name
            ?: upload.customReciterId?.let { id -> engine.listCustomReciters().firstOrNull { it.id == id }?.name }
        val resolvedFile = uploadsFilesDir?.let { resolveUploadAudioFile(it, upload.localPath) }
        val resolvedUrl = resolvedFile?.let { Uri.fromFile(it).toString() } ?: upload.localPath
        val resolvedLocalPath = resolvedFile?.absolutePath ?: upload.localPath
        return AudioTrack(
            id = UserUpload.trackIdFor(upload.id),
            source = AudioSourceKind.MAIN,
            title = UserUpload.fromFfi(upload).displayTitle(surahMeta?.name),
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

    /** Plays what the Resume card and Jump back in show, whatever else the player holds. */
    private fun playResume(recitationId: String?, player: PlayerBridge): Boolean {
        val uploadId = recitationId?.takeIf { it.isNotBlank() }
        val uploads = playableUploads()
        val loaded = loadedMainTrack(player)
        val entry = resumableEntry(uploadId, uploads)
        if (entry == null) {
            if (uploadId != null) {
                // Its card can outlive its history row: from the start then.
                val upload = uploads.firstOrNull { it.id == uploadId } ?: return false
                val isLoaded = loaded != null && extractUploadId(loaded.id) == uploadId
                return resumeUpload(upload, if (isLoaded) player.uiState.value.positionMs else 0L, player)
            }
            // With nothing remembered, what is already loaded is all there is to resume.
            if (loaded == null) return playRandom(player)
            player.dispatch(AudioCommand.Play)
            return true
        }

        if (entry.isUserUpload) {
            val upload = uploads.first { it.id == entry.userRecitationId }
            val isLoaded = loaded != null && extractUploadId(loaded.id) == upload.id
            if (isLoaded && uploadId == null) {
                player.dispatch(AudioCommand.Play)
                return true
            }
            return resumeUpload(
                upload = upload,
                positionMs = if (isLoaded) player.uiState.value.positionMs else entry.positionMs.toLong(),
                player = player,
            )
        }
        val surahId = entry.surahNumber ?: return false
        if (loaded.isRecitation(entry.reciterId, entry.rewayatId, surahId)) {
            player.dispatch(AudioCommand.Play)
            return true
        }
        return playSurah(
            reciterId = entry.reciterId,
            rewayatId = entry.rewayatId.orEmpty(),
            surahId = surahId,
            startAtSec = entry.positionMs.toDouble() / 1000.0,
            player = player,
        )
    }

    /**
     * The history entry a resume continues, by the rule of the snapshot's Jump back in list: any
     * catalog recitation, or an upload that still exists. With [uploadId], only that upload.
     */
    private fun resumableEntry(uploadId: String?, uploads: List<FfiUserUpload>): FfiListeningHistoryEntry? {
        val playableIds = uploads.mapTo(HashSet()) { it.id }
        return engine.listListeningHistory(HISTORY_LIMIT).firstOrNull { entry ->
            if (entry.isUserUpload) {
                val id = entry.userRecitationId
                id != null && id in playableIds && (uploadId == null || id == uploadId)
            } else {
                uploadId == null && (entry.surahNumber?.toInt() ?: 0) in 1..SURAH_COUNT
            }
        }
    }

    /** An upload resumes on its own, not with the rest of the Uploads list behind it. */
    private fun resumeUpload(upload: FfiUserUpload, positionMs: Long, player: PlayerBridge): Boolean {
        val track = loadRows(listOf(buildUploadTrack(upload)), startIndex = 0, player = player) ?: return false
        if (positionMs > 0L) player.dispatch(AudioCommand.SeekTo(positionMs))
        recordUploadPlayback(upload, track, positionMs)
        return true
    }

    /** The same weighted picks as the Home card on the phone. */
    private fun playRandom(player: PlayerBridge): Boolean {
        val tracks = engine.pickRandomRecitations(RANDOM_QUEUE_LENGTH, clockMs()).map { pick ->
            engine.getReciter(pick.reciterId)?.let { reciter ->
                buildCatalogTrack(reciter = reciter, rewayatId = pick.rewayatId, surahId = pick.surahId)
            }
        }
        return loadRows(tracks, startIndex = 0, player = player) != null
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
        } ?: fullest(reciter.rewayat.filter { it.holds(surahId) })
            ?: fullest(reciter.rewayat)
            ?: return null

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
        private const val RANDOM_QUEUE_LENGTH: UInt = 15u
        private const val SURAH_COUNT: Int = 114

        /** How much history the Rust snapshot reads. */
        private const val HISTORY_LIMIT: UInt = 500u

        /** Reciter id of history entries for uploads without a reciter, as on the Uploads screen. */
        private const val UPLOAD_RECITER_ID: String = "upload"
        private const val UPLOAD_ID_PREFIX: String = "upload-"
        private const val LEGACY_UPLOAD_ID_PREFIX: String = "upload:"
    }
}
