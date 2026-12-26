package com.bayaan.nativeapp.widget

import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionState
import com.bayaan.core.ffi.FfiWidgetBayaanNowMode
import com.bayaan.core.ffi.FfiWidgetTasbeehEntry
import org.json.JSONArray
import org.json.JSONObject

// ── Wire Models (100% Hydrated from Rust FFI JSON / Bundle) ───────────────────

data class WidgetTrack(
    val surahId: Int,
    val surahName: String,
    val reciterId: String,
    val reciterName: String,
    val rewayatId: String?,
    val artworkFile: String?,
    val isUserUpload: Boolean,
)

data class WidgetNowPlaying(
    val track: WidgetTrack,
    val isPlaying: Boolean,
    val positionSec: Double,
    val durationSec: Double,
    val rate: Double,
)

data class WidgetReciter(
    val id: String,
    val name: String,
    val artworkFile: String?,
)

data class WidgetLastRead(
    val page: Int,
    val surahId: Int,
    val surahName: String,
    val juz: Int,
    val openingText: String,
)

data class WidgetTasbeehEntry(
    val count: Int,
    val target: Int,
    val day: String,
) {
    fun toFfi(): FfiWidgetTasbeehEntry = FfiWidgetTasbeehEntry(
        count = count.coerceAtLeast(0).toUInt(),
        target = target.coerceAtLeast(1).toUInt(),
        day = day,
    )
}

data class WidgetAdhkarPlayback(
    val superId: String,
    val dhikrId: String,
    val isPlaying: Boolean,
)

data class WidgetSnapshot(
    val version: Int,
    val generatedAt: Long,
    val theme: String,
    val nowPlaying: WidgetNowPlaying?,
    val upNext: List<WidgetTrack>,
    val recent: List<WidgetTrack>,
    val defaultReciter: WidgetReciter?,
    val reciterRecents: Map<String, List<WidgetTrack>>,
    val lastRead: WidgetLastRead?,
    val tasbeeh: Map<String, WidgetTasbeehEntry>,
    val adhkar: WidgetAdhkarPlayback? = null,
)

data class WidgetShelfItem(
    val surahId: Int,
    val surahName: String,
    val reciterId: String,
    val reciterName: String,
    val rewayatId: String?,
    val itemId: String?,
)

data class WidgetPlaylist(
    val id: String,
    val name: String,
    val itemCount: Int,
    val items: List<WidgetShelfItem>,
)

data class WidgetSpotlightReciter(
    val id: String,
    val name: String,
    val artworkFile: String,
    val surahIds: List<Int>,
)

data class WidgetContent(
    val generatedAt: Long,
    val downloads: List<WidgetShelfItem>,
    val downloadCount: Int,
    val playlists: List<WidgetPlaylist>,
    val spotlight: List<WidgetSpotlightReciter>,
    val sleepTimerEndsAt: Long?,
) {
    fun playlist(id: String): WidgetPlaylist? = playlists.firstOrNull { it.id == id }
}

data class CatalogReciter(
    val id: String,
    val name: String,
    val artworkFile: String,
)

data class CatalogDhikr(
    val id: String,
    val arabic: String,
    val translation: String?,
    val repeatCount: Int,
)

data class CatalogLibrarySource(
    val id: String,
    val title: String,
)

data class WidgetCatalog(
    val reciters: List<CatalogReciter>,
    val adhkar: List<CatalogDhikr>,
    val surahDefaults: List<Int> = WidgetConfigJson.QUICK_SURAH_DEFAULT_IDS,
    val sleepMinuteOptions: List<Int> = WidgetConfigJson.BEDTIME_MINUTES,
    val ambientOptions: List<String> = WidgetConfigJson.AMBIENT_SOUNDS,
    val librarySources: List<CatalogLibrarySource> = emptyList(),
) {
    fun reciter(id: String?): CatalogReciter? = id?.let { wanted -> reciters.firstOrNull { it.id == wanted } }
    fun dhikr(id: String): CatalogDhikr? = adhkar.firstOrNull { it.id == id }
}

data class WidgetAyahView(
    val key: String,
    val surahId: Int,
    val ayah: Int,
    val surahName: String,
    val arabic: String,
    val translation: String,
    val reference: String,
    val deepLink: String,
)

data class WidgetSurahInfo(
    val id: Int,
    val name: String,
    val nameArabic: String,
    val translatedName: String,
    val qcfGlyph: String,
    val artworkFile: String,
)

