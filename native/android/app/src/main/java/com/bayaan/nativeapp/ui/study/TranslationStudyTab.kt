package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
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
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.verticalDp

/**
 * Parallel Multi-Translation Stack matching `origin/develop`
 * (`components/sheets/verse-actions/TranslationContent.tsx`).
 *
 * - Displays all active Rust-hydrated translations simultaneously with per-edition RTL/LTR
 *   handling and expandable footnotes (`FfiVerseTranslation.footnotes`), then the other
 *   translations on the device, each with a Switch button, all as plain sections under a rule.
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
    otherTranslations: List<RichVerseTranslation> = emptyList(),
    onSwitchEdition: (String) -> Unit = {},
) {
    val strings = LocalBayaanStrings.current
    var showManagePanel by remember { mutableStateOf(false) }
    var expandedFootnotes by remember { mutableStateOf<Set<String>>(emptySet()) }

    Column(modifier = modifier.fillMaxWidth()) {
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
                        contentDescription = strings.get("common:terms.translations", "Translations"),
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
            Spacer(modifier = Modifier.height(12.dp))
            ManageTranslationsCard(
                availableEditions = availableEditions,
                selectedEditionIds = selectedEditionIds,
                palette = palette,
                onToggleEdition = onToggleEdition,
                onReorderEdition = onReorderEdition,
            )
        }

        if (isLoading && translations.isEmpty()) {
            StudySectionDivider(palette)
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
            StudySectionDivider(palette)
            Text(
                text = strings.get("sheets:translationContent.notAvailable", "Translation not available"),
                fontSize = 14.sp,
                letterSpacing = 0.sp,
                color = palette.textTertiary,
            )
        } else {
            translations.forEach { translation ->
                TranslationSection(
                    translation = translation,
                    fontScale = fontScale,
                    palette = palette,
                    isFootnotesOpen = translation.editionId in expandedFootnotes,
                    onToggleFootnotes = { expandedFootnotes = expandedFootnotes.toggled(translation.editionId) },
                    onSwitch = null,
                )
            }
        }
        otherTranslations.forEach { translation ->
            TranslationSection(
                translation = translation,
                fontScale = fontScale,
                palette = palette,
                isFootnotesOpen = translation.editionId in expandedFootnotes,
                onToggleFootnotes = { expandedFootnotes = expandedFootnotes.toggled(translation.editionId) },
                onSwitch = { onSwitchEdition(translation.editionId) },
            )
        }
    }
}

private fun Set<String>.toggled(id: String): Set<String> = if (id in this) this - id else this + id

/** One translation; [onSwitch] is given for one that is not selected. */
@Composable
private fun TranslationSection(
    translation: RichVerseTranslation,
    fontScale: Float,
    palette: StudyPalette,
    isFootnotesOpen: Boolean,
    onToggleFootnotes: () -> Unit,
    onSwitch: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
    val isRtl = translation.direction == TextDirection.RTL
    val dir = if (isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr
    val scale = fontScale.coerceIn(0.8f, 1.6f)
    val isSelected = onSwitch == null
    val name = translationDisplayName(strings, translation.editionId, translation.editionName)

    StudySectionDivider(palette)
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .then(if (onSwitch != null) Modifier.clickable(role = Role.Button, onClick = onSwitch) else Modifier),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            StudySectionLabel(name = name, palette = palette, modifier = Modifier.weight(1f))
            if (onSwitch != null) SwitchPill(palette)
        }
        Spacer(modifier = Modifier.height(verticalDp(6f)))

        CompositionLocalProvider(LocalLayoutDirection provides dir) {
            Text(
                text = VerseClipboardFormatter.stripHtmlTags(translation.displayText),
                fontSize = ((if (isSelected) 15f else 14f) * scale).sp,
                lineHeight = ((if (isSelected) 24f else 22f) * scale).sp,
                letterSpacing = 0.sp,
                color = if (isSelected) palette.textSecondary else palette.textSecondary.copy(alpha = 0.7f),
                modifier = Modifier.fillMaxWidth(),
            )
        }

        if (translation.orderedFootnotes.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button, onClick = onToggleFootnotes)
                    .semantics {
                        val toggle = {
                            onToggleFootnotes()
                            true
                        }
                        if (isFootnotesOpen) collapse(action = toggle) else expand(action = toggle)
                    }
                    .padding(vertical = 8.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val count = strings.formatNumber(translation.orderedFootnotes.size)
                Text(
                    text = "${strings.get("player:verse.footnote", "Footnote")} ($count)",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = 0.sp,
                    color = palette.accent,
                )
                Icon(
                    imageVector = if (isFootnotesOpen) {
                        Icons.Filled.KeyboardArrowUp
                    } else {
                        Icons.Filled.KeyboardArrowDown
                    },
                    contentDescription = null,
                    tint = palette.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }

            if (isFootnotesOpen) {
                CompositionLocalProvider(LocalLayoutDirection provides dir) {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        translation.orderedFootnotes.forEachIndexed { index, body ->
                            Text(
                                text = "[${index + 1}] ${VerseClipboardFormatter.stripHtmlTags(body)}",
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

/** Says that a tap on the name's row makes this translation the selected one. */
@Composable
private fun SwitchPill(palette: StudyPalette) {
    val strings = LocalBayaanStrings.current
    Text(
        text = strings.get("sheets:translationContent.switch", "Switch"),
        fontSize = 11.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = if (strings.allowsLetterSpacing) 0.3.sp else 0.sp,
        color = palette.text.copy(alpha = 0.6f),
        modifier = Modifier
            .background(palette.text.copy(alpha = 0.06f), RoundedCornerShape(8.dp))
            .padding(horizontal = 10.dp, vertical = 4.dp),
    )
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
                text = strings.get("home:translations.activeTranslation", "ACTIVE TRANSLATION"),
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
                    val name = translationDisplayName(strings, id, edition?.englishName ?: id)
                    Text(
                        text = "${strings.formatNumber(idx + 1)}. $name",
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
                            contentDescription = strings.get("player:queue.moveUp", "Move up"),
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
                            contentDescription = strings.get("player:queue.moveDown", "Move down"),
                            tint = if (idx < selectedEditionIds.lastIndex) {
                                palette.text
                            } else {
                                palette.text.copy(alpha = 0.25f)
                            },
                            modifier = Modifier.size(18.dp),
                        )
                    }
                    // An edition that is not on this device has no box below to uncheck.
                    if (edition == null && availableEditions.isNotEmpty() && selectedEditionIds.size > 1) {
                        IconButton(onClick = { onToggleEdition(id) }, modifier = Modifier.size(30.dp)) {
                            Icon(
                                imageVector = Icons.Filled.Remove,
                                contentDescription = strings.get("common:actions.remove", "Remove"),
                                tint = palette.text,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }
                }
            }

            if (availableEditions.isNotEmpty()) {
                HorizontalDivider(color = palette.rowDivider)
                Text(
                    text = strings.get("home:translations.available", "AVAILABLE"),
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
                            .toggleable(
                                value = isSelected,
                                role = Role.Checkbox,
                                onValueChange = { onToggleEdition(edition.identifier) },
                            )
                            .padding(vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = translationDisplayName(strings, edition.identifier, edition.englishName),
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
}
