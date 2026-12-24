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
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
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
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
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
import com.bayaan.nativeapp.ui.mushaf.MushafVisualTokens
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

/** The rows read for one surah and rewayah; none when they could not be read. */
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
 * The full player's Quran text (`components/player/v2/PlayerContent/QuranView/`):
 *
 * - **The mushaf's own words of the playing rewayah** ([rewayah], null until it is known): one row per
 *   verse in that rewayah's numbering, drawn in the DigitalKhatt font the words are encoded for. While they
 *   load, or when they cannot be read, the list says so; it never shows another rewayah's text.
 * - **Whole-verse `text @ 12%` band** on every row being recited ([recited], else [activeVerse]) and on the
 *   basmala during [isInBasmalaIntro], only while the list follows the recitation.
 * - Transliteration, translations and word by word as the reader's settings say ([readingAids] overrides the
 *   saved ones).
 * - **A tap anywhere on a verse is [onVerseTap]** (immersive mode); a long press or the `...` button opens the
 *   verse sheet and a long press on a word of the grid opens Word Study: both through [onOpenVerseRow] when it
 *   is given, else through [onOpenVerseActions] and [onWordTap]. [selection] is the row whose sheet is open.
 * - **`40.dp` recenter button** once the reader has scrolled away from the recited verse.
 *
 * A new surah starts at its top and is followed again ([onRecenterFollowAlong]).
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
    onWordTap: ((VerseKey, Int) -> Unit)? = null,
    onOpenVerseActions: ((VerseKey) -> Unit)? = null,
    onRecenterFollowAlong: (() -> Unit)? = null,
    rewayah: RewayahId? = RewayahId.HAFS,
    recited: PlayerRecitedVerse? = null,
    selection: PlayerVerseSelection? = null,
    onOpenVerseRow: ((PlayerVerseSelection) -> Unit)? = null,
    trackingUnavailable: Boolean = false,
    readingAids: PlayerReadingAids? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val surah: SurahMeta = RustQuranMetadata.surahById(surahId) ?: return
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val settings by repository.observeAppSettings().collectAsStateWithLifecycle()
    val notes by repository.observeNotes().collectAsStateWithLifecycle(initialValue = emptyList())
    val notedVerseKeys = remember(notes) { notes.mapTo(HashSet()) { it.verseKey } }
    val savedAids = rememberPlayerReadingAids(repository, prefs.language)
    val aids = readingAids ?: savedAids ?: PlayerReadingAids(showTranslation = false)
    val textWeight = MushafTextWeight.fromId(settings.arabicTextWeight)
    val allahNameColor = rememberAllahNameColor(colors.isDark)
    val textRewayah = rewayah ?: RewayahId.HAFS
    val arabicFont = rememberStudyArabicFontFamily(studyArabicScript(prefs.mushafScript, textRewayah))
    val wordGridFont = rememberStudyArabicFontFamily(studyArabicScript(prefs.mushafScript, RewayahId.HAFS))
    val rowsTajweed = prefs.tajweedEnabled && rewayah == RewayahId.HAFS
    val headerItems = if (QuranViewLogic.showsBasmalaHeader(surahId) && surah.bismillahPre) 2 else 1
    val listState = key(surahId) { rememberLazyListState() }

    var loadAttempt by remember(surah.id, rewayah) { mutableIntStateOf(0) }
    val loadedRows by produceState<PlayerSurahRows?>(
        null,
        repository,
        surah.id,
        rewayah,
        colors.isDark,
        rowsTajweed,
        loadAttempt,
    ) {
        val shown = rewayah ?: return@produceState
        if (value?.rows?.isEmpty() == true) value = null
        val read = safeLoad { repository.loadPlayerRows(surah, shown, colors.isDark, rowsTajweed) }.orEmpty()
        value = PlayerSurahRows(surah.id, shown, read)
    }
    val currentRows = loadedRows?.takeIf { it.surahId == surah.id && it.rewayah == rewayah }
    val rows = currentRows?.rows.orEmpty()

    // The differences are those of the mushaf's own rewayah (`verseRewayahDiffsApply`).
    val showsDifferences = prefs.rewayahHighlightsEnabled && rewayah != RewayahId.HAFS && rewayah == prefs.rewayah
    val rewayahMarks by produceState<PlayerRewayahMarks?>(null, repository, surah.id, rewayah, showsDifferences) {
        value = null
        if (rewayah != null && showsDifferences) {
            value = safeLoad { repository.loadPlayerRewayahMarks(surah, rewayah) }
        }
    }

    // With follow-along off nothing is tracked: no band, no scrolling, no recenter button.
    val followAlongEnabled = prefs.followAlongEnabled
    val isFollowing = followAlongEnabled && followAlongLocked
    val recitedIndices = remember(rows, textRewayah, recited, activeVerse, isInBasmalaIntro, followAlongEnabled) {
        if (!followAlongEnabled || isInBasmalaIntro) {
            emptyList()
        } else {
            recitedRows(rows, textRewayah, recited ?: activeVerse?.let { PlayerRecitedVerse(listOf(it)) })
        }
    }
    val activeRow = recitedIndices.firstOrNull()
    val litRowKeys = if (isFollowing) recitedIndices.map { rows[it].key } else emptyList()
    val isBasmalaLit = isInBasmalaIntro && isFollowing

    val basmala by produceState<String?>(null, repository, rewayah, surah.id) {
        value = null
        val shown = rewayah ?: return@produceState
        value = safeLoad { repository.getRewayahBasmalaText(shown, surah.id) }
    }

    val surahBanner by produceState<FfiSurahBannerDescriptor?>(
        initialValue = null,
        surah.id,
        surah.startPage,
        textRewayah,
        repository,
    ) {
        value = safeLoad { repository.loadSurahBanner(surah, textRewayah) }
    }

    val activeEditionIds = remember(prefs.activeTranslationIds, prefs.translationEditionId) {
        PlayerTranslationEditionIds(
            prefs.activeTranslationIds.takeIf { it.isNotEmpty() } ?: listOf(prefs.translationEditionId),
        )
    }

    val latestOnRecenter by rememberUpdatedState(onRecenterFollowAlong)
    LaunchedEffect(surahId) { latestOnRecenter?.invoke() }

    // Follow-along: the recited verse sits 30% down the viewport (`viewPosition: 0.3`). The first time the
    // list jumps there, afterwards it scrolls.
    var hasInitialScrollPositioned by remember(listState) { mutableStateOf(false) }
    LaunchedEffect(activeRow, isFollowing, listState, rows.size) {
        if (!isFollowing) return@LaunchedEffect
        val index = QuranViewLogic.scrollIndexFor(activeRow?.plus(1), rows.size, headerItems) ?: return@LaunchedEffect
        val viewportHeight = snapshotFlow { listState.layoutInfo.viewportSize.height }
            .first { it > 0 }
        val top = (viewportHeight * 0.30f).toInt()
        if (!hasInitialScrollPositioned) {
            listState.scrollToItem(index = index, scrollOffset = -top)
            hasInitialScrollPositioned = true
        } else {
            listState.animateScrollToItem(index = index, scrollOffset = -top)
        }
        // The rows above grow when their translations arrive and would push the verse down.
        snapshotFlow { listState.layoutInfo.visibleItemsInfo.firstOrNull { it.index == index }?.offset }
            .collect { offset ->
                if (offset != top && !listState.isScrollInProgress) {
                    listState.scrollToItem(index = index, scrollOffset = -top)
                }
            }
    }

    // Only a drag unlocks follow-along (never the programmatic scrolling), and only when a verse is followed.
    val latestOnUserScrolled by rememberUpdatedState(onUserScrolled)
    val hasActiveRow by rememberUpdatedState(activeRow != null)
    LaunchedEffect(listState) {
        listState.interactionSource.interactions.collect { interaction ->
            if (interaction is DragInteraction.Start && hasActiveRow) latestOnUserScrolled()
        }
    }

    val headerTapInteraction = remember { MutableInteractionSource() }
    val openRow: (PlayerQuranRow, Pair<VerseKey, Int>?) -> Unit = { row, word ->
        when {
            row.label == null && word == null -> Unit
            onOpenVerseRow != null -> onOpenVerseRow(row.selection(textRewayah, word))
            word != null && onWordTap != null -> onWordTap(word.first, word.second)
            row.label != null -> onOpenVerseActions?.invoke(row.verseKey)
        }
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize().testTag("player_quran_list"),
            contentPadding = contentPadding,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            item(key = "surah-header") {
                Column(modifier = Modifier.fillMaxWidth()) {
                    SurahHeaderBlock(
                        surah = surah,
                        banner = surahBanner,
                        onTap = onVerseTap,
                        interaction = headerTapInteraction,
                    )
                    if (headerItems == 1 && trackingUnavailable && followAlongEnabled) TrackingUnavailableNote()
                }
            }

            if (headerItems == 2) {
                item(key = "basmala") {
                    val basmalaShape = RoundedCornerShape(8.dp)
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(basmalaShape)
                                .background(
                                    color = if (isBasmalaLit) colors.text(0.12f) else Color.Transparent,
                                    shape = basmalaShape,
                                )
                                .clickable(
                                    interactionSource = headerTapInteraction,
                                    indication = null,
                                    onClick = onVerseTap,
                                )
                                .semantics { selected = isBasmalaLit }
                                .testTag("player_basmala")
                                .padding(horizontal = 8.dp, vertical = 10.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            MushafBasmalaText(
                                text = basmala.orEmpty(),
                                fontFamily = arabicFont,
                                fontSizeSp = 26f,
                                textColor = colors.text,
                                textWeight = textWeight,
                                allahNameColor = allahNameColor,
                            )
                        }
                        if (trackingUnavailable && followAlongEnabled) TrackingUnavailableNote()
                    }
                }
            }

            if (rows.isEmpty()) {
                item(key = "pending") {
                    PendingRows(
                        rewayah = rewayah,
                        hasFailed = currentRows != null,
                        onRetry = { loadAttempt += 1 },
                    )
                }
            }

            items(items = rows, key = { row -> "verse-$surahId-${row.key}" }) { row ->
                val translations by rememberPlayerTranslations(
                    repository = repository,
                    verseKeys = row.translationKeys,
                    editionIds = activeEditionIds,
                    fallbackEditionId = prefs.translationEditionId,
                    enabled = aids.showTranslation,
                )
                // It spells the Hafs reading, so it is never shown under another rewayah's text.
                val showTransliteration = aids.showTransliteration && textRewayah == RewayahId.HAFS
                val transliteration by produceState("", repository, row.verseKey, showTransliteration) {
                    value = if (showTransliteration) {
                        safeLoad { repository.getVerseTransliteration(row.verseKey) }.orEmpty()
                    } else {
                        ""
                    }
                }
                val wordGrids by rememberPlayerWordGrids(
                    repository = repository,
                    row = row,
                    rewayah = textRewayah,
                    language = prefs.language,
                    darkMode = colors.isDark,
                    tajweedEnabled = prefs.tajweedEnabled,
                    enabled = settings.showWbw,
                )
                val isVerse = row.label != null
                val highlight = row.hafsKeys.firstNotNullOfOrNull(annotations.highlightedVerseColors::get)
                PlayerVerseRow(
                    row = row,
                    translations = translations,
                    transliteration = transliteration,
                    wordGrids = wordGrids,
                    readingAids = aids,
                    rewayah = textRewayah,
                    active = row.key in litRowKeys,
                    selection = selection?.takeIf { it.rowKey == row.key },
                    isBookmarked = isVerse && row.hafsKeys.any(annotations.bookmarkedVerseKeys::contains),
                    hasNote = isVerse && row.hafsKeys.any(notedVerseKeys::contains),
                    highlightTint = highlight?.takeIf { isVerse }?.let(MushafVisualTokens::resolveHighlightTint),
                    numbering = prefs.language.numberingSystem,
                    arabicFont = arabicFont,
                    wordGridFont = wordGridFont,
                    arabicTextWeight = textWeight,
                    tajweedEnabled = prefs.tajweedEnabled,
                    allahNameColor = allahNameColor,
                    rewayahMarks = rewayahMarks,
                    arabicFontScale = prefs.arabicFontScale,
                    translationFontScale = prefs.translationFontScale,
                    onTap = onVerseTap,
                    onWordLongPress = { verseKey, position -> openRow(row, verseKey to position) },
                    onOpenVerseActions = { openRow(row, null) },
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
                    .testTag("player_recenter")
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

/** Follow-along is on but this surah's verses cannot be followed (`selectVerseTrackingUnavailable`). */
@Composable
private fun TrackingUnavailableNote() {
    Text(
        text = LocalBayaanStrings.current.get(
            "reader:playback.trackingUnavailable",
            fallback = "Verse tracking unavailable",
        ),
        style = Bayaan.type.style(11f, FontWeight.Medium),
        color = Bayaan.colors.textSecondary,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
    )
}

/** In place of the verses while they load, or when they could not be read (`VerseUnitsPendingView`). */
@Composable
private fun PendingRows(rewayah: RewayahId?, hasFailed: Boolean, onRetry: () -> Unit) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val name = rewayah?.let { strings.get("content:rewayah.short.${it.canonicalSlug}", fallback = it.shortLabel) }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (!hasFailed || name == null) {
            val label = if (name == null) {
                strings.get("common:status.loading", fallback = "Loading")
            } else {
                strings.format("reader:verseUnits.loading", mapOf("rewayah" to name), "Loading the $name verses")
            }
            CircularProgressIndicator(
                color = colors.textSecondary,
                strokeWidth = 2.dp,
                modifier = Modifier.size(24.dp).semantics { contentDescription = label },
            )
        } else {
            val retryLabel = strings.format(
                "reader:verseUnits.retryLabel",
                mapOf("rewayah" to name),
                "Try loading the $name verses again",
            )
            Text(
                text = strings.format(
                    "reader:verseUnits.loadFailed",
                    mapOf("rewayah" to name),
                    "Couldn't load the $name verses.",
                ),
                style = type.style(13f, FontWeight.Medium),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
            )
            Text(
                text = strings.get("common:actions.tryAgain", fallback = "Try again"),
                style = type.style(13f, FontWeight.SemiBold),
                color = colors.text,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(colors.text(0.08f))
                    .clickable(role = Role.Button, onClick = onRetry)
                    .semantics { contentDescription = retryLabel }
                    .testTag("player_verses_retry")
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            )
        }
    }
}

