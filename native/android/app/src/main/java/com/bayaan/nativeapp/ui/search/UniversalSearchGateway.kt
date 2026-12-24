package com.bayaan.nativeapp.ui.search

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBentoColumn
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiQuranLemma
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiQuranSearchOutcome
import com.bayaan.core.ffi.FfiQuranTextMatchKind
import com.bayaan.core.ffi.FfiRecentSearchItem
import com.bayaan.core.ffi.FfiRecentSearchItemKind
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSystemPlaylistLocalizedMeta
import com.bayaan.core.ffi.FfiUnifiedCatalogHit
import com.bayaan.core.ffi.FfiUniversalSearchResult
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.MushafWord as FfiMushafWord
import com.bayaan.core.models.RevelationPlace as FfiRevelationPlace
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SearchHit as FfiSearchHit
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Number of Quran verse hits displayed per page before "Show more" (`quranResultRows.ts:17`). */
const val QURAN_SEARCH_PAGE_SIZE: Int = 30

/** Maximum number of words shown in a verse search snippet (`verseSnippet.ts:9`). */
const val VERSE_SNIPPET_MAX_WORDS: Int = 20

/** Words kept before the first matched word when a long verse is windowed (`verseSnippet.ts:11`). */
private const val VERSE_SNIPPET_LEAD_WORDS: Int = 5

/** Default Adhkar search section limit per query. */
private const val ADHKAR_SEARCH_LIMIT: UInt = 5u

@Immutable
enum class SearchBentoColumn {
    LEFT,
    RIGHT,
}

@Immutable
data class SearchSystemPlaylistTile(
    val id: String,
    val titleEn: String,
    val subtitleEn: String?,
    val descriptionEn: String,
    val titleAr: String,
    val subtitleAr: String?,
    val descriptionAr: String,
    val backgroundColorHex: String,
    val surahIds: List<Int>,
    val heightMultiplier: Int,
    val column: SearchBentoColumn,
    val order: Int,
    val estimatedDurationSecs: Int,
) {
    fun localizedTitle(isArabic: Boolean): String = if (isArabic) titleAr else titleEn
    fun localizedSubtitle(isArabic: Boolean): String? = if (isArabic) subtitleAr else subtitleEn
}

@Immutable
data class SearchReciterItem(
    val id: String,
    val name: String,
    val nameArabic: String?,
    val displayNameEn: String,
    val displayNameAr: String,
    val imageUrl: String?,
    val rewayatCount: Int,
    val primaryRewayahName: String?,
    val hasFollowAlong: Boolean,
    val primaryRewayahNameAr: String? = null,
) {
    fun displayName(isArabic: Boolean): String =
        if (isArabic) displayNameAr.ifBlank { nameArabic?.takeIf { it.isNotBlank() } ?: name } else displayNameEn.ifBlank { name }

    fun localizedPrimaryRewayah(isArabic: Boolean): String? =
        if (isArabic) {
            primaryRewayahNameAr?.takeIf { it.isNotBlank() } ?: primaryRewayahName
        } else {
            primaryRewayahName
        }
}

@Immutable
data class SearchAdhkarItem(
    val id: String,
    val titleEn: String,
    val titleAr: String,
    val colorHex: String,
    val itemCount: Int,
) {
    fun localizedTitle(isArabic: Boolean): String =
        if (isArabic) titleAr.ifBlank { titleEn } else titleEn
}

@Immutable
sealed interface UniversalCatalogHitItem {
    val score: Double

    @Immutable
    data class Surah(
        val surah: SurahMeta,
        override val score: Double,
    ) : UniversalCatalogHitItem

    @Immutable
    data class Reciter(
        val reciter: SearchReciterItem,
        override val score: Double,
    ) : UniversalCatalogHitItem
}

@Immutable
data class SearchSnippetHighlightRange(
    val start: Int,
    val endExclusive: Int,
)

@Immutable
data class SearchVerseSnippet(
    val text: String,
    val cutStart: Boolean,
    val cutEnd: Boolean,
    val highlights: List<SearchSnippetHighlightRange>,
)

