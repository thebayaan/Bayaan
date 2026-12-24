package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonArray

private const val MAX_ENTRIES = 10

private val searchJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
}

/** RN's `mushaf-search-history` key and entries, so a migrated history opens as it did. */
internal const val MUSHAF_SEARCH_HISTORY_KEY = "mushaf-search-history"

/** A place opened from the search. [type] is `surah`, `verse`, `page` or `juz`. */
@Serializable
internal data class MushafSearchHistoryEntry(
    val type: String,
    val label: String,
    val surahId: Int? = null,
    val page: Int? = null,
    /** Hafs verse number. */
    val verse: Int? = null,
    val juz: Int? = null,
    val timestamp: Long = 0L,
    /** Stored location of a verse opened in another [rewayah]. */
    val anchor: String? = null,
    val rewayah: String? = null,
    val flash: Flash? = null,
) {
    /** The words a text search matched, marked again when the entry is reopened. */
    @Serializable
    data class Flash(val verseKey: String, val positions: List<Int>)

    fun opensSamePlace(other: MushafSearchHistoryEntry): Boolean =
        copy(label = "", timestamp = 0L, flash = null) == other.copy(label = "", timestamp = 0L, flash = null)

    /** An entry in Hafs numbers says so beside another rewayah; the others already name theirs. */
    fun labelIn(shown: RewayahId, strings: BayaanStrings): String =
        if (type == "verse" && verse != null && anchor == null && shown != RewayahId.HAFS) {
            "$label · ${strings.rewayahShortName(RewayahId.HAFS)}"
        } else {
            label
        }

    val hafsAnchor: HafsAnchor?
        get() = when {
            anchor != null -> HafsAnchor.parse(anchor)
            surahId != null && verse != null -> HafsAnchor.parse("$surahId:$verse")
            else -> null
        }

    companion object {
        fun ofVerse(target: MushafVerseTarget, label: String, nowMs: Long): MushafSearchHistoryEntry {
            val unit = target.unit
            return MushafSearchHistoryEntry(
                type = "verse",
                label = label,
                surahId = target.verseKey.surah,
                verse = if (target.rewayah == RewayahId.HAFS) target.verseKey.ayah else null,
                timestamp = nowMs,
                anchor = if (target.rewayah == RewayahId.HAFS) null else unit?.anchorKey ?: target.verseKey.asKeyString(),
                rewayah = if (target.rewayah == RewayahId.HAFS) null else target.rewayah.canonicalSlug,
                flash = target.flashPositions.takeIf { it.isNotEmpty() }
                    ?.let { Flash(target.verseKey.asKeyString(), it.sorted()) },
            )
        }
    }
}

/** [entry] first, without an older entry for the same place. */
internal fun List<MushafSearchHistoryEntry>.withEntry(entry: MushafSearchHistoryEntry): List<MushafSearchHistoryEntry> =
    (listOf(entry) + filterNot { it.opensSamePlace(entry) }).take(MAX_ENTRIES)

/** Reads a stored history and drops the entries that cannot be read. */
internal fun decodeSearchHistory(raw: String?): List<MushafSearchHistoryEntry> = runCatching {
    searchJson.parseToJsonElement(raw.orEmpty()).jsonArray.mapNotNull {
        runCatching { searchJson.decodeFromJsonElement<MushafSearchHistoryEntry>(it) }.getOrNull()
    }
}.getOrDefault(emptyList())

internal fun encodeSearchHistory(entries: List<MushafSearchHistoryEntry>): String = searchJson.encodeToString(entries)