@Composable
private fun rememberPlayerTranslations(
    repository: BayaanRepository,
    verseKeys: List<VerseKey>,
    editionIds: PlayerTranslationEditionIds,
    fallbackEditionId: String,
    enabled: Boolean,
): State<List<PlayerTranslationItem>> = produceState(
    initialValue = emptyList(),
    repository,
    verseKeys,
    editionIds,
    fallbackEditionId,
    enabled,
) {
    if (!enabled) {
        value = emptyList()
        return@produceState
    }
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
    transliteration: String,
    wordGrids: List<PlayerWordGrid>,
    readingAids: PlayerReadingAids,
    rewayah: RewayahId,
    active: Boolean,
    selection: PlayerVerseSelection?,
    isBookmarked: Boolean,
    hasNote: Boolean,
    highlightTint: Color?,
    numbering: NumberingSystem,
    arabicFont: FontFamily,
    wordGridFont: FontFamily,
    arabicTextWeight: MushafTextWeight,
    tajweedEnabled: Boolean,
    allahNameColor: Color?,
    rewayahMarks: PlayerRewayahMarks?,
    arabicFontScale: Float,
    translationFontScale: Float,
    onTap: () -> Unit,
    onWordLongPress: (VerseKey, Int) -> Unit,
    onOpenVerseActions: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val activeAccent = colors.playerActiveAccent()
    val latestOnTap by rememberUpdatedState(onTap)
    val latestOnOpenVerseActions by rememberUpdatedState(onOpenVerseActions)

    val rowShape = RoundedCornerShape(8.dp)
    val rowBackground = when {
        selection != null -> colors.text(0.06f)
        active -> colors.text(0.12f)
        else -> highlightTint ?: Color.Transparent
    }

    var activeFootnote by remember(row.key) { mutableStateOf<Pair<String, String>?>(null) }

    // The ranges of the size steppers in the settings, whole.
    val arabicSizeSp = 25f * arabicFontScale.coerceIn(0.75f, 1.80f)
    val translationSizeSp = 18f * translationFontScale.coerceIn(0.55f, 2.60f)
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
                    onClick = onTap,
                    onLongClick = onOpenVerseActions,
                )
                .semantics { selected = active }
                .testTag("player_verse_${row.key}")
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
                        if (hasNote) {
                            Icon(
                                imageVector = BayaanMushafIcons.FileText,
                                contentDescription = strings.get("collection:collectionScreen.notes", fallback = "Notes"),
                                tint = colors.text(0.70f),
                                modifier = Modifier.size(12.dp),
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

            if (wordGrids.isNotEmpty()) {
                wordGrids.forEach { grid ->
                    PlayerWordGridView(
                        grid = grid,
                        rewayah = rewayah,
                        readingAids = readingAids,
                        selectedWordPosition = selection?.wordPosition
                            ?.takeIf { selection.wordVerseKey == grid.verseKey },
                        fontFamily = wordGridFont,
                        fontSizeSp = arabicSizeSp,
                        textWeight = arabicTextWeight,
                        tajweedEnabled = tajweedEnabled,
                        allahNameColor = allahNameColor,
                        onTap = onTap,
                        onWordLongPress = onWordLongPress,
                    )
                }
            } else {
                MushafVerseText(
                    words = row.words,
                    fontFamily = arabicFont,
                    fontSizeSp = arabicSizeSp,
                    textColor = colors.text,
                    textWeight = arabicTextWeight,
                    tajweedEnabled = tajweedEnabled && rewayah == RewayahId.HAFS,
                    allahNameColor = allahNameColor,
                    onWordTap = { _, _ -> onTap() },
                    onTap = onTap,
                    onLongPress = onOpenVerseActions,
                    textAlign = if (row.label != null) TextAlign.Start else TextAlign.Center,
                    markedWordIds = rewayahMarks?.wordIds.orEmpty(),
                    markedWordColor = rewayahMarks?.wordColor ?: BayaanSemantic.RewayahDiffBackground,
                    silahSpans = rewayahMarks?.silahSpans.orEmpty(),
                    silahColor = rewayahMarks?.silahColor,
                )
            }

            if (transliteration.isNotBlank()) {
                val sizeSp = 18f * readingAids.transliterationFontScale.coerceIn(0.55f, 2.60f)
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Text(
                        text = transliteration,
                        style = type.style(sizeSp, lineHeight = sizeSp * 1.45f),
                        color = colors.text,
                        textAlign = TextAlign.Start,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }

            // Upright Manrope-Regular 18sp Translations at full 100% textColor + Upright Attribution
            translations.forEach { translation ->
                val annotated = remember(translation.rawText, translation.plainText, translation.footnotes, activeAccent, translationSizeSp) {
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
                                            val fnKey = layout?.let { footnoteKeyAt(it, annotated, tapOffset) }
                                            if (fnKey == null) {
                                                latestOnTap()
                                                return@detectTapGestures
                                            }
                                            val body = translation.footnotes[fnKey]?.takeIf { it.isNotBlank() }
                                                ?: strings.get(
                                                    "player:verse.footnoteContentUnavailable",
                                                    fallback = "Footnote content not available",
                                                )
                                            val pressed = fnKey to body
                                            activeFootnote = pressed.takeIf { it != activeFootnote }
                                        },
                                        onLongPress = {
                                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                            latestOnOpenVerseActions()
                                        },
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

            if (readingAids.showTranslation) {
                row.dividedParts.forEach { part ->
                    RewayahVerseText.dividedVerseNote(part, rewayah.shortLabel)?.let { note ->
                        Text(text = note, style = type.style(12f), color = colors.text(0.60f))
                    }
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
