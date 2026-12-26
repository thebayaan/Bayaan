package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings

private const val LONG_PASSAGE_CHAR_LIMIT = 700

@Composable
internal fun IrabBooksPassagesView(
    booksTab: WordStudyBooksTabData?,
    fallbackPassages: List<IrabPassage>,
    isLoading: Boolean,
    rewayah: RewayahId,
    palette: StudyPalette,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val bookFont = rememberIrabScheherazadeFontFamily()
    val textScale = fontScale.coerceIn(0.85f, 1.5f)
    var expandedIds by remember { mutableStateOf<Set<Long>>(emptySet()) }

    val groups = remember(booksTab, fallbackPassages) {
        booksTab?.groups.orEmpty()
            .map { group -> group.verseKeys to group.books.flatMap { it.passages } }
            .filter { it.second.isNotEmpty() }
            .ifEmpty { if (fallbackPassages.isEmpty()) emptyList() else listOf(emptyList<VerseKey>() to fallbackPassages) }
    }
    // Which verses a page discusses is plain only when the reader selected one Hafs verse.
    val showsVerses = rewayah != RewayahId.HAFS || booksTab?.verseKeys.orEmpty().size > 1

    if (isLoading && groups.isEmpty()) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 32.dp),
            contentAlignment = Alignment.Center,
        ) {
            CircularProgressIndicator(
                color = palette.accent,
                modifier = Modifier.size(28.dp),
            )
        }
        return
    }

    if (groups.isEmpty()) {
        Text(
            text = strings.get("sheets:irab.noBooks", "These books have no passage for this verse."),
            fontSize = 14.sp,
            color = palette.textTertiary,
        )
        return
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = strings.get(
                "sheets:irab.booksNote",
                "Each passage is the page of the book that discusses this verse, so it can also cover the verses around it.",
            ),
            fontSize = 12.sp,
            lineHeight = 18.sp,
            color = palette.textTertiary,
        )

        groups.forEach { (verseKeys, passages) ->
            if (showsVerses && verseKeys.isNotEmpty()) {
                Text(
                    text = hafsVerseRef(strings.localizeDigits(verseRangeLabel(verseKeys)), rewayah, strings),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.textSecondary,
                    modifier = Modifier.semantics { heading() },
                )
            }
            passages.forEach { passage ->
                val isLong = passage.text.length > LONG_PASSAGE_CHAR_LIMIT
                val isOpen = passage.id in expandedIds
                val toggle = { expandedIds = if (isOpen) expandedIds - passage.id else expandedIds + passage.id }
                StudyCard(palette = palette) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = passage.bookNameAr,
                                fontSize = 14.5.sp,
                                fontWeight = FontWeight.Bold,
                                letterSpacing = 0.sp,
                                color = palette.accent,
                                modifier = Modifier.fillMaxWidth(),
                            )
                            Text(
                                text = passage.authorAr,
                                fontSize = 12.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        passageReference(passage, strings)?.let { reference ->
                            Text(
                                text = reference,
                                fontSize = 12.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary,
                            )
                        }
                        HorizontalDivider(color = palette.rowDivider)
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = if (isLong && !isOpen) {
                                    passage.text.take(LONG_PASSAGE_CHAR_LIMIT).trimEnd() + "…"
                                } else {
                                    passage.text
                                },
                                style = TextStyle(textAlign = TextAlign.Right, textDirection = TextDirection.Rtl),
                                fontFamily = bookFont,
                                fontSize = (17f * textScale).sp,
                                lineHeight = (31f * textScale).sp,
                                letterSpacing = 0.sp,
                                color = palette.text,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        if (isLong) {
                            Box(
                                contentAlignment = Alignment.CenterStart,
                                modifier = Modifier
                                    .heightIn(min = 44.dp)
                                    .clickable(role = Role.Button, onClick = toggle)
                                    .expandable(isOpen, toggle),
                            ) {
                                Text(
                                    text = if (isOpen) {
                                        strings.get("sheets:irab.readLess", "Show less")
                                    } else {
                                        strings.get("sheets:irab.readMore", "Read more")
                                    },
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    letterSpacing = 0.sp,
                                    color = palette.accent,
                                )
                            }
                        }
                    }
                }
            }
        }

        Text(
            text = strings.get("sheets:irab.booksSources", "Text from Quranpedia (quranpedia.net)."),
            fontSize = 11.5.sp,
            color = palette.textTertiary,
        )
    }
}

/** "Vol. 1, p. 23"; null when the book gives neither. */
internal fun passageReference(passage: IrabPassage, strings: BayaanStrings): String? {
    val part = passage.part?.takeIf { it.isNotBlank() } ?: return null
    val page = passage.page?.takeIf { it.isNotBlank() } ?: return null
    // Digit by digit: a page number takes no thousands separator.
    fun digits(value: String) = value.map { if (it in '0'..'9') strings.formatNumber(it - '0') else it.toString() }.joinToString("")
    return strings.format(
        "sheets:irab.passageRef",
        mapOf("part" to digits(part), "page" to digits(page)),
        fallback = "Vol. ${digits(part)}, p. ${digits(page)}",
    )
}