data class WidgetSituationalCache(
    val localYmd: String,
    val surahOfTheDay: Int,
    val ayahOfTheDay: WidgetAyahView?,
    val spotlightReciter: WidgetSpotlightReciter?,
    val adhkarPeriod: FfiWidgetAdhkarPeriodKind,
    val adhkarSuperId: String,
    val adhkarSessionDay: String,
    val bayaanNowMode: FfiWidgetBayaanNowMode,
    val recentTracks: List<WidgetTrack>,
    val recentIsSuggestion: Boolean,
    val quickSurahDefaults: List<Int>,
    val bedtimeDefaultSurahId: Int,
    val bedtimeDefaultMinutes: Int,
    val bedtimeSleepActive: Boolean,
    val bedtimeSleepEndsAtMs: Long?,
)

data class WidgetSessionDhikrItem(
    val id: String,
    val arabic: String,
    val translation: String?,
    val repeatCount: Int,
    val audioFile: String?,
    val mediumText: String,
    val mediumCut: Boolean,
    val largeText: String,
    val largeCut: Boolean,
)

data class WidgetAdhkarPeriodView(
    val period: FfiWidgetAdhkarPeriodKind,
    val superId: String,
    val title: String,
    val arabicTitle: String,
    val items: List<WidgetSessionDhikrItem>,
    /** Short adhkar the 2x2 widget rotates through, one a day. */
    val featuredIds: List<String> = emptyList(),
) {
    val periodWire: String
        get() = if (period == FfiWidgetAdhkarPeriodKind.MORNING) "morning" else "evening"
}

// ── Per-Instance Configuration DTOs (`config.<appWidgetId>`) ──────────────────

data class QuickSurahConfig(val surahIds: List<Int>, val reciterId: String?)
data class PinnedReciterConfig(val reciterId: String?)
data class TasbeehConfig(val dhikrId: String)
data class LibraryShelfConfig(val sourceId: String)
data class BedtimeConfig(val surahId: Int, val reciterId: String?, val minutes: Int, val ambient: String?)

// ── Pinned Reciter & Library Shelf Instance Projections ───────────────────────

data class PinnedReciterRow(val surahId: Int, val rewayatId: String?)

sealed interface PinnedReciterViewState {
    data class Ready(
        val id: String,
        val name: String,
        val artworkFile: String?,
        val rows: List<PinnedReciterRow>,
    ) : PinnedReciterViewState

    data object Unavailable : PinnedReciterViewState
    data object Unset : PinnedReciterViewState
}

sealed interface LibraryShelfViewState {
    data class Downloads(val items: List<WidgetShelfItem>, val count: Int) : LibraryShelfViewState
    data class Playlist(val playlist: WidgetPlaylist) : LibraryShelfViewState
    data object PlaylistUnavailable : LibraryShelfViewState
    data object NoContent : LibraryShelfViewState
}

// ── Ephemeral 60-second Optimistic Playback Override ──────────────────────────

data class PlaybackOverride(val isPlaying: Boolean, val at: Long)

data class EffectivePlayback(val isPlaying: Boolean, val remainingWallSec: Double)

object PlaybackOverrideState {
    /** Matches Rust `WIDGET_COMMAND_MAX_AGE_MS` (60 s). */
    const val OVERRIDE_TTL_MS: Long = 60_000L

    fun encodeOverride(override: PlaybackOverride): String =
        JSONObject().put("isPlaying", override.isPlaying).put("at", override.at).toString()

    fun decodeOverride(json: String?): PlaybackOverride? = try {
        if (json.isNullOrBlank()) null else JSONObject(json).let {
            PlaybackOverride(it.getBoolean("isPlaying"), it.getLong("at"))
        }
    } catch (_: Exception) {
        null
    }

    private fun safeRate(rate: Double): Double = if (rate > 0.0 && rate.isFinite()) rate else 1.0

