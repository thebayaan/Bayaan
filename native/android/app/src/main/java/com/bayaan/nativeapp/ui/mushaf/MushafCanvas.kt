package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface as AndroidTypeface
import android.graphics.fonts.Font as PlatformFont
import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.annotation.RequiresApi
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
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
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiPositionedGlyph
import com.bayaan.core.ffi.FfiRewayahSilahSpan
import com.bayaan.core.ffi.FfiShapedLine
import com.bayaan.core.ffi.FfiShapedPage
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.core.models.MushafLineType as FfiMushafLineType
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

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

    // Draws the marks the IndoPak font has no glyph for.
    val markFont = remember(renderer, rewayah) {
        if (renderer.effectiveFor(rewayah) != MushafRenderer.DK_INDOPAK || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            null
        } else {
            MushafFontLoader.loadDkNativeFont(context, MushafRenderer.DK_V2, RewayahId.HAFS).platformFont as? PlatformFont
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
        val platformFont = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            fontHandle.platformFont as? PlatformFont
        } else {
            null
        }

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
                                platformFont != null &&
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
                                if (markFont != null && slot.markBatches.isNotEmpty()) {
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

// ── Shared Ornamental Surah Header Renderer (Used by both DK, QCF & Reading List) ─

/**
 * Precomputed Surah header ornament & calligraphy metrics built once off-draw (inside `remember`
 * or `Modifier.drawWithCache`) so `Canvas.onDraw` performs zero native JNI `hasGlyph` /
 * `measureText` / `getTextBounds` / `getFontMetrics` calls at 120 Hz.
 */
@Immutable
internal class PreparedSurahBanner(
    val centerX: Float,
    val centerY: Float,
    val canDrawOrnament: Boolean,
    val dividerChar: String,
    val ornamentTypeface: AndroidTypeface?,
    val ornamentFitSize: Float,
    val ornamentDrawX: Float,
    val ornamentDrawY: Float,
    val fallbackOuterHalfW: Float,
    val fallbackOuterHalfH: Float,
    val fallbackStrokeOuterPx: Float,
    val fallbackStrokeInnerPx: Float,
    val fallbackRadiusOuterPx: Float,
    val fallbackRadiusInnerPx: Float,
    val fallbackInsetPx: Float,
    val canDrawCalligraphy: Boolean,
    val qcfChar: String?,
    val calligraphyTypeface: AndroidTypeface?,
    val calligraphySizePx: Float,
    val calligraphyDrawX: Float,
    val calligraphyDrawY: Float,
    val fallbackLabel: String?,
    val fallbackArabicTypeface: AndroidTypeface?,
    val fallbackTextSizePx: Float,
    val fallbackBaselineY: Float,
)

internal fun prepareSurahHeaderBanner(
    banner: FfiSurahBannerDescriptor?,
    yTopPx: Float,
    lineHeightPx: Float,
    xOriginPx: Float,
    pageWidthPx: Float,
    hasLineAbove: Boolean,
    density: Float,
    ornamentTypeface: AndroidTypeface?,
    calligraphyTypeface: AndroidTypeface?,
    fallbackArabicTypeface: AndroidTypeface? = null,
    ornamentPaint: Paint,
    calligraphyPaint: Paint,
    scratchRect: Rect,
    scratchFontMetrics: Paint.FontMetrics,
    unclampedWidthFit: Boolean = false,
    /** Names the surah when [banner] is missing. */
    surahNumber: Int? = null,
): PreparedSurahBanner {
    val topInset = if (hasLineAbove) lineHeightPx * 0.08f else 0f
    val contentH = (lineHeightPx - topInset).coerceAtLeast(1f)
    val centerX = xOriginPx + pageWidthPx * 0.5f
    val centerY = yTopPx + topInset + contentH * 0.5f

    // 1. Ornamental divider frame (`quran-common.ttf`, glyph U+E000, scaleY = 0.85)
    val dividerChar = banner?.dividerFrameChar?.takeIf { it.isNotEmpty() } ?: "\uE000"
    val canDrawOrnament = ornamentTypeface != null && run {
        ornamentPaint.typeface = ornamentTypeface
        ornamentPaint.hasGlyph(dividerChar)
    }
    var drawnOrnamentVisualH = contentH
    var ornamentFitSize = lineHeightPx * 0.95f
    var ornamentDrawX = 0f
    var ornamentDrawY = 0f
    if (canDrawOrnament) {
        ornamentPaint.style = Paint.Style.FILL
        ornamentPaint.textSize = 100f
        val refWidth = ornamentPaint.measureText(dividerChar)
        val targetWidth = pageWidthPx * 0.96f
        val fitSize = if (refWidth > 0f) {
            val widthFit = 100f * (targetWidth / refWidth)
            if (unclampedWidthFit) widthFit else min(lineHeightPx * 1.45f, widthFit)
        } else {
            lineHeightPx * 0.95f
        }
        ornamentFitSize = fitSize
        ornamentPaint.textSize = fitSize
        ornamentPaint.getTextBounds(dividerChar, 0, dividerChar.length, scratchRect)
        drawnOrnamentVisualH = (scratchRect.height().toFloat() * 0.85f).coerceAtLeast(contentH * 0.6f)
        ornamentDrawX = -(scratchRect.left + scratchRect.width() * 0.5f)
        ornamentDrawY = -(scratchRect.top + scratchRect.height() * 0.5f)
    }

    // 2. Calligraphic Surah Name (`surah-name-qcf.ttf` via Rust `banner.qcfCalligraphyChar`)
    val qcfChar = banner?.qcfCalligraphyChar?.takeIf { it.isNotEmpty() }
        ?: surahNumber?.let { number -> runCatching { studioQcfSurahNameChar(number.toUShort()) }.getOrNull() }
    val canDrawCalligraphy = qcfChar != null && calligraphyTypeface != null && run {
        calligraphyPaint.typeface = calligraphyTypeface
        calligraphyPaint.hasGlyph(qcfChar)
    }
    var calligraphySizePx = 0f
    var calligraphyDrawX = 0f
    var calligraphyDrawY = 0f
    var fallbackLabel: String? = null
    var resolvedFallbackTypeface: AndroidTypeface? = null
    var fallbackTextSizePx = 0f
    var fallbackBaselineY = 0f

    if (canDrawCalligraphy) {
        var nameSizePx = if (canDrawOrnament) {
            ornamentFitSize * (if (unclampedWidthFit) 0.32f else 0.40f)
        } else {
            (drawnOrnamentVisualH * 0.50f).coerceIn(14f * density, 24f * density)
        }
        calligraphyPaint.textSize = nameSizePx
        calligraphyPaint.textAlign = Paint.Align.LEFT
        calligraphyPaint.getTextBounds(qcfChar, 0, qcfChar.length, scratchRect)
        val maxNameW = pageWidthPx * 0.60f
        if (scratchRect.width() > maxNameW && scratchRect.width() > 0) {
            nameSizePx *= (maxNameW / scratchRect.width().toFloat())
            calligraphyPaint.textSize = nameSizePx
            calligraphyPaint.getTextBounds(qcfChar, 0, qcfChar.length, scratchRect)
        }
        calligraphySizePx = nameSizePx
        calligraphyDrawX = centerX - (scratchRect.left + scratchRect.width() * 0.5f)
        calligraphyDrawY = centerY - (scratchRect.top + scratchRect.height() * 0.5f)
    } else {
        fallbackLabel = banner?.nameArabicPrefixed?.takeIf { it.isNotBlank() }
            ?: banner?.nameArabic?.takeIf { it.isNotBlank() }
            ?: surahNumber?.let { RustQuranMetadata.surahById(it)?.nameArabic }
        if (fallbackLabel != null) {
            resolvedFallbackTypeface = fallbackArabicTypeface ?: AndroidTypeface.SERIF
            fallbackTextSizePx = (contentH * 0.46f).coerceIn(15f * density, 23f * density)
            calligraphyPaint.typeface = resolvedFallbackTypeface
            calligraphyPaint.textSize = fallbackTextSizePx
            calligraphyPaint.textAlign = Paint.Align.CENTER
            calligraphyPaint.getFontMetrics(scratchFontMetrics)
            fallbackBaselineY = centerY - (scratchFontMetrics.ascent + scratchFontMetrics.descent) * 0.5f
            calligraphyPaint.textAlign = Paint.Align.LEFT
        }
    }

    return PreparedSurahBanner(
        centerX = centerX,
        centerY = centerY,
        canDrawOrnament = canDrawOrnament,
        dividerChar = dividerChar,
        ornamentTypeface = ornamentTypeface,
        ornamentFitSize = ornamentFitSize,
        ornamentDrawX = ornamentDrawX,
        ornamentDrawY = ornamentDrawY,
        fallbackOuterHalfW = pageWidthPx * 0.46f,
        fallbackOuterHalfH = contentH * 0.38f,
        fallbackStrokeOuterPx = 1.1f * density,
        fallbackStrokeInnerPx = 0.65f * density,
        fallbackRadiusOuterPx = 8f * density,
        fallbackRadiusInnerPx = 6f * density,
        fallbackInsetPx = 3f * density,
        canDrawCalligraphy = canDrawCalligraphy,
        qcfChar = qcfChar,
        calligraphyTypeface = calligraphyTypeface,
        calligraphySizePx = calligraphySizePx,
        calligraphyDrawX = calligraphyDrawX,
        calligraphyDrawY = calligraphyDrawY,
        fallbackLabel = fallbackLabel,
        fallbackArabicTypeface = resolvedFallbackTypeface,
        fallbackTextSizePx = fallbackTextSizePx,
        fallbackBaselineY = fallbackBaselineY,
    )
}

internal fun drawPreparedSurahHeaderBanner(
    canvas: AndroidCanvas,
    prepared: PreparedSurahBanner,
    dividerArgb: Int,
    nameArgb: Int,
    calligraphyColorFilter: ColorFilter?,
    ornamentPaint: Paint,
    calligraphyPaint: Paint,
    scratchRectF: RectF,
) {
    if (prepared.canDrawOrnament && prepared.ornamentTypeface != null) {
        ornamentPaint.typeface = prepared.ornamentTypeface
        ornamentPaint.color = dividerArgb
        ornamentPaint.style = Paint.Style.FILL
        ornamentPaint.textSize = prepared.ornamentFitSize

        canvas.save()
        canvas.translate(prepared.centerX, prepared.centerY)
        canvas.scale(1f, 0.85f)
        canvas.drawText(prepared.dividerChar, prepared.ornamentDrawX, prepared.ornamentDrawY, ornamentPaint)
        canvas.restore()
    } else {
        // Fallback geometric double-line cartouche when ornament font is unavailable
        val halfW = prepared.fallbackOuterHalfW
        val halfH = prepared.fallbackOuterHalfH
        ornamentPaint.style = Paint.Style.STROKE
        ornamentPaint.strokeWidth = prepared.fallbackStrokeOuterPx
        ornamentPaint.color = dividerArgb
        scratchRectF.set(
            prepared.centerX - halfW,
            prepared.centerY - halfH,
            prepared.centerX + halfW,
            prepared.centerY + halfH,
        )
        canvas.drawRoundRect(
            scratchRectF,
            prepared.fallbackRadiusOuterPx,
            prepared.fallbackRadiusOuterPx,
            ornamentPaint,
        )
        val inset = prepared.fallbackInsetPx
        ornamentPaint.strokeWidth = prepared.fallbackStrokeInnerPx
        scratchRectF.set(
            prepared.centerX - halfW + inset,
            prepared.centerY - halfH + inset,
            prepared.centerX + halfW - inset,
            prepared.centerY + halfH - inset,
        )
        canvas.drawRoundRect(
            scratchRectF,
            prepared.fallbackRadiusInnerPx,
            prepared.fallbackRadiusInnerPx,
            ornamentPaint,
        )
        ornamentPaint.style = Paint.Style.FILL
    }

    if (prepared.canDrawCalligraphy && prepared.qcfChar != null && prepared.calligraphyTypeface != null) {
        // Apply SRC_IN colorFilter so hardcoded black SVG/COLR glyphs tint cleanly in dark & themed modes.
        calligraphyPaint.typeface = prepared.calligraphyTypeface
        calligraphyPaint.color = nameArgb
        calligraphyPaint.colorFilter = calligraphyColorFilter
        calligraphyPaint.textSize = prepared.calligraphySizePx
        calligraphyPaint.textAlign = Paint.Align.LEFT
        canvas.drawText(
            prepared.qcfChar,
            prepared.calligraphyDrawX,
            prepared.calligraphyDrawY,
            calligraphyPaint,
        )
        calligraphyPaint.colorFilter = null
        return
    }

    val fallbackLabel = prepared.fallbackLabel ?: return
    calligraphyPaint.typeface = prepared.fallbackArabicTypeface ?: AndroidTypeface.SERIF
    calligraphyPaint.color = nameArgb
    calligraphyPaint.colorFilter = null
    calligraphyPaint.textSize = prepared.fallbackTextSizePx
    calligraphyPaint.textAlign = Paint.Align.CENTER
    canvas.drawText(fallbackLabel, prepared.centerX, prepared.fallbackBaselineY, calligraphyPaint)
    calligraphyPaint.textAlign = Paint.Align.LEFT
}

internal fun drawSurahHeaderBanner(
    canvas: AndroidCanvas,
    banner: FfiSurahBannerDescriptor?,
    yTopPx: Float,
    lineHeightPx: Float,
    xOriginPx: Float,
    pageWidthPx: Float,
    hasLineAbove: Boolean,
    dividerArgb: Int,
    nameArgb: Int,
    calligraphyColorFilter: ColorFilter?,
    density: Float,
    ornamentTypeface: AndroidTypeface?,
    calligraphyTypeface: AndroidTypeface?,
    fallbackArabicTypeface: AndroidTypeface? = null,
    ornamentPaint: Paint,
    calligraphyPaint: Paint,
    scratchRectF: RectF,
    scratchRect: Rect,
    scratchFontMetrics: Paint.FontMetrics,
    unclampedWidthFit: Boolean = false,
) {
    val prepared = prepareSurahHeaderBanner(
        banner = banner,
        yTopPx = yTopPx,
        lineHeightPx = lineHeightPx,
        xOriginPx = xOriginPx,
        pageWidthPx = pageWidthPx,
        hasLineAbove = hasLineAbove,
        density = density,
        ornamentTypeface = ornamentTypeface,
        calligraphyTypeface = calligraphyTypeface,
        fallbackArabicTypeface = fallbackArabicTypeface,
        ornamentPaint = ornamentPaint,
        calligraphyPaint = calligraphyPaint,
        scratchRect = scratchRect,
        scratchFontMetrics = scratchFontMetrics,
        unclampedWidthFit = unclampedWidthFit,
    )
    drawPreparedSurahHeaderBanner(
        canvas = canvas,
        prepared = prepared,
        dividerArgb = dividerArgb,
        nameArgb = nameArgb,
        calligraphyColorFilter = calligraphyColorFilter,
        ornamentPaint = ornamentPaint,
        calligraphyPaint = calligraphyPaint,
        scratchRectF = scratchRectF,
    )
}

/** The verse that is the basmala, which only some rewayat number. */
private val FATIHA_BASMALA = VerseKey(1, 1)

private inline fun drawMergedDkBands(
    canvas: AndroidCanvas,
    words: List<PreparedDkWord>,
    bandTop: Float,
    bandBottom: Float,
    padXPx: Float,
    minWidthPx: Float,
    radiusPx: Float,
    fillPaint: Paint,
    scratchRectF: RectF,
    colorForWord: (PreparedDkWord) -> Int,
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
        val wLeft = w.leftPx - padXPx
        val wRight = max(wLeft + minWidthPx, w.rightPx + padXPx)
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

// ── API 31+ Batched Glyph Drawing & API 24-30 Fallback ────────────────────────

@RequiresApi(Build.VERSION_CODES.S)
private fun drawGlyphBatchesApi31(
    canvas: AndroidCanvas,
    batches: List<PreparedGlyphBatch>,
    fontSizePx: Float,
    strokeWidthPx: Float,
    platformFont: PlatformFont,
    paint: Paint,
) {
    paint.textSize = fontSizePx
    if (strokeWidthPx > 0f) {
        paint.style = Paint.Style.FILL_AND_STROKE
        paint.strokeWidth = strokeWidthPx
        paint.strokeJoin = Paint.Join.ROUND
    } else {
        paint.style = Paint.Style.FILL
    }
    for (i in batches.indices) {
        val batch = batches[i]
        paint.color = batch.colorArgb
        canvas.drawGlyphs(
            batch.glyphIds,
            0,
            batch.positions,
            0,
            batch.glyphCount,
            platformFont,
            paint,
        )
    }
}

private fun drawTextWords(
    canvas: AndroidCanvas,
    slot: PreparedDkLine,
    page: PreparedDkPage,
    defaultTextArgb: Int,
    strokeWidthPx: Float,
    dkTypeface: AndroidTypeface,
    paint: Paint,
) {
    paint.typeface = dkTypeface
    paint.textSize = slot.fontSizePx
    paint.fontFeatureSettings = if (slot.basmFeatureEnabled) "'basm' 1" else null
    if (strokeWidthPx > 0f) {
        paint.style = Paint.Style.FILL_AND_STROKE
        paint.strokeWidth = strokeWidthPx
        paint.strokeJoin = Paint.Join.ROUND
    } else {
        paint.style = Paint.Style.FILL
    }

    if (slot.words.isEmpty()) {
        if (slot.lineText.isEmpty()) return
        paint.color = defaultTextArgb
        paint.textAlign = Paint.Align.CENTER
        canvas.drawText(slot.lineText, page.contentLeftPx + page.contentWidthPx * 0.5f, slot.baselineYPx, paint)
        paint.textAlign = Paint.Align.LEFT
        return
    }

    paint.textAlign = Paint.Align.LEFT
    for (i in slot.words.indices) {
        val word = slot.words[i]
        val fallback = word.fallback ?: continue
        paint.textScaleX = fallback.textScaleX
        for (r in fallback.runs.indices) {
            val run = fallback.runs[r]
            paint.color = run.colorArgb
            canvas.drawTextRun(
                word.text,
                run.start,
                run.end,
                0,
                word.text.length,
                fallback.runLeftsPx[r],
                slot.baselineYPx,
                true,
                paint,
            )
        }
    }
    paint.textScaleX = 1f
}

private fun isCombining(char: Char): Boolean = when (Character.getType(char).toByte()) {
    Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK, Character.FORMAT -> true
    else -> false
}

/**
 * Splits a word into runs of one colour that always start on a letter: a run that starts on a mark
 * has no letter to attach the mark to. A letter whose marks have another colour is drawn whole in
 * the mark's colour, then again without the mark in its own.
 */
internal fun fallbackTextRuns(text: String, colorAt: (Int) -> Int): List<FallbackTextRun> {
    val runs = ArrayList<FallbackTextRun>(2)
    var start = 0
    while (start < text.length) {
        var clusterEnd = start + 1
        while (clusterEnd < text.length && isCombining(text[clusterEnd])) clusterEnd++
        var end = clusterEnd
        while (end > start) {
            val color = colorAt(end - 1)
            var colorStart = end - 1
            while (colorStart > start && colorAt(colorStart - 1) == color) colorStart--
            val isWholeCluster = end == clusterEnd && colorStart == start
            val previous = runs.lastOrNull()
            if (isWholeCluster && previous != null && previous.end == start && previous.colorArgb == color) {
                runs[runs.lastIndex] = previous.copy(end = clusterEnd, clusterEnd = clusterEnd)
            } else {
                runs += FallbackTextRun(start, end, clusterEnd, color)
            }
            end = colorStart
        }
        start = clusterEnd
    }
    return runs
}

/**
 * Lays out a word's runs. Rust widens words with kashida, which this path cannot shape, so the
 * letters are stretched to the word's width instead of leaving a gap.
 */
private fun prepareFallbackWord(
    text: String,
    runs: List<FallbackTextRun>,
    leftPx: Float,
    widthPx: Float,
    paint: Paint,
    stretches: Boolean,
): PreparedFallbackWord {
    val length = text.length
    fun advanceTo(offset: Int) = paint.getRunAdvance(text, 0, length, 0, length, true, offset)
    val natural = advanceTo(length)
    val scale = if (stretches && natural > 0f && widthPx > 0f) (widthPx / natural).coerceIn(0.8f, 1.35f) else 1f
    val right = leftPx + widthPx.coerceAtLeast(natural * scale)
    return PreparedFallbackWord(
        runs = runs,
        runLeftsPx = FloatArray(runs.size) { right - advanceTo(runs[it].clusterEnd) * scale },
        textScaleX = scale,
    )
}

// ── Precomputed Immutable Draw Structures (Built Off-Draw / Memoized) ─────────

@Immutable
internal class PreparedGlyphBatch(
    val colorArgb: Int,
    val glyphIds: IntArray,
    val positions: FloatArray,
    val glyphCount: Int,
)

/** Characters of a word drawn in one colour; [clusterEnd] is where its last letter's marks end. */
@Immutable
internal data class FallbackTextRun(
    val start: Int,
    val end: Int,
    val clusterEnd: Int,
    val colorArgb: Int,
)

/** A word for the text fallback: its runs in drawing order, scaled to the width Rust gave it. */
@Immutable
private class PreparedFallbackWord(
    val runs: List<FallbackTextRun>,
    val runLeftsPx: FloatArray,
    val textScaleX: Float,
)

@Immutable
private class PreparedDkWord(
    val wordId: Long,
    val verseKey: VerseKey,
    val position: Int,
    val text: String,
    val isAyahEnd: Boolean,
    val leftPx: Float,
    val rightPx: Float,
    /** Null when the word is drawn from Rust's glyphs. */
    val fallback: PreparedFallbackWord?,
)

@Immutable
private class PreparedDkLine(
    val lineNumber: Int,
    val lineType: FfiMushafLineType,
    val surahNumber: Int?,
    val lineText: String,
    val basmFeatureEnabled: Boolean,
    val yTopPx: Float,
    val slotHeightPx: Float,
    val baselineYPx: Float,
    val fontSizePx: Float,
    val textLeftPx: Float,
    val textRightPx: Float,
    val words: List<PreparedDkWord>,
    val hasTextWords: Boolean,
    val glyphBatches: List<PreparedGlyphBatch>,
    /** Marks the line font lacks, drawn with the Madani font. */
    val markBatches: List<PreparedGlyphBatch>,
)

@Immutable
private class PreparedDkPage(
    val contentLeftPx: Float,
    val contentWidthPx: Float,
    val lines: List<PreparedDkLine>,
)

private fun prepareDkPage(
    shapedPage: FfiShapedPage,
    widthPx: Float,
    heightPx: Float,
    padHPx: Float,
    padTopPx: Float,
    padBottomPx: Float,
    density: Float,
    fontHandle: DkNativeFontHandle,
    hasMarkFont: Boolean,
    defaultTextArgb: Int,
    tajweedAllowed: Boolean,
    showRewayahDiffs: Boolean,
    rewayahDiffs: FfiPageRewayahDiffs?,
    allahNameSpans: List<FfiLineAllahNameSpans>,
    centerOpeningPages: Boolean,
    lineSlots: Int,
    recitationInk: Map<Long, Int>,
): PreparedDkPage {
    val lines = shapedPage.lines
    val contentWidthPx = max(1f, widthPx - padHPx * 2f)
    val contentHeightPx = max(1f, heightPx - padTopPx - padBottomPx)
    val baseLineHeightPx = contentHeightPx / lineSlots

    // Strictly 604p across all 4 renderers; opening pages 1-2 vertically centered in horizontal mode.
    val isShortCentered = centerOpeningPages && shapedPage.pageNumber.toInt() <= 2
    val totalBlockHeightPx = max(1, lines.size) * baseLineHeightPx
    val startYPx = if (isShortCentered) {
        padTopPx + max(0f, (contentHeightPx - totalBlockHeightPx) * 0.5f)
    } else {
        padTopPx
    }

    val shapedViewportWPx = max(1f, shapedPage.viewportWidth * density)
    val xShiftPx = padHPx + max(0f, (contentWidthPx - shapedViewportWPx) * 0.5f)

    val silahByLine: Map<Int, List<FfiRewayahSilahSpan>> =
        if (showRewayahDiffs && rewayahDiffs != null && rewayahDiffs.silahSpans.isNotEmpty()) {
            rewayahDiffs.silahSpans.groupBy { it.lineNumber.toInt() }
        } else {
            emptyMap()
        }

    val allahByLine: Map<Int, FfiLineAllahNameSpans> =
        if (allahNameSpans.isNotEmpty()) {
            allahNameSpans.associateBy { it.lineNumber.toInt() }
        } else {
            emptyMap()
        }

    val metricsPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = fontHandle.typeface
    }

    val drawsWithText = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || fontHandle.platformFont !is PlatformFont

    val preparedLines = ArrayList<PreparedDkLine>(lines.size)
    for (idx in lines.indices) {
        val line = lines[idx]
        val lineNum = line.lineNumber.toInt()
        val slotIndex = if (isShortCentered) idx else max(0, lineNum - 1)
        val yTopPx = startYPx + slotIndex * baseLineHeightPx

        val fontSizePx = max(10f, line.effectiveFontSize) * density
        metricsPaint.textSize = fontSizePx
        val fm = metricsPaint.fontMetrics
        // Vertical optical centering inside the 1/15th page line slot
        val baselineYPx = yTopPx + (baseLineHeightPx - (fm.ascent + fm.descent)) * 0.5f

        // Per-cluster foreground color map (order: base -> Tajweed -> Silah -> Allah/Rabb)
        val clusterColorMap = HashMap<Int, Int>()
        // The basmala that opens a surah stays in one colour, as in RN.
        if (tajweedAllowed && line.lineType == FfiMushafLineType.AYAH && line.tajweedSpans.isNotEmpty()) {
            for (span in line.tajweedSpans) {
                val start = span.startChar.toInt()
                val end = span.endChar.toInt()
                val argb = span.colorArgb.toInt()
                for (c in start until end) {
                    clusterColorMap[c] = argb
                }
            }
        }
        val lineSilah = silahByLine[lineNum]
        if (!lineSilah.isNullOrEmpty()) {
            for (span in lineSilah) {
                val start = span.startChar.toInt()
                val end = span.endChar.toInt()
                val argb = span.colorArgb.toInt()
                for (c in start until end) {
                    clusterColorMap[c] = argb
                }
            }
        }
        val lineAllah = allahByLine[lineNum]
        if (lineAllah != null && lineAllah.spans.isNotEmpty()) {
            val allahArgb = MushafVisualTokens.parseHexColor(lineAllah.colorHex)?.toArgb()
                ?: defaultTextArgb
            for (span in lineAllah.spans) {
                val start = span.startChar.toInt()
                val end = span.endChar.toInt()
                for (c in start until end) {
                    clusterColorMap[c] = allahArgb
                }
            }
        }

        val wordStarts = wordStartsInLine(line)
        if (recitationInk.isNotEmpty() && line.lineType == FfiMushafLineType.AYAH) {
            line.words.forEachIndexed { index, word ->
                val ink = recitationInk[word.wordId.toLong()]
                val start = wordStarts[index]
                if (ink != null && start >= 0) {
                    for (c in start until start + word.text.length) {
                        clusterColorMap[c] = ink
                    }
                }
            }
        }

        val textWordIds = wordIdsWithMissingGlyphs(line, hasMarkFont)
        // Pack consecutive same-color Rust glyphs into flat IntArray/FloatArray batches
        val glyphBatches = buildGlyphBatches(
            line = line,
            xShiftPx = xShiftPx,
            baselineYPx = baselineYPx,
            density = density,
            defaultTextArgb = defaultTextArgb,
            clusterColorMap = clusterColorMap,
            textWordIds = textWordIds,
        )
        val markBatches = if (hasMarkFont) {
            buildGlyphBatches(
                line = line,
                xShiftPx = xShiftPx,
                baselineYPx = baselineYPx,
                density = density,
                defaultTextArgb = defaultTextArgb,
                clusterColorMap = clusterColorMap,
                textWordIds = textWordIds,
                glyphs = line.fallbackGlyphs,
            )
        } else {
            emptyList()
        }

        val preparedWords = buildPreparedWords(
            line = line,
            wordStarts = wordStarts,
            xShiftPx = xShiftPx,
            density = density,
            defaultTextArgb = defaultTextArgb,
            clusterColorMap = clusterColorMap,
            fallbackPaint = metricsPaint,
            drawsAllAsText = drawsWithText || line.glyphs.isEmpty(),
            textWordIds = textWordIds,
        )

        preparedLines.add(
            PreparedDkLine(
                lineNumber = lineNum,
                lineType = line.lineType,
                surahNumber = line.surahNumber?.toInt(),
                lineText = line.text,
                basmFeatureEnabled = line.basmFeatureEnabled,
                yTopPx = yTopPx,
                slotHeightPx = baseLineHeightPx,
                baselineYPx = baselineYPx,
                fontSizePx = fontSizePx,
                textLeftPx = xShiftPx + line.xOffset * density,
                textRightPx = xShiftPx + (line.xOffset + line.width) * density,
                words = preparedWords,
                hasTextWords = preparedWords.any { it.fallback != null },
                glyphBatches = glyphBatches,
                markBatches = markBatches,
            ),
        )
    }

    return PreparedDkPage(
        contentLeftPx = padHPx,
        contentWidthPx = contentWidthPx,
        lines = preparedLines,
    )
}

/** Characters of the Hafs words that `DigitalKhattIndoPak.otf` has no glyph for (Rust `MARK_MODELS`). */
private const val INDOPAK_MISSING_CHARACTERS = "\u06E5\u06D7\u06E0\u06EC\u06E7\u065C\u06E3\u08F3"

/**
 * Words with a character their font has no glyph for, to draw as text, where the system fonts supply it.
 * With [hasMarkFont] the engine's [FfiShapedLine.fallbackGlyphs] draw those characters instead; without
 * them the mark would be left out, or print as the question mark that is glyph 0 of the IndoPak font.
 */
internal fun wordIdsWithMissingGlyphs(line: FfiShapedLine, hasMarkFont: Boolean = false): Set<UInt> {
    val words = line.glyphs.mapNotNullTo(HashSet()) { glyph -> glyph.wordId?.takeIf { glyph.glyphId.toInt() == 0 } }
    if (line.fontFamily?.contains("IndoPak", ignoreCase = true) == true) {
        val drawn = if (hasMarkFont) line.fallbackGlyphs.mapNotNullTo(HashSet()) { it.wordId } else emptySet()
        line.words
            .filter { word -> word.wordId !in drawn && word.text.any { it in INDOPAK_MISSING_CHARACTERS } }
            .mapTo(words) { it.wordId }
    }
    return words
}

internal fun buildGlyphBatches(
    line: FfiShapedLine,
    xShiftPx: Float,
    baselineYPx: Float,
    density: Float,
    defaultTextArgb: Int,
    clusterColorMap: Map<Int, Int>,
    /** Words left out because they are drawn as text. */
    textWordIds: Set<UInt> = emptySet(),
    glyphs: List<FfiPositionedGlyph> = line.glyphs,
): List<PreparedGlyphBatch> {
    if (glyphs.isEmpty()) return emptyList()

    val batches = ArrayList<PreparedGlyphBatch>(4)
    fun isDrawn(index: Int): Boolean {
        val glyph = glyphs[index]
        return glyph.glyphId.toInt() != 0 && glyph.wordId?.let { it in textWordIds } != true
    }
    fun colorOf(index: Int): Int = clusterColorMap[glyphs[index].cluster.toInt()] ?: defaultTextArgb

    var runStart = 0
    var isRunDrawn = isDrawn(0)
    var currentColor = colorOf(0)

    fun emitRun(start: Int, endExclusive: Int, color: Int) {
        val count = endExclusive - start
        if (count <= 0) return
        val ids = IntArray(count)
        val pos = FloatArray(count * 2)
        for (k in 0 until count) {
            val g = glyphs[start + k]
            ids[k] = g.glyphId.toInt()
            pos[k * 2] = xShiftPx + g.x * density
            pos[k * 2 + 1] = baselineYPx + g.y * density
        }
        batches.add(PreparedGlyphBatch(color, ids, pos, count))
    }

    for (i in 1 until glyphs.size) {
        val color = colorOf(i)
        if (color != currentColor || isDrawn(i) != isRunDrawn) {
            if (isRunDrawn) emitRun(runStart, i, currentColor)
            runStart = i
            isRunDrawn = isDrawn(i)
            currentColor = color
        }
    }
    if (isRunDrawn) emitRun(runStart, glyphs.size, currentColor)
    return batches
}

/** Start of each word of [line] in its text, or -1. */
private fun wordStartsInLine(line: FfiShapedLine): IntArray {
    var cursor = 0
    return IntArray(line.words.size) { index ->
        val text = line.words[index].text
        val start = if (text.isEmpty()) -1 else line.text.indexOf(text, cursor)
        if (start >= 0) cursor = start + text.length
        start
    }
}

private fun buildPreparedWords(
    line: FfiShapedLine,
    wordStarts: IntArray,
    xShiftPx: Float,
    density: Float,
    defaultTextArgb: Int,
    clusterColorMap: Map<Int, Int>,
    /** Set to the line's font and size. */
    fallbackPaint: Paint,
    drawsAllAsText: Boolean,
    /** Words drawn as text although the line's other words are drawn from Rust's glyphs. */
    textWordIds: Set<UInt>,
): List<PreparedDkWord> {
    val words = line.words
    if (words.isEmpty()) return emptyList()
    val out = ArrayList<PreparedDkWord>(words.size)
    words.forEachIndexed { index, w ->
        val left = xShiftPx + w.x * density
        val width = w.width * density
        val start = wordStarts[index]
        val fallback = if (w.text.isEmpty() || (!drawsAllAsText && w.wordId !in textWordIds)) {
            null
        } else {
            val runs = fallbackTextRuns(w.text) { offset ->
                if (start < 0) defaultTextArgb else clusterColorMap[start + offset] ?: defaultTextArgb
            }
            prepareFallbackWord(w.text, runs, left, width, fallbackPaint, stretches = drawsAllAsText)
        }
        out.add(
            PreparedDkWord(
                wordId = w.wordId.toLong(),
                verseKey = w.verseKey.toAppModel(),
                position = w.position.toInt(),
                text = w.text,
                isAyahEnd = w.isAyahEnd,
                leftPx = left,
                rightPx = left + width,
                fallback = fallback,
            ),
        )
    }
    // Sort ascending by visual leftPx once off-draw so onDraw merges contiguous highlight bands in O(n)
    out.sortBy { it.leftPx }
    return out
}

/** Letter colours the recitation gives to words of the page, by word id. */
private fun recitationInkByWord(page: FfiShapedPage, recitation: PageRecitation): Map<Long, Int> =
    buildMap {
        for (line in page.lines) {
            if (line.lineType != FfiMushafLineType.AYAH) continue
            for (word in line.words) {
                val ink = recitation.inkOf(word.verseKey.toAppModel(), word.position.toInt(), word.isAyahEnd)
                if (ink != null) put(word.wordId.toLong(), ink)
            }
        }
    }

private fun recitationMarkAt(
    page: PreparedDkPage,
    tapPx: Offset,
    recitation: PageRecitation,
): MushafRecitationWordMark? {
    val line = page.lines.firstOrNull { tapPx.y >= it.yTopPx && tapPx.y <= it.yTopPx + it.slotHeightPx }
    if (line == null || line.lineType != FfiMushafLineType.AYAH) return null
    return recitation.markAt(
        x = tapPx.x,
        boxes = line.words.map { RecitationWordBox(RecitationWord(it.verseKey, it.position), it.leftPx, it.rightPx) },
        slackPx = line.fontSizePx * 0.5f,
    )
}

private fun drawRecitationMarks(
    canvas: AndroidCanvas,
    slot: PreparedDkLine,
    maxRightPx: Float,
    recitation: PageRecitation,
    density: Float,
    paint: Paint,
) {
    if (slot.lineType != FfiMushafLineType.AYAH) return
    val bottom = highlightBand(slot.yTopPx, slot.slotHeightPx).endInclusive
    for (i in slot.words.indices) {
        val word = slot.words[i]
        if (recitation.isUnderlined(word.verseKey, word.position)) {
            drawMistakeUnderline(
                canvas, word.leftPx, word.rightPx, bottom, slot.fontSizePx, density, recitation.mistakeArgb, paint,
            )
        }
        if (recitation.hasCaret(word.verseKey, word.position)) {
            drawAddedCaret(
                canvas = canvas,
                wordRight = word.rightPx,
                previousWordLeft = slot.words.getOrNull(i + 1)?.leftPx,
                maxRight = maxRightPx,
                bottom = bottom,
                fontSizePx = slot.fontSizePx,
                density = density,
                argb = recitation.mistakeArgb,
                paint = paint,
            )
        }
    }
}

/**
 * O(1)-ish exact visual hit-test against precomputed rendered DK lines & words.
 * Matches exact rendered pixel bounds (`±4px` word tolerance, nearest word fallback on the line).
 */
private fun hitTestPreparedDkPage(
    page: PreparedDkPage,
    tapPx: Offset,
): DkLongPressHit? {
    var targetLine: PreparedDkLine? = null
    for (line in page.lines) {
        if (tapPx.y >= line.yTopPx && tapPx.y <= line.yTopPx + line.slotHeightPx) {
            targetLine = line
            break
        }
    }
    val line = targetLine ?: return null
    if (line.lineType == FfiMushafLineType.SURAH_NAME) return null
    if (line.lineType == FfiMushafLineType.BASMALLAH) {
        // Fatiha unnumbered Basmala -> let ViewModel/Rust confirm no-op cleanly
        val first = line.words.firstOrNull()
        return DkLongPressHit(
            wordId = first?.wordId ?: 0L,
            verseKey = first?.verseKey ?: VerseKey(line.surahNumber ?: 1, 0),
            wordPosition = first?.position ?: 0,
            lineNumber = line.lineNumber,
            isBasmalaLine = true,
            surahNumber = line.surahNumber,
        )
    }
    if (line.words.isEmpty()) return null

    // Exact hit with small horizontal slop, else closest word on the line
    var bestWord: PreparedDkWord? = null
    var bestDist = Float.MAX_VALUE
    for (w in line.words) {
        if (tapPx.x >= w.leftPx - 6f && tapPx.x <= w.rightPx + 6f) {
            bestWord = w
            break
        }
        val center = (w.leftPx + w.rightPx) * 0.5f
        val dist = abs(tapPx.x - center)
        if (dist < bestDist) {
            bestDist = dist
            bestWord = w
        }
    }
    val word = bestWord ?: return null
    return DkLongPressHit(
        wordId = word.wordId,
        verseKey = word.verseKey,
        wordPosition = word.position,
        lineNumber = line.lineNumber,
        isBasmalaLine = false,
        surahNumber = word.verseKey.surah,
    )
}
