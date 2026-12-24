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
import androidx.compose.runtime.rememberUpdatedState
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
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.study.isAllahNameWord
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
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
    /** @property decorations the page data there was when the load began */
    @Immutable data class Failed(val message: String, val decorations: FfiPageDecorations?) : QcfRenderState
}

/**
 * Off-main QCF 1440 (`qcf_v2`) COLR/CPAL Mushaf page renderer driven directly by Rust
 * `layoutQcfPageFromFontFile` / `layoutQcfPageByNumber`, `patchQcfFontVariant`, and
 * `qcfRecordTypefaceLoaded` (24-typeface LRU).
 *
 * - **ZERO UniFFI calls or allocations inside `Canvas.onDraw`.**
 * - Supports all 3 Rust-patched COLR/CPAL variants: `v4` (Tajweed light), `v4-dark` (Tajweed dark),
 *   and `v4-mono` (stripped COLR/CPAL for monochrome ink and Allah/Rabb divine-name tinting).
 * - Renders a themed error with a retry when the page font cannot be loaded.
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
    /** The words of [searchHighlightedVerse] to flash; empty: all of it. */
    searchHighlightedWordPositions: Set<Int>,
    arabicTextWeight: MushafTextWeight,
    onToggleImmersive: () -> Unit,
    onLongPressQcf: (dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    centerOpeningPages: Boolean = true,
    /** One page of the vertical scroll: the lines fill the canvas from its top. */
    continuous: Boolean = false,
    recitation: MushafRecitationOverlayState = MushafRecitationOverlayState.Dormant,
    onRecitationMarkTap: (MushafRecitationWordMark) -> Unit = {},
) {
    val allahHighlightedWordKeys = annotations.allahHighlightedWordKeys
    val themeZebraVerses = annotations.themeZebraVerses
    val bookmarkedVerses = annotations.bookmarkedVerses
    val highlightsByVerse = annotations.highlightsByVerse
    val unitMarks = annotations.unitMarks
    val selectedVerseKeys = annotations.selectedVerseKeys
    val selectedWordIds = annotations.selectedWordIds
    val playingWordIds = annotations.playingWordIds
    val flashWordIds = annotations.flashWordIds
    val playingBasmalaSurah = annotations.playingBasmalaSurah
    val context = LocalContext.current
    val appContext = remember(context) { context.applicationContext ?: context }
    val view = LocalView.current
    val density = LocalDensity.current.density
    val strings = LocalBayaanStrings.current
    // Mushaf 1440 is drawn for Hafs only.
    val pageRecitation = rememberPageRecitation(recitation, RewayahId.HAFS, themeSpec)

    val primaryVariant = remember(tajweedEnabled, themeSpec.isDark) {
        QcfFontVariant.resolve(tajweedEnabled = tajweedEnabled, isDark = themeSpec.isDark)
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

    val unitHighlightColors = remember(unitMarks) {
        unitMarks?.highlightByWordId.orEmpty().mapValues { (_, highlight) ->
            MushafVisualTokens.resolveHighlightTint(highlight.colorHex).toArgb()
        }
    }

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
    // The mushaf's files may have arrived after the page failed; the view model then loads its data.
    val latestDecorations by rememberUpdatedState(decorations)
    LaunchedEffect(decorations, renderState) {
        val failed = renderState as? QcfRenderState.Failed ?: return@LaunchedEffect
        if (hasNewPageData(failed.decorations, decorations)) retryNonce += 1
    }
    val recitationInk = remember(renderState, pageRecitation) {
        val page = (renderState as? QcfRenderState.Ready)?.prepared
        if (page == null || pageRecitation == null) emptyMap() else recitationInkByWord(page, pageRecitation)
    }

    // The tajweed colours are in the font, so a word in its own colour is drawn from the plain
    // outlines. They load on their own: the page stays on screen in its first font meanwhile.
    val needsPlainFont = primaryVariant != QcfFontVariant.V4_MONO &&
        renderState is QcfRenderState.Ready &&
        ((allahNameHighlightEnabled && allahHighlightedWordKeys.isNotEmpty()) || recitationInk.values.any { it != 0 })
    var plainTypeface by remember(pageNumber) { mutableStateOf<AndroidTypeface?>(null) }
    LaunchedEffect(pageNumber, needsPlainFont) {
        if (!needsPlainFont || plainTypeface != null) return@LaunchedEffect
        plainTypeface = try {
            val loaded = MushafFontLoader.loadQcfPageTypefaces(
                context = appContext,
                repository = repository,
                pageNumber = pageNumber,
                primaryVariant = QcfFontVariant.V4_MONO,
                needMonoOverlay = false,
            )
            (loaded as? QcfFontLoadResult.Ready)?.primary?.typeface
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
    }

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val widthDp = maxWidth.value.coerceAtLeast(1f)
        val heightDp = maxHeight.value.coerceAtLeast(1f)
        val box = qcfContentBox(widthDp)
        val padHDp = box.leftDp
        val padTopDp = if (continuous) 0f else MUSHAF_CANVAS_PAD_V_DP
        val padBottomDp = if (continuous) 0f else MUSHAF_CANVAS_PAD_V_DP
        val contentWidthDp = box.widthDp
        val contentHeightDp = (heightDp - padTopDp - padBottomDp).coerceAtLeast(1f)
        val baseLineHeightDp = contentHeightDp / (if (continuous) mushafLineCount(pageNumber) else LINES_PER_PAGE)

        val qWidthDp = contentWidthDp.toInt().coerceAtLeast(120)
        val qHeightDp = contentHeightDp.toInt().coerceAtLeast(200)

        // Strictly off-main QCF font load, Rust sfnt COLR/CPAL patching & em-based layout
        LaunchedEffect(
            pageNumber,
            primaryVariant,
            qWidthDp,
            qHeightDp,
            density,
            centerOpeningPages,
            retryNonce,
        ) {
            renderState = QcfRenderState.Loading
            val loadedWith = latestDecorations
            try {
                val loadResult = MushafFontLoader.loadQcfPageTypefaces(
                    context = appContext,
                    repository = repository,
                    pageNumber = pageNumber,
                    primaryVariant = primaryVariant,
                    needMonoOverlay = false,
                )
                when (loadResult) {
                    is QcfFontLoadResult.OfflineOrFailed -> {
                        renderState = QcfRenderState.Failed(loadResult.reason, loadedWith)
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
                                lineLeftPx = MUSHAF_CANVAS_PAD_H_DP * density,
                                lineWidthPx = box.lineWidthDp * density,
                                density = density,
                                primaryTypeface = loadResult.primary.typeface,
                            )
                        }
                        renderState = if (prepared != null) {
                            QcfRenderState.Ready(prepared)
                        } else {
                            QcfRenderState.Failed("QCF page layout unavailable", loadedWith)
                        }
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                renderState = QcfRenderState.Failed(err.message ?: "Unable to load QCF page", loadedWith)
            }
        }

        val highlightRadiusPx = 4f * density
        val isColorColrFont = primaryVariant != QcfFontVariant.V4_MONO
        val a11yDescription = remember(pageNumber, decorations, strings) {
            pageContentDescription(pageNumber, decorations, strings)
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
                                text = strings.get("common:actions.tryAgain", fallback = "Try again"),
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
                            prepareSurahHeaderBanner(
                                banner = line.surahNumber?.let { bannersBySurah[it] } ?: bannersByLine[line.lineNumber],
                                surahNumber = line.surahNumber,
                                yTopPx = line.yTopPx,
                                lineHeightPx = line.heightPx,
                                xOriginPx = prepared.lineLeftPx,
                                pageWidthPx = prepared.lineWidthPx,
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
                            // Sized from the content box the line sits in, margins included.
                            val textSize = prepared.lineWidthPx / QCF_LINE_WIDTH_RATIO * BASMALA_SIZE_TO_WIDTH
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
                val basmalaAllahSpan = remember(basmalaText, allahNameHighlightEnabled) {
                    if (allahNameHighlightEnabled) allahNameWord(basmalaText) else null
                }
                val hasVerseTints = selectedWordIds.isNotEmpty() ||
                    selectedVerseKeys.isNotEmpty() ||
                    activePlayingVerses.isNotEmpty() ||
                    playingWordIds.isNotEmpty() ||
                    resolvedHighlightColors.isNotEmpty() ||
                    bookmarkedVerses.isNotEmpty() ||
                    themeZebraVerses.isNotEmpty()
                Canvas(
                    modifier = Modifier
                        .fillMaxSize()
                        .semantics { contentDescription = a11yDescription }
                        .mushafAndroidGestures(
                            key1 = pageNumber,
                            key2 = prepared,
                            key3 = primaryVariant,
                            onSingleTap = onToggleImmersive,
                            onTapAt = { offsetPx ->
                                val mark = pageRecitation?.takeIf { it.hasMarks }
                                    ?.let { recitationMarkAt(prepared, offsetPx, it) }
                                if (mark != null) onRecitationMarkTap(mark)
                                mark != null
                            },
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
                            val band = highlightBand(line.yTopPx, line.heightPx, QCF_BAND_INSET)
                            val bandTop = band.start
                            val bandBottom = band.endInclusive
                            val highlightPadXPx = QCF_BAND_SIDE_PAD_EM * line.fontSizePx
                            if (line.lineType == FfiQcfLineType.BASMALLAH &&
                                playingBasmalaSurah != null &&
                                line.surahNumber == playingBasmalaSurah
                            ) {
                                fillPaint.color = activeVerseArgb
                                scratchRectF.set(
                                    prepared.lineLeftPx,
                                    bandTop,
                                    prepared.lineLeftPx + prepared.lineWidthPx,
                                    bandBottom,
                                )
                                canvas.drawRoundRect(scratchRectF, highlightRadiusPx, highlightRadiusPx, fillPaint)
                            }
                            if (line.lineType != FfiQcfLineType.AYAH) continue
                            val words = line.words
                            if (words.isEmpty()) continue

                            if (pageRecitation != null) {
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
                                    pageRecitation.recitedTintOf(w.verseKey)
                                }
                            }

                            // One tint per verse, as in MushafCanvas: they never add up.
                            if (hasVerseTints) {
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
                                    val isPlaying = if (playingWordIds.isNotEmpty()) {
                                        playingWordIds.contains(w.wordId)
                                    } else {
                                        w.verseKey in activePlayingVerses
                                    }
                                    val isSelected = if (selectedWordIds.isNotEmpty()) {
                                        selectedWordIds.contains(w.wordId)
                                    } else {
                                        selectedVerseKeys.contains(w.verseKey)
                                    }
                                    when {
                                        isSelected -> selectedVerseArgb
                                        isPlaying -> activeVerseArgb
                                        else -> {
                                            val highlight = if (unitMarks != null) unitHighlightColors[w.wordId] else resolvedHighlightColors[w.verseKey]
                                            val isBookmarked = unitMarks?.bookmarkedWordIds?.contains(w.wordId) ?: (w.verseKey in bookmarkedVerses)
                                            highlight ?: when {
                                                isBookmarked -> bookmarkArgb
                                                w.verseKey in themeZebraVerses -> themeZebraArgb
                                                else -> 0
                                            }
                                        }
                                    }
                                }
                            }

                            // Layer 2c: Search jump flash
                            if (searchHighlightedVerse != null || flashWordIds.isNotEmpty()) {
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
                                    val isFlashed = isSearchFlashed(
                                        w.wordId,
                                        w.verseKey,
                                        w.position,
                                        searchHighlightedVerse,
                                        searchHighlightedWordPositions,
                                        flashWordIds,
                                    )
                                    if (isFlashed) searchFlashArgb else 0
                                }
                            }

                            if (pageRecitation != null && pageRecitation.hasFlags) {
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
                                    pageRecitation.flagTintOf(w.verseKey)
                                }
                            }

                            if (pageRecitation != null) {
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
                                    pageRecitation.activeWordTintOf(w.verseKey, w.position)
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
                                        val strokeWidthPx =
                                            mushafStrokeWidthPx(arabicTextWeight, basmalaSizes[i], density)
                                        if (strokeWidthPx > 0f) {
                                            basmalaPaint.style = Paint.Style.FILL_AND_STROKE
                                            basmalaPaint.strokeWidth = strokeWidthPx
                                            basmalaPaint.strokeJoin = Paint.Join.ROUND
                                        } else {
                                            basmalaPaint.style = Paint.Style.FILL
                                        }
                                        drawBasmala(
                                            canvas = canvas,
                                            text = basmalaText,
                                            centerX = prepared.lineLeftPx + prepared.lineWidthPx * 0.5f,
                                            baseline = basmalaBaselines[i],
                                            top = line.yTopPx - line.heightPx,
                                            bottom = line.yTopPx + line.heightPx * 2f,
                                            allahSpan = basmalaAllahSpan,
                                            allahArgb = allahArgb,
                                            paint = basmalaPaint,
                                        )
                                    }
                                }

                                FfiQcfLineType.AYAH -> {
                                    qcfPaint.textSize = line.fontSizePx
                                    val strokeWidthPx =
                                        mushafStrokeWidthPx(arabicTextWeight, line.fontSizePx, density)
                                    val boldOffsetPx = strokeWidthPx * 0.55f
                                    val words = line.words
                                    for (wIdx in words.indices) {
                                        val word = words[wIdx]
                                        val glyph = word.glyph
                                        if (glyph.isEmpty()) continue
                                        val ownInk = recitationInk[word.wordId] ?: allahArgb?.takeIf {
                                            allahNameHighlightEnabled && allahHighlightedWordKeys.contains(word.wordKey)
                                        }
                                        // Hidden until it is recited.
                                        if (ownInk == 0) continue
                                        val plain = if (isColorColrFont) plainTypeface else prepared.primaryTypeface
                                        val useMono = !isColorColrFont || (ownInk != null && plain != null)
                                        if (ownInk != null && plain != null) {
                                            qcfPaint.typeface = plain
                                            qcfPaint.color = ownInk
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

                        // 3. Marks of the reader's own recitation, over the words
                        if (pageRecitation != null && pageRecitation.hasMarks) {
                            for (i in prepared.lines.indices) {
                                drawRecitationMarks(
                                    canvas = canvas,
                                    line = prepared.lines[i],
                                    maxRightPx = prepared.lineLeftPx + prepared.lineWidthPx,
                                    recitation = pageRecitation,
                                    density = density,
                                    paint = fillPaint,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Share of the content box that Rust's line takes (`QCFPageLayout.ts:QCF_LINE_WIDTH_RATIO`). */
private const val QCF_LINE_WIDTH_RATIO = 1f - (2f * 400f) / 17000f

/** Highlight bands, as shares of the slot and of the font size (`qcfDrawing.ts`). */
private const val QCF_BAND_INSET = 0.04f
private const val QCF_BAND_SIDE_PAD_EM = 0.06f

/** The box handed to Rust's layout, in dp from the canvas' left edge, and the line it makes. */
internal data class QcfContentBox(val leftDp: Float, val widthDp: Float, val lineWidthDp: Float)

/**
 * The content box of a canvas [canvasWidthDp] wide whose line covers the same block as a
 * DigitalKhatt line, so that switching fonts keeps the text in place. Rust takes its margins
 * inside the box, so the box starts a little outside the canvas.
 */
internal fun qcfContentBox(canvasWidthDp: Float): QcfContentBox {
    val lineWidth = (canvasWidthDp - MUSHAF_CANVAS_PAD_H_DP * 2f).coerceAtLeast(1f)
    val width = lineWidth / QCF_LINE_WIDTH_RATIO
    return QcfContentBox(
        leftDp = MUSHAF_CANVAS_PAD_H_DP - (width - lineWidth) * 0.5f,
        widthDp = width,
        lineWidthDp = lineWidth,
    )
}

/** Size of the surah-opening basmala as a share of the page width, as on DigitalKhatt pages. */
private const val BASMALA_SIZE_TO_WIDTH = 0.9f * 1000f / 17000f

/** The characters of the first word of [text] that names Allah. */
internal fun allahNameWord(text: String, isAllahName: (String) -> Boolean = ::isAllahNameWord): IntRange? {
    var start = 0
    for (word in text.split(' ')) {
        if (word.isNotEmpty() && isAllahName(word)) return start until start + word.length
        start += word.length + 1
    }
    return null
}

/**
 * Draws the centred basmala. The Name is drawn by clipping the whole line to it, so its letters
 * keep the shapes they have in the line.
 */
private fun drawBasmala(
    canvas: AndroidCanvas,
    text: String,
    centerX: Float,
    baseline: Float,
    top: Float,
    bottom: Float,
    allahSpan: IntRange?,
    allahArgb: Int?,
    paint: Paint,
) {
    if (allahSpan == null || allahArgb == null) {
        canvas.drawText(text, centerX, baseline, paint)
        return
    }
    val length = text.length
    val right = centerX + paint.measureText(text) / 2f
    val nameRight = right - paint.getRunAdvance(text, 0, length, 0, length, true, allahSpan.first)
    val nameLeft = right - paint.getRunAdvance(text, 0, length, 0, length, true, allahSpan.last + 1)
    val textArgb = paint.color
    canvas.save()
    canvas.clipRect(0f, top, nameLeft, bottom)
    canvas.drawText(text, centerX, baseline, paint)
    canvas.restore()
    canvas.save()
    canvas.clipRect(nameRight, top, centerX * 2f, bottom)
    canvas.drawText(text, centerX, baseline, paint)
    canvas.restore()
    canvas.save()
    canvas.clipRect(nameLeft, top, nameRight, bottom)
    paint.color = allahArgb
    canvas.drawText(text, centerX, baseline, paint)
    canvas.restore()
    paint.color = textArgb
}

/** Letter colours the recitation gives to words of the page, by word id. */
private fun recitationInkByWord(page: PreparedQcfPage, recitation: PageRecitation): Map<Long, Int> =
    buildMap {
        for (line in page.lines) {
            for (word in line.words) {
                recitation.inkOf(word.verseKey, word.position, word.isAyahEnd)?.let { put(word.wordId, it) }
            }
        }
    }

private fun recitationMarkAt(
    page: PreparedQcfPage,
    tapPx: Offset,
    recitation: PageRecitation,
): MushafRecitationWordMark? {
    val line = page.lines.firstOrNull { tapPx.y >= it.yTopPx && tapPx.y <= it.yTopPx + it.heightPx } ?: return null
    return recitation.markAt(
        x = tapPx.x,
        boxes = line.words.map {
            RecitationWordBox(RecitationWord(it.verseKey, it.position), it.xPx, it.xPx + it.widthPx)
        },
        slackPx = line.hitSlackPx,
    )
}

private fun drawRecitationMarks(
    canvas: AndroidCanvas,
    line: PreparedQcfLine,
    maxRightPx: Float,
    recitation: PageRecitation,
    density: Float,
    paint: Paint,
) {
    val bottom = highlightBand(line.yTopPx, line.heightPx, QCF_BAND_INSET).endInclusive
    for (i in line.words.indices) {
        val word = line.words[i]
        val right = word.xPx + word.widthPx
        if (recitation.isUnderlined(word.verseKey, word.position)) {
            drawMistakeUnderline(
                canvas, word.xPx, right, bottom, line.fontSizePx, density, recitation.mistakeArgb, paint,
            )
        }
        if (recitation.hasCaret(word.verseKey, word.position)) {
            drawAddedCaret(
                canvas = canvas,
                wordRight = right,
                previousWordLeft = line.words.getOrNull(i + 1)?.xPx,
                maxRight = maxRightPx,
                bottom = bottom,
                fontSizePx = line.fontSizePx,
                density = density,
                argb = recitation.mistakeArgb,
                paint = paint,
            )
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
    /** Width of the space between words. */
    val gapPx: Float,
    val words: List<PreparedQcfWord>,
) {
    /** How far from a word a touch still counts for it (`QCFPageLayout.ts:qcfWordAt`). */
    val hitSlackPx: Float get() = max(gapPx, fontSizePx * 0.25f)
}

@Immutable
private class PreparedQcfPage(
    val lineLeftPx: Float,
    val lineWidthPx: Float,
    val primaryTypeface: AndroidTypeface,
    val lines: List<PreparedQcfLine>,
)

private fun prepareQcfPage(
    qcfPage: FfiQcfPage,
    placedLines: List<FfiQcfPlacedLine>,
    lineLeftPx: Float,
    lineWidthPx: Float,
    density: Float,
    primaryTypeface: AndroidTypeface,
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
                gapPx = placed.gap * density,
                words = wordsOut,
            ),
        )
    }
    return PreparedQcfPage(
        lineLeftPx = lineLeftPx,
        lineWidthPx = lineWidthPx,
        primaryTypeface = primaryTypeface,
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

    fun distance(word: PreparedQcfWord) = max(0f, max(word.xPx - tapPx.x, tapPx.x - word.xPx - word.widthPx))
    // Blank space beside a short line is not a word, as in Rust's hit test.
    val word = targetLine.words.minByOrNull(::distance)?.takeIf { distance(it) <= targetLine.hitSlackPx }
        ?: return null
    return QcfLongPressHit(
        wordId = word.wordId,
        verseKey = word.verseKey,
        wordPosition = word.position,
        lineNumber = targetLine.lineNumber,
    )
}
