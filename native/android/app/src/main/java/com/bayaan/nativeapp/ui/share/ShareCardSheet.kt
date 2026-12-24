package com.bayaan.nativeapp.ui.share

import android.graphics.Bitmap
import android.graphics.Typeface
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.LocalShareCardPresenter
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.share.RustShareCardBridge
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.share.ShareAspect
import com.bayaan.nativeapp.share.ShareCardContent
import com.bayaan.nativeapp.share.ShareCardExporter
import com.bayaan.nativeapp.share.ShareCardMetrics
import com.bayaan.nativeapp.share.ShareCardOptions
import com.bayaan.nativeapp.share.ShareCardPlanning
import com.bayaan.nativeapp.share.ShareCardRenderer
import com.bayaan.nativeapp.share.ShareCardTheme
import com.bayaan.nativeapp.share.ShareCardTypefaces
import com.bayaan.nativeapp.share.ShareLaunchResult
import com.bayaan.nativeapp.share.ShareThemeMode
import com.bayaan.nativeapp.share.StudioShareCardInput
import com.bayaan.nativeapp.share.StudioShareCardOptions
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.share.resolveLocalizedShareSurahName
import com.bayaan.nativeapp.share.toAppScript
import com.bayaan.nativeapp.share.toShareCardContent
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Output mode selected in Share Card Studio (`Inline` dynamic-height 1080px or fixed aspect). */
enum class ShareCardStudioMode(val aspect: ShareAspect?) {
    INLINE(null),
    SQUARE(ShareAspect.SQUARE),
    STORY(ShareAspect.STORY),
    LANDSCAPE(ShareAspect.LANDSCAPE),
}

/** Optional string overrides; defaults resolve strictly from Rust `bayaan-i18n` ([LocalBayaanStrings]). */
data class ShareCardStrings(
    val title: String,
    val showBasmallah: String,
    val showWatermark: String,
    val translation: String,
    val readingTheme: String,
    val shareAsImage: String,
    val shareAsText: String,
    val shareLink: String,
    val watermarkText: String,
    val loading: String,
    val loadFailed: String,
) {
    companion object {
        fun fromLocalization(strings: BayaanStrings): ShareCardStrings = ShareCardStrings(
            title = strings.get("sheets:share.title", "Share Verse"),
            showBasmallah = strings.get("sheets:share.showBasmallah", "Show Basmallah"),
            showWatermark = strings.get("sheets:share.showWatermark", "Show Watermark"),
            translation = strings.get("sheets:verseActions.translation", "Translation"),
            readingTheme = strings.get("sheets:mushafLayout.readingTheme", "Reading Theme"),
            shareAsImage = strings.get("sheets:share.asImage", "Share as Image"),
            shareAsText = strings.get("sheets:share.asText", "Share as Text"),
            shareLink = strings.get("sheets:share.link", "Share Link"),
            watermarkText = strings.format(
                key = "reader:shareCard.madeWith",
                params = mapOf("appName" to "Bayaan"),
                fallback = "made with Bayaan",
            ),
            loading = strings.get("common:status.loading", "Loading…"),
            loadFailed = strings.get("common:status.error", "Something went wrong"),
        )
    }
}

private data class ThemeChipSpec(
    val key: String,
    val label: String,
    val theme: ShareCardTheme,
    val swatchFrom: Int,
    val swatchTo: Int,
)

private fun buildRustThemeChips(
    planner: ShareCardPlanning,
    strings: BayaanStrings,
): List<ThemeChipSpec> {
    val lightStudio = planner.studioColors(isDarkMode = false)
    val darkStudio = planner.studioColors(isDarkMode = true)
    val readingThemes = planner.listReadingThemes()
    val chips = ArrayList<ThemeChipSpec>(2 + readingThemes.size + ShareCardMetrics.GRADIENT_PRESETS.size)
    chips.add(
        ThemeChipSpec(
            key = "classic-light",
            label = strings.get("settings:readingTheme.light", "Light"),
            theme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
            swatchFrom = lightStudio.background,
            swatchTo = lightStudio.background,
        ),
    )
    chips.add(
        ThemeChipSpec(
            key = "classic-dark",
            label = strings.get("settings:readingTheme.dark", "Dark"),
            theme = ShareCardTheme.Classic(ShareThemeMode.DARK),
            swatchFrom = darkStudio.background,
            swatchTo = darkStudio.background,
        ),
    )
    for (theme in readingThemes) {
        chips.add(
            ThemeChipSpec(
                key = "reading-${theme.id}",
                label = strings.get(ShareCardMetrics.readingThemeI18nKey(theme.id), theme.name),
                theme = ShareCardTheme.Reading(theme.id),
                swatchFrom = theme.background,
                swatchTo = theme.background,
            ),
        )
    }
    for (preset in ShareCardMetrics.GRADIENT_PRESETS) {
        val localized = if (preset.i18nKey.isNotEmpty()) {
            strings.get(preset.i18nKey, preset.label)
        } else {
            preset.label
        }
        chips.add(
            ThemeChipSpec(
                key = "gradient-${preset.id}",
                label = localized,
                theme = preset.theme,
                swatchFrom = preset.theme.from,
                swatchTo = preset.theme.to,
            ),
        )
    }
    return chips
}

