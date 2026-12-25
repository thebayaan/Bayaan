package com.bayaan.nativeapp.ui.settings

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiRewayahTaxonomyEntry
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.mushaf.rememberMushafFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Exact 7-color canonical Tajweed gradient (`develop-ref/components/MushafSettingsContent.tsx:407-419`
 * & `constants/tajweedColors.ts`).
 */
private val MUSHAF_TAJWEED_GRADIENT = listOf(
    Color(0xFFBF0100),
    Color(0xFFFF3EAE),
    Color(0xFFF47215),
    Color(0xFFC38A07),
    Color(0xFF0CBF71),
    Color(0xFF57CFFF),
    Color(0xFF0088C7),
)

private val REWAYAH_DIFF_WORD_BG = Color(0x4DFF6B35)
private val REWAYAH_DIFF_SILAH_COLOR = Color(0xFF8A4FFF)

private const val DEFAULT_PREVIEW_ARABIC = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
private const val DEFAULT_PREVIEW_TRANSLITERATION = "Bismi Allahi ar-rahmani ar-raheem"
private const val DEFAULT_PREVIEW_TRANSLATION =
    "In the name of Allah, the Entirely Merciful, the Especially Merciful."

/**
 * Production Mushaf Settings subpage matching `develop-ref/components/MushafSettingsContent.tsx` 1:1:
 * - Icon+label radio rows with `BayaanMushafIcons` (`MushafPagePill`, `ListViewPill`,
 *   `HorizontalScrollPill`, `VerticalScrollPill`, `FullscreenPill` before `BookLayoutPill`).
 * - `PAGE DESIGN` strictly gated to Mushaf + Horizontal mode.
 * - Single-line `READING THEME` row (`System` or active theme name, zero Palette icon).
 * - `WORD BY WORD` always shows `English Meanings` & `Transliteration` rows; top `Word by Word`
 *   toggle only in List mode.
 * - List mode renders 3 separate cards with circular `−`/`+` steppers (`1..10`) and live `1:1`
 *   Arabic, Transliteration, and Translation previews (zero Material 3 Slider!).
 * - `DIVINE NAMES` with `Highlight Allah / Rabb` switch + 4 Rust-hydrated `28dp` color swatches +
 *   separate `Thematic Highlighting` card.
 * - `FONT` with 7-color `TajweedGradientTogglePill` capsule + 4 canonical 604p styles with `20dp`
 *   radio circles and Hafs-only gating for IndoPak & Tajweed.
 * - `REWAYAH` with `Show Differences` + `legendV2` expandable legend + collapsed `RewayahAccordion`
 *   backed by Rust `rewayahTaxonomy()`.
 * - Strictly hides the Recitation section on Android Release (`RecitationAvailability`).
 */
