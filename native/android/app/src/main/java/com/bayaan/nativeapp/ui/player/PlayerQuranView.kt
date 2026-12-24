package com.bayaan.nativeapp.ui.player

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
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
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.MushafBasmalaText
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.MushafVerseText
import com.bayaan.nativeapp.ui.mushaf.drawPreparedSurahHeaderBanner
import com.bayaan.nativeapp.ui.mushaf.footnoteKeyAt
import com.bayaan.nativeapp.ui.mushaf.prepareSurahHeaderBanner
import com.bayaan.nativeapp.ui.study.rememberAllahNameColor
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.first

private val SUP_FOOTNOTE_REGEX = Regex("""<sup[^>]*foot_note=["']?([^"'\s>]+)["']?[^>]*>(.*?)</sup>""")
private val HTML_TAG_REGEX = Regex("""<[^>]+>""")

/**
 * Immutable annotation bundle passed to [PlayerQuranView] so Compose compiler reports zero
 * unstable collection parameters (`Set`/`Map`) on the hot follow-along player surface.
 */
@Immutable
data class PlayerVerseAnnotations(
    val bookmarkedVerseKeys: Set<VerseKey> = emptySet(),
    val highlightedVerseColors: Map<VerseKey, String> = emptyMap(),
)

@Immutable
private data class PlayerTranslationEditionIds(
    val ids: List<String>,
)

@Immutable
private data class PlayerSurahRows(
    val surahId: Int,
    val rewayah: RewayahId,
    val rows: List<PlayerQuranRow>,
)

@Immutable
private data class PlayerTranslationItem(
    val editionId: String,
    val editionName: String,
    val plainText: String,
    val rawText: String,
    val isRtl: Boolean,
    val footnotes: Map<String, String>,
)

private suspend fun <T> safeLoad(block: suspend () -> T): T? = try {
    block()
} catch (cancel: CancellationException) {
    throw cancel
} catch (_: Exception) {
    null
}

/**
 * Follow-Along `PlayerQuranView` matching `develop-ref/components/player/v2/PlayerContent/QuranView/`
 * (`VerseItem.tsx`, `QuranView.tsx`) & Android visual parity requirements:
 *
 * - **Whole-verse `alpha(0.12)` monochrome highlight** (`colors.text(0.12f)`, `RoundedCornerShape(8.dp)`)
 *   on the active reciting verse (and on Basmala during [isInBasmalaIntro]).
 * - **The mushaf's own words of the playing rewayah** ([rewayah], null until it is known): one row per
 *   verse in that rewayah's numbering, drawn in the DigitalKhatt font the words are encoded for.
 * - **Upright `Manrope-Regular` translation & upright attribution** (`FontStyle.Normal` — strictly
 *   NO italic attribution!), with clickable default Blue superscript footnotes + inline `text @ 10%`
 *   footnote drawer.
 * - **Tap verse -> seek** ([onVerseSeek]) and **tap Arabic word -> Word Study** ([onWordTap]);
 *   long-press or `...` button opens Verse Actions ([onOpenVerseActions]); tapping the Surah header
 *   or Basmala toggles Immersive Mode ([onVerseTap]).
 * - **Floating `40.dp` Recenter FAB** when follow-along is manually scrolled/unlocked.
 */
