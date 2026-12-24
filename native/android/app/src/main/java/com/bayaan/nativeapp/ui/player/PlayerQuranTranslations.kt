package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseKey

private val SUP_FOOTNOTE_REGEX = Regex("""<sup[^>]*foot_note=["']?([^"'\s>]+)["']?[^>]*>(.*?)</sup>""")
private val HTML_TAG_REGEX = Regex("""<[^>]+>""")

@Immutable
internal data class PlayerTranslationEditionIds(
    val ids: List<String>,
)

@Immutable
internal data class PlayerTranslationItem(
    val editionId: String,
    val editionName: String,
    val plainText: String,
    val rawText: String,
    val isRtl: Boolean,
    val footnotes: Map<String, String>,
)

@Composable
internal fun rememberPlayerTranslations(
    repository: BayaanRepository,
    verseKeys: List<VerseKey>,
    editionIds: PlayerTranslationEditionIds,
    fallbackEditionId: String,
    enabled: Boolean,
): State<List<PlayerTranslationItem>> = produceState(
    initialValue = emptyList(),
    repository,
    verseKeys,
    editionIds,
    fallbackEditionId,
    enabled,
) {
    if (!enabled) {
        value = emptyList()
        return@produceState
    }
    val items = verseKeys.flatMap { loadTranslations(repository, it, editionIds, fallbackEditionId) }
    // A row of several Hafs verses names each edition once, after the last of them.
    value = items.groupBy { it.editionId }.values.flatMap { edition ->
        edition.mapIndexed { index, item -> if (index == edition.lastIndex) item else item.copy(editionName = "") }
    }
}

private suspend fun loadTranslations(
    repository: BayaanRepository,
    verseKey: VerseKey,
    editionIds: PlayerTranslationEditionIds,
    fallbackEditionId: String,
): List<PlayerTranslationItem> {
    val rich = safeLoad { repository.verseTranslations(verseKey, editionIds.ids) }.orEmpty().mapNotNull { t ->
        val plain = t.text.trim()
        if (plain.isEmpty()) {
            null
        } else {
            PlayerTranslationItem(
                editionId = t.editionId,
                editionName = t.editionName,
                plainText = plain,
                rawText = t.rawText.ifBlank { plain },
                isRtl = t.direction == FfiTextDirection.RTL,
                footnotes = t.footnotes,
            )
        }
    }
    if (rich.isNotEmpty()) return rich
    val fallback = safeLoad { repository.getVerseTranslation(verseKey, fallbackEditionId) }
        ?.takeIf { it.text.isNotBlank() }
        ?: return emptyList()
    return listOf(
        PlayerTranslationItem(
            editionId = fallback.editionId,
            editionName = fallback.editionId.replaceFirstChar { it.uppercase() },
            plainText = fallback.text.trim(),
            rawText = fallback.text.trim(),
            isRtl = fallback.direction == TextDirection.RTL,
            footnotes = emptyMap(),
        ),
    )
}

internal fun buildPlayerTranslationAnnotated(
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
                    val start = length
                    append(key)
                    val end = length
                    addStyle(supStyle, start, end)
                    addStringAnnotation(tag = "footnote", annotation = key, start = start, end = end)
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
