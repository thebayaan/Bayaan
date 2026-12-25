package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.fonts.Font as PlatformFont
import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiShapedPage
import com.bayaan.core.models.MushafLineType as FfiMushafLineType
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlin.math.max

/** Stroke thickness tiers matching `origin/develop` Mushaf Settings text weight selector. */
enum class MushafTextWeight(val id: String) {
    NORMAL("normal"),
    MEDIUM("medium"),
    BOLD("bold");

    companion object {
        fun fromId(id: String?): MushafTextWeight =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: NORMAL
    }
}

/** The stroke that thickens type of [fontSizePx]; it grows with the type (`utils/skiaTextWeight.ts`). */
internal fun mushafStrokeWidthPx(weight: MushafTextWeight, fontSizePx: Float, density: Float): Float {
    val sizeDp = fontSizePx / density
    val strokeDp = when (weight) {
        MushafTextWeight.NORMAL -> 0f
        MushafTextWeight.MEDIUM -> max(0.25f, sizeDp * 0.015f)
        MushafTextWeight.BOLD -> max(0.45f, sizeDp * 0.028f)
    }
    return strokeDp * density
}

/** Top and bottom of a highlight band in a line's slot, [insetShare] of its height inside each edge. */
internal fun highlightBand(
    yTopPx: Float,
    heightPx: Float,
    insetShare: Float = 0f,
): ClosedFloatingPointRange<Float> {
    val inset = heightPx * insetShare
    return (yTopPx + inset)..(yTopPx + heightPx - inset)
}

/** Space between the canvas and the page's lines: at each side, and above and below. */
internal const val MUSHAF_CANVAS_PAD_H_DP = 6f
internal const val MUSHAF_CANVAS_PAD_V_DP = 4f

/** O(1) hit-test result produced from a long-press on a rendered Digital Khatt Mushaf page. */
@Immutable
data class DkLongPressHit(
    val wordId: Long,
    val verseKey: VerseKey,
    val wordPosition: Int,
    val lineNumber: Int,
    val isBasmalaLine: Boolean,
    val surahNumber: Int?,
)

/**
 * Pure native Android `Canvas` Digital Khatt Mushaf renderer driven directly by Rust
 * `BayaanEngine.shapeMushafPageForRenderer` (`rustybuzz` OpenType + Kashida justification).
 *
 * - **ZERO Compose text-measurement / text layout allocations.**
 * - **ZERO UniFFI calls inside `onDraw`** — all glyph runs, Tajweed spans, non-Hafs Silah,
 *   Rewayah diffs, Allah/Rabb spans, and Surah banner descriptors are precomputed off-main.
 * - **API 31+ (`Build.VERSION_CODES.S`):** batched `Canvas.drawGlyphs(...)` using pre-packed
 *   `IntArray` + `FloatArray` per color run for zero per-frame allocations at 120 Hz.
 * - **API 24–30 fallback:** native `Canvas.drawTextRun(..., isRtl = true, paint)` positioned at
 *   Rust `FfiShapedWordRun.x` using the loaded Digital Khatt `Typeface`.
 * - **Exact Android `origin/develop` gestures:** single tap -> `onToggleImmersive()`; 400 ms
 *   long-press (`maxDistance = 20dp`) -> `onLongPressHit(hit)` (or `onLongPressNotReady()` while
 *   page shaping is still in progress).
 */