@Composable
fun MushafSettingsPage(
    repository: BayaanRepository,
    bridge: RustSettingsBridge,
    onOpenReadingTheme: () -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    hideBackButton: Boolean = false,
    engine: BayaanEngine? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val resolvedEngine = engine ?: bridge.engineOrNull()
        ?: (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val scope = rememberCoroutineScope()
    val settings by bridge.state.collectAsState()
    val prefs by repository.observePreferences().collectAsState()
    val systemDark = isSystemInDarkTheme()

    val isDark = when (settings.appearanceMode) {
        AppearanceMode.SYSTEM -> systemDark
        AppearanceMode.LIGHT -> false
        AppearanceMode.DARK -> true
    }
    val catalog = remember(bridge, repository) {
        val local = bridge.readingThemeCatalog()
        if (!local.isEmpty) local else repository.getReadingThemeCatalog()
    }
    val activeTheme = remember(catalog, settings.readingThemeId, settings.darkReadingThemeId, isDark) {
        catalog.resolve(settings.readingThemeId, settings.darkReadingThemeId, isDark)
    }

    // Rust keeps a set of switches per interface language; the repository serves the current one.
    val readingAids by remember(repository) { repository.observeReadingAids() }.collectAsState()
    var allahOptions by remember { mutableStateOf<List<FfiAllahNameHighlightOption>>(emptyList()) }
    var rewayahTaxonomy by remember { mutableStateOf<List<FfiRewayahTaxonomyEntry>>(emptyList()) }
    var previewArabic by remember { mutableStateOf(DEFAULT_PREVIEW_ARABIC) }
    var previewTransliteration by remember { mutableStateOf(DEFAULT_PREVIEW_TRANSLITERATION) }
    var previewTranslation by remember { mutableStateOf(DEFAULT_PREVIEW_TRANSLATION) }

    val activeRewayah = prefs.rewayah
    val isHafs = activeRewayah == RewayahId.HAFS
    val activeRenderer = MushafRenderer.fromScript(prefs.mushafScript)
    val isListMode = settings.mushafViewMode == BayaanSettingsState.VIEW_MODE_LIST
    val isHorizontalMushaf = !isListMode &&
        settings.mushafScrollDirection == BayaanSettingsState.SCROLL_DIRECTION_HORIZONTAL

    LaunchedEffect(resolvedEngine, activeRewayah, settings.activeTranslations) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        val loaded = withContext(ioDispatcher) {
            val allah = runCatching { eng.allahNameHighlightOptions() }.getOrDefault(emptyList())
            val tax = runCatching { eng.rewayahTaxonomy() }.getOrDefault(emptyList())
            val arabic = runCatching {
                eng.readingThemePreviewContent(activeRewayah.toFfiRewayah()).basmala
                    .takeIf { it.isNotBlank() }
            }.getOrNull()
            val translit = runCatching {
                eng.getVerseTransliteration(FfiVerseKey(surah = 1u, ayah = 1u))
                    .takeIf { it.isNotBlank() }
            }.getOrNull()
            val translationIds = settings.activeTranslations.ifEmpty { listOf("saheeh") }
            val trans = runCatching {
                eng.getVerseTranslations(1u, 1u, translationIds)
                    .firstOrNull()?.text?.takeIf { it.isNotBlank() }
            }.getOrNull()
            MushafLoadedMetadata(allah, tax, arabic, translit, trans)
        }
        if (loaded.allahOptions.isNotEmpty()) allahOptions = loaded.allahOptions
        if (loaded.taxonomy.isNotEmpty()) rewayahTaxonomy = loaded.taxonomy
        loaded.previewArabic?.let { previewArabic = it }
        loaded.previewTransliteration?.let { previewTransliteration = it }
        loaded.previewTranslation?.let { previewTranslation = it }
    }

    fun patchReadingAids(patch: FfiReadingAidsPatch) {
        scope.launch { repository.updateReadingAids(patch) }
    }

    val rewayahShortName = strings.get(
        "content:rewayah.short.${activeRewayah.canonicalSlug}",
        fallback = activeRewayah.shortLabel,
    )
    val rewayahLongName = strings.get(
        "content:rewayah.long.${activeRewayah.canonicalSlug}",
        fallback = activeRewayah.displayName,
    )

    /** Changes the rewayah, then says whether it worked, even if the page was left meanwhile. */
    fun chooseRewayah(requested: RewayahId) {
        val requestedName = strings.get(
            "content:rewayah.short.${requested.canonicalSlug}",
            fallback = requested.shortLabel,
        )
        val nowReading = strings.get("settings:mushafSettings.rewayahNotice.nowReading") + ": " + requestedName
        val failed = strings.format(
            "settings:mushafSettings.fallback.title",
            mapOf("rewayah" to requestedName),
        ) + "\n" + strings.format(
            "settings:mushafSettings.rewayahNotice.stillShowing",
            mapOf("rewayah" to rewayahShortName),
        )
        val appContext = context.applicationContext
        bridge.setMushafScriptAndRewayah(prefs.mushafScript, requested) { succeeded ->
            ContextCompat.getMainExecutor(appContext).execute {
                if (succeeded) {
                    Toast.makeText(appContext, nowReading, Toast.LENGTH_SHORT).show()
                } else {
                    Toast.makeText(appContext, failed, Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    val madani1421Label = strings.get("settings:mushafSettings.fonts.dkV2.label")
    val previewArabicFont = rememberMushafFontFamily(
        script = resolveUnicodePreviewScript(prefs.mushafScript),
        rewayah = activeRewayah,
        pageNumber = 1,
    )
    // Saved, so the page is as tall as before when its scroll position comes back.
    var rewayahExpanded by rememberSaveable { mutableStateOf(false) }
    var diffLegendExpanded by rememberSaveable { mutableStateOf(false) }

    SettingsSubPage(
        title = strings.get("settings:mushafSettings.title"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_mushaf_page"),
    ) {
        Spacer(Modifier.height(16.dp))

        // 1. VIEW TYPE (Icon + label + trailing check)
        MushafSection(title = strings.get("settings:mushafSettings.viewTypeHeader")) {
            MushafRadioCheckIconRow(
                label = strings.get("settings:mushafSettings.viewMushaf"),
                icon = BayaanMushafIcons.MushafPagePill,
                selected = !isListMode,
                onClick = { bridge.update { it.copy(mushafViewMode = BayaanSettingsState.VIEW_MODE_MUSHAF) } },
                modifier = Modifier.testTag("mushaf_view_mode_mushaf"),
            )
            MushafCardDivider()
            MushafRadioCheckIconRow(
                label = strings.get("settings:mushafSettings.viewList"),
                icon = SettingsVectors.ListViewPill,
                selected = isListMode,
                onClick = { bridge.update { it.copy(mushafViewMode = BayaanSettingsState.VIEW_MODE_LIST) } },
                modifier = Modifier.testTag("mushaf_view_mode_list"),
            )
        }

        // 2. SCROLL DIRECTION (Icon + label + trailing check)
        MushafSection(title = strings.get("settings:mushafSettings.scrollDirectionHeader")) {
            MushafRadioCheckIconRow(
                label = strings.get("settings:mushafSettings.horizontal"),
                icon = BayaanMushafIcons.HorizontalScrollPill,
                selected = settings.mushafScrollDirection == BayaanSettingsState.SCROLL_DIRECTION_HORIZONTAL,
                onClick = { bridge.update { it.copy(mushafScrollDirection = BayaanSettingsState.SCROLL_DIRECTION_HORIZONTAL) } },
                modifier = Modifier.testTag("mushaf_scroll_horizontal"),
            )
            MushafCardDivider()
            MushafRadioCheckIconRow(
                label = strings.get("settings:mushafSettings.vertical"),
                icon = BayaanMushafIcons.VerticalScrollPill,
                selected = settings.mushafScrollDirection == BayaanSettingsState.SCROLL_DIRECTION_VERTICAL,
                onClick = { bridge.update { it.copy(mushafScrollDirection = BayaanSettingsState.SCROLL_DIRECTION_VERTICAL) } },
                modifier = Modifier.testTag("mushaf_scroll_vertical"),
            )
        }

        // 3. PAGE DESIGN — strictly gated to Mushaf + Horizontal mode; Fullscreen BEFORE Book
        if (isHorizontalMushaf) {
            MushafSection(
                title = strings.get("settings:mushafSettings.pageDesignHeader"),
                modifier = Modifier.testTag("mushaf_page_design_section"),
            ) {
                MushafRadioCheckIconRow(
                    label = strings.get("settings:mushafSettings.fullscreen"),
                    icon = BayaanMushafIcons.FullscreenPill,
                    selected = settings.mushafPageDesign == BayaanSettingsState.PAGE_DESIGN_FULLSCREEN,
                    onClick = { bridge.update { it.copy(mushafPageDesign = BayaanSettingsState.PAGE_DESIGN_FULLSCREEN) } },
                    modifier = Modifier.testTag("mushaf_page_design_fullscreen"),
                )
                MushafCardDivider()
                MushafRadioCheckIconRow(
                    label = strings.get("settings:mushafSettings.book"),
                    icon = BayaanMushafIcons.BookLayoutPill,
                    selected = settings.mushafPageDesign == BayaanSettingsState.PAGE_DESIGN_BOOK,
                    onClick = { bridge.update { it.copy(mushafPageDesign = BayaanSettingsState.PAGE_DESIGN_BOOK) } },
                    modifier = Modifier.testTag("mushaf_page_design_book"),
                )
            }
        }

        // 4. READING THEME (single-line row showing "System" or active theme name; NO Palette icon)
        MushafSection(title = strings.get("settings:mushafSettings.readingThemeHeader")) {
            val themeLabel = if (settings.appearanceMode == AppearanceMode.SYSTEM) {
                strings.get("settings:mushafSettings.system")
            } else {
                strings.get(activeTheme.nameKey, fallback = activeTheme.name)
            }
            Row(
                modifier = Modifier
                    .testTag("mushaf_open_reading_theme_row")
                    .fillMaxWidth()
                    .clickable(role = Role.Button, onClick = onOpenReadingTheme)
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = themeLabel,
                    style = Bayaan.type.style(13.5f, FontWeight.Medium),
                    color = colors.text(0.85f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Icon(
                    imageVector = SettingsVectors.ChevronRight,
                    contentDescription = null,
                    tint = colors.text(0.20f),
                    modifier = Modifier.size(18.dp),
                )
            }
        }

        // 5. WORD BY WORD (top switch only in List mode; English Meanings & Transliteration always visible)
        MushafSection(title = strings.get("settings:mushafSettings.wordByWordHeader")) {
            if (isListMode) {
                MushafSwitchRow(
                    title = strings.get("settings:mushafSettings.wordByWord"),
                    subtitle = null,
                    checked = settings.wbwEnabled,
                    onCheckedChange = { enabled -> bridge.update { it.copy(wbwEnabled = enabled) } },
                    modifier = Modifier.testTag("mushaf_wbw_inline_toggle"),
                )
                MushafCardDivider()
            }
            MushafCheckRow(
                title = strings.get("settings:mushafSettings.englishMeanings"),
                checked = readingAids.wbwShowTranslation,
                onClick = { patchReadingAids(FfiReadingAidsPatch(wbwShowTranslation = !readingAids.wbwShowTranslation)) },
                modifier = Modifier.testTag("mushaf_wbw_translation_row"),
            )
            MushafCardDivider()
            MushafCheckRow(
                title = strings.get("settings:mushafSettings.transliteration"),
                checked = readingAids.wbwShowTransliteration,
                onClick = { patchReadingAids(FfiReadingAidsPatch(wbwShowTransliteration = !readingAids.wbwShowTransliteration)) },
                modifier = Modifier.testTag("mushaf_wbw_transliteration_row"),
            )
        }

        // 6. FONT SIZES & PREVIEWS — ALWAYS visible on Settings -> Mushaf Settings (`context === undefined` in
        //    `MushafSettingsContent.tsx:1162`: `(context !== 'mushaf' || viewMode === 'list')`), 3 bare cards
        //    with NO duplicate section header and NO divider between stepper row and sample preview.
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .testTag("mushaf_list_font_steppers"),
        ) {
            // Card 1: Arabic Font Size + live right-aligned Quran typeface 1:1 preview
            val arabicLevel = arabicScaleToLevel(settings.fontScale)
            val arabicPreviewSp = mushafActualFontSizeSp(arabicLevel)
            SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
                MushafFontStepperRow(
                    label = strings.get("settings:mushafSettings.arabicFontSize"),
                    level = arabicLevel,
                    onLevelChange = { lvl -> bridge.update { it.copy(fontScale = arabicLevelToScale(lvl)) } },
                    testTagPrefix = "arabic_font",
                )
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = previewArabic,
                        style = TextStyle(
                            fontFamily = previewArabicFont,
                            fontSize = arabicPreviewSp.sp,
                            lineHeight = (arabicPreviewSp * 1.8f).sp,
                            color = colors.text,
                            textAlign = TextAlign.Right,
                            textDirection = TextDirection.Rtl,
                        ),
                        modifier = Modifier
                            .fillMaxWidth()
                            .alpha(0.80f)
                            .padding(start = 22.dp, end = 22.dp, top = 15.dp, bottom = 10.dp)
                            .testTag("arabic_font_preview"),
                    )
                }
            }

            // Card 2: Transliteration toggle + conditional stepper & preview
            SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
                MushafSwitchRow(
                    title = strings.get("settings:mushafSettings.transliteration"),
                    subtitle = null,
                    checked = readingAids.showTransliteration,
                    onCheckedChange = { v -> patchReadingAids(FfiReadingAidsPatch(showTransliteration = v)) },
                    modifier = Modifier.testTag("mushaf_list_transliteration_toggle"),
                )
                if (readingAids.showTransliteration) {
                    MushafCardDivider()
                    val lvl = translationScaleToLevel(settings.transliterationFontScale)
                    val previewSp = mushafActualFontSizeSp(lvl)
                    MushafFontStepperRow(
                        label = strings.get("settings:mushafSettings.fontSize"),
                        accessibilityLabel = strings.get("settings:mushafSettings.transliteration") + ", " +
                            strings.get("settings:mushafSettings.fontSize"),
                        level = lvl,
                        onLevelChange = { next -> bridge.update { it.copy(transliterationFontScale = translationLevelToScale(next)) } },
                        testTagPrefix = "translit_font",
                    )
                    Text(
                        text = previewTransliteration,
                        style = Bayaan.type.style(
                            size = previewSp,
                            weight = FontWeight.Normal,
                            lineHeight = previewSp * 1.45f,
                        ),
                        color = colors.textSecondary,
                        modifier = Modifier
                            .fillMaxWidth()
                            .alpha(0.80f)
                            .padding(start = 22.dp, end = 22.dp, top = 15.dp, bottom = 10.dp),
                    )
                }
            }

            // Card 3: Translation toggle + helper + conditional stepper & preview
            SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
                MushafSwitchRow(
                    title = strings.get("settings:mushafSettings.translation"),
                    subtitle = strings.get("settings:mushafSettings.translationSource"),
                    checked = readingAids.showTranslation,
                    onCheckedChange = { v -> patchReadingAids(FfiReadingAidsPatch(showTranslation = v)) },
                    modifier = Modifier.testTag("mushaf_list_translation_toggle"),
                )
                if (readingAids.showTranslation) {
                    MushafCardDivider()
                    val lvl = translationScaleToLevel(settings.translationFontScale)
                    val previewSp = mushafActualFontSizeSp(lvl)
                    MushafFontStepperRow(
                        label = strings.get("settings:mushafSettings.fontSize"),
                        accessibilityLabel = strings.get("settings:mushafSettings.translation") + ", " +
                            strings.get("settings:mushafSettings.fontSize"),
                        level = lvl,
                        onLevelChange = { next -> bridge.update { it.copy(translationFontScale = translationLevelToScale(next)) } },
                        testTagPrefix = "translation_font",
                    )
                    Text(
                        text = previewTranslation,
                        style = Bayaan.type.style(
                            size = previewSp,
                            weight = FontWeight.Normal,
                            lineHeight = previewSp * 1.45f,
                        ),
                        color = colors.text(0.85f),
                        modifier = Modifier
                            .fillMaxWidth()
                            .alpha(0.80f)
                            .padding(start = 22.dp, end = 22.dp, top = 15.dp, bottom = 10.dp),
                    )
                }
            }
        }

        // 7. TEXT THICKNESS (20dp leading radio circles + trailing check)
        MushafSection(title = strings.get("settings:mushafSettings.textThicknessHeader")) {
            val weights = listOf(
                Triple(BayaanSettingsState.TEXT_WEIGHT_NORMAL, "settings:mushafSettings.weights.normal.label", "settings:mushafSettings.weights.normal.description"),
                Triple(BayaanSettingsState.TEXT_WEIGHT_MEDIUM, "settings:mushafSettings.weights.medium.label", "settings:mushafSettings.weights.medium.description"),
                Triple(BayaanSettingsState.TEXT_WEIGHT_BOLD, "settings:mushafSettings.weights.bold.label", "settings:mushafSettings.weights.bold.description"),
            )
            weights.forEachIndexed { idx, (id, labelKey, descKey) ->
                MushafRadioCircleRow(
                    title = strings.get(labelKey),
                    subtitle = strings.get(descKey),
                    selected = settings.mushafTextWeight == id,
                    enabled = true,
                    onClick = { bridge.update { it.copy(mushafTextWeight = id) } },
                )
                if (idx < weights.lastIndex) MushafCardDivider()
            }
        }

        // 8. DIVINE NAMES (Card 1: Highlight Allah / Rabb + 4 circular swatches; Card 2: Thematic Highlighting)
        MushafSectionHeader(title = strings.get("settings:mushafSettings.divineNamesHeader"))
        SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
            val allahEnabled = settings.allahHighlight != AllahHighlight.OFF
            MushafSwitchRow(
                title = strings.get("settings:mushafSettings.highlightAllah"),
                subtitle = strings.get("settings:mushafSettings.highlightAllahHelper"),
                checked = allahEnabled,
                onCheckedChange = { enabled ->
                    bridge.update { cur ->
                        cur.copy(allahHighlight = if (enabled) cur.lastAllahHighlight else AllahHighlight.OFF)
                    }
                },
                modifier = Modifier.testTag("mushaf_allah_highlight_toggle"),
            )
            if (allahEnabled) {
                MushafCardDivider()
                MushafAllahSwatchesRow(
                    rustOptions = allahOptions,
                    active = settings.allahHighlight,
                    isDark = colors.isDark,
                    onSelect = { chosen ->
                        bridge.update { it.copy(allahHighlight = chosen, lastAllahHighlight = chosen) }
                    },
                )
            }
        }
        SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
            MushafSwitchRow(
                title = strings.get("settings:mushafSettings.thematicHighlighting"),
                subtitle = strings.get("settings:mushafSettings.thematicHelper"),
                checked = settings.showThemes,
                onCheckedChange = { enabled -> bridge.update { it.copy(showThemes = enabled) } },
                modifier = Modifier.testTag("mushaf_thematic_toggle"),
            )
        }

        // 9. FONT (Card 1: 7-color Tajweed capsule; Card 2: 4 canonical 604p styles with 20dp radio circles)
        MushafSectionHeader(title = strings.get("settings:mushafSettings.fontHeader"))
        SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .alpha(if (isHafs) 1f else 0.50f)
                    .toggleable(
                        value = settings.tajweed && isHafs,
                        enabled = isHafs,
                        role = Role.Switch,
                        onValueChange = { bridge.update { it.copy(tajweed = !it.tajweed) } },
                    )
                    .padding(horizontal = 14.dp, vertical = 12.dp)
                    .testTag("mushaf_tajweed_toggle"),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = strings.get("settings:mushafSettings.tajweedColoring"),
                        style = Bayaan.type.style(13.5f, FontWeight.Medium),
                        color = colors.text(0.85f),
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = if (isHafs) {
                            strings.get("settings:mushafSettings.tajweedDescription")
                        } else {
                            strings.format(
                                "settings:mushafSettings.hafsOnlyTajweed",
                                mapOf("rewayah" to rewayahShortName),
                            )
                        },
                        style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                        color = colors.textTertiary,
                    )
                }
                Spacer(Modifier.width(12.dp))
                MushafTajweedCapsule(
                    enabled = settings.tajweed && isHafs,
                    disabled = !isHafs,
                )
            }
        }

        SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
            val renderers = listOf(
                Triple(MushafRenderer.DK_V1, "settings:mushafSettings.fonts.dkV1.label", "settings:mushafSettings.fonts.dkV1.description"),
                Triple(MushafRenderer.DK_V2, "settings:mushafSettings.fonts.dkV2.label", "settings:mushafSettings.fonts.dkV2.description"),
                Triple(MushafRenderer.DK_INDOPAK, "settings:mushafSettings.fonts.indopak.label", "settings:mushafSettings.fonts.indopak.description"),
                Triple(MushafRenderer.QCF_V2, "settings:mushafSettings.fonts.qcfV2.label", "settings:mushafSettings.fonts.qcfV2.description"),
            )
            renderers.forEachIndexed { idx, (renderer, labelKey, descKey) ->
                val enabled = !renderer.isHafsOnly || isHafs
                val selected = activeRenderer == renderer
                val subtitleText = if (!enabled) {
                    strings.format(
                        "settings:mushafSettings.hafsOnlyFont",
                        mapOf("rewayah" to rewayahShortName),
                    )
                } else {
                    strings.get(descKey)
                }
                MushafRadioCircleRow(
                    title = strings.get(labelKey),
                    subtitle = subtitleText,
                    selected = selected,
                    enabled = enabled,
                    onClick = { bridge.setMushafScriptAndRewayah(renderer.toMushafScript(), activeRewayah) },
                    modifier = Modifier.testTag("mushaf_font_${renderer.id}"),
                )
                if (idx < renderers.lastIndex) MushafCardDivider()
            }
        }

        // 10. REWAYAH (Diff card + legendV2 when non-Hafs, font helper notes, collapsed RewayahAccordion)
        MushafSectionHeader(title = strings.get("settings:mushafSettings.rewayahHeader"))
        if (!isHafs) {
            SettingsGroupedCard(
                modifier = Modifier
                    .padding(bottom = 16.dp)
                    .testTag("mushaf_rewayah_diff_card"),
            ) {
                MushafSwitchRow(
                    title = strings.get("settings:mushafSettings.showDifferences"),
                    // Every bundled non-Hafs diff file marks silah as well as word variants.
                    subtitle = strings.get("settings:mushafSettings.legendV2.summary.wordsAndSilah"),
                    checked = settings.rewayahHighlights,
                    onCheckedChange = { enabled -> bridge.update { it.copy(rewayahHighlights = enabled) } },
                )
                MushafCardDivider()
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { diffLegendExpanded = !diffLegendExpanded }
                        .padding(horizontal = 14.dp, vertical = 10.dp)
                        .testTag("mushaf_rewayah_legend_toggle"),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Icon(
                        imageVector = SettingsVectors.InfoRounded,
                        contentDescription = null,
                        tint = colors.text(0.70f),
                        modifier = Modifier.size(16.dp),
                    )
                    Text(
                        text = strings.get("settings:mushafSettings.colorLegend"),
                        style = Bayaan.type.style(13.5f, FontWeight.Medium),
                        color = colors.text(0.85f),
                        modifier = Modifier.weight(1f),
                    )
                    Icon(
                        imageVector = if (diffLegendExpanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
                        contentDescription = null,
                        tint = colors.text(0.40f),
                        modifier = Modifier.size(18.dp),
                    )
                }
                if (diffLegendExpanded) {
                    MushafCardDivider()
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(width = 18.dp, height = 12.dp)
                                    .clip(RoundedCornerShape(3.dp))
                                    .background(REWAYAH_DIFF_WORD_BG),
                            )
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = strings.get("settings:mushafSettings.legendV2.labels.wordVariant"),
                                    style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                                    color = colors.text(0.85f),
                                )
                                Text(
                                    text = strings.get("settings:mushafSettings.legendV2.descriptions.wordVariant"),
                                    style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                                    color = colors.textTertiary,
                                )
                            }
                        }
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            ColorDot(color = REWAYAH_DIFF_SILAH_COLOR, size = 10.dp)
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = strings.get("settings:mushafSettings.legendV2.labels.silah"),
                                    style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                                    color = colors.text(0.85f),
                                )
                                Text(
                                    text = strings.get("settings:mushafSettings.legendV2.descriptions.silahDifference"),
                                    style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                                    color = colors.textTertiary,
                                )
                            }
                        }
                    }
                }
            }
        }

        if (activeRenderer == MushafRenderer.DK_INDOPAK) {
            Text(
                text = strings.format(
                    "settings:mushafSettings.indopakHafsOnly",
                    mapOf("font" to madani1421Label),
                ),
                style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                color = colors.textTertiary,
                modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 10.dp),
            )
        } else if (activeRenderer == MushafRenderer.QCF_V2) {
            Text(
                text = strings.format(
                    "settings:mushafSettings.qcfOtherRewayat",
                    mapOf("font" to madani1421Label),
                ),
                style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                color = colors.textTertiary,
                modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 10.dp),
            )
        }

        SettingsGroupedCard(modifier = Modifier.padding(bottom = 16.dp)) {
            val a11yLabel = if (rewayahExpanded) {
                strings.format("settings:mushafSettings.rewayahCollapseLabel", mapOf("name" to rewayahLongName))
            } else {
                strings.format("settings:mushafSettings.rewayahExpandLabel", mapOf("name" to rewayahLongName))
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { rewayahExpanded = !rewayahExpanded }
                    .padding(horizontal = 14.dp, vertical = 13.dp)
                    .semantics { contentDescription = a11yLabel }
                    .testTag("mushaf_rewayah_accordion"),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = strings.get(
                            "settings:mushafSettings.currentlyReading",
                            fallback = strings.get("settings:mushafSettings.nowReading"),
                        ).uppercase(),
                        style = Bayaan.type.style(10f, FontWeight.SemiBold, letterSpacing = 0.6.sp),
                        color = colors.textTertiary,
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = rewayahLongName,
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = colors.text,
                    )
                }
                Icon(
                    imageVector = if (rewayahExpanded) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(18.dp),
                )
            }

            if (rewayahExpanded) {
                RewayahId.entries.forEach { rewayah ->
                    MushafCardDivider()
                    val selected = rewayah == activeRewayah
                    val name = strings.get(
                        "content:rewayah.long.${rewayah.canonicalSlug}",
                        fallback = rewayah.displayName,
                    )
                    val desc = strings.get(
                        "content:rewayah.description.${rewayah.canonicalSlug}",
                        fallback = rewayah.arabicName,
                    )
                    MushafRadioCircleRow(
                        title = name,
                        subtitle = desc,
                        selected = selected,
                        enabled = true,
                        onClick = {
                            if (!selected) chooseRewayah(rewayah)
                            rewayahExpanded = false
                        },
                        modifier = Modifier.testTag("mushaf_rewayah_${rewayah.canonicalSlug}"),
                    )
                }

                // Unavailable taxonomy entries from Rust grouped under canonical `previewUnavailableHeader`
                val unavailable = remember(rewayahTaxonomy) {
                    val bundledSlugs = RewayahId.entries.map { it.canonicalSlug }.toSet()
                    rewayahTaxonomy.filter { !it.hasTextData && it.slug !in bundledSlugs }
                }
                if (unavailable.isNotEmpty()) {
                    MushafCardDivider()
                    Text(
                        text = strings.get("settings:mushafSettings.previewUnavailableHeader").uppercase(),
                        style = Bayaan.type.style(
                            size = 10f,
                            weight = FontWeight.SemiBold,
                            letterSpacing = 0.8.sp,
                        ),
                        color = colors.textTertiary,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 14.dp, end = 14.dp, top = 12.dp, bottom = 6.dp)
                            .testTag("mushaf_rewayah_unavailable_header"),
                    )
                    unavailable.forEachIndexed { idx, entry ->
                        if (idx > 0) MushafCardDivider()
                        val name = strings.get(
                            "content:rewayah.long.${entry.slug}",
                            fallback = if (strings.isRtl) entry.longNameArabic else entry.longNameEn,
                        )
                        val description = strings.get("content:rewayah.description.${entry.slug}", fallback = "")
                        val unavailableA11y = strings.format(
                            "settings:mushafSettings.previewUnavailableLabel",
                            mapOf("name" to name),
                        )
                        MushafRadioCircleRow(
                            title = name,
                            subtitle = description.takeIf { it.isNotBlank() },
                            selected = false,
                            enabled = false,
                            onClick = {},
                            modifier = Modifier.semantics { contentDescription = unavailableA11y },
                        )
                    }
                }
            }
        }

        // 11. Recitation Section — strictly hidden on Android production builds (RECITATION_AVAILABLE = false)
        if (RecitationAvailability.isMushafRecitationSettingsVisible(isPlayerContext = false)) {
            MushafSection(
                title = strings.get("settings:mushafSettings.recitationHeader"),
                modifier = Modifier.testTag("mushaf_recitation_section"),
            ) {
                SettingsRow(
                    title = strings.get("settings:mushafSettings.recitation.checkLabel"),
                    subtitle = strings.get("settings:mushafSettings.recitation.checkHelper"),
                )
            }
        }
    }
}