@Immutable
data class SearchVerseHit(
    val verseKey: VerseKey,
    val verseIndex: Int,
    val score: Int,
    val matches: List<SearchMatchSpan>,
    val rawSnippet: String?,
) {
    /** Distinct 1-based Digital Khatt word positions matched by Rust `quran-search-v1.db`. */
    fun matchedWordPositions(): List<Int> {
        if (matches.isEmpty()) return emptyList()
        val out = LinkedHashSet<Int>()
        for (span in matches) {
            val start = span.position
            val len = span.length.coerceAtLeast(1)
            for (offset in 0 until len) {
                out.add(start + offset)
            }
        }
        return out.toList()
    }
}

/** Identity of a hydrated snippet: one ayah is cut and tinted differently for different matches. */
@Immutable
internal data class SnippetKey(
    val verseKey: VerseKey,
    val matches: List<SearchMatchSpan>,
)

internal fun SearchVerseHit.snippetKey(): SnippetKey = SnippetKey(verseKey, matches)

@Immutable
data class SearchHydratedVerseData(
    val snippet: SearchVerseSnippet,
    val pageNumber: Int,
)

@Immutable
enum class SearchQuranMatchKind {
    PHRASE,
    ALL_WORDS,
}

@Immutable
data class SearchRootInfo(
    val id: Int,
    val root: String,
    val words: Int,
    val ayahs: Int,
)

@Immutable
data class SearchRootLemma(
    val id: Int,
    val rootId: Int,
    val lemma: String?,
    val words: Int,
    val ayahs: Int,
)

@Immutable
data class SearchRootResult(
    val root: SearchRootInfo,
    val lemmas: List<SearchRootLemma>,
    val hits: List<SearchVerseHit>,
)

@Immutable
sealed interface SearchQuranOutcome {
    data object None : SearchQuranOutcome

    @Immutable
    data class Text(
        val kind: SearchQuranMatchKind,
        val hits: List<SearchVerseHit>,
        val ayahCount: Int,
        val occurrenceCount: Int,
        val rootSuggestions: List<SearchRootInfo>,
    ) : SearchQuranOutcome

    @Immutable
    data class Root(
        val letters: String,
        val candidates: List<SearchRootInfo>,
        val result: SearchRootResult?,
    ) : SearchQuranOutcome
}

@Immutable
data class UniversalSearchPayload(
    val query: String,
    val catalogHits: List<UniversalCatalogHitItem>,
    val adhkarMatches: List<SearchAdhkarItem>,
    val quranOutcome: SearchQuranOutcome,
    val swappedQuranQuery: String?,
    val isQuranQuery: Boolean,
    /** The Quran text could not be searched; [quranOutcome] is then `None` without meaning "no ayahs". */
    val quranFailed: Boolean = false,
) {
    val isRootOutcome: Boolean
        get() = quranOutcome is SearchQuranOutcome.Root

    val hasAnyResults: Boolean
        get() {
            if (!isRootOutcome && (catalogHits.isNotEmpty() || adhkarMatches.isNotEmpty())) {
                return true
            }
            return when (val q = quranOutcome) {
                SearchQuranOutcome.None -> false
                is SearchQuranOutcome.Text -> q.hits.isNotEmpty() || q.rootSuggestions.isNotEmpty()
                is SearchQuranOutcome.Root -> (q.result != null && q.result.hits.isNotEmpty()) || q.candidates.isNotEmpty()
            }
        }

    internal fun verseHits(): List<SearchVerseHit> = when (val q = quranOutcome) {
        SearchQuranOutcome.None -> emptyList()
        is SearchQuranOutcome.Text -> q.hits
        is SearchQuranOutcome.Root -> q.result?.hits.orEmpty()
    }
}

@Immutable
enum class SearchRecentKind {
    SURAH,
    RECITER,
    VERSE,
}

@Immutable
data class SearchRecentItem(
    val kind: SearchRecentKind,
    val targetId: String,
    val positions: List<Int>,
    val displayLabel: String?,
    val timestampMs: Long,
)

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

