package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiBasmalaMarker
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

private val SUP_FOOTNOTE_REGEX = Regex("""<sup\s+[^>]*foot_note\s*=\s*["']?([^"'\s>]+)["']?[^>]*>([^<]*)</sup>""", RegexOption.IGNORE_CASE)
private val HTML_TAG_REGEX = Regex("""<[^>]+>""")

/**
 * Exact `origin/develop` Android Verse-by-Verse Reading List view (`ContinuousListView.tsx`,
 * `VerseItem.tsx`, `WBWVerseView.tsx`, `SurahDivider.tsx`) powered by Rust
 * `BayaanEngine.getVerseByVersePageForRewayah`:
 * - Ornamental `SurahDivider` (`quran-common.ttf` + `surah-name-qcf.ttf`) + centered Basmala directly on pageBg.
 * - Flat hairline-separated verse rows directly on `themeSpec.pageBg` (ZERO bordered cards, ZERO teal bookmark fill).
 * - Header row: 6dp pill badge + subtle 12dp bookmark/note indicators + `...` menu ONLY.
 * - Continuous RTL Arabic text with exact character-offset tap -> Word Study (natural spacing, ZERO 13dp gaps).
 * - Inline WBW REPLACES the Arabic verse with borderless `WBWVerseView` columns (ZERO duplication/chips/speakers).
 * - Tappable unnumbered Fatiha Basmala words opening `wordStudyOnly = true`.
 * - 18sp translations with clickable inline superscript footnote numbers + italic `11sp` source attribution.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun VerseByVerseScreen(
    pageNumber: Int,
    rewayah: RewayahId,
    entries: List<VerseByVerseDisplayEntry>,
    isLoading: Boolean,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    fontScale: Float,
    translationFontScale: Float,
    arabicTextWeight: MushafTextWeight,
    showTranslations: Boolean,
    wbwInlineEnabled: Boolean,
    wbwShowTranslation: Boolean,
    wbwShowTransliteration: Boolean,
    activePlayingVerse: VerseKey?,
    bookmarkedVerses: Set<VerseKey>,
    notedVerses: Set<VerseKey>,
    highlightsByVerse: Map<VerseKey, VerseHighlight>,
    selectedVerseKeys: Set<VerseKey>,
    searchHighlightedVerse: VerseKey?,
    contentPadding: PaddingValues,
    onWordTap: (VerseKey, Int, Boolean) -> Unit,
    onOpenVerseActions: (VerseKey) -> Unit,
    onNavigatePage: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFont = rememberArabicReadingFontFamily()
    val tajweedAllowed = tajweedEnabled && rewayah == RewayahId.HAFS

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(themeSpec.pageBg),
        contentAlignment = Alignment.TopCenter,
    ) {
        if (isLoading && entries.isEmpty()) {
            Box(
                modifier = Modifier.fillMaxSize(),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(28.dp),
                    strokeWidth = 2.5.dp,
                    color = themeSpec.text.copy(alpha = 0.45f),
                )
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .widthIn(max = 680.dp)
                    .fillMaxSize(),
                contentPadding = PaddingValues(
                    start = 12.dp,
                    end = 12.dp,
                    top = contentPadding.calculateTopPadding() + 8.dp,
                    bottom = contentPadding.calculateBottomPadding() + 28.dp,
                ),
            ) {
                itemsIndexed(
                    items = entries,
                    key = { index, entry ->
                        when (entry) {
                            is VerseByVerseDisplayEntry.SurahHeader -> "hdr_${entry.banner.surahNumber}_$index"
                            is VerseByVerseDisplayEntry.VerseRow -> "v_${entry.readingVerse.rowKey}_$index"
                        }
                    },
                ) { _, entry ->
                    when (entry) {
                        is VerseByVerseDisplayEntry.SurahHeader -> {
                            ReadingListSurahDivider(
                                banner = entry.banner,
                                basmala = entry.basmala,
                                themeSpec = themeSpec,
                                arabicFont = arabicFont,
                            )
                        }

                        is VerseByVerseDisplayEntry.VerseRow -> {
                            if (entry.readingVerse.isUnnumberedBasmala) {
                                UnnumberedBasmalaRow(
                                    readingVerse = entry.readingVerse,
                                    themeSpec = themeSpec,
                                    arabicFont = arabicFont,
                                    fontScale = fontScale,
                                    onWordTap = { wordPos ->
                                        onWordTap(VerseKey(1, 1), wordPos, true)
                                    },
                                )
                            } else {
                                val vk = entry.verseKey
                                val isPlayingThis = activePlayingVerse == vk
                                FlatReadingListVerseRow(
                                    entry = entry,
                                    themeSpec = themeSpec,
                                    arabicFont = arabicFont,
                                    tajweedAllowed = tajweedAllowed,
                                    allahNameColor = allahNameColor,
                                    fontScale = fontScale,
                                    translationFontScale = translationFontScale,
                                    arabicTextWeight = arabicTextWeight,
                                    showTranslations = showTranslations,
                                    wbwInlineEnabled = wbwInlineEnabled,
                                    wbwShowTranslation = wbwShowTranslation,
                                    wbwShowTransliteration = wbwShowTransliteration,
                                    isPlayingVerse = isPlayingThis,
                                    isBookmarked = bookmarkedVerses.contains(vk),
                                    hasNote = notedVerses.contains(vk),
                                    highlight = highlightsByVerse[vk],
                                    isSelected = selectedVerseKeys.contains(vk),
                                    isSearchFlash = searchHighlightedVerse == vk,
                                    onWordTap = { wordPos -> onWordTap(vk, wordPos, false) },
                                    onOpenActions = { onOpenVerseActions(vk) },
                                )
                            }
                        }
                    }
                }

                // Subtle bottom page stepper (strictly 1..604)
                item(key = "page_footer_$pageNumber") {
                    Spacer(modifier = Modifier.height(10.dp))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 4.dp, vertical = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        val hasPrev = pageNumber > 1
                        val hasNext = pageNumber < TOTAL_MUSHAF_PAGES

                        Surface(
                            onClick = { if (hasPrev) onNavigatePage(pageNumber - 1) },
                            enabled = hasPrev,
                            shape = RoundedCornerShape(10.dp),
                            color = if (hasPrev) themeSpec.sheetCardBackground else Color.Transparent,
                            border = BorderStroke(
                                1.dp,
                                if (hasPrev) themeSpec.sheetCardBorder else themeSpec.hairlineDivider.copy(alpha = 0.5f),
                            ),
                        ) {
                            Text(
                                text = strings.get("player:a11y.previous", fallback = "Previous"),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (hasPrev) themeSpec.text else themeSpec.textSecondary.copy(alpha = 0.4f),
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp),
                            )
                        }

                        Text(
                            text = "${strings.pageLabel(pageNumber)} / ${strings.formatNumber(TOTAL_MUSHAF_PAGES)}",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Normal,
                            color = themeSpec.textSecondary,
                        )

                        Surface(
                            onClick = { if (hasNext) onNavigatePage(pageNumber + 1) },
                            enabled = hasNext,
                            shape = RoundedCornerShape(10.dp),
                            color = if (hasNext) themeSpec.sheetCardBackground else Color.Transparent,
                            border = BorderStroke(
                                1.dp,
                                if (hasNext) themeSpec.sheetCardBorder else themeSpec.hairlineDivider.copy(alpha = 0.5f),
                            ),
                        ) {
                            Text(
                                text = strings.get("common:actions.next", fallback = "Next"),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (hasNext) themeSpec.text else themeSpec.textSecondary.copy(alpha = 0.4f),
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Exact `develop-ref` `SurahDivider.tsx`: ornamental `quran-common.ttf` cartouche (`U+E000`) +
 * calligraphic `surah-name-qcf.ttf` Surah title + optional centered Basmala directly on `pageBg`
 * with zero card border and zero English metadata block.
 */
