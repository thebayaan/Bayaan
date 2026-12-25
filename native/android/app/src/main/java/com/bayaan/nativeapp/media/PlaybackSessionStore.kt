package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.ui.reciters.resolveUploadRewayahId
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.util.Locale
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/** The main player's queue and where it stood, ready to be loaded again. */
data class PlaybackSession(
    val tracks: List<AudioTrack>,
    val index: Int,
    val positionMs: Long,
)

/** Where the saved queue stands. Kept apart from the queue so the periodic write stays small. */
data class PlaybackPlace(
    val trackId: String,
    val index: Int,
    val positionMs: Long,
    val durationMs: Long,
)

/** What [PlaybackSessionStore] needs from the user database and [BayaanRepository] does not offer. */
interface PlaybackHistorySource {
    suspend fun lastListened(): FfiListeningHistoryEntry?

    /** `null` when the uploads could not be read, which says nothing about a deleted upload. */
    suspend fun userUploads(): List<FfiUserUpload>?

    /** The catalogue id of the rewayah [upload] is tagged with by name; its verse timings use the id. */
    suspend fun uploadRewayahId(upload: FfiUserUpload): String? = upload.rewayah
}

/** [PlaybackHistorySource] over the live Rust engine. */
class EnginePlaybackHistorySource(
    private val ioDispatcher: CoroutineDispatcher,
    private val engineProvider: () -> BayaanEngine?,
) : PlaybackHistorySource {
    override suspend fun lastListened(): FfiListeningHistoryEntry? = withContext(ioDispatcher) {
        runCatching { engineProvider()?.lastListened() }.getOrNull()
    }

    override suspend fun userUploads(): List<FfiUserUpload>? = withContext(ioDispatcher) {
        runCatching { engineProvider()?.listUserUploads() }.getOrNull()
    }

    override suspend fun uploadRewayahId(upload: FfiUserUpload): String? = withContext(ioDispatcher) {
        val reciter = runCatching { upload.reciterId?.let { engineProvider()?.getReciter(it) } }.getOrNull()
        resolveUploadRewayahId(upload, reciter?.rewayat.orEmpty())
    }
}

/**
 * Keeps what the player must find again after the process ends: the main queue and its place, the
 * repeat mode, a running sleep timer and the ambient choice. The playback speed lives in the app
 * settings.
 *
 * The first launch after the upgrade from the React Native app reads that app's `player-store`.
 */
