package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.MorphFact
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord

// ── Morphology Constants (exact `origin/develop` services/irab/irabFormat.ts) ───

const val MORPH_ROOT_LABEL: String = "الجذر"
const val MORPH_LEMMA_LABEL: String = "الأصل المعجمي"

/** Internal tabs inside the Word Study sub-screen (`origin/develop` `WordStudyContent.tsx`). */
enum class WordStudyInternalTab {
    WORDS,
    BOOKS,
}

// ── Thin Compose UI Models Projecting Rust Study FFI 1:1 ────────────────────────

@Immutable
data class TajweedColorSpan(
    val ruleId: Int,
    val colorArgb: Int,
    val startChar: Int,
    val endChar: Int,
)

/** Tajweed colours of one text in both themes, so that a theme change needs no reload. */
@Immutable
data class TajweedSpanSet(
    val light: List<TajweedColorSpan> = emptyList(),
    val dark: List<TajweedColorSpan> = emptyList(),
) {
    fun forTheme(isDarkMode: Boolean): List<TajweedColorSpan> = if (isDarkMode) dark else light
}

@Immutable
data class RichVerseTranslation(
    val verseKey: VerseKey,
    val editionId: String,
    val editionName: String,
    val language: String,
    val text: String,
    val direction: TextDirection,
    val footnotes: Map<String, String> = emptyMap(),
    /** [text] with each footnote's number where it belongs; blank when there is nothing to mark. */
    val markedText: String = "",
    /** The notes in reading order: the first is `[1]` in [markedText]. */
    val orderedFootnotes: List<String> = emptyList(),
) {
    val displayText: String get() = markedText.ifBlank { text }
}

/**
 * Footnotes come keyed by database id, and the plain text drops their markers. This numbers them in
 * the order the stored text (`<sup foot_note="226408">1</sup>`) refers to them.
 */
object TranslationFootnotes {
    private val MARKER = Regex(
        """<sup[^>]*foot_note\s*=\s*["']?([^"'\s>]+)["']?[^>]*>.*?</sup>""",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )

    fun number(translation: RichVerseTranslation, rawText: String): RichVerseTranslation {
        if (translation.footnotes.isEmpty()) return translation
        val order = linkedSetOf<String>()
        val marked = MARKER.replace(rawText) { match ->
            val id = match.groupValues[1]
            if (id !in translation.footnotes) return@replace ""
            order += id
            "[${order.indexOf(id) + 1}]"
        }
        order += translation.footnotes.keys.filter { it !in order }
            .sortedWith(compareBy<String>({ it.toLongOrNull() ?: Long.MAX_VALUE }, { it }))
        return translation.copy(
            markedText = VerseClipboardFormatter.stripHtmlTags(marked),
            orderedFootnotes = order.map { translation.footnotes.getValue(it) },
        )
    }

    /** [text] with its first [count] note numbers raised by [offset], for texts shown one after another. */
    fun shift(text: String, count: Int, offset: Int): String = if (offset == 0) {
        text
    } else {
        NUMBER.replace(text) { match ->
            val number = match.groupValues[1].toInt()
            if (number in 1..count) "[${number + offset}]" else match.value
        }
    }

    private val NUMBER = Regex("""\[(\d{1,4})\]""")
}

enum class TafseerInlineKind {
    TEXT,
    NARRATOR,
    HADITH,
    QURAN_QUOTE,
    REFERENCE,
}

@Immutable
data class TafseerInlineSpan(
    val kind: TafseerInlineKind,
    val text: String,
)

sealed interface TafseerSectionNode {
    @Immutable
    data class Heading(val level: Int, val text: String) : TafseerSectionNode

    @Immutable
    data class Paragraph(val spans: List<TafseerInlineSpan>) : TafseerSectionNode
}

@Immutable
data class RichVerseTafseer(
    val editionId: String,
    val editionName: String,
    val authorName: String,
    val language: String,
    val direction: TextDirection,
    val surahNumber: Int,
    val fromAyah: Int,
    val toAyah: Int,
    val groupVerseKey: String,
    val rawHtml: String,
    val plainText: String,
    val sections: List<TafseerSectionNode> = emptyList(),
) {
    val isGroupedRange: Boolean get() = toAyah > fromAyah
    val groupedRangeLabel: String get() = "$surahNumber:$fromAyah–$toAyah"
}

enum class ReadingGroupKind {
    AS_HAFS,
    DIFFERS,
    OMITTED,
}

@Immutable
data class ReadingGroup(
    val kind: ReadingGroupKind,
    val text: String,
    val members: List<RewayahId>,
)

@Immutable
data class MemberReadingOverride(
    val rewayah: RewayahId,
    val ownText: String?,
    val silahIndices: List<Int>,
    val verseEndOverride: Int?,
    val wordCountOverride: Int?,
)

@Immutable
data class WordReadingSlot(
    val verseKey: VerseKey,
    /** Word-by-word position. */
    val position: Int,
    val wordId: Long,
    val texts: List<String>,
    val groups: List<ReadingGroup>,
    val memberOverrides: List<MemberReadingOverride>,
    val unnumberedBasmalaMembers: List<RewayahId>,
) {
    val hasDifferences: Boolean
        get() = groups.any { it.kind != ReadingGroupKind.AS_HAFS } ||
            memberOverrides.any { it.ownText != null || it.silahIndices.isNotEmpty() }
}

