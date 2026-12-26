package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.MushafVerseText
import com.bayaan.nativeapp.ui.mushaf.footnoteActions
import com.bayaan.nativeapp.ui.mushaf.footnoteKeyAt
import com.bayaan.nativeapp.ui.mushaf.translationWithFootnotes
import com.bayaan.nativeapp.ui.mushaf.transliterationText
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.verticalDp

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun PlayerVerseRow(
    row: PlayerQuranRow,
    translations: List<PlayerTranslationItem>,
    transliteration: String,
    wordGrids: List<PlayerWordGrid>,
    readingAids: PlayerReadingAids,
    rewayah: RewayahId,
    active: Boolean,
    selection: PlayerVerseSelection?,
    isBookmarked: Boolean,
    hasNote: Boolean,
    highlightTint: Color?,
    numbering: NumberingSystem,
    arabicFont: FontFamily,
    wordGridFont: FontFamily,
    arabicTextWeight: MushafTextWeight,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    rewayahMarks: PlayerRewayahMarks?,
    arabicFontScale: Float,
    translationFontScale: Float,
    onTap: () -> Unit,
    onWordLongPress: (VerseKey, Int) -> Unit,
    onOpenVerseActions: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnOpenVerseActions by rememberUpdatedState(onOpenVerseActions)

    val rowShape = RoundedCornerShape(8.dp)
    val rowBackground = when {
        selection != null -> colors.text(0.06f)
        active -> colors.text(0.12f)
        else -> highlightTint ?: Color.Transparent
    }

    var activeFootnote by remember(row.key) { mutableStateOf<Pair<String, String>?>(null) }

    // The ranges of the size steppers in the settings, whole.
    val arabicSizeSp = 25f * arabicFontScale.coerceIn(0.75f, 1.80f)
    val translationSizeSp = 18f * translationFontScale.coerceIn(0.55f, 2.60f)
    val translationLineHeightSp = translationSizeSp * 1.45f

    Column(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(rowShape)
                .background(rowBackground, rowShape)
                .combinedClickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onTap,
                    onLongClick = onOpenVerseActions,
                )
                .semantics { selected = active }
                .testTag("player_verse_${row.key}")
                .padding(horizontal = 10.dp, vertical = verticalDp(12f)),
            verticalArrangement = Arrangement.spacedBy(verticalDp(8f)),
        ) {
            // Compact verse metadata row (`surah:ayah` text@8% pill + 12dp BookmarkOutline + `...` button)
            if (row.label != null) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(colors.text(0.08f), RoundedCornerShape(6.dp))
                                .padding(horizontal = 6.dp, vertical = 2.dp),
                        ) {
                            Text(
                                text = numbering.formatText(row.label),
                                style = type.style(12f, FontWeight.Medium),
                                color = colors.text,
                            )
                        }
                        if (isBookmarked) {
                            Icon(
                                imageVector = BayaanMushafIcons.BookmarkOutline,
                                contentDescription = strings.get("common:terms.bookmark", fallback = "Bookmark"),
                                tint = colors.text(0.70f),
                                modifier = Modifier.size(12.dp),
                            )
                        }
                        if (hasNote) {
                            Icon(
                                imageVector = BayaanMushafIcons.FileText,
                                contentDescription = strings.get("collection:collectionScreen.notes", fallback = "Notes"),
                                tint = colors.text(0.70f),
                                modifier = Modifier.size(12.dp),
                            )
                        }
                    }

                    val optionsRipple = remember { ripple(bounded = false, radius = 16.dp) }
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = optionsRipple,
                                role = Role.Button,
                                onClick = onOpenVerseActions,
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.MoreHorizontal,
                            contentDescription = strings.get("player:a11y.moreOptions", fallback = "More options"),
                            tint = colors.text(0.50f),
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }

            if (wordGrids.isNotEmpty()) {
                wordGrids.forEach { grid ->
                    PlayerWordGridView(
                        grid = grid,
                        rewayah = rewayah,
                        readingAids = readingAids,
                        selectedWordPosition = selection?.wordPosition
                            ?.takeIf { selection.wordVerseKey == grid.verseKey },
                        fontFamily = wordGridFont,
                        fontSizeSp = arabicSizeSp,
                        textWeight = arabicTextWeight,
                        tajweedEnabled = tajweedEnabled,
                        allahNameColor = allahNameColor,
                        onTap = onTap,
                        onWordLongPress = onWordLongPress,
                    )
                }
            } else {
                MushafVerseText(
                    words = row.words,
                    fontFamily = arabicFont,
                    fontSizeSp = arabicSizeSp,
                    textColor = colors.text,
                    textWeight = arabicTextWeight,
                    tajweedEnabled = tajweedEnabled && rewayah == RewayahId.HAFS,
                    allahNameColor = allahNameColor,
                    onWordTap = { _, _ -> onTap() },
                    onTap = onTap,
                    onLongPress = onOpenVerseActions,
                    textAlign = if (row.label != null) TextAlign.Start else TextAlign.Center,
                    markedWordIds = rewayahMarks?.wordIds.orEmpty(),
                    markedWordColor = rewayahMarks?.wordColor ?: BayaanSemantic.RewayahDiffBackground,
                    silahSpans = rewayahMarks?.silahSpans.orEmpty(),
                    silahColor = rewayahMarks?.silahColor,
                )
            }

            if (transliteration.isNotBlank()) {
                val sizeSp = 18f * readingAids.transliterationFontScale.coerceIn(0.55f, 2.60f)
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Text(
                        text = remember(transliteration) { transliterationText(transliteration) },
                        style = type.style(sizeSp, lineHeight = sizeSp * 1.45f),
                        color = colors.text,
                        textAlign = TextAlign.Start,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }

            // Upright Manrope-Regular 18sp Translations at full 100% textColor + Upright Attribution
            translations.forEach { translation ->
                val annotated = remember(translation.rawText, translation.plainText, translation.footnotes, translationSizeSp) {
                    translationWithFootnotes(
                        translation.rawText,
                        translation.plainText,
                        translation.footnotes,
                        translationSizeSp,
                    )
                }
                var transLayout by remember(annotated) {
                    mutableStateOf<TextLayoutResult?>(null)
                }

                // A value, not a function: references to a local function are equal even when it sees another translation.
                val toggleFootnote: (String) -> Unit = { key ->
                    val body = translation.footnotes[key]?.takeIf { it.isNotBlank() }
                        ?: strings.get(
                            "player:verse.footnoteContentUnavailable",
                            fallback = "Footnote content not available",
                        )
                    val pressed = key to body
                    activeFootnote = pressed.takeIf { it != activeFootnote }
                }

                CompositionLocalProvider(
                    LocalLayoutDirection provides if (translation.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
                ) {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text(
                            text = annotated,
                            style = type.style(
                                size = translationSizeSp,
                                weight = FontWeight.Normal,
                                lineHeight = translationLineHeightSp,
                            ).copy(fontStyle = FontStyle.Normal),
                            color = colors.text,
                            textAlign = TextAlign.Start,
                            onTextLayout = { transLayout = it },
                            modifier = Modifier
                                .fillMaxWidth()
                                .footnoteActions(annotated, onOpen = toggleFootnote)
                                .pointerInput(annotated) {
                                    detectTapGestures(
                                        onTap = { tapOffset ->
                                            val layout = transLayout
                                            val fnKey = layout?.let { footnoteKeyAt(it, annotated, tapOffset) }
                                            if (fnKey == null) latestOnTap() else toggleFootnote(fnKey)
                                        },
                                        onLongPress = {
                                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                            latestOnOpenVerseActions()
                                        },
                                    )
                                },
                        )
                        // Upright attribution (`Manrope-Regular`, 11.sp, text@60%, strictly NO italic!)
                        if (translation.editionName.isNotBlank()) {
                            Text(
                                text = translation.editionName,
                                style = type.style(11f, FontWeight.Normal).copy(fontStyle = FontStyle.Normal),
                                color = colors.text(0.60f),
                                textAlign = TextAlign.Start,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(top = verticalDp(2f), bottom = verticalDp(4f)),
                            )
                        }
                    }
                }
            }

            if (readingAids.showTranslation) {
                row.dividedParts.forEach { part ->
                    RewayahVerseText.dividedVerseNote(part, rewayah.shortLabel)?.let { note ->
                        Text(text = note, style = type.style(12f), color = colors.text(0.60f))
                    }
                }
            }

            // Inline expandable Footnote box (`text @ 10%`, `8.dp` radius, `12.dp` padding)
            val shownFootnote = activeFootnote
            if (shownFootnote != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(colors.text(0.10f), RoundedCornerShape(8.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(verticalDp(8f)),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = strings.get("player:verse.footnote", fallback = "Footnote"),
                            style = type.style(14f, FontWeight.Bold),
                            color = colors.text,
                        )
                        Box(
                            modifier = Modifier
                                .size(24.dp)
                                .clip(CircleShape)
                                .clickable(role = Role.Button) { activeFootnote = null },
                            contentAlignment = Alignment.Center,
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Close,
                                contentDescription = strings.get("common:actions.close", fallback = "Close"),
                                tint = colors.text,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                    }
                    Text(
                        text = shownFootnote.second,
                        style = type.style(13.5f, FontWeight.Normal, lineHeight = 20f)
                            .copy(fontStyle = FontStyle.Normal),
                        color = colors.text,
                        modifier = Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                    )
                }
            }
        }

        // Hairline divider strictly OUTSIDE the rounded highlight container (A4-V08).
        HorizontalDivider(
            thickness = 0.5.dp,
            color = colors.text(0.08f),
        )
    }
}

/** Bookmark teal indicator colour re-exported for verse rows that mark bookmarked ayat. */
internal val VerseBookmarkTint = BayaanSemantic.BookmarkHighlight
