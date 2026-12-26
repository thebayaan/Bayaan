package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiReadingThemePreviewContent
import com.bayaan.core.ffi.FfiRewayahTaxonomyEntry
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.settings.SettingsConfirmDialog
import com.bayaan.nativeapp.ui.settings.SettingsVectors
import com.bayaan.nativeapp.ui.settings.mushafActualFontSizeSp
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val MIN_FONT_LEVEL = 1
private const val MAX_FONT_LEVEL = 10

/** The rewayah difference colours of the page (`constants/tajweedColors.ts`). */
private val DIFF_WORD_COLOR = Color(0x4DFF6B35)
private val DIFF_SILAH_COLOR = Color(0xFF8A4FFF)

private val FOOTNOTE_MARK = Regex("<sup[^>]*>.*?</sup>", RegexOption.IGNORE_CASE)
private val HTML_TAG = Regex("<[^>]+>")

/** What the settings sheet reads for itself: samples, the editions on the phone, and the rewayat without text. */
@Immutable
internal data class MushafSettingsData(
    val installedTranslationIds: Set<String> = emptySet(),
    val unavailableRewayat: List<FfiRewayahTaxonomyEntry> = emptyList(),
    val themePreview: FfiReadingThemePreviewContent? = null,
    val sampleTransliteration: String? = null,
    val sampleTranslation: String? = null,
)

@Composable
internal fun rememberMushafSettingsData(
    engine: BayaanEngine?,
    repository: BayaanRepository?,
    rewayah: RewayahId,
    translationId: String?,
): MushafSettingsData {
    val data by produceState(MushafSettingsData(), engine, repository, rewayah, translationId) {
        val fromEngine = withContext(Dispatchers.IO) {
            MushafSettingsData(
                installedTranslationIds = runCatching {
                    engine?.listTranslationCatalog(null).orEmpty()
                        .filter { it.installState != FfiEditionInstallState.AVAILABLE }
                        .mapTo(mutableSetOf()) { it.identifier }
                }.getOrDefault(emptySet()),
                unavailableRewayat = runCatching {
                    engine?.rewayahTaxonomy().orEmpty().filter { !it.hasTextData }
                }.getOrDefault(emptyList()),
                themePreview = runCatching { engine?.readingThemePreviewContent(rewayah.toFfi()) }.getOrNull(),
            )
        }
        value = fromEngine
        if (repository == null) return@produceState
        val sampleVerse = VerseKey(1, 1)
        value = try {
            fromEngine.copy(
                sampleTransliteration = repository.getVerseTransliteration(sampleVerse),
                // The edition the line above the sample names, whichever one is read.
                sampleTranslation = repository.getVerseTranslation(sampleVerse, FALLBACK_TRANSLATION_ID).text
                    .replace(FOOTNOTE_MARK, "")
                    .replace(HTML_TAG, "")
                    .ifBlank { null },
            )
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            fromEngine
        }
    }
    return data
}

// ── Font sizes ───────────────────────────────────────────────────────────────

/** Font size in levels 1 to 10, as on the Settings page. TalkBack gets one adjustable control. */
@Composable
internal fun FontSizeRow(
    label: String,
    level: Int,
    themeSpec: ReadingThemeSpec,
    onLevelChange: (Int) -> Unit,
    tag: String,
    accessibilityLabel: String? = null,
) {
    val strings = LocalBayaanStrings.current
    val levelText = strings.formatNumber(level)
    val spokenLabel = listOfNotNull(accessibilityLabel, label).joinToString(", ")
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        // The control beside it carries the label.
        Text(
            text = label,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            color = themeSpec.text.copy(alpha = 0.85f),
            modifier = Modifier.weight(1f).clearAndSetSemantics {},
        )
        Row(
            modifier = Modifier.clearAndSetSemantics {
                testTag = tag
                contentDescription = spokenLabel
                stateDescription = levelText
                progressBarRangeInfo = ProgressBarRangeInfo(
                    current = level.toFloat(),
                    range = MIN_FONT_LEVEL.toFloat()..MAX_FONT_LEVEL.toFloat(),
                    steps = MAX_FONT_LEVEL - MIN_FONT_LEVEL - 1,
                )
                setProgress { target ->
                    val next = target.roundToInt().coerceIn(MIN_FONT_LEVEL, MAX_FONT_LEVEL)
                    if (next == level) {
                        false
                    } else {
                        onLevelChange(next)
                        true
                    }
                }
            },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            FontStepButton(SettingsVectors.Minus, enabled = level > MIN_FONT_LEVEL, themeSpec) { onLevelChange(level - 1) }
            Text(
                text = levelText,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.text,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(min = 24.dp),
            )
            FontStepButton(SettingsVectors.Plus, enabled = level < MAX_FONT_LEVEL, themeSpec) { onLevelChange(level + 1) }
        }
    }
}