class PlaybackSessionStore(
    private val repository: BayaanRepository,
    private val ioDispatcher: CoroutineDispatcher,
    private val history: PlaybackHistorySource? = null,
) {
    // ── Queue & place ────────────────────────────────────────────────────────

    suspend fun saveQueue(tracks: List<AudioTrack>) {
        val json = withContext(ioDispatcher) { encodeTracks(tracks) }
        repository.setPreference(KEY_QUEUE, json)
    }

    suspend fun savePlace(place: PlaybackPlace) {
        repository.setPreference(
            KEY_PLACE,
            buildJsonObject {
                put("trackId", place.trackId)
                put("index", place.index)
                put("positionMs", place.positionMs)
                put("durationMs", place.durationMs)
            }.toString(),
        )
    }

    /** Forgets the queue. The blank value also keeps an old `player-store` queue from coming back. */
    suspend fun clearQueue() {
        repository.setPreference(KEY_QUEUE, "")
        repository.setPreference(KEY_PLACE, "")
    }

    /**
     * The session to restore: the saved queue, else the one the React Native app saved, else the
     * recording listened to last (`restoreSession.ts`).
     */
    suspend fun loadSession(): PlaybackSession? {
        val savedQueue = repository.getPreference(KEY_QUEUE)
        val saved = if (savedQueue != null) readSavedSession(savedQueue) else readReactNativeSession()
        return saved ?: sessionFromHistory()
    }

    private suspend fun readSavedSession(queueJson: String): PlaybackSession? {
        val tracks = withContext(ioDispatcher) { decodeTracks(queueJson) }
        if (tracks.isEmpty()) return null
        val place = decodePlace(repository.getPreference(KEY_PLACE))
        val index = when {
            place == null -> 0
            tracks.getOrNull(place.index)?.id == place.trackId -> place.index
            else -> tracks.indexOfFirst { it.id == place.trackId }.takeIf { it >= 0 } ?: 0
        }
        val placeIsCurrent = place != null && tracks[index].id == place.trackId
        val playable = makePlayable(tracks, index) ?: return null
        val current = playable.tracks[playable.index]
        val knownDuration = place?.durationMs?.takeIf { placeIsCurrent && it > 0L }
        return playable.copy(
            tracks = playable.tracks.replaceAt(
                playable.index,
                current.copy(durationMs = knownDuration ?: current.durationMs),
            ),
            positionMs = if (placeIsCurrent) place?.positionMs ?: 0L else 0L,
        )
    }

    /** Refreshes every address and drops deleted uploads; `null` when the current track is one. */
    private suspend fun makePlayable(tracks: List<AudioTrack>, index: Int): PlaybackSession? {
        val uploads = if (tracks.any { it.uploadId != null }) history?.userUploads() else null
        val uploadIds = uploads?.mapTo(mutableSetOf()) { it.id }
        val reciters = mutableMapOf<String, Reciter?>()
        val kept = mutableListOf<AudioTrack>()
        var keptIndex = -1
        tracks.forEachIndexed { i, track ->
            val uploadId = track.uploadId
            if (uploadId != null && uploadIds != null && uploadId !in uploadIds) return@forEachIndexed
            if (i == index) keptIndex = kept.size
            kept += if (uploadId != null) track else refreshAddress(track, reciters)
        }
        return if (keptIndex < 0) null else PlaybackSession(kept, keptIndex, positionMs = 0L)
    }

    /** A download may have been added or removed, and the catalogue may name another server. */
    private suspend fun refreshAddress(
        track: AudioTrack,
        reciters: MutableMap<String, Reciter?>,
    ): AudioTrack {
        val surah = track.surah ?: return track
        val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return track
        val reciter = reciters.getOrPut(reciterId) { attempt { repository.getReciter(reciterId) } }
        val fresh = if (reciter?.rewayat?.any { it.id == track.rewayahId } == true) {
            attempt { repository.buildSurahTrack(surah, reciterId, track.rewayahId) }
        } else {
            null
        }
        if (fresh != null) {
            return track.copy(url = fresh.url.ifBlank { track.url }, localPath = fresh.localPath)
        }
        return track.copy(
            localPath = attempt { repository.resolveLocalSurahPath(reciterId, track.rewayahId, surah) },
        )
    }

    private suspend fun sessionFromHistory(): PlaybackSession? {
        val source = history ?: return null
        val entry = source.lastListened() ?: return null
        val positionMs = entry.positionMs.toLong()
        val durationMs = entry.durationMs.toLong()
        val resumeMs = positionMs.takeIf { durationMs <= 0L || it < durationMs - FINISHED_MARGIN_MS } ?: 0L
        val knownDuration = durationMs.takeIf { it > 0L }

        if (entry.isUserUpload) {
            val upload = source.userUploads()?.firstOrNull { it.id == entry.userRecitationId } ?: return null
            val track = uploadTrack(upload, title = entry.titleOverride, artist = entry.artistOverride)
            return PlaybackSession(
                tracks = listOf(track.copy(durationMs = track.durationMs ?: knownDuration)),
                index = 0,
                positionMs = resumeMs,
            )
        }

        val surah = entry.surahNumber?.toInt() ?: return null
        val rewayat = attempt { repository.getReciter(entry.reciterId) }?.rewayat.orEmpty()
        val rewayah = rewayat.firstOrNull { it.id == entry.rewayatId }
            ?: rewayat.firstOrNull { surah in it.surahList }
            ?: return null
        val surahs = rewayah.surahList.distinct().sorted()
        val start = surahs.indexOf(surah)
        val ordered = if (start >= 0) surahs.drop(start) + surahs.take(start) else listOf(surah)
        val tracks = ordered.mapNotNull { id ->
            attempt { repository.buildSurahTrack(id, entry.reciterId, rewayah.id) }
        }
        if (tracks.firstOrNull()?.surah != surah) return null
        return PlaybackSession(
            tracks = tracks.replaceAt(0, tracks[0].copy(durationMs = knownDuration)),
            index = 0,
            positionMs = resumeMs,
        )
    }

    // ── React Native `player-store` ──────────────────────────────────────────

    private suspend fun reactNativeState(): JsonObject? {
        val root = parseObject(repository.getPreference(KEY_REACT_NATIVE_PLAYER)) ?: return null
        return root["state"] as? JsonObject ?: root
    }

    private suspend fun readReactNativeSession(): PlaybackSession? {
        val state = reactNativeState() ?: return null
        val queue = state["queue"] as? JsonObject ?: return null
        val rawTracks = queue["tracks"] as? JsonArray ?: return null
        val currentIndex = queue["currentIndex"].primitive()?.intOrNull ?: 0
        val uploads = if (rawTracks.any { (it as? JsonObject)?.get("isUserUpload").primitive()?.booleanOrNull == true }) {
            history?.userUploads()
        } else {
            null
        }

        val tracks = mutableListOf<AudioTrack>()
        var index = -1
        rawTracks.forEachIndexed { i, element ->
            val track = (element as? JsonObject)?.let { reactNativeTrack(it, uploads) } ?: return@forEachIndexed
            if (i == currentIndex) index = tracks.size
            tracks += track
        }
        if (index < 0) return null
        val playable = makePlayable(tracks, index) ?: return null
        val current = playable.tracks[playable.index]

        val playback = state["playback"] as? JsonObject
        var positionMs = playback?.get("position").secondsToMs()
        var durationMs = playback?.get("duration").secondsToMs()
        if (positionMs <= 0L) {
            // Some builds saved 0:00 while the recent card still held the real place.
            val recent = history?.lastListened()
            if (recent != null && !recent.isUserUpload &&
                recent.reciterId == current.reciterId &&
                recent.surahNumber?.toInt() == current.surah &&
                recent.rewayatId.orEmpty() == current.rewayahId.orEmpty() &&
                recent.positionMs > 0UL && recent.positionMs < recent.durationMs
            ) {
                positionMs = recent.positionMs.toLong()
                durationMs = recent.durationMs.toLong()
            }
        }
        return playable.copy(
            tracks = playable.tracks.replaceAt(
                playable.index,
                current.copy(durationMs = durationMs.takeIf { it > 0L } ?: current.durationMs),
            ),
            positionMs = positionMs,
        )
    }

    private suspend fun reactNativeTrack(raw: JsonObject, uploads: List<FfiUserUpload>?): AudioTrack? {
        val url = raw.text("url").orEmpty()
        val title = raw.text("title").orEmpty()
        val artist = raw.text("artist").orEmpty()
        val surah = raw["surahId"].primitive()?.contentOrNull?.toIntOrNull()?.takeIf { it in 1..114 }
        val reciterId = raw.text("reciterId")?.takeIf { it.isNotBlank() }
        val rewayatId = raw.text("rewayatId")?.takeIf { it.isNotBlank() }

        val uploadId = raw.text("userRecitationId")?.takeIf { it.isNotBlank() }
        if (raw["isUserUpload"].primitive()?.booleanOrNull == true && uploadId != null) {
            val upload = uploads?.firstOrNull { it.id == uploadId }
            if (upload != null) return uploadTrack(upload, title = title, artist = artist)
            return AudioTrack(
                id = UserUpload.trackIdFor(uploadId),
                source = AudioSourceKind.MAIN,
                title = title,
                subtitle = "",
                artist = artist,
                url = url,
                surah = surah,
                reciterId = reciterId,
                rewayahId = rewayatId,
            )
        }

        if (surah == null || reciterId == null) return null
        val built = attempt { repository.buildSurahTrack(surah, reciterId, rewayatId) }
        if (built != null && built.url.isNotBlank() && (rewayatId == null || built.rewayahId == rewayatId)) {
            return built
        }
        if (url.isBlank()) return null
        return AudioTrack(
            id = "$reciterId:${rewayatId.orEmpty()}:${String.format(Locale.US, "%03d", surah)}",
            source = AudioSourceKind.MAIN,
            title = title,
            subtitle = "",
            artist = artist,
            url = url,
            artworkUrl = raw.text("artwork"),
            surah = surah,
            ayah = 1,
            reciterId = reciterId,
            rewayahId = rewayatId,
        )
    }

    // ── Repeat mode ──────────────────────────────────────────────────────────

    suspend fun saveRepeatMode(mode: RepeatMode) {
        if (mode != RepeatMode.AYAH_RANGE) repository.setPreference(KEY_REPEAT_MODE, mode.name)
    }

    suspend fun repeatMode(): RepeatMode {
        val saved = repository.getPreference(KEY_REPEAT_MODE)
        if (!saved.isNullOrBlank()) {
            return RepeatMode.entries.firstOrNull { it.name == saved && it != RepeatMode.AYAH_RANGE }
                ?: RepeatMode.OFF
        }
        return when ((reactNativeState()?.get("settings") as? JsonObject)?.text("repeatMode")) {
            "queue" -> RepeatMode.ALL
            "track" -> RepeatMode.ONE
            else -> RepeatMode.OFF
        }
    }

    // ── Sleep timer ──────────────────────────────────────────────────────────

    /** Saves when the timer ends (wall clock), or that none is running. */
    suspend fun saveSleepTimerEnd(endAtMs: Long?) {
        repository.setPreference(KEY_SLEEP_TIMER_END, endAtMs?.toString().orEmpty())
    }

    suspend fun sleepTimerEndMs(): Long? {
        val saved = repository.getPreference(KEY_SLEEP_TIMER_END)
        if (saved != null) return saved.toLongOrNull()
        return (reactNativeState()?.get("settings") as? JsonObject)
            ?.get("sleepTimerEnd").primitive()?.doubleOrNull?.toLong()
    }

    // ── Ambient sound (the React Native `ambient-store` key and shape) ───────

    suspend fun saveAmbient(sound: AmbientSound?, volume: Float) {
        repository.setPreference(
            KEY_AMBIENT,
            buildJsonObject {
                put(
                    "state",
                    buildJsonObject {
                        put("currentSound", sound?.id)
                        put("volume", volume)
                    },
                )
                put("version", 0)
            }.toString(),
        )
    }

    /** The saved sound and volume, or `null` when the user has not chosen any yet. */
    suspend fun ambient(): Pair<AmbientSound?, Float>? {
        val root = parseObject(repository.getPreference(KEY_AMBIENT)) ?: return null
        val state = root["state"] as? JsonObject ?: root
        val volume = state["volume"].primitive()?.doubleOrNull?.toFloat()?.takeIf { it.isFinite() }
        return AmbientSound.fromId(state.text("currentSound")) to
            (volume ?: AmbientSound.DEFAULT_VOLUME).coerceIn(0f, 1f)
    }

    private suspend fun uploadTrack(upload: FfiUserUpload, title: String?, artist: String?): AudioTrack = AudioTrack(
        id = UserUpload.trackIdFor(upload.id),
        source = AudioSourceKind.MAIN,
        title = title?.takeIf { it.isNotBlank() }
            ?: upload.title?.takeIf { it.isNotBlank() }
            ?: upload.originalFilename,
        subtitle = upload.rewayah.orEmpty(),
        artist = artist.orEmpty(),
        // Resolved against the uploads folder when it is loaded.
        url = upload.localPath,
        durationMs = upload.durationMs?.toLong(),
        surah = upload.surahNumber?.toInt(),
        reciterId = upload.reciterId,
        rewayahId = history?.uploadRewayahId(upload) ?: upload.rewayah,
    )

    private inline fun <T> attempt(block: () -> T): T? = try {
        block()
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (_: Throwable) {
        null
    }

    companion object {
        /** "Clear cache" deletes this key (`CLEAR_PLAYER_CACHE_STORAGE_KEYS`). */
        const val KEY_QUEUE: String = "bayaan.mainPlayerSession.v1"
        const val KEY_PLACE: String = "bayaan.mainPlayerSession.place.v1"
        const val KEY_REPEAT_MODE: String = "android.player.repeat_mode"
        const val KEY_SLEEP_TIMER_END: String = "android.player.sleep_timer_end_ms"
        const val KEY_AMBIENT: String = "ambient-store"
        const val KEY_REACT_NATIVE_PLAYER: String = "player-store"

        /** A recording this close to its end counts as finished and starts over. */
        private const val FINISHED_MARGIN_MS: Long = 5_000L

        private fun encodeTracks(tracks: List<AudioTrack>): String = buildJsonArray {
            for (track in tracks) {
                add(
                    buildJsonObject {
                        put("id", track.id)
                        put("title", track.title)
                        put("subtitle", track.subtitle)
                        put("artist", track.artist)
                        put("url", track.url)
                        put("localPath", track.localPath)
                        put("artworkUrl", track.artworkUrl)
                        put("durationMs", track.durationMs)
                        put("surah", track.surah)
                        put("ayah", track.ayah)
                        put("reciterId", track.reciterId)
                        put("rewayahId", track.rewayahId)
                    },
                )
            }
        }.toString()

        private fun decodeTracks(json: String): List<AudioTrack> {
            val array = runCatching { Json.parseToJsonElement(json) as? JsonArray }.getOrNull() ?: return emptyList()
            return array.mapNotNull { element ->
                val raw = element as? JsonObject ?: return@mapNotNull null
                AudioTrack(
                    id = raw.text("id") ?: return@mapNotNull null,
                    source = AudioSourceKind.MAIN,
                    title = raw.text("title").orEmpty(),
                    subtitle = raw.text("subtitle").orEmpty(),
                    artist = raw.text("artist").orEmpty(),
                    url = raw.text("url").orEmpty(),
                    localPath = raw.text("localPath"),
                    artworkUrl = raw.text("artworkUrl"),
                    durationMs = raw["durationMs"].primitive()?.longOrNull,
                    surah = raw["surah"].primitive()?.intOrNull,
                    ayah = raw["ayah"].primitive()?.intOrNull,
                    reciterId = raw.text("reciterId"),
                    rewayahId = raw.text("rewayahId"),
                )
            }
        }

        private fun decodePlace(json: String?): PlaybackPlace? {
            val raw = parseObject(json) ?: return null
            return PlaybackPlace(
                trackId = raw.text("trackId") ?: return null,
                index = raw["index"].primitive()?.intOrNull ?: 0,
                positionMs = raw["positionMs"].primitive()?.longOrNull?.coerceAtLeast(0L) ?: 0L,
                durationMs = raw["durationMs"].primitive()?.longOrNull?.coerceAtLeast(0L) ?: 0L,
            )
        }

        internal fun parseObject(json: String?): JsonObject? {
            if (json.isNullOrBlank()) return null
            return runCatching { Json.parseToJsonElement(json) as? JsonObject }.getOrNull()
        }

        internal fun JsonElement?.primitive(): JsonPrimitive? = this as? JsonPrimitive

        internal fun JsonObject.text(key: String): String? =
            this[key].primitive()?.takeIf { it.isString }?.contentOrNull

        private fun JsonElement?.secondsToMs(): Long =
            primitive()?.doubleOrNull?.takeIf { it.isFinite() && it > 0.0 }?.let { (it * 1_000.0).toLong() } ?: 0L

        private fun <T> List<T>.replaceAt(index: Int, value: T): List<T> =
            toMutableList().also { it[index] = value }
    }
}
