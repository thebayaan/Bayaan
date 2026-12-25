package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsIgnoringVisibility
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.AbsoluteRoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiShapedPage
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.scaleAroundRealDensity

/** Page chrome framing style matching `origin/develop` `PageEdgeDecoration.tsx`. */
enum class MushafPageDesign(val id: String) {
    BOOK("book"),
    FULLSCREEN("fullscreen");

    companion object {
        fun fromId(id: String?): MushafPageDesign =
            entries.firstOrNull { it.id.equals(id, ignoreCase = true) } ?: BOOK
    }
}

/**
 * Immutable per-page render payload computed off-main from Rust `bayaan-mushaf` FFI.
 * Passed directly to [MushafPageFrame] -> [MushafCanvas] or [QcfPageCanvas].
 */
@Immutable
data class MushafPageRenderData(
    val pageNumber: Int,
    val shapedPage: FfiShapedPage? = null,
    val decorations: FfiPageDecorations? = null,
    val rewayahDiffs: FfiPageRewayahDiffs? = null,
    val allahNameSpans: List<FfiLineAllahNameSpans> = emptyList(),
    val allahNameWordKeys: Set<String> = emptySet(),
    val themeZebraVerses: Set<VerseKey> = emptySet(),
    val basmalaText: String = "",
)

/**
 * Immutable holder for user-level Mushaf overlay collections (bookmarks, highlights, and
 * active verse/word selection) so [MushafPageFrame] and [MushafSpreadView] avoid raw unstable
 * `Set`/`Map` Compose parameters and preserve structural skippability.
 */
@Immutable
data class MushafUserAnnotations(
    val bookmarkedVerses: Set<VerseKey> = emptySet(),
    val highlightsByVerse: Map<VerseKey, VerseHighlight> = emptyMap(),
    /** Bookmarks and highlights by word in a rewayah other than Hafs; they replace the two above. */
    val unitMarks: MushafUnitMarks? = null,
    val selectedVerseKeys: Set<VerseKey> = emptySet(),
    val selectedWordIds: Set<Long> = emptySet(),
    /** The words being recited, for a rewayah whose verses differ from Hafs; else empty. */
    val playingWordIds: Set<Long> = emptySet(),
    /** The words a search jump flashes, when they are not whole Hafs verses; else empty. */
    val flashWordIds: Set<Long> = emptySet(),
)

/**
 * Immutable per-page annotation bundle passed to [MushafCanvas] and [QcfPageCanvas], combining
 * Rust page-level spans (`allahNameSpans`, `allahHighlightedWordKeys`, `themeZebraVerses`) with
 * user-level overlays (`bookmarkedVerses`, `highlightsByVerse`, `selectedVerseKeys`, `selectedWordIds`)
 * so both hot Mushaf canvases compile with zero unstable Compose parameters.
 */
@Immutable
data class MushafPageAnnotations(
    val allahNameSpans: List<FfiLineAllahNameSpans> = emptyList(),
    val allahHighlightedWordKeys: Set<String> = emptySet(),
    val themeZebraVerses: Set<VerseKey> = emptySet(),
    val bookmarkedVerses: Set<VerseKey> = emptySet(),
    val highlightsByVerse: Map<VerseKey, VerseHighlight> = emptyMap(),
    /** Bookmarks and highlights by word in a rewayah other than Hafs; they replace the two above. */
    val unitMarks: MushafUnitMarks? = null,
    val selectedVerseKeys: Set<VerseKey> = emptySet(),
    val selectedWordIds: Set<Long> = emptySet(),
    /** The words being recited, for a rewayah whose verses differ from Hafs; else empty. */
    val playingWordIds: Set<Long> = emptySet(),
    /** The words a search jump flashes, when they are not whole Hafs verses; else empty. */
    val flashWordIds: Set<Long> = emptySet(),
    /** The surah whose opening basmala is being recited now. */
    val playingBasmalaSurah: Int? = null,
)