    /**
     * Applies the 60s optimistic widget tap override when newer than [generatedAt] and still
     * within [OVERRIDE_TTL_MS], and stops once [nowMs] passes the computed track end.
     */
    fun effective(
        np: WidgetNowPlaying,
        generatedAt: Long,
        override: PlaybackOverride?,
        nowMs: Long,
    ): EffectivePlayback {
        val rate = safeRate(np.rate)
        val duration = maxOf(np.durationSec, 0.0)
        fun positionAt(t: Long): Double {
            val advanced = if (np.isPlaying) np.positionSec + (t - generatedAt) / 1000.0 * rate else np.positionSec
            return advanced.coerceIn(0.0, duration)
        }
        val applied = override?.takeIf { it.at > generatedAt && nowMs - it.at <= OVERRIDE_TTL_MS }
        val playing = applied?.isPlaying ?: np.isPlaying
        val anchorMs = applied?.at ?: generatedAt
        val anchorPos = if (applied != null) positionAt(applied.at) else np.positionSec.coerceIn(0.0, duration)
        val remainingAtAnchor = (duration - anchorPos) / rate
        val elapsed = if (playing) maxOf(0L, nowMs - anchorMs) / 1000.0 else 0.0
        val remaining = maxOf(0.0, remainingAtAnchor - elapsed)
        val ended = playing && remaining <= 0.0
        return EffectivePlayback(playing && !ended, remaining)
    }

    /** Currently playing track after override and end-of-track checks; null when paused/stopped. */
    fun playingTrack(snapshot: WidgetSnapshot?, override: PlaybackOverride?, nowMs: Long): WidgetTrack? {
        val np = snapshot?.nowPlaying ?: return null
        return if (effective(np, snapshot.generatedAt, override, nowMs).isPlaying) np.track else null
    }

    /** Track end timestamp from the snapshot alone (used by `BayaanNowTrackEndWorker`). */
    fun trackEndMs(snapshot: WidgetSnapshot?): Long? {
        val np = snapshot?.nowPlaying ?: return null
        if (!np.isPlaying) return null
        val rate = safeRate(np.rate)
        val remainingMs = ((np.durationSec - np.positionSec).coerceAtLeast(0.0) / rate * 1000.0).toLong()
        return snapshot.generatedAt + remainingMs
    }

    /** True when the snapshot track is actively playing at [nowMs] (ignoring local override). */
    fun playingAt(snapshot: WidgetSnapshot?, nowMs: Long): Boolean {
        val endMs = trackEndMs(snapshot) ?: return false
        return nowMs < endMs
    }

    /** A null [reciterId] matches any reciter (default-reciter tiles). */
    fun matches(track: WidgetTrack?, surahId: Int, reciterId: String?): Boolean =
        track != null && track.surahId == surahId && (reciterId == null || track.reciterId == reciterId)
}

// ── Decoders & Encoders for Rust Wire JSON & RN v2 Upgrade Config Compatibility ──

object WidgetConfigJson {
    const val DOWNLOADS_SOURCE_ID = "downloads"
    const val PLAYLIST_SOURCE_PREFIX = "playlist:"

    /** Canonical defaults matching Rust `WIDGET_QUICK_SURAH_DEFAULTS`: Al-Kahf, Ya-Sin, Al-Mulk, Al-Waqi'ah. */
    val QUICK_SURAH_DEFAULT_IDS = listOf(18, 36, 67, 56)

    /** Canonical default dhikr matching `origin/develop`: سُبْحَانَ اللَّهِ وَبِحَمْدِهِ (100x). */
    const val DEFAULT_DHIKR_ID = "91"

    /** Canonical bedtime defaults matching Rust `WIDGET_BEDTIME_DEFAULT_*`. */
    const val DEFAULT_BEDTIME_SURAH = 67
    const val DEFAULT_BEDTIME_MINUTES = 30
    val BEDTIME_MINUTES = listOf(15, 30, 45, 60)
    val AMBIENT_SOUNDS = listOf("rain", "forest", "ocean", "stream", "thunder", "fireplace", "wind")
    val DEFAULT_BEDTIME = BedtimeConfig(DEFAULT_BEDTIME_SURAH, null, DEFAULT_BEDTIME_MINUTES, null)

    /** Popular surahs fallback for pinned reciter with no reciter-specific recents. */
    val PINNED_RECITER_POPULAR_SURAHS = listOf(1, 36, 67)

    private fun parse(json: String?): JSONObject? = try {
        json?.takeIf { it.isNotBlank() }?.let { JSONObject(it) }
    } catch (_: Exception) {
        null
    }