@Composable
private fun ReadingListSurahDivider(
    banner: FfiSurahBannerDescriptor,
    basmala: FfiBasmalaMarker?,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
) {
    val context = LocalContext.current
    val density = LocalDensity.current.density
    val ornamentTypeface = remember(context) { MushafFontLoader.loadSurahOrnamentTypeface(context) }
    val calligraphyTypeface = remember(context) { MushafFontLoader.loadSurahCalligraphyTypeface(context) }
    val basmalaTypeface = remember(context) { MushafFontLoader.loadBasmalaTypeface(context) }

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

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 6.dp, bottom = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val dividerChar = banner.dividerFrameChar.takeIf { it.isNotEmpty() } ?: "\uE000"
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 4.dp),
        ) {
            val canvasHeightDp = remember(ornamentTypeface, maxWidth, dividerChar, density) {
                if (ornamentTypeface == null) {
                    66.dp
                } else {
                    val measurePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        typeface = ornamentTypeface
                        textSize = 100f
                    }
                    val refWidth = measurePaint.measureText(dividerChar)
                    val targetWidth = (maxWidth.value * density) * 0.96f
                    if (refWidth > 0f && targetWidth > 0f) {
                        val fitSize = 100f * (targetWidth / refWidth)
                        measurePaint.textSize = fitSize
                        val bounds = Rect()
                        measurePaint.getTextBounds(dividerChar, 0, dividerChar.length, bounds)
                        val visualH = (bounds.height().toFloat() * 0.85f)
                            .coerceIn(54f * density, 96f * density)
                        ((visualH + 6f * density) / density).dp
                    } else {
                        66.dp
                    }
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(canvasHeightDp)
                    .drawWithCache {
                        val preparedBanner = prepareSurahHeaderBanner(
                            banner = banner,
                            yTopPx = 0f,
                            lineHeightPx = size.height,
                            xOriginPx = 0f,
                            pageWidthPx = size.width,
                            hasLineAbove = false,
                            density = density,
                            ornamentTypeface = ornamentTypeface,
                            calligraphyTypeface = calligraphyTypeface,
                            fallbackArabicTypeface = basmalaTypeface,
                            ornamentPaint = ornamentPaint,
                            calligraphyPaint = calligraphyPaint,
                            scratchRect = scratchRect,
                            scratchFontMetrics = scratchFontMetrics,
                            unclampedWidthFit = true,
                        )
                        onDrawBehind {
                            drawIntoCanvas { composeCanvas ->
                                drawPreparedSurahHeaderBanner(
                                    canvas = composeCanvas.nativeCanvas,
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
                    },
            )
        }

        if (basmala != null && basmala.text.isNotBlank()) {
            Spacer(modifier = Modifier.height(6.dp))
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                Text(
                    text = basmala.text,
                    fontFamily = arabicFont,
                    fontSize = 23.sp,
                    color = themeSpec.text,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 4.dp),
                )
            }
        }
    }
}

