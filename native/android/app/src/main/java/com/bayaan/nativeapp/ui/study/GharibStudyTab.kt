package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.rememberArabicUiFontFamily

private const val LONG_GHARIB_GLOSS_LIMIT = 400

// ═════════════════════════════════════════════════════════════════════════════
// 1. GHARIB AL-QURAN (غريب القرآن) — Rare & Classical Word Definitions
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun GharibStudyTab(
    bundle: WordStudyBundle?,
    sources: List<WordStudySource>,
    palette: StudyPalette,
    fontScale: Float,
    isLoading: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val entries = bundle?.gharibEntries.orEmpty()
    val sourcesById = remember(sources, bundle) {
        (sources + bundle?.sources.orEmpty()).associateBy { it.id }
    }
    val arabicFontFamily = rememberStudyArabicFontFamily(hafsStudyScript())
    val wordText = rememberVerseWordText(bundle?.verseKey)

    if (isLoading && entries.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (entries.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordStudy.gharib.title", "Arabic meaning"),
            message = strings.get("common:status.noResults", "No results found"),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = "${strings.get("sheets:wordStudy.gharib.title", "Arabic meaning")} (${strings.formatNumber(entries.size)})",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            letterSpacing = 0.sp,
            color = palette.accent,
            modifier = Modifier.semantics { heading() },
        )

        entries.forEach { entry ->
            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    entry.wordFrom?.let { from ->
                        WordRangeBadge(from = from, to = entry.wordTo ?: from, palette = palette)
                    }
                    GharibEntryBody(
                        entry = entry,
                        source = sourcesById[entry.sourceId],
                        // An entry placed on no word has only the book's own heading to name it.
                        quote = if (entry.wordFrom == null) null else gharibQuote(entry, includeSingleWord = true, wordText),
                        heading = entry.headword.takeIf { entry.wordFrom == null },
                        palette = palette,
                        arabicFontFamily = arabicFontFamily,
                        fontScale = fontScale,
                    )
                }
            }
        }
        GharibSourcesLine(entries, sourcesById, palette)
    }
}

/** Inline Gharib section embedded inside `WordCard` for the focused word. */
@Composable
internal fun InlineWordGharibSection(
    entries: List<GharibEntry>,
    sources: List<WordStudySource>,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
    wordText: (Int) -> String? = { null },
    onOpenAllGharib: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val sourcesById = remember(sources) { sources.associateBy { it.id } }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        WordSectionTitle(
            title = strings.get("sheets:wordStudy.gharib.title", "Arabic meaning"),
            palette = palette,
            onOpenAll = onOpenAllGharib,
        )
        entries.forEachIndexed { index, entry ->
            if (index > 0) HorizontalDivider(color = palette.rowDivider)
            GharibEntryBody(
                entry = entry,
                source = sourcesById[entry.sourceId],
                quote = gharibQuote(entry, includeSingleWord = false, wordText),
                heading = null,
                palette = palette,
                arabicFontFamily = arabicFontFamily,
                fontScale = fontScale,
            )
        }
        GharibSourcesLine(entries, sourcesById, palette)
    }
}

/**
 * The mushaf's own words an entry explains. The book's spelling of them is never shown as Quran text;
 * null when a word is unknown, or for one word unless [includeSingleWord].
 */
internal fun gharibQuote(
    entry: GharibEntry,
    includeSingleWord: Boolean,
    wordText: (Int) -> String?,
): String? {
    val from = entry.wordFrom ?: return null
    val to = (entry.wordTo ?: from).coerceAtLeast(from)
    if (to == from && !includeSingleWord) return null
    return quoteWords(from..to, wordText)
}

/** [text] cut near [max] characters at a space, with an ellipsis (`word-study/text.ts` `cutText`). */
internal fun cutText(text: String, max: Int): String {
    if (text.length <= max) return text
    val space = text.lastIndexOf(' ', max)
    return "${text.take(if (space > max * 0.75f) space else max).trimEnd()}…"
}

@Composable
private fun GharibEntryBody(
    entry: GharibEntry,
    source: WordStudySource?,
    quote: String?,
    heading: String?,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
) {
    val arabicUiFont = rememberArabicUiFontFamily()
    val scale = fontScale.coerceIn(0.85f, 1.4f)
    val isLong = entry.gloss.length > LONG_GHARIB_GLOSS_LIMIT
    var isOpen by remember(entry) { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = buildAnnotatedString {
                        if (quote != null) {
                            withStyle(SpanStyle(fontWeight = FontWeight.Bold, fontFamily = arabicFontFamily)) {
                                append("«$quote» ")
                            }
                        } else if (!heading.isNullOrBlank()) {
                            withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append("$heading: ") }
                        }
                        append(if (isLong && !isOpen) cutText(entry.gloss, LONG_GHARIB_GLOSS_LIMIT) else entry.gloss)
                    },
                    fontFamily = arabicUiFont,
                    fontSize = (14.5f * scale).sp,
                    lineHeight = (24f * scale).sp,
                    letterSpacing = 0.sp,
                    color = palette.text,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (entry.note.isNotBlank()) {
                    Text(
                        text = entry.note,
                        fontFamily = arabicUiFont,
                        fontSize = 13.5.sp,
                        lineHeight = 22.sp,
                        letterSpacing = 0.sp,
                        color = palette.textSecondary,
                    )
                }
                if (source != null) {
                    Text(
                        text = "${source.nameAr} — ${source.authorAr}",
                        fontFamily = arabicUiFont,
                        fontSize = 11.5.sp,
                        letterSpacing = 0.sp,
                        color = palette.textTertiary,
                    )
                }
            }
        }
        if (isLong) ShowMoreButton(isOpen = isOpen, palette = palette, onToggle = { isOpen = !isOpen })
    }
}

@Composable
private fun GharibSourcesLine(
    entries: List<GharibEntry>,
    sourcesById: Map<Long, WordStudySource>,
    palette: StudyPalette,
) {
    val strings = LocalBayaanStrings.current
    entries.mapNotNull { sourcesById[it.sourceId]?.via(strings) }
        .filter { it.isNotBlank() }
        .distinct()
        .forEach { via ->
            Text(
                text = strings.format(
                    "sheets:wordStudy.gharib.sources",
                    mapOf("source" to isolated(via)),
                    fallback = "Text from ${isolated(via)}.",
                ),
                fontSize = 11.5.sp,
                lineHeight = 17.sp,
                color = palette.textTertiary,
            )
        }
}
