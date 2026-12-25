package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.MushafWordText
import com.bayaan.nativeapp.ui.study.GlossedWord
import com.bayaan.nativeapp.ui.study.hafsPartsOf
import com.bayaan.nativeapp.ui.study.loadHafsWords
import com.bayaan.nativeapp.ui.study.pairWithGlosses
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException

/** The word-by-word grid of one Hafs verse, or of the part of it that a row holds. */
@Immutable
internal data class PlayerWordGrid(
    val verseKey: VerseKey,
    val words: List<GlossedWord>,
    val endMarker: FfiReadingWord?,
    /** Set in another rewayah's row when the grid is not exactly that row's own verse. */
    val namesHafsVerse: Boolean,
)

/**
 * The word-by-word grids of [row]; empty when there is no word-by-word data. That data is Hafs, so another
 * rewayah's row has one Hafs grid per Hafs verse it holds, cut to the row's own words (`UnitRowWordByWord`).
 */
internal suspend fun BayaanRepository.loadPlayerWordGrids(
    row: PlayerQuranRow,
    rewayah: RewayahId,
    language: LanguageCode,
    darkMode: Boolean,
    tajweedEnabled: Boolean,
): List<PlayerWordGrid> {
    val glosses = row.hafsKeys.flatMap { getWbwWords(it, language) }
    if (glosses.isEmpty()) return emptyList()
    if (rewayah == RewayahId.HAFS) {
        return listOf(
            PlayerWordGrid(
                verseKey = row.verseKey,
                words = pairWithGlosses(row.words, glosses),
                endMarker = row.words.lastOrNull { it.isAyahEnd },
                namesHafsVerse = false,
            ),
        )
    }
    val parts = hafsPartsOf(row.words, loadHafsWords(row.hafsKeys, darkMode, tajweedEnabled)).orEmpty()
    return parts.map { part ->
        PlayerWordGrid(
            verseKey = part.verseKey,
            words = pairWithGlosses(part.words, glosses),
            endMarker = part.words.lastOrNull { it.isAyahEnd },
            namesHafsVerse = parts.size > 1 || !part.isWholeVerse || row.label != part.verseKey.asKeyString(),
        )
    }
}

/** [loadPlayerWordGrids] of [row]; empty until loaded and when [enabled] is false. */
@Composable
internal fun rememberPlayerWordGrids(
    repository: BayaanRepository,
    row: PlayerQuranRow,
    rewayah: RewayahId,
    language: LanguageCode,
    darkMode: Boolean,
    tajweedEnabled: Boolean,
    enabled: Boolean,
): State<List<PlayerWordGrid>> = produceState(
    emptyList(),
    repository,
    row,
    rewayah,
    language,
    darkMode,
    tajweedEnabled,
    enabled,
    rememberDataRevision(repository),
) {
    value = if (!enabled) {
        emptyList()
    } else {
        try {
            repository.loadPlayerWordGrids(row, rewayah, language, darkMode, tajweedEnabled)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyList()
        }
    }
}

/**
 * Right-to-left columns of a word and its gloss (`WBWVerseView.tsx`): a tap is the row's own tap, a long
 * press on a word opens Word Study at that word. The word [selectedWordPosition] is tinted.
 */
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
internal fun PlayerWordGridView(
    grid: PlayerWordGrid,
    rewayah: RewayahId,
    readingAids: PlayerReadingAids,
    selectedWordPosition: Int?,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    textWeight: MushafTextWeight,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    onTap: () -> Unit,
    onWordLongPress: (VerseKey, Int) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val glossDirection = if (strings.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (rewayah != RewayahId.HAFS) {
            val notice = strings.get("player:verse.wbwHafsNotice", fallback = "Word-by-word shown in Hafs")
            Text(
                text = if (grid.namesHafsVerse) "$notice ${strings.language.numberingSystem.formatText(grid.verseKey.asKeyString())}" else notice,
                style = type.style(11f),
                color = colors.text(0.80f),
            )
        }
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                grid.words.forEach { (word, gloss) ->
                    val position = word.qulPosition.toInt()
                    val isSelected = position == selectedWordPosition
                    Column(
                        modifier = Modifier
                            .width(IntrinsicSize.Max)
                            .widthIn(min = 36.dp, max = 220.dp)
                            .background(
                                color = if (isSelected) colors.text(0.08f) else Color.Transparent,
                                shape = RoundedCornerShape(6.dp),
                            )
                            .combinedClickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                                onClick = onTap,
                                onLongClick = { onWordLongPress(word.verseKey.toAppModel(), position) },
                            )
                            .padding(horizontal = 4.dp, vertical = 2.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        MushafWordText(
                            word = word,
                            fontFamily = fontFamily,
                            fontSizeSp = fontSizeSp,
                            textColor = colors.text,
                            textWeight = textWeight,
                            tajweedEnabled = tajweedEnabled,
                            allahNameColor = allahNameColor,
                        )
                        Box(
                            modifier = Modifier
                                .fillMaxWidth(0.80f)
                                .padding(vertical = 4.dp)
                                .height(0.5.dp)
                                .background(colors.text(0.06f)),
                        )
                        val transliteration = gloss?.transliteration.orEmpty().trim()
                        if (readingAids.wbwShowTransliteration && transliteration.isNotEmpty()) {
                            GlossLine(transliteration, LayoutDirection.Ltr, 10.5f, colors.text(0.50f))
                        }
                        val translation = gloss?.translation.orEmpty().trim()
                        if (readingAids.wbwShowTranslation && translation.isNotEmpty()) {
                            GlossLine(translation, glossDirection, 11f, colors.text(0.70f))
                        }
                    }
                }
                grid.endMarker?.let { marker ->
                    Box(modifier = Modifier.padding(horizontal = 4.dp, vertical = 2.dp)) {
                        MushafWordText(
                            word = marker,
                            fontFamily = fontFamily,
                            fontSizeSp = fontSizeSp,
                            textColor = colors.text,
                            textWeight = textWeight,
                            tajweedEnabled = false,
                            allahNameColor = null,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun GlossLine(text: String, direction: LayoutDirection, sizeSp: Float, color: Color) {
    CompositionLocalProvider(LocalLayoutDirection provides direction) {
        Text(
            text = text,
            style = Bayaan.type.style(sizeSp),
            color = color,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
        )
    }
}
