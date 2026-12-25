package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.share.RewayahVerse
import com.bayaan.nativeapp.share.RewayahVerseText
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

// ── Multi-Verse Translation Aggregator & Clipboard Formatter ────────────────────

object VerseTranslationAggregator {
    suspend fun aggregate(
        verseKeys: List<VerseKey>,
        editionIds: List<String>,
        noteFor: (VerseKey) -> String? = { null },
        fetch: suspend (VerseKey, List<String>) -> List<RichVerseTranslation>,
    ): List<RichVerseTranslation> {
        val uniqueKeys = verseKeys.distinct()
        val firstKey = uniqueKeys.firstOrNull() ?: return emptyList()
        if (uniqueKeys.size == 1) {
            val note = noteFor(firstKey)
            return fetch(firstKey, editionIds).map { item ->
                if (note == null || item.text.isBlank()) {
                    item
                } else {
                    item.copy(
                        text = "${item.text.trim()}\n$note",
                        markedText = "${item.displayText.trim()}\n$note",
                    )
                }
            }
        }
        val perVerse: List<List<RichVerseTranslation>> = coroutineScope {
            uniqueKeys.map { vk -> async { fetch(vk, editionIds) } }.awaitAll()
        }
        val orderedEditions = linkedSetOf<String>()
        orderedEditions.addAll(editionIds)
        perVerse.forEach { list -> list.forEach { orderedEditions.add(it.editionId) } }

        return orderedEditions.mapNotNull { editionId ->
            var template: RichVerseTranslation? = null
            val textParts = mutableListOf<String>()
            val markedParts = mutableListOf<String>()
            val orderedFootnotes = mutableListOf<String>()
            val mergedFootnotes = linkedMapOf<String, String>()
            perVerse.forEachIndexed { idx, list ->
                val item = list.firstOrNull { it.editionId == editionId } ?: return@forEachIndexed
                if (template == null) template = item
                val trimmed = item.text.trim()
                if (trimmed.isNotEmpty()) {
                    val marked = TranslationFootnotes.shift(
                        text = item.displayText.trim(),
                        count = item.orderedFootnotes.size,
                        offset = orderedFootnotes.size,
                    )
                    val note = noteFor(uniqueKeys[idx])
                    textParts += listOfNotNull(trimmed, note)
                    markedParts += listOfNotNull(marked, note)
                }
                orderedFootnotes += item.orderedFootnotes
                item.footnotes.forEach { (k, v) ->
                    val targetKey = if (k in mergedFootnotes) "${uniqueKeys[idx].asKeyString()}:$k" else k
                    mergedFootnotes[targetKey] = v
                }
            }
            template?.copy(
                verseKey = firstKey,
                text = textParts.joinToString("\n"),
                footnotes = mergedFootnotes,
                markedText = markedParts.joinToString("\n"),
                orderedFootnotes = orderedFootnotes,
            )
        }
    }
}

private val DIGIT_RUN = Regex("[0-9]+")

/** [text] with its numbers in the app language's digits (`i18n/format.ts` `localizeDigits`). */
internal fun BayaanStrings.localizeDigits(text: String): String =
    DIGIT_RUN.replace(text) { formatNumber(it.value.toLong()) }

/**
 * Reference of a Hafs verse (`"2:255"`, `"2:3–5"`) shown beside [rewayah]: "Hafs 2:255" in another
 * rewayah, so it is never read as that rewayah's own number.
 */
internal fun hafsVerseRef(verseRef: String, rewayah: RewayahId, strings: BayaanStrings): String =
    if (rewayah == RewayahId.HAFS) {
        verseRef
    } else {
        strings.format(
            "sheets:irab.hafsVerse",
            mapOf("verse" to verseRef),
            fallback = "Hafs $verseRef",
        )
    }

/** The DigitalKhatt script verse text is drawn in: IndoPak has a Hafs font only. */
internal fun studyArabicScript(script: MushafScript, rewayah: RewayahId): MushafScript = when {
    script == MushafScript.MADANI_1405 -> script
    script == MushafScript.INDO_PAK && rewayah == RewayahId.HAFS -> script
    else -> MushafScript.MADANI_1421
}

object VerseClipboardFormatter {

    /**
     * The copied text (`rewayahVerseSelection.ts` `formatVerseCopyText`): the verses with their own
     * markers, the translation, then "Quran 2:1-3", or "Quran 2:1-3 · Warsh" in another rewayah.
     */
    fun format(
        arabicText: String,
        translationText: String?,
        reference: String,
        rewayahLabel: String?,
    ): String = listOfNotNull(
        arabicText.trim(),
        translationText?.let(::stripHtmlTags),
        "Quran $reference" + if (rewayahLabel == null) "" else " · $rewayahLabel",
    ).filter { it.isNotBlank() }.joinToString("\n\n")

