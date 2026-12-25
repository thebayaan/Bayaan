package com.bayaan.nativeapp.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiReadingThemePreviewContent
import com.bayaan.core.models.ReadingThemeMode
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.mushaf.PreviewFonts
import com.bayaan.nativeapp.ui.mushaf.SurahNasMiniature
import com.bayaan.nativeapp.ui.mushaf.loadPreviewFonts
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
            ReadingThemePreviewData(content = content, fonts = loadPreviewFonts(context))
        }
        previewState = loaded
    }

    val configuration = LocalConfiguration.current
    val isTablet = TabletLayout.usesSidebar(configuration.screenWidthDp, configuration.screenHeightDp)
    val chipWidth = 60.dp
    val chipHeight = 72.dp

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
        SurahAnNasMiniaturePreview(
            activeTheme = activeTheme,
            previewData = previewState,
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
    val fonts: PreviewFonts,
)

/** The `240.dp` preview card of `ReadingThemeContent.tsx`, which grows rather than cut a verse. */
@Composable
private fun SurahAnNasMiniaturePreview(
    activeTheme: ReadingThemeSpec,
    previewData: ReadingThemePreviewData?,
    quranFont: FontFamily,
    isTablet: Boolean,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .heightIn(min = 240.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(activeTheme.background)
            // On a phone the centred page may use the whole height.
            .padding(horizontal = 12.dp, vertical = if (isTablet) 10.dp else 0.dp),
        contentAlignment = Alignment.Center,
    ) {
        SurahNasMiniature(previewData?.content, previewData?.fonts, activeTheme, quranFont)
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
