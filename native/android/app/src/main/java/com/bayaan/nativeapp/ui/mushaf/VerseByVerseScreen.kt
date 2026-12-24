package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiBasmalaMarker
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.study.GlossedWord
import com.bayaan.nativeapp.ui.study.hafsPartsOf
import com.bayaan.nativeapp.ui.study.loadHafsWords
import com.bayaan.nativeapp.ui.study.pairWithGlosses
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException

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
    script: MushafScript = MushafScript.MADANI_1421,
    showTransliteration: Boolean = false,
    isAudioPlaying: Boolean = true,
    onToggleChrome: () -> Unit = {},
    onOpenRowActions: (VerseKey, Set<VerseKey>) -> Unit = { verseKey, _ -> onOpenVerseActions(verseKey) },
) {
    val strings = LocalBayaanStrings.current
    val arabicFont = rememberStudyArabicFontFamily(studyArabicScript(script, rewayah))
    val hafsFont = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.HAFS))
    val statusBarHeight = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val navigationBarHeight = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()

    // The old page's rows stay until the next page has loaded: the list starts anew with the new rows.
    val shownPage = entries.firstNotNullOfOrNull { (it as? VerseByVerseDisplayEntry.VerseRow)?.readingVerse?.pageNumber }
    val listState = key(shownPage) {
        rememberLazyListState(initialFirstVisibleItemIndex = entries.rowIndexOf(searchHighlightedVerse) ?: 0)
    }
    LaunchedEffect(listState, searchHighlightedVerse) {
        entries.rowIndexOf(searchHighlightedVerse)?.let { listState.scrollToItem(it) }
    }
    LaunchedEffect(listState, activePlayingVerse, isAudioPlaying) {
        if (!isAudioPlaying || searchHighlightedVerse != null) return@LaunchedEffect
        entries.rowIndexOf(activePlayingVerse)?.let { listState.animateScrollToItem(it) }
    }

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
                state = listState,
                modifier = Modifier
                    .widthIn(max = 680.dp)
                    .fillMaxSize(),
                contentPadding = PaddingValues(
                    start = 12.dp,
                    end = 12.dp,
                    top = contentPadding.calculateTopPadding() + 8.dp + extraInset(statusBarHeight),
                    bottom = contentPadding.calculateBottomPadding() + 28.dp + extraInset(navigationBarHeight),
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
                                arabicTextWeight = arabicTextWeight,
                            )
                        }

                        is VerseByVerseDisplayEntry.VerseRow -> {
                            if (entry.readingVerse.isUnnumberedBasmala) {
                                // No verse of this rewayah: its words open Word Study alone.
                                MushafVerseText(
                                    words = entry.readingVerse.words,
                                    fontFamily = arabicFont,
                                    fontSizeSp = (23f * fontScale).coerceIn(18f, 38f),
                                    textColor = themeSpec.text,
                                    textWeight = arabicTextWeight,
                                    tajweedEnabled = false,
                                    allahNameColor = allahNameColor,
                                    onWordTap = { verseKey, position -> onWordTap(verseKey, position, true) },
                                    onTap = onToggleChrome,
                                    onLongPress = {},
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier
                                        .padding(vertical = 10.dp, horizontal = 8.dp)
                                        .testTag("unnumbered_basmala_row"),
                                )
                            } else {
                                val vk = entry.verseKey
                                val rowKeys = remember(entry.readingVerse) { entry.hafsVerseKeys() }
                                FlatReadingListVerseRow(
                                    entry = entry,
                                    rewayah = rewayah,
                                    themeSpec = themeSpec,
                                    arabicFont = arabicFont,
                                    hafsFont = hafsFont,
                                    tajweedEnabled = tajweedEnabled,
                                    allahNameColor = allahNameColor,
                                    fontScale = fontScale,
                                    translationFontScale = translationFontScale,
                                    arabicTextWeight = arabicTextWeight,
                                    showTranslations = showTranslations,
                                    showTransliteration = showTransliteration && rewayah == RewayahId.HAFS,
                                    wbwInlineEnabled = wbwInlineEnabled,
                                    wbwShowTranslation = wbwShowTranslation,
                                    wbwShowTransliteration = wbwShowTransliteration,
                                    isPlayingVerse = activePlayingVerse in rowKeys,
                                    isBookmarked = rowKeys.any(bookmarkedVerses::contains),
                                    hasNote = rowKeys.any(notedVerses::contains),
                                    highlight = rowKeys.firstNotNullOfOrNull(highlightsByVerse::get),
                                    isSelected = rowKeys.any(selectedVerseKeys::contains),
                                    isSearchFlash = searchHighlightedVerse in rowKeys,
                                    onWordTap = { verseKey, position -> onWordTap(verseKey, position, false) },
                                    onTap = onToggleChrome,
                                    onOpenActions = { onOpenRowActions(vk, rowKeys) },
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

/** The Hafs verses a row holds: several where the rewayah joins them (Warsh 2:1 holds Hafs 2:1 and 2:2). */
internal fun VerseByVerseDisplayEntry.VerseRow.hafsVerseKeys(): Set<VerseKey> =
    readingVerse.hafsKeys.mapNotNullTo(linkedSetOf(verseKey)) { key ->
        val (surah, ayah) = key.split(':').map { it.toIntOrNull() }.takeIf { it.size >= 2 } ?: return@mapNotNullTo null
        if (surah != null && ayah != null) VerseKey(surah, ayah) else null
    }

/** Index of the first row holding [verseKey], or null when it is not on the page. */
internal fun List<VerseByVerseDisplayEntry>.rowIndexOf(verseKey: VerseKey?): Int? {
    if (verseKey == null) return null
    return indexOfFirst {
        it is VerseByVerseDisplayEntry.VerseRow &&
            !it.readingVerse.isUnnumberedBasmala &&
            verseKey in it.hafsVerseKeys()
    }.takeIf { it >= 0 }
}

/** The caller's padding already allows for a 24dp system bar; a taller one (cutout, 3 buttons) needs the rest. */
private fun extraInset(systemBar: Dp): Dp = (systemBar - 24.dp).coerceAtLeast(0.dp)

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
    arabicTextWeight: MushafTextWeight,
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
            MushafBasmalaText(
                text = basmala.text,
                fontFamily = arabicFont,
                fontSizeSp = 23f,
                textColor = themeSpec.text,
                textWeight = arabicTextWeight,
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
            )
        }
    }
}