    private fun JSONObject.stringOrNull(key: String): String? =
        if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotEmpty() }

    fun decodeQuickSurah(json: String?): QuickSurahConfig {
        val o = parse(json)
        val arr = o?.optJSONArray("surahIds")
        val ids = QUICK_SURAH_DEFAULT_IDS.indices.map { i ->
            arr?.optInt(i, 0)?.takeIf { it in 1..114 } ?: QUICK_SURAH_DEFAULT_IDS[i]
        }
        return QuickSurahConfig(ids, o?.stringOrNull("reciterId"))
    }

    fun encode(c: QuickSurahConfig): String =
        JSONObject()
            .put("surahIds", JSONArray(c.surahIds))
            .put("reciterId", c.reciterId ?: JSONObject.NULL)
            .toString()

    fun decodePinnedReciter(json: String?): PinnedReciterConfig =
        PinnedReciterConfig(parse(json)?.stringOrNull("reciterId"))

    fun encode(c: PinnedReciterConfig): String =
        JSONObject().put("reciterId", c.reciterId ?: JSONObject.NULL).toString()

    fun decodeTasbeeh(json: String?): TasbeehConfig =
        TasbeehConfig(parse(json)?.stringOrNull("dhikrId") ?: DEFAULT_DHIKR_ID)

    fun encode(c: TasbeehConfig): String =
        JSONObject().put("dhikrId", c.dhikrId).toString()

    fun decodeLibraryShelf(json: String?): LibraryShelfConfig =
        LibraryShelfConfig(parse(json)?.stringOrNull("sourceId") ?: DOWNLOADS_SOURCE_ID)

    fun encode(c: LibraryShelfConfig): String =
        JSONObject().put("sourceId", c.sourceId).toString()

    fun decodeBedtime(json: String?): BedtimeConfig {
        val o = parse(json) ?: return DEFAULT_BEDTIME
        val surah = o.optInt("surahId", DEFAULT_BEDTIME_SURAH).takeIf { it in 1..114 } ?: DEFAULT_BEDTIME_SURAH
        val minutes = o.optInt("minutes", DEFAULT_BEDTIME_MINUTES).takeIf { it in BEDTIME_MINUTES } ?: DEFAULT_BEDTIME_MINUTES
        val ambient = o.stringOrNull("ambient")?.takeIf { it in AMBIENT_SOUNDS }
        return BedtimeConfig(surah, o.stringOrNull("reciterId"), minutes, ambient)
    }

    fun encode(c: BedtimeConfig): String =
        JSONObject()
            .put("surahId", c.surahId)
            .put("reciterId", c.reciterId ?: JSONObject.NULL)
            .put("minutes", c.minutes)
            .put("ambient", c.ambient ?: JSONObject.NULL)
            .toString()

    fun ambientLabel(sound: String?): String =
        sound?.takeIf { it.isNotBlank() && !it.equals("off", ignoreCase = true) }
            ?.replaceFirstChar { it.uppercase() }
            ?: "Off"
}

object WidgetWireModels {
    const val SCHEMA_VERSION = 1

