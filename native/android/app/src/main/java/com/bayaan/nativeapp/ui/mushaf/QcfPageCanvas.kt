package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface as AndroidTypeface
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiQcfLineType
import com.bayaan.core.ffi.FfiQcfPage
import com.bayaan.core.ffi.FfiQcfPlacedLine
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.QcfFontVariant
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlin.math.abs
import kotlin.math.max
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Visual hit fallback emitted alongside `(dpX, dpY)` when long-pressing a QCF V4 page. */
@Immutable
data class QcfLongPressHit(
    val wordId: Long,
    val verseKey: VerseKey,
    val wordPosition: Int,
    val lineNumber: Int,
)

@Immutable
private sealed interface QcfRenderState {
    @Immutable data object Loading : QcfRenderState
    @Immutable data class Ready(val prepared: PreparedQcfPage) : QcfRenderState
    @Immutable data class Failed(val message: String) : QcfRenderState
}

/**
 * Off-main QCF 1440 (`qcf_v2`) COLR/CPAL Mushaf page renderer driven directly by Rust
 * `layoutQcfPageFromFontFile` / `layoutQcfPageByNumber`, `patchQcfFontVariant`, and
 * `qcfRecordTypefaceLoaded` (24-typeface LRU).
 *
 * - **ZERO UniFFI calls or allocations inside `Canvas.onDraw`.**
 * - Supports all 3 Rust-patched COLR/CPAL variants: `v4` (Tajweed light), `v4-dark` (Tajweed dark),
 *   and `v4-mono` (stripped COLR/CPAL for monochrome ink and Allah/Rabb divine-name tinting).
 * - Renders an exact themed offline-retry placeholder if the page font is not yet downloaded.
 * - Exact Android `origin/develop` gestures: single tap -> `onToggleImmersive()`; 400 ms
 *   long-press (`maxDistance = 20dp`) -> `onLongPressQcf(dpX, dpY, fallbackHit)`.
 */
