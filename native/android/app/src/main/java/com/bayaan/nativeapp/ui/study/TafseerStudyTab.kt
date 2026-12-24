package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalTextStyle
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
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDirection as ComposeTextDirection
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.rememberScheherazadeFontFamily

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
    /** Opens the screen that downloads tafaseer, when the host has one. */
    onOpenContentSettings: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    var showManageTafaseer by remember { mutableStateOf(false) }
    // The mushaf fonts lack the letters and punctuation of tafsir prose.
    val arabicFontFamily = rememberScheherazadeFontFamily()
    if (!isLoading && tafseer == null && availableTafaseer.isEmpty()) {
        NoTafaseerNotice(palette = palette, onOpenContentSettings = onOpenContentSettings, modifier = modifier)
        return
    }
    val editions = remember(strings, availableTafaseer) { sortedTafaseer(strings, availableTafaseer) }
    // One tafsir leaves nothing to choose.
    val canChoose = availableTafaseer.size > 1 || availableTafaseer.none { it.identifier == selectedTafseerId }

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

            if (canChoose) Surface(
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
        if (canChoose) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .selectableGroup(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                editions.forEach { edition ->
                    val selected = edition.identifier == selectedTafseerId
                    Surface(
                        shape = RoundedCornerShape(10.dp),
                        color = if (selected) palette.accent else palette.cardBackground,
                        border = BorderStroke(
                            1.dp,
                            if (selected) palette.accent else palette.cardBorder,
                        ),
                        modifier = Modifier.selectable(
                            selected = selected,
                            role = Role.RadioButton,
                            onClick = { onSelectTafseer(edition.identifier) },
                        ),
                    ) {
                        Text(
                            text = tafseerDisplayName(strings, edition.identifier, edition.name, edition.englishName),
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
        if (showManageTafaseer && canChoose) {
            StudyCard(palette = palette) {
                Column(modifier = Modifier.padding(12.dp)) {
                    Text(
                        text = strings.get("sheets:tafseerContent.select", "SELECT TAFSEER").uppercase(),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        letterSpacing = if (strings.allowsLetterSpacing) 1.1.sp else 0.sp,
                        color = palette.textTertiary,
                    )
                    editions.forEachIndexed { idx, edition ->
                        if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                        val selected = edition.identifier == selectedTafseerId
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .selectable(
                                    selected = selected,
                                    role = Role.RadioButton,
                                    onClick = {
                                        onSelectTafseer(edition.identifier)
                                        showManageTafaseer = false
                                    },
                                )
                                .padding(vertical = 9.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = tafseerDisplayName(
                                        strings,
                                        edition.identifier,
                                        edition.name,
                                        edition.englishName,
                                    ),
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.text,
                                )
                                Text(
                                    text = tafseerLanguageName(strings, edition.language),
                                    fontSize = 11.5.sp,
                                    letterSpacing = 0.sp,
                                    color = palette.textSecondary.copy(alpha = 0.72f),
                                )
                            }
                            if (selected) {
                                Icon(
                                    imageVector = Icons.Filled.Check,
                                    contentDescription = null,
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
                                    text = tafseerDisplayName(
                                        strings,
                                        tafseer.editionId,
                                        tafseer.editionName,
                                        tafseer.editionName,
                                    ),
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
                                            mapOf("range" to strings.localizeDigits(tafseer.groupedRangeLabel)),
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
                                        style = tafseerTextStyle(isRtl),
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = (bodySizeSp.value * 1.10f).sp,
                                        fontWeight = FontWeight.Bold,
                                        letterSpacing = if (isRtl || startsRightToLeft(block.text)) 0.sp else 0.15.sp,
                                        color = palette.text,
                                        modifier = Modifier.fillMaxWidth(),
                                    )

                                    is TafseerTextBlock.QuranQuote -> Surface(
                                        shape = RoundedCornerShape(10.dp),
                                        color = palette.accent.copy(alpha = 0.10f),
                                        modifier = Modifier.fillMaxWidth(),
                                    ) {
                                        Text(
                                            text = block.text,
                                            style = tafseerTextStyle(isRtl),
                                            fontFamily = if (isRtl) arabicFontFamily else null,
                                            fontSize = (bodySizeSp.value * 1.12f).sp,
                                            lineHeight = (bodySizeSp.value * 1.72f).sp,
                                            fontStyle = if (isRtl) FontStyle.Normal else FontStyle.Italic,
                                            letterSpacing = 0.sp,
                                            color = palette.text,
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .padding(10.dp),
                                        )
                                    }

                                    is TafseerTextBlock.Paragraph -> Text(
                                        text = block.text,
                                        style = tafseerTextStyle(isRtl),
                                        fontFamily = if (isRtl) arabicFontFamily else null,
                                        fontSize = bodySizeSp,
                                        lineHeight = (bodySizeSp.value * 1.66f).sp,
                                        letterSpacing = if (isRtl || startsRightToLeft(block.text)) 0.sp else 0.2.sp,
                                        color = palette.textSecondary,
                                        modifier = Modifier.fillMaxWidth(),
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

/** An Arabic paragraph inside an English tafsir runs right to left; an RTL tafsir always does. */
@Composable
private fun tafseerTextStyle(isRtl: Boolean): TextStyle = LocalTextStyle.current.copy(
    textDirection = if (isRtl) ComposeTextDirection.Rtl else ComposeTextDirection.ContentOrLtr,
)

/** No tafsir is on the device (`TafseerContent.tsx` empty state). */
@Composable
private fun NoTafaseerNotice(
    palette: StudyPalette,
    onOpenContentSettings: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = modifier
            .fillMaxWidth()
            .then(
                if (onOpenContentSettings != null) {
                    Modifier.clickable(role = Role.Button, onClick = onOpenContentSettings)
                } else {
                    Modifier
                },
            )
            .padding(vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            text = strings.get("sheets:tafseerContent.emptyTitle", "No Tafaseer Downloaded"),
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text,
        )
        if (onOpenContentSettings != null) {
            Text(
                text = strings.get(
                    "sheets:tafseerContent.emptyMessage",
                    "Tap here to download a tafseer and view commentary.",
                ),
                fontSize = 13.sp,
                color = palette.textSecondary,
            )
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
                    style = tafseerTextStyle(isRtl),
                    fontFamily = if (isRtl) arabicFontFamily else null,
                    fontSize = (bodySizeSp * 1.12f).sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = if (isRtl || startsRightToLeft(node.text)) 0.sp else 0.15.sp,
                    color = palette.text,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 4.dp),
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
                    val isRtlParagraph = isRtl || startsRightToLeft(annotated.text)
                    Text(
                        text = annotated,
                        style = tafseerTextStyle(isRtl),
                        lineHeight = (bodySizeSp * (if (isRtlParagraph) 1.85f else 1.66f)).sp,
                        letterSpacing = if (isRtlParagraph) 0.sp else 0.2.sp,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}
