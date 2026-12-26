package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.study.GlossedWord
import com.bayaan.nativeapp.ui.study.hafsPartsOf
import com.bayaan.nativeapp.ui.study.loadHafsWords
import com.bayaan.nativeapp.ui.study.pairWithGlosses
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException

/** One word-by-word grid of a row: the words of one Hafs verse with their glosses. */
@Immutable
internal data class InlineWordGrid(
    val words: List<GlossedWord>,
    val endMarker: FfiReadingWord?,
    val hafsNotice: String? = null,
)

/** The grids of another rewayah's rows; [notices] gives the Hafs label without and with the verse. */
internal suspend fun BayaanRepository.loadInlineWordGrids(
    verses: List<FfiReadingVerse>,
    language: LanguageCode,
    isDark: Boolean,
    tajweedEnabled: Boolean,
    notices: (VerseKey) -> Pair<String, String>,
): Map<String, List<InlineWordGrid>> {
    val hafsKeys = verses.flatMap { verse -> verse.words.map { it.verseKey.toAppModel() } }.distinct()
    val hafsWords = loadHafsWords(hafsKeys, isDark, tajweedEnabled)
    val glosses = hafsKeys.associateWith { getWbwWords(it, language) }
    return verses.mapNotNull { verse ->
        val parts = hafsPartsOf(verse.words, hafsWords) ?: return@mapNotNull null
        verse.rowKey to parts.map { part ->
            val (notice, noticeWithVerse) = notices(part.verseKey)
            val isSameVerse = parts.size == 1 && part.isWholeVerse && verse.unitKey == part.verseKey.asKeyString()
            InlineWordGrid(
                words = pairWithGlosses(part.words, glosses[part.verseKey].orEmpty()),
                endMarker = part.words.lastOrNull { it.isAyahEnd },
                hafsNotice = if (isSameVerse) notice else noticeWithVerse,
            )
        }
    }.toMap()
}

/**
 * The word-by-word grids of the page's rows, by row key; none while they load. A Hafs row pairs its own
 * words. Word-by-word data is Hafs, so another rewayah's row shows one grid per Hafs verse it holds, cut
 * to the row's own words and labelled as Hafs (`UnitRowWordByWord`). They are read once for the page:
 * read by each row, they were read again every time a row came back into view.
 */
@Composable
internal fun rememberInlineWordGrids(
    entries: List<VerseByVerseDisplayEntry>,
    rewayah: RewayahId,
    isDark: Boolean,
    tajweedEnabled: Boolean,
): Map<String, List<InlineWordGrid>> {
    val rows = remember(entries) { entries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>() }
    if (rewayah == RewayahId.HAFS) {
        return remember(rows) {
            rows.filter { it.wbwWords.isNotEmpty() }.associate { row ->
                val words = row.readingVerse.words
                row.readingVerse.rowKey to
                    listOf(InlineWordGrid(pairWithGlosses(words, row.wbwWords), words.lastOrNull { it.isAyahEnd }))
            }
        }
    }
    val repository = LocalBayaanRepository.current ?: return emptyMap()
    val strings = LocalBayaanStrings.current
    val verses = remember(rows) { rows.map { it.readingVerse } }
    val grids by produceState(
        emptyMap<String, List<InlineWordGrid>>(),
        repository,
        verses,
        strings,
        isDark,
        tajweedEnabled,
    ) {
        val notice = strings.get("player:verse.wbwHafsNotice", fallback = "Word-by-word shown in Hafs")
        value = try {
            repository.loadInlineWordGrids(verses, strings.language, isDark, tajweedEnabled) { hafsVerse ->
                val label = RustQuranMetadata.formatText(strings.language.numberingSystem, hafsVerse.asKeyString())
                notice to "$notice $label"
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyMap()
        }
    }
    return grids
}

/**
 * Exact `develop-ref` `WBWVerseView.tsx`: replaces the Arabic verse paragraph with borderless
 * transparent RTL columns (`Tajweed Arabic -> 80%-width text@6% hairline divider -> italic
 * transliteration (textSecondary@50%) -> translation (text@70%)`) plus inline Ayah End Marker.
 * ZERO white chip boxes, ZERO borders, ZERO speaker icons.
 */
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
internal fun WbwInlineColumnsBlock(
    grid: InlineWordGrid,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    showTranslation: Boolean,
    showTransliteration: Boolean,
    arabicSizeSp: Float,
    textWeight: MushafTextWeight,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    onWordTap: (VerseKey, Int) -> Unit,
    onLongPress: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    val glossLayoutDir = if (strings.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            grid.words.forEach { (word, wbw) ->
                Column(
                    // Not clipped: tall marks reach above the word's box.
                    modifier = Modifier
                        .width(IntrinsicSize.Max)
                        .widthIn(min = 36.dp, max = 220.dp)
                        .combinedClickable(
                            onClick = { onWordTap(word.verseKey.toAppModel(), word.qulPosition.toInt()) },
                            onLongClick = onLongPress,
                        )
                        .padding(horizontal = 2.dp, vertical = 2.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    MushafWordText(
                        word = word,
                        fontFamily = arabicFont,
                        fontSizeSp = arabicSizeSp,
                        textColor = themeSpec.text,
                        textWeight = textWeight,
                        tajweedEnabled = tajweedEnabled,
                        allahNameColor = allahNameColor,
                    )
                    if (showTransliteration || showTranslation) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth(0.80f)
                                .padding(vertical = 3.dp)
                                .height(0.8.dp)
                                .background(themeSpec.text.copy(alpha = 0.06f)),
                        )
                    }
                    if (showTransliteration && !wbw?.transliteration.isNullOrBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                            Text(
                                text = wbw?.transliteration.orEmpty(),
                                fontSize = 10.5.sp,
                                fontStyle = FontStyle.Italic,
                                fontWeight = FontWeight.Normal,
                                color = themeSpec.textSecondary.copy(alpha = 0.50f),
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis,
                                textAlign = TextAlign.Center,
                            )
                        }
                    }
                    if (showTranslation && !wbw?.translation.isNullOrBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides glossLayoutDir) {
                            Text(
                                text = wbw?.translation.orEmpty().trim(),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Normal,
                                color = themeSpec.text.copy(alpha = 0.70f),
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                textAlign = TextAlign.Center,
                                lineHeight = 14.sp,
                            )
                        }
                    }
                }
            }

            grid.endMarker?.let { marker ->
                Box(modifier = Modifier.padding(horizontal = 2.dp, vertical = 2.dp)) {
                    MushafWordText(
                        word = marker,
                        fontFamily = arabicFont,
                        fontSizeSp = arabicSizeSp,
                        textColor = themeSpec.text,
                        textWeight = textWeight,
                        tajweedEnabled = false,
                        allahNameColor = null,
                    )
                }
            }
        }
    }
}