@Composable
private fun MushafSectionHeader(title: String) {
    SettingsSectionHeader(
        title = title,
        useTertiaryColor = true,
        topPadding = 0.dp,
        bottomPadding = 4.dp,
        horizontalPadding = 20.dp,
    )
}

@Composable
private fun MushafSection(
    title: String,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(bottom = 16.dp),
    ) {
        MushafSectionHeader(title)
        SettingsGroupedCard(content = content)
    }
}

@Composable
private fun MushafCardDivider() {
    GroupedDivider(
        insetStart = 14.dp,
        insetEnd = 14.dp,
        thickness = 0.5.dp,
        color = SettingsTokens.dividerColor(),
    )
}

private data class MushafLoadedMetadata(
    val allahOptions: List<FfiAllahNameHighlightOption>,
    val taxonomy: List<FfiRewayahTaxonomyEntry>,
    val previewArabic: String?,
    val previewTransliteration: String?,
    val previewTranslation: String?,
)

/**
 * Exact `origin/develop` (`store/mushafSettingsStore.ts:23-38`) display level (`1..10`) to actual
 * preview point size (`10 + (level - 1) * 4`: default Arabic level `5` = `26sp`, default
 * Translation/Transliteration level `3` = `18sp`).
 */
internal fun mushafActualFontSizeSp(level: Int): Float =
    10f + (level.coerceIn(1, 10) - 1) * 4f

