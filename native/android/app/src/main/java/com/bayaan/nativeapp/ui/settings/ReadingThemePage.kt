package com.bayaan.nativeapp.ui.settings

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface as AndroidTypeface
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiReadingThemePreviewContent
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.core.models.ReadingThemeMode
import com.bayaan.core.models.RevelationPlace
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.mushaf.drawSurahHeaderBanner
import com.bayaan.nativeapp.ui.mushaf.rememberMushafFontFamily
import com.bayaan.nativeapp.ui.mushaf.rememberScheherazadeFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Maps the active [MushafScript] to a Unicode-capable Mushaf typeface script matching
 * `develop-ref/components/ReadingThemeContent.tsx:174-179`.
 * PUA-encoded QCF fonts (`QCF_V2`, `QCF_V1`) cannot render standard Unicode Arabic verses and
 * MUST map to [MushafScript.MADANI_1421] (`DigitalKhattFont.otf`).
 */
internal fun resolveUnicodePreviewScript(script: MushafScript): MushafScript = when (script) {
    MushafScript.INDO_PAK -> MushafScript.INDO_PAK
    MushafScript.MADANI_1405 -> MushafScript.MADANI_1405
    MushafScript.MADANI_1421,
    MushafScript.MADANI_1441,
    MushafScript.QCF_V2,
    MushafScript.QCF_V1,
    -> MushafScript.MADANI_1421
}

/** Exact `moderateScale` factor (`develop-ref/utils/scale.ts:27-67`, guideline base `350dp`, tablet cap `430dp`). */
internal fun readingThemeModerateScaleFactor(widthDp: Int, heightDp: Int): Float {
    val isTablet = TabletLayout.usesSidebar(widthDp, heightDp)
    val shortSide = if (isTablet) 430f else minOf(widthDp, heightDp).coerceAtLeast(320).toFloat()
    val ratio = shortSide / 350f
    return (1f + (ratio - 1f) * 0.5f).coerceIn(0.95f, 1.15f)
}