/**
 * Unnumbered Fatiha Basmala row for non-Hafs Rewayat: interactive word taps open Word Study
 * strictly in `wordStudyOnly = true` mode (matching `develop-ref` `VerseItem` / `MAJOR-2`).
 */
@Composable
private fun UnnumberedBasmalaRow(
    readingVerse: FfiReadingVerse,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    fontScale: Float,
    onWordTap: (Int) -> Unit,
) {
    val arabicSizeSp = (23f * fontScale).coerceIn(18f, 38f)
    val text = readingVerse.arabicText
    val wordRanges = remember(readingVerse.words, text) {
        if (readingVerse.words.isNotEmpty()) {
            var cursor = 0
            readingVerse.words.mapNotNull { w ->
                val start = text.indexOf(w.text, cursor).takeIf { it >= 0 } ?: return@mapNotNull null
                val end = start + w.text.length
                cursor = end
                val pos = w.qulPosition.toInt().takeIf { it > 0 } ?: w.dkPosition.toInt().coerceAtLeast(1)
                WordCharRange(start, end, pos, w.isAyahEnd)
            }
        } else {
            val out = mutableListOf<WordCharRange>()
            var idx = 0
            var pos = 1
            while (idx < text.length) {
                while (idx < text.length && text[idx].isWhitespace()) idx++
                val start = idx
                while (idx < text.length && !text[idx].isWhitespace()) idx++
                if (idx > start) {
                    out.add(WordCharRange(start, idx, pos++, isAyahEnd = false))
                }
            }
            out
        }
    }
    var layoutResult by remember { mutableStateOf<TextLayoutResult?>(null) }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Text(
            text = text,
            fontFamily = arabicFont,
            fontSize = arabicSizeSp.sp,
            color = themeSpec.text,
            textAlign = TextAlign.Center,
            onTextLayout = { layoutResult = it },
            modifier = Modifier
                .fillMaxWidth()
                .testTag("unnumbered_basmala_row")
                .pointerInput(wordRanges) {
                    detectTapGestures { offset ->
                        val layout = layoutResult ?: return@detectTapGestures
                        val charOffset = layout.getOffsetForPosition(offset)
                        val hit = wordRanges.firstOrNull { charOffset in it.start until it.end }
                            ?: wordRanges.minByOrNull { kotlin.math.abs(charOffset - (it.start + it.end) / 2) }
                        if (hit != null && !hit.isAyahEnd) {
                            onWordTap(hit.wordPosition)
                        }
                    }
                }
                .padding(vertical = 10.dp, horizontal = 8.dp),
        )
    }
}

@Immutable
private data class WordCharRange(
    val start: Int,
    val end: Int,
    val wordPosition: Int,
    val isAyahEnd: Boolean,
)