@Composable
private fun FontStepButton(
    icon: ImageVector,
    enabled: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(36.dp)
            .alpha(if (enabled) 1f else 0.40f)
            .clip(CircleShape)
            .background(themeSpec.text.copy(alpha = 0.04f))
            .border(1.dp, themeSpec.text.copy(alpha = 0.06f), CircleShape)
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(imageVector = icon, contentDescription = null, tint = themeSpec.text, modifier = Modifier.size(16.dp))
    }
}

/** A sample at the size the list draws. */
@Composable
internal fun FontSizeSample(
    text: String?,
    level: Int,
    themeSpec: ReadingThemeSpec,
    fontFamily: FontFamily? = null,
    isArabic: Boolean = false,
) {
    if (text.isNullOrBlank()) return
    val sizeSp = mushafActualFontSizeSp(level)
    CompositionLocalProvider(
        LocalLayoutDirection provides if (isArabic) LayoutDirection.Rtl else LayoutDirection.Ltr,
    ) {
        Text(
            text = text,
            fontFamily = fontFamily,
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp * if (isArabic) 1.8f else 1.45f).sp,
            color = themeSpec.text.copy(alpha = 0.80f),
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 14.dp, end = 14.dp, top = 4.dp, bottom = 12.dp),
        )
    }
}

// ── Rewayah differences and rewayat without text ─────────────────────────────

/** The expandable colour legend of the difference highlights (`rewayahDiffLegend.ts`). */
@Composable
internal fun RewayahDiffLegend(themeSpec: ReadingThemeSpec) {
    val strings = LocalBayaanStrings.current
    var isExpanded by rememberSaveable { mutableStateOf(false) }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button) { isExpanded = !isExpanded }
            .testTag("mushaf_rewayah_legend_toggle")
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(
            imageVector = SettingsVectors.InfoRounded,
            contentDescription = null,
            tint = themeSpec.text.copy(alpha = 0.70f),
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = strings.get("settings:mushafSettings.colorLegend", fallback = "Color legend"),
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            color = themeSpec.text.copy(alpha = 0.85f),
            modifier = Modifier.weight(1f),
        )
        Icon(
            imageVector = if (isExpanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
            contentDescription = null,
            tint = themeSpec.text.copy(alpha = 0.40f),
            modifier = Modifier.size(18.dp),
        )
    }
    if (!isExpanded) return
    HorizontalDivider(color = themeSpec.hairlineDivider)
    Column(
        modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        LegendRow(
            label = strings.get("settings:mushafSettings.legendV2.labels.wordVariant", fallback = "Word variant"),
            description = strings.get(
                "settings:mushafSettings.legendV2.descriptions.wordVariant",
                fallback = "Word that reads differently from Hafs",
            ),
            themeSpec = themeSpec,
        ) {
            Box(
                modifier = Modifier
                    .size(width = 18.dp, height = 12.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(DIFF_WORD_COLOR),
            )
        }
        LegendRow(
            label = strings.get("settings:mushafSettings.legendV2.labels.silah", fallback = "Silah"),
            description = strings.get(
                "settings:mushafSettings.legendV2.descriptions.silahDifference",
                fallback = "Pronoun-lengthening mark that differs from Hafs",
            ),
            themeSpec = themeSpec,
        ) {
            Box(modifier = Modifier.size(10.dp).clip(CircleShape).background(DIFF_SILAH_COLOR))
        }
    }
}

@Composable
private fun LegendRow(
    label: String,
    description: String,
    themeSpec: ReadingThemeSpec,
    swatch: @Composable () -> Unit,
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(modifier = Modifier.widthIn(min = 18.dp), contentAlignment = Alignment.Center) { swatch() }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = label,
                fontSize = 12.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = themeSpec.text.copy(alpha = 0.85f),
            )
            Text(text = description, fontSize = 11.5.sp, lineHeight = 16.sp, color = themeSpec.textSecondary)
        }
    }
}

