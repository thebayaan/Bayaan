package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey

/**
 * Fallback gateway delegating exclusively to [BayaanRepository] when mounted inside isolated
 * UI tests without a [com.bayaan.nativeapp.core.BayaanApplication] host. Uses ZERO local preference stores
 * and ZERO Kotlin search ranking logic.
 */
internal class RepositoryFallbackSearchGateway(
    private val repository: BayaanRepository,
) : UniversalSearchGateway {

    override suspend fun loadSurahs(): List<SurahMeta> =
        runCatching { repository.getSurahs() }.getOrDefault(emptyList())

    override suspend fun loadSystemPlaylists(): List<SearchSystemPlaylistTile> = emptyList()

    override suspend fun loadRecitersById(): Map<String, SearchReciterItem> =
        runCatching {
            repository.getReciters().associate { rec ->
                rec.id to SearchReciterItem(
                    id = rec.id,
                    name = rec.name,
                    nameArabic = rec.nameArabic,
                    displayNameEn = rec.name,
                    displayNameAr = rec.nameArabic?.takeIf { it.isNotBlank() } ?: rec.name,
                    imageUrl = rec.imageUrl,
                    rewayatCount = rec.rewayat.size,
                    primaryRewayahName = rec.rewayat.firstOrNull()?.name,
                    hasFollowAlong = false,
                )
            }
        }.getOrDefault(emptyMap())

    override suspend fun searchUniversal(
        query: String,
        cancelToken: FfiCancellationToken?,
    ): UniversalSearchPayload {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) {
            return UniversalSearchPayload(
                query = "",
                catalogHits = emptyList(),
                adhkarMatches = emptyList(),
                quranOutcome = SearchQuranOutcome.None,
                swappedQuranQuery = null,
                isQuranQuery = false,
            )
        }
        val hits = runCatching {
            repository.searchQuranCancellable(trimmed, limit = 60, offset = 0, cancel = cancelToken)
        }.getOrDefault(emptyList()).map { h ->
            SearchVerseHit(
                verseKey = h.verseKey,
                verseIndex = h.verseIndex,
                score = h.score,
                matches = h.matches,
                rawSnippet = h.snippet,
            )
        }
        val outcome = if (hits.isNotEmpty()) {
            SearchQuranOutcome.Text(
                kind = SearchQuranMatchKind.PHRASE,
                hits = hits,
                ayahCount = hits.size,
                occurrenceCount = hits.sumOf { it.matches.size.coerceAtLeast(1) },
                rootSuggestions = emptyList(),
            )
        } else {
            SearchQuranOutcome.None
        }
        return UniversalSearchPayload(
            query = trimmed,
            catalogHits = emptyList(),
            adhkarMatches = emptyList(),
            quranOutcome = outcome,
            swappedQuranQuery = null,
            isQuranQuery = hits.isNotEmpty(),
        )
    }

    override suspend fun searchRootById(rootId: Int, lemmaId: Int?): SearchRootResult? =
        runCatching { repository.searchRootById(rootId, lemmaId)?.toSearchRootResult() }.getOrNull()

    override suspend fun hydrateVerseSnippets(
        hits: List<SearchVerseHit>,
        cancelToken: FfiCancellationToken?,
    ): Map<VerseKey, SearchHydratedVerseData> {
        val out = LinkedHashMap<VerseKey, SearchHydratedVerseData>(hits.size)
        for (hit in hits) {
            val arabicText = hit.rawSnippet?.takeIf { it.isNotBlank() }
                ?: runCatching {
                    repository.getVerseArabicText(
                        com.bayaan.nativeapp.core.model.RewayahId.HAFS,
                        hit.verseKey,
                    )
                }.getOrNull()
            val page = runCatching {
                repository.getPageForVerse(
                    hit.verseKey,
                    com.bayaan.nativeapp.core.model.MushafScript.MADANI_1421,
                )
            }.getOrDefault(1)
            out[hit.verseKey] = SearchHydratedVerseData(
                snippet = buildHighlightedVerseSnippet(
                    words = emptyList(),
                    matches = hit.matches,
                    fallbackText = arabicText,
                ),
                pageNumber = page,
            )
        }
        return out
    }

    override suspend fun formatRootQuery(root: String, keyword: String?): String {
        val prefix = keyword?.takeIf { it.isNotBlank() } ?: "root"
        return "$prefix:$root"
    }

    override suspend fun listRecentItems(): List<SearchRecentItem> = emptyList()

    override suspend fun pushRecentItem(item: SearchRecentItem): List<SearchRecentItem> = emptyList()

    override suspend fun removeRecentItem(kind: SearchRecentKind, targetId: String): Boolean = false

    override suspend fun clearRecentItems() = Unit
}