    fun stripHtmlTags(input: String): String =
        input
            .replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
            .replace(Regex("</p\\s*>", RegexOption.IGNORE_CASE), "\n\n")
            .replace(Regex("<[^>]*>"), "")
            .replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace(Regex("\n{3,}"), "\n\n")
            .trim()
}

sealed interface TafseerTextBlock {
    @Immutable
    data class Heading(val text: String) : TafseerTextBlock

    @Immutable
    data class Paragraph(val text: String) : TafseerTextBlock

    @Immutable
    data class QuranQuote(val text: String) : TafseerTextBlock
}

/**
 * Fallback structured formatter used ONLY when Rust `FfiVerseTafseer.sections` AST is empty
 * (e.g. a legacy repository-only call); normal Rust calls render `RichVerseTafseer.sections` directly.
 */
object TafseerTextFormatter {
    private val HEADING_REGEX = Regex(
        "<h[1-6][^>]*>(.*?)</h[1-6]>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )
    private val QUOTE_REGEX = Regex(
        "<(?:blockquote|q)[^>]*>(.*?)</(?:blockquote|q)>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )

    fun parseBlocks(rawText: String): List<TafseerTextBlock> {
        if (rawText.isBlank()) return emptyList()
        val normalized = rawText
            .replace(HEADING_REGEX) { "\n##HEADING##${VerseClipboardFormatter.stripHtmlTags(it.groupValues[1])}\n" }
            .replace(QUOTE_REGEX) { "\n##QUOTE##${VerseClipboardFormatter.stripHtmlTags(it.groupValues[1])}\n" }
        val cleaned = VerseClipboardFormatter.stripHtmlTags(normalized)
        return cleaned.split(Regex("\n{2,}|\n"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .map { line ->
                when {
                    line.startsWith("##HEADING##") -> TafseerTextBlock.Heading(line.removePrefix("##HEADING##").trim())
                    line.startsWith("##QUOTE##") -> TafseerTextBlock.QuranQuote(line.removePrefix("##QUOTE##").trim())
                    else -> TafseerTextBlock.Paragraph(line)
                }
            }
    }
}

/**
 * One tafsir card for the passages of a rewayah's [verse], whose Hafs parts can have several: each
 * passage under its Hafs reference, then a note for a Hafs verse the rewayah divides
 * (`components/sheets/verse-actions/verseUnitScreens.ts` `unitPagerPage`, `tafseerBadge`).
 */
internal fun combineTafseerPassages(
    passages: List<RichVerseTafseer>,
    verse: RewayahVerse,
    rewayahLabel: String,
    hafsRef: (String) -> String,
): RichVerseTafseer? {
    val first = passages.firstOrNull() ?: return null
    val sections = buildList<TafseerSectionNode> {
        for (passage in passages) {
            val ref = if (passage.isGroupedRange) {
                passage.groupedRangeLabel
            } else {
                "${passage.surahNumber}:${passage.fromAyah}"
            }
            if (passages.size > 1 || ref != verse.key) add(TafseerSectionNode.Heading(level = 4, text = hafsRef(ref)))
            addAll(passage.sections.ifEmpty { passage.textSections() })
        }
        for (part in RewayahVerseText.hafsParts(listOf(verse))) {
            val note = RewayahVerseText.dividedVerseNote(part, rewayahLabel, subject = "Tafsir") ?: continue
            add(TafseerSectionNode.Paragraph(listOf(TafseerInlineSpan(TafseerInlineKind.TEXT, note))))
        }
    }
    // The headings name the passages; the card's own range badge would show bare Hafs numbers.
    return first.copy(toAyah = first.fromAyah, sections = sections)
}

/** The passage's sections from its HTML, for one that came without them. */
internal fun RichVerseTafseer.textSections(): List<TafseerSectionNode> =
    TafseerTextFormatter.parseBlocks(rawHtml.ifBlank { plainText }).map { block ->
        when (block) {
            is TafseerTextBlock.Heading -> TafseerSectionNode.Heading(level = 4, text = block.text)
            is TafseerTextBlock.Paragraph ->
                TafseerSectionNode.Paragraph(listOf(TafseerInlineSpan(TafseerInlineKind.TEXT, block.text)))
            is TafseerTextBlock.QuranQuote ->
                TafseerSectionNode.Paragraph(listOf(TafseerInlineSpan(TafseerInlineKind.QURAN_QUOTE, block.text)))
        }
    }

/** Mushaf text of the word at word-by-word [position], from the verse's [slots] by slot position. */
internal fun mushafWordAt(verseKey: VerseKey, position: Int, slots: Map<Int, String>): String? {
    val words = slotPositionsOf(verseKey, position).map { slots[it] ?: return null }
    return words.joinToString(" ")
}