/**
 * Exact `develop-ref` `VerseItem.tsx`: flat row directly on `themeSpec.pageBg` with subtle 8dp
 * fill ONLY for active audio (`text@10%/12%` monochrome), selection, search flash, or explicit
 * user highlight — NEVER bordered cards and NEVER teal fill on bookmarked verses.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FlatReadingListVerseRow(
    entry: VerseByVerseDisplayEntry.VerseRow,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    tajweedAllowed: Boolean,
    allahNameColor: Color?,
    fontScale: Float,
    translationFontScale: Float,
    arabicTextWeight: MushafTextWeight,
    showTranslations: Boolean,
    wbwInlineEnabled: Boolean,
    wbwShowTranslation: Boolean,
    wbwShowTransliteration: Boolean,
    isPlayingVerse: Boolean,
    isBookmarked: Boolean,
    hasNote: Boolean,
    highlight: VerseHighlight?,
    isSelected: Boolean,
    isSearchFlash: Boolean,
    onWordTap: (Int) -> Unit,
    onOpenActions: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val readingVerse = entry.readingVerse
    val verseKey = entry.verseKey

    // Strictly monochrome active playback tint (`text@10%/12%`); bookmarks never fill card teal!
    val rowBgTint: Color = when {
        isSelected -> themeSpec.selectedVerseFill
        isPlayingVerse -> themeSpec.activeVerseFill
        isSearchFlash -> themeSpec.searchFlashFill
        highlight != null && highlight.colorHex.isNotBlank() ->
            MushafVisualTokens.resolveHighlightTint(highlight.colorHex)
        else -> Color.Transparent
    }

    val badgeLabel = readingVerse.displayLabel?.takeIf { it.isNotBlank() }
        ?: verseKey.asKeyString()

    val composeWeight = when (arabicTextWeight) {
        MushafTextWeight.NORMAL -> FontWeight.Normal
        MushafTextWeight.MEDIUM -> FontWeight.Medium
        MushafTextWeight.BOLD -> FontWeight.SemiBold
    }

    Column(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(rowBgTint)
                .padding(horizontal = 8.dp, vertical = 12.dp),
        ) {
            // 1. Minimalist Verse Header Row (`VerseItem.tsx:582,940-952`):
            // 6dp pill badge (4dp horizontal pad, text@8% fill) + 4dp gap to 12dp indicators + `...` ONLY
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(themeSpec.text.copy(alpha = 0.08f))
                            .padding(horizontal = 4.dp, vertical = 3.dp),
                    ) {
                        Text(
                            text = badgeLabel,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = themeSpec.textSecondary,
                        )
                    }
                    if (isBookmarked) {
                        Icon(
                            imageVector = BayaanMushafIcons.BookmarkOutline,
                            contentDescription = strings.get("common:terms.bookmark", fallback = "Bookmark"),
                            tint = themeSpec.text.copy(alpha = 0.70f),
                            modifier = Modifier.size(12.dp),
                        )
                    }
                    if (hasNote) {
                        Icon(
                            imageVector = BayaanMushafIcons.FileText,
                            contentDescription = strings.get("collection:collectionScreen.notes", fallback = "Notes"),
                            tint = themeSpec.text.copy(alpha = 0.70f),
                            modifier = Modifier.size(12.dp),
                        )
                    }
                }

                IconButton(
                    onClick = onOpenActions,
                    modifier = Modifier.size(26.dp),
                ) {
                    Icon(
                        imageVector = BayaanMushafIcons.EllipsisHorizontal,
                        contentDescription = strings.get("player:a11y.moreOptions", fallback = "More options"),
                        tint = themeSpec.text.copy(alpha = 0.50f),
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            Spacer(modifier = Modifier.height(6.dp))

            // 2. Arabic Verse OR Inline WBW Replacement (`WBWVerseView.tsx`: WBW REPLACES Arabic, never duplicates!)
            if (wbwInlineEnabled && entry.wbwWords.isNotEmpty()) {
                WbwInlineColumnsBlock(
                    readingVerse = readingVerse,
                    words = entry.wbwWords,
                    tajweedAllowed = tajweedAllowed,
                    allahNameColor = allahNameColor,
                    showTranslation = wbwShowTranslation,
                    showTransliteration = wbwShowTransliteration,
                    fontScale = fontScale,
                    fontWeight = composeWeight,
                    themeSpec = themeSpec,
                    arabicFont = arabicFont,
                    onWordTap = onWordTap,
                )
            } else {
                ContinuousArabicVerseParagraph(
                    readingVerse = readingVerse,
                    themeSpec = themeSpec,
                    arabicFont = arabicFont,
                    tajweedAllowed = tajweedAllowed,
                    allahNameColor = allahNameColor,
                    fontScale = fontScale,
                    fontWeight = composeWeight,
                    onWordTap = onWordTap,
                )
            }

            // 3. Parallel Multi-Translations (18sp default, clickable inline superscripts, italic 11sp attribution)
            if (showTranslations && entry.translations.isNotEmpty()) {
                Spacer(modifier = Modifier.height(10.dp))
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    entry.translations.forEach { translation ->
                        ReadingListTranslationBlock(
                            translation = translation,
                            themeSpec = themeSpec,
                            translationFontScale = translationFontScale,
                        )
                    }
                }
            }
        }

        // Hairline separator between flat verse rows
        HorizontalDivider(
            thickness = 1.dp,
            color = themeSpec.text.copy(alpha = 0.08f),
        )
    }
}

/**
 * Renders the Arabic verse as ONE continuous RTL `AnnotatedString` paragraph (natural Arabic word
 * spacing — zero 13dp `FlowRow` gaps, zero karaoke word boxes) while resolving taps on any word
 * to its exact 1-based QUL word position via `TextLayoutResult.getOffsetForPosition`.
 */
