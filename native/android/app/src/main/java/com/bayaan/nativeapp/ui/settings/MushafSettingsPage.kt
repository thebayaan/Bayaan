package com.bayaan.nativeapp.ui.settings

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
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
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.QuranText
import com.bayaan.nativeapp.ui.mushaf.rememberMushafFontFamily
import com.bayaan.nativeapp.ui.mushaf.translationWithFootnotes
import com.bayaan.nativeapp.ui.study.RustTajweedFormatter
import com.bayaan.nativeapp.ui.study.installedTranslationIds
import com.bayaan.nativeapp.ui.study.shownTranslationId
import com.bayaan.nativeapp.ui.study.translationSourceLine
import com.bayaan.nativeapp.ui.study.withAllahNames
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.verticalDp
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val REWAYAH_DIFF_WORD_BG = Color(0x4DFF6B35)
private val REWAYAH_DIFF_SILAH_COLOR = Color(0xFF8A4FFF)

private const val DEFAULT_PREVIEW_ARABIC = "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"
private const val DEFAULT_PREVIEW_TRANSLITERATION = "Bismi Allahi ar-rahmani ar-raheem"
private const val DEFAULT_PREVIEW_TRANSLATION =
    "In the Name of Allah\u2014the Most Compassionate, Most Merciful."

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
    val translationEditions by produceState(emptyList<TranslationEdition>(), repository, prefs.activeTranslationIds) {
        value = repository.getAvailableTranslations()
    }
    val installedTranslationIds by produceState(emptySet<String>(), resolvedEngine, prefs.activeTranslationIds) {
        value = withContext(ioDispatcher) { resolvedEngine.installedTranslationIds() }
    }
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
    var previewTranslation by remember { mutableStateOf<FfiVerseTranslation?>(null) }

    val activeRewayah = prefs.rewayah
    val isHafs = activeRewayah == RewayahId.HAFS
    val activeRenderer = MushafRenderer.fromScript(prefs.mushafScript)
    val isListMode = settings.mushafViewMode == BayaanSettingsState.VIEW_MODE_LIST
    val isHorizontalMushaf = !isListMode &&
        settings.mushafScrollDirection == BayaanSettingsState.SCROLL_DIRECTION_HORIZONTAL

    LaunchedEffect(resolvedEngine, activeRewayah) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        val loaded = withContext(ioDispatcher) {
            val allah = runCatching { eng.allahNameHighlightOptions() }.getOrDefault(emptyList())
            val tax = runCatching { eng.rewayahTaxonomy() }.getOrDefault(emptyList())
            val arabic = runCatching {
                eng.readingThemePreviewContent(activeRewayah.toFfiRewayah()).basmala
                    .takeIf { it.isNotBlank() }
                    // The sample is the first verse; the mushaf's fonts draw its number as the verse's end sign.
                    ?.let { if (activeRewayah.countsFatihahBasmala) "$it \u06DD\u0661" else it }
            }.getOrNull()
            val translit = runCatching {
                eng.getVerseTransliteration(FfiVerseKey(surah = 1u, ayah = 1u))
                    .takeIf { it.isNotBlank() }
            }.getOrNull()
            MushafLoadedMetadata(allah, tax, arabic, translit)
        }
        if (loaded.allahOptions.isNotEmpty()) allahOptions = loaded.allahOptions
        if (loaded.taxonomy.isNotEmpty()) rewayahTaxonomy = loaded.taxonomy
        loaded.previewArabic?.let { previewArabic = it }
        loaded.previewTransliteration?.let { previewTransliteration = it }
    }

    // The sample under the translation switch is in the edition the line above it names.
    val shownTranslation = shownTranslationId(
        prefs.activeTranslationIds.ifEmpty { listOf(prefs.translationEditionId) },
        installedTranslationIds,
    )
    LaunchedEffect(resolvedEngine, shownTranslation) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        previewTranslation = withContext(ioDispatcher) {
            listOf(shownTranslation, DEFAULT_TRANSLATION_ID).distinct().firstNotNullOfOrNull { edition ->
                runCatching {
                    eng.getVerseTranslations(1u, 1u, listOf(edition)).firstOrNull()?.takeIf { it.text.isNotBlank() }
                }.getOrNull()
            }
        }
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
                    .padding(horizontal = 14.dp, vertical = verticalDp(12f)),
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
            // The sample shows the text as the verse list draws it (`SkiaVersePreview.tsx`).
            val showPreviewTajweed = settings.tajweed && isHafs
            val highlightColor = allahHighlightColor(settings.allahHighlight, allahOptions, colors.isDark)
            val preview = remember(
                previewArabic,
                showPreviewTajweed,
                highlightColor,
                colors.text,
                colors.isDark,
                repository,
            ) {
                val verse = RustTajweedFormatter.formatText(
                    text = previewArabic,
                    defaultColor = colors.text,
                    isDarkMode = colors.isDark,
                    tajweedEnabled = showPreviewTajweed,
                    rewayah = activeRewayah,
                )
                withAllahNames(verse, highlightColor) { text ->
                    runCatching { repository.findTextAllahNameSpans(text) }
                        .getOrDefault(emptyList())
                        .map { it.startChar.toInt() until it.endChar.toInt() }
                }
            }
            SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
                MushafFontStepperRow(
                    label = strings.get("settings:mushafSettings.arabicFontSize"),
                    level = arabicLevel,
                    onLevelChange = { lvl -> bridge.update { it.copy(fontScale = arabicLevelToScale(lvl)) } },
                    testTagPrefix = "arabic_font",
                )
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    QuranText(
                        text = preview,
                        color = colors.text,
                        fontSizeSp = arabicPreviewSp.toFloat(),
                        textWeight = MushafTextWeight.fromId(settings.mushafTextWeight),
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
                            .padding(start = 22.dp, end = 22.dp, top = verticalDp(15f), bottom = verticalDp(10f))
                            .testTag("arabic_font_preview"),
                    )
                }
            }

            // Card 2: Transliteration toggle + conditional stepper & preview
            SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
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
                            .padding(start = 22.dp, end = 22.dp, top = verticalDp(15f), bottom = verticalDp(10f)),
                    )
                }
            }

            // Card 3: Translation toggle + helper + conditional stepper & preview
            SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
                MushafSwitchRow(
                    title = strings.get("settings:mushafSettings.translation"),
                    subtitle = translationSourceLine(strings, shownTranslation, translationEditions),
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
                    val sample = remember(previewTranslation, previewSp) {
                        val shown = previewTranslation ?: return@remember AnnotatedString(DEFAULT_PREVIEW_TRANSLATION)
                        translationWithFootnotes(shown.rawText, shown.text, shown.footnotes, previewSp.toFloat())
                    }
                    Text(
                        text = sample,
                        style = Bayaan.type.style(
                            size = previewSp,
                            weight = FontWeight.Normal,
                            lineHeight = previewSp * 1.45f,
                        ),
                        color = colors.text(0.85f),
                        modifier = Modifier
                            .fillMaxWidth()
                            .alpha(0.80f)
                            .padding(start = 22.dp, end = 22.dp, top = verticalDp(15f), bottom = verticalDp(10f)),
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
        SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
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
        SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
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
        SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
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
                    .padding(horizontal = 14.dp, vertical = verticalDp(12f))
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

        SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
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

        SettingsGroupedCard(modifier = Modifier.padding(bottom = verticalDp(16f))) {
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

private data class MushafLoadedMetadata(
    val allahOptions: List<FfiAllahNameHighlightOption>,
    val taxonomy: List<FfiRewayahTaxonomyEntry>,
    val previewArabic: String?,
    val previewTransliteration: String?,
)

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
