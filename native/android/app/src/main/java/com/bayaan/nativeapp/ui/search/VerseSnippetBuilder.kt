package com.bayaan.nativeapp.ui.search

import com.bayaan.core.models.MushafWord as FfiMushafWord
import com.bayaan.nativeapp.core.model.SearchMatchSpan

/** Words kept before the first matched word when a long verse is windowed (`verseSnippet.ts:11`). */
private const val VERSE_SNIPPET_LEAD_WORDS: Int = 5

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
        // RN draws the number of a verse that is shown to its end.
        val number = words.lastOrNull { it.isAyahEnd && it.text.isNotBlank() }
        if (to == total && number != null) sb.append(' ').append(number.text)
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