/**
 * Exact `develop-ref` `VerseItem.tsx`: flat row directly on `themeSpec.pageBg` with subtle 8dp
 * fill ONLY for active audio (`text@10%/12%` monochrome), selection, search flash, or explicit
 * user highlight — NEVER bordered cards and NEVER teal fill on bookmarked verses.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FlatReadingListVerseRow(
    entry: VerseByVerseDisplayEntry.VerseRow,
    rewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    hafsFont: FontFamily,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    fontScale: Float,
    translationFontScale: Float,
    arabicTextWeight: MushafTextWeight,
    showTranslations: Boolean,
    showTransliteration: Boolean,
    wbwInlineEnabled: Boolean,
    wbwShowTranslation: Boolean,
    wbwShowTransliteration: Boolean,
    isPlayingVerse: Boolean,
    isBookmarked: Boolean,
    hasNote: Boolean,
    highlight: VerseHighlight?,
    isSelected: Boolean,
    isSearchFlash: Boolean,
    onWordTap: (VerseKey, Int) -> Unit,
    onTap: () -> Unit,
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

    Column(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(rowBgTint)
                .combinedClickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onTap,
                    onLongClick = onOpenActions,
                )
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
            val wordGrids = if (wbwInlineEnabled) {
                rememberInlineWordGrids(entry, rewayah, themeSpec.isDark, tajweedEnabled)
            } else {
                null
            }
            if (!wordGrids.isNullOrEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    wordGrids.forEach { grid ->
                        grid.hafsNotice?.let { notice ->
                            Text(text = notice, fontSize = 11.sp, color = themeSpec.textSecondary)
                        }
                        WbwInlineColumnsBlock(
                            grid = grid,
                            tajweedEnabled = tajweedEnabled,
                            allahNameColor = allahNameColor,
                            showTranslation = wbwShowTranslation,
                            showTransliteration = wbwShowTransliteration,
                            fontScale = fontScale,
                            textWeight = arabicTextWeight,
                            themeSpec = themeSpec,
                            arabicFont = hafsFont,
                            onWordTap = onWordTap,
                            onLongPress = onOpenActions,
                        )
                    }
                }
            } else {
                MushafVerseText(
                    words = readingVerse.words,
                    fontFamily = arabicFont,
                    fontSizeSp = (26f * fontScale).coerceIn(19f, 47f),
                    textColor = themeSpec.text,
                    textWeight = arabicTextWeight,
                    tajweedEnabled = tajweedEnabled && rewayah == RewayahId.HAFS,
                    allahNameColor = allahNameColor,
                    onWordTap = onWordTap,
                    onTap = onTap,
                    onLongPress = onOpenActions,
                    modifier = Modifier.testTag("reading_list_arabic_verse_${readingVerse.rowKey}"),
                )
            }

            if (showTransliteration) {
                VerseTransliteration(verseKey = verseKey, themeSpec = themeSpec, fontScale = translationFontScale)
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
                            onTap = onTap,
                            onLongPress = onOpenActions,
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

/** The Hafs transliteration of a Hafs row (it never spells another rewayah's reading). */
@Composable
private fun VerseTransliteration(verseKey: VerseKey, themeSpec: ReadingThemeSpec, fontScale: Float) {
    val repository = LocalBayaanRepository.current ?: return
    val transliteration by produceState("", repository, verseKey) {
        value = try {
            repository.getVerseTransliteration(verseKey)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            ""
        }
    }
    if (transliteration.isBlank()) return
    val sizeSp = (16f * fontScale).coerceIn(9f, 41f)
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Text(
            text = transliteration,
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp * 1.45f).sp,
            fontStyle = FontStyle.Italic,
            color = themeSpec.textSecondary,
            modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
        )
    }
}

