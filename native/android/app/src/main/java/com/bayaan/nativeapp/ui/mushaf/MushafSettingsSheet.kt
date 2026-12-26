package com.bayaan.nativeapp.ui.mushaf

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiReadingThemePreviewContent
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.ui.study.shownTranslationId
import com.bayaan.nativeapp.ui.study.translationSourceLine
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.arabicLevelToScale
import com.bayaan.nativeapp.ui.settings.arabicScaleToLevel
import com.bayaan.nativeapp.ui.settings.resolveUnicodePreviewScript
import com.bayaan.nativeapp.ui.settings.translationLevelToScale
import com.bayaan.nativeapp.ui.settings.translationScaleToLevel
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.windowDp

/**
 * Exact 7-color canonical Tajweed gradient (`develop-ref/components/MushafSettingsContent.tsx:407-419`
 * & `constants/tajweedColors.ts`):
 * madda_necessary -> madda_obligatory_mottasel -> madda_permissible -> madda_normal ->
 * ghunnah -> qalaqah -> idgham_mutajanisayn.
 */
private val TAJWEED_BAR_GRADIENT = listOf(
    Color(0xFFBF0100),
    Color(0xFFFF3EAE),
    Color(0xFFF47215),
    Color(0xFFC38A07),
    Color(0xFF0CBF71),
    Color(0xFF57CFFF),
    Color(0xFF0088C7),
)

