package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiQuranSearchOutcome
import com.bayaan.core.ffi.FfiUnifiedCatalogHit
import com.bayaan.core.ffi.FfiUniversalSearchResult
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Default Adhkar search section limit per query. */
private const val ADHKAR_SEARCH_LIMIT: UInt = 5u

/**
 * Production Universal Search gateway delegating 100% of search ranking, offline Quran postings,
 * morphological root/lemma filtering, fuzzy surah/reciter/adhkar lookup, cooperative cancellation,
 * and typed recent-search persistence directly to Rust [BayaanEngine].
 */
class RustUniversalSearchGateway(
    private val engineProvider: () -> BayaanEngine,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) : UniversalSearchGateway {

    constructor(
        engine: BayaanEngine,
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    ) : this(engineProvider = { engine }, ioDispatcher = ioDispatcher)

    internal val engine: BayaanEngine
        get() = engineProvider()

    @Volatile
    private var cachedSurahsById: Map<Int, SurahMeta> = emptyMap()

    @Volatile
    private var cachedRecitersById: Map<String, SearchReciterItem> = emptyMap()

    override suspend fun loadSurahs(): List<SurahMeta> = withContext(ioDispatcher) {
        val list = runCatching { engine.surahs().map { it.toSearchSurahMeta() } }.getOrDefault(emptyList())
        if (list.isNotEmpty()) {
            cachedSurahsById = list.associateBy { it.id }
        }
        list
    }

    override suspend fun loadSystemPlaylists(): List<SearchSystemPlaylistTile> = withContext(ioDispatcher) {
        runCatching {
            engine.listSystemPlaylistsLocalized().map { it.toSearchTile() }
        }.getOrDefault(emptyList())
    }

    override suspend fun loadRecitersById(): Map<String, SearchReciterItem> = withContext(ioDispatcher) {
        val reciters = runCatching {
            val eng = engine
            eng.listRecitersSortedByName(arabic = false).map { rec ->
                rec.toSearchReciterItem(eng)
            }
        }.getOrDefault(emptyList())
        val map = reciters.associateBy { it.id }
        if (map.isNotEmpty()) {
            cachedRecitersById = map
        }
        map
    }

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
        return withCancellableFfi(cancelToken) { token ->
            val eng = engine
            val surahMap = ensureSurahsCached(eng)
            var quranFailed = false
            val ffiResult = try {
                eng.searchUniversal(query = trimmed, cancel = token)
            } catch (error: Exception) {
                if (error is BayaanException.Cancelled || token.isCancelled()) throw error
                // A failed Quran search must not hide the surahs and reciters.
                val catalogOnly = eng.searchUniversalCatalog(query = trimmed, cancel = token)
                quranFailed = true
                FfiUniversalSearchResult(
                    catalogHits = catalogOnly,
                    quranOutcome = FfiQuranSearchOutcome.None,
                    swappedQuranQuery = null,
                    isQuranQuery = eng.isQuranQuery(trimmed),
                )
            }
            if (token.isCancelled()) {
                throw CancellationException("Universal search cancelled")
            }

            // `searchUniversal` also answers `None` when the search database is not open;
            // `searchQuranOutcome` reports that as an error.
            val quranQuery = if (ffiResult.isQuranQuery) {
                trimmed
            } else {
                ffiResult.swappedQuranQuery?.takeIf { it.isNotBlank() }
            }
            val ffiOutcome = if (
                !quranFailed && quranQuery != null && ffiResult.quranOutcome is FfiQuranSearchOutcome.None
            ) {
                try {
                    eng.searchQuranOutcome(query = quranQuery, cancel = token)
                } catch (error: Exception) {
                    if (error is BayaanException.Cancelled || token.isCancelled()) throw error
                    quranFailed = true
                    ffiResult.quranOutcome
                }
            } else {
                ffiResult.quranOutcome
            }
            val quranOutcome = ffiOutcome.toSearchOutcome()
            val isRoot = quranOutcome is SearchQuranOutcome.Root

            val catalogHits = if (isRoot) {
                emptyList()
            } else {
                val reciterUpdates = HashMap<String, SearchReciterItem>()
                val resolved = ArrayList<UniversalCatalogHitItem>(ffiResult.catalogHits.size)
                for (hit in ffiResult.catalogHits) {
                    if (token.isCancelled()) {
                        throw CancellationException("Universal search cancelled during catalog hydration")
                    }
                    when (hit) {
                        is FfiUnifiedCatalogHit.Surah -> {
                            val sid = hit.surahId.toInt()
                            val surah = surahMap[sid] ?: runCatching {
                                eng.surah(hit.surahId).toSearchSurahMeta()
                            }.getOrNull()
                            if (surah != null) {
                                resolved.add(UniversalCatalogHitItem.Surah(surah = surah, score = hit.score))
                            }
                        }
                        is FfiUnifiedCatalogHit.Reciter -> {
                            val cached = cachedRecitersById[hit.reciterId] ?: reciterUpdates[hit.reciterId]
                            val reciter = cached ?: runCatching {
                                eng.getReciter(hit.reciterId)?.toSearchReciterItem(eng)
                            }.getOrNull()?.also { reciterUpdates[hit.reciterId] = it }
                            if (reciter != null) {
                                resolved.add(UniversalCatalogHitItem.Reciter(reciter = reciter, score = hit.score))
                            }
                        }
                    }
                }
                if (reciterUpdates.isNotEmpty()) {
                    cachedRecitersById = cachedRecitersById + reciterUpdates
                }
                resolved
            }

            // Adhkar catalog search via Rust (`searchAdhkarLimited`) when not in root-only mode.
            val adhkarMatches = if (!isRoot && trimmed.length >= 2 && !token.isCancelled()) {
                runCatching {
                    eng.searchAdhkarLimited(trimmed, ADHKAR_SEARCH_LIMIT)
                        .superCategories
                        .map { sc ->
                            SearchAdhkarItem(
                                id = sc.id,
                                titleEn = sc.title,
                                titleAr = sc.arabicTitle,
                                colorHex = sc.color,
                                itemCount = sc.itemCount.toInt(),
                            )
                        }
                }.getOrDefault(emptyList())
            } else {
                emptyList()
            }

            if (token.isCancelled()) {
                throw CancellationException("Universal search cancelled")
            }

            UniversalSearchPayload(
                query = trimmed,
                catalogHits = catalogHits,
                adhkarMatches = adhkarMatches,
                quranOutcome = quranOutcome,
                swappedQuranQuery = ffiResult.swappedQuranQuery?.takeIf { it.isNotBlank() },
                isQuranQuery = ffiResult.isQuranQuery,
                quranFailed = quranFailed,
            )
        }
    }

    override suspend fun searchRootById(
        rootId: Int,
        lemmaId: Int?,
    ): SearchRootResult? = withContext(ioDispatcher) {
        runCatching {
            engine.searchRootById(
                rootId = rootId.coerceAtLeast(0).toUInt(),
                lemmaId = lemmaId?.coerceAtLeast(0)?.toUInt(),
            ).toSearchRootResult()
        }.getOrNull()
    }

    override suspend fun hydrateVerseSnippets(
        hits: List<SearchVerseHit>,
        cancelToken: FfiCancellationToken?,
    ): Map<VerseKey, SearchHydratedVerseData> {
        if (hits.isEmpty()) return emptyMap()
        return withCancellableFfi(cancelToken) { token ->
            val eng = engine
            val out = LinkedHashMap<VerseKey, SearchHydratedVerseData>(hits.size)
            for (hit in hits) {
                if (token.isCancelled()) {
                    throw CancellationException("Snippet hydration cancelled")
                }
                val ffiKey = FfiVerseKey(
                    surah = hit.verseKey.surah.toUShort(),
                    ayah = hit.verseKey.ayah.toUShort(),
                )
                val words = runCatching {
                    eng.mushafVerseWords(
                        script = FfiMushafScript.MADANI1421,
                        rewayah = FfiRewayahId.HAFS,
                        verseKey = ffiKey,
                    )
                }.getOrDefault(emptyList())
                val pageNumber = runCatching {
                    eng.pageForVerse(FfiMushafScript.MADANI1421, ffiKey).toInt()
                }.getOrDefault(1)
                val snippet = buildHighlightedVerseSnippet(
                    words = words,
                    matches = hit.matches,
                    fallbackText = hit.rawSnippet,
                )
                out[hit.verseKey] = SearchHydratedVerseData(
                    snippet = snippet,
                    pageNumber = pageNumber,
                )
            }
            out
        }
    }

    override suspend fun formatRootQuery(root: String, keyword: String?): String = withContext(ioDispatcher) {
        runCatching { engine.rootQueryString(root = root, keyword = keyword) }
            .getOrElse {
                val prefix = keyword?.takeIf { it.isNotBlank() } ?: "root"
                "$prefix:$root"
            }
    }

    override suspend fun listRecentItems(): List<SearchRecentItem> = withContext(ioDispatcher) {
        runCatching {
            engine.recentSearchItemsList().map { it.toSearchRecentItem() }
        }.getOrDefault(emptyList())
    }

    override suspend fun pushRecentItem(item: SearchRecentItem): List<SearchRecentItem> = withContext(ioDispatcher) {
        runCatching {
            engine.recentSearchItemsPush(item.toFfiRecentSearchItem()).map { it.toSearchRecentItem() }
        }.getOrDefault(emptyList())
    }

    override suspend fun removeRecentItem(kind: SearchRecentKind, targetId: String): Boolean =
        withContext(ioDispatcher) {
            runCatching {
                engine.recentSearchItemsRemove(kind.toFfiKind(), targetId)
            }.getOrDefault(false)
        }

    override suspend fun clearRecentItems() {
        withContext(ioDispatcher) {
            runCatching { engine.recentSearchItemsClear() }
        }
    }

    private fun ensureSurahsCached(eng: BayaanEngine): Map<Int, SurahMeta> {
        val current = cachedSurahsById
        if (current.isNotEmpty()) return current
        val loaded = runCatching { eng.surahs().map { it.toSearchSurahMeta() } }.getOrDefault(emptyList())
        if (loaded.isNotEmpty()) {
            val map = loaded.associateBy { it.id }
            cachedSurahsById = map
            return map
        }
        return emptyMap()
    }

    private suspend fun <T> withCancellableFfi(
        externalToken: FfiCancellationToken?,
        block: (FfiCancellationToken) -> T,
    ): T = com.bayaan.nativeapp.ui.search.withCancellableFfi(
        ioDispatcher = ioDispatcher,
        externalToken = externalToken,
        block = block,
    )
}