/**
 * Shared cooperative Rust FFI cancellation helper (`R2-M2`).
 *
 * Allocates [FfiCancellationToken] strictly inside `withContext(ioDispatcher)` so pre-dispatch
 * coroutine cancellation never leaks a native UniFFI handle, wires an undispatched child watcher
 * (`awaitCancellation()`) so in-flight blocking Rust calls immediately receive `token.cancel()`
 * the instant the calling coroutine enters the `Cancelling` state (unlike `Job.invokeOnCompletion`
 * which defaults to `onCancelling = false` and would wait for the blocking FFI call to finish),
 * and deterministically closes owned tokens under a lock in `finally`.
 */
internal suspend fun <T> withCancellableFfi(
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    externalToken: FfiCancellationToken? = null,
    block: (FfiCancellationToken) -> T,
): T = withContext(ioDispatcher) {
    val owned = externalToken == null
    val token = externalToken ?: FfiCancellationToken()
    val tokenLock = Any()
    var finished = false
    val watcher = launch(Dispatchers.Unconfined, start = CoroutineStart.UNDISPATCHED) {
        try {
            awaitCancellation()
        } finally {
            synchronized(tokenLock) {
                if (!finished) {
                    runCatching { token.cancel() }
                }
            }
        }
    }
    try {
        if (token.isCancelled()) {
            throw CancellationException("Rust FFI operation cancelled before start")
        }
        val result = block(token)
        coroutineContext.ensureActive()
        result
    } catch (cancelled: BayaanException.Cancelled) {
        throw CancellationException(cancelled.message ?: "Rust FFI operation cancelled")
    } finally {
        synchronized(tokenLock) {
            finished = true
        }
        watcher.cancel()
        synchronized(tokenLock) {
            if (owned) {
                runCatching { token.close() }
            }
        }
    }
}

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

/**
 * Pure presentation helper projecting Rust `mushafVerseWords` + Rust `SearchMatchSpan` (1-based
 * Digital Khatt word positions) into the 20-word display window and exact character highlight
 * ranges (`develop-ref/utils/search/verseSnippet.ts:28-64` 1:1).
 */
internal fun buildHighlightedVerseSnippet(
    words: List<FfiMushafWord>,
    matches: List<SearchMatchSpan>,
    fallbackText: String? = null,
    maxWords: Int = VERSE_SNIPPET_MAX_WORDS,
): SearchVerseSnippet {
    val matchedPositions = HashSet<Int>()
    for (span in matches) {
        val startPos = span.position
        val length = span.length.coerceAtLeast(1)
        for (offset in 0 until length) {
            matchedPositions.add(startPos + offset)
        }
    }

    val contentWords = words.filter { !it.isAyahEnd && it.text.isNotBlank() }
    if (contentWords.isNotEmpty()) {
        val total = contentWords.size
        val from: Int
        val to: Int
        if (total > maxWords) {
            val firstIdx = contentWords.indexOfFirst { it.position.toInt() in matchedPositions }
            val startCandidate = ((if (firstIdx < 0) 0 else firstIdx) - VERSE_SNIPPET_LEAD_WORDS).coerceAtLeast(0)
            to = (startCandidate + maxWords).coerceAtMost(total)
            from = (to - maxWords).coerceAtLeast(0)
        } else {
            from = 0
            to = total
        }

        val shown = contentWords.subList(from, to)
        val sb = StringBuilder()
        val ranges = ArrayList<SearchSnippetHighlightRange>()
        for ((index, word) in shown.withIndex()) {
            if (index > 0) sb.append(' ')
            val startChar = sb.length
            sb.append(word.text)
            val endChar = sb.length
            if (word.position.toInt() in matchedPositions && endChar > startChar) {
                ranges.add(SearchSnippetHighlightRange(start = startChar, endExclusive = endChar))
            }
        }
        return SearchVerseSnippet(
            text = sb.toString(),
            cutStart = from > 0,
            cutEnd = to < total,
            highlights = ranges,
        )
    }

    val raw = fallbackText?.trim().orEmpty()
    if (raw.isEmpty()) {
        return SearchVerseSnippet(
            text = "",
            cutStart = false,
            cutEnd = false,
            highlights = emptyList(),
        )
    }

    val tokens = raw.split(Regex("\\s+")).filter { it.isNotEmpty() }
    val total = tokens.size
    val from: Int
    val to: Int
    if (total > maxWords) {
        val firstIdx = tokens.indices.firstOrNull { (it + 1) in matchedPositions } ?: 0
        val startCandidate = (firstIdx - VERSE_SNIPPET_LEAD_WORDS).coerceAtLeast(0)
        to = (startCandidate + maxWords).coerceAtMost(total)
        from = (to - maxWords).coerceAtLeast(0)
    } else {
        from = 0
        to = total
    }

    val sb = StringBuilder()
    val ranges = ArrayList<SearchSnippetHighlightRange>()
    for (idx in from until to) {
        if (idx > from) sb.append(' ')
        val startChar = sb.length
        sb.append(tokens[idx])
        val endChar = sb.length
        if ((idx + 1) in matchedPositions && endChar > startChar) {
            ranges.add(SearchSnippetHighlightRange(start = startChar, endExclusive = endChar))
        }
    }
    return SearchVerseSnippet(
        text = sb.toString(),
        cutStart = from > 0,
        cutEnd = to < total,
        highlights = ranges,
    )
}