/**
 * Exact `origin/develop` Android Mushaf Settings Bottom Sheet (`MushafSettingsContent.tsx`,
 * `ReadingThemeContent.tsx`):
 * - Fixed 82% viewport height cap, `20dp` top corners + hairline `text@8%` top/side border,
 *   `0.50f` scrim, `0.dp` tonal elevation, `40×2.5dp` handle.
 * - `ModalBottomSheetProperties(shouldDismissOnBackPress = false)` + unconditional `BackHandler`
 *   so Reading Theme sub-screen steps cleanly back to Settings before closing.
 * - Canonical section order: `VIEW TYPE` -> `SCROLL DIRECTION` -> `PAGE DESIGN` ->
 *   `READING THEME` (single-line theme name + `text@20%` chevron) -> `WORD BY WORD` (always visible) ->
 *   List `TRANSLATIONS` & font sizes -> `TEXT THICKNESS` -> `DIVINE NAMES` & `Thematic Highlighting` ->
 *   `FONT` (`Tajweed Coloring` 7-color unified `16dp` capsule + 4 canonical 604p styles) ->
 *   `REWAYAH` (collapsed `RewayahAccordion`).
 * - ZERO Auto-Scroll settings; optional Recitation section strictly gated behind [RecitationAvailability.isMushafRecitationSettingsVisible] (hidden in default production Android builds and Player context).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MushafSettingsSheet(
    uiState: MushafUiState,
    isTablet: Boolean,
    onSelectReadingMode: (MushafReadingMode) -> Unit,
    onSelectScrollMode: (MushafScrollMode) -> Unit,
    onSelectPageDesign: (MushafPageDesign) -> Unit,
    onSelectRenderer: (MushafRenderer) -> Unit,
    onSelectRewayah: (RewayahId) -> Unit,
    onSelectReadingTheme: (ReadingThemeSpec) -> Unit,
    onSetTajweedEnabled: (Boolean) -> Unit,
    onSetShowRewayahDiffs: (Boolean) -> Unit,
    onSetShowThemes: (Boolean) -> Unit,
    onSelectAllahNameColor: (String?) -> Unit,
    onSelectTextWeight: (MushafTextWeight) -> Unit,
    onSetFontScale: (Float) -> Unit,
    onSetTranslationFontScale: (Float) -> Unit,
    onSetShowTranslationsInVerseMode: (Boolean) -> Unit,
    onSetWbwInlineEnabled: (Boolean) -> Unit,
    onSetWbwShowTranslation: (Boolean) -> Unit,
    onSetWbwShowTransliteration: (Boolean) -> Unit,
    onToggleTranslationEdition: (String) -> Unit,
    onDismiss: () -> Unit,
    onSelectAppearanceMode: (AppearanceMode) -> Unit = {},
    isPlayerContext: Boolean = false,
    onSetShowTransliteration: (Boolean) -> Unit = {},
    onSetTransliterationFontScale: (Float) -> Unit = {},
    recitationAvailable: Boolean = RecitationAvailability.isRecitationAvailable,
    recitationModel: RecitationModelInfo? = null,
    onRemoveRecitationModel: () -> Unit = {},
    engine: BayaanEngine? = null,
) {
    val strings = LocalBayaanStrings.current
    val themeSpec = uiState.themeSpec
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val configuration = LocalConfiguration.current
    val effectiveIsTablet = isTablet || TabletLayout.isTablet(configuration)
    val screenHeightDp = windowDp(configuration.screenHeightDp.toFloat())
    val maxSheetHeight = (screenHeightDp * 0.82f).coerceAtLeast(420.dp)
    val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)

    val context = LocalContext.current
    val resolvedEngine = engine ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val repository = LocalBayaanRepository.current
    val sheetData = rememberMushafSettingsData(
        engine = resolvedEngine,
        repository = repository,
        rewayah = uiState.rewayah,
        translationId = uiState.selectedTranslationIds.firstOrNull(),
    )

    var showReadingThemeSubscreen by remember { mutableStateOf(false) }
    var rewayahAccordionExpanded by remember { mutableStateOf(false) }

    val isHafs = uiState.rewayah == RewayahId.HAFS
    val rewayatList = uiState.rewayahMetaList
    val activeMeta = rewayatList.firstOrNull { meta ->
        meta.id.toAppModel() == uiState.rewayah ||
            meta.slug.equals(uiState.rewayah.canonicalSlug, ignoreCase = true)
    }
    val activeRewayahDisplayName = strings.get(
        "content:rewayah.long.${uiState.rewayah.canonicalSlug}",
        fallback = if (strings.isRtl) {
            activeMeta?.nameArabic?.takeIf { it.isNotBlank() } ?: uiState.rewayah.arabicName
        } else {
            activeMeta?.nameEn?.takeIf { it.isNotBlank() } ?: uiState.rewayah.displayName
        },
    )
    val activeRewayahShortLabel = shortRewayahLabel(strings, uiState.rewayah)

    val sheetBody: @Composable (PaddingValues, Dp, Boolean) -> Unit = { listPadding, bodyMaxHeight, addNavBarsPadding ->
        DialogSystemBars(isDark = themeSpec.isDark)
        if (showReadingThemeSubscreen) {
            ReadingThemeSubScreen(
                rewayah = uiState.rewayah,
                script = uiState.script,
                previewContent = sheetData.themePreview,
                isTablet = effectiveIsTablet,
                themeSpec = themeSpec,
                appearanceMode = uiState.appearanceMode,
                catalog = uiState.themeCatalog,
                maxHeight = bodyMaxHeight,
                contentPadding = listPadding,
                applyNavigationBarsPadding = addNavBarsPadding,
                onSelectTheme = onSelectReadingTheme,
                onSelectAppearanceMode = onSelectAppearanceMode,
                onBack = { showReadingThemeSubscreen = false },
            )
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = bodyMaxHeight)
                    .then(if (addNavBarsPadding) Modifier.navigationBarsPadding() else Modifier)
                    .testTag("mushaf_settings_list"),
                contentPadding = listPadding,
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                    // Centered Sheet Title (`Mushaf Settings`)
                    item(key = "header") {
                        Text(
                            text = strings.get("settings:mushafSettings.title", fallback = "Mushaf Settings"),
                            fontSize = 20.sp,
                            fontWeight = FontWeight.Bold,
                            color = themeSpec.text,
                            textAlign = TextAlign.Center,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 2.dp),
                        )
                    }

                    // The player always lists verses, so it has no view type or scroll direction (`MushafSettingsContent.tsx:905`).
                    if (!isPlayerContext) {
                        // 1. VIEW TYPE (Mushaf / List — exact `MushafSettingsContent.tsx:907-958`)
                        item(key = "view_type") {
                            SettingsSection(
                                title = strings.get("settings:mushafSettings.viewTypeHeader", fallback = "View Type"),
                                themeSpec = themeSpec,
                            ) {
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    RadioCheckIconRow(
                                        label = strings.get("settings:mushafSettings.viewMushaf", fallback = "Mushaf"),
                                        icon = BayaanMushafIcons.MushafPagePill,
                                        selected = uiState.readingMode != MushafReadingMode.VERSE_BY_VERSE,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectReadingMode(MushafReadingMode.CLASSIC_PAGE) },
                                    )
                                    HorizontalDivider(color = themeSpec.hairlineDivider)
                                    RadioCheckIconRow(
                                        label = strings.get("settings:mushafSettings.viewList", fallback = "List"),
                                        icon = BayaanMushafIcons.ListViewPill,
                                        selected = uiState.readingMode == MushafReadingMode.VERSE_BY_VERSE,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectReadingMode(MushafReadingMode.VERSE_BY_VERSE) },
                                    )
                                }
                            }
                        }

                        // 2. SCROLL DIRECTION (Horizontal / Vertical — both view types, `MushafSettingsContent.tsx:960-1011`)
                        item(key = "scroll_direction") {
                            SettingsSection(
                                title = strings.get(
                                    "settings:mushafSettings.scrollDirectionHeader",
                                    fallback = "Scroll Direction",
                                ),
                                themeSpec = themeSpec,
                            ) {
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    RadioCheckIconRow(
                                        label = strings.get("settings:mushafSettings.horizontal", fallback = "Horizontal"),
                                        icon = BayaanMushafIcons.HorizontalScrollPill,
                                        selected = uiState.scrollMode == MushafScrollMode.HORIZONTAL,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectScrollMode(MushafScrollMode.HORIZONTAL) },
                                    )
                                    HorizontalDivider(color = themeSpec.hairlineDivider)
                                    RadioCheckIconRow(
                                        label = strings.get("settings:mushafSettings.vertical", fallback = "Vertical"),
                                        icon = BayaanMushafIcons.VerticalScrollPill,
                                        selected = uiState.scrollMode == MushafScrollMode.VERTICAL,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectScrollMode(MushafScrollMode.VERTICAL) },
                                    )
                                }
                            }
                        }
                    }

                    // 3. PAGE DESIGN (`Fullscreen` FIRST, `Book` SECOND — Mushaf + Horizontal)
                    if (uiState.readingMode != MushafReadingMode.VERSE_BY_VERSE &&
                        uiState.scrollMode == MushafScrollMode.HORIZONTAL
                    ) {
                        item(key = "page_design") {
                            SettingsSection(
                                title = strings.get(
                                    "settings:mushafSettings.pageDesignHeader",
                                    fallback = "Page Design",
                                ),
                                themeSpec = themeSpec,
                            ) {
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    RadioCheckIconRow(
                                        label = strings.get("settings:mushafSettings.fullscreen", fallback = "Fullscreen"),
                                        icon = BayaanMushafIcons.FullscreenPill,
                                        selected = uiState.pageDesign == MushafPageDesign.FULLSCREEN,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectPageDesign(MushafPageDesign.FULLSCREEN) },
                                    )
                                    HorizontalDivider(color = themeSpec.hairlineDivider)
                                    RadioCheckIconRow(
                                        label = strings.get("settings:mushafSettings.book", fallback = "Book"),
                                        icon = BayaanMushafIcons.BookLayoutPill,
                                        selected = uiState.pageDesign == MushafPageDesign.BOOK,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectPageDesign(MushafPageDesign.BOOK) },
                                    )
                                }
                            }
                        }
                    }

                    // 4. READING THEME — Exact single-line row (`MushafSettingsContent.tsx:1073-1098`):
                    // Active theme name / "System" ONLY + subtle text@20% chevron-right (no swatch, no double title)
                    item(key = "reading_theme_nav") {
                        val themeRowLabel = if (uiState.appearanceMode == AppearanceMode.SYSTEM) {
                            strings.get("settings:mushafSettings.system", fallback = "System")
                        } else {
                            strings.get(themeSpec.nameKey, fallback = themeSpec.name)
                        }
                        SettingsSection(
                            title = strings.get(
                                "settings:mushafSettings.readingThemeHeader",
                                fallback = "Reading Theme",
                            ),
                            themeSpec = themeSpec,
                        ) {
                            SettingsGroupedCard(themeSpec = themeSpec) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clickable(role = Role.Button) { showReadingThemeSubscreen = true }
                                        .padding(horizontal = 14.dp, vertical = 12.dp)
                                        .testTag("mushaf_settings_reading_theme_row"),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Text(
                                        text = themeRowLabel,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = themeSpec.text.copy(alpha = 0.85f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f),
                                    )
                                    Icon(
                                        imageVector = if (strings.isRtl) {
                                            BayaanMushafIcons.ChevronLeft
                                        } else {
                                            BayaanMushafIcons.ChevronRight
                                        },
                                        contentDescription = null,
                                        tint = themeSpec.text.copy(alpha = 0.20f),
                                        modifier = Modifier.size(18.dp),
                                    )
                                }
                            }
                        }
                    }

                    // 5. WORD BY WORD — Always visible in both Mushaf & List modes (`MushafSettingsContent.tsx:1100-1159`)
                    item(key = "wbw_section") {
                        SettingsSection(
                            title = strings.get(
                                "settings:mushafSettings.wordByWordHeader",
                                fallback = "Word by Word",
                            ),
                            themeSpec = themeSpec,
                        ) {
                            SettingsGroupedCard(themeSpec = themeSpec) {
                                if (!isPlayerContext && uiState.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
                                    SettingsSwitchRow(
                                        title = strings.get(
                                            "settings:mushafSettings.wordByWord",
                                            fallback = "Word by Word",
                                        ),
                                        subtitle = null,
                                        checked = uiState.wbwInlineEnabled,
                                        themeSpec = themeSpec,
                                        onCheckedChange = onSetWbwInlineEnabled,
                                    )
                                    HorizontalDivider(color = themeSpec.hairlineDivider)
                                }
                                CheckOptionRow(
                                    title = strings.get(
                                        "settings:mushafSettings.englishMeanings",
                                        fallback = "English Meanings",
                                    ),
                                    checked = uiState.wbwShowTranslation,
                                    themeSpec = themeSpec,
                                    onClick = { onSetWbwShowTranslation(!uiState.wbwShowTranslation) },
                                )
                                HorizontalDivider(color = themeSpec.hairlineDivider)
                                CheckOptionRow(
                                    title = strings.get(
                                        "settings:mushafSettings.transliteration",
                                        fallback = "Transliteration",
                                    ),
                                    checked = uiState.wbwShowTransliteration,
                                    themeSpec = themeSpec,
                                    onClick = { onSetWbwShowTransliteration(!uiState.wbwShowTransliteration) },
                                )
                            }
                        }
                    }

                    // 6. List-mode Font Sizes & Translations (`MushafSettingsContent.tsx:1161-1241`)
                    if (uiState.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
                        item(key = "list_translations") {
                            SettingsSection(
                                title = strings.get("common:terms.translations", fallback = "Translations"),
                                themeSpec = themeSpec,
                            ) {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    SettingsGroupedCard(themeSpec = themeSpec) {
                                        val level = arabicScaleToLevel(uiState.fontScale)
                                        FontSizeRow(
                                            label = strings.get(
                                                "settings:mushafSettings.arabicFontSize",
                                                fallback = "Arabic Font Size",
                                            ),
                                            level = level,
                                            themeSpec = themeSpec,
                                            onLevelChange = { onSetFontScale(arabicLevelToScale(it)) },
                                            tag = "mushaf_arabic_font_size",
                                        )
                                        FontSizeSample(
                                            text = sheetData.themePreview?.basmala,
                                            level = level,
                                            themeSpec = themeSpec,
                                            fontFamily = rememberMushafFontFamily(
                                                script = resolveUnicodePreviewScript(uiState.script),
                                                rewayah = uiState.rewayah,
                                            ),
                                            isArabic = true,
                                        )
                                    }

                                    // The transliteration spells Hafs; other rewayat have none.
                                    if (isHafs) {
                                        SettingsGroupedCard(themeSpec = themeSpec) {
                                            SettingsSwitchRow(
                                                title = strings.get(
                                                    "settings:mushafSettings.transliteration",
                                                    fallback = "Transliteration",
                                                ),
                                                subtitle = null,
                                                checked = uiState.showTransliteration,
                                                themeSpec = themeSpec,
                                                onCheckedChange = onSetShowTransliteration,
                                                modifier = Modifier.testTag("mushaf_list_transliteration"),
                                            )
                                            if (uiState.showTransliteration) {
                                                val level = translationScaleToLevel(uiState.transliterationFontScale)
                                                HorizontalDivider(color = themeSpec.hairlineDivider)
                                                FontSizeRow(
                                                    label = strings.get(
                                                        "settings:mushafSettings.fontSize",
                                                        fallback = "Font Size",
                                                    ),
                                                    accessibilityLabel = strings.get(
                                                        "settings:mushafSettings.transliteration",
                                                        fallback = "Transliteration",
                                                    ),
                                                    level = level,
                                                    themeSpec = themeSpec,
                                                    onLevelChange = {
                                                        onSetTransliterationFontScale(translationLevelToScale(it))
                                                    },
                                                    tag = "mushaf_transliteration_font_size",
                                                )
                                                FontSizeSample(
                                                    text = sheetData.sampleTransliteration,
                                                    level = level,
                                                    themeSpec = themeSpec,
                                                )
                                            }
                                        }
                                    }

                                    SettingsGroupedCard(themeSpec = themeSpec) {
                                        SettingsSwitchRow(
                                            title = strings.get(
                                                "settings:mushafSettings.translation",
                                                fallback = "Translation",
                                            ),
                                            subtitle = translationSourceLine(
                                                strings,
                                                shownTranslationId(
                                                    uiState.selectedTranslationIds,
                                                    sheetData.installedTranslationIds,
                                                ),
                                                uiState.availableTranslations,
                                            ),
                                            checked = uiState.showTranslationsInVerseMode,
                                            themeSpec = themeSpec,
                                            onCheckedChange = onSetShowTranslationsInVerseMode,
                                        )
                                        if (uiState.showTranslationsInVerseMode &&
                                            uiState.availableTranslations.isNotEmpty()
                                        ) {
                                            // An edition that is not on the phone has no text to show.
                                            uiState.availableTranslations.filter {
                                                it.identifier in sheetData.installedTranslationIds ||
                                                    it.identifier in uiState.selectedTranslationIds
                                            }.forEach { ed: TranslationEdition ->
                                                HorizontalDivider(color = themeSpec.hairlineDivider)
                                                val active = uiState.selectedTranslationIds.contains(ed.identifier)
                                                CheckOptionRow(
                                                    title = ed.name,
                                                    subtitle = ed.englishName.takeIf { it.isNotBlank() && it != ed.name },
                                                    checked = active,
                                                    themeSpec = themeSpec,
                                                    onClick = { onToggleTranslationEdition(ed.identifier) },
                                                )
                                            }
                                        }
                                        if (uiState.showTranslationsInVerseMode) {
                                            HorizontalDivider(color = themeSpec.hairlineDivider)
                                            val level = translationScaleToLevel(uiState.translationFontScale)
                                            FontSizeRow(
                                                label = strings.get(
                                                    "settings:mushafSettings.fontSize",
                                                    fallback = "Font Size",
                                                ),
                                                accessibilityLabel = strings.get(
                                                    "settings:mushafSettings.translation",
                                                    fallback = "Translation",
                                                ),
                                                level = level,
                                                themeSpec = themeSpec,
                                                onLevelChange = { onSetTranslationFontScale(translationLevelToScale(it)) },
                                                tag = "mushaf_translation_font_size",
                                            )
                                            FontSizeSample(
                                                text = sheetData.sampleTranslation,
                                                level = level,
                                                themeSpec = themeSpec,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 7. TEXT THICKNESS (`MushafSettingsContent.tsx:1243-1252`, BEFORE FONT)
                    item(key = "text_thickness") {
                        SettingsSection(
                            title = strings.get(
                                "settings:mushafSettings.textThicknessHeader",
                                fallback = "Text Thickness",
                            ),
                            themeSpec = themeSpec,
                        ) {
                            SettingsGroupedCard(themeSpec = themeSpec) {
                                MushafTextWeight.entries.forEachIndexed { idx, weight ->
                                    if (idx > 0) {
                                        HorizontalDivider(color = themeSpec.hairlineDivider)
                                    }
                                    val (label, desc) = when (weight) {
                                        MushafTextWeight.NORMAL -> Pair(
                                            strings.get("settings:mushafSettings.weights.normal.label", fallback = "Normal"),
                                            strings.get("settings:mushafSettings.weights.normal.description", fallback = "Original mushaf weight"),
                                        )
                                        MushafTextWeight.MEDIUM -> Pair(
                                            strings.get("settings:mushafSettings.weights.medium.label", fallback = "Medium"),
                                            strings.get("settings:mushafSettings.weights.medium.description", fallback = "Slightly more prominent"),
                                        )
                                        MushafTextWeight.BOLD -> Pair(
                                            strings.get("settings:mushafSettings.weights.bold.label", fallback = "Bold"),
                                            strings.get("settings:mushafSettings.weights.bold.description", fallback = "Maximum prominence"),
                                        )
                                    }
                                    RadioCircleRow(
                                        title = label,
                                        subtitle = desc,
                                        selected = uiState.arabicTextWeight == weight,
                                        enabled = true,
                                        themeSpec = themeSpec,
                                        onClick = { onSelectTextWeight(weight) },
                                    )
                                }
                            }
                        }
                    }

                    // 8. DIVINE NAMES & THEMATIC HIGHLIGHTING (`MushafSettingsContent.tsx:1254-1299`, BEFORE FONT)
                    item(key = "highlights_section") {
                        SettingsSection(
                            title = strings.get(
                                "settings:mushafSettings.divineNamesHeader",
                                fallback = "Divine Names",
                            ),
                            themeSpec = themeSpec,
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    val allahEnabled = uiState.allahNameHighlightColorKey != null
                                    SettingsSwitchRow(
                                        title = strings.get(
                                            "settings:mushafSettings.highlightAllah",
                                            fallback = "Highlight Allah / Rabb",
                                        ),
                                        subtitle = strings.get(
                                            "settings:mushafSettings.highlightAllahHelper",
                                            fallback = "Highlights Allah's name and divine title forms like Rabb in the mushaf.",
                                        ),
                                        checked = allahEnabled,
                                        themeSpec = themeSpec,
                                        // Switching it back on restores the colour chosen last.
                                        onCheckedChange = { on ->
                                            onSelectAllahNameColor(if (on) uiState.lastAllahNameColorKey else null)
                                        },
                                    )
                                    if (allahEnabled && uiState.allahNameHighlightOptions.isNotEmpty()) {
                                        HorizontalDivider(color = themeSpec.hairlineDivider)
                                        AllahColorSwatchesRow(
                                            options = uiState.allahNameHighlightOptions,
                                            activeKey = uiState.allahNameHighlightColorKey,
                                            themeSpec = themeSpec,
                                            onSelect = onSelectAllahNameColor,
                                        )
                                    }
                                }

                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    SettingsSwitchRow(
                                        title = strings.get(
                                            "settings:mushafSettings.thematicHighlighting",
                                            fallback = "Thematic Highlighting",
                                        ),
                                        subtitle = strings.get(
                                            "settings:mushafSettings.thematicHelper",
                                            fallback = "Alternating highlights by thematic passage",
                                        ),
                                        checked = uiState.showThemes,
                                        themeSpec = themeSpec,
                                        onCheckedChange = onSetShowThemes,
                                    )
                                }
                            }
                        }
                    }

                    // 8b. RECITATION SECTION (strictly gated by RecitationAvailability — hidden on Android Release & in Player context; `MushafSettingsContent.tsx:1326`)
                    if (RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext, recitationAvailable)) {
                        item(key = "recitation_section") {
                            SettingsSection(
                                title = strings.get(
                                    "settings:mushafSettings.recitationHeader",
                                    fallback = "Recitation",
                                ),
                                themeSpec = themeSpec,
                                modifier = Modifier.testTag("mushaf_settings_recitation_section"),
                            ) {
                                MushafRecitationSettings(
                                    engine = resolvedEngine,
                                    repository = repository,
                                    model = recitationModel,
                                    onRemoveModel = onRemoveRecitationModel,
                                    themeSpec = themeSpec,
                                )
                            }
                        }
                    }

                    // 9. FONT SECTION: Tajweed 7-color capsule toggle + 4 Canonical 604p Styles (`MushafSettingsContent.tsx:1362-1434`)
                    item(key = "font_section") {
                        SettingsSection(
                            title = strings.get("settings:mushafSettings.fontHeader", fallback = "Font"),
                            themeSpec = themeSpec,
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                // Card 1: Tajweed Coloring with exact develop-ref TajweedToggle capsule
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .alpha(if (isHafs) 1f else 0.50f)
                                            .toggleable(
                                                value = uiState.tajweedEnabled && isHafs,
                                                enabled = isHafs,
                                                role = Role.Switch,
                                                onValueChange = { onSetTajweedEnabled(!uiState.tajweedEnabled) },
                                            )
                                            .testTag("mushaf_tajweed_toggle")
                                            .padding(horizontal = 14.dp, vertical = 12.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = strings.get(
                                                    "settings:mushafSettings.tajweedColoring",
                                                    fallback = "Tajweed Coloring",
                                                ),
                                                fontSize = 14.sp,
                                                fontWeight = FontWeight.Medium,
                                                color = themeSpec.text,
                                            )
                                            Text(
                                                text = if (!isHafs) {
                                                    strings.format(
                                                        "settings:mushafSettings.hafsOnlyTajweed",
                                                        mapOf("rewayah" to activeRewayahShortLabel),
                                                        fallback = "Hafs only. Not shown for $activeRewayahShortLabel.",
                                                    )
                                                } else {
                                                    strings.get(
                                                        "settings:mushafSettings.tajweedDescription",
                                                        fallback = "Highlight rules with colors",
                                                    )
                                                },
                                                fontSize = 11.5.sp,
                                                color = themeSpec.textSecondary,
                                            )
                                        }
                                        Spacer(modifier = Modifier.width(12.dp))
                                        TajweedGradientTogglePill(
                                            enabled = uiState.tajweedEnabled && isHafs,
                                            disabled = !isHafs,
                                            themeSpec = themeSpec,
                                        )
                                    }
                                }

                                // Card 2: 4 Canonical 604-page Mushaf Fonts with leading 20dp radio circles
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    MushafRenderer.entries.forEachIndexed { idx, renderer ->
                                        val isEnabled = !renderer.isHafsOnly || isHafs
                                        val isSelected = uiState.renderer == renderer
                                        if (idx > 0) {
                                            HorizontalDivider(color = themeSpec.hairlineDivider)
                                        }
                                        RadioCircleRow(
                                            title = rendererTitle(renderer, strings),
                                            subtitle = if (!isEnabled) {
                                                strings.format(
                                                    "settings:mushafSettings.hafsOnlyFont",
                                                    mapOf("rewayah" to activeRewayahShortLabel),
                                                    fallback = "Hafs only. This font lacks marks used by $activeRewayahShortLabel.",
                                                )
                                            } else {
                                                rendererSubtitle(renderer, strings)
                                            },
                                            selected = isSelected,
                                            enabled = isEnabled,
                                            themeSpec = themeSpec,
                                            onClick = { onSelectRenderer(renderer) },
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // 10. REWAYAH SECTION: Optional Diff Toggle + helper + Collapsed RewayahAccordion (`MushafSettingsContent.tsx:1439-1472`)
                    item(key = "rewayah_section") {
                        SettingsSection(
                            title = strings.get("settings:mushafSettings.rewayahHeader", fallback = "Rewayah"),
                            themeSpec = themeSpec,
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                if (!isHafs) {
                                    SettingsGroupedCard(themeSpec = themeSpec) {
                                        SettingsSwitchRow(
                                            title = strings.get(
                                                "settings:mushafSettings.showDifferences",
                                                fallback = "Show Differences",
                                            ),
                                            // Every bundled difference file marks silah as well as words.
                                            subtitle = strings.get(
                                                "settings:mushafSettings.legendV2.summary.wordsAndSilah",
                                                fallback = "Tints words that read differently from Hafs and colors silah marks.",
                                            ),
                                            checked = uiState.showRewayahDiffs,
                                            themeSpec = themeSpec,
                                            onCheckedChange = onSetShowRewayahDiffs,
                                        )
                                        HorizontalDivider(color = themeSpec.hairlineDivider)
                                        RewayahDiffLegend(themeSpec = themeSpec)
                                    }
                                }

                                val dkV2Name = strings.get(
                                    "settings:mushafSettings.fonts.dkV2.label",
                                    fallback = "Madani 1421",
                                )
                                if (uiState.renderer == MushafRenderer.DK_INDOPAK) {
                                    Text(
                                        text = strings.format(
                                            "settings:mushafSettings.indopakHafsOnly",
                                            mapOf("font" to dkV2Name),
                                            fallback = "IndoPak shows Hafs only. Choosing another rewayah switches the font to $dkV2Name.",
                                        ),
                                        fontSize = 11.5.sp,
                                        color = themeSpec.textSecondary,
                                        modifier = Modifier.padding(horizontal = 4.dp),
                                    )
                                } else if (uiState.renderer == MushafRenderer.QCF_V2) {
                                    Text(
                                        text = strings.format(
                                            "settings:mushafSettings.qcfOtherRewayat",
                                            mapOf("font" to dkV2Name),
                                            fallback = "Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in $dkV2Name.",
                                        ),
                                        fontSize = 11.5.sp,
                                        color = themeSpec.textSecondary,
                                        modifier = Modifier.padding(horizontal = 4.dp),
                                    )
                                }

                                // Collapsed RewayahAccordion matching RewayahAccordion.tsx
                                SettingsGroupedCard(themeSpec = themeSpec) {
                                    val accordionLabel = strings.format(
                                        if (rewayahAccordionExpanded) {
                                            "settings:mushafSettings.rewayahCollapseLabel"
                                        } else {
                                            "settings:mushafSettings.rewayahExpandLabel"
                                        },
                                        mapOf("name" to activeRewayahDisplayName),
                                        fallback = "Rewayah: $activeRewayahDisplayName",
                                    )
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clickable(role = Role.Button) {
                                                rewayahAccordionExpanded = !rewayahAccordionExpanded
                                            }
                                            .semantics { contentDescription = accordionLabel }
                                            .testTag("mushaf_rewayah_accordion")
                                            .padding(horizontal = 14.dp, vertical = 13.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = strings.get(
                                                    "settings:mushafSettings.currentlyReading",
                                                    fallback = "Currently reading",
                                                ).uppercase(),
                                                fontSize = 10.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                letterSpacing = if (strings.allowsLetterSpacing) 0.6.sp else 0.sp,
                                                color = themeSpec.sectionLabelColor,
                                            )
                                            Spacer(modifier = Modifier.height(2.dp))
                                            Text(
                                                text = activeRewayahDisplayName,
                                                fontSize = 14.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = themeSpec.text,
                                            )
                                        }
                                        Icon(
                                            imageVector = if (rewayahAccordionExpanded) {
                                                BayaanMushafIcons.ChevronUp
                                            } else {
                                                BayaanMushafIcons.ChevronDown
                                            },
                                            contentDescription = null,
                                            tint = themeSpec.textSecondary,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }

                                    AnimatedVisibility(visible = rewayahAccordionExpanded) {
                                        Column(modifier = Modifier.fillMaxWidth()) {
                                            val entries: List<Pair<RewayahId, FfiRewayahMeta?>> =
                                                if (rewayatList.isNotEmpty()) {
                                                    rewayatList.map { meta -> meta.id.toAppModel() to meta }
                                                } else {
                                                    RewayahId.entries.map { it to null }
                                                }
                                            entries.forEach { (rew, meta) ->
                                                HorizontalDivider(color = themeSpec.hairlineDivider)
                                                val title = strings.get(
                                                    "content:rewayah.long.${rew.canonicalSlug}",
                                                    fallback = if (strings.isRtl) {
                                                        meta?.nameArabic?.takeIf { it.isNotBlank() } ?: rew.arabicName
                                                    } else {
                                                        meta?.nameEn?.takeIf { it.isNotBlank() } ?: rew.displayName
                                                    },
                                                )
                                                val subtitle = strings.get(
                                                    "content:rewayah.description.${rew.canonicalSlug}",
                                                    fallback = if (strings.isRtl) {
                                                        meta?.qariArabic.orEmpty()
                                                    } else {
                                                        meta?.qariEn.orEmpty()
                                                    },
                                                )
                                                RadioCircleRow(
                                                    title = title,
                                                    subtitle = subtitle,
                                                    selected = uiState.rewayah == rew,
                                                    enabled = true,
                                                    themeSpec = themeSpec,
                                                    onClick = {
                                                        onSelectRewayah(rew)
                                                        rewayahAccordionExpanded = false
                                                    },
                                                )
                                            }
                                            UnavailableRewayat(
                                                entries = sheetData.unavailableRewayat,
                                                themeSpec = themeSpec,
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

    if (effectiveIsTablet) {
        val tabletBodyMaxHeight = AdaptiveSheetMetrics.SheetMaxHeight - 40.dp
        CompositionLocalProvider(LocalBayaanColors provides themeSpec.toBayaanColors()) {
            AdaptiveActionSheet(
                onDismiss = onDismiss,
                title = null,
                paneLabel = strings.get("settings:mushafSettings.title", fallback = "Mushaf Settings"),
                tabletPresentation = TabletSheetPresentation.CARD,
                scrimAlpha = 0.50f,
                sheetState = sheetState,
                isTabletOverride = true,
            ) {
                BackHandler(enabled = showReadingThemeSubscreen) {
                    showReadingThemeSubscreen = false
                }
                sheetBody(
                    PaddingValues(start = 0.dp, end = 0.dp, top = 0.dp, bottom = 12.dp),
                    tabletBodyMaxHeight,
                    false,
                )
            }
        }
    } else {
        ModalBottomSheet(
            onDismissRequest = onDismiss,
            sheetState = sheetState,
            modifier = Modifier,
            shape = sheetShape,
            containerColor = themeSpec.sheetBackground,
            contentColor = themeSpec.text,
            scrimColor = Color.Black.copy(alpha = 0.50f),
            tonalElevation = 0.dp,
            properties = ModalBottomSheetProperties(
                shouldDismissOnBackPress = false,
            ),
            dragHandle = null,
        ) {
            BackHandler(enabled = true) {
                if (showReadingThemeSubscreen) {
                    showReadingThemeSubscreen = false
                } else {
                    onDismiss()
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(sheetShape)
                    .mushafSheetTopBorder(
                        color = themeSpec.text.copy(alpha = 0.08f),
                        cornerRadius = 20.dp,
                    ),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(
                    modifier = Modifier
                        .padding(vertical = 10.dp)
                        .width(40.dp)
                        .height(2.5.dp)
                        .clip(CircleShape)
                        .background(themeSpec.dragHandleColor),
                )
                sheetBody(
                    PaddingValues(
                        start = 20.dp,
                        end = 20.dp,
                        top = 2.dp,
                        bottom = 28.dp,
                    ),
                    maxSheetHeight,
                    true,
                )
            }
        }
    }
}

/**
 * Exact `develop-ref` `ReadingThemeContent.tsx:85-210` sub-screen inside `MushafSettingsSheet`:
 * - Back header (`ChevronLeft` + `"Reading Theme"`)
 * - Surah An-Nas miniature preview in the active theme colors
 * - Disclosure text + persisted `System | Light | Dark` segmented control with index auto-pairing
 * - `FlowRow` of `60×72dp` portrait theme chips showing ONLY the 7 themes of the active polarity
 *   (`effectiveMode === 'dark' ? darkThemes : lightThemes`, NEVER mixing light + dark chips).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ReadingThemeSubScreen(
    rewayah: RewayahId,
    script: MushafScript,
    previewContent: FfiReadingThemePreviewContent?,
    isTablet: Boolean,
    themeSpec: ReadingThemeSpec,
    appearanceMode: AppearanceMode,
    catalog: ReadingThemeCatalog,
    maxHeight: Dp,
    onSelectTheme: (ReadingThemeSpec) -> Unit,
    onSelectAppearanceMode: (AppearanceMode) -> Unit,
    onBack: () -> Unit,
    contentPadding: PaddingValues = PaddingValues(start = 20.dp, end = 20.dp, top = 2.dp, bottom = 28.dp),
    applyNavigationBarsPadding: Boolean = true,
) {
    val strings = LocalBayaanStrings.current
    val scheherazadeFont = rememberScheherazadeFontFamily()

    // Exact ReadingThemeContent.tsx:103-110: always display the 7 themes matching active polarity
    val displayedThemes = remember(catalog, themeSpec.isDark) {
        if (themeSpec.isDark) catalog.darkThemes else catalog.lightThemes
    }
    LazyColumn(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(max = maxHeight)
            .then(if (applyNavigationBarsPadding) Modifier.navigationBarsPadding() else Modifier)
            .testTag("reading_theme_subscreen"),
        contentPadding = contentPadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        // Sub-screen Back header
        item(key = "theme_sub_header") {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier.size(36.dp),
                ) {
                    Icon(
                        imageVector = if (strings.isRtl) BayaanMushafIcons.ChevronRight else BayaanMushafIcons.ChevronLeft,
                        contentDescription = strings.get("common:actions.back", fallback = "Back"),
                        tint = themeSpec.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
                Spacer(modifier = Modifier.width(6.dp))
                Text(
                    text = strings.get("settings:layout.readingTheme", fallback = "Reading Theme"),
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                    color = themeSpec.text,
                )
            }
        }

        // Miniature Surah An-Nas Preview
        item(key = "theme_preview") {
            ReadingThemePreview(
                content = previewContent,
                rewayah = rewayah,
                script = script,
                themeSpec = themeSpec,
                isTablet = isTablet,
            )
        }

        // Disclosure + Persisted System | Light | Dark Segmented Control (`ReadingThemeContent.tsx:207-210`)
        item(key = "appearance_tabs") {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = strings.get(
                        "settings:readingTheme.disclosure",
                        fallback = "Changing appearance mode applies to the entire app",
                    ),
                    fontSize = 11.5.sp,
                    color = themeSpec.textSecondary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(themeSpec.text.copy(alpha = 0.06f))
                        .padding(3.dp),
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    listOf(
                        AppearanceMode.SYSTEM to strings.get("settings:readingTheme.system", fallback = "System"),
                        AppearanceMode.LIGHT to strings.get("settings:readingTheme.light", fallback = "Light"),
                        AppearanceMode.DARK to strings.get("settings:readingTheme.dark", fallback = "Dark"),
                    ).forEach { (mode, label) ->
                        val selected = appearanceMode == mode
                        Surface(
                            selected = selected,
                            onClick = { onSelectAppearanceMode(mode) },
                            shape = RoundedCornerShape(8.dp),
                            color = if (selected) themeSpec.background else Color.Transparent,
                            shadowElevation = if (selected) 1.dp else 0.dp,
                            modifier = Modifier
                                .weight(1f)
                                .semantics { role = Role.RadioButton }
                                .testTag("appearance_mode_${mode.name.lowercase()}"),
                        ) {
                            Text(
                                text = label,
                                fontSize = 12.5.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (selected) themeSpec.text else themeSpec.textSecondary,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.padding(vertical = 8.dp),
                            )
                        }
                    }
                }
            }
        }

        // 60x72dp portrait theme chips with ScheherazadeNew "ب" 18sp + 8sp label INSIDE chip
        item(key = "theme_chips_grid") {
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                displayedThemes.forEach { spec ->
                    val selected = spec.id == themeSpec.id
                    val chipName = strings.get(spec.nameKey, fallback = spec.name)
                    Column(
                        modifier = Modifier
                            .size(width = 60.dp, height = 72.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(spec.background)
                            .border(
                                width = if (selected) 2.dp else 1.dp,
                                color = if (selected) themeSpec.text else themeSpec.text.copy(alpha = 0.14f),
                                shape = RoundedCornerShape(12.dp),
                            )
                            .selectable(selected = selected, role = Role.RadioButton) { onSelectTheme(spec) }
                            .padding(horizontal = 4.dp, vertical = 6.dp)
                            .testTag("theme_chip_${spec.id}"),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Text(
                            text = "ب",
                            fontFamily = scheherazadeFont,
                            fontSize = 18.sp,
                            color = spec.text,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.clearAndSetSemantics {},
                        )
                        Text(
                            text = chipName,
                            fontSize = 8.sp,
                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                            color = spec.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.Center,
                        )
                    }
                }
            }
        }
    }
}

// ── Reusable Settings Primitives ─────────────────────────────────────────────

@Composable
private fun SettingsSection(
    title: String,
    themeSpec: ReadingThemeSpec,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val textTertiary = remember(themeSpec) { themeSpec.toBayaanColors().textTertiary }
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = title.uppercase(),
            fontSize = 10.5.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
            color = textTertiary,
            modifier = Modifier.padding(start = 4.dp),
        )
        content()
    }
}

@Composable
internal fun SettingsGroupedCard(
    themeSpec: ReadingThemeSpec,
    content: @Composable () -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = themeSpec.sheetCardBackground,
        border = BorderStroke(1.dp, themeSpec.sheetCardBorder),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            content()
        }
    }
}

/**
 * Exact `MushafSettingsContent.tsx:919-931,2104-2109` setting row:
 * uniform `13.5sp Manrope-Medium` (`text @ 85%`) + leading icon (`text @ 70%`) + trailing check (`text @ 70%`).
 */
