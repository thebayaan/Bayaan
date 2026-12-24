package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsIgnoringVisibility
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.AbsoluteRoundedCornerShape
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
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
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
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.LanguageCode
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
import com.bayaan.nativeapp.ui.settings.arabicScaleToLevel
import com.bayaan.nativeapp.ui.settings.mushafActualFontSizeSp
import com.bayaan.nativeapp.ui.study.GlossedWord
import com.bayaan.nativeapp.ui.study.hafsPartsOf
import com.bayaan.nativeapp.ui.study.loadHafsWords
import com.bayaan.nativeapp.ui.study.pairWithGlosses
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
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
 * - Continuous RTL Arabic text (natural spacing, ZERO 13dp gaps): a tap on it toggles the bars.
 * - Inline WBW REPLACES the Arabic verse with borderless `WBWVerseView` columns (ZERO duplication/chips/speakers).
 * - Word-by-word words of the unnumbered Fatiha Basmala open `wordStudyOnly = true`.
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
    /** Marks by verse of a rewayah other than Hafs; they replace the three sets of Hafs verses. */
    unitMarks: MushafUnitMarks? = null,
    script: MushafScript = MushafScript.MADANI_1421,
    showTransliteration: Boolean = false,
    isAudioPlaying: Boolean = true,
    onToggleChrome: () -> Unit = {},
    onOpenRowActions: (VerseKey, Set<VerseKey>) -> Unit = { verseKey, _ -> onOpenVerseActions(verseKey) },
    /** Opens the actions of a whole row, in place of [onOpenRowActions]. */
    onOpenRow: ((VerseByVerseDisplayEntry.VerseRow) -> Unit)? = null,
    /** Every Hafs verse in the reciter's current verse. */
    activePlayingVerses: Set<VerseKey> = setOfNotNull(activePlayingVerse),
    /** The recited verses in [rewayah]'s own numbering; when known they decide in place of [activePlayingVerses]. */
    playingUnitKeys: Set<String> = emptySet(),
    /** The selected verses in [rewayah]'s own numbering; when known they decide in place of [selectedVerseKeys]. */
    selectedUnitKeys: Collection<String> = emptyList(),
    /** Surah whose basmala is being recited. */
    playingBasmalaSurah: Int? = null,
    transliterationFontScale: Float = translationFontScale,
    /** The searched verse in [rewayah]'s own numbering; when known it decides in place of [searchHighlightedVerse]. */
    searchHighlightedUnitKey: String? = null,
    /** Rises with every jump of the reader, each of which places the page anew. */
    jumpCount: Int = 0,
    /** Whether the last jump went to this page. */
    isJumpTarget: Boolean = true,
    /** The surah on this page the last jump asked for. */
    askedSurah: Int? = null,
    /** Set where the list is one page of a sideways pager: it then names its surahs and juz, in this design. */
    pageDesign: MushafPageDesign? = null,
    /** The page is reached from the one below it, by scrolling up. */
    startsAtEnd: Boolean = false,
) {
    val strings = LocalBayaanStrings.current
    val arabicFont = rememberStudyArabicFontFamily(studyArabicScript(script, rewayah))
    val hafsFont = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.HAFS))
    // The same with the bars hidden, so the text does not move when they go.
    val statusBarHeight = WindowInsets.statusBarsIgnoringVisibility.asPaddingValues().calculateTopPadding()
    val navigationBarHeight = WindowInsets.navigationBarsIgnoringVisibility.asPaddingValues().calculateBottomPadding()

    // A page keeps its place until a jump goes to it: then it starts at the verse or surah asked for, or its top.
    val searchedRow = entries.rowIndexOf(searchHighlightedVerse, searchHighlightedUnitKey)
    val listState = rememberSaveable(pageNumber, saver = LazyListState.Saver) {
        LazyListState(firstVisibleItemIndex = searchedRow ?: if (startsAtEnd) PAST_THE_LAST_ITEM else 0)
    }
    val followedJump = rememberSaveable(pageNumber) { mutableIntStateOf(0) }
    val recitedRowAtSurahJump = remember(pageNumber) { mutableIntStateOf(-1) }
    val recitedRow = if (isAudioPlaying) {
        entries.indexOfFirst { it is VerseByVerseDisplayEntry.VerseRow && it.holdsAny(activePlayingVerses, playingUnitKeys) }
    } else {
        -1
    }
    // A page loaded ahead waits at the edge the reader will come from. A jump can put it on their other side;
    // scrolling into it moves nothing.
    val wait = remember(listState) { PageWait(startsAtEnd, jumpCount) }
    LaunchedEffect(listState, startsAtEnd, jumpCount) {
        if (jumpCount != wait.jumpCount && wait.atEnd && !startsAtEnd && !isJumpTarget) listState.scrollToItem(0)
        wait.atEnd = startsAtEnd
        wait.jumpCount = jumpCount
    }
    LaunchedEffect(
        listState,
        entries.isEmpty(),
        jumpCount,
        searchedRow,
        searchHighlightedVerse,
        searchHighlightedUnitKey,
    ) {
        if (!isJumpTarget) {
            followedJump.intValue = jumpCount
            return@LaunchedEffect
        }
        if (entries.isEmpty()) return@LaunchedEffect
        // The count starts over when Android ended the app: at 0 the reader has not jumped since.
        val isNewJump = jumpCount != 0 && jumpCount != followedJump.intValue
        followedJump.intValue = jumpCount
        if (searchedRow != null) {
            listState.scrollToItem(searchedRow)
        } else if (isNewJump) {
            val surahRow = entries.surahHeaderIndexOf(askedSurah)
            recitedRowAtSurahJump.intValue = if (surahRow != null) recitedRow else -1
            listState.scrollToItem(surahRow ?: 0)
        }
    }
    LaunchedEffect(listState, recitedRow) {
        // A surah just asked for stays in view until the recitation moves on.
        val isBehindJump = recitedRow == recitedRowAtSurahJump.intValue
        if (recitedRow >= 0 && searchHighlightedVerse == null && !isBehindJump) {
            recitedRowAtSurahJump.intValue = -1
            listState.animateScrollToItem(recitedRow)
        }
    }
    val wordGrids = if (wbwInlineEnabled) {
        // Row keys are verse numbers, which another rewayah gives to other words.
        key(rewayah) { rememberInlineWordGrids(entries, rewayah, themeSpec.isDark, tajweedEnabled) }
    } else {
        emptyMap()
    }

    val isBook = pageDesign == MushafPageDesign.BOOK
    // The book's card stays clear of the system bars; its text stays where the other design has it.
    val cardTop = if (isBook) statusBarHeight else 0.dp
    val cardBottom = if (isBook) navigationBarHeight else 0.dp
    val isRoundedBothSides = LocalConfiguration.current.screenWidthDp > 680
    val textTop = contentPadding.calculateTopPadding() + 8.dp + extraInset(statusBarHeight)
    val textBottom = contentPadding.calculateBottomPadding() + 28.dp + extraInset(navigationBarHeight)
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(if (isBook) themeSpec.edgeBg else themeSpec.pageBg),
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
                    .fillMaxSize()
                    .then(
                        if (isBook) {
                            Modifier.bookCard(pageNumber, themeSpec, isRoundedBothSides, cardTop, cardBottom)
                        } else {
                            Modifier
                        },
                    ),
                contentPadding = PaddingValues(
                    start = 12.dp,
                    end = 12.dp,
                    top = (textTop - cardTop).coerceAtLeast(8.dp),
                    bottom = (textBottom - cardBottom).coerceAtLeast(8.dp),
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
                ) { index, entry ->
                    // Part of the first item, so rows keep their indices.
                    if (index == 0 && pageDesign != null) {
                        ReadingListPageLabels(entries, pageNumber, themeSpec)
                    }
                    when (entry) {
                        is VerseByVerseDisplayEntry.SurahHeader -> {
                            ReadingListSurahDivider(
                                banner = entry.banner,
                                basmala = entry.basmala,
                                themeSpec = themeSpec,
                                arabicFont = arabicFont,
                                arabicTextWeight = arabicTextWeight,
                                allahNameColor = allahNameColor,
                                isBasmalaRecited = isAudioPlaying &&
                                    playingBasmalaSurah == entry.banner.surahNumber.toInt(),
                            )
                        }

                        is VerseByVerseDisplayEntry.VerseRow -> {
                            val rowKeys = remember(entry.readingVerse) { entry.hafsVerseKeys() }
                            val unitKey = entry.readingVerse.unitKey.orEmpty()
                            // The basmala that opens the Fatiha is no verse of this rewayah.
                            val isNumbered = !entry.readingVerse.isUnnumberedBasmala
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
                                transliterationFontScale = transliterationFontScale,
                                arabicTextWeight = arabicTextWeight,
                                showTranslations = showTranslations,
                                showTransliteration = showTransliteration && rewayah == RewayahId.HAFS,
                                wordGrids = wordGrids[entry.readingVerse.rowKey].orEmpty(),
                                wbwShowTranslation = wbwShowTranslation,
                                wbwShowTransliteration = wbwShowTransliteration,
                                isPlayingVerse = isAudioPlaying && entry.holdsAny(activePlayingVerses, playingUnitKeys),
                                isBookmarked = unitMarks?.bookmarkedUnitKeys?.contains(unitKey)
                                    ?: rowKeys.any(bookmarkedVerses::contains),
                                hasNote = unitMarks?.notedUnitKeys?.contains(unitKey)
                                    ?: rowKeys.any(notedVerses::contains),
                                highlight = when {
                                    !isNumbered -> null
                                    unitMarks != null -> unitMarks.highlightByUnitKey[unitKey]
                                    else -> rowKeys.firstNotNullOfOrNull(highlightsByVerse::get)
                                },
                                isSelected = entry.holdsAny(selectedVerseKeys, selectedUnitKeys),
                                isSearchFlash = entry.holdsAny(
                                    setOfNotNull(searchHighlightedVerse),
                                    listOfNotNull(searchHighlightedUnitKey),
                                ),
                                // Its word-by-word words open Word Study alone: there are no actions for it.
                                onWordTap = { verseKey, position -> onWordTap(verseKey, position, !isNumbered) },
                                onTap = onToggleChrome,
                                onOpenActions = {
                                    if (onOpenRow != null) onOpenRow(entry) else onOpenRowActions(entry.verseKey, rowKeys)
                                }.takeIf { isNumbered },
                            )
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

/**
 * Whether the row is one of the given verses. [unitKeys] are in the row's own numbering and, when known,
 * decide alone: only they tell the parts of a divided Hafs verse from each other.
 */
internal fun VerseByVerseDisplayEntry.VerseRow.holdsAny(
    verses: Set<VerseKey>,
    unitKeys: Collection<String>,
): Boolean = when {
    readingVerse.isUnnumberedBasmala -> false
    unitKeys.isNotEmpty() -> readingVerse.unitKey in unitKeys
    else -> verses.isNotEmpty() && hafsVerseKeys().any(verses::contains)
}

/** Index of the first row that is [unitKey], or holds [verseKey] when that is not known; null when not on the page. */
internal fun List<VerseByVerseDisplayEntry>.rowIndexOf(verseKey: VerseKey?, unitKey: String? = null): Int? {
    val verses = setOfNotNull(verseKey)
    val unitKeys = listOfNotNull(unitKey)
    return indexOfFirst { it is VerseByVerseDisplayEntry.VerseRow && it.holdsAny(verses, unitKeys) }.takeIf { it >= 0 }
}

/** Index of the header [surah] starts under, or null when it does not start on the page. */
internal fun List<VerseByVerseDisplayEntry>.surahHeaderIndexOf(surah: Int?): Int? =
    indexOfFirst { it is VerseByVerseDisplayEntry.SurahHeader && it.banner.surahNumber.toInt() == surah }
        .takeIf { it >= 0 }

/** Where a page of the vertical pager was left waiting, and at which jump. */
private class PageWait(var atEnd: Boolean, var jumpCount: Int)

/** An index no page reaches: the list brings it back to its end, also when the rows arrive later. */
private const val PAST_THE_LAST_ITEM = 10_000

/** The surahs a page is named after: those that open on it, else the one it continues. */
internal fun List<VerseByVerseDisplayEntry>.pageLabelSurahs(): List<Int> =
    filterIsInstance<VerseByVerseDisplayEntry.SurahHeader>()
        .map { it.banner.surahNumber.toInt() }
        .distinct()
        .ifEmpty { listOfNotNull(firstNotNullOfOrNull { (it as? VerseByVerseDisplayEntry.VerseRow)?.verseKey?.surah }) }

/** The surah and juz line at the top of a page (`ReadingPageView.tsx`). */
@Composable
private fun ReadingListPageLabels(
    entries: List<VerseByVerseDisplayEntry>,
    pageNumber: Int,
    themeSpec: ReadingThemeSpec,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 4.dp, end = 4.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = entries.pageLabelSurahs().joinToString(" \u00B7 ") { localizedSurahName(strings, it) },
            fontSize = 12.sp,
            color = themeSpec.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        Text(
            text = strings.juzLabel(RustQuranMetadata.juzForPage(pageNumber)),
            fontSize = 12.sp,
            color = themeSpec.textSecondary,
            maxLines = 1,
        )
    }
}

/** The page card of the Book design: rounded on its outer edge, on both where there is room beside it. */
private fun Modifier.bookCard(
    pageNumber: Int,
    themeSpec: ReadingThemeSpec,
    isRoundedBothSides: Boolean,
    top: Dp,
    bottom: Dp,
): Modifier {
    val roundLeft = isRoundedBothSides || pageNumber % 2 == 0
    val roundRight = isRoundedBothSides || pageNumber % 2 == 1
    val leftCorner = if (roundLeft) 40.dp else 0.dp
    val rightCorner = if (roundRight) 40.dp else 0.dp
    val shape = AbsoluteRoundedCornerShape(
        topLeft = leftCorner,
        topRight = rightCorner,
        bottomRight = rightCorner,
        bottomLeft = leftCorner,
    )
    return absolutePadding(
        left = if (roundLeft) 10.dp else 0.dp,
        top = top,
        right = if (roundRight) 10.dp else 0.dp,
        bottom = bottom,
    )
        .clip(shape)
        .background(themeSpec.pageBg)
        .border(1.dp, themeSpec.edgeBorderColor, shape)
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
    allahNameColor: Color?,
    isBasmalaRecited: Boolean,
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
                fontSizeSp = 26f,
                textColor = themeSpec.text,
                textWeight = arabicTextWeight,
                allahNameColor = allahNameColor,
                modifier = Modifier
                    .background(
                        color = if (isBasmalaRecited) themeSpec.activeVerseFill else Color.Transparent,
                        shape = RoundedCornerShape(8.dp),
                    )
                    .semantics { if (isBasmalaRecited) selected = true }
                    .testTag("reading_list_basmala_${banner.surahNumber}")
                    .padding(horizontal = 12.dp, vertical = 4.dp),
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
    transliterationFontScale: Float,
    arabicTextWeight: MushafTextWeight,
    showTranslations: Boolean,
    showTransliteration: Boolean,
    wordGrids: List<InlineWordGrid>,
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
    /** Null for the unnumbered basmala, which has no number, no actions and no menu. */
    onOpenActions: (() -> Unit)?,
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

    val badgeLabel = RustQuranMetadata.formatText(
        strings.language.numberingSystem,
        readingVerse.displayLabel?.takeIf { it.isNotBlank() } ?: verseKey.asKeyString(),
    )
    val arabicSizeSp = mushafActualFontSizeSp(arabicScaleToLevel(fontScale))

    Column(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(8.dp))
                .background(if (entry.isEvenTheme) themeSpec.text.copy(alpha = 0.12f) else Color.Transparent)
                .background(rowBgTint)
                .combinedClickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onTap,
                    onLongClick = onOpenActions,
                )
                .semantics { selected = isPlayingVerse }
                .testTag("reading_list_row_${readingVerse.rowKey}")
                .padding(horizontal = 8.dp, vertical = 12.dp),
        ) {
            // 1. Minimalist Verse Header Row (`VerseItem.tsx:582,940-952`):
            // 6dp pill badge (4dp horizontal pad, text@8% fill) + 4dp gap to 12dp indicators + `...` ONLY
            if (onOpenActions != null) {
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
            }

            // 2. Arabic Verse OR Inline WBW Replacement (`WBWVerseView.tsx`: WBW REPLACES Arabic, never duplicates!)
            if (wordGrids.isNotEmpty()) {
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
                            arabicSizeSp = arabicSizeSp,
                            textWeight = arabicTextWeight,
                            themeSpec = themeSpec,
                            arabicFont = hafsFont,
                            onWordTap = onWordTap,
                            onLongPress = onOpenActions,
                        )
                    }
                }
            } else {
                val diffWordIds = remember(entry.diffWordIds) { entry.diffWordIds.mapTo(HashSet()) { it.toUInt() } }
                MushafVerseText(
                    words = readingVerse.words,
                    fontFamily = arabicFont,
                    fontSizeSp = arabicSizeSp,
                    textColor = themeSpec.text,
                    textWeight = arabicTextWeight,
                    tajweedEnabled = tajweedEnabled && rewayah == RewayahId.HAFS,
                    allahNameColor = allahNameColor,
                    // As in RN, this text takes no word taps: Word Study opens from the word-by-word grid.
                    onWordTap = { _, _ -> onTap() },
                    onTap = onTap,
                    onLongPress = onOpenActions,
                    textAlign = if (onOpenActions != null) TextAlign.Start else TextAlign.Center,
                    markedWordIds = diffWordIds,
                    markedWordColor = entry.diffBackground ?: BayaanSemantic.RewayahDiffBackground,
                    silahSpans = entry.silahSpans,
                    silahColor = entry.silahColor,
                    modifier = Modifier.testTag("reading_list_arabic_verse_${readingVerse.rowKey}"),
                )
            }

            if (showTransliteration) {
                VerseTransliteration(verseKey = verseKey, themeSpec = themeSpec, fontScale = transliterationFontScale)
            }

            // 3. Parallel Multi-Translations (18sp default, clickable inline superscripts, italic 11sp attribution)
            val translations = remember(entry.translations) { entry.translations.filter { it.text.isNotBlank() } }
            if (showTranslations && translations.isNotEmpty()) {
                Spacer(modifier = Modifier.height(10.dp))
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    translations.forEach { translation ->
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
            if (showTranslations) {
                entry.translationNotes.forEach { note ->
                    Text(
                        text = note,
                        fontSize = 11.sp,
                        color = themeSpec.textSecondary,
                        modifier = Modifier.padding(top = 4.dp),
                    )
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
    val sizeSp = (18f * fontScale).coerceIn(10f, 46f)
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Text(
            text = transliteration,
            fontSize = sizeSp.sp,
            lineHeight = (sizeSp * 1.45f).sp,
            color = themeSpec.text,
            modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
        )
    }
}

/** One word-by-word grid of a row: the words of one Hafs verse with their glosses. */
@Immutable
internal data class InlineWordGrid(
    val words: List<GlossedWord>,
    val endMarker: FfiReadingWord?,
    val hafsNotice: String? = null,
)

/** The grids of another rewayah's rows; [notices] gives the Hafs label without and with the verse. */
internal suspend fun BayaanRepository.loadInlineWordGrids(
    verses: List<FfiReadingVerse>,
    language: LanguageCode,
    isDark: Boolean,
    tajweedEnabled: Boolean,
    notices: (VerseKey) -> Pair<String, String>,
): Map<String, List<InlineWordGrid>> {
    val hafsKeys = verses.flatMap { verse -> verse.words.map { it.verseKey.toAppModel() } }.distinct()
    val hafsWords = loadHafsWords(hafsKeys, isDark, tajweedEnabled)
    val glosses = hafsKeys.associateWith { getWbwWords(it, language) }
    return verses.mapNotNull { verse ->
        val parts = hafsPartsOf(verse.words, hafsWords) ?: return@mapNotNull null
        verse.rowKey to parts.map { part ->
            val (notice, noticeWithVerse) = notices(part.verseKey)
            val isSameVerse = parts.size == 1 && part.isWholeVerse && verse.unitKey == part.verseKey.asKeyString()
            InlineWordGrid(
                words = pairWithGlosses(part.words, glosses[part.verseKey].orEmpty()),
                endMarker = part.words.lastOrNull { it.isAyahEnd },
                hafsNotice = if (isSameVerse) notice else noticeWithVerse,
            )
        }
    }.toMap()
}

/**
 * The word-by-word grids of the page's rows, by row key; none while they load. A Hafs row pairs its own
 * words. Word-by-word data is Hafs, so another rewayah's row shows one grid per Hafs verse it holds, cut
 * to the row's own words and labelled as Hafs (`UnitRowWordByWord`). They are read once for the page:
 * read by each row, they were read again every time a row came back into view.
 */
@Composable
private fun rememberInlineWordGrids(
    entries: List<VerseByVerseDisplayEntry>,
    rewayah: RewayahId,
    isDark: Boolean,
    tajweedEnabled: Boolean,
): Map<String, List<InlineWordGrid>> {
    val rows = remember(entries) { entries.filterIsInstance<VerseByVerseDisplayEntry.VerseRow>() }
    if (rewayah == RewayahId.HAFS) {
        return remember(rows) {
            rows.filter { it.wbwWords.isNotEmpty() }.associate { row ->
                val words = row.readingVerse.words
                row.readingVerse.rowKey to
                    listOf(InlineWordGrid(pairWithGlosses(words, row.wbwWords), words.lastOrNull { it.isAyahEnd }))
            }
        }
    }
    val repository = LocalBayaanRepository.current ?: return emptyMap()
    val strings = LocalBayaanStrings.current
    val verses = remember(rows) { rows.map { it.readingVerse } }
    val grids by produceState(
        emptyMap<String, List<InlineWordGrid>>(),
        repository,
        verses,
        strings,
        isDark,
        tajweedEnabled,
    ) {
        val notice = strings.get("player:verse.wbwHafsNotice", fallback = "Word-by-word shown in Hafs")
        value = try {
            repository.loadInlineWordGrids(verses, strings.language, isDark, tajweedEnabled) { hafsVerse ->
                val label = RustQuranMetadata.formatText(strings.language.numberingSystem, hafsVerse.asKeyString())
                notice to "$notice $label"
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyMap()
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
    arabicSizeSp: Float,
    textWeight: MushafTextWeight,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    onWordTap: (VerseKey, Int) -> Unit,
    onLongPress: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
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
                        fontSizeSp = arabicSizeSp,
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
                        fontSizeSp = arabicSizeSp,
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
    onLongPress: (() -> Unit)?,
) {
    val strings = LocalBayaanStrings.current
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
                                latestOnLongPress?.let { open ->
                                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                    open()
                                }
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
            if (expandedKey != null) {
                val expandedBody = translation.footnotes[expandedKey]?.takeIf { it.isNotBlank() }
                    ?: strings.get(
                        "player:verse.footnoteContentUnavailable",
                        fallback = "Footnote content not available",
                    )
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
