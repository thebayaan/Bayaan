package com.bayaan.nativeapp.ui.share

import android.graphics.Bitmap
import android.graphics.Typeface
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.share.RustShareCardBridge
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
import com.bayaan.nativeapp.share.resolveLocalizedShareSurahName
import com.bayaan.nativeapp.share.toAppScript
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val ASPECT_PREVIEW_SCALE = 0.75f
private const val STUDIO_PREVIEW_WIDTH_PX = 1080f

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
    /** Off where the host has a header of its own, as the verse sheet's Share page. */
    showsHeader: Boolean = true,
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
        if (showsHeader) {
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
        }

        StudioCardPreview(
            mode = mode,
            inlineDarkMode = inlineDarkMode,
            lightStudioColors = lightStudioColors,
            darkStudioColors = darkStudioColors,
            previewBitmap = previewBitmap,
            loading = loading,
            failed = failed,
            localizedHeaderRef = localizedHeaderRef,
            studioInput = studioInput,
            rewayah = rewayah,
            rewayahShortLabel = rewayahShortLabel,
            resolvedStrings = resolvedStrings,
            bayaanStrings = bayaanStrings,
            colors = colors,
            type = type,
            onRetry = { attempt++ },
        )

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