@Composable
private fun RadioCheckIconRow(
    label: String,
    icon: ImageVector,
    selected: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val iconTint = themeSpec.text.copy(alpha = 0.70f)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.weight(1f),
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(20.dp),
            )
            Text(
                text = label,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.text.copy(alpha = 0.85f),
            )
        }
        if (selected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun RadioCircleRow(
    title: String,
    subtitle: String?,
    selected: Boolean,
    enabled: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val textTertiary = remember(themeSpec) { themeSpec.toBayaanColors().textTertiary }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.45f)
            .selectable(selected = selected, enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Exact 20dp radio circle (1.5dp border, text@20% unselected) with 10dp solid inner dot
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .border(
                    width = 1.5.dp,
                    color = if (selected) themeSpec.text else themeSpec.text.copy(alpha = 0.20f),
                    shape = CircleShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .clip(CircleShape)
                        .background(themeSpec.text),
                )
            }
        }

        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.SemiBold,
                color = when {
                    !enabled -> themeSpec.text.copy(alpha = 0.60f)
                    selected -> themeSpec.text
                    else -> themeSpec.text.copy(alpha = 0.85f)
                },
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Normal,
                    color = textTertiary,
                    modifier = Modifier.padding(top = 1.dp),
                )
            }
        }

        if (selected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = themeSpec.text.copy(alpha = 0.70f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

/**
 * Exact `develop-ref/components/MushafSettingsContent.tsx:395-489` `TajweedToggle`:
 * Single unified `16dp`-radius capsule (`bg = text@4%`, `paddingH = 8dp, paddingV = 4dp`)
 * wrapping the 7-color canonical Tajweed gradient (`50×8dp, r=4dp`) + `6dp` gap + plain
 * `13sp Manrope-SemiBold` `"ON"`/`"OFF"` text (ZERO solid black rectangle badge).
 */
@Composable
private fun TajweedGradientTogglePill(
    enabled: Boolean,
    disabled: Boolean,
    themeSpec: ReadingThemeSpec,
) {
    val strings = LocalBayaanStrings.current
    val active = !disabled && enabled
    val gradientColors = if (active) {
        TAJWEED_BAR_GRADIENT
    } else {
        listOf(
            themeSpec.textSecondary.copy(alpha = 0.20f),
            themeSpec.textSecondary.copy(alpha = 0.10f),
        )
    }
    Row(
        modifier = Modifier
            .alpha(if (disabled) 0.50f else 1f)
            .clip(RoundedCornerShape(16.dp))
            .background(themeSpec.text.copy(alpha = 0.04f))
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .width(50.dp)
                .height(8.dp)
                .clip(RoundedCornerShape(4.dp))
                .background(brush = Brush.horizontalGradient(gradientColors)),
        )
        Box(
            modifier = Modifier.widthIn(min = 30.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = if (active) {
                    strings.get("settings:mushafSettings.on", fallback = "ON")
                } else {
                    strings.get("settings:mushafSettings.off", fallback = "OFF")
                },
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = if (active) themeSpec.text else themeSpec.textSecondary,
            )
        }
    }
}

@Composable
internal fun SettingsSwitchRow(
    title: String,
    subtitle: String?,
    checked: Boolean,
    themeSpec: ReadingThemeSpec,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.text,
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    fontSize = 11.5.sp,
                    color = themeSpec.textSecondary,
                )
            }
        }
        Spacer(modifier = Modifier.width(12.dp))
        Switch(
            checked = checked,
            onCheckedChange = null,
            colors = SwitchDefaults.colors(
                checkedThumbColor = themeSpec.pageBg,
                checkedTrackColor = themeSpec.text,
                uncheckedThumbColor = themeSpec.textSecondary,
                uncheckedTrackColor = themeSpec.text.copy(alpha = 0.12f),
                uncheckedBorderColor = Color.Transparent,
            ),
        )
    }
}