// ── Private FFI Mappers ───────────────────────────────────────────────────────

private fun FfiSurahMeta.toSearchSurahMeta(): SurahMeta = SurahMeta(
    id = id.toInt(),
    name = name,
    nameArabic = nameArabic,
    translatedNameEnglish = translatedNameEnglish,
    revelationPlace = when (revelationPlace) {
        FfiRevelationPlace.MAKKAH -> RevelationPlace.MAKKAH
        FfiRevelationPlace.MADINAH -> RevelationPlace.MADINAH
    },
    revelationOrder = revelationOrder.toInt(),
    bismillahPre = bismillahPre,
    versesCount = versesCount.toInt(),
    startPage = startPage.toInt(),
    endPage = endPage.toInt(),
)

private fun FfiCatalogReciter.toSearchReciterItem(engine: BayaanEngine): SearchReciterItem {
    val displayAr = runCatching { engine.reciterDisplayName(id, arabic = true) }.getOrNull()
        ?.takeIf { it.isNotBlank() }
        ?: nameArabic?.takeIf { it.isNotBlank() }
        ?: name
    val displayEn = runCatching { engine.reciterDisplayName(id, arabic = false) }.getOrNull()
        ?.takeIf { it.isNotBlank() }
        ?: name
    val firstStream = rewayat.firstOrNull()
    val canonical = firstStream?.let { s ->
        runCatching { engine.resolveRewayatInput(s.rawName) }.getOrNull()
            ?: runCatching { engine.resolveRewayatInput(s.slug) }.getOrNull()
    }
    val tax = if (canonical == null && firstStream != null) {
        runCatching { engine.resolveRewayahSlug(firstStream.slug) }.getOrNull()
            ?: runCatching { engine.resolveRewayahSlug(firstStream.rawName) }.getOrNull()
    } else {
        null
    }
    val primaryEn = canonical?.displayName?.takeIf { it.isNotBlank() }
        ?: tax?.shortNameEn?.takeIf { it.isNotBlank() }
        ?: firstStream?.displayName?.takeIf { it.isNotBlank() }
    val primaryAr = canonical?.displayNameAr?.takeIf { it.isNotBlank() }
        ?: tax?.shortNameArabic?.takeIf { it.isNotBlank() }
        ?: primaryEn
    return SearchReciterItem(
        id = id,
        name = name,
        nameArabic = nameArabic,
        displayNameEn = displayEn,
        displayNameAr = displayAr,
        imageUrl = imageUrl?.takeIf { it.isNotBlank() },
        rewayatCount = rewayat.size,
        primaryRewayahName = primaryEn,
        hasFollowAlong = rewayat.any { it.hasTimestamps },
        primaryRewayahNameAr = primaryAr,
    )
}

