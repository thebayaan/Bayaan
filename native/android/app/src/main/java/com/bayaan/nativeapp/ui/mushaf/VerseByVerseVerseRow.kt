package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.settings.arabicScaleToLevel
import com.bayaan.nativeapp.ui.settings.mushafActualFontSizeSp
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.verticalDp
import kotlinx.coroutines.CancellationException

/**
 * Exact `develop-ref` `VerseItem.tsx`: flat row directly on `themeSpec.pageBg` with subtle 8dp
 * fill ONLY for active audio (`text@10%/12%` monochrome), selection, search flash, or explicit
 * user highlight — NEVER bordered cards and NEVER teal fill on bookmarked verses.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun FlatReadingListVerseRow(
    entry: VerseByVerseDisplayEntry.VerseRow,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    hafsFont: FontFamily,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    fontScale: Float,
    translationFontScale: Float,
    transliterationFontScale: Float,
    arabicTextWeight: MushafTextWeight,
    showTranslations: Boolean,
    showTransliteration: Boolean,
    wordGrids: List<InlineWordGrid>,
    wbwShowTranslation: Boolean,
    wbwShowTransliteration: Boolean,
    isPlayingVerse: Boolean,
    isBookmarked: Boolean,
    hasNote: Boolean,
    highlight: VerseHighlight?,
    isSelected: Boolean,
    isSearchFlash: Boolean,
    onWordTap: (VerseKey, Int) -> Unit,
    onTap: () -> Unit,
    /** Null for the unnumbered basmala, which has no number, no actions and no menu. */
    onOpenActions: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    val readingVerse = entry.readingVerse
    val verseKey = entry.verseKey

    // Strictly monochrome active playback tint (`text@10%/12%`); bookmarks never fill card teal!
    val rowBgTint: Color = when {
        // RN lights a selected verse, and the one a search went to, at 6%.
        isSelected -> themeSpec.text.copy(alpha = 0.06f)
        isPlayingVerse -> themeSpec.activeVerseFill
        isSearchFlash -> themeSpec.text.copy(alpha = 0.06f)
        highlight != null && highlight.colorHex.isNotBlank() ->
            MushafVisualTokens.resolveHighlightTint(highlight.colorHex)
        else -> Color.Transparent
    }

    val badgeLabel = RustQuranMetadata.formatText(
        strings.language.numberingSystem,
        readingVerse.displayLabel?.takeIf { it.isNotBlank() } ?: verseKey.asKeyString(),
    )
    val arabicSizeSp = mushafActualFontSizeSp(arabicScaleToLevel(fontScale))

    Column(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(if (entry.isEvenTheme) themeSpec.text.copy(alpha = 0.12f) else Color.Transparent)
                .background(rowBgTint)
                .combinedClickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onTap,
                    onLongClick = onOpenActions,
                )
                .semantics { selected = isPlayingVerse }
                .testTag("reading_list_row_${readingVerse.rowKey}")
                .padding(horizontal = 8.dp, vertical = verticalDp(12f)),
        ) {
            // 1. Minimalist Verse Header Row (`VerseItem.tsx:582,940-952`):
            // 6dp pill badge (4dp horizontal pad, text@8% fill) + 4dp gap to 12dp indicators + `...` ONLY
            if (onOpenActions != null) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(themeSpec.text.copy(alpha = 0.08f))
                                .padding(horizontal = 4.dp, vertical = 3.dp),
                        ) {
                            Text(
                                text = badgeLabel,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                color = themeSpec.text,
                            )
                        }
                        if (isBookmarked) {
                            Icon(
                                imageVector = BayaanMushafIcons.BookmarkOutline,
                                contentDescription = strings.get("common:terms.bookmark", fallback = "Bookmark"),
                                tint = themeSpec.text.copy(alpha = 0.70f),
                                modifier = Modifier.size(12.dp),
                            )
                        }
                        if (hasNote) {
                            Icon(
                                imageVector = BayaanMushafIcons.FileText,
                                contentDescription = strings.get("collection:collectionScreen.notes", fallback = "Notes"),
                                tint = themeSpec.text.copy(alpha = 0.70f),
                                modifier = Modifier.size(12.dp),
                            )
                        }
                    }

                    IconButton(
                        onClick = onOpenActions,
                        modifier = Modifier.size(26.dp),
                    ) {
                        Icon(
                            imageVector = BayaanMushafIcons.EllipsisHorizontal,
                            contentDescription = strings.get("player:a11y.moreOptions", fallback = "More options"),
                            tint = themeSpec.text.copy(alpha = 0.50f),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }

                Spacer(modifier = Modifier.height(verticalDp(6f)))
            }

            // 2. Arabic Verse OR Inline WBW Replacement (`WBWVerseView.tsx`: WBW REPLACES Arabic, never duplicates!)
            if (wordGrids.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    wordGrids.forEach { grid ->
                        grid.hafsNotice?.let { notice ->
                            Text(text = notice, fontSize = 11.sp, color = themeSpec.textSecondary)
                        }
                        WbwInlineColumnsBlock(
                            grid = grid,
                            tajweedEnabled = tajweedEnabled,
                            allahNameColor = allahNameColor,
                            showTranslation = wbwShowTranslation,
                            showTransliteration = wbwShowTransliteration,
                            arabicSizeSp = arabicSizeSp,
                            textWeight = arabicTextWeight,
                            themeSpec = themeSpec,
                            arabicFont = hafsFont,
                            onWordTap = onWordTap,
                            onLongPress = onOpenActions,
                        )
                    }
                }
            } else {
                val diffWordIds = remember(entry.diffWordIds) { entry.diffWordIds.mapTo(HashSet()) { it.toUInt() } }
                MushafVerseText(
                    words = readingVerse.words,
                    fontFamily = arabicFont,
                    fontSizeSp = arabicSizeSp,
                    textColor = themeSpec.text,
                    textWeight = arabicTextWeight,
                    tajweedEnabled = tajweedEnabled && rewayah == RewayahId.HAFS,
                    allahNameColor = allahNameColor,
                    // As in RN, this text takes no word taps: Word Study opens from the word-by-word grid.
                    onWordTap = { _, _ -> onTap() },
                    onTap = onTap,
                    onLongPress = onOpenActions,
                    textAlign = if (onOpenActions != null) TextAlign.Start else TextAlign.Center,
                    markedWordIds = diffWordIds,
                    markedWordColor = entry.diffBackground ?: BayaanSemantic.RewayahDiffBackground,
                    silahSpans = entry.silahSpans,
                    silahColor = entry.silahColor,
                    modifier = Modifier.testTag("reading_list_arabic_verse_${readingVerse.rowKey}"),
                )
            }

            if (showTransliteration) {
                VerseTransliteration(verseKey = verseKey, themeSpec = themeSpec, fontScale = transliterationFontScale)
            }

            // 3. Parallel Multi-Translations (18sp default, clickable inline superscripts, italic 11sp attribution)
            val translations = remember(entry.translations) { entry.translations.filter { it.text.isNotBlank() } }
            if (showTranslations && translations.isNotEmpty()) {
                Spacer(modifier = Modifier.height(10.dp))
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    translations.forEach { translation ->
                        ReadingListTranslationBlock(
                            translation = translation,
                            themeSpec = themeSpec,
                            translationFontScale = translationFontScale,
                            onTap = onTap,
                            onLongPress = onOpenActions,
                        )
                    }
                }
            }
            if (showTranslations) {
                entry.translationNotes.forEach { note ->
                    Text(
                        text = note,
                        fontSize = 11.sp,
                        color = themeSpec.text.copy(alpha = 0.60f),
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
        }

        // Hairline separator between flat verse rows
        HorizontalDivider(
            // RN's rounded row corners cut the line short.
            modifier = Modifier.padding(horizontal = 7.dp),
            thickness = Dp.Hairline,
            color = themeSpec.edgeBorderColor,
        )
    }
}

/** The Hafs transliteration of a Hafs row (it never spells another rewayah's reading). */
@Composable
private fun VerseTransliteration(verseKey: VerseKey, themeSpec: ReadingThemeSpec, fontScale: Float) {
    val repository = LocalBayaanRepository.current ?: return
    val transliteration by produceState("", repository, verseKey) {
        value = try {
            repository.getVerseTransliterationMarkup(verseKey)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            ""
        }
    }
    if (transliteration.isBlank()) return
    val sizeSp = (18f * fontScale).coerceIn(10f, 46f)
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Text(
            text = remember(transliteration) { transliterationText(transliteration) },
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp * 1.4f).sp,
            color = themeSpec.text,
            modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
        )
    }
}
