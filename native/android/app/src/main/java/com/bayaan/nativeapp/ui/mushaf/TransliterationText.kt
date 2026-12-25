package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration

private val STYLE_TAG = Regex("</?(b|strong|i|u)>", RegexOption.IGNORE_CASE)

/**
 * A verse's transliteration as `FormattedTextRenderer` draws it: long vowels and emphatic letters are
 * underlined, letters that are not read are bold.
 */
internal fun transliterationText(markup: String): AnnotatedString = buildAnnotatedString {
    var depth = 0
    var at = 0
    for (tag in STYLE_TAG.findAll(markup)) {
        append(markup, at, tag.range.first)
        at = tag.range.last + 1
        if (tag.value.startsWith("</")) {
            if (depth > 0) {
                pop()
                depth--
            }
        } else {
            pushStyle(
                when (tag.groupValues[1].lowercase()) {
                    "u" -> SpanStyle(textDecoration = TextDecoration.Underline)
                    "i" -> SpanStyle(fontStyle = FontStyle.Italic)
                    else -> SpanStyle(fontWeight = FontWeight.Bold)
                },
            )
            depth++
        }
    }
    append(markup, at, markup.length)
}
