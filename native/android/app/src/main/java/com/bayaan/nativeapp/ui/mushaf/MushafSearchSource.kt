package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.search.RustUniversalSearchGateway
import com.bayaan.nativeapp.ui.search.SearchQuranOutcome
import com.bayaan.nativeapp.ui.search.UniversalSearchGateway
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** The state of the text search for the query on screen. [shown] stays listed until new results come. */
internal sealed interface MushafTextSearch {
    val shown: SearchQuranOutcome

    data object Idle : MushafTextSearch {
        override val shown: SearchQuranOutcome = SearchQuranOutcome.None
    }

    data class Searching(override val shown: SearchQuranOutcome) : MushafTextSearch

    data class Done(override val shown: SearchQuranOutcome) : MushafTextSearch

    data object Failed : MushafTextSearch {
        override val shown: SearchQuranOutcome = SearchQuranOutcome.None
    }
}

/**
 * Whether the places a query names are listed. A root answer lists its words only, so a query that may be
 * a root holds them back until the search says it is something else.
 */
internal fun showsSearchCommands(state: MushafTextSearch, mayBeRoot: Boolean): Boolean = when (state) {
    is MushafTextSearch.Done -> state.shown !is SearchQuranOutcome.Root
    is MushafTextSearch.Searching -> !mayBeRoot
    MushafTextSearch.Idle, MushafTextSearch.Failed -> true
}

/** What the reader's search reads from Rust. */
internal class MushafSearchSource(
    private val repository: BayaanRepository,
    val gateway: UniversalSearchGateway,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    /** Null only in previews and tests without the app's engine. */
    private val engine: BayaanEngine?
        get() = (gateway as? RustUniversalSearchGateway)?.let { rust -> runCatching { rust.engine }.getOrNull() }

    fun isQuranQuery(query: String): Boolean =
        engine?.isQuranQuery(query) ?: query.any { Character.UnicodeBlock.of(it) == Character.UnicodeBlock.ARABIC }

    fun mayBeRootQuery(query: String): Boolean = engine?.mayBeRootQuery(query) ?: false

    /** Surahs by name, best match first. */
    suspend fun rankSurahs(query: String, surahs: List<SurahMeta>): List<SurahMeta> {
        val rust = engine ?: return surahs.filter {
            it.name.contains(query, ignoreCase = true) ||
                it.translatedNameEnglish.contains(query, ignoreCase = true) ||
                normalizeMushafQuery(it.nameArabic).contains(query)
        }
        val byId = surahs.associateBy { it.id }
        return withContext(ioDispatcher) { runCatching { rust.searchSurahs(query) }.getOrDefault(emptyList()) }
            .mapNotNull { byId[it.surahId.toInt()] }
    }

    /** The text or root search of a Quran query. Throws when the search index cannot be read. */
    suspend fun searchText(query: String): SearchQuranOutcome {
        val payload = gateway.searchUniversal(query)
        if (!payload.isQuranQuery) return SearchQuranOutcome.None
        if (payload.quranOutcome == SearchQuranOutcome.None) {
            // The universal search reports an index it could not open as "nothing found"; this one throws.
            engine?.let { rust -> withContext(ioDispatcher) { rust.searchQuranOutcome(query) } }
        }
        return payload.quranOutcome
    }

    suspend fun verseUnits(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> =
        if (rewayah == RewayahId.HAFS) {
            emptyList()
        } else {
            orDefault(emptyList()) { repository.rewayahVerseUnitsForSurah(rewayah, surah) }
        }

    /** [bookmarks] with the location and rewayah each was saved in, which the app model does not carry. */
    suspend fun savedVerses(bookmarks: List<Bookmark>): List<MushafSavedVerse> {
        val flat = engine?.let { rust ->
            withContext(ioDispatcher) { runCatching { rust.listFlatBookmarks() }.getOrNull() }
        }
        return flat?.mapNotNull { row ->
            HafsAnchor.parse(row.verseKey)?.let { MushafSavedVerse(row.id, it, row.rewayahId.toAppModel()) }
        } ?: bookmarks.map { MushafSavedVerse(it.id, HafsAnchor(it.verseKey.surah, it.verseKey.ayah), rewayah = null) }
    }
}

/** [block]'s value, or [default] when it fails; a cancelled coroutine stays cancelled. */
internal suspend fun <T> orDefault(default: T, block: suspend () -> T): T = try {
    block()
} catch (cancelled: CancellationException) {
    throw cancelled
} catch (_: Throwable) {
    default
}