/**
 * Exact inverse of Rust `mushaf_display_level_to_arabic_scale`
 * (`crates/bayaan-ffi/src/engine_helpers.rs:1169-1177`): default `1.0f` -> level `5`.
 */
internal fun arabicScaleToLevel(scale: Float): Int {
    val clamped = scale.coerceIn(0.75f, 1.80f)
    return if (clamped <= 1.0f) {
        ((((clamped - 0.75f) / 0.25f) * 4f).roundToInt() + 1).coerceIn(1, 5)
    } else {
        ((((clamped - 1.0f) / 0.80f) * 5f).roundToInt() + 5).coerceIn(5, 10)
    }
}

/**
 * Exact forward parity with Rust `mushaf_display_level_to_arabic_scale`:
 * `1..5 -> 0.75..1.00`, `5..10 -> 1.00..1.80` (level `5` -> `1.00f`).
 */
internal fun arabicLevelToScale(level: Int): Float {
    val clamped = level.coerceIn(1, 10)
    return if (clamped <= 5) {
        0.75f + ((clamped - 1) / 4f) * 0.25f
    } else {
        1.0f + ((clamped - 5) / 5f) * 0.80f
    }
}

/**
 * Exact inverse of Rust `translation_font_scale = pt / 18.0` (`engine_helpers.rs:1339`),
 * where `pt = 10 + (level - 1) * 4`: default `1.0f` (`18pt`) -> level `3`.
 */