private fun FfiSystemPlaylistLocalizedMeta.toSearchTile(): SearchSystemPlaylistTile =
    SearchSystemPlaylistTile(
        id = id,
        titleEn = titleEn,
        subtitleEn = subtitleEn?.takeIf { it.isNotBlank() },
        descriptionEn = descriptionEn,
        titleAr = titleAr,
        subtitleAr = subtitleAr?.takeIf { it.isNotBlank() },
        descriptionAr = descriptionAr,
        backgroundColorHex = backgroundColor,
        surahIds = surahIds.map { it.toInt() },
        heightMultiplier = heightMultiplier.toInt().coerceAtLeast(1),
        column = when (column) {
            FfiBentoColumn.LEFT -> SearchBentoColumn.LEFT
            FfiBentoColumn.RIGHT -> SearchBentoColumn.RIGHT
        },
        order = order.toInt(),
        estimatedDurationSecs = estimatedDurationSecs.toInt(),
    )

private fun FfiSearchHit.toSearchVerseHit(): SearchVerseHit = SearchVerseHit(
    verseKey = VerseKey(surah = verseKey.surah.toInt(), ayah = verseKey.ayah.toInt()),
    verseIndex = verseIndex.toInt(),
    score = score.toInt(),
    matches = matches.map { span ->
        SearchMatchSpan(
            position = span.position.toInt(),
            length = span.length.toInt(),
        )
    },
    rawSnippet = snippet,
)

private fun FfiQuranRoot.toSearchRootInfo(): SearchRootInfo = SearchRootInfo(
    id = id.toInt(),
    root = root,
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

private fun FfiQuranLemma.toSearchRootLemma(): SearchRootLemma = SearchRootLemma(
    id = id.toInt(),
    rootId = rootId.toInt(),
    lemma = lemma?.takeIf { it.isNotBlank() },
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

private fun FfiRootSearchHits.toSearchRootResult(): SearchRootResult = SearchRootResult(
    root = root.toSearchRootInfo(),
    lemmas = lemmas.map { it.toSearchRootLemma() },
    hits = hits.map { it.toSearchVerseHit() },
)

private fun FfiQuranSearchOutcome.toSearchOutcome(): SearchQuranOutcome = when (this) {
    FfiQuranSearchOutcome.None -> SearchQuranOutcome.None
    is FfiQuranSearchOutcome.Text -> SearchQuranOutcome.Text(
        kind = when (result.kind) {
            FfiQuranTextMatchKind.PHRASE -> SearchQuranMatchKind.PHRASE
            FfiQuranTextMatchKind.ALL_WORDS -> SearchQuranMatchKind.ALL_WORDS
        },
        hits = result.hits.map { it.toSearchVerseHit() },
        ayahCount = result.ayahCount.toInt(),
        occurrenceCount = result.occurrenceCount.toInt(),
        rootSuggestions = rootSuggestions.map { it.toSearchRootInfo() },
    )
    is FfiQuranSearchOutcome.Root -> SearchQuranOutcome.Root(
        letters = letters,
        candidates = candidates.map { it.toSearchRootInfo() },
        result = result?.toSearchRootResult(),
    )
}

private fun FfiRecentSearchItem.toSearchRecentItem(): SearchRecentItem = SearchRecentItem(
    kind = when (kind) {
        FfiRecentSearchItemKind.SURAH -> SearchRecentKind.SURAH
        FfiRecentSearchItemKind.RECITER -> SearchRecentKind.RECITER
        FfiRecentSearchItemKind.VERSE -> SearchRecentKind.VERSE
    },
    targetId = targetId,
    positions = positions.map { it.toInt() },
    displayLabel = displayLabel?.takeIf { it.isNotBlank() },
    timestampMs = timestampMs,
)

private fun SearchRecentKind.toFfiKind(): FfiRecentSearchItemKind = when (this) {
    SearchRecentKind.SURAH -> FfiRecentSearchItemKind.SURAH
    SearchRecentKind.RECITER -> FfiRecentSearchItemKind.RECITER
    SearchRecentKind.VERSE -> FfiRecentSearchItemKind.VERSE
}

private fun SearchRecentItem.toFfiRecentSearchItem(): FfiRecentSearchItem = FfiRecentSearchItem(
    kind = kind.toFfiKind(),
    targetId = targetId,
    positions = positions.map { it.coerceAtLeast(0).toUInt() },
    displayLabel = displayLabel,
    payloadJson = null,
    timestampMs = timestampMs,
)