/**
 * Production Reading Theme screen matching `develop-ref/components/ReadingThemeContent.tsx` 1:1:
 * - Hydrates all 14 canonical themes (7 light + 7 dark) strictly from Rust `getReadingThemes()`.
 * - Renders borderless `14.dp` Surah An-Nas miniature Mushaf preview hydrated off-main from Rust
 *   `readingThemePreviewContent(rewayah)` with ornate `QuranCommon` (`U+E000`) header divider,
 *   calligraphic `SurahNameQCF` Surah 114 glyph (`studioQcfSurahNameChar(114u)`), `DigitalKhatt`
 *   Basmallah (`'basm' 1`), and Surah An-Nas verses `114:1–6`.
 * - Renders ONLY the active polarity's 7 compact `60×72.dp` theme chips (`"ب"` `18.sp` + name `8.sp`
 *   inside the chip, `2.5.dp spec.text` selected border + `1.06×` scale, zero green badge, zero
 *   LIGHT/DARK headers).
 * - Preserves `AppearanceMode.SYSTEM` when picking a theme chip (only segmented control mutates mode).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReadingThemePage(
    repository: BayaanRepository,
    bridge: RustSettingsBridge,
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
    val settings by bridge.state.collectAsState()
    val prefs by repository.observePreferences().collectAsState()
    val systemDark = isSystemInDarkTheme()

    val catalog: ReadingThemeCatalog = remember(bridge, repository) {
        val local = bridge.readingThemeCatalog()
        if (!local.isEmpty) local else repository.getReadingThemeCatalog()
    }
    val effectiveDark = when (settings.appearanceMode) {
        AppearanceMode.SYSTEM -> systemDark
        AppearanceMode.LIGHT -> false
        AppearanceMode.DARK -> true
    }
    val activeTheme: ReadingThemeSpec = remember(
        catalog,
        settings.readingThemeId,
        settings.darkReadingThemeId,
        effectiveDark,
    ) {
        catalog.resolve(
            readingThemeId = settings.readingThemeId,
            darkReadingThemeId = settings.darkReadingThemeId,
            wantDark = effectiveDark,
        )
    }

    var previewState by remember { mutableStateOf<ReadingThemePreviewData?>(null) }
    LaunchedEffect(resolvedEngine, prefs.rewayah, context) {
        val loaded = withContext(ioDispatcher) {
            val content = runCatching {
                resolvedEngine?.readingThemePreviewContent(prefs.rewayah.toFfiRewayah())
            }.getOrNull()
            val surah114Char = runCatching { studioQcfSurahNameChar(114u) }.getOrNull().orEmpty()
            val ornamentTf = runCatching { MushafFontLoader.loadSurahOrnamentTypeface(context) }.getOrNull()
            val calligraphyTf = runCatching { MushafFontLoader.loadSurahCalligraphyTypeface(context) }.getOrNull()
            val basmalaTf = runCatching { MushafFontLoader.loadBasmalaTypeface(context) }.getOrNull()
            ReadingThemePreviewData(
                content = content,
                surah114CalligraphyChar = surah114Char,
                ornamentTypeface = ornamentTf,
                calligraphyTypeface = calligraphyTf,
                basmalaTypeface = basmalaTf,
            )
        }
        previewState = loaded
    }

    val configuration = LocalConfiguration.current
    val isTablet = TabletLayout.usesSidebar(configuration.screenWidthDp, configuration.screenHeightDp)
    val msFactor = remember(configuration.screenWidthDp, configuration.screenHeightDp) {
        readingThemeModerateScaleFactor(configuration.screenWidthDp, configuration.screenHeightDp)
    }
    val chipWidth = (60f * msFactor).dp
    val chipHeight = (72f * msFactor).dp

    val scheherazadeFont = rememberScheherazadeFontFamily()
    val previewQuranFont = rememberMushafFontFamily(
        script = resolveUnicodePreviewScript(prefs.mushafScript),
        rewayah = prefs.rewayah,
        pageNumber = 604,
    )

    fun selectAppearanceMode(mode: AppearanceMode) {
        val wantDarkAfter = when (mode) {
            // The look stays until the device's scheme applies, so there is nothing to pair yet.
            AppearanceMode.SYSTEM -> effectiveDark
            AppearanceMode.LIGHT -> false
            AppearanceMode.DARK -> true
        }
        if (wantDarkAfter == effectiveDark) {
            bridge.update { it.copy(appearanceMode = mode) }
            return
        }
        val targetRustMode = if (wantDarkAfter) ReadingThemeMode.DARK else ReadingThemeMode.LIGHT
        val switched = runCatching {
            resolvedEngine?.switchReadingThemeMode(activeTheme.id, targetRustMode)
        }.getOrNull()

        bridge.update { cur ->
            val updatedLight = if (switched != null && !switched.isDark) switched.id else cur.readingThemeId
            val updatedDark = if (switched != null && switched.isDark) switched.id else cur.darkReadingThemeId
            cur.copy(
                appearanceMode = mode,
                readingThemeId = updatedLight,
                darkReadingThemeId = updatedDark,
            )
        }
    }

    fun selectTheme(spec: ReadingThemeSpec) {
        // Strictly updates only the active polarity's theme ID without overriding SYSTEM mode.
        bridge.update { cur ->
            if (spec.isDark) {
                cur.copy(darkReadingThemeId = spec.id)
            } else {
                cur.copy(readingThemeId = spec.id)
            }
        }
    }

    val visibleThemes = remember(catalog, effectiveDark) {
        if (effectiveDark) catalog.darkThemes else catalog.lightThemes
    }

    SettingsSubPage(
        title = strings.get("settings:layout.readingTheme"),
        onBack = onBack,
        hideBackButton = hideBackButton,
        modifier = modifier.testTag("settings_reading_theme_page"),
    ) {
        // 1. Borderless 14dp miniature Surah An-Nas Mushaf preview (`ReadingThemeContent.tsx:249`)
        Spacer(Modifier.height(12.dp))
        SurahAnNasMiniaturePreview(
            activeTheme = activeTheme,
            previewData = previewState,
            scheherazadeFont = scheherazadeFont,
            quranFont = previewQuranFont,
            isTablet = isTablet,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .testTag("reading_theme_preview_card"),
        )

        // 2. Disclosure + System | Light | Dark pill segmented control
        Spacer(Modifier.height(12.dp))
        Text(
            text = strings.get("settings:readingTheme.disclosure"),
            style = Bayaan.type.style(11f, FontWeight.Normal, lineHeight = 16f),
            color = colors.textTertiary,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp),
        )
        Spacer(Modifier.height(8.dp))
        BayaanSegmentedControl(
            options = listOf(
                AppearanceMode.SYSTEM to strings.get("settings:readingTheme.system"),
                AppearanceMode.LIGHT to strings.get("settings:readingTheme.light"),
                AppearanceMode.DARK to strings.get("settings:readingTheme.dark"),
            ),
            selected = settings.appearanceMode,
            onSelect = ::selectAppearanceMode,
            modifier = Modifier
                .padding(horizontal = 16.dp)
                .testTag("reading_theme_mode_segmented"),
        )

        // 3. Active-polarity 7 reading theme chips (`moderateScale(60×72dp)` portrait chips, symmetric `10dp` gap)
        Spacer(Modifier.height(16.dp))
        if (visibleThemes.isNotEmpty()) {
            FlowRow(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .selectableGroup()
                    .testTag(if (effectiveDark) "reading_theme_dark_grid" else "reading_theme_light_grid"),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                visibleThemes.forEach { spec ->
                    ReadingThemeChip(
                        spec = spec,
                        selected = activeTheme.id == spec.id,
                        label = strings.get(spec.nameKey, fallback = spec.name),
                        arabicFont = scheherazadeFont,
                        chipWidth = chipWidth,
                        chipHeight = chipHeight,
                        onClick = { selectTheme(spec) },
                    )
                }
            }
        }
    }
}

private data class ReadingThemePreviewData(
    val content: FfiReadingThemePreviewContent?,
    val surah114CalligraphyChar: String,
    val ornamentTypeface: AndroidTypeface?,
    val calligraphyTypeface: AndroidTypeface?,
    val basmalaTypeface: AndroidTypeface?,
)

/**
 * Borderless `14.dp`-radius Surah An-Nas miniature Mushaf preview matching
 * `develop-ref/components/ReadingThemeContent.tsx`:
 * 1. Ornate `QuranCommon` (`U+E000`) divider scaled to width + `SurahNameQCF` Surah 114 calligraphy.
 * 2. Authentic `DigitalKhatt` Basmallah (`'basm' 1`, full `activeTheme.text`).
 * 3. Surah An-Nas verses `114:1–6` in active Mushaf Quran typeface.
 */