@Composable
fun QcfPageCanvas(
    pageNumber: Int,
    repository: BayaanRepository,
    decorations: FfiPageDecorations?,
    basmalaText: String,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    allahNameHighlightEnabled: Boolean,
    allahNameColor: Color?,
    annotations: MushafPageAnnotations,
    activePlayingVerses: Set<VerseKey>,
    searchHighlightedVerse: VerseKey?,
    searchHighlightedWordPosition: Int?,
    arabicTextWeight: MushafTextWeight,
    onToggleImmersive: () -> Unit,
    onLongPressQcf: (dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    centerOpeningPages: Boolean = true,
) {
    val allahHighlightedWordKeys = annotations.allahHighlightedWordKeys
    val themeZebraVerses = annotations.themeZebraVerses
    val bookmarkedVerses = annotations.bookmarkedVerses
    val highlightsByVerse = annotations.highlightsByVerse
    val selectedVerseKeys = annotations.selectedVerseKeys
    val selectedWordIds = annotations.selectedWordIds
    val context = LocalContext.current
    val appContext = remember(context) { context.applicationContext ?: context }
    val view = LocalView.current
    val density = LocalDensity.current.density
    val strings = LocalBayaanStrings.current

    val primaryVariant = remember(tajweedEnabled, themeSpec.isDark) {
        QcfFontVariant.resolve(tajweedEnabled = tajweedEnabled, isDark = themeSpec.isDark)
    }
    val needMonoOverlay = remember(primaryVariant, allahNameHighlightEnabled, allahHighlightedWordKeys) {
        primaryVariant != QcfFontVariant.V4_MONO &&
            allahNameHighlightEnabled &&
            allahHighlightedWordKeys.isNotEmpty()
    }

    val ornamentTypeface = remember(context) { MushafFontLoader.loadSurahOrnamentTypeface(context) }
    val calligraphyTypeface = remember(context) { MushafFontLoader.loadSurahCalligraphyTypeface(context) }
    val basmalaTypeface = remember(context) { MushafFontLoader.loadBasmalaTypeface(context) }

    // Reusable zero-allocation Paint & Rect scratch instances
    val qcfPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textAlign = Paint.Align.LEFT
        }
    }
    val basmalaPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textAlign = Paint.Align.CENTER
            fontFeatureSettings = "'basm' 1"
        }
    }
    val fillPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    }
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

    val defaultTextArgb = themeSpec.text.toArgb()
    val dividerArgb = themeSpec.text.copy(alpha = 0.68f).toArgb()
    val calligraphyColorFilter = remember(defaultTextArgb) {
        PorterDuffColorFilter(defaultTextArgb, PorterDuff.Mode.SRC_IN)
    }
    val allahArgb = allahNameColor?.toArgb()
    val themeZebraArgb = themeSpec.themeZebraFill.toArgb()
    val bookmarkArgb = MushafVisualTokens.BookmarkTint.toArgb()
    val activeVerseArgb = themeSpec.activeVerseFill.toArgb()
    val searchFlashArgb = themeSpec.searchFlashFill.toArgb()
    val selectedVerseArgb = themeSpec.selectedVerseFill.toArgb()

    // Pre-resolve highlight colors outside Canvas.onDraw (zero per-frame string allocations)
    val resolvedHighlightColors = remember(highlightsByVerse) {
        if (highlightsByVerse.isEmpty()) {
            emptyMap()
        } else {
            buildMap<VerseKey, Int>(highlightsByVerse.size) {
                for ((vk, hl) in highlightsByVerse) {
                    if (hl.colorHex.isNotBlank()) {
                        put(vk, MushafVisualTokens.resolveHighlightTint(hl.colorHex).toArgb())
                    }
                }
            }
        }
    }

    val bannersByLine = remember(decorations) {
        decorations?.surahBanners?.associateBy { it.lineNumber.toInt() }.orEmpty()
    }
    val bannersBySurah = remember(decorations) {
        decorations?.surahBanners?.associateBy { it.surahNumber.toInt() }.orEmpty()
    }

    var retryNonce by remember(pageNumber) { mutableIntStateOf(0) }
    var renderState by remember(pageNumber, primaryVariant) {
        mutableStateOf<QcfRenderState>(QcfRenderState.Loading)
    }

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val widthDp = maxWidth.value.coerceAtLeast(1f)
        val heightDp = maxHeight.value.coerceAtLeast(1f)
        val padHDp = 8f
        val padTopDp = 6f
        val padBottomDp = 6f
        val contentWidthDp = (widthDp - padHDp * 2f).coerceAtLeast(1f)
        val contentHeightDp = (heightDp - padTopDp - padBottomDp).coerceAtLeast(1f)
        val baseLineHeightDp = contentHeightDp / 15f

        val qWidthDp = contentWidthDp.toInt().coerceAtLeast(120)
        val qHeightDp = contentHeightDp.toInt().coerceAtLeast(200)

        // Strictly off-main QCF font load, Rust sfnt COLR/CPAL patching & em-based layout
        LaunchedEffect(
            pageNumber,
            primaryVariant,
            needMonoOverlay,
            qWidthDp,
            qHeightDp,
            density,
            centerOpeningPages,
            retryNonce,
        ) {
            renderState = QcfRenderState.Loading
            try {
                val loadResult = MushafFontLoader.loadQcfPageTypefaces(
                    context = appContext,
                    repository = repository,
                    pageNumber = pageNumber,
                    primaryVariant = primaryVariant,
                    needMonoOverlay = needMonoOverlay,
                )
                when (loadResult) {
                    is QcfFontLoadResult.OfflineOrFailed -> {
                        renderState = QcfRenderState.Failed(loadResult.reason)
                    }
                    is QcfFontLoadResult.Ready -> {
                        MushafFontLoader.prefetchQcfNeighbors(appContext, repository, pageNumber)
                        val prepared = withContext(Dispatchers.Default) {
                            val qcfPage = repository.qcfGetPage(pageNumber) ?: return@withContext null
                            var placed = repository.layoutQcfPageFromFontFile(
                                pageNumber = pageNumber,
                                fontPath = loadResult.primary.localFontPath,
                                contentWidth = contentWidthDp,
                                contentHeight = contentHeightDp,
                                contentMarginLeft = padHDp,
                                paddingTop = padTopDp,
                                baseLineHeight = baseLineHeightDp,
                                centerOpeningPages = centerOpeningPages,
                            )
                            if (placed.isEmpty()) {
                                val bytes = runCatching { File(loadResult.primary.localFontPath).readBytes() }
                                    .getOrNull()
                                placed = repository.layoutQcfPageByNumber(
                                    pageNumber = pageNumber,
                                    fontTtfBytes = bytes,
                                    contentWidth = contentWidthDp,
                                    contentHeight = contentHeightDp,
                                    contentMarginLeft = padHDp,
                                    paddingTop = padTopDp,
                                    baseLineHeight = baseLineHeightDp,
                                    centerOpeningPages = centerOpeningPages,
                                )
                            }
                            if (placed.isEmpty()) return@withContext null
                            prepareQcfPage(
                                qcfPage = qcfPage,
                                placedLines = placed,
                                contentLeftPx = padHDp * density,
                                contentWidthPx = contentWidthDp * density,
                                density = density,
                                primaryTypeface = loadResult.primary.typeface,
                                monoTypeface = loadResult.mono?.typeface ?: loadResult.primary.typeface,
                            )
                        }
                        renderState = if (prepared != null) {
                            QcfRenderState.Ready(prepared)
                        } else {
                            QcfRenderState.Failed("QCF page layout unavailable")
                        }
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                renderState = QcfRenderState.Failed(err.message ?: "Unable to load QCF page")
            }
        }

        val highlightRadiusPx = 4f * density
        val highlightPadXPx = 2f * density
        val strokeWidthPx = arabicTextWeight.strokeDp * density
        val isColorColrFont = primaryVariant != QcfFontVariant.V4_MONO
        val boldOffsetPx = strokeWidthPx * 0.55f
        val a11yDescription = remember(pageNumber, decorations) {
            val surah = decorations?.primarySurahNameEn ?: decorations?.primarySurahNameAr.orEmpty()
            if (surah.isNotBlank()) "Mushaf page $pageNumber, $surah" else "Mushaf page $pageNumber"
        }

        when (val state = renderState) {
            QcfRenderState.Loading -> {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .mushafAndroidGestures(
                            gestureKey = "qcf_loading_$pageNumber",
                            onSingleTap = onToggleImmersive,
                            onLongPressAt = { onLongPressNotReady() },
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(28.dp),
                        strokeWidth = 2.5.dp,
                        color = themeSpec.text.copy(alpha = 0.35f),
                    )
                }
            }

            is QcfRenderState.Failed -> {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .mushafAndroidGestures(
                            gestureKey = "qcf_failed_${pageNumber}_$retryNonce",
                            onSingleTap = onToggleImmersive,
                            onLongPressAt = { onLongPressNotReady() },
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                        modifier = Modifier.padding(horizontal = 32.dp),
                    ) {
                        Text(
                            text = strings.get(
                                "reader:mushaf.pageLoadFailed",
                                fallback = "Unable to load page",
                            ),
                            color = themeSpec.text.copy(alpha = 0.78f),
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Medium,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = strings.get(
                                "sheets:options.downloadOfflineHint",
                                fallback = "You're offline. Connect to the internet and try again.",
                            ),
                            color = themeSpec.textSecondary.copy(alpha = 0.75f),
                            fontSize = 13.sp,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(modifier = Modifier.height(16.dp))
                        OutlinedButton(
                            onClick = { retryNonce += 1 },
                            shape = RoundedCornerShape(10.dp),
                            border = BorderStroke(1.dp, themeSpec.text.copy(alpha = 0.25f)),
                            colors = ButtonDefaults.outlinedButtonColors(
                                contentColor = themeSpec.text,
                            ),
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Refresh,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp),
                            )
                            Spacer(modifier = Modifier.size(6.dp))
                            Text(
                                text = strings.get("common:actions.retry", fallback = "Retry"),
                                fontSize = 14.sp,
                                fontWeight = FontWeight.Medium,
                            )
                        }
                    }
                }
            }

            is QcfRenderState.Ready -> {
                val prepared = state.prepared
                // Precompute Surah header ornament/calligraphy bounds & Basmala baselines ONCE off-draw
                // so 120 Hz QCF Canvas.onDraw performs zero JNI glyph/font measurements.
                val preparedSurahBanners = remember(
                    prepared,
                    bannersByLine,
                    bannersBySurah,
                    density,
                    ornamentTypeface,
                    calligraphyTypeface,
                    basmalaTypeface,
                ) {
                    Array(prepared.lines.size) { idx ->
                        val line = prepared.lines[idx]
                        if (line.lineType != FfiQcfLineType.SURAH_NAME) {
                            null
                        } else {
                            val surahNum = line.surahNumber ?: 1
                            val banner = bannersByLine[line.lineNumber] ?: bannersBySurah[surahNum]
                            prepareSurahHeaderBanner(
                                banner = banner,
                                yTopPx = line.yTopPx,
                                lineHeightPx = line.heightPx,
                                xOriginPx = prepared.contentLeftPx,
                                pageWidthPx = prepared.contentWidthPx,
                                hasLineAbove = line.lineNumber > 1,
                                density = density,
                                ornamentTypeface = ornamentTypeface,
                                calligraphyTypeface = calligraphyTypeface,
                                fallbackArabicTypeface = basmalaTypeface,
                                ornamentPaint = ornamentPaint,
                                calligraphyPaint = calligraphyPaint,
                                scratchRect = scratchRect,
                                scratchFontMetrics = scratchFontMetrics,
                            )
                        }
                    }
                }
                val preparedBasmalaMetrics = remember(prepared, basmalaTypeface, density) {
                    val resolvedTypeface = basmalaTypeface ?: AndroidTypeface.SERIF
                    val sizes = FloatArray(prepared.lines.size)
                    val baselines = FloatArray(prepared.lines.size)
                    basmalaPaint.typeface = resolvedTypeface
                    for (idx in prepared.lines.indices) {
                        val line = prepared.lines[idx]
                        if (line.lineType == FfiQcfLineType.BASMALLAH) {
                            val textSize = (line.heightPx * 0.56f).coerceIn(16f * density, 28f * density)
                            basmalaPaint.textSize = textSize
                            basmalaPaint.getFontMetrics(scratchFontMetrics)
                            sizes[idx] = textSize
                            baselines[idx] = line.yTopPx +
                                (line.heightPx - (scratchFontMetrics.ascent + scratchFontMetrics.descent)) * 0.5f
                        }
                    }
                    sizes to baselines
                }
                val basmalaSizes = preparedBasmalaMetrics.first
                val basmalaBaselines = preparedBasmalaMetrics.second
                val resolvedBasmalaTypeface = basmalaTypeface ?: AndroidTypeface.SERIF
                Canvas(
                    modifier = Modifier
                        .fillMaxSize()
                        .semantics { contentDescription = a11yDescription }
                        .mushafAndroidGestures(
                            key1 = pageNumber,
                            key2 = prepared,
                            key3 = primaryVariant,
                            onSingleTap = onToggleImmersive,
                            onLongPressAt = { offsetPx ->
                                val dpX = offsetPx.x / density
                                val dpY = offsetPx.y / density
                                val fallback = hitTestPreparedQcfPage(prepared, offsetPx)
                                if (fallback != null) {
                                    view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                                }
                                onLongPressQcf(dpX, dpY, fallback)
                            },
                        ),
                ) {
                    drawIntoCanvas { composeCanvas ->
                        val canvas = composeCanvas.nativeCanvas

                        // 1. Continuous merged per-line highlight bands (r = 4dp; zero per-frame allocs)
                        for (i in prepared.lines.indices) {
                            val line = prepared.lines[i]
                            if (line.lineType != FfiQcfLineType.AYAH) continue
                            val words = line.words
                            if (words.isEmpty()) continue
                            val bandTop = line.yTopPx + line.heightPx * 0.10f
                            val bandBottom = bandTop + line.heightPx * 0.80f

                            // Layer 0: Theme zebra alternation (text @ 12%)
                            if (themeZebraVerses.isNotEmpty()) {
                                drawMergedQcfBands(
                                    canvas = canvas,
                                    words = words,
                                    bandTop = bandTop,
                                    bandBottom = bandBottom,
                                    padXPx = highlightPadXPx,
                                    minWidthPx = 6f * density,
                                    radiusPx = highlightRadiusPx,
                                    fillPaint = fillPaint,
                                    scratchRectF = scratchRectF,
                                ) { w ->
                                    if (themeZebraVerses.contains(w.verseKey)) themeZebraArgb else 0
                                }
                            }

                            // Layer 0.5 & 1: User highlight (@ 30%) OR Bookmark Teal (#40BEBE @ 34%)
                            if (resolvedHighlightColors.isNotEmpty() || bookmarkedVerses.isNotEmpty()) {
                                drawMergedQcfBands(
                                    canvas = canvas,
                                    words = words,
                                    bandTop = bandTop,
                                    bandBottom = bandBottom,
                                    padXPx = highlightPadXPx,
                                    minWidthPx = 6f * density,
                                    radiusPx = highlightRadiusPx,
                                    fillPaint = fillPaint,
                                    scratchRectF = scratchRectF,
                                ) { w ->
                                    resolvedHighlightColors[w.verseKey]
                                        ?: if (bookmarkedVerses.contains(w.verseKey)) bookmarkArgb else 0
                                }
                            }

                            // Layer 2: Active playback verse band (uniform monochrome — no per-word karaoke box)
                            if (activePlayingVerses.isNotEmpty()) {
                                drawMergedQcfBands(
                                    canvas = canvas,
                                    words = words,
                                    bandTop = bandTop,
                                    bandBottom = bandBottom,
                                    padXPx = highlightPadXPx,
                                    minWidthPx = 6f * density,
                                    radiusPx = highlightRadiusPx,
                                    fillPaint = fillPaint,
                                    scratchRectF = scratchRectF,
                                ) { w ->
                                    if (w.verseKey in activePlayingVerses) activeVerseArgb else 0
                                }
                            }

                            // Layer 2c: Search jump flash
                            if (searchHighlightedVerse != null) {
                                drawMergedQcfBands(
                                    canvas = canvas,
                                    words = words,
                                    bandTop = bandTop,
                                    bandBottom = bandBottom,
                                    padXPx = highlightPadXPx,
                                    minWidthPx = 6f * density,
                                    radiusPx = highlightRadiusPx,
                                    fillPaint = fillPaint,
                                    scratchRectF = scratchRectF,
                                ) { w ->
                                    if (w.verseKey == searchHighlightedVerse &&
                                        (searchHighlightedWordPosition == null || searchHighlightedWordPosition == w.position)
                                    ) {
                                        searchFlashArgb
                                    } else {
                                        0
                                    }
                                }
                            }

                            // Layer 3: Selected verse-unit tint
                            if (selectedWordIds.isNotEmpty() || selectedVerseKeys.isNotEmpty()) {
                                drawMergedQcfBands(
                                    canvas = canvas,
                                    words = words,
                                    bandTop = bandTop,
                                    bandBottom = bandBottom,
                                    padXPx = highlightPadXPx,
                                    minWidthPx = 6f * density,
                                    radiusPx = highlightRadiusPx,
                                    fillPaint = fillPaint,
                                    scratchRectF = scratchRectF,
                                ) { w ->
                                    val selected = if (selectedWordIds.isNotEmpty()) {
                                        selectedWordIds.contains(w.wordId)
                                    } else {
                                        selectedVerseKeys.contains(w.verseKey)
                                    }
                                    if (selected) selectedVerseArgb else 0
                                }
                            }
                        }

                        // 2. Foreground lines: Surah banner, Basmala ('basm' 1), or QCF COLR/CPAL words
                        for (i in prepared.lines.indices) {
                            val line = prepared.lines[i]
                            when (line.lineType) {
                                FfiQcfLineType.SURAH_NAME -> {
                                    val preparedBanner = preparedSurahBanners.getOrNull(i)
                                    if (preparedBanner != null) {
                                        drawPreparedSurahHeaderBanner(
                                            canvas = canvas,
                                            prepared = preparedBanner,
                                            dividerArgb = dividerArgb,
                                            nameArgb = defaultTextArgb,
                                            calligraphyColorFilter = calligraphyColorFilter,
                                            ornamentPaint = ornamentPaint,
                                            calligraphyPaint = calligraphyPaint,
                                            scratchRectF = scratchRectF,
                                        )
                                    }
                                }

                                FfiQcfLineType.BASMALLAH -> {
                                    if (basmalaText.isNotEmpty()) {
                                        basmalaPaint.typeface = resolvedBasmalaTypeface
                                        basmalaPaint.color = defaultTextArgb
                                        basmalaPaint.textSize = basmalaSizes[i]
                                        canvas.drawText(
                                            basmalaText,
                                            prepared.contentLeftPx + prepared.contentWidthPx * 0.5f,
                                            basmalaBaselines[i],
                                            basmalaPaint,
                                        )
                                    }
                                }

                                FfiQcfLineType.AYAH -> {
                                    qcfPaint.textSize = line.fontSizePx
                                    val words = line.words
                                    for (wIdx in words.indices) {
                                        val word = words[wIdx]
                                        val glyph = word.glyph
                                        if (glyph.isEmpty()) continue
                                        val tintAllah = allahNameHighlightEnabled &&
                                            allahArgb != null &&
                                            allahHighlightedWordKeys.contains(word.wordKey)
                                        val useMono = tintAllah || !isColorColrFont
                                        if (tintAllah) {
                                            qcfPaint.typeface = prepared.monoTypeface
                                            qcfPaint.color = allahArgb!!
                                        } else {
                                            qcfPaint.typeface = prepared.primaryTypeface
                                            qcfPaint.color = defaultTextArgb
                                        }
                                        // Use FILL_AND_STROKE only on monochrome glyph outlines; use clean
                                        // double-pass boldOffset on COLR/CPAL color glyphs (develop-ref parity).
                                        if (strokeWidthPx > 0f && useMono) {
                                            qcfPaint.style = Paint.Style.FILL_AND_STROKE
                                            qcfPaint.strokeWidth = strokeWidthPx
                                            qcfPaint.strokeJoin = Paint.Join.ROUND
                                        } else {
                                            qcfPaint.style = Paint.Style.FILL
                                        }
                                        canvas.drawTextRun(
                                            glyph,
                                            0,
                                            glyph.length,
                                            0,
                                            glyph.length,
                                            word.xPx,
                                            line.baselinePx,
                                            true,
                                            qcfPaint,
                                        )
                                        if (boldOffsetPx > 0f && !useMono) {
                                            canvas.drawTextRun(
                                                glyph,
                                                0,
                                                glyph.length,
                                                0,
                                                glyph.length,
                                                word.xPx + boldOffsetPx,
                                                line.baselinePx,
                                                true,
                                                qcfPaint,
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
    }
}

// ── Precomputed Off-Main QCF Draw Structures ──────────────────────────────────

@Immutable
private class PreparedQcfWord(
    val wordId: Long,
    val verseKey: VerseKey,
    val position: Int,
    val wordKey: String,
    val glyph: String,
    val isAyahEnd: Boolean,
    val xPx: Float,
    val widthPx: Float,
)

@Immutable
private class PreparedQcfLine(
    val lineNumber: Int,
    val lineType: FfiQcfLineType,
    val surahNumber: Int?,
    val yTopPx: Float,
    val heightPx: Float,
    val baselinePx: Float,
    val fontSizePx: Float,
    val words: List<PreparedQcfWord>,
)

@Immutable
private class PreparedQcfPage(
    val contentLeftPx: Float,
    val contentWidthPx: Float,
    val primaryTypeface: AndroidTypeface,
    val monoTypeface: AndroidTypeface,
    val lines: List<PreparedQcfLine>,
)

private fun prepareQcfPage(
    qcfPage: FfiQcfPage,
    placedLines: List<FfiQcfPlacedLine>,
    contentLeftPx: Float,
    contentWidthPx: Float,
    density: Float,
    primaryTypeface: AndroidTypeface,
    monoTypeface: AndroidTypeface,
): PreparedQcfPage {
    val linesOut = ArrayList<PreparedQcfLine>(placedLines.size)
    for (placed in placedLines) {
        val lineIdx = placed.lineIndex.toInt()
        val rawLine = qcfPage.lines.getOrNull(lineIdx)
        val rawWords = rawLine?.words.orEmpty()
        val wordsOut = ArrayList<PreparedQcfWord>(rawWords.size)
        val xs = placed.wordXs
        val widths = placed.wordWidths
        val count = minOf(rawWords.size, xs.size, widths.size)
        for (k in 0 until count) {
            val w = rawWords[k]
            val surah = w.surah.toInt()
            val ayah = w.ayah.toInt()
            val pos = w.position.toInt()
            wordsOut.add(
                PreparedQcfWord(
                    wordId = w.id.toLong(),
                    verseKey = VerseKey(surah = surah, ayah = ayah),
                    position = pos,
                    wordKey = "$surah:$ayah:$pos",
                    glyph = w.glyph,
                    isAyahEnd = w.isAyahEnd,
                    xPx = xs[k] * density,
                    widthPx = widths[k] * density,
                ),
            )
        }
        wordsOut.sortBy { it.xPx }
        linesOut.add(
            PreparedQcfLine(
                lineNumber = placed.lineNumber.toInt(),
                lineType = placed.lineType,
                surahNumber = placed.surahNumber?.toInt(),
                yTopPx = placed.yTop * density,
                heightPx = placed.height * density,
                baselinePx = placed.baseline * density,
                fontSizePx = max(10f, placed.fontSize) * density,
                words = wordsOut,
            ),
        )
    }
    return PreparedQcfPage(
        contentLeftPx = contentLeftPx,
        contentWidthPx = contentWidthPx,
        primaryTypeface = primaryTypeface,
        monoTypeface = monoTypeface,
        lines = linesOut,
    )
}

private inline fun drawMergedQcfBands(
    canvas: AndroidCanvas,
    words: List<PreparedQcfWord>,
    bandTop: Float,
    bandBottom: Float,
    padXPx: Float,
    minWidthPx: Float,
    radiusPx: Float,
    fillPaint: Paint,
    scratchRectF: RectF,
    colorForWord: (PreparedQcfWord) -> Int,
) {
    var hasRun = false
    var runColor = 0
    var runLeft = 0f
    var runRight = 0f
    for (i in words.indices) {
        val w = words[i]
        val c = colorForWord(w)
        if (c == 0) {
            if (hasRun) {
                fillPaint.color = runColor
                scratchRectF.set(runLeft, bandTop, runRight, bandBottom)
                canvas.drawRoundRect(scratchRectF, radiusPx, radiusPx, fillPaint)
                hasRun = false
            }
            continue
        }
        val wLeft = w.xPx - padXPx
        val wRight = max(wLeft + minWidthPx, w.xPx + w.widthPx + padXPx)
        if (hasRun && c == runColor) {
            runRight = max(runRight, wRight)
        } else {
            if (hasRun) {
                fillPaint.color = runColor
                scratchRectF.set(runLeft, bandTop, runRight, bandBottom)
                canvas.drawRoundRect(scratchRectF, radiusPx, radiusPx, fillPaint)
            }
            hasRun = true
            runColor = c
            runLeft = wLeft
            runRight = wRight
        }
    }
    if (hasRun) {
        fillPaint.color = runColor
        scratchRectF.set(runLeft, bandTop, runRight, bandBottom)
        canvas.drawRoundRect(scratchRectF, radiusPx, radiusPx, fillPaint)
    }
}

private fun hitTestPreparedQcfPage(
    page: PreparedQcfPage,
    tapPx: Offset,
): QcfLongPressHit? {
    val targetLine = page.lines.firstOrNull { line ->
        tapPx.y >= line.yTopPx && tapPx.y <= line.yTopPx + line.heightPx
    } ?: return null
    if (targetLine.lineType != FfiQcfLineType.AYAH || targetLine.words.isEmpty()) return null

    var best: PreparedQcfWord? = null
    var bestDist = Float.MAX_VALUE
    for (w in targetLine.words) {
        if (tapPx.x >= w.xPx - 6f && tapPx.x <= w.xPx + w.widthPx + 6f) {
            best = w
            break
        }
        val center = w.xPx + w.widthPx * 0.5f
        val dist = abs(tapPx.x - center)
        if (dist < bestDist) {
            bestDist = dist
            best = w
        }
    }
    val word = best ?: return null
    return QcfLongPressHit(
        wordId = word.wordId,
        verseKey = word.verseKey,
        wordPosition = word.position,
        lineNumber = targetLine.lineNumber,
    )
}
