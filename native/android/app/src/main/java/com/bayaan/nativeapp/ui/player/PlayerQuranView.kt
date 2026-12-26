package com.bayaan.nativeapp.ui.player

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.MushafBasmalaText
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.MushafVisualTokens
import com.bayaan.nativeapp.ui.mushaf.shownIn
import com.bayaan.nativeapp.ui.study.rememberAllahNameColor
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.studyArabicScript
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.first

/**
 * Immutable annotation bundle passed to [PlayerQuranView] so Compose compiler reports zero
 * unstable collection parameters (`Set`/`Map`) on the hot follow-along player surface.
 */
@Immutable
data class PlayerVerseAnnotations(
    val bookmarkedVerseKeys: Set<VerseKey> = emptySet(),
    val highlightedVerseColors: Map<VerseKey, String> = emptyMap(),
)

/** The rows read for one surah and rewayah; none when they could not be read. */
@Immutable
private data class PlayerSurahRows(
    val surahId: Int,
    val rewayah: RewayahId,
    val rows: List<PlayerQuranRow>,
)

internal suspend fun <T> safeLoad(block: suspend () -> T): T? = try {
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
    unitMarksSource: MushafUnitMarksSource = rememberEngineUnitMarksSource(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val surah: SurahMeta = RustQuranMetadata.surahById(surahId) ?: return
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val settings by repository.observeAppSettings().collectAsStateWithLifecycle()
    val notes by repository.observeNotes().collectAsStateWithLifecycle(initialValue = emptyList())
    val savedAids = rememberPlayerReadingAids(repository, prefs.language)
    val aids = readingAids ?: savedAids ?: PlayerReadingAids(showTranslation = false)
    val textWeight = MushafTextWeight.fromId(settings.arabicTextWeight)
    val allahNameColor = rememberAllahNameColor(colors.isDark)
    val textRewayah = rewayah ?: RewayahId.HAFS
    val notedVerseKeys = remember(notes, textRewayah) {
        notes.shownIn(textRewayah) { it.anchor }.mapTo(HashSet()) { it.verseKey }
    }
    val unitMarks = rememberPlayerUnitMarks(repository, unitMarksSource, textRewayah, surahId)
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
    var scrollsStopped by remember(listState) { mutableIntStateOf(0) }
    LaunchedEffect(activeRow, isFollowing, listState, rows.size, scrollsStopped) {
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

    // Only a finger that moves the list unlocks follow-along, and only when a verse is followed. A tap while the
    // list scrolls to the next verse stops it and never reaches the verse: it counts as the tap it is.
    val latestOnUserScrolled by rememberUpdatedState(onUserScrolled)
    val latestOnVerseTap by rememberUpdatedState(onVerseTap)
    val hasActiveRow by rememberUpdatedState(activeRow != null)
    val latestIsFollowing by rememberUpdatedState(isFollowing)
    val fingerWatch = remember(listState) {
        object : NestedScrollConnection {
            var hasMoved = false

            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source == NestedScrollSource.UserInput && available.y != 0f && !hasMoved) {
                    hasMoved = true
                    if (hasActiveRow) latestOnUserScrolled()
                }
                return Offset.Zero
            }
        }
    }
    LaunchedEffect(listState) {
        listState.interactionSource.interactions.collect { interaction ->
            if (interaction !is DragInteraction.Stop && interaction !is DragInteraction.Cancel) return@collect
            if (!fingerWatch.hasMoved && hasActiveRow && latestIsFollowing) {
                scrollsStopped++
                latestOnVerseTap()
            }
            fingerWatch.hasMoved = false
        }
    }
    // A mouse wheel moves the list as well, but it never lets go of it.
    LaunchedEffect(fingerWatch, isFollowing, hasActiveRow) {
        if (isFollowing) fingerWatch.hasMoved = false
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
            modifier = Modifier.fillMaxSize().nestedScroll(fingerWatch).testTag("player_quran_list"),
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
                        safeLoad { repository.getVerseTransliterationMarkup(row.verseKey) }.orEmpty()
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
                val highlight = if (unitMarks != null) {
                    unitMarks.highlightByUnitKey[row.label]?.colorHex
                } else {
                    row.hafsKeys.firstNotNullOfOrNull(annotations.highlightedVerseColors::get)
                }
                val isBookmarked = unitMarks?.bookmarkedUnitKeys?.contains(row.label)
                    ?: row.hafsKeys.any(annotations.bookmarkedVerseKeys::contains)
                val hasNote = unitMarks?.notedUnitKeys?.contains(row.label) ?: row.hafsKeys.any(notedVerseKeys::contains)
                PlayerVerseRow(
                    row = row,
                    translations = translations,
                    transliteration = transliteration,
                    wordGrids = wordGrids,
                    readingAids = aids,
                    rewayah = textRewayah,
                    active = row.key in litRowKeys,
                    selection = selection?.takeIf { it.rowKey == row.key },
                    isBookmarked = isVerse && isBookmarked,
                    hasNote = isVerse && hasNote,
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