@Composable
private fun CheckOptionRow(
    title: String,
    subtitle: String? = null,
    checked: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Checkbox, onValueChange = { onClick() })
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.text.copy(alpha = 0.85f),
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    fontSize = 11.5.sp,
                    color = themeSpec.textSecondary,
                )
            }
        }
        if (checked) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = themeSpec.text.copy(alpha = 0.70f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun AllahColorSwatchesRow(
    options: List<FfiAllahNameHighlightOption>,
    activeKey: String?,
    themeSpec: ReadingThemeSpec,
    onSelect: (String?) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .selectableGroup()
            .padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        options.forEach { opt ->
            val selected = opt.key.equals(activeKey, ignoreCase = true)
            val label = strings.get("content:allahHighlight.${opt.key.lowercase()}", fallback = opt.label)
            val swatch = Color(if (themeSpec.isDark) opt.darkArgb.toInt() else opt.lightArgb.toInt())
            Box(
                modifier = Modifier
                    .size(30.dp)
                    .clip(CircleShape)
                    .border(
                        width = if (selected) 2.dp else 1.dp,
                        color = if (selected) themeSpec.text else themeSpec.text.copy(alpha = 0.22f),
                        shape = CircleShape,
                    )
                    .selectable(selected = selected, role = Role.RadioButton) { onSelect(opt.key) }
                    .semantics { contentDescription = label }
                    .padding(4.dp),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    modifier = Modifier
                        .size(20.dp)
                        .clip(CircleShape)
                        .background(swatch),
                )
            }
        }
    }
}

