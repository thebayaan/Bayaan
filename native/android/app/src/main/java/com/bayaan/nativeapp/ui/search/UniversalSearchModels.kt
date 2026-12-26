package com.bayaan.nativeapp.ui.search

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey

/** Number of Quran verse hits displayed per page before "Show more" (`quranResultRows.ts:17`). */
const val QURAN_SEARCH_PAGE_SIZE: Int = 30

/** Maximum number of words shown in a verse search snippet (`verseSnippet.ts:9`). */
const val VERSE_SNIPPET_MAX_WORDS: Int = 20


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
