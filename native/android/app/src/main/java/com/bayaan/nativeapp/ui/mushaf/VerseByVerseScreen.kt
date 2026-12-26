package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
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
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.AbsoluteRoundedCornerShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.ui.theme.currentUiScale
import com.bayaan.nativeapp.ui.theme.inWindowDp
import com.bayaan.nativeapp.ui.theme.verticalDp
import com.bayaan.nativeapp.ui.theme.windowDp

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
internal fun VerseByVerseScreen(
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
    /** The list of the whole mushaf, in place of [entries]; [pageNumber] is then the page being read. */
    continuous: ContinuousVerseList? = null,
    /** The page the last jump went to, and whether it was a turn to the next one. */
    jumpPage: Int = pageNumber,
    isTurn: Boolean = false,
    /** The continuous list was scrolled to a page. */
    onShownPage: (Int) -> Unit = {},
    onRetry: () -> Unit = {},
    /** Whether the continuous list goes on to the next page with the recitation, or follows it on its page only. */
    followsToNextPage: Boolean = true,
) {
    @Suppress("NAME_SHADOWING")
    val entries = continuous?.entries ?: entries
    val strings = LocalBayaanStrings.current
    val arabicFont = rememberStudyArabicFontFamily(studyArabicScript(script, rewayah))
    val hafsFont = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.HAFS))
    // The same with the bars hidden, so the text does not move when they go.
    val statusBarHeight = WindowInsets.statusBarsIgnoringVisibility.asPaddingValues().calculateTopPadding()
    val navigationBarHeight = WindowInsets.navigationBarsIgnoringVisibility.asPaddingValues().calculateBottomPadding()

    // A page keeps its place until a jump goes to it: then it starts at the verse or surah asked for, or its top.
    val searchedRow = entries.rowIndexOf(searchHighlightedVerse, searchHighlightedUnitKey)
    val listState = if (continuous != null) {
        // Its indices change as pages load, so a saved one would mean another verse.
        remember { LazyListState(firstVisibleItemIndex = searchedRow ?: continuous.startOf(pageNumber)) }
    } else {
        rememberSaveable(pageNumber, saver = LazyListState.Saver) {
            LazyListState(firstVisibleItemIndex = searchedRow ?: 0)
        }
    }
    val followedJump = rememberSaveable(pageNumber) { mutableIntStateOf(0) }
    // RN puts the verse a jump went to this much below the start of the page's content.
    val jumpOffset = if (pageDesign != null) -with(LocalDensity.current) { windowDp(30f).roundToPx() } else 0
    val recitedRowAtSurahJump = remember(pageNumber) { mutableIntStateOf(-1) }
    val recitedRow = if (isAudioPlaying) {
        entries.indexOfFirst { it is VerseByVerseDisplayEntry.VerseRow && it.holdsAny(activePlayingVerses, playingUnitKeys) }
    } else {
        -1
    }
    if (continuous != null) {
        ContinuousListPlace(
            listState = listState,
            list = continuous,
            currentPage = pageNumber,
            jumpPage = jumpPage,
            jumpCount = jumpCount,
            isRecitedTurn = isTurn && recitedRow >= 0,
            searchedRow = searchedRow,
            searched = searchHighlightedUnitKey ?: searchHighlightedVerse,
            askedSurah = askedSurah,
            onShownPage = onShownPage,
        )
        // By its verse: the index changes when pages before it load. A verse followed once is left to the
        // reader, who may have scrolled away from it.
        val recitedKey = if (recitedRow >= 0) continuous.keyAt(recitedRow) else null
        val followedKey = remember { mutableStateOf<String?>(null) }
        LaunchedEffect(listState, recitedKey, recitedRow, isAudioPlaying) {
            if (!isAudioPlaying) followedKey.value = null
            if (recitedKey == null || recitedKey == followedKey.value) return@LaunchedEffect
            val isOnThisPage = pageOfKey(recitedKey) == pageNumber
            // Starts again when pages load on the way, as the row then has another index.
            if (searchHighlightedVerse == null && (followsToNextPage || isOnThisPage)) {
                scrollUnlessTouched { listState.animateScrollToItem(recitedRow) }
            }
            followedKey.value = recitedKey
        }
    } else {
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
                listState.scrollToItem(searchedRow, jumpOffset)
            } else if (isNewJump) {
                val surahRow = entries.surahHeaderIndexOf(askedSurah)
                recitedRowAtSurahJump.intValue = if (surahRow != null) recitedRow else -1
                listState.scrollToItem(surahRow ?: 0, jumpOffset)
            }
        }
        LaunchedEffect(listState, recitedRow) {
            // A surah just asked for stays in view until the recitation moves on.
            val isBehindJump = recitedRow == recitedRowAtSurahJump.intValue
            if (recitedRow >= 0 && searchHighlightedVerse == null && !isBehindJump) {
                recitedRowAtSurahJump.intValue = -1
                listState.animateScrollToItem(recitedRow, jumpOffset)
            }
        }
    }
    val wordGrids = if (wbwInlineEnabled) {
        // Row keys are verse numbers, which another rewayah gives to other words.
        key(rewayah) { rememberInlineWordGrids(entries, rewayah, themeSpec.isDark, tajweedEnabled) }
    } else {
        emptyMap()
    }

    val isBook = pageDesign == MushafPageDesign.BOOK
    // The book's card stays as clear of the edges as a Mushaf page's; its text stays where the other design has it.
    val cardTop = if (isBook) statusBarHeight else 0.dp
    val cardBottom = cardTop
    val isCompact = LocalConfiguration.current.screenHeightDp < 700
    // Where RN's scroll content starts and ends, under its bars. A list outside the reader takes the caller's room.
    val textTop = when {
        continuous != null -> statusBarHeight + verticalDp(60f)
        pageDesign != null -> windowDp(if (isCompact) 65f else 100f)
        else -> contentPadding.calculateTopPadding() + 8.dp + extraInset(statusBarHeight)
    }
    val textBottom = when {
        continuous != null -> navigationBarHeight + verticalDp(80f)
        pageDesign != null -> windowDp(if (isCompact) 70f else 100f) + extraInset(navigationBarHeight)
        else -> contentPadding.calculateBottomPadding() + 28.dp + extraInset(navigationBarHeight)
    }
    val sidePadding = when {
        continuous != null -> 8.dp
        pageDesign == MushafPageDesign.FULLSCREEN -> windowDp(if (isCompact) 12f else 16f)
        else -> 12.dp
    }
    // The text is 680 true dp wide at most (`READING_COLUMN_MAX_WIDTH`), and the card as much wider as it needs.
    val columnWidth = windowDp(680f) +
        (sidePadding + if (isBook) windowDp(BookEdgeOffsets.first().value) else 0.dp) * 2
    val isRoundedBothSides = LocalConfiguration.current.screenWidthDp.dp > columnWidth.inWindowDp
    val roundLeft = isRoundedBothSides || pageNumber % 2 == 0
    val roundRight = isRoundedBothSides || pageNumber % 2 == 1
    // RN's text ends the same way from the screen's edge, but its card reaches further out than this paper.
    val outerSidePadding = sidePadding - windowDp(BookEdgeOffsets.last().value - BookEdgeOffsets.first().value)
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
                LoadingIndicator(
                    color = themeSpec.text.copy(alpha = 0.55f),
                    spinnerSize = 28.dp,
                    strokeWidth = 2.5.dp,
                )
            }
        } else {
            val scale = currentUiScale
            if (isBook) {
                // The edge is drawn in true sizes, as around a mushaf page.
                RealDensity {
                    BookEdgeDecorationLayer(
                        roundLeft = roundLeft,
                        roundRight = roundRight,
                        cornerRadiusDp = BookEdgeRadius.value,
                        verticalInset = cardTop * scale,
                        borderColor = themeSpec.edgeBorderColor,
                        pageColor = themeSpec.pageBg,
                        modifier = Modifier.widthIn(max = columnWidth * scale).fillMaxSize(),
                    )
                }
            }
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .widthIn(max = columnWidth)
                    .fillMaxSize()
                    .then(
                        if (isBook) {
                            Modifier.bookCard(themeSpec, roundLeft, roundRight, cardTop, cardBottom)
                        } else {
                            Modifier
                        },
                    ),
                contentPadding = PaddingValues.Absolute(
                    left = if (isBook && roundLeft) outerSidePadding else sidePadding,
                    right = if (isBook && roundRight) outerSidePadding else sidePadding,
                    top = (textTop - cardTop).coerceAtLeast(8.dp),
                    bottom = (textBottom - cardBottom).coerceAtLeast(8.dp),
                ),
            ) {
                itemsIndexed(
                    items = entries,
                    key = { index, entry ->
                        continuous?.keyAt(index) ?: when (entry) {
                            is VerseByVerseDisplayEntry.SurahHeader -> "hdr_${entry.banner.surahNumber}_$index"
                            is VerseByVerseDisplayEntry.VerseRow -> "v_${entry.readingVerse.rowKey}_$index"
                            is VerseByVerseDisplayEntry.WaitingPage -> "wait_${entry.pageNumber}"
                        }
                    },
                ) { index, entry ->
                    // Part of the first item, so rows keep their indices.
                    if (index == 0 && pageDesign != null) {
                        ReadingListPageLabels(entries, pageNumber, themeSpec)
                    }
                    when (entry) {
                        is VerseByVerseDisplayEntry.WaitingPage -> VerseListWaitingPage(
                            hasFailed = entry.hasFailed,
                            rewayah = rewayah,
                            themeSpec = themeSpec,
                            onRetry = onRetry,
                            modifier = Modifier.fillParentMaxHeight().fillMaxWidth(),
                        )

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
                if (continuous == null) item(key = "page_footer_$pageNumber") {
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
            if (isBook) {
                RealDensity {
                    BookInnerBorderOverlay(
                        roundLeft = roundLeft,
                        roundRight = roundRight,
                        cornerRadiusDp = BookEdgeRadius.value,
                        verticalInset = cardTop * scale,
                        borderColor = themeSpec.edgeBorderColor,
                        modifier = Modifier.widthIn(max = columnWidth * scale).fillMaxSize(),
                    )
                }
            }
        }
    }
}

/** The page card of the Book design: rounded on its outer edge, on both where there is room beside it. */
@Composable
private fun Modifier.bookCard(
    themeSpec: ReadingThemeSpec,
    roundLeft: Boolean,
    roundRight: Boolean,
    top: Dp,
    bottom: Dp,
): Modifier {
    val radius = windowDp(BookEdgeRadius.value)
    val edge = windowDp(BookEdgeOffsets.last().value)
    val leftCorner = if (roundLeft) radius else 0.dp
    val rightCorner = if (roundRight) radius else 0.dp
    val shape = AbsoluteRoundedCornerShape(
        topLeft = leftCorner,
        topRight = rightCorner,
        bottomRight = rightCorner,
        bottomLeft = leftCorner,
    )
    return absolutePadding(
        left = if (roundLeft) edge else 0.dp,
        top = top,
        right = if (roundRight) edge else 0.dp,
        bottom = bottom,
    )
        .clip(shape)
        .background(themeSpec.pageBg)
}

/** The caller's padding already allows for a 24dp system bar; a taller one (cutout, 3 buttons) needs the rest. */
private fun extraInset(systemBar: Dp): Dp = (systemBar - 24.dp).coerceAtLeast(0.dp)
