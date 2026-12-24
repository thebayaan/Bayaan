package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

private val SUP_FOOTNOTE_REGEX = Regex("""<sup\s+[^>]*foot_note\s*=\s*["']?([^"'\s>]+)["']?[^>]*>([^<]*)</sup>""", RegexOption.IGNORE_CASE)
private val HTML_TAG_REGEX = Regex("""<[^>]+>""")

/**
 * Exact `develop-ref` `VerseItem.tsx` translation block:
 * - Default `18.sp` body scaled by `translationFontScale`
 * - Clickable inline superscript footnote numbers (`<sup>`) toggling inline footnote card (no `"Footnotes (N)"` button)
 * - Italic `11.sp` `text@60%` edition attribution (`"Saheeh International"`)
 */
@Composable
internal fun ReadingListTranslationBlock(
    translation: VerseTranslation,
    themeSpec: ReadingThemeSpec,
    translationFontScale: Float,
    onTap: () -> Unit,
    onLongPress: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnLongPress by rememberUpdatedState(onLongPress)
    val haptics = LocalHapticFeedback.current
    var activeFootnoteKey by remember(translation.editionId, translation.verseKey) {
        mutableStateOf<String?>(null)
    }
    val dir = if (translation.direction == TextDirection.RTL) LayoutDirection.Rtl else LayoutDirection.Ltr
    val bodySizeSp = (18f * translationFontScale).coerceIn(10f, 46f)
    val supSizeSp = (bodySizeSp * 0.62f).coerceAtLeast(10f)
    val supColor = themeSpec.textSecondary

    val annotatedBody = remember(translation.rawText, translation.text, translation.footnotes, supSizeSp, supColor) {
        buildTranslationAnnotatedWithSuperscripts(
            rawText = translation.rawText,
            plainText = translation.text,
            footnotes = translation.footnotes,
            supSizeSp = supSizeSp,
            supColor = supColor,
        )
    }
    var textLayout by remember { mutableStateOf<TextLayoutResult?>(null) }

    CompositionLocalProvider(LocalLayoutDirection provides dir) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = annotatedBody,
                fontSize = bodySizeSp.sp,
                lineHeight = (bodySizeSp * 1.50f).sp,
                color = themeSpec.text.copy(alpha = 0.90f),
                onTextLayout = { textLayout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .pointerInput(annotatedBody) {
                        detectTapGestures(
                            onLongPress = {
                                latestOnLongPress?.let { open ->
                                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                    open()
                                }
                            },
                            onTap = { position ->
                                val key = textLayout?.let { footnoteKeyAt(it, annotatedBody, position) }
                                if (key != null) {
                                    activeFootnoteKey = if (activeFootnoteKey == key) null else key
                                } else {
                                    latestOnTap()
                                }
                            },
                        )
                    },
            )

            // Expandable inline footnote card shown only when a superscript marker is tapped
            val expandedKey = activeFootnoteKey
            if (expandedKey != null) {
                val expandedBody = translation.footnotes[expandedKey]?.takeIf { it.isNotBlank() }
                    ?: strings.get(
                        "player:verse.footnoteContentUnavailable",
                        fallback = "Footnote content not available",
                    )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 4.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(themeSpec.text.copy(alpha = 0.05f))
                        .clickable { activeFootnoteKey = null }
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                ) {
                    Text(
                        text = "$expandedKey. $expandedBody",
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                        color = themeSpec.textSecondary,
                    )
                }
            }

            if (translation.editionName.isNotBlank()) {
                Text(
                    text = translation.editionName,
                    fontSize = 11.sp,
                    fontStyle = FontStyle.Italic,
                    color = themeSpec.text.copy(alpha = 0.60f),
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
        }
    }
}

private fun buildTranslationAnnotatedWithSuperscripts(
    rawText: String,
    plainText: String,
    footnotes: Map<String, String>,
    supSizeSp: Float,
    supColor: Color,
): AnnotatedString {
    val supStyle = SpanStyle(
        fontSize = supSizeSp.sp,
        fontWeight = FontWeight.SemiBold,
        color = supColor,
        baselineShift = BaselineShift.Superscript,
    )
    val matches = SUP_FOOTNOTE_REGEX.findAll(rawText).toList()
    if (matches.isEmpty()) {
        return buildAnnotatedString {
            append(plainText)
            if (footnotes.isNotEmpty()) {
                footnotes.keys.sortedBy { it.toIntOrNull() ?: Int.MAX_VALUE }.forEachIndexed { idx, key ->
                    append(if (idx == 0) " " else ",")
                    val s = length
                    append(key)
                    val e = length
                    addStyle(supStyle, s, e)
                    addStringAnnotation(tag = "footnote", annotation = key, start = s, end = e)
                }
            }
        }
    }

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
            append(label)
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
