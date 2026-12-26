package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Shared ornate verse card shell matching `BookmarkItem.tsx` & `NoteItem.tsx`:
 * - `20.dp` radius, `theme.colors.card`, `1.dp` border `textSecondary @ 15%`
 * - Top bar (`textSecondary @ 5%`) with localized verse pill, non-Hafs rewayah pill,
 *   hairlines flanking `22sp` `SurahNames` calligraphy glyph, and `•••` options menu
 * - Arabic verse text in bundled Quran reading font (RTL) with optional highlight tint wash
 * - Optional italic note preview footer separated by a hairline divider
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CollectionVerseCard(
    surahNumber: Int,
    verseRefLabel: String,
    rewayahId: FfiRewayahId,
    rewayahShortLabel: String,
    arabicPreview: String,
    optionsTitle: String,
    optionsSubtitle: String,
    optionsActions: List<CollectionOptionAction>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    highlightWashColor: Color? = null,
    notePreview: String? = null,
    maxArabicLines: Int = Int.MAX_VALUE,
    surahGlyphFont: FontFamily = rememberSurahNamesGlyphFontFamily(),
    arabicReadingFont: FontFamily = rememberCollectionPreviewFont(rewayahId),
) {
    val colors = Bayaan.colors
    val haptics = LocalHapticFeedback.current
    val accentColor = colors.textSecondary
    val shape = RoundedCornerShape(20.dp)
    val surahGlyph = remember(surahNumber) { collectionSurahGlyph(surahNumber) }
    var showLongPressSheet by remember { mutableStateOf(false) }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 6.dp)
            .clip(shape)
            .background(colors.card, shape)
            .border(1.dp, accentColor.copy(alpha = 0.15f), shape)
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            ),
    ) {
        // Top bar: verse pill + optional non-Hafs rewayah pill + hairlines + SurahNames glyph + options
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(accentColor.copy(alpha = 0.05f))
                .padding(start = 14.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(6.dp))
                    .background(accentColor.copy(alpha = 0.10f))
                    .padding(horizontal = 6.dp, vertical = 3.dp),
            ) {
                Text(
                    text = verseRefLabel,
                    style = Bayaan.type.style(12f, FontWeight.Medium),
                    color = accentColor,
                    maxLines = 1,
                )
            }

            if (rewayahId != FfiRewayahId.HAFS && rewayahShortLabel.isNotBlank()) {
                Spacer(Modifier.width(6.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .background(accentColor.copy(alpha = 0.08f))
                        .padding(horizontal = 6.dp, vertical = 3.dp),
                ) {
                    Text(
                        text = rewayahShortLabel,
                        style = Bayaan.type.style(10.5f, FontWeight.Medium),
                        color = accentColor,
                        maxLines = 1,
                    )
                }
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 10.dp)
                    .height(1.dp)
                    .background(accentColor.copy(alpha = 0.20f)),
            )

            if (surahGlyph.isNotEmpty()) {
                Text(
                    text = surahGlyph,
                    fontFamily = surahGlyphFont,
                    fontSize = 22.sp,
                    color = accentColor,
                    maxLines = 1,
                )
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 10.dp)
                    .height(1.dp)
                    .background(accentColor.copy(alpha = 0.20f)),
            )

            CollectionOptionsTrigger(
                title = optionsTitle,
                subtitle = optionsSubtitle,
                actions = optionsActions,
                iconTint = accentColor,
                iconSize = 18.dp,
                buttonWidth = 42.dp,
                buttonHeight = 28.dp,
            )
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(accentColor.copy(alpha = 0.10f)),
        )

        // Arabic verse preview (`BookmarkItem.tsx` / `CollectionVersePreview.tsx`: 22sp, trimmed lineHeight, full verse)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(
                    if (highlightWashColor != null) {
                        Modifier.background(highlightWashColor)
                    } else {
                        Modifier
                    },
                )
                .padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 18.dp),
        ) {
            CollectionArabicPreview(
                text = arabicPreview.ifBlank { optionsTitle },
                font = arabicReadingFont,
                maxLines = maxArabicLines,
            )
        }

        // Optional Note preview footer
        if (!notePreview.isNullOrBlank()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .padding(bottom = 16.dp),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(1.dp)
                        .background(accentColor.copy(alpha = 0.10f)),
                )
                Spacer(Modifier.height(10.dp))
                Text(
                    text = notePreview,
                    style = Bayaan.type.style(13f, FontWeight.Normal, lineHeight = 20f).copy(
                        fontStyle = FontStyle.Italic,
                    ),
                    color = accentColor,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = optionsTitle,
            subtitle = optionsSubtitle,
            actions = optionsActions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}