    private fun JSONObject.stringOrNull(key: String): String? =
        if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotEmpty() }

    private fun JSONArray.objects(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }
    private fun JSONArray.ints(): List<Int> = (0 until length()).map { getInt(it) }
    private fun JSONArray.strings(): List<String> = (0 until length()).map { getString(it) }

    private fun decodeTrack(o: JSONObject): WidgetTrack = WidgetTrack(
        surahId = o.getInt("surahId"),
        surahName = o.getString("surahName"),
        reciterId = o.getString("reciterId"),
        reciterName = o.getString("reciterName"),
        rewayatId = o.stringOrNull("rewayatId"),
        artworkFile = o.stringOrNull("artworkFile"),
        isUserUpload = o.optBoolean("isUserUpload", false),
    )

    private fun encodeTrack(t: WidgetTrack): JSONObject = JSONObject()
        .put("surahId", t.surahId)
        .put("surahName", t.surahName)
        .put("reciterId", t.reciterId)
        .put("reciterName", t.reciterName)
        .put("rewayatId", t.rewayatId ?: JSONObject.NULL)
        .put("artworkFile", t.artworkFile ?: JSONObject.NULL)
        .put("isUserUpload", t.isUserUpload)

    private fun decodeTracks(o: JSONObject, key: String): List<WidgetTrack> {
        val arr = o.optJSONArray(key) ?: return emptyList()
        return arr.objects().map(::decodeTrack)
    }

    private fun decodeShelfItem(o: JSONObject): WidgetShelfItem = WidgetShelfItem(
        surahId = o.getInt("surahId"),
        surahName = o.getString("surahName"),
        reciterId = o.getString("reciterId"),
        reciterName = o.getString("reciterName"),
        rewayatId = o.stringOrNull("rewayatId"),
        itemId = o.stringOrNull("itemId"),
    )

    /** Decodes Rust-generated `snapshot.json` v1. */
    fun decodeSnapshot(json: String?): WidgetSnapshot? = try {
        if (json.isNullOrBlank()) null else {
            val o = JSONObject(json)
            if (o.optInt("version", -1) != SCHEMA_VERSION) null else {
                val np = if (!o.has("nowPlaying") || o.isNull("nowPlaying")) {
                    null
                } else {
                    o.getJSONObject("nowPlaying").let {
                        WidgetNowPlaying(
                            track = decodeTrack(it.getJSONObject("track")),
                            isPlaying = it.getBoolean("isPlaying"),
                            positionSec = it.getDouble("positionSec"),
                            durationSec = it.getDouble("durationSec"),
                            rate = it.getDouble("rate"),
                        )
                    }
                }
                val dr = if (!o.has("defaultReciter") || o.isNull("defaultReciter")) {
                    null
                } else {
                    o.getJSONObject("defaultReciter").let {
                        WidgetReciter(it.getString("id"), it.getString("name"), it.stringOrNull("artworkFile"))
                    }
                }
                val lr = if (!o.has("lastRead") || o.isNull("lastRead")) {
                    null
                } else {
                    o.getJSONObject("lastRead").let {
                        WidgetLastRead(
                            page = it.getInt("page"),
                            surahId = it.getInt("surahId"),
                            surahName = it.getString("surahName"),
                            juz = it.getInt("juz"),
                            openingText = it.optString("openingText", ""),
                        )
                    }
                }
                val ad = if (!o.has("adhkar") || o.isNull("adhkar")) {
                    null
                } else {
                    o.getJSONObject("adhkar").let {
                        WidgetAdhkarPlayback(it.getString("superId"), it.getString("dhikrId"), it.getBoolean("isPlaying"))
                    }
                }
                val rr = o.optJSONObject("reciterRecents")
                val reciterRecents = buildMap {
                    if (rr != null) {
                        val keys = rr.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            put(k, decodeTracks(rr, k))
                        }
                    }
                }
                val tb = o.optJSONObject("tasbeeh")
                val tasbeeh = buildMap {
                    if (tb != null) {
                        val keys = tb.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            val entry = tb.getJSONObject(k)
                            put(k, WidgetTasbeehEntry(entry.getInt("count"), entry.getInt("target"), entry.getString("day")))
                        }
                    }
                }
                WidgetSnapshot(
                    version = SCHEMA_VERSION,
                    generatedAt = o.getLong("generatedAt"),
                    theme = o.optString("theme", "system"),
                    nowPlaying = np,
                    upNext = decodeTracks(o, "upNext"),
                    recent = decodeTracks(o, "recent"),
                    defaultReciter = dr,
                    reciterRecents = reciterRecents,
                    lastRead = lr,
                    tasbeeh = tasbeeh,
                    adhkar = ad,
                )
            }
        }
    } catch (_: Exception) {
        null
    }

    /** Decodes Rust-generated `content.json` v1. */
    fun decodeContent(json: String?): WidgetContent? = try {
        if (json.isNullOrBlank()) null else {
            val o = JSONObject(json)
            if (o.optInt("version", -1) != SCHEMA_VERSION) null else {
                WidgetContent(
                    generatedAt = o.getLong("generatedAt"),
                    downloads = o.optJSONArray("downloads")?.objects()?.map(::decodeShelfItem).orEmpty(),
                    downloadCount = o.optInt("downloadCount", 0),
                    playlists = o.optJSONArray("playlists")?.objects()?.map { p ->
                        WidgetPlaylist(
                            id = p.getString("id"),
                            name = p.getString("name"),
                            itemCount = p.getInt("itemCount"),
                            items = p.optJSONArray("items")?.objects()?.map(::decodeShelfItem).orEmpty(),
                        )
                    }.orEmpty(),
                    spotlight = o.optJSONArray("spotlight")?.objects()?.map { s ->
                        WidgetSpotlightReciter(
                            id = s.getString("id"),
                            name = s.getString("name"),
                            artworkFile = s.getString("artworkFile"),
                            surahIds = s.optJSONArray("surahIds")?.ints().orEmpty(),
                        )
                    }.orEmpty(),
                    sleepTimerEndsAt = if (!o.has("sleepTimerEndsAt") || o.isNull("sleepTimerEndsAt")) {
                        null
                    } else {
                        o.getLong("sleepTimerEndsAt")
                    },
                )
            }
        }
    } catch (_: Exception) {
        null
    }

    /** Decodes Rust-generated `catalog.json` v1. */
    fun decodeCatalog(json: String?): WidgetCatalog? = try {
        if (json.isNullOrBlank()) null else {
            val o = JSONObject(json)
            if (o.optInt("version", -1) != SCHEMA_VERSION) null else {
                WidgetCatalog(
                    reciters = o.optJSONArray("reciters")?.objects()?.map {
                        CatalogReciter(it.getString("id"), it.getString("name"), it.getString("artworkFile"))
                    }.orEmpty(),
                    adhkar = o.optJSONArray("adhkar")?.objects()?.map {
                        CatalogDhikr(
                            id = it.getString("id"),
                            arabic = WidgetDhikrText.tasbeehDisplayText(it.getString("arabic")),
                            translation = WidgetDhikrText.tasbeehTranslation(it.stringOrNull("translation")),
                            repeatCount = it.getInt("repeatCount"),
                        )
                    }.orEmpty(),
                    surahDefaults = o.optJSONArray("surahDefaults")?.ints()?.takeIf { it.isNotEmpty() }
                        ?: WidgetConfigJson.QUICK_SURAH_DEFAULT_IDS,
                    sleepMinuteOptions = o.optJSONArray("sleepMinuteOptions")?.ints()?.takeIf { it.isNotEmpty() }
                        ?: WidgetConfigJson.BEDTIME_MINUTES,
                    ambientOptions = o.optJSONArray("ambientOptions")?.strings()?.filter { it != "off" }
                        ?.takeIf { it.isNotEmpty() }
                        ?: WidgetConfigJson.AMBIENT_SOUNDS,
                    librarySources = o.optJSONArray("librarySources")?.objects()?.map {
                        CatalogLibrarySource(it.getString("id"), it.getString("title"))
                    }.orEmpty(),
                )
            }
        }
    } catch (_: Exception) {
        null
    }

    fun encodeSituational(s: WidgetSituationalCache): String {
        val root = JSONObject()
            .put("localYmd", s.localYmd)
            .put("surahOfTheDay", s.surahOfTheDay)
            .put("adhkarPeriod", if (s.adhkarPeriod == FfiWidgetAdhkarPeriodKind.MORNING) "morning" else "evening")
            .put("adhkarSuperId", s.adhkarSuperId)
            .put("adhkarSessionDay", s.adhkarSessionDay)
            .put("bayaanNowMode", s.bayaanNowMode.name)
            .put("recentIsSuggestion", s.recentIsSuggestion)
            .put("quickSurahDefaults", JSONArray(s.quickSurahDefaults))
            .put("bedtimeDefaultSurahId", s.bedtimeDefaultSurahId)
            .put("bedtimeDefaultMinutes", s.bedtimeDefaultMinutes)
            .put("bedtimeSleepActive", s.bedtimeSleepActive)
            .put("bedtimeSleepEndsAtMs", s.bedtimeSleepEndsAtMs ?: JSONObject.NULL)

        root.put(
            "ayahOfTheDay",
            s.ayahOfTheDay?.let { a ->
                JSONObject()
                    .put("key", a.key)
                    .put("surahId", a.surahId)
                    .put("ayah", a.ayah)
                    .put("surahName", a.surahName)
                    .put("arabic", a.arabic)
                    .put("translation", a.translation)
                    .put("reference", a.reference)
                    .put("deepLink", a.deepLink)
            } ?: JSONObject.NULL,
        )
        root.put(
            "spotlightReciter",
            s.spotlightReciter?.let { r ->
                JSONObject()
                    .put("id", r.id)
                    .put("name", r.name)
                    .put("artworkFile", r.artworkFile)
                    .put("surahIds", JSONArray(r.surahIds))
            } ?: JSONObject.NULL,
        )
        val recentArr = JSONArray()
        s.recentTracks.forEach { recentArr.put(encodeTrack(it)) }
        root.put("recentTracks", recentArr)
        return root.toString()
    }

    fun decodeSituational(json: String?): WidgetSituationalCache? = try {
        if (json.isNullOrBlank()) null else {
            val o = JSONObject(json)
            val ayah = if (!o.has("ayahOfTheDay") || o.isNull("ayahOfTheDay")) {
                null
            } else {
                o.getJSONObject("ayahOfTheDay").let { a ->
                    WidgetAyahView(
                        key = a.getString("key"),
                        surahId = a.getInt("surahId"),
                        ayah = a.getInt("ayah"),
                        surahName = a.getString("surahName"),
                        arabic = a.getString("arabic"),
                        translation = a.getString("translation"),
                        reference = a.getString("reference"),
                        deepLink = a.getString("deepLink"),
                    )
                }
            }
            val spotlight = if (!o.has("spotlightReciter") || o.isNull("spotlightReciter")) {
                null
            } else {
                o.getJSONObject("spotlightReciter").let { r ->
                    WidgetSpotlightReciter(
                        id = r.getString("id"),
                        name = r.getString("name"),
                        artworkFile = r.getString("artworkFile"),
                        surahIds = r.optJSONArray("surahIds")?.ints().orEmpty(),
                    )
                }
            }
            val period = if (o.optString("adhkarPeriod", "morning") == "morning") {
                FfiWidgetAdhkarPeriodKind.MORNING
            } else {
                FfiWidgetAdhkarPeriodKind.EVENING
            }
            val mode = runCatching {
                FfiWidgetBayaanNowMode.valueOf(o.optString("bayaanNowMode", "LISTENING"))
            }.getOrDefault(FfiWidgetBayaanNowMode.LISTENING)
            WidgetSituationalCache(
                localYmd = o.getString("localYmd"),
                surahOfTheDay = o.optInt("surahOfTheDay", 1),
                ayahOfTheDay = ayah,
                spotlightReciter = spotlight,
                adhkarPeriod = period,
                adhkarSuperId = o.optString("adhkarSuperId", "morning-adhkar"),
                adhkarSessionDay = o.optString("adhkarSessionDay", o.getString("localYmd")),
                bayaanNowMode = mode,
                recentTracks = decodeTracks(o, "recentTracks"),
                recentIsSuggestion = o.optBoolean("recentIsSuggestion", false),
                quickSurahDefaults = o.optJSONArray("quickSurahDefaults")?.ints()?.takeIf { it.isNotEmpty() }
                    ?: WidgetConfigJson.QUICK_SURAH_DEFAULT_IDS,
                bedtimeDefaultSurahId = o.optInt("bedtimeDefaultSurahId", WidgetConfigJson.DEFAULT_BEDTIME_SURAH),
                bedtimeDefaultMinutes = o.optInt("bedtimeDefaultMinutes", WidgetConfigJson.DEFAULT_BEDTIME_MINUTES),
                bedtimeSleepActive = o.optBoolean("bedtimeSleepActive", false),
                bedtimeSleepEndsAtMs = if (!o.has("bedtimeSleepEndsAtMs") || o.isNull("bedtimeSleepEndsAtMs")) {
                    null
                } else {
                    o.getLong("bedtimeSleepEndsAtMs")
                },
            )
        }
    } catch (_: Exception) {
        null
    }

    fun encodeAdhkarPeriod(view: WidgetAdhkarPeriodView): String {
        val itemsArr = JSONArray()
        for (item in view.items) {
            itemsArr.put(
                JSONObject()
                    .put("id", item.id)
                    .put("arabic", item.arabic)
                    .put("translation", item.translation ?: JSONObject.NULL)
                    .put("repeatCount", item.repeatCount)
                    .put("audioFile", item.audioFile ?: JSONObject.NULL)
                    .put("mediumText", item.mediumText)
                    .put("mediumCut", item.mediumCut)
                    .put("largeText", item.largeText)
                    .put("largeCut", item.largeCut),
            )
        }
        return JSONObject()
            .put("period", view.periodWire)
            .put("superId", view.superId)
            .put("title", view.title)
            .put("arabicTitle", view.arabicTitle)
            .put("items", itemsArr)
            .put("featuredIds", JSONArray(view.featuredIds))
            .toString()
    }

    fun decodeAdhkarPeriod(json: String?): WidgetAdhkarPeriodView? = try {
        if (json.isNullOrBlank()) null else {
            val o = JSONObject(json)
            val period = if (o.optString("period", "morning") == "morning") {
                FfiWidgetAdhkarPeriodKind.MORNING
            } else {
                FfiWidgetAdhkarPeriodKind.EVENING
            }
            val items = o.optJSONArray("items")?.objects()?.map { item ->
                WidgetSessionDhikrItem(
                    id = item.getString("id"),
                    arabic = item.getString("arabic"),
                    translation = item.stringOrNull("translation"),
                    repeatCount = item.optInt("repeatCount", 1).coerceAtLeast(1),
                    audioFile = item.stringOrNull("audioFile"),
                    mediumText = item.getString("mediumText"),
                    mediumCut = item.optBoolean("mediumCut", false),
                    largeText = item.getString("largeText"),
                    largeCut = item.optBoolean("largeCut", false),
                )
            }.orEmpty()
            WidgetAdhkarPeriodView(
                period = period,
                superId = o.getString("superId"),
                title = o.getString("title"),
                arabicTitle = o.optString("arabicTitle", ""),
                items = items,
                featuredIds = o.optJSONArray("featuredIds")
                    ?.let { ids -> (0 until ids.length()).map { ids.getString(it) } }
                    .orEmpty(),
            )
        }
    } catch (_: Exception) {
        null
    }

    fun encodeAdhkarSession(state: FfiWidgetAdhkarSessionState): String = JSONObject()
        .put("period", if (state.period == FfiWidgetAdhkarPeriodKind.MORNING) "morning" else "evening")
        .put("day", state.day)
        .put("index", state.index.toInt())
        .put("remaining", state.remaining.toInt())
        .put("completed", state.completed)
        .put("startedAtMs", state.startedAtMs ?: JSONObject.NULL)
        .toString()

    fun decodeAdhkarSession(json: String?): FfiWidgetAdhkarSessionState? = try {
        if (json.isNullOrBlank()) null else {
            val o = JSONObject(json)
            val period = if (o.optString("period", "morning") == "morning") {
                FfiWidgetAdhkarPeriodKind.MORNING
            } else {
                FfiWidgetAdhkarPeriodKind.EVENING
            }
            FfiWidgetAdhkarSessionState(
                period = period,
                day = o.getString("day"),
                index = o.getInt("index").coerceAtLeast(0).toUInt(),
                remaining = o.getInt("remaining").coerceAtLeast(0).toUInt(),
                completed = o.getBoolean("completed"),
                startedAtMs = if (!o.has("startedAtMs") || o.isNull("startedAtMs")) null else o.getLong("startedAtMs"),
            )
        }
    } catch (_: Exception) {
        null
    }

    /** Projects per-instance `PinnedReciterConfig` against Rust-hydrated catalog + snapshot. */
    fun projectPinnedReciter(
        config: PinnedReciterConfig,
        catalog: WidgetCatalog?,
        snapshot: WidgetSnapshot?,
    ): PinnedReciterViewState {
        val configured = config.reciterId
        val (id, name, file) = if (configured != null) {
            val r = catalog?.reciter(configured) ?: return PinnedReciterViewState.Unavailable
            Triple(r.id, r.name, r.artworkFile)
        } else {
            val d = snapshot?.defaultReciter ?: return PinnedReciterViewState.Unset
            Triple(d.id, d.name, catalog?.reciter(d.id)?.artworkFile ?: d.artworkFile)
        }
        val recents = snapshot?.reciterRecents?.get(id).orEmpty()
            .filter { it.surahId in 1..114 }
            .take(3)
            .map { PinnedReciterRow(it.surahId, it.rewayatId) }
        val rows = recents.ifEmpty {
            WidgetConfigJson.PINNED_RECITER_POPULAR_SURAHS.map { PinnedReciterRow(it, null) }
        }
        return PinnedReciterViewState.Ready(id = id, name = name, artworkFile = file, rows = rows)
    }

    /** Projects per-instance `LibraryShelfConfig` against Rust-hydrated `WidgetContent`. */
    fun projectLibraryShelf(
        sourceId: String?,
        content: WidgetContent?,
    ): LibraryShelfViewState {
        val c = content ?: return LibraryShelfViewState.NoContent
        if (sourceId.isNullOrBlank() || !sourceId.startsWith(WidgetConfigJson.PLAYLIST_SOURCE_PREFIX)) {
            return LibraryShelfViewState.Downloads(c.downloads, c.downloadCount)
        }
        val playlistId = sourceId.removePrefix(WidgetConfigJson.PLAYLIST_SOURCE_PREFIX)
        return c.playlist(playlistId)?.let { LibraryShelfViewState.Playlist(it) }
            ?: LibraryShelfViewState.PlaylistUnavailable
    }
}