/** The rewayat the app knows but has no mushaf text for: named, and not selectable. */
@Composable
internal fun UnavailableRewayat(entries: List<FfiRewayahTaxonomyEntry>, themeSpec: ReadingThemeSpec) {
    if (entries.isEmpty()) return
    val strings = LocalBayaanStrings.current
    HorizontalDivider(color = themeSpec.hairlineDivider)
    Text(
        text = strings.get(
            "settings:mushafSettings.previewUnavailableHeader",
            fallback = "Text preview not yet available",
        ).uppercase(),
        fontSize = 10.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = if (strings.allowsLetterSpacing) 0.8.sp else 0.sp,
        color = themeSpec.sectionLabelColor,
        modifier = Modifier
            .testTag("mushaf_rewayah_unavailable_header")
            .padding(start = 14.dp, end = 14.dp, top = 12.dp, bottom = 6.dp),
    )
    entries.forEachIndexed { index, entry ->
        if (index > 0) HorizontalDivider(color = themeSpec.hairlineDivider)
        val name = strings.get(
            "content:rewayah.long.${entry.slug}",
            fallback = if (strings.isRtl) entry.longNameArabic else entry.longNameEn,
        )
        val spoken = strings.format(
            "settings:mushafSettings.previewUnavailableLabel",
            mapOf("name" to name),
            fallback = "$name, text preview not yet available",
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .alpha(0.45f)
                .clearAndSetSemantics {
                    contentDescription = spoken
                    testTag = "mushaf_rewayah_unavailable_${entry.slug}"
                }
                .padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(20.dp)
                    .border(1.5.dp, themeSpec.text.copy(alpha = 0.20f), CircleShape),
            )
            Column(modifier = Modifier.weight(1f)) {
                Text(text = name, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, color = themeSpec.text)
                val description = strings.get("content:rewayah.description.${entry.slug}", fallback = "")
                if (description.isNotBlank()) {
                    Text(text = description, fontSize = 11.sp, color = themeSpec.textSecondary)
                }
            }
        }
    }
}

// ── Recitation (opt-in build) ────────────────────────────────────────────────

/** State of the recognition model on this phone. [downloadProgress] (0 to 1) is null when none runs. */
@Immutable
data class RecitationModelInfo(
    val isDownloaded: Boolean,
    val sizeMb: Int,
    val downloadProgress: Float? = null,
)

private enum class RecitationConfirm { REMOVE_MODEL, CLEAR_HISTORY }

/** Mistake checking, vibration, the recognition model and the history (`MushafSettingsContent.tsx`). */
@Composable
internal fun MushafRecitationSettings(
    engine: BayaanEngine?,
    repository: BayaanRepository?,
    model: RecitationModelInfo?,
    onRemoveModel: () -> Unit,
    themeSpec: ReadingThemeSpec,
) {
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    var confirm by remember { mutableStateOf<RecitationConfirm?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (repository != null) {
            val settings by repository.observeAppSettings().collectAsStateWithLifecycle()
            SettingsGroupedCard(themeSpec = themeSpec) {
                SettingsSwitchRow(
                    title = strings.get(
                        "settings:mushafSettings.recitation.checkLabel",
                        fallback = "Check my recitation",
                    ),
                    subtitle = strings.get("settings:mushafSettings.recitation.checkHelper", fallback = ""),
                    checked = settings.recitationCheckMistakes,
                    themeSpec = themeSpec,
                    onCheckedChange = { on ->
                        scope.launch { repository.updateAppSettings(appSettingsPatch(recitationCheckMistakes = on)) }
                    },
                    modifier = Modifier.testTag("mushaf_recitation_check"),
                )
                if (settings.recitationCheckMistakes) {
                    HorizontalDivider(color = themeSpec.hairlineDivider)
                    SettingsSwitchRow(
                        title = strings.get(
                            "settings:mushafSettings.recitation.hapticsLabel",
                            fallback = "Vibrate on mistakes",
                        ),
                        subtitle = null,
                        checked = settings.recitationMistakeHaptics,
                        themeSpec = themeSpec,
                        onCheckedChange = { on ->
                            scope.launch {
                                repository.updateAppSettings(appSettingsPatch(recitationMistakeHaptics = on))
                            }
                        },
                        modifier = Modifier.testTag("mushaf_recitation_haptics"),
                    )
                }
            }
        }
        if (model != null || engine != null) {
            SettingsGroupedCard(themeSpec = themeSpec) {
                if (model != null) {
                    RecitationModelRow(model, themeSpec, onRemove = { confirm = RecitationConfirm.REMOVE_MODEL })
                }
                if (engine != null) {
                    if (model != null) HorizontalDivider(color = themeSpec.hairlineDivider)
                    ActionRow(
                        title = strings.get(
                            "settings:mushafSettings.recitation.historyLabel",
                            fallback = "Recitation history",
                        ),
                        helper = strings.get("settings:mushafSettings.recitation.historyHelper", fallback = ""),
                        themeSpec = themeSpec,
                    ) {
                        TextAction(
                            label = strings.get("common:actions.clear", fallback = "Clear"),
                            themeSpec = themeSpec,
                            onClick = { confirm = RecitationConfirm.CLEAR_HISTORY },
                            tag = "mushaf_recitation_clear_history",
                        )
                    }
                }
            }
        }
    }

    val colors = remember(themeSpec) { themeSpec.toBayaanColors() }
    val cancelLabel = strings.actionCancel
    CompositionLocalProvider(LocalBayaanColors provides colors) {
        when (confirm) {
            RecitationConfirm.REMOVE_MODEL -> SettingsConfirmDialog(
                title = strings.get(
                    "settings:mushafSettings.recitation.removeTitle",
                    fallback = "Remove recognition model?",
                ),
                message = strings.format(
                    "settings:mushafSettings.recitation.removeMessage",
                    mapOf("size" to strings.formatNumber(model?.sizeMb ?: 0)),
                    fallback = "",
                ),
                confirmLabel = strings.get("common:actions.remove", fallback = "Remove"),
                cancelLabel = cancelLabel,
                onConfirm = {
                    confirm = null
                    onRemoveModel()
                },
                onDismiss = { confirm = null },
            )
            RecitationConfirm.CLEAR_HISTORY -> SettingsConfirmDialog(
                title = strings.get(
                    "settings:mushafSettings.recitation.historyConfirmTitle",
                    fallback = "Clear recitation history?",
                ),
                message = strings.get("settings:mushafSettings.recitation.historyConfirmMessage", fallback = ""),
                confirmLabel = strings.get("common:actions.clear", fallback = "Clear"),
                cancelLabel = cancelLabel,
                onConfirm = {
                    confirm = null
                    scope.launch(Dispatchers.IO) { runCatching { engine?.clearRecitationHistory() } }
                },
                onDismiss = { confirm = null },
            )
            null -> Unit
        }
    }
}