@Composable
private fun SurahAnNasMiniaturePreview(
    activeTheme: ReadingThemeSpec,
    previewData: ReadingThemePreviewData?,
    scheherazadeFont: FontFamily,
    quranFont: FontFamily,
    isTablet: Boolean,
    modifier: Modifier = Modifier,
) {
    val density = LocalDensity.current.density
    val ornamentPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            style = Paint.Style.FILL
            textAlign = Paint.Align.LEFT
        }
    }
    val calligraphyPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            style = Paint.Style.FILL
            textAlign = Paint.Align.LEFT
        }
    }
    val scratchRectF = remember { RectF() }
    val scratchRect = remember { Rect() }
    val scratchFontMetrics = remember { Paint.FontMetrics() }

    val nameArgb = activeTheme.text.toArgb()
    val dividerArgb = activeTheme.textSecondary.toArgb()
    val calligraphyColorFilter = remember(nameArgb) {
        PorterDuffColorFilter(nameArgb, PorterDuff.Mode.SRC_IN)
    }

    val bannerDescriptor = remember(previewData?.surah114CalligraphyChar) {
        FfiSurahBannerDescriptor(
            surahNumber = 114u,
            lineNumber = 1u,
            nameArabic = "الناس",
            nameArabicPrefixed = "سورة الناس",
            nameEnglish = "An-Nas",
            translatedNameEnglish = "Mankind",
            revelationPlace = RevelationPlace.MAKKAH,
            revelationLabelAr = "مكية",
            revelationLabelEn = "Makki",
            ayahCount = 6u,
            ayahCountLocalized = "6",
            bismillahPre = true,
            dividerFrameChar = "\uE000",
            qcfCalligraphyChar = previewData?.surah114CalligraphyChar.orEmpty(),
            v4IconLigature = "surah114",
            v4NameLigature = "surah114",
            rect = null,
        )
    }

    val basmalaFontFamily = remember(previewData?.basmalaTypeface, scheherazadeFont) {
        previewData?.basmalaTypeface?.let { FontFamily(it) } ?: scheherazadeFont
    }

    val previewHeightModifier = if (isTablet) {
        Modifier.heightIn(min = 240.dp)
    } else {
        Modifier.height(240.dp)
    }

    Box(
        modifier = modifier
            .then(previewHeightModifier)
            .clip(RoundedCornerShape(14.dp))
            .background(activeTheme.background),
        contentAlignment = Alignment.Center,
    ) {
        // A miniature of the page: sized from the card's width alone, not the system font size.
        CompositionLocalProvider(
            LocalLayoutDirection provides LayoutDirection.Rtl,
            LocalDensity provides Density(density, fontScale = 1f),
        ) {
            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 10.dp),
            ) {
                // Exact `ReadingThemeContent.tsx:69-75, 339-350` proportional scaling against `REF_CONTENT_WIDTH = 960`
                val innerWidthDp = maxWidth.value.coerceAtLeast(240f)
                val scale = (innerWidthDp / 960f).coerceIn(0.24f, 0.70f)
                val verseFontSizeSp = 48f * scale
                val verseLineHeightSp = 48f * 1.8f * scale
                val basmalaFontSizeSp = verseFontSizeSp * 0.85f
                val basmalaLineHeightSp = basmalaFontSizeSp * 1.65f
                val headerBottomGapDp = (30f * scale).dp
                val basmalaBottomGapDp = (10f * scale).dp

                val ornamentTf = previewData?.ornamentTypeface
                val bannerHeightDp = remember(ornamentTf, innerWidthDp, density) {
                    if (ornamentTf == null) {
                        44.dp
                    } else {
                        val measurePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            typeface = ornamentTf
                            textSize = 100f
                        }
                        val refWidth = measurePaint.measureText("\uE000")
                        val targetWidth = innerWidthDp * density
                        if (refWidth > 0f && targetWidth > 0f) {
                            measurePaint.textSize = 100f * (targetWidth / refWidth)
                            val bounds = Rect()
                            measurePaint.getTextBounds("\uE000", 0, 1, bounds)
                            val h = (bounds.height().toFloat() * 0.85f).coerceAtLeast(36f * density)
                            ((h + 4f * density) / density).dp
                        } else {
                            44.dp
                        }
                    }
                }

                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    // 1. Ornate Surah An-Nas divider (`QuranCommon` U+E000 fitted to 100% of `innerWidth`)
                    Canvas(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(bannerHeightDp)
                            .testTag("reading_theme_surah_banner"),
                    ) {
                        drawIntoCanvas { composeCanvas ->
                            // Compensate for `drawSurahHeaderBanner`'s internal `0.96f` width margin so the
                            // ornamental cartouche spans 100% of `innerWidth` (`~355dp` on 411dp phone).
                            val expandedPageW = size.width / 0.96f
                            val centeredOriginX = (size.width - expandedPageW) * 0.5f
                            drawSurahHeaderBanner(
                                canvas = composeCanvas.nativeCanvas,
                                banner = bannerDescriptor,
                                yTopPx = 0f,
                                lineHeightPx = size.height,
                                xOriginPx = centeredOriginX,
                                pageWidthPx = expandedPageW,
                                hasLineAbove = false,
                                dividerArgb = dividerArgb,
                                nameArgb = nameArgb,
                                calligraphyColorFilter = calligraphyColorFilter,
                                density = density,
                                ornamentTypeface = previewData?.ornamentTypeface,
                                calligraphyTypeface = previewData?.calligraphyTypeface,
                                fallbackArabicTypeface = previewData?.basmalaTypeface,
                                ornamentPaint = ornamentPaint,
                                calligraphyPaint = calligraphyPaint,
                                scratchRectF = scratchRectF,
                                scratchRect = scratchRect,
                                scratchFontMetrics = scratchFontMetrics,
                                unclampedWidthFit = true,
                            )
                        }
                    }

                    // 2. Basmallah (`DigitalKhattFont.otf` with OpenType `'basm' 1`, full activeTheme.text)
                    val basmala = previewData?.content?.basmala.orEmpty()
                    if (basmala.isNotBlank()) {
                        Spacer(Modifier.height(headerBottomGapDp))
                        Text(
                            text = basmala,
                            style = TextStyle(
                                fontFamily = basmalaFontFamily,
                                fontSize = basmalaFontSizeSp.sp,
                                lineHeight = basmalaLineHeightSp.sp,
                                color = activeTheme.text,
                                textAlign = TextAlign.Center,
                                fontFeatureSettings = if (previewData?.basmalaTypeface != null) "'basm' 1" else null,
                            ),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }

                    // 3. Surah An-Nas verses 114:1–6
                    val joinedVerses = previewData?.content?.joinedVersesText.orEmpty()
                    if (joinedVerses.isNotBlank()) {
                        Spacer(Modifier.height(basmalaBottomGapDp))
                        Text(
                            text = joinedVerses,
                            style = TextStyle(
                                fontFamily = quranFont,
                                fontSize = verseFontSizeSp.sp,
                                lineHeight = verseLineHeightSp.sp,
                                color = activeTheme.text,
                                textAlign = TextAlign.Center,
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .testTag("reading_theme_surah_verses"),
                        )
                    }
                }
            }
        }
    }
}