/** One word-by-word grid of a row: the words of one Hafs verse with their glosses. */
@Immutable
private data class InlineWordGrid(
    val words: List<GlossedWord>,
    val endMarker: FfiReadingWord?,
    val hafsNotice: String? = null,
)

/**
 * The word-by-word grids of a row, or null while they load or when there are none. A Hafs row pairs its
 * own words. Word-by-word data is Hafs, so another rewayah's row shows one grid per Hafs verse it holds,
 * cut to the row's own words and labelled as Hafs (`UnitRowWordByWord`).
 */
@Composable
private fun rememberInlineWordGrids(
    entry: VerseByVerseDisplayEntry.VerseRow,
    rewayah: RewayahId,
    isDark: Boolean,
    tajweedEnabled: Boolean,
): List<InlineWordGrid>? {
    val row = entry.readingVerse
    if (rewayah == RewayahId.HAFS) {
        return remember(row.words, entry.wbwWords) {
            if (entry.wbwWords.isEmpty()) {
                null
            } else {
                listOf(InlineWordGrid(pairWithGlosses(row.words, entry.wbwWords), row.words.lastOrNull { it.isAyahEnd }))
            }
        }
    }
    val repository = LocalBayaanRepository.current ?: return null
    val strings = LocalBayaanStrings.current
    val grids by produceState<List<InlineWordGrid>?>(null, repository, row, strings, isDark, tajweedEnabled) {
        value = null
        value = try {
            val verseKeys = row.words.map { it.verseKey.toAppModel() }.distinct()
            val parts = hafsPartsOf(row.words, repository.loadHafsWords(verseKeys, isDark, tajweedEnabled))
            val glosses = verseKeys.flatMap { repository.getWbwWords(it, strings.language) }
            val notice = strings.get("player:verse.wbwHafsNotice", fallback = "Word-by-word shown in Hafs")
            parts?.map { part ->
                val isSameVerse = parts.size == 1 && part.isWholeVerse && row.unitKey == part.verseKey.asKeyString()
                InlineWordGrid(
                    words = pairWithGlosses(part.words, glosses),
                    endMarker = part.words.lastOrNull { it.isAyahEnd },
                    hafsNotice = if (isSameVerse) notice else "$notice ${part.verseKey.asKeyString()}",
                )
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
    }
    return grids
}

/**
 * Exact `develop-ref` `WBWVerseView.tsx`: replaces the Arabic verse paragraph with borderless
 * transparent RTL columns (`Tajweed Arabic -> 80%-width text@6% hairline divider -> italic
 * transliteration (textSecondary@50%) -> translation (text@70%)`) plus inline Ayah End Marker.
 * ZERO white chip boxes, ZERO borders, ZERO speaker icons.
 */
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
private fun WbwInlineColumnsBlock(
    grid: InlineWordGrid,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    showTranslation: Boolean,
    showTransliteration: Boolean,
    fontScale: Float,
    textWeight: MushafTextWeight,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    onWordTap: (VerseKey, Int) -> Unit,
    onLongPress: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val arabicWordSp = (23f * fontScale).coerceIn(18f, 42f)
    val glossLayoutDir = if (strings.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            grid.words.forEach { (word, wbw) ->
                Column(
                    // Not clipped: tall marks reach above the word's box.
                    modifier = Modifier
                        .width(IntrinsicSize.Max)
                        .widthIn(min = 36.dp, max = 220.dp)
                        .combinedClickable(
                            onClick = { onWordTap(word.verseKey.toAppModel(), word.qulPosition.toInt()) },
                            onLongClick = onLongPress,
                        )
                        .padding(horizontal = 2.dp, vertical = 2.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    MushafWordText(
                        word = word,
                        fontFamily = arabicFont,
                        fontSizeSp = arabicWordSp,
                        textColor = themeSpec.text,
                        textWeight = textWeight,
                        tajweedEnabled = tajweedEnabled,
                        allahNameColor = allahNameColor,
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
                    if (showTransliteration && !wbw?.transliteration.isNullOrBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                            Text(
                                text = wbw?.transliteration.orEmpty(),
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
                    if (showTranslation && !wbw?.translation.isNullOrBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides glossLayoutDir) {
                            Text(
                                text = wbw?.translation.orEmpty().trim(),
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

            grid.endMarker?.let { marker ->
                Box(modifier = Modifier.padding(horizontal = 2.dp, vertical = 2.dp)) {
                    MushafWordText(
                        word = marker,
                        fontFamily = arabicFont,
                        fontSizeSp = arabicWordSp,
                        textColor = themeSpec.text,
                        textWeight = textWeight,
                        tajweedEnabled = false,
                        allahNameColor = null,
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
    onTap: () -> Unit,
    onLongPress: () -> Unit,
) {
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnLongPress by rememberUpdatedState(onLongPress)
    val haptics = LocalHapticFeedback.current
    var activeFootnoteKey by remember(translation.editionId, translation.verseKey) {
        mutableStateOf<String?>(null)
    }
    val dir = if (translation.direction == TextDirection.RTL) LayoutDirection.Rtl else LayoutDirection.Ltr
    val bodySizeSp = (18f * translationFontScale).coerceIn(10f, 46f)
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
                        detectTapGestures(
                            onLongPress = {
                                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                latestOnLongPress()
                            },
                            onTap = { position ->
                                val key = textLayout?.let { footnoteKeyAt(it, annotatedBody, position) }
                                if (key != null) {
                                    activeFootnoteKey = if (activeFootnoteKey == key) null else key
                                } else {
                                    latestOnTap()
                                }
                            },
                        )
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