/**
 * Wraps either [QcfPageCanvas] (for Hafs `qcf_v2` COLR/CPAL) or [MushafCanvas] (for `dk_v1`,
 * `dk_v2`, `dk_indopak`, and non-Hafs `qcf_v2` Digital Khatt fallback) inside Bayaan's exact
 * Book Page Edge Decoration (`PageEdgeDecoration.tsx`; sizes and gutters: [mushafPageMetrics];
 * outer-edge-only 40dp/32dp corners with zero spine rounding or spine vertical borders; Surah
 * names + `Juz N` only in 12sp Regular; localized page numeral strictly clear of the bottom
 * chrome bar; ZERO Sajdah markers).
 *
 * On a phone held sideways the page is taller than the screen. With a bounded height it scrolls
 * inside this frame.
 *
 * @param continuous one page of the vertical scroll: only its lines, so that the next page follows on
 * @param playingBasmalaSurah the surah whose opening basmala is being recited now, or null
 * @param onRecitationMarkTap a word marked while reciting was tapped (opt-in builds only)
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MushafPageFrame(
    pageNumber: Int,
    pageData: MushafPageRenderData?,
    repository: BayaanRepository,
    renderer: MushafRenderer,
    rewayah: RewayahId,
    pageDesign: MushafPageDesign,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    showRewayahDiffs: Boolean,
    allahNameHighlightEnabled: Boolean,
    allahNameColor: Color?,
    activePlayingVerses: Set<VerseKey>,
    userAnnotations: MushafUserAnnotations,
    searchHighlightedVerse: VerseKey?,
    arabicTextWeight: MushafTextWeight,
    onViewportMeasured: (widthDp: Float, heightDp: Float) -> Unit,
    onToggleImmersive: () -> Unit,
    onLongPressDk: (DkLongPressHit) -> Unit,
    onLongPressQcf: (dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    symmetricEdges: Boolean = false,
    isDualSpreadPane: Boolean = false,
    centerOpeningPages: Boolean = true,
    continuous: Boolean = false,
    playingBasmalaSurah: Int? = null,
    recitation: MushafRecitationOverlayState = MushafRecitationOverlayState.Dormant,
    onRecitationMarkTap: (MushafRecitationWordMark) -> Unit = {},
    /** The words of [searchHighlightedVerse] to flash; empty: all of it. */
    searchHighlightedWordPositions: Set<Int> = emptySet(),
) {
    val strings = LocalBayaanStrings.current
    val isRightPage = pageNumber % 2 == 1
    val isBook = pageDesign == MushafPageDesign.BOOK && !continuous
    val useQcf = renderer.usesQcfGlyphs(rewayah)
    val decorations = pageData?.decorations
    val pageAnnotations = remember(pageData, userAnnotations, playingBasmalaSurah) {
        MushafPageAnnotations(
            allahNameSpans = pageData?.allahNameSpans.orEmpty(),
            allahHighlightedWordKeys = pageData?.allahNameWordKeys.orEmpty(),
            themeZebraVerses = pageData?.themeZebraVerses.orEmpty(),
            bookmarkedVerses = userAnnotations.bookmarkedVerses,
            highlightsByVerse = userAnnotations.highlightsByVerse,
            unitMarks = userAnnotations.unitMarks,
            selectedVerseKeys = userAnnotations.selectedVerseKeys,
            selectedWordIds = userAnnotations.selectedWordIds,
            playingWordIds = userAnnotations.playingWordIds,
            flashWordIds = userAnnotations.flashWordIds,
            playingBasmalaSurah = playingBasmalaSurah,
        )
    }

    val surahLabel = remember(decorations, strings.isRtl) { pageSurahLabel(decorations, strings.isRtl) }

    // Strict develop-ref parity (`main.tsx:185-189,1870-1874`): top-right shows ONLY `Juz N` (no Hizb suffix).
    val juzLabel = if (strings.isRtl) {
        decorations?.juzLabelAr.orEmpty()
    } else {
        decorations?.juzLabelEn.orEmpty()
    }

    val pageNumeralLabel = decorations?.pageNumberLocalized?.takeIf { it.isNotBlank() }
        ?: strings.formatNumber(pageNumber)

    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val isPhoneLandscape = !isDualSpreadPane &&
        isPhoneLandscapeWindow(configuration.screenWidthDp, configuration.screenHeightDp, isTablet)
    // Ignoring visibility: hiding the bars must not reshape the page.
    val statusInsets = WindowInsets.statusBarsIgnoringVisibility.asPaddingValues()
    val navigationInsets = WindowInsets.navigationBarsIgnoringVisibility.asPaddingValues()
    val sideInsets = WindowInsets.navigationBarsIgnoringVisibility
        .union(WindowInsets.displayCutout)
        .only(WindowInsetsSides.Horizontal)

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(
                when {
                    // Marks below the last line reach into the next page, which must not paint over them.
                    continuous -> Color.Transparent
                    isBook -> themeSpec.edgeBg
                    else -> themeSpec.pageBg
                },
            )
            .then(
                if (isPhoneLandscape) {
                    Modifier.windowInsetsPadding(sideInsets)
                } else {
                    Modifier
                },
            ),
        contentAlignment = Alignment.TopCenter,
    ) {
        val metrics = mushafPageMetrics(
            width = maxWidth,
            height = if (continuous) configuration.screenHeightDp.dp else maxHeight,
            isTablet = isTablet,
            isLandscape = configuration.screenWidthDp >= configuration.screenHeightDp,
            isSpreadPane = isDualSpreadPane,
            insetTop = statusInsets.calculateTopPadding(),
            insetBottom = navigationInsets.calculateBottomPadding(),
            continuousLines = if (continuous) mushafLineCount(pageNumber) else null,
            barScale = scaleAroundRealDensity,
        )
        val centersOpeningPages = centerOpeningPages && metrics.pageHeight == null
        // A page as wide as the window keeps its open spine side.
        val hasSymmetricEdges = symmetricEdges && (!isTablet || metrics.pageWidth < maxWidth)

        val cornerRadiusDp = BookEdgeRadius
        val roundLeft = isBook && (hasSymmetricEdges || !isRightPage)
        val roundRight = isBook && (hasSymmetricEdges || isRightPage)
        // Strictly physical AbsoluteRoundedCornerShape + absolutePadding so Arabic RTL Book pages
        // align 1:1 with BookEdgeDecorationLayer & BookInnerBorderOverlay physical Canvas coords.
        val outerShape = when {
            !isBook -> AbsoluteRoundedCornerShape(0.dp)
            hasSymmetricEdges -> AbsoluteRoundedCornerShape(cornerRadiusDp)
            isRightPage -> AbsoluteRoundedCornerShape(
                topLeft = 0.dp,
                bottomLeft = 0.dp,
                topRight = cornerRadiusDp,
                bottomRight = cornerRadiusDp,
            )
            else -> AbsoluteRoundedCornerShape(
                topLeft = cornerRadiusDp,
                bottomLeft = cornerRadiusDp,
                topRight = 0.dp,
                bottomRight = 0.dp,
            )
        }

        // The paper lies inside the stacked outer edge(s); at the spine it reaches the page's end.
        val paperLeftMargin = if (roundLeft) BookEdgeOffsets.last() else 0.dp
        val paperRightMargin = if (roundRight) BookEdgeOffsets.last() else 0.dp
        val paperVerticalMargin = if (isBook) metrics.bookInset.coerceAtLeast(4.dp) else 0.dp
        val textPadding = metrics.textPadding(edges = listOf(roundLeft, roundRight).count { it })

        val scrollModifier = if (metrics.pageHeight != null && !continuous && constraints.hasBoundedHeight) {
            Modifier
                .fillMaxSize()
                .testTag("mushaf_page_scroll_$pageNumber")
                .verticalScroll(rememberScrollState())
        } else {
            Modifier
        }
        Box(modifier = scrollModifier, contentAlignment = Alignment.TopCenter) {
            Box(
                modifier = Modifier
                    .width(metrics.pageWidth)
                    .then(metrics.pageHeight?.let { Modifier.height(it) } ?: Modifier.fillMaxHeight()),
            ) {
                // Book page stacked darkened strips & 3 concentric open-spine hairlines behind/around paper
                if (isBook) {
                    BookEdgeDecorationLayer(
                        roundLeft = roundLeft,
                        roundRight = roundRight,
                        cornerRadiusDp = cornerRadiusDp.value,
                        verticalInset = paperVerticalMargin,
                        borderColor = themeSpec.edgeBorderColor,
                        pageColor = themeSpec.pageBg,
                        modifier = Modifier.fillMaxSize(),
                    )
                }

                // Main paper sheet clipped to physical outer-only corners (zero spine corner rounding)
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .absolutePadding(
                            left = paperLeftMargin,
                            right = paperRightMargin,
                            top = paperVerticalMargin,
                            bottom = paperVerticalMargin,
                        )
                        .testTag("mushaf_paper_sheet_$pageNumber")
                        .then(
                            if (continuous) Modifier else Modifier.clip(outerShape).background(themeSpec.pageBg),
                        ),
                ) {
                    // 1. Core native Android Canvas surface strictly inside safe top/bottom gutters
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(
                                start = textPadding,
                                end = textPadding,
                                top = (metrics.padTop - paperVerticalMargin).coerceAtLeast(0.dp),
                                bottom = (metrics.padBottom - paperVerticalMargin).coerceAtLeast(0.dp),
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (useQcf) {
                            QcfPageCanvas(
                                pageNumber = pageNumber,
                                repository = repository,
                                decorations = decorations,
                                basmalaText = pageData?.basmalaText.orEmpty(),
                                themeSpec = themeSpec,
                                tajweedEnabled = tajweedEnabled,
                                allahNameHighlightEnabled = allahNameHighlightEnabled,
                                allahNameColor = allahNameColor,
                                annotations = pageAnnotations,
                                activePlayingVerses = activePlayingVerses,
                                searchHighlightedVerse = searchHighlightedVerse,
                                searchHighlightedWordPositions = searchHighlightedWordPositions,
                                arabicTextWeight = arabicTextWeight,
                                onToggleImmersive = onToggleImmersive,
                                onLongPressQcf = onLongPressQcf,
                                onLongPressNotReady = onLongPressNotReady,
                                centerOpeningPages = centersOpeningPages,
                                continuous = continuous,
                                recitation = recitation,
                                onRecitationMarkTap = onRecitationMarkTap,
                                modifier = Modifier.fillMaxSize(),
                            )
                        } else {
                            MushafCanvas(
                                pageNumber = pageNumber,
                                shapedPage = pageData?.shapedPage,
                                decorations = decorations,
                                renderer = renderer,
                                rewayah = rewayah,
                                themeSpec = themeSpec,
                                tajweedEnabled = tajweedEnabled,
                                showRewayahDiffs = showRewayahDiffs,
                                rewayahDiffs = pageData?.rewayahDiffs,
                                annotations = pageAnnotations,
                                activePlayingVerses = activePlayingVerses,
                                searchHighlightedVerse = searchHighlightedVerse,
                                searchHighlightedWordPositions = searchHighlightedWordPositions,
                                arabicTextWeight = arabicTextWeight,
                                onViewportMeasured = onViewportMeasured,
                                onToggleImmersive = onToggleImmersive,
                                onLongPressHit = onLongPressDk,
                                onLongPressNotReady = onLongPressNotReady,
                                centerOpeningPages = centersOpeningPages,
                                continuous = continuous,
                                recitation = recitation,
                                onRecitationMarkTap = onRecitationMarkTap,
                                modifier = Modifier.fillMaxSize(),
                            )
                            if (pageData?.shapedPage == null) {
                                LoadingIndicator(
                                    color = themeSpec.text.copy(alpha = 0.55f),
                                    spinnerSize = 26.dp,
                                    strokeWidth = 2.5.dp,
                                )
                            }
                        }
                    }

                    // 2. Subtle page header metadata row positioned strictly clear below top chrome
                    if (!continuous) {
                        Row(
                            modifier = Modifier
                                .align(Alignment.TopCenter)
                                .fillMaxWidth()
                                .padding(
                                    top = (metrics.labelTop - paperVerticalMargin).coerceAtLeast(4.dp),
                                    start = textPadding + 8.dp,
                                    end = textPadding + 8.dp,
                                ),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = surahLabel,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Normal,
                                color = themeSpec.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            if (juzLabel.isNotBlank()) {
                                Text(
                                    text = juzLabel,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Normal,
                                    color = themeSpec.textSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }

                // 3. Bottom-center localized page numeral centered on full pageWidth (`main.tsx:410-422`)
                if (!continuous) {
                    Text(
                        text = pageNumeralLabel,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Normal,
                        color = themeSpec.textSecondary,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = metrics.pageNumberBottom(isBook)),
                    )
                }

                // Topmost hairline border on main paper outer edge (zero spine vertical border)
                if (isBook) {
                    BookInnerBorderOverlay(
                        roundLeft = roundLeft,
                        roundRight = roundRight,
                        cornerRadiusDp = cornerRadiusDp.value,
                        verticalInset = paperVerticalMargin,
                        borderColor = themeSpec.edgeBorderColor,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
        }
    }
}

/**
 * Compatibility overload accepting raw overlay collections (preserved for Robolectric/Roborazzi
 * snapshot tests while production callers pass immutable [MushafUserAnnotations]).
 */
@Composable
fun MushafPageFrame(
    pageNumber: Int,
    pageData: MushafPageRenderData?,
    repository: BayaanRepository,
    renderer: MushafRenderer,
    rewayah: RewayahId,
    pageDesign: MushafPageDesign,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    showRewayahDiffs: Boolean,
    allahNameHighlightEnabled: Boolean,
    allahNameColor: Color?,
    activePlayingVerses: Set<VerseKey>,
    selectedVerseKeys: Set<VerseKey>,
    searchHighlightedVerse: VerseKey?,
    highlightsByVerse: Map<VerseKey, VerseHighlight>,
    bookmarkedVerses: Set<VerseKey>,
    arabicTextWeight: MushafTextWeight,
    onViewportMeasured: (widthDp: Float, heightDp: Float) -> Unit,
    onToggleImmersive: () -> Unit,
    onLongPressDk: (DkLongPressHit) -> Unit,
    onLongPressQcf: (dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    symmetricEdges: Boolean = false,
    isDualSpreadPane: Boolean = false,
    selectedWordIds: Set<Long> = emptySet(),
    centerOpeningPages: Boolean = true,
) {
    val userAnnotations = remember(bookmarkedVerses, highlightsByVerse, selectedVerseKeys, selectedWordIds) {
        MushafUserAnnotations(
            bookmarkedVerses = bookmarkedVerses,
            highlightsByVerse = highlightsByVerse,
            selectedVerseKeys = selectedVerseKeys,
            selectedWordIds = selectedWordIds,
        )
    }
    MushafPageFrame(
        pageNumber = pageNumber,
        pageData = pageData,
        repository = repository,
        renderer = renderer,
        rewayah = rewayah,
        pageDesign = pageDesign,
        themeSpec = themeSpec,
        tajweedEnabled = tajweedEnabled,
        showRewayahDiffs = showRewayahDiffs,
        allahNameHighlightEnabled = allahNameHighlightEnabled,
        allahNameColor = allahNameColor,
        activePlayingVerses = activePlayingVerses,
        userAnnotations = userAnnotations,
        searchHighlightedVerse = searchHighlightedVerse,
        arabicTextWeight = arabicTextWeight,
        onViewportMeasured = onViewportMeasured,
        onToggleImmersive = onToggleImmersive,
        onLongPressDk = onLongPressDk,
        onLongPressQcf = onLongPressQcf,
        onLongPressNotReady = onLongPressNotReady,
        modifier = modifier,
        symmetricEdges = symmetricEdges,
        isDualSpreadPane = isDualSpreadPane,
        centerOpeningPages = centerOpeningPages,
    )
}

private fun darkenPaper(color: Color, factor: Float): Color = Color(
    red = (color.red * (1f - factor)).coerceIn(0f, 1f),
    green = (color.green * (1f - factor)).coerceIn(0f, 1f),
    blue = (color.blue * (1f - factor)).coerceIn(0f, 1f),
    alpha = 1f,
)

/**
 * Draws the two stepped full-height darkened paper sheets behind the main page + their two outer
 * hairline borders matching `develop-ref/components/mushaf/PageEdgeDecoration.tsx:6-204`.
 *
 * Uses [Modifier.drawWithCache] so all [Path]s, [Rect]s, and [Stroke] are computed ONCE per
 * size/flag change and `onDrawBehind` executes strictly `drawPath(...)` with ZERO per-frame
 * allocations or path rebuilds.
 */
@Composable
internal fun BookEdgeDecorationLayer(
    roundLeft: Boolean,
    roundRight: Boolean,
    cornerRadiusDp: Float,
    verticalInset: Dp,
    borderColor: Color,
    pageColor: Color,
    modifier: Modifier = Modifier,
) {
    val strip0Color = remember(pageColor) { darkenPaper(pageColor, 0.08f) }
    val strip1Color = remember(pageColor) { darkenPaper(pageColor, 0.04f) }
    val border0 = remember(borderColor) { borderColor.copy(alpha = (borderColor.alpha * 0.70f).coerceAtLeast(0.08f)) }
    val border1 = remember(borderColor) { borderColor.copy(alpha = (borderColor.alpha * 0.85f).coerceAtLeast(0.10f)) }

    Box(
        modifier = modifier.drawWithCache {
            val edgeStroke = Stroke(width = 1.dp.toPx())
            val topY = verticalInset.toPx()
            val bottomY = (size.height - topY).coerceAtLeast(topY + 1f)
            val r = cornerRadiusDp.dp.toPx().coerceAtMost((bottomY - topY) * 0.45f)
            val offset0 = BookEdgeOffsets[0].toPx()
            val offset1 = BookEdgeOffsets[1].toPx()

            val left0 = if (roundLeft) offset0 else 0f
            val right0 = if (roundRight) size.width - offset0 else size.width
            val fillPath0 = Path().also {
                buildAsymmetricSheetPath(it, left0, topY, right0, bottomY, r, roundLeft, roundRight)
            }
            val strokePath0 = Path().also {
                buildOpenBookBorderPath(it, left0, topY, right0, bottomY, r, roundLeft, roundRight)
            }

            val left1 = if (roundLeft) offset1 else 0f
            val right1 = if (roundRight) size.width - offset1 else size.width
            val fillPath1 = Path().also {
                buildAsymmetricSheetPath(it, left1, topY, right1, bottomY, r, roundLeft, roundRight)
            }
            val strokePath1 = Path().also {
                buildOpenBookBorderPath(it, left1, topY, right1, bottomY, r, roundLeft, roundRight)
            }

            onDrawBehind {
                drawPath(path = fillPath0, color = strip0Color)
                drawPath(path = strokePath0, color = border0, style = edgeStroke)
                drawPath(path = fillPath1, color = strip1Color)
                drawPath(path = strokePath1, color = border1, style = edgeStroke)
            }
        },
    )
}

/**
 * Draws the innermost (layer 2) main-page open hairline border on top of the clipped paper sheet.
 * Caches its [Path] and [Stroke] via [Modifier.drawWithCache] for strictly zero per-frame allocations.
 */
@Composable
internal fun BookInnerBorderOverlay(
    roundLeft: Boolean,
    roundRight: Boolean,
    cornerRadiusDp: Float,
    verticalInset: Dp,
    borderColor: Color,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier.drawWithCache {
            val edgeStroke = Stroke(width = 1.dp.toPx())
            val topY = verticalInset.toPx()
            val bottomY = (size.height - topY).coerceAtLeast(topY + 1f)
            val r = cornerRadiusDp.dp.toPx().coerceAtMost((bottomY - topY) * 0.45f)
            val offset2 = BookEdgeOffsets[2].toPx()
            val left2 = if (roundLeft) offset2 else 0f
            val right2 = if (roundRight) size.width - offset2 else size.width
            val strokePath = Path().also {
                buildOpenBookBorderPath(it, left2, topY, right2, bottomY, r, roundLeft, roundRight)
            }

            onDrawBehind {
                drawPath(path = strokePath, color = borderColor, style = edgeStroke)
            }
        },
    )
}

/** Closed sheet silhouette with rounded corners STRICTLY on the outer page edge(s), flat at the spine. */
private fun buildAsymmetricSheetPath(
    path: Path,
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    radius: Float,
    roundLeft: Boolean,
    roundRight: Boolean,
) {
    val rL = if (roundLeft) radius.coerceAtMost((right - left) * 0.45f) else 0f
    val rR = if (roundRight) radius.coerceAtMost((right - left) * 0.45f) else 0f
    path.reset()
    path.moveTo(left + rL, top)
    path.lineTo(right - rR, top)
    if (rR > 0f) {
        path.arcTo(
            rect = Rect(right - 2f * rR, top, right, top + 2f * rR),
            startAngleDegrees = -90f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
    }
    path.lineTo(right, bottom - rR)
    if (rR > 0f) {
        path.arcTo(
            rect = Rect(right - 2f * rR, bottom - 2f * rR, right, bottom),
            startAngleDegrees = 0f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
    }
    path.lineTo(left + rL, bottom)
    if (rL > 0f) {
        path.arcTo(
            rect = Rect(left, bottom - 2f * rL, left + 2f * rL, bottom),
            startAngleDegrees = 90f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
    }
    path.lineTo(left, top + rL)
    if (rL > 0f) {
        path.arcTo(
            rect = Rect(left, top, left + 2f * rL, top + 2f * rL),
            startAngleDegrees = 180f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
    }
    path.close()
}

/**
 * Open border path that strokes top + outer rounded vertical edge(s) + bottom while omitting any
 * vertical line along the inner binding spine (when `roundLeft != roundRight`).
 */
private fun buildOpenBookBorderPath(
    path: Path,
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    radius: Float,
    roundLeft: Boolean,
    roundRight: Boolean,
) {
    if (roundLeft && roundRight) {
        buildAsymmetricSheetPath(path, left, top, right, bottom, radius, roundLeft = true, roundRight = true)
        return
    }
    val r = radius.coerceAtMost((right - left) * 0.45f)
    path.reset()
    if (roundRight) {
        // Right/odd page: spine is at `left`, rounded outer edge is at `right`
        path.moveTo(left, top)
        path.lineTo(right - r, top)
        path.arcTo(
            rect = Rect(right - 2f * r, top, right, top + 2f * r),
            startAngleDegrees = -90f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        path.lineTo(right, bottom - r)
        path.arcTo(
            rect = Rect(right - 2f * r, bottom - 2f * r, right, bottom),
            startAngleDegrees = 0f,
            sweepAngleDegrees = 90f,
            forceMoveTo = false,
        )
        path.lineTo(left, bottom)
    } else if (roundLeft) {
        // Left/even page: spine is at `right`, rounded outer edge is at `left`
        path.moveTo(right, top)
        path.lineTo(left + r, top)
        path.arcTo(
            rect = Rect(left, top, left + 2f * r, top + 2f * r),
            startAngleDegrees = -90f,
            sweepAngleDegrees = -90f,
            forceMoveTo = false,
        )
        path.lineTo(left, bottom - r)
        path.arcTo(
            rect = Rect(left, bottom - 2f * r, left + 2f * r, bottom),
            startAngleDegrees = 180f,
            sweepAngleDegrees = -90f,
            forceMoveTo = false,
        )
        path.lineTo(right, bottom)
    }
}