private const val ASPECT_PREVIEW_SCALE = 0.75f
private const val STUDIO_PREVIEW_WIDTH_PX = 1080f

/**
 * Interactive Share Card Studio sheet (Material 3 bottom sheet on phones, centered `560.dp` card on
 * tablets >= 600dp).
 *
 * Preserves the exact call signature consumed by `MainActivity.kt`:
 * `ShareCardSheet(content = ..., onDismiss = ..., initialTheme = ...)`.
 */
@Composable
fun ShareCardSheet(
    content: ShareCardContent,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    arabicTypeface: Typeface? = null,
    latinTypeface: Typeface? = null,
    initialAspect: ShareAspect = ShareAspect.SQUARE,
    initialTheme: ShareCardTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
    initialMode: ShareCardStudioMode = ShareCardStudioMode.INLINE,
    rewayah: RewayahId = RewayahId.HAFS,
    script: MushafScript? = null,
    watermarkText: String? = null,
    strings: ShareCardStrings? = null,
    renderer: ShareCardRenderer = remember { ShareCardRenderer() },
    planner: ShareCardPlanning = RustShareCardBridge,
    engine: BayaanEngine? = null,
    renderDispatcher: CoroutineDispatcher = Dispatchers.Default,
) {
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val bayaanStrings = LocalBayaanStrings.current
    val resolvedStrings = remember(strings, bayaanStrings, watermarkText) {
        val base = strings ?: ShareCardStrings.fromLocalization(bayaanStrings)
        if (!watermarkText.isNullOrBlank()) base.copy(watermarkText = watermarkText) else base
    }
    val colors = Bayaan.colors

    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                modifier = modifier
                    .widthIn(max = 560.dp)
                    .fillMaxWidth(0.92f)
                    .padding(vertical = 24.dp),
                shape = RoundedCornerShape(20.dp),
                color = colors.background,
                border = BorderStroke(1.dp, colors.text(0.10f)),
                tonalElevation = 0.dp,
            ) {
                InlineShareCardStudio(
                    content = content,
                    onClose = onDismiss,
                    arabicTypeface = arabicTypeface,
                    latinTypeface = latinTypeface,
                    initialAspect = initialAspect,
                    initialTheme = initialTheme,
                    initialMode = initialMode,
                    rewayah = rewayah,
                    script = script,
                    strings = resolvedStrings,
                    renderer = renderer,
                    planner = planner,
                    engine = engine,
                    renderDispatcher = renderDispatcher,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp, vertical = 18.dp),
                )
            }
        }
    } else {
        BayaanModalSheet(
            onDismiss = onDismiss,
            modifier = modifier,
        ) {
            InlineShareCardStudio(
                content = content,
                onClose = onDismiss,
                arabicTypeface = arabicTypeface,
                latinTypeface = latinTypeface,
                initialAspect = initialAspect,
                initialTheme = initialTheme,
                initialMode = initialMode,
                rewayah = rewayah,
                script = script,
                strings = resolvedStrings,
                renderer = renderer,
                planner = planner,
                engine = engine,
                renderDispatcher = renderDispatcher,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

private data class StudioRenderKey(
    val content: ShareCardContent,
    val rewayah: RewayahId,
    val rewayahShortLabel: String?,
    val script: MushafScript?,
    val preferArabicUi: Boolean,
    val engine: BayaanEngine?,
    val mode: ShareCardStudioMode,
    val inlineDarkMode: Boolean,
    val aspectTheme: ShareCardTheme,
    val showBasmallah: Boolean,
    val showWatermark: Boolean,
    val showTranslations: Boolean,
    val watermarkText: String,
    val arabicTypeface: Typeface?,
    val latinTypeface: Typeface?,
    val renderDispatcher: CoroutineDispatcher,
    val attempt: Int,
)

/**
 * Self-contained Share Card Studio body — drives all layout, colors, wrapping, citations, and
 * `https://app.thebayaan.com` URLs strictly from Rust, renders crisp live Canvas previews off
 * the main thread, and exports `1080px` PNGs via `FileProvider` (`${applicationId}.shareprovider`)
 * + `ACTION_SEND`.
 */
@Composable
fun InlineShareCardStudio(
    content: ShareCardContent,
    onClose: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
    arabicTypeface: Typeface? = null,
    latinTypeface: Typeface? = null,
    initialAspect: ShareAspect = ShareAspect.SQUARE,
    initialTheme: ShareCardTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
    initialMode: ShareCardStudioMode = ShareCardStudioMode.INLINE,
    rewayah: RewayahId = RewayahId.HAFS,
    script: MushafScript? = null,
    strings: ShareCardStrings? = null,
    renderer: ShareCardRenderer = remember { ShareCardRenderer() },
    planner: ShareCardPlanning = RustShareCardBridge,
    engine: BayaanEngine? = null,
    onBitmapRendered: ((Bitmap) -> Unit)? = null,
    renderDispatcher: CoroutineDispatcher = Dispatchers.Default,
) {
    val context = LocalContext.current
    val bayaanStrings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val resolvedStrings = remember(strings, bayaanStrings) {
        strings ?: ShareCardStrings.fromLocalization(bayaanStrings)
    }
    val resolvedEngine = remember(context, engine) {
        engine ?: runCatching {
            (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
        }.getOrNull()
    }
    val exporter = remember(context) { ShareCardExporter(context) }
    val scope = rememberCoroutineScope()

    val themeChips = remember(planner, bayaanStrings) { buildRustThemeChips(planner, bayaanStrings) }
    val lightStudioColors = remember(planner) { planner.studioColors(isDarkMode = false) }
    val darkStudioColors = remember(planner) { planner.studioColors(isDarkMode = true) }

    val initialIsDark = remember(initialTheme, colors.isDark, planner) {
        runCatching {
            planner.resolveTheme(initialTheme).palette.mode == ShareThemeMode.DARK
        }.getOrDefault(colors.isDark)
    }

    var mode by remember(initialMode, initialAspect) {
        mutableStateOf(
            if (initialMode == ShareCardStudioMode.INLINE) {
                ShareCardStudioMode.INLINE
            } else {
                when (initialAspect) {
                    ShareAspect.SQUARE -> ShareCardStudioMode.SQUARE
                    ShareAspect.STORY -> ShareCardStudioMode.STORY
                    ShareAspect.LANDSCAPE -> ShareCardStudioMode.LANDSCAPE
                }
            },
        )
    }
    var inlineDarkMode by remember(initialIsDark) { mutableStateOf(initialIsDark) }
    var aspectTheme by remember(initialTheme) { mutableStateOf(initialTheme) }
    var showBasmallah by remember { mutableStateOf(false) }
    var showWatermark by remember { mutableStateOf(true) }
    var showTranslations by remember { mutableStateOf(content.translations.isNotEmpty()) }

    var previewBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var loading by remember { mutableStateOf(true) }
    var failed by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var statusMessage by remember { mutableStateOf<String?>(null) }

    // Safe bitmap lifecycle: recycle every superseded/unmounted preview bitmap ONLY after
    // Compose removes it from composition so `Image` never draws a recycled bitmap.
    val currentShownBitmap = previewBitmap
    DisposableEffect(currentShownBitmap) {
        onDispose {
            if (currentShownBitmap != null && !currentShownBitmap.isRecycled) {
                currentShownBitmap.recycle()
            }
        }
    }

    val supportsBasmallah = content.surahNumber != 1 && content.surahNumber != 9
    val rewayahShortLabel = remember(rewayah, bayaanStrings) {
        if (rewayah == RewayahId.HAFS) {
            null
        } else {
            bayaanStrings.get("content:rewayah.short.${rewayah.canonicalSlug}", rewayah.shortLabel)
        }
    }

    // Hydrated content & StudioShareCardInput are computed strictly off-main inside [renderDispatcher],
    // while initial frame-0 Surah display name is already localized from in-memory metadata so
    // Arabic RTL mode never flashes an English fallback Surah name.
    val initialLocalizedContent = remember(content, bayaanStrings.isRtl) {
        val localizedName = resolveLocalizedShareSurahName(
            surahNumber = content.surahNumber,
            rawSurahName = content.surahName,
            isArabicUi = bayaanStrings.isRtl,
            engine = null,
        )
        if (localizedName == content.surahName) content else content.copy(surahName = localizedName)
    }
    // Until hydration names another rewayah's own verses, the Hafs numbers of [content] stay hidden.
    var hydratedPair by remember(initialLocalizedContent, rewayah, rewayahShortLabel, planner) {
        mutableStateOf(
            if (rewayah != RewayahId.HAFS && initialLocalizedContent.verses.isEmpty() && resolvedEngine != null) {
                StudioShareCardInput.unnumbered(initialLocalizedContent, rewayah, rewayahShortLabel)
            } else {
                initialLocalizedContent to StudioShareCardInput.fromContent(
                    content = initialLocalizedContent,
                    rewayah = rewayah,
                    rewayahShortLabel = rewayahShortLabel,
                    planner = planner,
                )
            },
        )
    }
    var isHydrated by remember(initialLocalizedContent, rewayah, rewayahShortLabel, planner) {
        mutableStateOf(false)
    }
    val effectiveContent = hydratedPair.first
    val studioInput = hydratedPair.second

    val localizedHeaderRef = remember(
        effectiveContent.surahName,
        effectiveContent.surahNumber,
        effectiveContent.ayahStart,
        effectiveContent.ayahEnd,
        studioInput.verses.isEmpty(),
        bayaanStrings,
    ) {
        if (studioInput.verses.isEmpty()) {
            effectiveContent.surahName.trim()
        } else {
            formatLocalizedShareRef(
                strings = bayaanStrings,
                surahName = effectiveContent.surahName,
                surahNumber = effectiveContent.surahNumber,
                ayahStart = effectiveContent.ayahStart,
                ayahEnd = effectiveContent.ayahEnd,
            )
        }
    }

    val aspectThemeRowState = rememberLazyListState()
    LaunchedEffect(mode, aspectTheme, themeChips) {
        if (mode != ShareCardStudioMode.INLINE && themeChips.isNotEmpty()) {
            val idx = themeChips.indexOfFirst { it.theme == aspectTheme }
            if (idx >= 0) {
                aspectThemeRowState.scrollToItem(idx)
            }
        }
    }

    fun resolveScriptAndTypefacesOffMain(preferArabicUi: Boolean): Pair<MushafScript?, com.bayaan.nativeapp.share.ShareCardTypefaceSet> {
        val effectiveScript = script ?: runCatching {
            resolvedEngine?.getAppSettings()?.mushafScript?.toAppScript()
        }.getOrNull()
        val loadedTypefaces = ShareCardTypefaces.load(
            context = context,
            rewayah = rewayah,
            script = effectiveScript,
            engine = resolvedEngine,
            preferArabicUi = preferArabicUi,
            planner = planner,
        )
        return effectiveScript to loadedTypefaces
    }

    fun renderCardWithHydrated(
        hydratedContent: ShareCardContent,
        hydratedStudioInput: StudioShareCardInput,
        exportFullRes: Boolean,
        targetMode: ShareCardStudioMode,
        targetInlineDarkMode: Boolean,
        targetAspectTheme: ShareCardTheme,
        targetShowBasmallah: Boolean,
        targetShowWatermark: Boolean,
        targetShowTranslations: Boolean,
        resolvedScript: MushafScript?,
        loadedTypefaces: com.bayaan.nativeapp.share.ShareCardTypefaceSet,
    ): Bitmap? = when (targetMode) {
        ShareCardStudioMode.INLINE -> {
            renderer.renderStudio(
                input = hydratedStudioInput,
                options = StudioShareCardOptions(
                    canvasWidthPx = if (exportFullRes) {
                        ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX
                    } else {
                        STUDIO_PREVIEW_WIDTH_PX
                    },
                    isDarkMode = targetInlineDarkMode,
                    showBasmallah = targetShowBasmallah && supportsBasmallah,
                    showWatermark = targetShowWatermark,
                    watermarkText = resolvedStrings.watermarkText,
                    typefaces = loadedTypefaces,
                    engine = resolvedEngine,
                    script = resolvedScript,
                ),
            )
        }
        ShareCardStudioMode.SQUARE,
        ShareCardStudioMode.STORY,
        ShareCardStudioMode.LANDSCAPE,
        -> {
            val selectedAspect = targetMode.aspect ?: ShareAspect.SQUARE
            renderer.render(
                content = hydratedContent,
                options = ShareCardOptions(
                    aspect = selectedAspect,
                    theme = targetAspectTheme,
                    showTranslations = targetShowTranslations,
                    showBasmallah = targetShowBasmallah && supportsBasmallah,
                    showWatermark = targetShowWatermark,
                    watermarkText = resolvedStrings.watermarkText,
                    rewayahLabel = rewayahShortLabel,
                    arabicTypeface = arabicTypeface,
                    latinTypeface = latinTypeface,
                    typefaces = loadedTypefaces,
                    outputScale = if (exportFullRes) 1f else ASPECT_PREVIEW_SCALE,
                ),
            )
        }
    }

    val renderKey = StudioRenderKey(
        content = content,
        rewayah = rewayah,
        rewayahShortLabel = rewayahShortLabel,
        script = script,
        preferArabicUi = bayaanStrings.isRtl,
        engine = resolvedEngine,
        mode = mode,
        inlineDarkMode = inlineDarkMode,
        aspectTheme = aspectTheme,
        showBasmallah = showBasmallah,
        showWatermark = showWatermark,
        showTranslations = showTranslations,
        watermarkText = resolvedStrings.watermarkText,
        arabicTypeface = arabicTypeface,
        latinTypeface = latinTypeface,
        renderDispatcher = renderDispatcher,
        attempt = attempt,
    )

    LaunchedEffect(renderKey) {
        loading = true
        failed = false
        val targetMode = mode
        val targetInlineDark = inlineDarkMode
        val targetAspectTheme = aspectTheme
        val targetShowBasmallah = showBasmallah
        val targetShowWatermark = showWatermark
        val targetShowTranslations = showTranslations
        val preferArabicUi = bayaanStrings.isRtl

        val (nextHydrated, rendered) = withContext(renderDispatcher) {
            val (effectiveScript, loadedTypefaces) = resolveScriptAndTypefacesOffMain(preferArabicUi)
            val hydrated = StudioShareCardInput.hydrateOffMain(
                content = content,
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                includeBasmallah = targetShowBasmallah,
                engine = resolvedEngine,
                planner = planner,
                preferArabicSurahName = preferArabicUi,
            )
            val bmp = renderCardWithHydrated(
                hydratedContent = hydrated.first,
                hydratedStudioInput = hydrated.second,
                exportFullRes = false,
                targetMode = targetMode,
                targetInlineDarkMode = targetInlineDark,
                targetAspectTheme = targetAspectTheme,
                targetShowBasmallah = targetShowBasmallah,
                targetShowWatermark = targetShowWatermark,
                targetShowTranslations = targetShowTranslations,
                resolvedScript = effectiveScript,
                loadedTypefaces = loadedTypefaces,
            )
            if (bmp != null && !isActive) {
                bmp.recycle()
                hydrated to null
            } else {
                hydrated to bmp
            }
        }
        var assignedToUi = false
        try {
            withContext(Dispatchers.Main.immediate) {
                hydratedPair = nextHydrated
                isHydrated = true
                previewBitmap = rendered
                assignedToUi = true
                failed = rendered == null
                loading = false
                if (rendered != null) {
                    onBitmapRendered?.invoke(rendered)
                }
            }
        } catch (ce: CancellationException) {
            if (!assignedToUi && rendered != null && !rendered.isRecycled) {
                rendered.recycle()
            }
            throw ce
        }
    }

    fun isLightShareTheme(): Boolean = when (mode) {
        ShareCardStudioMode.INLINE -> !inlineDarkMode
        else -> runCatching {
            planner.resolveTheme(aspectTheme).palette.mode == ShareThemeMode.LIGHT
        }.getOrDefault(!colors.isDark)
    }

    Column(
        modifier = modifier.verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Header Row (Title + Localized Verse Ref + Close)
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = resolvedStrings.title,
                    style = type.style(18f, FontWeight.Bold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = localizedHeaderRef,
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (onClose != null) {
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(colors.text(0.06f))
                        .clickable(
                            role = Role.Button,
                            onClick = onClose,
                        )
                        .semantics {
                            contentDescription = bayaanStrings.get("common:actions.close", "Close")
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Close,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }

        // Live Crisp Rust-planned Card Preview
        Box(
            modifier = Modifier.fillMaxWidth(),
            contentAlignment = Alignment.Center,
        ) {
            val previewContainerBg = if (mode == ShareCardStudioMode.INLINE) {
                Color(if (inlineDarkMode) darkStudioColors.background else lightStudioColors.background)
            } else {
                colors.backgroundSecondary
            }
            val shown = previewBitmap
            val shownReady = shown != null && !shown.isRecycled
            val previewShape = RoundedCornerShape(12.dp)

            val containerModifier = if (mode.aspect != null) {
                val a = mode.aspect!!
                Modifier
                    .heightIn(max = 220.dp)
                    .aspectRatio(a.width.toFloat() / a.height.toFloat())
            } else if (shownReady) {
                val ratio = (shown!!.width.toFloat() / shown.height.toFloat()).coerceAtLeast(0.25f)
                Modifier
                    .fillMaxWidth()
                    .aspectRatio(ratio)
            } else {
                Modifier
                    .fillMaxWidth()
                    .height(160.dp)
            }

            Box(
                modifier = containerModifier
                    .clip(previewShape)
                    .background(previewContainerBg, previewShape)
                    .border(1.dp, colors.text(0.08f), previewShape),
                contentAlignment = Alignment.Center,
            ) {
                if (shownReady) {
                    val bmp = shown!!
                    val imageBitmap = remember(bmp) { bmp.asImageBitmap() }
                    Image(
                        bitmap = imageBitmap,
                        contentDescription = localizedHeaderRef,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
                if (loading) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.padding(20.dp),
                    ) {
                        CircularProgressIndicator(
                            color = colors.textSecondary,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(24.dp),
                        )
                        Text(
                            text = resolvedStrings.loading,
                            style = type.style(12f, FontWeight.Medium),
                            color = colors.textSecondary,
                        )
                    }
                } else if (failed) {
                    val label = rewayahShortLabel ?: bayaanStrings.get(
                        "content:rewayah.short.${rewayah.canonicalSlug}",
                        rewayah.shortLabel,
                    )
                    Column(
                        modifier = Modifier.padding(16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text(
                            text = if (studioInput.verses.none { it.text.isNotBlank() }) {
                                bayaanStrings.format(
                                    "sheets:verseActions.loadFailed",
                                    mapOf("rewayah" to label),
                                    fallback = "Couldn't load the $label text.",
                                )
                            } else {
                                resolvedStrings.loadFailed
                            },
                            style = type.style(13f, FontWeight.Medium),
                            color = colors.error,
                        )
                        Text(
                            text = bayaanStrings.get("common:actions.tryAgain", "Try again"),
                            style = type.style(13f, FontWeight.SemiBold),
                            color = colors.text,
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .background(colors.text(0.06f))
                                .clickable(role = Role.Button) { attempt++ }
                                .padding(horizontal = 14.dp, vertical = 9.dp),
                        )
                    }
                }
            }
        }

        // Format Selector Row: Auto (Inline Studio) + 1:1 / 9:16 / 16:9
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            StudioFormatChip(
                label = bayaanStrings.get("settings:themePicker.system", "Auto"),
                selected = mode == ShareCardStudioMode.INLINE,
                onClick = { mode = ShareCardStudioMode.INLINE },
                modifier = Modifier.weight(1f),
            )
            StudioFormatChip(
                label = ShareAspect.SQUARE.label,
                selected = mode == ShareCardStudioMode.SQUARE,
                onClick = { mode = ShareCardStudioMode.SQUARE },
                modifier = Modifier.weight(1f),
            )
            StudioFormatChip(
                label = ShareAspect.STORY.label,
                selected = mode == ShareCardStudioMode.STORY,
                onClick = { mode = ShareCardStudioMode.STORY },
                modifier = Modifier.weight(1f),
            )
            StudioFormatChip(
                label = ShareAspect.LANDSCAPE.label,
                selected = mode == ShareCardStudioMode.LANDSCAPE,
                onClick = { mode = ShareCardStudioMode.LANDSCAPE },
                modifier = Modifier.weight(1f),
            )
        }

        // Theme Strip: 2 monochrome studio themes in Inline mode; auto-scrolled themes in Aspect mode
        if (mode == ShareCardStudioMode.INLINE) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                ThemeSwatchPill(
                    label = bayaanStrings.get("settings:readingTheme.light", "Light"),
                    swatchFrom = lightStudioColors.background,
                    swatchTo = lightStudioColors.background,
                    selected = !inlineDarkMode,
                    onClick = { inlineDarkMode = false },
                    modifier = Modifier.weight(1f),
                )
                ThemeSwatchPill(
                    label = bayaanStrings.get("settings:readingTheme.dark", "Dark"),
                    swatchFrom = darkStudioColors.background,
                    swatchTo = darkStudioColors.background,
                    selected = inlineDarkMode,
                    onClick = { inlineDarkMode = true },
                    modifier = Modifier.weight(1f),
                )
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = resolvedStrings.readingTheme,
                    style = type.style(12f, FontWeight.SemiBold),
                    color = colors.textSecondary,
                )
                LazyRow(
                    state = aspectThemeRowState,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    contentPadding = PaddingValues(end = 4.dp),
                ) {
                    items(themeChips, key = { it.key }) { chip ->
                        ThemeSwatchPill(
                            label = chip.label,
                            swatchFrom = chip.swatchFrom,
                            swatchTo = chip.swatchTo,
                            selected = chip.theme == aspectTheme,
                            onClick = { aspectTheme = chip.theme },
                        )
                    }
                }
            }
        }

        // Bare Borderless Toggle Rows (`ShareContent.tsx` exact parity with monochrome `NativeSwitch`)
        Column(modifier = Modifier.fillMaxWidth()) {
            if (supportsBasmallah) {
                ShareToggleRow(
                    label = resolvedStrings.showBasmallah,
                    checked = showBasmallah,
                    onCheckedChange = { showBasmallah = it },
                )
            }
            ShareToggleRow(
                label = resolvedStrings.showWatermark,
                checked = showWatermark,
                onCheckedChange = { showWatermark = it },
            )
            if (mode != ShareCardStudioMode.INLINE && content.translations.isNotEmpty()) {
                ShareToggleRow(
                    label = resolvedStrings.translation,
                    checked = showTranslations,
                    onCheckedChange = { showTranslations = it },
                )
            }
        }

        // 3 Monochrome Stacked Action Buttons (`ShareContent.tsx`: Feather image / type / link)
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // 1. Primary Monochrome: Share as Image (1080px PNG via FileProvider ACTION_SEND)
            ShareActionButton(
                label = resolvedStrings.shareAsImage,
                icon = FeatherImageIcon,
                isPrimary = true,
                enabled = !busy && !loading && !failed,
                busy = busy,
                onClick = {
                    if (busy) return@ShareActionButton
                    busy = true
                    statusMessage = null
                    val targetMode = mode
                    val targetInlineDark = inlineDarkMode
                    val targetAspectTheme = aspectTheme
                    val targetShowBasmallah = showBasmallah
                    val targetShowWatermark = showWatermark
                    val targetShowTranslations = showTranslations
                    val preferArabicUi = bayaanStrings.isRtl
                    val exportContent = effectiveContent
                    val exportStudioInput = studioInput
                    scope.launch {
                        val fullBitmap = withContext(renderDispatcher) {
                            val (effectiveScript, loadedTypefaces) = resolveScriptAndTypefacesOffMain(preferArabicUi)
                            renderCardWithHydrated(
                                hydratedContent = exportContent,
                                hydratedStudioInput = exportStudioInput,
                                exportFullRes = true,
                                targetMode = targetMode,
                                targetInlineDarkMode = targetInlineDark,
                                targetAspectTheme = targetAspectTheme,
                                targetShowBasmallah = targetShowBasmallah,
                                targetShowWatermark = targetShowWatermark,
                                targetShowTranslations = targetShowTranslations,
                                resolvedScript = effectiveScript,
                                loadedTypefaces = loadedTypefaces,
                            )
                        }
                        val nextStatus = if (fullBitmap == null) {
                            resolvedStrings.loadFailed
                        } else {
                            try {
                                val launchResult = if (targetMode == ShareCardStudioMode.INLINE) {
                                    exporter.shareStudioImage(
                                        bitmap = fullBitmap,
                                        chooserTitle = localizedHeaderRef,
                                    )
                                } else {
                                    exporter.share(
                                        bitmap = fullBitmap,
                                        chooserTitle = localizedHeaderRef,
                                    )
                                }
                                (launchResult as? ShareLaunchResult.Failed)?.let { err ->
                                    bayaanStrings.get(err.reasonKey, resolvedStrings.loadFailed)
                                }
                            } finally {
                                fullBitmap.recycle()
                            }
                        }
                        withContext(Dispatchers.Main.immediate) {
                            if (nextStatus != null) {
                                statusMessage = nextStatus
                            }
                            busy = false
                        }
                    }
                },
            )

            // 2. Secondary Monochrome: Share as Text (strictly Rust `shareFormatAsTextMessage`)
            ShareActionButton(
                label = resolvedStrings.shareAsText,
                icon = FeatherTypeIcon,
                isPrimary = false,
                enabled = !busy && isHydrated && studioInput.verses.any { it.text.isNotBlank() },
                busy = false,
                onClick = {
                    val rewayahSlug = if (rewayah == RewayahId.HAFS) null else rewayah.canonicalSlug
                    val formatted = planner.formatAsTextMessage(
                        verseTexts = listOf(RewayahVerseText.joinVerseTexts(studioInput.verses.map { it.text })),
                        translation = studioInput.translation,
                        verseRef = studioInput.verseRefText,
                        rewayahSlug = rewayahSlug,
                        rewayahShortLabel = rewayahShortLabel,
                    )
                    val res = exporter.shareText(
                        message = formatted,
                        subject = localizedHeaderRef,
                        chooserTitle = resolvedStrings.shareAsText,
                    )
                    when (res) {
                        is ShareLaunchResult.Failed ->
                            statusMessage = bayaanStrings.get(res.reasonKey, resolvedStrings.loadFailed)
                        else -> onClose?.invoke()
                    }
                },
            )

            // 3. Secondary Monochrome: Share Link (strictly Rust `shareAnchorUrl` / `shareVerseUrl`)
            ShareActionButton(
                label = resolvedStrings.shareLink,
                icon = FeatherLinkIcon,
                isPrimary = false,
                enabled = !busy && isHydrated && studioInput.verses.isNotEmpty(),
                busy = false,
                onClick = {
                    val rewayahSlug = if (rewayah == RewayahId.HAFS) null else rewayah.canonicalSlug
                    val isLight = isLightShareTheme()
                    val url = studioInput.anchorKey?.let { key ->
                        planner.anchorUrl(
                            anchorKey = key,
                            isLightTheme = isLight,
                            rewayahSlug = rewayahSlug,
                        )
                    } ?: planner.verseUrl(
                        surah = studioInput.linkSurah,
                        ayah = studioInput.linkAyah,
                        isLightTheme = isLight,
                        rewayahSlug = rewayahSlug,
                    )
                    val citation = planner.formatQuranTextCitation(
                        verseRef = studioInput.linkRefText,
                        rewayahSlug = rewayahSlug,
                        rewayahShortLabel = rewayahShortLabel,
                    )
                    val res = exporter.shareLink(
                        url = url,
                        citation = citation,
                        chooserTitle = resolvedStrings.shareLink,
                    )
                    when (res) {
                        is ShareLaunchResult.Failed ->
                            statusMessage = bayaanStrings.get(res.reasonKey, resolvedStrings.loadFailed)
                        else -> onClose?.invoke()
                    }
                },
            )
        }

        statusMessage?.let { msg ->
            Text(
                text = msg,
                style = type.style(12f, FontWeight.Medium),
                color = colors.error,
                modifier = Modifier.padding(top = 2.dp),
            )
        }
    }
}

private fun formatLocalizedShareRef(
    strings: BayaanStrings,
    surahName: String,
    surahNumber: Int,
    ayahStart: Int,
    ayahEnd: Int,
): String {
    val s = strings.formatNumber(surahNumber)
    val a1 = strings.formatNumber(ayahStart)
    val range = if (ayahEnd > ayahStart) {
        "$s:$a1–${strings.formatNumber(ayahEnd)}"
    } else {
        "$s:$a1"
    }
    val cleanName = surahName.trim()
    return if (cleanName.isNotEmpty()) "$cleanName $range" else range
}

/**
 * Convenience Compose host connecting [StudioShareCardPresenter] into `LocalShareCardPresenter`
 * and automatically rendering [ShareCardSheet] whenever A2 `VerseActionsSheet` invokes
 * `ShareCardPresenter.presentShare(...)`.
 */
@Composable
fun ShareCardStudioHost(
    presenter: StudioShareCardPresenter,
    renderDispatcher: CoroutineDispatcher = Dispatchers.Default,
    content: @Composable () -> Unit,
) {
    val activeRequest by presenter.pendingRequest.collectAsState()

    DisposableEffect(presenter) {
        // Attach a no-op callback so `presentShare` routes into `pendingRequest` StateFlow.
        presenter.attachStudioHost { /* observed via pendingRequest */ }
        onDispose { presenter.attachStudioHost(null) }
    }

    CompositionLocalProvider(LocalShareCardPresenter provides presenter) {
        content()
        val req = activeRequest
        if (req != null) {
            val resolvedEngine = remember(presenter) { presenter.resolveEngine() }
            ShareCardSheet(
                content = req.toShareCardContent(),
                onDismiss = { presenter.dismissPendingRequest() },
                initialTheme = ShareCardTheme.Reading(req.readingThemeId),
                rewayah = req.rewayah,
                script = null,
                engine = resolvedEngine,
                renderDispatcher = renderDispatcher,
            )
        }
    }
}

@Composable
private fun ShareActionButton(
    label: String,
    icon: ImageVector,
    isPrimary: Boolean,
    enabled: Boolean,
    busy: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val view = LocalView.current
    val shape = RoundedCornerShape(12.dp)
    val bgColor = if (isPrimary) colors.text(0.08f) else colors.text(0.04f)
    val borderColor = if (isPrimary) colors.text(0.10f) else colors.text(0.06f)
    val textColor = if (isPrimary) colors.text else colors.text(0.70f)

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 46.dp)
            .alpha(if (enabled) 1f else 0.45f)
            .clip(shape)
            .background(bgColor, shape)
            .border(1.dp, borderColor, shape)
            .clickable(enabled = enabled, role = Role.Button) {
                view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                onClick()
            }
            .padding(horizontal = 16.dp, vertical = 13.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (busy) {
            CircularProgressIndicator(
                color = colors.text,
                strokeWidth = 2.dp,
                modifier = Modifier.size(16.dp),
            )
        } else {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.size(16.dp),
            )
        }
        Text(
            text = label,
            style = type.style(15f, FontWeight.SemiBold),
            color = textColor,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun StudioFormatChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(10.dp)
    val bg = if (selected) colors.text else colors.text(0.06f)
    val fg = if (selected) colors.background else colors.text
    Box(
        modifier = modifier
            .height(34.dp)
            .clip(shape)
            .background(bg, shape)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = type.style(13f, FontWeight.SemiBold),
            color = fg,
            maxLines = 1,
        )
    }
}

@Composable
private fun ThemeSwatchPill(
    label: String,
    swatchFrom: Int,
    swatchTo: Int,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(12.dp)
    val borderColor = if (selected) colors.text(0.25f) else colors.text(0.08f)
    val bgColor = if (selected) colors.text(0.12f) else colors.text(0.04f)

    Row(
        modifier = modifier
            .height(36.dp)
            .clip(shape)
            .background(bgColor, shape)
            .border(1.dp, borderColor, shape)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier
                .size(16.dp)
                .clip(CircleShape)
                .background(
                    brush = Brush.linearGradient(
                        listOf(Color(swatchFrom), Color(swatchTo)),
                    ),
                )
                .border(0.75.dp, colors.text(0.25f), CircleShape),
        )
        Text(
            text = label,
            style = type.style(13f, if (selected) FontWeight.SemiBold else FontWeight.Medium),
            color = colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
internal fun ShareToggleRow(
    label: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange)
            .heightIn(min = 48.dp)
            .padding(horizontal = 2.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = label,
            style = type.style(14f, FontWeight.Medium),
            color = colors.text,
            modifier = Modifier.weight(1f),
        )
        Switch(
            checked = checked,
            onCheckedChange = null,
            modifier = Modifier.scale(0.8f),
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = colors.text(0.65f),
                checkedBorderColor = Color.Transparent,
                uncheckedThumbColor = colors.text(0.45f),
                uncheckedTrackColor = colors.text(0.10f),
                uncheckedBorderColor = colors.text(0.45f),
            ),
        )
    }
}

