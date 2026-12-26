package com.bayaan.nativeapp.ui.adhkar

import android.content.Context
import android.content.Intent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.MenuAnchorPoint
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.windowDp
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first

// ── 4. Horizontal Pager Dhikr Reader (`DhikrReader.tsx` & `[dhikrId].tsx`) ────

@Composable
fun DhikrReaderScreen(
    items: List<FfiDhikrEntry>,
    initialDhikrId: String?,
    superCategory: FfiAdhkarSuperCategory?,
    listId: String,
    isSavedList: Boolean,
    uiState: AdhkarUiState,
    playerState: PlayerUiState,
    store: AdhkarStore,
    assetsRootDir: File?,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    initialShowTasbeeh: Boolean = false,
    /** The clip's position, for a [playerState] that comes without it: only the progress line follows it. */
    positionMs: () -> Long = { playerState.positionMs },
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val strings = LocalBayaanStrings.current

    if (items.isEmpty()) {
        Column(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background),
        ) {
            AdhkarTopBar(title = bayaanString("home:adhkar.dhikr"), onBack = onBack)
            Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text(
                    text = bayaanString("home:adhkar.noneFound"),
                    style = Bayaan.type.body,
                    color = colors.textSecondary,
                )
            }
        }
        return
    }

    val normalizedInitialId = remember(initialDhikrId) { stripAdhkarTrackPrefix(initialDhikrId) }
    val initialIndex = remember(items, normalizedInitialId) {
        if (normalizedInitialId == null) {
            0
        } else {
            items.indexOfFirst { it.id == normalizedInitialId }.coerceAtLeast(0)
        }
    }
    val pagerState = rememberPagerState(initialPage = initialIndex, pageCount = { items.size })

    val localizedListTitle = remember(listId, superCategory, isSavedList, strings.isRtl) {
        if (isSavedList) {
            strings.get("home:adhkar.saved")
        } else if (superCategory != null) {
            if (strings.isRtl && superCategory.arabicTitle.isNotBlank()) {
                superCategory.arabicTitle
            } else {
                superCategory.title
            }
        } else {
            localizedAdhkarListTitle(
                listId = listId,
                fallbackTitle = listId,
                categories = uiState.allCategories,
                isRtl = strings.isRtl,
                savedLabel = strings.get("home:adhkar.saved"),
            )
        }
    }

    val activeSessionDhikrId = uiState.session
        ?.takeIf { it.listId == listId && it.mode == FfiAdhkarPlaybackMode.ALL }
        ?.let { it.items.getOrNull(it.index.toInt())?.dhikrId }

    var pendingProgrammaticPage by remember(listId) { mutableStateOf<Int?>(null) }
    var lastFollowedDhikrId by rememberSaveable(listId) { mutableStateOf(activeSessionDhikrId) }

    // Report strictly manual user swipes to Rust session reducer (skip initial mount & programmatic auto-scrolls)
    LaunchedEffect(pagerState, listId, items) {
        var hasObservedInitial = false
        snapshotFlow { pagerState.settledPage }
            .distinctUntilChanged()
            .collect { page ->
                if (!hasObservedInitial) {
                    hasObservedInitial = true
                    return@collect
                }
                if (pendingProgrammaticPage == page) {
                    pendingProgrammaticPage = null
                    return@collect
                }
                pendingProgrammaticPage = null
                items.getOrNull(page)?.let { current ->
                    store.onSwipedTo(
                        listId = listId,
                        dhikrId = current.id,
                        artistLabel = strings.termAdhkar,
                        localizedListTitle = localizedListTitle,
                    )
                }
            }
    }

    // Follow Play-All auto-advances in the pager ONLY when the active Play-All dhikr actually changes
    val isDragged by pagerState.interactionSource.collectIsDraggedAsState()
    LaunchedEffect(activeSessionDhikrId, items) {
        if (activeSessionDhikrId == null) {
            lastFollowedDhikrId = null
            return@LaunchedEffect
        }
        if (activeSessionDhikrId == lastFollowedDhikrId) return@LaunchedEffect
        val startPage = pagerState.settledPage
        /** Waits until nothing moves the pager; `false` when the user has chosen another page. */
        suspend fun restsWhereItStarted(): Boolean {
            snapshotFlow {
                !isDragged && !pagerState.isScrollInProgress && abs(pagerState.currentPageOffsetFraction) < 0.001f
            }.first { it }
            return pagerState.currentPage == startPage
        }
        // Never scroll under the user's swipe: once it rests, the page it rests on decides. Another
        // page is the user's choice, which the settle collector above reports.
        var follows = !(isDragged || (pagerState.isScrollInProgress && pendingProgrammaticPage == null)) ||
            restsWhereItStarted()
        lastFollowedDhikrId = activeSessionDhikrId
        val targetIdx = items.indexOfFirst { it.id == activeSessionDhikrId }
        while (follows && targetIdx >= 0 && pagerState.currentPage != targetIdx) {
            pendingProgrammaticPage = targetIdx
            try {
                pagerState.animateScrollToPage(targetIdx)
                break
            } catch (cancelled: CancellationException) {
                // This effect is over, or a finger or the snap after a swipe took the pager over.
                currentCoroutineContext().ensureActive()
                follows = restsWhereItStarted()
            }
        }
    }

    var showLayoutSheet by remember { mutableStateOf(false) }
    var copySheetDhikr by remember { mutableStateOf<FfiDhikrEntry?>(null) }
    var copyMenuAnchor by remember { mutableStateOf<MenuAnchorPoint?>(null) }

    val analyticsEvents = currentAnalyticsEvents()
    val currentDhikr = items[pagerState.currentPage.coerceIn(0, items.lastIndex)]
    val headerTitle = remember(
        currentDhikr.categoryId,
        currentDhikr.categoryName,
        isSavedList,
        strings,
        superCategory,
        uiState.allCategories,
    ) {
        if (isSavedList) {
            strings.get("home:adhkar.saved")
        } else {
            val englishShort = runCatching { store.backend.shortenCategoryTitle(currentDhikr.categoryName) }
                .getOrDefault(currentDhikr.categoryName)
            localizedAdhkarCategoryShortTitle(
                rawTitle = currentDhikr.categoryName,
                shortTitle = englishShort,
                strings = strings,
                categoryId = currentDhikr.categoryId,
                superCategory = superCategory,
                allCategories = uiState.allCategories,
            )
        }
    }
    val positionSubtitle = bayaanString(
        "home:adhkar.position",
        mapOf(
            "current" to bayaanNumber(pagerState.currentPage + 1),
            "total" to bayaanNumber(items.size),
        ),
    )
    val shareA11y = bayaanString("common:actions.share")

    CompositionLocalProvider(LocalAdhkarQuranPassagesCache provides store.quranPassagesCache) {
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("dhikr_reader_screen"),
    ) {
        AdhkarTopBar(
            title = headerTitle,
            subtitle = positionSubtitle.takeIf { items.size > 1 },
            onBack = onBack,
            centerTitle = true,
            trailing = if (!isSavedList && superCategory != null) {
                {
                    IconButton(
                        onClick = {
                            val url = store.backend.shareDhikrUrl(superCategory.id, currentDhikr.id)
                            val msg = strings.format(
                                "home:adhkar.shareDhikr",
                                mapOf("appName" to "Bayaan"),
                            ) + "\n$url"
                            launchAndroidShare(context, msg)
                        },
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Share,
                            contentDescription = shareA11y,
                            tint = colors.text,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            } else {
                null
            },
        )

        HorizontalPager(
            state = pagerState,
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
        ) { page ->
            val dhikr = items[page]
            val countKey = remember(dhikr.id, superCategory?.id) {
                store.countKeyFor(dhikr.id, superCategory?.id)
            }
            val currentCount = uiState.countsByKey[countKey] ?: 0
            val isSaved = dhikr.id in uiState.favoriteIds

            DhikrReaderPage(
                dhikr = dhikr,
                listId = listId,
                superCategory = superCategory,
                layoutSettings = uiState.layoutSettings,
                session = uiState.session,
                playerState = playerState,
                positionMs = positionMs,
                repeatSingle = uiState.isRepeatActive(listId, dhikr.id),
                count = currentCount,
                isSaved = isSaved,
                backend = store.backend,
                assetsRootDir = assetsRootDir,
                initialShowTasbeeh = initialShowTasbeeh,
                onIncrementTasbeeh = {
                    val target = dhikr.repeatCount.toInt().coerceAtLeast(1)
                    store.incrementTasbeeh(
                        dhikrId = dhikr.id,
                        superCategoryId = superCategory?.id,
                        targetCount = target,
                    ).also { if (it == target) analyticsEvents?.tasbeehCompleted(dhikr.id, target) }
                },
                onResetTasbeeh = {
                    store.resetTasbeeh(dhikrId = dhikr.id, superCategoryId = superCategory?.id)
                },
                onPlayPause = {
                    store.pressCard(
                        listId = listId,
                        dhikrId = dhikr.id,
                        isSaved = isSavedList,
                        artistLabel = strings.termAdhkar,
                        localizedListTitle = localizedListTitle,
                        fallbackDhikr = dhikr,
                    )
                },
                onToggleRepeat = { store.toggleRepeat(listId, dhikr.id) },
                onSeekMs = { store.seekToMs(it) },
                onCopy = { anchor ->
                    copyMenuAnchor = anchor
                    copySheetDhikr = dhikr
                },
                onToggleBookmark = {
                    store.toggleFavorite(dhikr.id)
                    AdhkarHaptics.lightTap(context, haptic)
                },
                onShareText = {
                    val text = buildDhikrShareText(
                        dhikr = dhikr,
                        backend = store.backend,
                        settings = uiState.layoutSettings,
                    )
                    launchAndroidShare(context, text)
                },
                onOpenLayout = { showLayoutSheet = true },
            )
        }
    }
    }

    if (showLayoutSheet) {
        AdhkarLayoutSheet(
            settings = uiState.layoutSettings,
            assetsRootDir = assetsRootDir,
            onSettingsChange = { transform -> store.updateLayoutSettings(transform) },
            onDismiss = { showLayoutSheet = false },
        )
    }

    copySheetDhikr?.let { target ->
        AdhkarCopyOptionsSheet(
            dhikr = target,
            backend = store.backend,
            onDismiss = { copySheetDhikr = null },
            menuAnchor = copyMenuAnchor,
        )
    }
}