@Composable
private fun ContinuousArabicVerseParagraph(
    readingVerse: FfiReadingVerse,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    tajweedAllowed: Boolean,
    allahNameColor: Color?,
    fontScale: Float,
    fontWeight: FontWeight,
    onWordTap: (Int) -> Unit,
) {
    val arabicSizeSp = (26f * fontScale).coerceIn(19f, 44f)
    val lineHeightSp = arabicSizeSp * 1.65f

    val built = remember(
        readingVerse,
        tajweedAllowed,
        allahNameColor,
        themeSpec.text,
    ) {
        if (readingVerse.words.isEmpty()) {
            val text = readingVerse.arabicTextWithMedallion.ifBlank { readingVerse.arabicText }
            val annotated = buildAnnotatedQuranText(
                text = text,
                defaultColor = themeSpec.text,
                tajweedSpans = if (tajweedAllowed) readingVerse.tajweedSpans else emptyList(),
                allahSpans = readingVerse.allahNameSpans,
                allahColor = allahNameColor,
            )
            annotated to emptyList<WordCharRange>()
        } else {
            val ranges = ArrayList<WordCharRange>(readingVerse.words.size)
            val annotated = buildAnnotatedString {
                readingVerse.words.forEachIndexed { idx, word ->
                    if (idx > 0) append(' ')
                    val startInOut = length
                    // Strip duplicate U+06DD rosette when KFGQPC UthmanicHafs1Ver18 wraps numerals
                    val displayText = if (word.isAyahEnd) {
                        word.text.replace("\u06DD", "").ifBlank { word.text }
                    } else {
                        word.text
                    }
                    append(displayText)
                    val endInOut = length

                    val wordStart = word.startChar.toInt()
                    val wordEnd = word.endChar.toInt()
                    val overlappingAllah = if (allahNameColor != null && readingVerse.allahNameSpans.isNotEmpty()) {
                        readingVerse.allahNameSpans.any { span ->
                            span.startChar.toInt() < wordEnd && span.endChar.toInt() > wordStart
                        }
                    } else {
                        false
                    }
                    val baseColor = if (overlappingAllah && allahNameColor != null) {
                        allahNameColor
                    } else {
                        themeSpec.text
                    }
                    addStyle(SpanStyle(color = baseColor), startInOut, endInOut)

                    if (tajweedAllowed && !overlappingAllah && word.tajweedSpans.isNotEmpty()) {
                        val wordLen = displayText.length
                        for (span in word.tajweedSpans) {
                            val s = span.startChar.toInt().coerceIn(0, wordLen)
                            val e = span.endChar.toInt().coerceIn(s, wordLen)
                            if (e > s) {
                                addStyle(
                                    SpanStyle(color = Color(span.colorArgb.toInt())),
                                    startInOut + s,
                                    startInOut + e,
                                )
                            }
                        }
                    }

                    val pos = word.qulPosition.toInt().takeIf { it > 0 }
                        ?: word.dkPosition.toInt().coerceAtLeast(1)
                    ranges.add(WordCharRange(startInOut, endInOut, pos, word.isAyahEnd))
                }
            }
            annotated to ranges
        }
    }

    var layoutResult by remember { mutableStateOf<TextLayoutResult?>(null) }

    @Suppress("DEPRECATION")
    val arabicParagraphStyle = remember(arabicFont, arabicSizeSp, lineHeightSp, fontWeight) {
        TextStyle(
            fontFamily = arabicFont,
            fontSize = arabicSizeSp.sp,
            lineHeight = lineHeightSp.sp,
            fontWeight = fontWeight,
            textAlign = TextAlign.Right,
            platformStyle = PlatformTextStyle(includeFontPadding = false),
            lineHeightStyle = LineHeightStyle(
                alignment = LineHeightStyle.Alignment.Center,
                trim = LineHeightStyle.Trim.Both,
            ),
        )
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        Text(
            text = built.first,
            style = arabicParagraphStyle,
            onTextLayout = { layoutResult = it },
            modifier = Modifier
                .fillMaxWidth()
                .trimReadingListArabicPadding(
                    fontSizeSp = arabicSizeSp,
                    ascentEm = 1.02f,
                    descentEm = 0.48f,
                )
                .testTag("reading_list_arabic_verse_${readingVerse.rowKey}")
                .pointerInput(built.second) {
                    detectTapGestures { offset ->
                        val layout = layoutResult ?: return@detectTapGestures
                        val ranges = built.second
                        if (ranges.isEmpty()) return@detectTapGestures
                        val charOffset = layout.getOffsetForPosition(offset)
                        val hit = ranges.firstOrNull { charOffset in it.start until it.end }
                            ?: ranges.filter { !it.isAyahEnd }
                                .minByOrNull { kotlin.math.abs(charOffset - (it.start + it.end) / 2) }
                        if (hit != null && !hit.isAyahEnd) {
                            onWordTap(hit.wordPosition)
                        }
                    }
                },
        )
    }
}

