package com.bayaan.nativeapp.ui.study

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.withLink
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings

/** A run of i'rab text, or the word a `{{5}}` or `{{2:3:1}}` in it names (`irabFormat.ts` `splitRefs`). */
internal sealed interface IrabTextPart {
    data class Plain(val text: String) : IrabTextPart

    data class WordRef(val verseKey: VerseKey, val position: Int) : IrabTextPart
}

private val WORD_REF = Regex("\\{\\{(?:(\\d+):(\\d+):)?(\\d+)\\}\\}")

internal fun splitIrabRefs(text: String, verseKey: VerseKey): List<IrabTextPart> = buildList {
    var end = 0
    for (match in WORD_REF.findAll(text)) {
        if (match.range.first > end) add(IrabTextPart.Plain(text.substring(end, match.range.first)))
        val (surah, ayah, position) = match.destructured
        val verse = if (surah.isEmpty()) verseKey else VerseKey(surah.toInt(), ayah.toInt())
        add(IrabTextPart.WordRef(verse, position.toInt()))
        end = match.range.last + 1
    }
    if (end < text.length) add(IrabTextPart.Plain(text.substring(end)))
}

/** The verses other than [verseKey] whose words the texts of [words] name. */
internal fun otherReferredVerses(words: List<IrabWord>, verseKey: VerseKey): Set<VerseKey> = words
    .flatMap { word -> word.entries.map { it.text } + word.morph.map { it.value } }
    .filter { "{{" in it }
    .flatMap { splitIrabRefs(it, verseKey) }
    .filterIsInstance<IrabTextPart.WordRef>()
    .mapNotNullTo(LinkedHashSet()) { ref -> ref.verseKey.takeIf { it != verseKey } }

/** What i'rab text of [verseKey] needs to show the words it names. */
internal class IrabRefContext(
    val verseKey: VerseKey,
    val rewayah: RewayahId,
    val strings: BayaanStrings,
    val linkColor: Color,
    val wordText: (VerseKey, Int) -> String?,
    /** Whether the word is one of the studied words; a reference to any other word is plain text. */
    val canOpen: (VerseKey, Int) -> Boolean,
    val onOpenWord: (VerseKey, Int) -> Unit,
)

/** Appends [text] with «word» in place of each reference, clickable when the word can be opened. */
internal fun AnnotatedString.Builder.appendIrabText(text: String, context: IrabRefContext) {
    val strings = context.strings
    for (part in splitIrabRefs(text, context.verseKey)) {
        when (part) {
            is IrabTextPart.Plain -> append(strings.localizeDigits(part.text))
            is IrabTextPart.WordRef -> {
                val word = context.wordText(part.verseKey, part.position)
                    ?.let(::quotableWord)
                    ?.ifEmpty { null }
                    ?.let { "«$it»" }
                    ?: wordNumberLabel(part.position, strings)
                val shown = if (part.verseKey == context.verseKey) {
                    word
                } else {
                    val verse = hafsVerseRef(
                        strings.localizeDigits(part.verseKey.asKeyString()),
                        context.rewayah,
                        strings,
                    )
                    val named = strings.format(
                        "sheets:irab.otherVerseRef",
                        mapOf("word" to word, "verse" to verse),
                        fallback = "$word ($verse)",
                    )
                    // Isolated, so that a reference keeps its order inside the right-to-left line.
                    "\u2068$named\u2069"
                }
                if (context.canOpen(part.verseKey, part.position)) {
                    withLink(
                        LinkAnnotation.Clickable(
                            tag = "word:${part.verseKey.asKeyString()}:${part.position}",
                            styles = TextLinkStyles(style = SpanStyle(color = context.linkColor)),
                            linkInteractionListener = { context.onOpenWord(part.verseKey, part.position) },
                        ),
                    ) { append(shown) }
                } else {
                    append(shown)
                }
            }
        }
    }
}

internal fun wordNumberLabel(position: Int, strings: BayaanStrings): String = strings.format(
    "sheets:irab.wordN",
    mapOf("n" to strings.formatNumber(position)),
    fallback = "word $position",
)

/** The words [from]..[to] as a number or a range. */
internal fun wordRangeLabel(from: Int, to: Int, strings: BayaanStrings): String = if (to > from) {
    "${strings.formatNumber(from)}–${strings.formatNumber(to)}"
} else {
    wordNumberLabel(from, strings)
}

/** `"2:3"`, `"2:3-5"` or `"2:286 - 3:2"` (`rewayahVerseText.ts` `formatVerseRange`). */
internal fun verseRangeLabel(verseKeys: List<VerseKey>): String {
    val first = verseKeys.firstOrNull() ?: return ""
    val last = verseKeys.last()
    return when {
        first == last -> first.asKeyString()
        first.surah == last.surah -> "${first.asKeyString()}-${last.ayah}"
        else -> "${first.asKeyString()} - ${last.asKeyString()}"
    }
}