@Composable
fun DhikrReaderPage(
    dhikr: FfiDhikrEntry,
    listId: String,
    superCategory: FfiAdhkarSuperCategory?,
    layoutSettings: AdhkarLayoutSettings,
    session: FfiAdhkarPlaybackSession?,
    playerState: PlayerUiState,
    repeatSingle: Boolean,
    count: Int,
    isSaved: Boolean,
    backend: AdhkarBackend,
    assetsRootDir: File?,
    onIncrementTasbeeh: () -> Int,
    onResetTasbeeh: () -> Unit,
    onPlayPause: () -> Unit,
    onToggleRepeat: () -> Unit,
    onSeekMs: (Long) -> Unit,
    onCopy: (MenuAnchorPoint?) -> Unit,
    onToggleBookmark: () -> Unit,
    onShareText: () -> Unit,
    onOpenLayout: () -> Unit,
    modifier: Modifier = Modifier,
    initialShowTasbeeh: Boolean = false,
    /** The clip's position, for a [playerState] that comes without it: only the progress line follows it. */
    positionMs: () -> Long = { playerState.positionMs },
) {
    val colors = Bayaan.colors
    val repeatCount = dhikr.repeatCount.toInt().coerceAtLeast(1)
    var showTasbeeh by rememberSaveable(dhikr.id, initialShowTasbeeh) {
        mutableStateOf(initialShowTasbeeh)
    }
    var showInstruction by rememberSaveable(dhikr.id) { mutableStateOf(false) }

    val instructionText = dhikr.reference.trim().takeIf { it.isNotEmpty() }
    val showInfoLabel = bayaanString("player:adhkar.showInfo")
    val hideInfoLabel = bayaanString("player:adhkar.hideInfo")
    val showInfoA11y = bayaanString("player:adhkar.a11y.showInstruction")
    val hideInfoA11y = bayaanString("player:adhkar.a11y.hideInstruction")

    Box(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState()),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = windowDp(720f))
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // 1. Repeat Count pill badge (shown when repeatCount > 1; tap toggles concentric TasbeehCounter)
            if (repeatCount > 1) {
                val reciteLabel = bayaanPlural(
                    key = "player:adhkar.reciteTimes",
                    count = repeatCount.toLong(),
                    params = mapOf("count" to bayaanNumber(repeatCount)),
                )
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = colors.textSecondary(0.10f),
                    border = BorderStroke(1.dp, colors.border.copy(alpha = 0.15f)),
                    modifier = Modifier
                        .padding(bottom = 16.dp)
                        .testTag("dhikr_reader_repeat_badge"),
                ) {
                    Text(
                        text = reciteLabel,
                        style = Bayaan.type.style(size = 14f, weight = FontWeight.SemiBold),
                        color = colors.textSecondary,
                        modifier = Modifier
                            .clickable { showTasbeeh = !showTasbeeh }
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                }

                AnimatedVisibility(
                    visible = showTasbeeh,
                    enter = fadeIn() + expandVertically(),
                    exit = fadeOut() + shrinkVertically(),
                ) {
                    TasbeehCounter(
                        count = count,
                        targetCount = repeatCount,
                        onIncrement = onIncrementTasbeeh,
                        onReset = onResetTasbeeh,
                        modifier = Modifier.padding(bottom = 12.dp),
                    )
                }
            } else if (showTasbeeh) {
                TasbeehCounter(
                    count = count,
                    targetCount = repeatCount,
                    onIncrement = onIncrementTasbeeh,
                    onReset = onResetTasbeeh,
                    modifier = Modifier.padding(bottom = 12.dp),
                )
            }

            // 2. Arabic Text (ScheherazadeNew + Hafs Digital Khatt Quran spans, physically right-aligned)
            if (dhikr.arabic.isNotBlank()) {
                AdhkarArabicText(
                    dhikrId = dhikr.id,
                    arabic = dhikr.arabic,
                    fontSizeSp = layoutSettings.arabicFontSizeSp,
                    backend = backend,
                    assetsRootDir = assetsRootDir,
                    textAlign = TextAlign.Right,
                    lineHeightMultiplier = 1.8f,
                    labelsPassages = true,
                    modifier = Modifier
                        .padding(horizontal = 8.dp)
                        .padding(bottom = 16.dp),
                )
            }

            // 3. Inline Audio Controls + Action Row
            AdhkarAudioControls(
                dhikr = dhikr,
                listId = listId,
                session = session,
                playerState = playerState,
                positionMs = positionMs,
                repeatSingle = repeatSingle,
                isBookmarked = isSaved,
                onPlayPause = onPlayPause,
                onToggleRepeat = onToggleRepeat,
                onSeekMs = onSeekMs,
                onCopy = onCopy,
                onToggleBookmark = onToggleBookmark,
                onShare = onShareText,
                onOpenLayout = onOpenLayout,
                modifier = Modifier.padding(top = 4.dp, bottom = 8.dp),
            )

            // 4. Translation
            if (layoutSettings.showTranslation && dhikr.translation.isNotBlank()) {
                HorizontalDivider(
                    color = colors.border.copy(alpha = 0.30f),
                    modifier = Modifier.padding(vertical = 20.dp),
                )
                AdhkarLatinText(
                    text = dhikr.translation,
                    variant = AdhkarLatinVariant.TRANSLATION,
                    fontSizeSp = layoutSettings.translationFontSizeSp,
                    color = colors.textSecondary,
                    backend = backend,
                    modifier = Modifier.padding(bottom = 8.dp),
                )
            }

            // 5. Transliteration
            if (layoutSettings.showTransliteration && dhikr.transliteration.isNotBlank()) {
                HorizontalDivider(
                    color = colors.border.copy(alpha = 0.30f),
                    modifier = Modifier.padding(vertical = 20.dp),
                )
                AdhkarLatinText(
                    text = dhikr.transliteration,
                    variant = AdhkarLatinVariant.TRANSLITERATION,
                    fontSizeSp = layoutSettings.transliterationFontSizeSp,
                    color = colors.textSecondary(0.70f),
                    backend = backend,
                    modifier = Modifier.padding(bottom = 8.dp),
                )
            }

            // 6. Collapsible Instruction / Reference Accordion
            if (instructionText != null) {
                Spacer(modifier = Modifier.height(16.dp))
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("dhikr_instruction_toggle"),
                    shape = RoundedCornerShape(12.dp),
                    color = colors.textSecondary(0.08f),
                    border = BorderStroke(1.dp, colors.border.copy(alpha = 0.15f)),
                ) {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .semantics {
                                    role = Role.Button
                                    contentDescription = if (showInstruction) hideInfoA11y else showInfoA11y
                                }
                                .clickable { showInstruction = !showInstruction }
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Icon(
                                    imageVector = Icons.Outlined.Info,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(16.dp),
                                )
                                Text(
                                    text = if (showInstruction) hideInfoLabel else showInfoLabel,
                                    style = Bayaan.type.style(size = 14f, weight = FontWeight.Medium),
                                    color = colors.textSecondary,
                                )
                            }
                            Icon(
                                imageVector = if (showInstruction) {
                                    Icons.Rounded.ExpandLess
                                } else {
                                    Icons.Rounded.ExpandMore
                                },
                                contentDescription = null,
                                tint = colors.textSecondary,
                                modifier = Modifier.size(18.dp),
                            )
                        }

                        AnimatedVisibility(
                            visible = showInstruction,
                            enter = fadeIn() + expandVertically(),
                            exit = fadeOut() + shrinkVertically(),
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp)
                                    .padding(bottom = 14.dp),
                            ) {
                                HorizontalDivider(
                                    color = colors.border.copy(alpha = 0.15f),
                                    modifier = Modifier.padding(bottom = 10.dp),
                                )
                                Text(
                                    text = instructionText,
                                    style = Bayaan.type.style(size = 13f, weight = FontWeight.Normal, lineHeight = 20f)
                                        .withContentDirection(TextAlign.Start, LocalLayoutDirection.current),
                                    color = colors.textSecondary,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                        }
                    }
                }
            }

            Spacer(modifier = Modifier.height(40.dp + LocalFloatingChromeBottomPadding.current))
        }
    }
}

internal fun buildDhikrShareText(
    dhikr: FfiDhikrEntry,
    backend: AdhkarBackend,
    settings: AdhkarLayoutSettings,
): String {
    val parts = mutableListOf<String>()
    if (dhikr.arabic.isNotBlank()) {
        parts += runCatching { backend.copyText(dhikr.arabic) }.getOrDefault(dhikr.arabic)
    }
    if (settings.showTranslation && dhikr.translation.isNotBlank()) {
        parts += runCatching { backend.translationCopyText(dhikr.translation) }
            .getOrDefault(dhikr.translation)
    }
    if (settings.showTransliteration && dhikr.transliteration.isNotBlank()) {
        parts += runCatching { backend.copyText(dhikr.transliteration) }
            .getOrDefault(dhikr.transliteration)
    }
    if (dhikr.reference.isNotBlank()) {
        parts += dhikr.reference.trim()
    }
    return parts.joinToString("\n\n")
}

internal fun launchAndroidShare(context: Context, text: String) {
    if (text.isBlank()) return
    val sendIntent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_TEXT, text)
    }
    val chooser = Intent.createChooser(sendIntent, null).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    runCatching { context.startActivity(chooser) }
}