/**
 * Compact `moderateScale(60×72dp)` portrait reading theme chip matching `develop-ref/components/ReadingThemeContent.tsx`:
 * - Arabic glyph `"ب"` (`18.sp` ScheherazadeNew) + localized theme name (`8.sp Medium` at `spec.text@70%`)
 *   rendered **inside** the chip (`2.dp` gap).
 * - Unconditional `2.5.dp` border width (`spec.text` when selected, `Color.White@12%` on dark cards
 *   `R + G + B < 120`, `Color.Transparent` on light cards) + `1.06×` selected scale.
 */
@Composable
private fun ReadingThemeChip(
    spec: ReadingThemeSpec,
    selected: Boolean,
    label: String,
    arabicFont: FontFamily,
    chipWidth: Dp,
    chipHeight: Dp,
    onClick: () -> Unit,
) {
    val isVeryDarkCard = remember(spec.background) {
        val r = (spec.background.red * 255f).toInt()
        val g = (spec.background.green * 255f).toInt()
        val b = (spec.background.blue * 255f).toInt()
        (r + g + b) < 120
    }
    val borderColor = when {
        selected -> spec.text
        isVeryDarkCard -> Color.White.copy(alpha = 0.12f)
        else -> Color.Transparent
    }

    Column(
        modifier = Modifier
            .size(width = chipWidth, height = chipHeight)
            .scale(if (selected) 1.06f else 1f)
            .clip(RoundedCornerShape(14.dp))
            .background(spec.background)
            .border(width = 2.5.dp, color = borderColor, shape = RoundedCornerShape(14.dp))
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 4.dp, vertical = 6.dp)
            .testTag("reading_theme_chip_${spec.id}"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text(
            text = "ب",
            fontFamily = arabicFont,
            fontSize = 18.sp,
            color = spec.text,
            textAlign = TextAlign.Center,
            // Decoration: a screen reader says the theme's name only.
            modifier = Modifier.clearAndSetSemantics {},
        )
        Spacer(Modifier.height(2.dp))
        Text(
            text = label,
            style = Bayaan.type.style(
                size = 8f,
                weight = FontWeight.Medium,
            ),
            color = spec.text.copy(alpha = 0.70f),
            maxLines = 1,
            textAlign = TextAlign.Center,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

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