internal fun translationScaleToLevel(scale: Float): Int {
    val clamped = scale.coerceIn(0.55f, 2.60f)
    return ((((clamped * 18f) - 10f) / 4f).roundToInt() + 1).coerceIn(1, 10)
}

/**
 * Exact forward converter for Translation & Transliteration display levels (`1..10`) to
 * Rust `translation_font_scale` (`(10 + (level - 1) * 4) / 18.0`; level `3` -> `1.0f`).
 */
internal fun translationLevelToScale(level: Int): Float =
    mushafActualFontSizeSp(level) / 18f

private fun RewayahId.toFfiRewayah(): FfiRewayahId = when (this) {
    RewayahId.HAFS -> FfiRewayahId.HAFS
    RewayahId.WARSH -> FfiRewayahId.WARSH
    RewayahId.QALUN -> FfiRewayahId.QALUN
    RewayahId.DURI -> FfiRewayahId.DURI
    RewayahId.SUSI -> FfiRewayahId.SUSI
    RewayahId.SHUBAH -> FfiRewayahId.SHUBAH
    RewayahId.QUNBUL -> FfiRewayahId.QUNBUL
    RewayahId.BAZZI -> FfiRewayahId.BAZZI
}

@Composable
private fun MushafRadioCheckIconRow(
    label: String,
    icon: ImageVector,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val iconTint = colors.text(0.70f)
    Row(
        modifier = modifier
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
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = colors.text(0.85f),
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
private fun MushafCheckRow(
    title: String,
    checked: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Checkbox, onValueChange = { onClick() })
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(13.5f, FontWeight.Medium),
            color = colors.text(0.85f),
            modifier = Modifier.weight(1f),
        )
        if (checked) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = colors.text(0.70f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun MushafSwitchRow(
    title: String,
    subtitle: String?,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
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
                style = Bayaan.type.style(13.5f, FontWeight.Medium),
                color = colors.text(0.85f),
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal, lineHeight = 16f),
                    color = colors.textTertiary,
                )
            }
        }
        Spacer(Modifier.width(12.dp))
        BayaanSwitch(
            checked = checked,
            onCheckedChange = null,
            scale = 0.8f,
        )
    }
}