private fun rendererTitle(renderer: MushafRenderer, strings: BayaanStrings): String = when (renderer) {
    MushafRenderer.DK_V1 -> strings.get("settings:mushafSettings.fonts.dkV1.label", fallback = "Madani 1405")
    MushafRenderer.DK_V2 -> strings.get("settings:mushafSettings.fonts.dkV2.label", fallback = "Madani 1421")
    MushafRenderer.DK_INDOPAK -> strings.get("settings:mushafSettings.fonts.indopak.label", fallback = "IndoPak")
    MushafRenderer.QCF_V2 -> strings.get("settings:mushafSettings.fonts.qcfV2.label", fallback = "Mushaf 1440")
}

private fun rendererSubtitle(renderer: MushafRenderer, strings: BayaanStrings): String = when (renderer) {
    MushafRenderer.DK_V1 -> strings.get(
        "settings:mushafSettings.fonts.dkV1.description",
        fallback = "Classic King Fahd Complex",
    )
    MushafRenderer.DK_V2 -> strings.get(
        "settings:mushafSettings.fonts.dkV2.description",
        fallback = "Modern King Fahd Complex",
    )
    MushafRenderer.DK_INDOPAK -> strings.get(
        "settings:mushafSettings.fonts.indopak.description",
        fallback = "Subcontinent Nastaliq style",
    )
    MushafRenderer.QCF_V2 -> strings.get(
        "settings:mushafSettings.fonts.qcfV2.description",
        fallback = "The 1441H Madinah print, glyph for glyph",
    )
}