@Composable
fun PlayerQuranView(
    surahId: Int,
    activeVerse: VerseKey?,
    repository: BayaanRepository,
    followAlongLocked: Boolean,
    onUserScrolled: () -> Unit,
    onVerseTap: () -> Unit,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
    isInBasmalaIntro: Boolean = false,
    annotations: PlayerVerseAnnotations = PlayerVerseAnnotations(),
    onVerseSeek: ((VerseKey) -> Unit)? = null,
    onWordTap: ((VerseKey, Int) -> Unit)? = null,
    onOpenVerseActions: ((VerseKey) -> Unit)? = null,
    onRecenterFollowAlong: (() -> Unit)? = null,
    rewayah: RewayahId? = RewayahId.HAFS,
) {
    val bookmarkedVerseKeys = annotations.bookmarkedVerseKeys
    val highlightedVerseColors = annotations.highlightedVerseColors
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val surah: SurahMeta = RustQuranMetadata.surahById(surahId) ?: return
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val listState = rememberLazyListState()
    val settings by repository.observeAppSettings().collectAsStateWithLifecycle()
    val textWeight = MushafTextWeight.fromId(settings.arabicTextWeight)
    val allahNameColor = rememberAllahNameColor(colors.isDark)
    val textRewayah = rewayah ?: RewayahId.HAFS
    val arabicFont = rememberStudyArabicFontFamily(studyArabicScript(prefs.mushafScript, textRewayah))
    val tajweedEnabled = prefs.tajweedEnabled && rewayah == RewayahId.HAFS
    val headerItems = if (QuranViewLogic.showsBasmalaHeader(surahId) && surah.bismillahPre) 2 else 1

    val loadedRows by produceState<PlayerSurahRows?>(null, repository, surah.id, rewayah, colors.isDark, tajweedEnabled) {
        val shown = rewayah ?: return@produceState
        val rows = safeLoad { repository.loadPlayerRows(surah, shown, colors.isDark, tajweedEnabled) } ?: return@produceState
        value = PlayerSurahRows(surah.id, shown, rows)
    }
    val rows = loadedRows?.takeIf { it.surahId == surah.id && it.rewayah == rewayah }?.rows
        ?: remember(surah, rewayah) { if (rewayah == RewayahId.HAFS) hafsPlayerRows(surah) else emptyList() }
    val activeRow = remember(rows, activeVerse) {
        rows.indexOfFirst { it.label != null && activeVerse in it.hafsKeys }.takeIf { it >= 0 }
    }

    val basmala by produceState<String?>(null, repository, textRewayah, surah.id) {
        value = safeLoad { repository.getRewayahBasmalaText(textRewayah, surah.id) }
    }

    val surahBanner by produceState<FfiSurahBannerDescriptor?>(
        initialValue = null,
        surah.id,
        surah.startPage,
        textRewayah,
        repository,
    ) {
        value = safeLoad {
            repository.getPageDecorations(
                script = MushafScript.MADANI_1421,
                rewayah = textRewayah,
                pageNumber = surah.startPage,
            )?.surahBanners?.firstOrNull { it.surahNumber.toInt() == surah.id }
        }
    }

    val activeEditionIds = remember(prefs.activeTranslationIds, prefs.translationEditionId) {
        PlayerTranslationEditionIds(
            prefs.activeTranslationIds.takeIf { it.isNotEmpty() } ?: listOf(prefs.translationEditionId),
        )
    }

    // Follow-along: wait for non-zero viewport height before computing the 30% top offset
    // (`QuranView/index.tsx:564-569` `viewPosition: 0.3`). Jump instantaneously on initial surah
    // open so SurahDivider & Verse 1:1 stay framed cleanly above Verse 1:2 with zero animation race,
    // then animate smoothly on subsequent active ayah ticks (A4-V02, A4-V08).
    var hasInitialScrollPositioned by remember(surahId) { mutableStateOf(false) }
    LaunchedEffect(activeRow, followAlongLocked, surahId) {
        if (!followAlongLocked) return@LaunchedEffect
        val index = QuranViewLogic.scrollIndexFor(activeRow?.plus(1), rows.size, headerItems) ?: return@LaunchedEffect
        val viewportHeight = snapshotFlow { listState.layoutInfo.viewportSize.height }
            .first { it > 0 }
        val topOffset = -(viewportHeight * 0.30f).toInt()
        if (!hasInitialScrollPositioned) {
            listState.scrollToItem(index = index, scrollOffset = topOffset)
            hasInitialScrollPositioned = true
        } else {
            listState.animateScrollToItem(index = index, scrollOffset = topOffset)
        }
    }

    // Only genuine user drag gestures unlock follow-along (never programmatic animateScrollToItem).
    LaunchedEffect(listState.interactionSource) {
        listState.interactionSource.interactions.collect { interaction ->
            if (interaction is DragInteraction.Start) {
                onUserScrolled()
            }
        }
    }

    val headerTapInteraction = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = contentPadding,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            item(key = "surah-header") {
                SurahHeaderBlock(
                    surah = surah,
                    banner = surahBanner,
                    onTap = onVerseTap,
                    interaction = headerTapInteraction,
                )
            }

            if (headerItems == 2) {
                item(key = "basmala") {
                    val basmalaShape = RoundedCornerShape(8.dp)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(basmalaShape)
                            .background(
                                color = if (isInBasmalaIntro) colors.text(0.12f) else Color.Transparent,
                                shape = basmalaShape,
                            )
                            .clickable(
                                interactionSource = headerTapInteraction,
                                indication = null,
                                onClick = onVerseTap,
                            )
                            .padding(horizontal = 8.dp, vertical = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        MushafBasmalaText(
                            text = basmala.orEmpty(),
                            fontFamily = arabicFont,
                            fontSizeSp = 26f,
                            textColor = colors.text,
                            textWeight = textWeight,
                        )
                    }
                }
            }

            items(items = rows, key = { row -> "verse-$surahId-${row.key}" }) { row ->
                val translations by rememberPlayerTranslations(
                    repository = repository,
                    verseKeys = row.translationKeys,
                    editionIds = activeEditionIds,
                    fallbackEditionId = prefs.translationEditionId,
                )
                val highlightHex = row.hafsKeys.firstNotNullOfOrNull(highlightedVerseColors::get)
                val highlightColor = remember(highlightHex) {
                    highlightHex?.let { hex ->
                        runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrNull()
                    }
                }
                val onSeek = {
                    if (onVerseSeek != null && row.label != null) onVerseSeek(row.verseKey) else onVerseTap()
                }
                PlayerVerseRow(
                    row = row,
                    translations = translations,
                    rewayah = textRewayah,
                    active = row.label != null && activeVerse in row.hafsKeys && !isInBasmalaIntro,
                    isBookmarked = row.label != null && row.hafsKeys.any(bookmarkedVerseKeys::contains),
                    highlightColor = highlightColor.takeIf { row.label != null },
                    numbering = prefs.language.numberingSystem,
                    arabicFont = arabicFont,
                    arabicTextWeight = textWeight,
                    tajweedEnabled = tajweedEnabled,
                    allahNameColor = allahNameColor,
                    arabicFontScale = prefs.arabicFontScale,
                    translationFontScale = prefs.translationFontScale,
                    onVerseSeek = onSeek,
                    onWordTap = { verseKey, wordPosition ->
                        if (onWordTap != null) onWordTap(verseKey, wordPosition) else onSeek()
                    },
                    onOpenVerseActions = {
                        if (row.label != null) onOpenVerseActions?.invoke(row.verseKey)
                    },
                )
            }
        }

        // Recenter FAB when user manually scrolled away from the actively reciting verse
        AnimatedVisibility(
            visible = !followAlongLocked && activeRow != null && onRecenterFollowAlong != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(
                    end = 18.dp,
                    bottom = contentPadding.calculateBottomPadding() + 12.dp,
                ),
        ) {
            val activeAccent = colors.playerActiveAccent()
            val fabRipple = remember { ripple(bounded = true, radius = 20.dp) }
            Surface(
                modifier = Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .semantics {
                        contentDescription = strings.get(
                            "player:a11y.followAlong",
                            fallback = "Follow along",
                        )
                    }
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = fabRipple,
                        role = Role.Button,
                        onClick = { onRecenterFollowAlong?.invoke() },
                    ),
                shape = CircleShape,
                color = colors.card,
                contentColor = activeAccent,
                tonalElevation = 0.dp,
                shadowElevation = 6.dp,
                border = BorderStroke(1.dp, colors.text(0.12f)),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    BayaanIconImage(
                        icon = BayaanIcon.Locate,
                        contentDescription = null,
                        tint = activeAccent,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun rememberPlayerTranslations(
    repository: BayaanRepository,
    verseKeys: List<VerseKey>,
    editionIds: PlayerTranslationEditionIds,
    fallbackEditionId: String,
): State<List<PlayerTranslationItem>> = produceState(
    initialValue = emptyList(),
    repository,
    verseKeys,
    editionIds,
    fallbackEditionId,
) {
    val items = verseKeys.flatMap { loadTranslations(repository, it, editionIds, fallbackEditionId) }
    // A row of several Hafs verses names each edition once, after the last of them.
    value = items.groupBy { it.editionId }.values.flatMap { edition ->
        edition.mapIndexed { index, item -> if (index == edition.lastIndex) item else item.copy(editionName = "") }
    }
}

private suspend fun loadTranslations(
    repository: BayaanRepository,
    verseKey: VerseKey,
    editionIds: PlayerTranslationEditionIds,
    fallbackEditionId: String,
): List<PlayerTranslationItem> {
    val rich = safeLoad { repository.verseTranslations(verseKey, editionIds.ids) }.orEmpty().mapNotNull { t ->
        val plain = t.text.trim()
        if (plain.isEmpty()) {
            null
        } else {
            PlayerTranslationItem(
                editionId = t.editionId,
                editionName = t.editionName,
                plainText = plain,
                rawText = t.rawText.ifBlank { plain },
                isRtl = t.direction == FfiTextDirection.RTL,
                footnotes = t.footnotes,
            )
        }
    }
    if (rich.isNotEmpty()) return rich
    val fallback = safeLoad { repository.getVerseTranslation(verseKey, fallbackEditionId) }
        ?.takeIf { it.text.isNotBlank() }
        ?: return emptyList()
    return listOf(
        PlayerTranslationItem(
            editionId = fallback.editionId,
            editionName = fallback.editionId.replaceFirstChar { it.uppercase() },
            plainText = fallback.text.trim(),
            rawText = fallback.text.trim(),
            isRtl = fallback.direction == TextDirection.RTL,
            footnotes = emptyMap(),
        ),
    )
}

/**
 * Ornamental `SurahDivider` matching `develop-ref/components/player/v2/PlayerContent/QuranView/SurahDivider.tsx`
 * & A2 `VerseByVerseScreen.ReadingListSurahDivider`: `quran-common.ttf` cartouche (`U+E000`) +
 * calligraphic `surah-name-qcf.ttf` Surah title directly on `colors.background` (A4-V08).
 */
@Composable
private fun SurahHeaderBlock(
    surah: SurahMeta,
    banner: FfiSurahBannerDescriptor?,
    onTap: () -> Unit,
    interaction: MutableInteractionSource,
) {
    val colors = Bayaan.colors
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

    val defaultTextArgb = colors.text.toArgb()
    val dividerArgb = colors.text(0.68f).toArgb()
    val calligraphyColorFilter = remember(defaultTextArgb) {
        PorterDuffColorFilter(defaultTextArgb, PorterDuff.Mode.SRC_IN)
    }

    val dividerChar = banner?.dividerFrameChar?.takeIf { it.isNotEmpty() } ?: "\uE000"
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("player_quran_surah_header")
            .clickable(interactionSource = interaction, indication = null, onClick = onTap)
            .padding(horizontal = 4.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (banner != null) {
            val canvasHeightDp = remember(ornamentTypeface, maxWidth, dividerChar, density) {
                if (ornamentTypeface == null) {
                    62.dp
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
                            .coerceIn(50f * density, 88f * density)
                        ((visualH + 6f * density) / density).dp
                    } else {
                        62.dp
                    }
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(canvasHeightDp)
                    .semantics { contentDescription = surah.name }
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
        } else {
            SurahCalligraphyLabel(
                surah = surah,
                textColor = colors.text,
                height = 46.dp,
                maxWidth = 240.dp,
                fallbackFontSizeSp = 30f,
            )
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PlayerVerseRow(
    row: PlayerQuranRow,
    translations: List<PlayerTranslationItem>,
    rewayah: RewayahId,
    active: Boolean,
    isBookmarked: Boolean,
    highlightColor: Color?,
    numbering: NumberingSystem,
    arabicFont: FontFamily,
    arabicTextWeight: MushafTextWeight,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    arabicFontScale: Float,
    translationFontScale: Float,
    onVerseSeek: () -> Unit,
    onWordTap: (VerseKey, Int) -> Unit,
    onOpenVerseActions: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val activeAccent = colors.playerActiveAccent()
    val latestOnVerseSeek by rememberUpdatedState(onVerseSeek)
    val latestOnOpenVerseActions by rememberUpdatedState(onOpenVerseActions)

    val rowShape = RoundedCornerShape(8.dp)
    val rowBackground = when {
        active -> colors.text(0.12f)
        highlightColor != null -> highlightColor.copy(alpha = 0.14f)
        else -> Color.Transparent
    }

    var activeFootnote by remember(row.key) { mutableStateOf<Pair<String, String>?>(null) }

    val arabicSizeSp = (25f * arabicFontScale.coerceIn(0.8f, 1.5f))
    // Match develop-ref VerseItem default 18sp translation at full 100% textColor (A4-V08).
    val translationSizeSp = (18f * translationFontScale.coerceIn(0.85f, 1.4f))
    val translationLineHeightSp = translationSizeSp * 1.45f

    Column(modifier = Modifier.fillMaxWidth()) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(rowShape)
                .background(rowBackground, rowShape)
                .combinedClickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onVerseSeek,
                    onLongClick = onOpenVerseActions,
                )
                .padding(horizontal = 10.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            // Compact verse metadata row (`surah:ayah` text@8% pill + 12dp BookmarkOutline + `...` button)
            if (row.label != null) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(colors.text(0.08f), RoundedCornerShape(6.dp))
                                .padding(horizontal = 6.dp, vertical = 2.dp),
                        ) {
                            Text(
                                text = numbering.formatText(row.label),
                                style = type.style(12f, FontWeight.Medium),
                                color = colors.text,
                            )
                        }
                        if (isBookmarked) {
                            Icon(
                                imageVector = BayaanMushafIcons.BookmarkOutline,
                                contentDescription = strings.get("common:terms.bookmark", fallback = "Bookmark"),
                                tint = colors.text(0.70f),
                                modifier = Modifier.size(12.dp),
                            )
                        }
                        if (highlightColor != null) {
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(highlightColor),
                            )
                        }
                    }

                    val optionsRipple = remember { ripple(bounded = false, radius = 16.dp) }
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = optionsRipple,
                                role = Role.Button,
                                onClick = onOpenVerseActions,
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.MoreHorizontal,
                            contentDescription = strings.get("player:a11y.moreOptions", fallback = "More options"),
                            tint = colors.text(0.50f),
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }

            if (row.words.isNotEmpty()) {
                MushafVerseText(
                    words = row.words,
                    fontFamily = arabicFont,
                    fontSizeSp = arabicSizeSp,
                    textColor = colors.text,
                    textWeight = arabicTextWeight,
                    tajweedEnabled = tajweedEnabled,
                    allahNameColor = allahNameColor,
                    onWordTap = onWordTap,
                    onTap = onVerseSeek,
                    onLongPress = onOpenVerseActions,
                    textAlign = if (row.label != null) TextAlign.Start else TextAlign.Center,
                )
            }

            // Upright Manrope-Regular 18sp Translations at full 100% textColor + Upright Attribution
            translations.forEach { translation ->
                val annotated = remember(translation.rawText, translation.plainText, translation.footnotes, activeAccent) {
                    buildPlayerTranslationAnnotated(
                        rawText = translation.rawText,
                        plainText = translation.plainText,
                        footnotes = translation.footnotes,
                        supSizeSp = (translationSizeSp * 0.65f).coerceAtLeast(10f),
                        supColor = activeAccent,
                    )
                }
                var transLayout by remember(annotated) {
                    mutableStateOf<TextLayoutResult?>(null)
                }

                CompositionLocalProvider(
                    LocalLayoutDirection provides if (translation.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
                ) {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = annotated,
                            style = type.style(
                                size = translationSizeSp,
                                weight = FontWeight.Normal,
                                lineHeight = translationLineHeightSp,
                            ).copy(fontStyle = FontStyle.Normal),
                            color = colors.text,
                            textAlign = TextAlign.Start,
                            onTextLayout = { transLayout = it },
                            modifier = Modifier
                                .fillMaxWidth()
                                .pointerInput(annotated) {
                                    detectTapGestures(
                                        onTap = { tapOffset ->
                                            val layout = transLayout
                                            if (layout != null && translation.footnotes.isNotEmpty()) {
                                                val fnKey = footnoteKeyAt(layout, annotated, tapOffset)
                                                val fnBody = fnKey?.let { translation.footnotes[it] }
                                                if (fnKey != null && !fnBody.isNullOrBlank()) {
                                                    activeFootnote = if (activeFootnote?.first == fnKey) {
                                                        null
                                                    } else {
                                                        fnKey to fnBody
                                                    }
                                                    return@detectTapGestures
                                                }
                                            }
                                            latestOnVerseSeek()
                                        },
                                        onLongPress = { latestOnOpenVerseActions() },
                                    )
                                },
                        )
                        // Upright attribution (`Manrope-Regular`, 11.sp, text@60%, strictly NO italic!)
                        if (translation.editionName.isNotBlank()) {
                            Text(
                                text = translation.editionName,
                                style = type.style(11f, FontWeight.Normal).copy(fontStyle = FontStyle.Normal),
                                color = colors.text(0.60f),
                                textAlign = TextAlign.Start,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(top = 2.dp),
                            )
                        }
                    }
                }
            }

            row.dividedParts.forEach { part ->
                RewayahVerseText.dividedVerseNote(part, rewayah.shortLabel)?.let { note ->
                    Text(text = note, style = type.style(12f), color = colors.text(0.60f))
                }
            }

            // Inline expandable Footnote box (`text @ 10%`, `8.dp` radius, `12.dp` padding)
            val shownFootnote = activeFootnote
            if (shownFootnote != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(colors.text(0.10f), RoundedCornerShape(8.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = strings.get("player:verse.footnote", fallback = "Footnote"),
                            style = type.style(14f, FontWeight.Bold),
                            color = colors.text,
                        )
                        Box(
                            modifier = Modifier
                                .size(24.dp)
                                .clip(CircleShape)
                                .clickable(role = Role.Button) { activeFootnote = null },
                            contentAlignment = Alignment.Center,
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Close,
                                contentDescription = strings.get("common:actions.close", fallback = "Close"),
                                tint = colors.text,
                                modifier = Modifier.size(14.dp),
                            )
                        }
                    }
                    Text(
                        text = shownFootnote.second,
                        style = type.style(13.5f, FontWeight.Normal, lineHeight = 20f)
                            .copy(fontStyle = FontStyle.Normal),
                        color = colors.text,
                    )
                }
            }
        }

        // Hairline divider strictly OUTSIDE the rounded highlight container (A4-V08).
        HorizontalDivider(
            thickness = 0.5.dp,
            color = colors.text(0.08f),
        )
    }
}

private fun buildPlayerTranslationAnnotated(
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
                    val start = length
                    append(key)
                    val end = length
                    addStyle(supStyle, start, end)
                    addStringAnnotation(tag = "footnote", annotation = key, start = start, end = end)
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

/** Placeholder shown instead of the QuranView for tracks that are not Quran surahs (uploads, adhkar). */
@Composable
fun PlayerArtworkPlaceholder(
    title: String,
    artist: String,
    artworkUrl: String?,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
    artworkSize: Dp = 220.dp,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .padding(contentPadding),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            PlayerReciterArtwork(
                url = artworkUrl,
                size = artworkSize,
                shape = CircleShape,
                iconSize = artworkSize * 0.36f,
            )
            Text(
                text = title,
                style = type.style(20f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
            )
            if (artist.isNotBlank()) {
                Text(
                    text = artist,
                    style = type.style(14f, FontWeight.SemiBold),
                    color = colors.text(0.60f),
                    textAlign = TextAlign.Center,
                )
            }
        }
    }
}

/** Bookmark teal indicator colour re-exported for verse rows that mark bookmarked ayat. */
internal val VerseBookmarkTint = BayaanSemantic.BookmarkHighlight