@Composable
fun MushafCanvas(
    pageNumber: Int,
    shapedPage: FfiShapedPage?,
    decorations: FfiPageDecorations?,
    renderer: MushafRenderer,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    showRewayahDiffs: Boolean,
    rewayahDiffs: FfiPageRewayahDiffs?,
    annotations: MushafPageAnnotations,
    activePlayingVerses: Set<VerseKey>,
    searchHighlightedVerse: VerseKey?,
    /** The words of [searchHighlightedVerse] to flash; empty: all of it. */
    searchHighlightedWordPositions: Set<Int>,
    arabicTextWeight: MushafTextWeight,
    onViewportMeasured: (widthDp: Float, heightDp: Float) -> Unit,
    onToggleImmersive: () -> Unit,
    onLongPressHit: (DkLongPressHit) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    centerOpeningPages: Boolean = true,
    /** One page of the vertical scroll: the lines fill the canvas from its top. */
    continuous: Boolean = false,
    recitation: MushafRecitationOverlayState = MushafRecitationOverlayState.Dormant,
    onRecitationMarkTap: (MushafRecitationWordMark) -> Unit = {},
) {
    val allahNameSpans = annotations.allahNameSpans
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
    val view = LocalView.current
    val density = LocalDensity.current.density
    val strings = LocalBayaanStrings.current
    val pageRecitation = rememberPageRecitation(recitation, rewayah, themeSpec)

    // Draws the marks the IndoPak font has no glyph for. Not typed as a font: `remember` would cast to a class
    // that Android 9 does not have, which ends the app there even when the value is null.
    val markFont: Any? = remember<Any?>(renderer, rewayah) {
        if (renderer.effectiveFor(rewayah) != MushafRenderer.DK_INDOPAK || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            null
        } else {
            MushafFontLoader.loadDkNativeFont(context, MushafRenderer.DK_V2, RewayahId.HAFS).platformFont
        }
    }
    val fontHandle = remember(renderer, rewayah, shapedPage?.lines?.firstOrNull()?.fontFamily) {
        MushafFontLoader.loadDkNativeFont(
            context = context,
            renderer = renderer,
            rewayah = rewayah,
            fontFamilyHint = shapedPage?.lines?.firstOrNull { !it.fontFamily.isNullOrBlank() }?.fontFamily,
        )
    }
    val ornamentTypeface = remember(context) { MushafFontLoader.loadSurahOrnamentTypeface(context) }
    val calligraphyTypeface = remember(context) { MushafFontLoader.loadSurahCalligraphyTypeface(context) }
    val basmalaTypeface = remember(context) { MushafFontLoader.loadBasmalaTypeface(context) }

    // Reusable zero-allocation Paint & Rect scratch objects
    val glyphPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textAlign = Paint.Align.LEFT
        }
    }
    val fallbackTextPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textAlign = Paint.Align.LEFT
        }
    }
    val fillPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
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

    val tajweedAllowed = tajweedEnabled && rewayah == RewayahId.HAFS
    val defaultTextArgb = themeSpec.text.toArgb()
    val dividerArgb = themeSpec.text.copy(alpha = 0.68f).toArgb()
    val calligraphyColorFilter = remember(defaultTextArgb) {
        PorterDuffColorFilter(defaultTextArgb, PorterDuff.Mode.SRC_IN)
    }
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

    // Pre-resolve highlight ARGB integers outside Canvas.onDraw (zero per-frame string allocations)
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

    val rewayahDiffWordIds = remember(showRewayahDiffs, rewayah, rewayahDiffs) {
        if (!showRewayahDiffs || rewayah == RewayahId.HAFS || rewayahDiffs == null) {
            emptySet()
        } else {
            rewayahDiffs.wordDiffs.mapTo(HashSet(rewayahDiffs.wordDiffs.size)) { it.wordId.toLong() }
        }
    }
    val rewayahDiffBgArgb = remember(rewayahDiffs) {
        rewayahDiffs?.diffBackgroundArgb?.toInt() ?: MushafVisualTokens.RewayahDiffTint.toArgb()
    }
    val bannersByLine = remember(decorations) {
        decorations?.surahBanners?.associateBy { it.lineNumber.toInt() }.orEmpty()
    }
    val bannersBySurah = remember(decorations) {
        decorations?.surahBanners?.associateBy { it.surahNumber.toInt() }.orEmpty()
    }

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val widthDp = maxWidth.value.coerceAtLeast(1f)
        val heightDp = maxHeight.value.coerceAtLeast(1f)
        val widthPx = constraints.maxWidth.toFloat().coerceAtLeast(1f)
        val heightPx = constraints.maxHeight.toFloat().coerceAtLeast(1f)

        val padHDp = MUSHAF_CANVAS_PAD_H_DP
        val padTopDp = if (continuous) 0f else MUSHAF_CANVAS_PAD_V_DP
        val padBottomDp = if (continuous) 0f else MUSHAF_CANVAS_PAD_V_DP
        val lineSlots = if (continuous) mushafLineCount(pageNumber) else LINES_PER_PAGE
        val innerWidthDp = (widthDp - padHDp * 2f).coerceAtLeast(1f)
        val innerHeightDp = (heightDp - padTopDp - padBottomDp).coerceAtLeast(1f)

        // Quantize to whole dp to prevent sub-pixel thrashing during resize animations
        val qWidthDp = innerWidthDp.toInt().coerceAtLeast(120).toFloat()
        // As if the page had 15 lines, so the 8-line opening pages do not ask for another shaping.
        val qHeightDp = (innerHeightDp * LINES_PER_PAGE / lineSlots).toInt().coerceAtLeast(200).toFloat()
        LaunchedEffect(qWidthDp, qHeightDp) {
            onViewportMeasured(qWidthDp, qHeightDp)
        }

        // Compared by content, so a page the reader is not reciting on is not prepared again.
        val recitationInk = remember(shapedPage, pageRecitation) {
            if (shapedPage == null || pageRecitation == null) {
                emptyMap()
            } else {
                recitationInkByWord(shapedPage, pageRecitation)
            }
        }
        val preparedPage = remember(
            shapedPage,
            widthPx,
            heightPx,
            density,
            fontHandle,
            defaultTextArgb,
            tajweedAllowed,
            showRewayahDiffs,
            rewayah,
            rewayahDiffs,
            allahNameSpans,
            centerOpeningPages,
            lineSlots,
            recitationInk,
        ) {
            if (shapedPage == null) {
                null
            } else {
                prepareDkPage(
                    shapedPage = shapedPage,
                    widthPx = widthPx,
                    heightPx = heightPx,
                    padHPx = padHDp * density,
                    padTopPx = padTopDp * density,
                    padBottomPx = padBottomDp * density,
                    density = density,
                    fontHandle = fontHandle,
                    hasMarkFont = markFont != null,
                    defaultTextArgb = defaultTextArgb,
                    tajweedAllowed = tajweedAllowed,
                    showRewayahDiffs = showRewayahDiffs && rewayah != RewayahId.HAFS,
                    rewayahDiffs = rewayahDiffs,
                    allahNameSpans = allahNameSpans,
                    centerOpeningPages = centerOpeningPages && !continuous,
                    lineSlots = lineSlots,
                    recitationInk = recitationInk,
                )
            }
        }

        val hasVerseTints = selectedWordIds.isNotEmpty() ||
            selectedVerseKeys.isNotEmpty() ||
            activePlayingVerses.isNotEmpty() ||
            playingWordIds.isNotEmpty() ||
            resolvedHighlightColors.isNotEmpty() ||
            bookmarkedVerses.isNotEmpty() ||
            themeZebraVerses.isNotEmpty()
        val highlightRadiusPx = 4f * density
        val highlightPadXPx = 2f * density
        val platformFont: Any? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) fontHandle.platformFont else null

        val a11yDescription = remember(pageNumber, decorations, strings) {
            pageContentDescription(pageNumber, decorations, strings)
        }

        // Precompute Surah header ornament/calligraphy bounds ONCE off-draw (zero JNI text
        // measurement calls inside 120 Hz Canvas.onDraw).
        val preparedSurahBanners = remember(
            preparedPage,
            bannersByLine,
            bannersBySurah,
            density,
            ornamentTypeface,
            calligraphyTypeface,
            basmalaTypeface,
            fontHandle,
        ) {
            val page = preparedPage ?: return@remember emptyArray<PreparedSurahBanner?>()
            Array(page.lines.size) { idx ->
                val slot = page.lines[idx]
                if (slot.lineType != FfiMushafLineType.SURAH_NAME) {
                    null
                } else {
                    prepareSurahHeaderBanner(
                        banner = slot.surahNumber?.let { bannersBySurah[it] } ?: bannersByLine[slot.lineNumber],
                        surahNumber = slot.surahNumber,
                        yTopPx = slot.yTopPx,
                        lineHeightPx = slot.slotHeightPx,
                        xOriginPx = page.contentLeftPx,
                        pageWidthPx = page.contentWidthPx,
                        hasLineAbove = slot.lineNumber > 1,
                        density = density,
                        ornamentTypeface = ornamentTypeface,
                        calligraphyTypeface = calligraphyTypeface,
                        fallbackArabicTypeface = basmalaTypeface ?: fontHandle.typeface,
                        ornamentPaint = ornamentPaint,
                        calligraphyPaint = calligraphyPaint,
                        scratchRect = scratchRect,
                        scratchFontMetrics = scratchFontMetrics,
                    )
                }
            }
        }

        Canvas(
            modifier = Modifier
                .fillMaxSize()
                .semantics { contentDescription = a11yDescription }
                .mushafAndroidGestures(
                    key1 = pageNumber,
                    key2 = preparedPage,
                    key3 = rewayah,
                    onSingleTap = onToggleImmersive,
                    onTapAt = { offsetPx ->
                        val mark = pageRecitation?.takeIf { it.hasMarks }?.let { marks ->
                            preparedPage?.let { recitationMarkAt(it, offsetPx, marks) }
                        }
                        if (mark != null) onRecitationMarkTap(mark)
                        mark != null
                    },
                    onLongPressAt = { offsetPx ->
                        val page = preparedPage
                        if (page == null || page.lines.isEmpty()) {
                            onLongPressNotReady()
                        } else {
                            val hit = hitTestPreparedDkPage(page, offsetPx)
                            if (hit != null) {
                                // Only fire tactile haptic after confirming an interactive ayah hit: a
                                // rewayah that does not number the Fatiha's basmala has no verse there.
                                val isUnnumberedBasmala = hit.isBasmalaLine ||
                                    (hit.verseKey == FATIHA_BASMALA && !rewayah.countsFatihahBasmala)
                                if (!isUnnumberedBasmala) {
                                    view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                                }
                                onLongPressHit(hit)
                            }
                        }
                    },
                ),
        ) {
            val page = preparedPage ?: return@Canvas
            drawIntoCanvas { composeCanvas ->
                val canvas = composeCanvas.nativeCanvas

                // 1. Continuous merged per-line highlight bands (r = 4dp; exact SkiaLine.tsx layering,
                // zero double-alpha seams between adjacent words and zero per-frame allocations)
                for (i in page.lines.indices) {
                    val slot = page.lines[i]
                    // The full slot, so the tints of neighbouring lines meet.
                    val band = highlightBand(slot.yTopPx, slot.slotHeightPx)
                    val bandTop = band.start
                    val bandBottom = band.endInclusive
                    if (slot.lineType == FfiMushafLineType.BASMALLAH &&
                        playingBasmalaSurah != null &&
                        slot.surahNumber == playingBasmalaSurah
                    ) {
                        fillPaint.color = activeVerseArgb
                        scratchRectF.set(
                            slot.textLeftPx - highlightPadXPx,
                            bandTop,
                            slot.textRightPx + highlightPadXPx,
                            bandBottom,
                        )
                        canvas.drawRoundRect(scratchRectF, highlightRadiusPx, highlightRadiusPx, fillPaint)
                    }
                    if (slot.lineType != FfiMushafLineType.AYAH) continue
                    val words = slot.words
                    if (words.isEmpty()) continue

                    // Layer -1: Rewayah whole-word diff tint (#FF6B35 @ 30%)
                    if (rewayahDiffWordIds.isNotEmpty()) {
                        drawMergedDkBands(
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
                            if (!w.isAyahEnd && rewayahDiffWordIds.contains(w.wordId)) rewayahDiffBgArgb else 0
                        }
                    }

                    if (pageRecitation != null) {
                        drawMergedDkBands(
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

                    // One tint per verse (`verseHighlightLayers.ts`): selection, else playback, else colour
                    // highlight, else bookmark, else theme zebra. They never add up.
                    if (hasVerseTints) {
                        drawMergedDkBands(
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

                    // Layer 2c: Temporary search jump flash
                    if (searchHighlightedVerse != null || flashWordIds.isNotEmpty()) {
                        drawMergedDkBands(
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
                        drawMergedDkBands(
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
                        drawMergedDkBands(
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

                // 2. Foreground lines: Surah ornamental headers + Rust-shaped glyph batches
                for (i in page.lines.indices) {
                    val slot = page.lines[i]
                    when (slot.lineType) {
                        FfiMushafLineType.SURAH_NAME -> {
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

                        FfiMushafLineType.BASMALLAH,
                        FfiMushafLineType.AYAH,
                        -> {
                            val strokeWidthPx =
                                mushafStrokeWidthPx(arabicTextWeight, slot.fontSizePx, density)
                            val drawsGlyphs = platformFont != null && slot.glyphBatches.isNotEmpty()
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                                platformFont is PlatformFont &&
                                slot.glyphBatches.isNotEmpty()
                            ) {
                                drawGlyphBatchesApi31(
                                    canvas = canvas,
                                    batches = slot.glyphBatches,
                                    fontSizePx = slot.fontSizePx,
                                    strokeWidthPx = strokeWidthPx,
                                    platformFont = platformFont,
                                    paint = glyphPaint,
                                )
                                if (markFont is PlatformFont && slot.markBatches.isNotEmpty()) {
                                    drawGlyphBatchesApi31(
                                        canvas = canvas,
                                        batches = slot.markBatches,
                                        fontSizePx = slot.fontSizePx,
                                        strokeWidthPx = strokeWidthPx,
                                        platformFont = markFont,
                                        paint = glyphPaint,
                                    )
                                }
                            }
                            if (slot.hasTextWords || !drawsGlyphs) {
                                drawTextWords(
                                    canvas = canvas,
                                    slot = slot,
                                    page = page,
                                    defaultTextArgb = defaultTextArgb,
                                    strokeWidthPx = strokeWidthPx,
                                    dkTypeface = if (slot.lineType == FfiMushafLineType.BASMALLAH) {
                                        basmalaTypeface ?: fontHandle.typeface
                                    } else {
                                        fontHandle.typeface
                                    },
                                    paint = fallbackTextPaint,
                                )
                            }
                        }
                    }
                }

                // 3. Marks of the reader's own recitation, over the words
                if (pageRecitation != null && pageRecitation.hasMarks) {
                    for (i in page.lines.indices) {
                        drawRecitationMarks(
                            canvas = canvas,
                            slot = page.lines[i],
                            maxRightPx = page.contentLeftPx + page.contentWidthPx,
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

/** The verse that is the basmala, which only some rewayat number. */
private val FATIHA_BASMALA = VerseKey(1, 1)
