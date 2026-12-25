package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.RustQuranMetadata
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/** The key and JSON form of React Native's `recentPages`, which the user-data migration imports. */
internal const val KEY_RECENT_READS = "mushaf.recentPages"
private const val MAX_RECENT_READS = 10

/** A place the reader left, and may return to (`mushafSettingsStore.ts` `recentPages`). */
@Immutable
data class MushafRecentRead(
    val surahId: Int,
    val page: Int,
    val timestamp: Long,
)

internal fun parseRecentReads(raw: String?): List<MushafRecentRead> {
    if (raw.isNullOrBlank()) return emptyList()
    return runCatching {
        Json.parseToJsonElement(raw).jsonArray.mapNotNull { element ->
            val entry = element as? JsonObject ?: return@mapNotNull null
            val surah = (entry["surahId"] as? JsonPrimitive)?.intOrNull ?: return@mapNotNull null
            val page = (entry["page"] as? JsonPrimitive)?.intOrNull ?: return@mapNotNull null
            if (surah !in 1..114 || page !in 1..604) return@mapNotNull null
            MushafRecentRead(surah, page, (entry["timestamp"] as? JsonPrimitive)?.longOrNull ?: 0L)
        }
    }.getOrDefault(emptyList()).distinctBy { it.page }.take(MAX_RECENT_READS)
}

internal fun List<MushafRecentRead>.toRecentReadsJson(): String = buildJsonArray {
    for (read in this@toRecentReadsJson) {
        add(
            buildJsonObject {
                put("surahId", read.surahId)
                put("page", read.page)
                put("timestamp", read.timestamp)
            },
        )
    }
}.toString()

/** A page turn moves the place being read. */
internal fun List<MushafRecentRead>.withPlaceMovedTo(place: MushafRecentRead): List<MushafRecentRead> =
    listOf(place) + drop(1).filter { it.page != place.page }

/** A jump leaves the old place in the list; a place already on that page comes back to the front. */
internal fun List<MushafRecentRead>.withNewPlace(place: MushafRecentRead): List<MushafRecentRead> =
    if (firstOrNull()?.page == place.page) {
        this
    } else {
        (listOf(place) + filter { it.page != place.page }).take(MAX_RECENT_READS)
    }

internal fun List<MushafRecentRead>.withResumed(index: Int, now: Long): List<MushafRecentRead> {
    val read = getOrNull(index) ?: return this
    return listOf(read.copy(timestamp = now)) + filterIndexed { at, _ -> at != index }
}

/**
 * The surah saved with the last-read page, when that is [page] and the surah starts there. A page on which
 * several surahs start would otherwise name the last of them (`main.tsx` `askedSurah`).
 */
internal fun lastReadSurahStartingOn(engine: BayaanEngine, page: Int): Int? = runCatching {
    engine.getMushafSessionState()
        ?.takeIf { it.page.toInt() == page }
        ?.lastVerseKey?.surah?.toInt()
        ?.takeIf { surah -> RustQuranMetadata.surahs.any { it.id == surah && it.startPage == page } }
}.getOrNull()