@Composable
private fun RecitationModelRow(
    model: RecitationModelInfo,
    themeSpec: ReadingThemeSpec,
    onRemove: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val size = mapOf("size" to strings.formatNumber(model.sizeMb))
    val progress = model.downloadProgress
    val state = when {
        progress != null -> strings.format(
            "settings:mushafSettings.recitation.modelDownloading",
            mapOf("percent" to strings.formatNumber((progress * 100).roundToInt())),
            fallback = "Downloading ${(progress * 100).roundToInt()}%",
        )
        model.isDownloaded -> strings.format(
            "settings:mushafSettings.recitation.modelDownloaded",
            size,
            fallback = "Downloaded, ${model.sizeMb} MB",
        )
        else -> strings.format(
            "settings:mushafSettings.recitation.modelNotDownloaded",
            size,
            fallback = "Not downloaded, ${model.sizeMb} MB",
        )
    }
    ActionRow(
        title = strings.get("settings:mushafSettings.recitation.modelLabel", fallback = "Recognition model"),
        helper = strings.get("settings:mushafSettings.recitation.modelHelper", fallback = ""),
        themeSpec = themeSpec,
    ) {
        if (progress != null) {
            CircularProgressIndicator(modifier = Modifier.size(14.dp), strokeWidth = 2.dp, color = themeSpec.text)
        }
        Text(text = state, fontSize = 12.sp, color = themeSpec.textSecondary)
        if (model.isDownloaded && progress == null) {
            TextAction(
                label = strings.get("common:actions.remove", fallback = "Remove"),
                spokenLabel = strings.get(
                    "settings:mushafSettings.recitation.removeModel",
                    fallback = "Remove recognition model",
                ),
                themeSpec = themeSpec,
                onClick = onRemove,
                tag = "mushaf_recitation_remove_model",
            )
        }
    }
}

@Composable
private fun ActionRow(
    title: String,
    helper: String,
    themeSpec: ReadingThemeSpec,
    action: @Composable () -> Unit,
) {
    Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = title,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.text.copy(alpha = 0.85f),
                modifier = Modifier.weight(1f),
            )
            action()
        }
        if (helper.isNotBlank()) {
            Spacer(modifier = Modifier.height(2.dp))
            Text(text = helper, fontSize = 11.5.sp, lineHeight = 16.sp, color = themeSpec.textSecondary)
        }
    }
}

@Composable
private fun TextAction(
    label: String,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
    tag: String,
    spokenLabel: String = label,
) {
    Text(
        text = label,
        fontSize = 12.5.sp,
        fontWeight = FontWeight.SemiBold,
        color = themeSpec.text,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClickLabel = spokenLabel, onClick = onClick)
            .testTag(tag)
            .padding(horizontal = 8.dp, vertical = 8.dp),
    )
}
