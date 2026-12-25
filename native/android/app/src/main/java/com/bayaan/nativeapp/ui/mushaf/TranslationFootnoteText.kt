package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

private val SUP_FOOTNOTE_REGEX = Regex("""<sup\s+[^>]*foot_note\s*=\s*["']?([^"'\s>]+)["']?[^>]*>([^<]*)</sup>""", RegexOption.IGNORE_CASE)
private val HTML_TAG_REGEX = Regex("""<[^>]+>""")

private val FOOTNOTE_COLOR = Color(0xFF3498DB)

/**
 * A translation with its footnotes as `FormattedText.tsx` marks them: `[1]`, blue, bold and smaller, on the
 * line. Each mark carries its footnote's key as a "footnote" annotation. A text without marks gets none.
 */
internal fun translationWithFootnotes(
    rawText: String,
    plainText: String,
    footnotes: Map<String, String>,
    textSizeSp: Float,
): AnnotatedString {
    val supStyle = SpanStyle(
        fontSize = (textSizeSp * 0.75f).coerceAtLeast(10f).sp,
        fontWeight = FontWeight.Bold,
        color = FOOTNOTE_COLOR,
    )
    val matches = SUP_FOOTNOTE_REGEX.findAll(rawText).toList()
    if (matches.isEmpty()) return AnnotatedString(plainText)

    return buildAnnotatedString {
        var cursor = 0
        for (match in matches) {
            if (match.range.first > cursor) {
                val segment = rawText.substring(cursor, match.range.first)
                    .replace(HTML_TAG_REGEX, "")
                    .replace("&nbsp;", " ")
                append(segment)
            }
            val fnId = match.groupValues[1].trim()
            val label = match.groupValues[2].trim().ifEmpty { fnId }
            val lookupKey = when {
                footnotes.containsKey(fnId) -> fnId
                footnotes.containsKey(label) -> label
                else -> fnId
            }
            val start = length
            append("[$label]")
            val end = length
            addStyle(supStyle, start, end)
            addStringAnnotation(tag = "footnote", annotation = lookupKey, start = start, end = end)
            cursor = match.range.last + 1
        }
        if (cursor < rawText.length) {
            val tail = rawText.substring(cursor)
                .replace(HTML_TAG_REGEX, "")
                .replace("&nbsp;", " ")
            append(tail)
        }
    }
}