/**
 * Exact `develop-ref` `WBWVerseView.tsx`: replaces the Arabic verse paragraph with borderless
 * transparent RTL columns (`Tajweed Arabic -> 80%-width text@6% hairline divider -> italic
 * transliteration (textSecondary@50%) -> translation (text@70%)`) plus inline Ayah End Marker.
 * ZERO white chip boxes, ZERO borders, ZERO speaker icons.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WbwInlineColumnsBlock(
    readingVerse: FfiReadingVerse,
    words: List<WbwWord>,
    tajweedAllowed: Boolean,
    allahNameColor: Color?,
    showTranslation: Boolean,
    showTransliteration: Boolean,
    fontScale: Float,
    fontWeight: FontWeight,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    onWordTap: (Int) -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val arabicWordSp = (23f * fontScale).coerceIn(18f, 38f)
    val glossLayoutDir = if (strings.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    val nonMarkerReadingWords = remember(readingVerse.words) {
        readingVerse.words.filter { !it.isAyahEnd }
    }
    val readingWordByPos = remember(nonMarkerReadingWords) {
        nonMarkerReadingWords.associateBy { w ->
            w.qulPosition.toInt().takeIf { it > 0 } ?: w.dkPosition.toInt()
        }
    }
    val endMarkerText = remember(readingVerse.words) {
        val marker = readingVerse.words.lastOrNull { it.isAyahEnd }?.text.orEmpty()
        if (marker.isNotEmpty()) {
            // Strip duplicate U+06DD rosette when KFGQPC UthmanicHafs1Ver18 auto-wraps numerals
            marker.replace("\u06DD", "").ifBlank { marker }
        } else {
            ""
        }
    }

    @Suppress("DEPRECATION")
    val wbwArabicStyle = remember(arabicFont, arabicWordSp, fontWeight) {
        TextStyle(
            fontFamily = arabicFont,
            fontSize = arabicWordSp.sp,
            fontWeight = fontWeight,
            textAlign = TextAlign.Center,
            platformStyle = PlatformTextStyle(includeFontPadding = false),
            lineHeightStyle = LineHeightStyle(
                alignment = LineHeightStyle.Alignment.Center,
                trim = LineHeightStyle.Trim.Both,
            ),
        )
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            words.forEachIndexed { idx, wbw ->
                val matchedReadingWord = readingWordByPos[wbw.position]
                    ?: nonMarkerReadingWords.getOrNull(idx)
                val displayArabic = matchedReadingWord?.text?.takeIf { it.isNotBlank() }
                    ?: wbw.textUthmani
                    ?: wbw.textIndoPak.orEmpty()

                val styledArabic = remember(
                    displayArabic,
                    matchedReadingWord,
                    tajweedAllowed,
                    allahNameColor,
                    readingVerse.allahNameSpans,
                    themeSpec.text,
                ) {
                    val overlappingAllah = if (
                        allahNameColor != null &&
                        matchedReadingWord != null &&
                        readingVerse.allahNameSpans.isNotEmpty()
                    ) {
                        val wStart = matchedReadingWord.startChar.toInt()
                        val wEnd = matchedReadingWord.endChar.toInt()
                        readingVerse.allahNameSpans.any { span ->
                            span.startChar.toInt() < wEnd && span.endChar.toInt() > wStart
                        }
                    } else {
                        false
                    }
                    buildAnnotatedString {
                        append(displayArabic)
                        val baseColor = if (overlappingAllah && allahNameColor != null) {
                            allahNameColor
                        } else {
                            themeSpec.text
                        }
                        addStyle(SpanStyle(color = baseColor), 0, displayArabic.length)
                        if (tajweedAllowed && !overlappingAllah && matchedReadingWord != null &&
                            matchedReadingWord.tajweedSpans.isNotEmpty()
                        ) {
                            val wordLen = displayArabic.length
                            for (span in matchedReadingWord.tajweedSpans) {
                                val s = span.startChar.toInt().coerceIn(0, wordLen)
                                val e = span.endChar.toInt().coerceIn(s, wordLen)
                                if (e > s) {
                                    addStyle(SpanStyle(color = Color(span.colorArgb.toInt())), s, e)
                                }
                            }
                        }
                    }
                }

                Column(
                    modifier = Modifier
                        .width(IntrinsicSize.Max)
                        .widthIn(min = 36.dp, max = 220.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .clickable { onWordTap(wbw.position) }
                        .padding(horizontal = 2.dp, vertical = 2.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = styledArabic,
                        style = wbwArabicStyle,
                        maxLines = 1,
                        modifier = Modifier.trimReadingListArabicPadding(
                            fontSizeSp = arabicWordSp,
                            ascentEm = 0.98f,
                            descentEm = 0.46f,
                        ),
                    )
                    if (showTransliteration || showTranslation) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth(0.80f)
                                .padding(vertical = 3.dp)
                                .height(0.8.dp)
                                .background(themeSpec.text.copy(alpha = 0.06f)),
                        )
                    }
                    if (showTransliteration && !wbw.transliteration.isNullOrBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                            Text(
                                text = wbw.transliteration,
                                fontSize = 10.5.sp,
                                fontStyle = FontStyle.Italic,
                                fontWeight = FontWeight.Normal,
                                color = themeSpec.textSecondary.copy(alpha = 0.50f),
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis,
                                textAlign = TextAlign.Center,
                            )
                        }
                    }
                    if (showTranslation && wbw.translation.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides glossLayoutDir) {
                            Text(
                                text = wbw.translation.trim(),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Normal,
                                color = themeSpec.text.copy(alpha = 0.70f),
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                textAlign = TextAlign.Center,
                                lineHeight = 14.sp,
                            )
                        }
                    }
                }
            }

            if (endMarkerText.isNotEmpty()) {
                Box(
                    modifier = Modifier.padding(horizontal = 2.dp, vertical = 2.dp),
                    contentAlignment = Alignment.TopCenter,
                ) {
                    // Tightly bound Ayah End Marker (`uni06DD` actual glyph spans +0.69em..-0.21em)
                    // so wrapped rosettes never create blank canyons above/below (`WBWVerseView.tsx`).
                    Text(
                        text = endMarkerText,
                        style = wbwArabicStyle.copy(color = themeSpec.text),
                        maxLines = 1,
                        modifier = Modifier.trimReadingListArabicPadding(
                            fontSizeSp = arabicWordSp,
                            ascentEm = 0.74f,
                            descentEm = 0.24f,
                        ),
                    )
                }
            }
        }
    }
}

/**
 * Exact `develop-ref` `VerseItem.tsx` translation block:
 * - Default `18.sp` body scaled by `translationFontScale`
 * - Clickable inline superscript footnote numbers (`<sup>`) toggling inline footnote card (no `"Footnotes (N)"` button)
 * - Italic `11.sp` `text@60%` edition attribution (`"Saheeh International"`)
 */
