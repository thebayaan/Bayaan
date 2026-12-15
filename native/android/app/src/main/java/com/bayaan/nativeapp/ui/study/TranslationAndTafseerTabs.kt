package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import kotlin.math.roundToInt

/**
 * Parallel Multi-Translation Stack matching `origin/develop`
 * (`components/sheets/verse-actions/TranslationContent.tsx`).
 *
 * - Displays all active Rust-hydrated translations simultaneously with per-edition RTL/LTR
 *   handling and expandable footnotes (`FfiVerseTranslation.footnotes`).
 * - Includes inline font-scale controls and an expandable Manage & Reorder Editions panel
 *   persisting directly into Rust `UserDb`.
 */
@Composable
fun TranslationStudyTab(
    translations: List<RichVerseTranslation>,
    availableEditions: List<TranslationEdition>,
    selectedEditionIds: List<String>,
    fontScale: Float,
    palette: StudyPalette,
    onFontScaleChange: (Float) -> Unit,
    onToggleEdition: (String) -> Unit,
    onReorderEdition: (fromIndex: Int, toIndex: Int) -> Unit,
    modifier: Modifier = Modifier,
    isLoading: Boolean = false,
) {
    val strings = LocalBayaanStrings.current
    var showManagePanel by remember { mutableStateOf(false) }
    var expandedFootnotes by remember { mutableStateOf<Set<String>>(emptySet()) }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Toolbar: Font Scale + Manage / Reorder Editions toggle
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            StudyFontScaleStepper(
                fontScale = fontScale,
                palette = palette,
                onFontScaleChange = onFontScaleChange,
            )

            Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (showManagePanel) palette.accent else palette.pillBackground,
                modifier = Modifier.clickable { showManagePanel = !showManagePanel },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Settings,
                        contentDescription = strings.get("sheets:verseActions.contentSettings", "Manage translations"),
                        tint = if (showManagePanel) palette.onAccent else palette.text,
                        modifier = Modifier.size(15.dp),
                    )
                    Text(
                        text = if (showManagePanel) {
                            strings.get("common:actions.done", "Done")
                        } else {
                            "${strings.get("sheets:translationContent.switch", "Switch")} (${strings.formatNumber(selectedEditionIds.size)})"
                        },
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (showManagePanel) palette.onAccent else palette.text,
                    )
                }
            }
        }

        if (showManagePanel) {
            ManageTranslationsCard(
                availableEditions = availableEditions,
                selectedEditionIds = selectedEditionIds,
                palette = palette,
                onToggleEdition = onToggleEdition,
                onReorderEdition = onReorderEdition,
            )
        }

        if (isLoading && translations.isEmpty()) {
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
        } else if (translations.isEmpty()) {
            Text(
                text = strings.get("sheets:translationContent.notAvailable", "Translation not available"),
                fontSize = 14.sp,
                color = palette.textTertiary,
            )
        } else {
            translations.forEachIndexed { idx, translation ->
                val isRtl = translation.direction == TextDirection.RTL
                val dir = if (isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr
                val bodySizeSp = (15.5f * fontScale.coerceIn(0.8f, 1.6f)).sp
                val fnExpanded = translation.editionId in expandedFootnotes

                StudyCard(palette = palette) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            val titleText = if (strings.allowsLetterSpacing && !isRtl) {
                                translation.editionName.uppercase()
                            } else {
                                translation.editionName
                            }
                            Text(
                                text = titleText,
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = if (!strings.allowsLetterSpacing || isRtl) 0.sp else 1.1.sp,
                                color = if (idx == 0) palette.accent else palette.textTertiary,
                                modifier = Modifier.weight(1f),
                            )
                            if (idx == 0 && translations.size > 1) {
                                Surface(
                                    shape = RoundedCornerShape(6.dp),
                                    color = palette.accent.copy(alpha = 0.16f),
                                ) {
                                    Text(
                                        text = "Primary",
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = palette.accent,
                                        modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                                    )
                                }
                            }
                        }

                        CompositionLocalProvider(LocalLayoutDirection provides dir) {
                            Text(
                                text = VerseClipboardFormatter.stripHtmlTags(translation.text),
                                fontSize = bodySizeSp,
                                lineHeight = (bodySizeSp.value * 1.56f).sp,
                                letterSpacing = if (isRtl || !strings.allowsLetterSpacing) 0.sp else 0.2.sp,
                                color = palette.text,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }

                        if (translation.footnotes.isNotEmpty()) {
                            HorizontalDivider(color = palette.rowDivider)
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        expandedFootnotes = if (fnExpanded) {
                                            expandedFootnotes - translation.editionId
                                        } else {
                                            expandedFootnotes + translation.editionId
                                        }
                                    }
                                    .padding(vertical = 2.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = "Footnotes (${strings.formatNumber(translation.footnotes.size)})",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.accent,
                                )
                                Icon(
                                    imageVector = if (fnExpanded) {
                                        Icons.Filled.KeyboardArrowUp
                                    } else {
                                        Icons.Filled.KeyboardArrowDown
                                    },
                                    contentDescription = null,
                                    tint = palette.textSecondary,
                                    modifier = Modifier.size(16.dp),
                                )
                            }

                            if (fnExpanded) {
                                CompositionLocalProvider(LocalLayoutDirection provides dir) {
                                    Column(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        translation.footnotes.forEach { (key, body) ->
                                            Text(
                                                text = "[$key] ${VerseClipboardFormatter.stripHtmlTags(body)}",
                                                fontSize = (13f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                                                lineHeight = (20f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                                                letterSpacing = if (isRtl) 0.sp else 0.1.sp,
                                                color = palette.textSecondary,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ManageTranslationsCard(
    availableEditions: List<TranslationEdition>,
    selectedEditionIds: List<String>,
    palette: StudyPalette,
    onToggleEdition: (String) -> Unit,
    onReorderEdition: (Int, Int) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    StudyCard(palette = palette) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = "ACTIVE TRANSLATIONS",
                fontSize = 10.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = if (strings.allowsLetterSpacing) 1.1.sp else 0.sp,
                color = palette.textTertiary,
            )
            selectedEditionIds.forEachIndexed { idx, id ->
                val edition = availableEditions.firstOrNull { it.identifier == id }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 3.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "${strings.formatNumber(idx + 1)}. ${edition?.englishName ?: id}",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                        modifier = Modifier.weight(1f),
                    )
                    IconButton(
                        onClick = { onReorderEdition(idx, idx - 1) },
                        enabled = idx > 0,
                        modifier = Modifier.size(30.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.KeyboardArrowUp,
                            contentDescription = "Move up",
                            tint = if (idx > 0) palette.text else palette.text.copy(alpha = 0.25f),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                    IconButton(
                        onClick = { onReorderEdition(idx, idx + 1) },
                        enabled = idx < selectedEditionIds.lastIndex,
                        modifier = Modifier.size(30.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Filled.KeyboardArrowDown,
                            contentDescription = "Move down",
                            tint = if (idx < selectedEditionIds.lastIndex) {
                                palette.text
                            } else {
                                palette.text.copy(alpha = 0.25f)
                            },
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }

            if (availableEditions.isNotEmpty()) {
                HorizontalDivider(color = palette.rowDivider)
                Text(
                    text = "AVAILABLE TRANSLATIONS",
                    fontSize = 10.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = if (strings.allowsLetterSpacing) 1.1.sp else 0.sp,
                    color = palette.textTertiary,
                )
                availableEditions.forEach { edition ->
                    val isSelected = edition.identifier in selectedEditionIds
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onToggleEdition(edition.identifier) }
                            .padding(vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = edition.englishName,
                                fontSize = 13.5.sp,
                                fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                                color = palette.text,
                            )
                            Text(
                                text = "${edition.name} · ${edition.language.uppercase()}",
                                fontSize = 11.5.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary.copy(alpha = 0.72f),
                            )
                        }
                        if (isSelected) {
                            Icon(
                                imageVector = Icons.Filled.Check,
                                contentDescription = "Active",
                                tint = palette.accent,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Multi-Tafseer Reader matching `origin/develop`
 * (`components/sheets/verse-actions/TafseerContent.tsx` & `TafseerHtmlRenderer.tsx`).
 *
 * - Renders Rust `FfiVerseTafseer.sections` AST directly (`Heading`, `Paragraph` with
 *   `TEXT` / `NARRATOR` / `HADITH` / `QURAN_QUOTE` / `REFERENCE` inline spans).
 * - Displays grouped ayah ranges (`VERSES from–to`) when a tafseer commentary spans multiple ayahs.
 * - Supports 114-chapter / verse tafseer edition switching persisted directly to Rust `UserDb`.
 */
@Composable
fun TafseerStudyTab(
    tafseer: RichVerseTafseer?,
    availableTafaseer: List<TafseerEdition>,
    selectedTafseerId: String,
    fontScale: Float,
    palette: StudyPalette,
    onSelectTafseer: (String) -> Unit,
    onFontScaleChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    isLoading: Boolean = false,
) {
    val strings = LocalBayaanStrings.current
    var showManageTafaseer by remember { mutableStateOf(false) }
    val arabicFontFamily = rememberStudyArabicFontFamily()

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Toolbar: Font scale + Select Tafseer toggle
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            StudyFontScaleStepper(
                fontScale = fontScale,
                palette = palette,
                onFontScaleChange = onFontScaleChange,
            )

            Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (showManageTafaseer) palette.accent else palette.pillBackground,
                modifier = Modifier.clickable { showManageTafaseer = !showManageTafaseer },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(
                        imageVector = Icons.Filled.Settings,
                        contentDescription = strings.get("sheets:tafseerContent.select", "Select Tafseer"),
                        tint = if (showManageTafaseer) palette.onAccent else palette.text,
                        modifier = Modifier.size(15.dp),
                    )
                    Text(
                        text = if (showManageTafaseer) {
                            strings.get("common:actions.done", "Done")
                        } else {
                            strings.get("sheets:tafseerContent.select", "Select Tafseer")
                        },
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (showManageTafaseer) palette.onAccent else palette.text,
                    )
                }
            }
        }

        // Multi-tafseer switcher chips
        if (availableTafaseer.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                availableTafaseer.forEach { edition ->
                    val selected = edition.identifier == selectedTafseerId
                    Surface(
                        shape = RoundedCornerShape(10.dp),
                        color = if (selected) palette.accent else palette.cardBackground,
                        border = BorderStroke(
                            1.dp,
                            if (selected) palette.accent else palette.cardBorder,
                        ),
                        modifier = Modifier.clickable { onSelectTafseer(edition.identifier) },
                    ) {
                        Text(
                            text = if (strings.isRtl && edition.name.isNotBlank()) {
                                edition.name
                            } else {
                                edition.englishName.ifBlank { edition.name }
                            },
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = 0.sp,
                            color = if (selected) palette.onAccent else palette.text,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                        )
                    }
                }
            }
        }

        // Expandable detailed Manage Tafaseer catalog list
        if (showManageTafaseer && availableTafaseer.isNotEmpty()) {
            StudyCard(palette = palette) {
                Column(modifier = Modifier.padding(12.dp)) {
                    Text(
                        text = strings.get("sheets:tafseerContent.select", "SELECT TAFSEER").uppercase(),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        letterSpacing = if (strings.allowsLetterSpacing) 1.1.sp else 0.sp,
                        color = palette.textTertiary,
                    )
                    availableTafaseer.forEachIndexed { idx, edition ->
                        if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                        val selected = edition.identifier == selectedTafseerId
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    onSelectTafseer(edition.identifier)
                                    showManageTafaseer = false
                                }
                                .padding(vertical = 9.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = edition.englishName.ifBlank { edition.name },
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.text,
                                )
                                val subtitle = buildString {
                                    append(edition.name)
                                    if (edition.authorName.isNotBlank()) {
                                        append(" — ")
                                        append(edition.authorName)
                                    }
                                }
                                Text(
                                    text = subtitle,
                                    fontSize = 11.5.sp,
                                    letterSpacing = 0.sp,
                                    color = palette.textSecondary.copy(alpha = 0.72f),
                                )
                            }
                            if (selected) {
                                Icon(
                                    imageVector = Icons.Filled.Check,
                                    contentDescription = "Selected",
                                    tint = palette.accent,
                                    modifier = Modifier.size(18.dp),
                                )
                            }
                        }
                    }
                }
            }
        }

        // Formatted Tafseer body (Rust AST sections or fallback blocks)
        if (isLoading && tafseer == null) {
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
        } else if (tafseer == null) {
            Text(
                text = strings.get(
                    "sheets:tafseerContent.notAvailable",
                    "Tafseer not available for this verse",
                ),
                fontSize = 14.sp,
                color = palette.textTertiary,
            )
        } else {
            val isRtl = tafseer.direction == TextDirection.RTL
            val dir = if (isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr
            val bodySizeSp = ((if (isRtl) 18f else 15.5f) * fontScale.coerceIn(0.8f, 1.6f)).sp

            StudyCard(palette = palette) {
                CompositionLocalProvider(LocalLayoutDirection provides dir) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(2.dp),
                            ) {
                                Text(
                                    text = tafseer.editionName,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Bold,
                                    letterSpacing = if (isRtl) 0.sp else 0.2.sp,
                                    color = palette.accent,
                                )
                                if (tafseer.authorName.isNotBlank()) {
                                    Text(
                                        text = tafseer.authorName,
                                        fontSize = 12.sp,
                                        letterSpacing = if (isRtl) 0.sp else 0.1.sp,
                                        color = palette.textSecondary.copy(alpha = 0.72f),
                                    )
                                }
                            }
                            if (tafseer.isGroupedRange) {
                                Surface(
                                    shape = RoundedCornerShape(6.dp),
                                    color = palette.pillBackground,
                                ) {
                                    Text(
                                        text = strings.format(
                                            "sheets:tafseerContent.versesRange",
                                            mapOf("range" to tafseer.groupedRangeLabel),
                                            fallback = "VERSES ${tafseer.groupedRangeLabel}",
                                        ),
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        letterSpacing = 0.sp,
                                        color = palette.textSecondary,
                                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                                    )
                                }
                            }
                        }

                        HorizontalDivider(color = palette.rowDivider)

                        if (tafseer.sections.isNotEmpty()) {
                            TafseerAstRenderer(
                                sections = tafseer.sections,
                                isRtl = isRtl,
                                bodySizeSp = bodySizeSp.value,
                                palette = palette,
                                arabicFontFamily = arabicFontFamily,
                            )
                        } else {
                            val blocks = remember(tafseer.rawHtml, tafseer.plainText) {
                                TafseerTextFormatter.parseBlocks(
                                    tafseer.rawHtml.ifBlank { tafseer.plainText },
                                )
                            }
                            blocks.forEach { block ->
                                when (block) {
                                    is TafseerTextBlock.Heading -> Text(
                                        text = block.text,
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = (bodySizeSp.value * 1.10f).sp,
                                        fontWeight = FontWeight.Bold,
                                        letterSpacing = if (isRtl) 0.sp else 0.15.sp,
                                        color = palette.text,
                                    )

                                    is TafseerTextBlock.QuranQuote -> Surface(
                                        shape = RoundedCornerShape(10.dp),
                                        color = palette.accent.copy(alpha = 0.10f),
                                        modifier = Modifier.fillMaxWidth(),
                                    ) {
                                        Text(
                                            text = block.text,
                                            fontFamily = if (isRtl) arabicFontFamily else null,
                                            fontSize = (bodySizeSp.value * 1.12f).sp,
                                            lineHeight = (bodySizeSp.value * 1.72f).sp,
                                            fontStyle = if (isRtl) FontStyle.Normal else FontStyle.Italic,
                                            letterSpacing = 0.sp,
                                            color = palette.text,
                                            modifier = Modifier.padding(10.dp),
                                        )
                                    }

                                    is TafseerTextBlock.Paragraph -> Text(
                                        text = block.text,
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = bodySizeSp,
                                        lineHeight = (bodySizeSp.value * 1.66f).sp,
                                        letterSpacing = if (isRtl) 0.sp else 0.2.sp,
                                        color = palette.textSecondary,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * Renders Rust's pre-parsed [TafseerSectionNode] AST (`FfiTafseerSectionNode`) matching
 * `origin/develop` `TafseerHtmlRenderer.tsx` inline styling (`TEXT`, `NARRATOR`, `HADITH`,
 * `QURAN_QUOTE`, `REFERENCE`).
 */
@Composable
private fun TafseerAstRenderer(
    sections: List<TafseerSectionNode>,
    isRtl: Boolean,
    bodySizeSp: Float,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        sections.forEach { node ->
            when (node) {
                is TafseerSectionNode.Heading -> Text(
                    text = node.text,
                    fontFamily = if (isRtl) arabicFontFamily else null,
                    fontSize = (bodySizeSp * 1.12f).sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = if (isRtl) 0.sp else 0.15.sp,
                    color = palette.text,
                    modifier = Modifier.padding(top = 4.dp),
                )

                is TafseerSectionNode.Paragraph -> {
                    val annotated = remember(node.spans, isRtl, bodySizeSp, palette) {
                        buildAnnotatedString {
                            node.spans.forEach { span ->
                                val style = when (span.kind) {
                                    TafseerInlineKind.TEXT -> SpanStyle(
                                        color = palette.textSecondary,
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = bodySizeSp.sp,
                                    )
                                    TafseerInlineKind.NARRATOR -> SpanStyle(
                                        color = palette.text.copy(alpha = 0.72f),
                                        fontWeight = FontWeight.Medium,
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = bodySizeSp.sp,
                                    )
                                    TafseerInlineKind.HADITH -> SpanStyle(
                                        color = palette.text.copy(alpha = 0.62f),
                                        fontStyle = if (isRtl) FontStyle.Normal else FontStyle.Italic,
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = bodySizeSp.sp,
                                    )
                                    TafseerInlineKind.QURAN_QUOTE -> SpanStyle(
                                        color = palette.text,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = arabicFontFamily,
                                        fontSize = (bodySizeSp * 1.12f).sp,
                                    )
                                    TafseerInlineKind.REFERENCE -> SpanStyle(
                                        color = palette.textTertiary,
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = (bodySizeSp * 0.88f).sp,
                                    )
                                }
                                withStyle(style) {
                                    append(span.text)
                                }
                            }
                        }
                    }
                    Text(
                        text = annotated,
                        lineHeight = (bodySizeSp * (if (isRtl) 1.85f else 1.66f)).sp,
                        letterSpacing = if (isRtl) 0.sp else 0.2.sp,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}

@Composable
internal fun StudyFontScaleStepper(
    fontScale: Float,
    palette: StudyPalette,
    onFontScaleChange: (Float) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(palette.pillBackground)
                .clickable(enabled = fontScale > 0.81f) {
                    onFontScaleChange((fontScale - 0.1f).coerceIn(0.8f, 1.6f))
                },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Filled.Remove,
                contentDescription = "Smaller text",
                tint = if (fontScale > 0.81f) palette.text else palette.text.copy(alpha = 0.30f),
                modifier = Modifier.size(16.dp),
            )
        }
        Text(
            text = "${strings.formatNumber((fontScale * 100).roundToInt())}%",
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textSecondary,
        )
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(palette.pillBackground)
                .clickable(enabled = fontScale < 1.59f) {
                    onFontScaleChange((fontScale + 0.1f).coerceIn(0.8f, 1.6f))
                },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Filled.Add,
                contentDescription = "Larger text",
                tint = if (fontScale < 1.59f) palette.text else palette.text.copy(alpha = 0.30f),
                modifier = Modifier.size(16.dp),
            )
        }
    }
}