@Immutable
data class WordStudyWordsTabData(
    val verseKey: VerseKey,
    val wbwWords: List<WbwWord>,
    val irabWords: List<IrabWord>,
    val gharibEntries: List<GharibEntry>,
    val rasmNotes: List<RasmNote>,
    val rewayahReadings: List<WordReadingSlot>,
    val transliteration: String,
)

@Immutable
data class IrabBookPassagesGroup(
    val bookId: Long,
    val bookNameAr: String,
    val authorAr: String,
    val passages: List<IrabPassage>,
)

/** The book passages that discuss exactly [verseKeys] of a selection. */
@Immutable
data class VerseBooksGroup(
    val verseKeys: List<VerseKey>,
    val books: List<IrabBookPassagesGroup>,
)

@Immutable
data class WordStudyBooksTabData(
    val verseKeys: List<VerseKey>,
    val groups: List<VerseBooksGroup>,
) {
    val books: List<IrabBookPassagesGroup> get() = groups.flatMap { it.books }
}

/**
 * The passages of several verses' books with each passage once, in the group of exactly the
 * verses that have it, in first-appearance order (`services/irab/irabFormat.ts`
 * `mergeBookPassages`).
 */
fun mergeBookPassages(
    parts: List<Pair<VerseKey, List<IrabBookPassagesGroup>>>,
): List<VerseBooksGroup> {
    val versesOf = linkedMapOf<Long, MutableList<VerseKey>>()
    for ((verseKey, books) in parts) {
        for (passage in books.flatMap { it.passages }) {
            val verses = versesOf.getOrPut(passage.id) { mutableListOf() }
            if (verseKey !in verses) verses += verseKey
        }
    }
    val groups = linkedMapOf<List<VerseKey>, LinkedHashMap<Long, IrabBookPassagesGroup>>()
    val placed = mutableSetOf<Long>()
    for ((_, books) in parts) {
        for (book in books) {
            for (passage in book.passages) {
                if (!placed.add(passage.id)) continue
                val group = groups.getOrPut(versesOf.getValue(passage.id)) { linkedMapOf() }
                val shown = group[book.bookId] ?: book.copy(passages = emptyList())
                group[book.bookId] = shown.copy(passages = shown.passages + passage)
            }
        }
    }
    return groups.map { (verseKeys, books) -> VerseBooksGroup(verseKeys, books.values.toList()) }
}

@Immutable
data class SharedPhraseGroup(
    val phraseId: Long,
    val sourceVerseKey: VerseKey,
    val sourceFrom: Int,
    val sourceTo: Int,
    val surahsCount: Int,
    val ayahsCount: Int,
    val totalOccurrences: Int,
    val matches: List<SimilarVerseMatch>,
)

@Immutable
data class AyahThemePassage(
    val themeTitle: String,
    val surahId: Int,
    val ayahFrom: Int,
    val ayahTo: Int,
    val keywords: List<String>,
    val totalAyahs: Int,
    /** The shown rewayah's own verses holding the passage's words; null in Hafs. */
    val rewayahVerseKeys: List<String>? = null,
) {
    /** In the shown rewayah's numbering, or blank when none of its verses holds the passage. */
    val passageRangeLabel: String
        get() = when {
            rewayahVerseKeys == null -> "$surahId:$ayahFrom – $surahId:$ayahTo"
            rewayahVerseKeys.isEmpty() -> ""
            else -> "${rewayahVerseKeys.first()} – ${rewayahVerseKeys.last()}"
        }
    val verseCount: Int
        get() = rewayahVerseKeys?.size
            ?: totalAyahs.coerceAtLeast((ayahTo - ayahFrom + 1).coerceAtLeast(1))
    val startVerseKey: VerseKey get() = VerseKey(surahId, ayahFrom.coerceAtLeast(1))
}

@Immutable
data class QuranRootSummary(
    val id: Long,
    val root: String,
    val words: Int,
    val ayahs: Int,
)

@Immutable
data class QuranRootLemmaSummary(
    val id: Long,
    val rootId: Long,
    val lemma: String?,
    val words: Int,
    val ayahs: Int,
)

@Immutable
data class RootSearchResult(
    val root: QuranRootSummary,
    val lemmas: List<QuranRootLemmaSummary>,
    val hits: List<SearchHit>,
)

@Immutable
data class RootSearchTarget(
    val rootText: String,
    val rootId: Long? = null,
    val initialLemma: String? = null,
    val returnVerseKey: VerseKey,
    val returnWordPosition: Int?,
    /** The screen whose root was tapped. */
    val returnScreen: VerseSheetScreen = VerseSheetScreen.WORD_STUDY,
)

@Immutable
data class MorphSummary(
    val root: String?,
    val lemma: String?,
    val rest: List<MorphFact>,
) {
    val isEmpty: Boolean get() = root.isNullOrBlank() && lemma.isNullOrBlank() && rest.isEmpty()

    companion object {
        fun from(facts: List<MorphFact>): MorphSummary {
            var root: String? = null
            var lemma: String? = null
            val rest = mutableListOf<MorphFact>()
            for (fact in facts) {
                when (fact.label.trim()) {
                    MORPH_ROOT_LABEL -> if (root == null) root = fact.value.trim()
                    MORPH_LEMMA_LABEL -> if (lemma == null) lemma = fact.value.trim()
                    else -> rest += fact
                }
            }
            return MorphSummary(root = root, lemma = lemma, rest = rest)
        }
    }
}