@Composable
private fun ReadingListTranslationBlock(
    translation: VerseTranslation,
    themeSpec: ReadingThemeSpec,
    translationFontScale: Float,
) {
    var activeFootnoteKey by remember(translation.editionId, translation.verseKey) {
        mutableStateOf<String?>(null)
    }
    val dir = if (translation.direction == TextDirection.RTL) LayoutDirection.Rtl else LayoutDirection.Ltr
    val bodySizeSp = (18f * translationFontScale).coerceIn(14f, 28f)
    val supSizeSp = (bodySizeSp * 0.62f).coerceAtLeast(10f)
    val supColor = themeSpec.textSecondary

    val annotatedBody = remember(translation.rawText, translation.text, translation.footnotes, supSizeSp, supColor) {
        buildTranslationAnnotatedWithSuperscripts(
            rawText = translation.rawText,
            plainText = translation.text,
            footnotes = translation.footnotes,
            supSizeSp = supSizeSp,
            supColor = supColor,
        )
    }
    var textLayout by remember { mutableStateOf<TextLayoutResult?>(null) }

    CompositionLocalProvider(LocalLayoutDirection provides dir) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = annotatedBody,
                fontSize = bodySizeSp.sp,
                lineHeight = (bodySizeSp * 1.50f).sp,
                color = themeSpec.text.copy(alpha = 0.90f),
                onTextLayout = { textLayout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .pointerInput(annotatedBody) {
                        detectTapGestures { offset ->
                            val layout = textLayout ?: return@detectTapGestures
                            val charIndex = layout.getOffsetForPosition(offset)
                            val hit = annotatedBody
                                .getStringAnnotations(tag = "footnote", start = charIndex, end = charIndex)
                                .firstOrNull()
                            if (hit != null) {
                                activeFootnoteKey = if (activeFootnoteKey == hit.item) null else hit.item
                            }
                        }
                    },
            )

            // Expandable inline footnote card shown only when a superscript marker is tapped
            val expandedKey = activeFootnoteKey
            val expandedBody = expandedKey?.let { translation.footnotes[it] }
            if (expandedKey != null && !expandedBody.isNullOrBlank()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 4.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(themeSpec.text.copy(alpha = 0.05f))
                        .clickable { activeFootnoteKey = null }
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                ) {
                    Text(
                        text = "$expandedKey. $expandedBody",
                        fontSize = 13.sp,
                        lineHeight = 19.sp,
                        color = themeSpec.textSecondary,
                    )
                }
            }

            if (translation.editionName.isNotBlank()) {
                Text(
                    text = translation.editionName,
                    fontSize = 11.sp,
                    fontStyle = FontStyle.Italic,
                    color = themeSpec.text.copy(alpha = 0.60f),
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
        }
    }
}

