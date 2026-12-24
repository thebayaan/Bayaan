package com.bayaan.nativeapp.ui.surahs

import android.content.Context
import android.util.JsonReader
import android.util.JsonToken
import android.util.LruCache
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import com.bayaan.nativeapp.ui.adhkar.AdhkarAssets
import java.io.File
import java.io.InputStream
import java.io.Reader
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private const val SURAH_INFO_PATH = "data/surahInfo.json"

/** The last few surah texts read, keyed by data root and surah. */
private val surahInfoCache = LruCache<String, String>(4)

/**
 * HTML text about [surahId] from the staged `data/surahInfo.json`, or null when it cannot be read.
 * The file holds all 114 texts (about 1 MB), so it is streamed and only one entry is kept.
 */
internal suspend fun loadSurahInfoHtml(
    context: Context,
    surahId: Int,
    openBundled: (path: String) -> InputStream = context.assets::open,
): String? =
    withContext(Dispatchers.IO) {
        try {
            val root = AdhkarAssets.resolveAssetsRootDir(context)
            val cacheKey = "${root.absolutePath}::$surahId"
            surahInfoCache.get(cacheKey) ?: run {
                val file = File(root, SURAH_INFO_PATH)
                val stream = if (file.isFile && file.length() > 0L) {
                    file.inputStream()
                } else {
                    openBundled(SURAH_INFO_PATH)
                }
                stream.bufferedReader()
                    .use { readSurahInfoText(it, surahId) }
                    ?.also { surahInfoCache.put(cacheKey, it) }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
    }

/** Reads `{"<surahId>": {"text": ...}}` and skips every other entry. */
internal fun readSurahInfoText(source: Reader, surahId: Int): String? {
    val json = JsonReader(source)
    val wanted = surahId.toString()
    json.beginObject()
    while (json.hasNext()) {
        if (json.nextName() != wanted) {
            json.skipValue()
            continue
        }
        json.beginObject()
        while (json.hasNext()) {
            if (json.nextName() == "text" && json.peek() == JsonToken.STRING) {
                return json.nextString().takeIf { it.isNotBlank() }
            }
            json.skipValue()
        }
        return null
    }
    return null
}

internal enum class SurahInfoBlockKind { H2, H3, PARAGRAPH, LIST_ITEM }

/**
 * One paragraph of the surah text. [ordinal] is the number of an ordered list item (null for a
 * bullet), [indent] the nesting depth inside a list.
 */
internal data class SurahInfoBlock(
    val kind: SurahInfoBlockKind,
    val text: AnnotatedString,
    val ordinal: Int? = null,
    val indent: Int = 0,
)

/**
 * Splits the small HTML subset of `surahInfo.json` into blocks. Emphasis is kept. Links are
 * site-relative and lead nowhere in the app, so only their text stays. Other tags are dropped and
 * their text kept.
 */
internal fun parseSurahInfoHtml(html: String): List<SurahInfoBlock> = SurahInfoHtmlParser(html).parse()

private class SurahInfoHtmlParser(private val html: String) {
    private class OpenList(val ordered: Boolean) {
        /** Items seen so far at each indent level of this list. */
        val counts = mutableMapOf<Int, Int>()
    }

    private class Run(val start: Int, val bold: Boolean, val italic: Boolean)

    private val blocks = mutableListOf<SurahInfoBlock>()
    private val lists = ArrayDeque<OpenList>()
    private val text = StringBuilder()
    private val runs = mutableListOf<Run>()
    private var bold = 0
    private var italic = 0
    private var kind = SurahInfoBlockKind.PARAGRAPH
    private var ordinal: Int? = null
    private var indent = 0

    fun parse(): List<SurahInfoBlock> {
        var i = 0
        while (i < html.length) {
            val c = html[i]
            val tagEnd = if (c == '<' && isTagStart(i + 1)) html.indexOf('>', i) else -1
            when {
                tagEnd > 0 -> {
                    onTag(html.substring(i + 1, tagEnd))
                    i = tagEnd + 1
                }
                c == '&' -> i = appendEntity(i)
                else -> {
                    append(c)
                    i++
                }
            }
        }
        flush()
        return blocks
    }

    private fun isTagStart(index: Int): Boolean {
        val c = html.getOrNull(index) ?: return false
        return c.isAsciiLetter() || c == '!' || (c == '/' && html.getOrNull(index + 1)?.isAsciiLetter() == true)
    }

    private fun Char.isAsciiLetter() = this in 'a'..'z' || this in 'A'..'Z'

    private fun onTag(tag: String) {
        val closing = tag.startsWith("/")
        when (tag.removePrefix("/").takeWhile { it.isLetterOrDigit() }.lowercase()) {
            "h2" -> startBlock(if (closing) SurahInfoBlockKind.PARAGRAPH else SurahInfoBlockKind.H2)
            "h3" -> startBlock(if (closing) SurahInfoBlockKind.PARAGRAPH else SurahInfoBlockKind.H3)
            // A paragraph that opens a list item is the item itself.
            "p", "div" -> if (kind != SurahInfoBlockKind.LIST_ITEM || text.isNotBlank()) {
                startBlock(SurahInfoBlockKind.PARAGRAPH)
            }
            "ol", "ul" -> {
                startBlock(SurahInfoBlockKind.PARAGRAPH)
                if (closing) lists.removeLastOrNull() else lists.addLast(OpenList(ordered = tag.startsWith("o", true)))
            }
            "li" -> if (closing) startBlock(SurahInfoBlockKind.PARAGRAPH) else startListItem(tag)
            "br" -> lineBreak()
            "em", "i" -> italic = (italic + if (closing) -1 else 1).coerceAtLeast(0)
            "strong", "b" -> bold = (bold + if (closing) -1 else 1).coerceAtLeast(0)
        }
    }

    private fun startBlock(next: SurahInfoBlockKind) {
        flush()
        kind = next
        ordinal = null
        indent = (lists.size - 1).coerceAtLeast(0)
    }

    private fun startListItem(tag: String) {
        startBlock(SurahInfoBlockKind.LIST_ITEM)
        val extra = QL_INDENT.find(tag)?.groupValues?.get(1)?.toIntOrNull() ?: 0
        indent += extra
        val list = lists.lastOrNull() ?: return
        list.counts.keys.removeAll { it > extra }
        val number = (list.counts[extra] ?: 0) + 1
        list.counts[extra] = number
        if (list.ordered) ordinal = number
    }

    /** Source whitespace collapses to one space and never starts a block. */
    private fun append(c: Char) {
        if (c == ' ' || c == '\n' || c == '\t' || c == '\r') {
            val last = text.lastOrNull()
            if (last != null && last != ' ' && last != '\n') appendRaw(' ')
        } else {
            appendRaw(c)
        }
    }

    private fun lineBreak() {
        while (text.lastOrNull() == ' ') text.setLength(text.length - 1)
        if (text.isNotEmpty()) appendRaw('\n')
    }

    private fun appendRaw(c: Char) {
        val current = runs.lastOrNull()
        if (current == null || current.bold != bold > 0 || current.italic != italic > 0) {
            runs += Run(text.length, bold > 0, italic > 0)
        }
        text.append(c)
    }

    /** Appends the entity at [start] and returns the index after it; a bare `&` stays as it is. */
    private fun appendEntity(start: Int): Int {
        val end = html.indexOf(';', start)
        val name = if (end in start + 2..start + 10) html.substring(start + 1, end) else null
        val decoded = name?.let(::decodeEntity)
        if (decoded == null) {
            appendRaw('&')
            return start + 1
        }
        decoded.forEach(::appendRaw)
        return end + 1
    }

    private fun decodeEntity(name: String): String? = when {
        name.startsWith("#x", ignoreCase = true) -> codePoint(name.drop(2).toIntOrNull(16))
        name.startsWith("#") -> codePoint(name.drop(1).toIntOrNull())
        else -> NAMED_ENTITIES[name]
    }

    private fun codePoint(value: Int?): String? =
        value?.takeIf { it > 0 && Character.isValidCodePoint(it) }?.let { String(Character.toChars(it)) }

    private fun flush() {
        val length = text.trimEnd().length
        // Stray punctuation between two paragraphs is not a paragraph.
        if (text.any { it.isLetterOrDigit() }) {
            val annotated = buildAnnotatedString {
                append(text.substring(0, length))
                runs.forEachIndexed { index, run ->
                    val end = minOf(runs.getOrNull(index + 1)?.start ?: length, length)
                    if (run.start < end && (run.bold || run.italic)) {
                        addStyle(
                            SpanStyle(
                                fontWeight = if (run.bold) FontWeight.Bold else null,
                                fontStyle = if (run.italic) FontStyle.Italic else null,
                            ),
                            run.start,
                            end,
                        )
                    }
                }
            }
            blocks += SurahInfoBlock(kind, annotated, ordinal, indent)
        }
        text.setLength(0)
        runs.clear()
    }

    private companion object {
        val QL_INDENT = Regex("ql-indent-(\\d)")
        val NAMED_ENTITIES = mapOf(
            "amp" to "&",
            "nbsp" to "\u00A0",
            "gt" to ">",
            "lt" to "<",
            "quot" to "\"",
            "apos" to "'",
            "lsquo" to "\u2018",
            "rsquo" to "\u2019",
            "ldquo" to "\u201C",
            "rdquo" to "\u201D",
            "ndash" to "\u2013",
            "mdash" to "\u2014",
            "hellip" to "\u2026",
        )
    }
}
