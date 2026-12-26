package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBuiltSurahList
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal suspend fun loadReciterHydration(
    eng: BayaanEngine,
    reciterId: String,
    shouldReadPrefs: Boolean,
    initialRewayatId: String?,
    initialSurahId: Int?,
): ReciterHydrationPayload = withContext(Dispatchers.IO) {
    val resolved = runCatching {
        eng.getReciter(reciterId) ?: eng.getReciterBySlug(reciterId)
    }.getOrNull()

    val allSurahs = runCatching { eng.surahs().map { it.toAppSurahMeta() } }
        .getOrDefault(emptyList())
        .associateBy { it.id }

    val palettes = allSurahs.keys.associateWith { id ->
        runCatching { eng.meshPaletteForSurah(id.toUShort()).colors }.getOrDefault(emptyList())
    }

    var loadedListView: Boolean? = null
    var loadedSortMode: String? = null
    if (shouldReadPrefs) {
        val savedView = runCatching { eng.getPreference(PREF_RECITER_VIEW_MODE) }.getOrNull()
        val savedSort = runCatching { eng.getPreference(PREF_RECITER_SORT_OPTION) }.getOrNull()
        if (savedView != null) loadedListView = savedView != "card"
        if (savedSort != null) {
            loadedSortMode = when (savedSort.lowercase(Locale.ROOT)) {
                "desc" -> FfiSurahSortMode.DESC.name
                "revelation", "rev" -> FfiSurahSortMode.REVELATION.name
                else -> FfiSurahSortMode.ASC.name
            }
        }
    }

    if (resolved != null) {
        val streams = runCatching { eng.sortReciterRewayatForProfile(resolved.id) }
            .getOrNull()
            ?.takeIf { it.isNotEmpty() }
            ?: resolved.rewayat
        val fav = runCatching { eng.isFavoriteReciter(resolved.id) }.getOrDefault(false)
        val loved = readLovedSurahKeys(eng, resolved.id).orEmpty()
        val downloaded = runCatching {
            eng.downloadsForReciterSorted(resolved.id)
                .map { "${it.surahNumber}:${it.rewayatId}" }
                .toSet()
        }.getOrDefault(emptySet())
        val reciterUploads = runCatching {
            eng.listUserUploadsByReciter(resolved.id)
        }.getOrDefault(emptyList())

        val savedRewayahPref = readReciterRewayahPreference(eng, resolved.id)

        val initialTab = computeInitialTabIndex(
            streams = streams,
            catalogRewayat = resolved.rewayat,
            initialRewayatId = initialRewayatId,
            initialSurahId = initialSurahId,
            savedRewayahPref = savedRewayahPref,
        )

        ReciterHydrationPayload(
            resolved = resolved,
            streams = streams,
            allSurahs = allSurahs,
            palettes = palettes,
            loadedListView = loadedListView,
            loadedSortMode = loadedSortMode,
            isFavorite = fav,
            lovedKeys = loved,
            downloadedKeys = downloaded,
            uploads = reciterUploads,
            initialTab = initialTab,
        )
    } else {
        ReciterHydrationPayload(
            resolved = null,
            streams = emptyList(),
            allSurahs = allSurahs,
            palettes = palettes,
            loadedListView = loadedListView,
            loadedSortMode = loadedSortMode,
            isFavorite = false,
            lovedKeys = emptySet(),
            downloadedKeys = emptySet(),
            uploads = emptyList(),
            initialTab = 1,
        )
    }
}

internal suspend fun buildReciterSurahs(
    eng: BayaanEngine,
    stream: FfiCatalogRewayahStream,
    filterLoved: Boolean,
    lovedSnapshot: Set<String>,
    trimmed: String,
    listViewSnapshot: Boolean,
    sortSnapshot: FfiSurahSortMode,
    cols: UInt,
): Pair<FfiBuiltSurahList?, List<Int>> = withContext(Dispatchers.IO) {
    val baseIds = stream.surahList.map { it.toInt() }.let { ids ->
        if (filterLoved) {
            ids.filter { sid ->
                "$sid:${stream.id}" in lovedSnapshot || "$sid:" in lovedSnapshot
            }
        } else {
            ids
        }
    }
    val baseSet = baseIds.toSet()

    if (trimmed.isNotEmpty()) {
        val rankedHits = runCatching { eng.searchSurahs(trimmed, null, null) }
            .getOrDefault(emptyList())
            .map { it.surahId.toInt() }
            .filter { it in baseSet }
        val builtSearch = runCatching {
            eng.buildSurahListItemsPreservingOrder(
                surahIds = rankedHits.map { it.toUShort() },
                isListView = listViewSnapshot,
                numColumns = cols,
                juzHeaders = false,
            )
        }.getOrNull()
        builtSearch to rankedHits
    } else {
        val builtSorted = runCatching {
            eng.buildSurahListItems(
                mode = sortSnapshot,
                surahIdsOverride = baseIds.map { it.toUShort() },
                isListView = listViewSnapshot,
                numColumns = cols,
                juzHeaders = listViewSnapshot && sortSnapshot != FfiSurahSortMode.REVELATION && baseIds.size > 10,
            )
        }.getOrNull()
        val flatIds = builtSorted?.items
            ?.filterIsInstance<FfiSurahListRow.SurahRow>()
            ?.flatMap { r -> r.surahIds.map { it.toInt() } }
            ?: baseIds
        builtSorted to flatIds
    }
}

/** "surah:rewayat" keys of this reciter's loved surahs, or null when they cannot be read. */
internal suspend fun readLovedSurahKeys(engine: BayaanEngine, reciterId: String): Set<String>? =
    withContext(Dispatchers.IO) {
        runCatching {
            // M-04: Exclude userRecitationId upload favorites so catalog surahs stay isolated
            engine.listFavoriteSurahs()
                .filter { it.userRecitationId.isNullOrBlank() && it.reciterId == reciterId }
                .map { "${it.surahNumber}:${it.rewayatId.orEmpty()}" }
                .toSet()
        }.getOrNull()
    }

internal data class ReciterHydrationPayload(
    val resolved: FfiCatalogReciter?,
    val streams: List<FfiCatalogRewayahStream>,
    val allSurahs: Map<Int, SurahMeta>,
    val palettes: Map<Int, List<String>>,
    val loadedListView: Boolean?,
    val loadedSortMode: String?,
    val isFavorite: Boolean,
    val lovedKeys: Set<String>,
    val downloadedKeys: Set<String>,
    val uploads: List<FfiUserUpload>,
    val initialTab: Int,
)