private fun buildTranslationAnnotatedWithSuperscripts(
    rawText: String,
    plainText: String,
    footnotes: Map<String, String>,
    supSizeSp: Float,
    supColor: Color,
): AnnotatedString {
    val supStyle = SpanStyle(
        fontSize = supSizeSp.sp,
        fontWeight = FontWeight.SemiBold,
        color = supColor,
        baselineShift = BaselineShift.Superscript,
    )
    val matches = SUP_FOOTNOTE_REGEX.findAll(rawText).toList()
    if (matches.isEmpty()) {
        return buildAnnotatedString {
            append(plainText)
            if (footnotes.isNotEmpty()) {
                footnotes.keys.sortedBy { it.toIntOrNull() ?: Int.MAX_VALUE }.forEachIndexed { idx, key ->
                    append(if (idx == 0) " " else ",")
                    val s = length
                    append(key)
                    val e = length
                    addStyle(supStyle, s, e)
                    addStringAnnotation(tag = "footnote", annotation = key, start = s, end = e)
                }
            }
        }
    }

    return buildAnnotatedString {
        var cursor = 0
        for (match in matches) {
            if (match.range.first > cursor) {
                val segment = rawText.substring(cursor, match.range.first)
                    .replace(HTML_TAG_REGEX, "")
                    .replace("&nbsp;", " ")
                append(segment)
            }
            val fnId = match.groupValues[1].trim()
            val label = match.groupValues[2].trim().ifEmpty { fnId }
            val lookupKey = when {
                footnotes.containsKey(fnId) -> fnId
                footnotes.containsKey(label) -> label
                else -> fnId
            }
            val start = length
            append(label)
            val end = length
            addStyle(supStyle, start, end)
            addStringAnnotation(tag = "footnote", annotation = lookupKey, start = start, end = end)
            cursor = match.range.last + 1
        }
        if (cursor < rawText.length) {
            val tail = rawText.substring(cursor)
                .replace(HTML_TAG_REGEX, "")
                .replace("&nbsp;", " ")
            append(tail)
        }
    }
}

/**
 * Symmetrically trims excess font ascent above [FirstBaseline] and excess font descent below
 * [LastBaseline] on Quranic Arabic reading text (`UthmanicHafs1Ver18.ttf` / `DigitalKhattFont.otf`)
 * while preserving internal multi-line spacing and matching Skia `TextHeightBehavior.DisableAll`.
 */
private fun Modifier.trimReadingListArabicPadding(
    fontSizeSp: Float,
    ascentEm: Float,
    descentEm: Float,
): Modifier = this.layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val firstBaseline = placeable[FirstBaseline]
    val lastBaseline = placeable[LastBaseline]
    if (firstBaseline == AlignmentLine.Unspecified || lastBaseline == AlignmentLine.Unspecified) {
        layout(placeable.width, placeable.height) {
            placeable.placeRelative(0, 0)
        }
    } else {
        val desiredAscentPx = (fontSizeSp * ascentEm).sp.roundToPx()
        val desiredDescentPx = (fontSizeSp * descentEm).sp.roundToPx()
        val trimTopPx = (firstBaseline - desiredAscentPx).coerceAtLeast(0)
        val currentBottomBelowBaseline = placeable.height - lastBaseline
        val trimBottomPx = (currentBottomBelowBaseline - desiredDescentPx).coerceAtLeast(0)
        val newHeight = (placeable.height - trimTopPx - trimBottomPx).coerceAtLeast(1)
        layout(placeable.width, newHeight) {
            placeable.placeRelative(0, -trimTopPx)
        }
    }
}
