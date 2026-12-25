package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey

/**
 * Typed Universal Search gateway strictly backed by Rust `BayaanEngine` search, catalog,
 * system-playlist, and `UserDb` recent-search APIs (ZERO Kotlin ranking or local XML preference stores).
 */
interface UniversalSearchGateway {
    suspend fun loadSurahs(): List<SurahMeta>
    suspend fun loadSystemPlaylists(): List<SearchSystemPlaylistTile>
    suspend fun loadRecitersById(): Map<String, SearchReciterItem>

    suspend fun searchUniversal(
        query: String,
        cancelToken: FfiCancellationToken? = null,
    ): UniversalSearchPayload

    suspend fun searchRootById(
        rootId: Int,
        lemmaId: Int? = null,
    ): SearchRootResult?

    suspend fun hydrateVerseSnippets(
        hits: List<SearchVerseHit>,
        cancelToken: FfiCancellationToken? = null,
    ): Map<VerseKey, SearchHydratedVerseData>

    suspend fun formatRootQuery(root: String, keyword: String?): String

    suspend fun listRecentItems(): List<SearchRecentItem>
    suspend fun pushRecentItem(item: SearchRecentItem): List<SearchRecentItem>
    suspend fun removeRecentItem(kind: SearchRecentKind, targetId: String): Boolean
    suspend fun clearRecentItems()
}