@Composable
private fun MushafRadioCircleRow(
    title: String,
    subtitle: String?,
    selected: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.45f)
            .selectable(selected = selected, enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .border(
                    width = 1.5.dp,
                    color = if (selected) colors.text else colors.text(0.20f),
                    shape = CircleShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .clip(CircleShape)
                        .background(colors.text),
                )
            }
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(13.5f, FontWeight.SemiBold),
                color = when {
                    !enabled -> colors.text(0.60f)
                    selected -> colors.text
                    else -> colors.text(0.85f)
                },
            )
            if (!subtitle.isNullOrBlank()) {
                Spacer(Modifier.height(1.dp))
                Text(
                    text = subtitle,
                    style = Bayaan.type.style(11f, FontWeight.Normal, lineHeight = 15f),
                    color = colors.textTertiary,
                )
            }
        }
        if (selected) {
            Icon(
                imageVector = BayaanMushafIcons.Check,
                contentDescription = null,
                tint = colors.text(0.70f),
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun MushafFontStepperRow(
    label: String,
    level: Int,
    onLevelChange: (Int) -> Unit,
    testTagPrefix: String,
    accessibilityLabel: String = label,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val canDecrease = level > 1
    val canIncrease = level < 10

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(13.5f, FontWeight.Medium),
            color = colors.text(0.85f),
            modifier = Modifier.weight(1f),
        )
        // One adjustable control for TalkBack, as in RN, instead of two unlabelled buttons.
        Row(
            modifier = Modifier
                .testTag("${testTagPrefix}_adjuster")
                .semantics(mergeDescendants = true) {
                    contentDescription = accessibilityLabel
                    stateDescription = strings.formatNumber(level)
                    progressBarRangeInfo = ProgressBarRangeInfo(level.toFloat(), 1f..10f, 8)
                    setProgress { target ->
                        val next = target.roundToInt().coerceIn(1, 10)
                        if (next != level) onLevelChange(next)
                        true
                    }
                },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .alpha(if (canDecrease) 1f else 0.40f)
                    .clip(CircleShape)
                    .background(colors.text(0.04f))
                    .border(width = 1.dp, color = colors.text(0.06f), shape = CircleShape)
                    .clickable(enabled = canDecrease, role = Role.Button) { onLevelChange(level - 1) }
                    .testTag("${testTagPrefix}_minus")
                    .semantics { hideFromAccessibility() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = SettingsVectors.Minus,
                    contentDescription = null,
                    tint = if (canDecrease) colors.text else colors.textSecondary(0.30f),
                    modifier = Modifier.size(16.dp),
                )
            }
            Text(
                text = strings.formatNumber(level),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.text,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .widthIn(min = 24.dp)
                    .testTag("${testTagPrefix}_level")
                    // Its own node, so the adjuster does not read the number a second time.
                    .semantics(mergeDescendants = true) { hideFromAccessibility() },
            )
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .alpha(if (canIncrease) 1f else 0.40f)
                    .clip(CircleShape)
                    .background(colors.text(0.04f))
                    .border(width = 1.dp, color = colors.text(0.06f), shape = CircleShape)
                    .clickable(enabled = canIncrease, role = Role.Button) { onLevelChange(level + 1) }
                    .testTag("${testTagPrefix}_plus")
                    .semantics { hideFromAccessibility() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = SettingsVectors.Plus,
                    contentDescription = null,
                    tint = if (canIncrease) colors.text else colors.textSecondary(0.30f),
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

@Composable
private fun MushafAllahSwatchesRow(
    rustOptions: List<FfiAllahNameHighlightOption>,
    active: AllahHighlight,
    isDark: Boolean,
    onSelect: (AllahHighlight) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val swatches = listOf(
        AllahHighlight.GOLD,
        AllahHighlight.EMERALD,
        AllahHighlight.BLUE,
        AllahHighlight.ROSE,
    )
    val rustByKey = remember(rustOptions) { rustOptions.associateBy { it.key.lowercase() } }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        swatches.forEach { option ->
            val selected = option == active
            val rustOpt = rustByKey[option.name.lowercase()]
            val name = strings.get("content:allahHighlight.${option.name.lowercase()}", fallback = option.label)
            val swatchColor = if (rustOpt != null) {
                Color(if (isDark) rustOpt.darkArgb.toInt() else rustOpt.lightArgb.toInt())
            } else {
                Color(option.hex ?: 0xFFA86A00)
            }
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .scale(if (selected) 1.04f else 1f)
                    .clip(CircleShape)
                    .background(swatchColor)
                    .border(
                        width = if (selected) 2.dp else 1.dp,
                        color = if (selected) colors.text else colors.text(0.18f),
                        shape = CircleShape,
                    )
                    .selectable(selected = selected, role = Role.RadioButton) { onSelect(option) }
                    .semantics { contentDescription = name }
                    .testTag("allah_swatch_${option.name.lowercase()}"),
                contentAlignment = Alignment.Center,
            ) {
                if (selected) {
                    Icon(
                        imageVector = BayaanMushafIcons.Check,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(15.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun MushafTajweedCapsule(
    enabled: Boolean,
    disabled: Boolean,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val active = !disabled && enabled
    val gradientColors = if (active) {
        MUSHAF_TAJWEED_GRADIENT
    } else {
        listOf(colors.textSecondary(0.20f), colors.textSecondary(0.10f))
    }

    Row(
        modifier = Modifier
            .alpha(if (disabled) 0.50f else 1f)
            .clip(RoundedCornerShape(16.dp))
            .background(colors.text(0.04f))
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .width(50.dp)
                .height(8.dp)
                .clip(RoundedCornerShape(4.dp))
                .background(Brush.horizontalGradient(gradientColors)),
        )
        Box(
            modifier = Modifier.widthIn(min = 28.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = if (active) {
                    strings.get("settings:mushafSettings.on", fallback = "ON")
                } else {
                    strings.get("settings:mushafSettings.off", fallback = "OFF")
                },
                style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                color = if (active) colors.text else colors.textSecondary,
            )
        }
    }
}