/** Exact Feather `image` SVG icon matching `ShareContent.tsx` Share as Image button. */
private val FeatherImageIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherImageIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(5f, 3f)
            horizontalLineTo(19f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 21f, 5f)
            verticalLineTo(19f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 19f, 21f)
            horizontalLineTo(5f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 3f, 19f)
            verticalLineTo(5f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, 5f, 3f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(10f, 8.5f)
            arcTo(1.5f, 1.5f, 0f, isMoreThanHalf = true, isPositiveArc = true, 7f, 8.5f)
            arcTo(1.5f, 1.5f, 0f, isMoreThanHalf = true, isPositiveArc = true, 10f, 8.5f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(21f, 15f)
            lineTo(16f, 10f)
            lineTo(5f, 21f)
        }
    }.build()
}

/** Exact Feather `type` SVG icon matching `ShareContent.tsx` Share as Text button. */
private val FeatherTypeIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherTypeIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(4f, 7f)
            verticalLineTo(4f)
            horizontalLineTo(20f)
            verticalLineTo(7f)
            moveTo(9f, 20f)
            horizontalLineTo(15f)
            moveTo(12f, 4f)
            verticalLineTo(20f)
        }
    }.build()
}

/** Exact Feather `link` SVG icon matching `ShareContent.tsx` Share Link button. */
private val FeatherLinkIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherLinkIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(10f, 13f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 17.54f, 13.54f)
            lineTo(20.54f, 10.54f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 13.47f, 3.47f)
            lineTo(11.75f, 5.18f)
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(14f, 11f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 6.46f, 10.46f)
            lineTo(3.46f, 13.46f)
            arcTo(5f, 5f, 0f, isMoreThanHalf = false, isPositiveArc = false, 10.53f, 20.53f)
            lineTo(12.24f, 18.82f)
        }
    }.build()
}
