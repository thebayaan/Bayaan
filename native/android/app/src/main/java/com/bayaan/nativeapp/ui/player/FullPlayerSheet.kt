package com.bayaan.nativeapp.ui.player

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.AndroidOptionsSurfacePolicy
import com.bayaan.nativeapp.ui.components.BayaanGroupedCard
import com.bayaan.nativeapp.ui.components.BayaanGroupedRow
import com.bayaan.nativeapp.ui.components.BayaanHairlineDivider
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.DividerInsetPastIcon
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.MenuTriggerKind
import com.bayaan.nativeapp.ui.components.OptionsSurfaceKind
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.player.sheets.PlayerModalSheet
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerOptions
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerSheet
import com.bayaan.nativeapp.ui.player.sheets.SpeedPickerSheet
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@Immutable
private data class PlayerVerseSheetTarget(
    val verseKey: VerseKey,
    val initialScreen: VerseSheetScreen,
    val initialWordPosition: Int?,
)

private const val PLAYER_OPT_OPEN_MUSHAF = "open_mushaf"
private const val PLAYER_OPT_REPEAT = "repeat_studio"
private const val PLAYER_OPT_SLEEP_TIMER = "sleep_timer"
private const val PLAYER_OPT_AMBIENT = "ambient"
private const val PLAYER_OPT_CLEAR_UPCOMING = "clear_upcoming"
private const val PLAYER_OPT_CLOSE_PLAYER = "close_player"

/**
 * Full-screen Bayaan 4.0 Android Audio Player matching `develop-ref/components/player/v2/PlayerContent/`
 * & `VISUAL_SPEC_M8_M9_ANDROID.json`:
 *
 * - Edge-to-edge [PlayerQuranView] (Follow-Along with whole-verse `alpha(0.12)` highlight, tap verse
 *   -> seek, tap Arabic word -> Word Study, upright Manrope translation & attribution) or
 *   [PlayerQueueList] when Queue is toggled.
 * - Top Material 3 overlay Header card (`38.dp` `PlayerOverlayRadius` corners, `colors.card`,
 *   `0.dp` shadow, `1.dp` `text @ 10%` border, Surah QCF calligraphy — matching `develop-ref`
 *   `PlayerContent/index.tsx:337-347`, NO fake iOS Liquid Glass blur).
 * - Bottom Material 3 overlay Controls card (`38.dp` `PlayerOverlayRadius` corners, `colors.card`,
 *   `0.dp` shadow, `1.dp` `text @ 10%` border — matching `develop-ref` `PlayerContent/index.tsx:359-370`):
 *   [PlayerTrackInfo], forced-LTR [PlayerScrubber] + [PlayerTransportControls], and evenly spaced
 *   7-button [PlayerControlButtonsRow] with inline Material 3 [PlaybackSpeedMenu] & [SleepTimerMenu].
 * - Hosts [PlaybackFailureNotice], [AmbientMixerSheet], [RepeatStudioSheet] (100% delegated to Rust
 *   `RepeatStudioController`), [SpeedPickerSheet], [SleepTimerSheet], [PlayerOptionsSheet], and
 *   [VerseActionsSheet] (Word Study / Verse Actions).
 */
@Composable
fun FullPlayerSheet(
    state: PlayerUiState,
    actions: PlayerActions,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    startWithQueue: Boolean = false,
    onMushafLayoutPress: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val repository = LocalBayaanRepository.current
    val prefs: UserPreferences = if (repository != null) {
        repository.observePreferences().collectAsStateWithLifecycle().value
    } else {
        UserPreferences(language = strings.language)
    }
    val language: LanguageCode = if (repository != null) prefs.language else strings.language
    val numbering = language.numberingSystem

    val bookmarks = if (repository != null) {
        repository.observeBookmarks().collectAsStateWithLifecycle(initialValue = emptyList()).value
    } else {
        emptyList()
    }
    val highlights = if (repository != null) {
        repository.observeHighlights().collectAsStateWithLifecycle(initialValue = emptyList()).value
    } else {
        emptyList()
    }
    val bookmarkedVerseKeys = remember(bookmarks) { bookmarks.mapTo(HashSet()) { it.verseKey } }
    val highlightedByVerse = remember(highlights) { highlights.associateBy { it.verseKey } }
    val highlightedVerseColors = remember(highlights) { highlights.associate { it.verseKey to it.colorHex } }
    val verseAnnotations = remember(bookmarkedVerseKeys, highlightedVerseColors) {
        PlayerVerseAnnotations(
            bookmarkedVerseKeys = bookmarkedVerseKeys,
            highlightedVerseColors = highlightedVerseColors,
        )
    }

    val coroutineScope = rememberCoroutineScope()
    var overlay by remember(startWithQueue) { mutableStateOf(PlayerOverlayState(showQueue = startWithQueue)) }
    var isLoved by remember(state.currentTrack?.id) { mutableStateOf(false) }
    var verseSheetTarget by remember { mutableStateOf<PlayerVerseSheetTarget?>(null) }
    var repeatSeedAyah by remember(state.currentTrack?.surah) { mutableStateOf<Int?>(null) }

    val track = state.currentTrack
    val surahId = track?.surah
    val surahMeta = remember(surahId) { surahId?.let { id -> RustQuranMetadata.surahById(id) } }
    val followAlongAvailable = PlayerFormat.canFollowAlong(state) && repository != null
    val ambientActive = state.ambient.isEnabled && state.ambient.sound != null
    val repeatStudioActive = state.repeatStudio.isActive ||
        (state.activeChannel == FfiAudioChannel.MUSHAF &&
            state.mushafState?.active == true &&
            (state.mushafState.verseRepeatCount.toInt() != 1 ||
                state.mushafState.rangeRepeatCount.toInt() != 1 ||
                state.mushafState.rangeStartAyah != null))
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val useTabletOptionsDropdown = AndroidOptionsSurfacePolicy.resolveOptionsSurface(
        isTablet = isTablet,
        trigger = MenuTriggerKind.TAP,
    ) == OptionsSurfaceKind.DROPDOWN_MENU
    val context = LocalContext.current
    val view = LocalView.current
    val isDarkTheme = colors.isDark

    val hasUpcoming = QueueLogic.upcomingCount(state.queue.size, state.queueIndex) > 0
    val sleepBadge = PlayerFormat.sleepBadge(
        remainingMs = state.sleepTimer.remainingMs,
        stopAtEndOfSurah = state.sleepTimer.stopAtEndOfSurah,
        isActive = state.sleepTimer.isActive,
        numbering = strings.language.numberingSystem,
    )
    val playerOptionEntries: List<BayaanMenuEntry> = remember(
        surahId,
        repeatStudioActive,
        state.sleepTimer.isActive,
        sleepBadge,
        ambientActive,
        hasUpcoming,
        strings,
    ) {
        val sleepTitleBase = strings.get("sheets:sleepTimer.title", fallback = "Sleep Timer")
        val sleepTitle = if (sleepBadge != null) "$sleepTitleBase · $sleepBadge" else sleepTitleBase
        val primaryItems = buildList {
            if (surahId != null) {
                add(
                    BayaanMenuItem(
                        id = PLAYER_OPT_OPEN_MUSHAF,
                        title = strings.get("sheets:whichAyah.openMushaf", fallback = "Open in mushaf"),
                    ),
                )
                add(
                    BayaanMenuItem(
                        id = PLAYER_OPT_REPEAT,
                        title = strings.get("sheets:repeat.title", fallback = "Repeat Settings"),
                        checked = repeatStudioActive,
                    ),
                )
            }
            add(
                BayaanMenuItem(
                    id = PLAYER_OPT_SLEEP_TIMER,
                    title = sleepTitle,
                    checked = state.sleepTimer.isActive,
                ),
            )
            add(
                BayaanMenuItem(
                    id = PLAYER_OPT_AMBIENT,
                    title = strings.get("sheets:ambient.title", fallback = "Ambient Sounds"),
                    checked = ambientActive,
                ),
            )
            if (hasUpcoming) {
                add(
                    BayaanMenuItem(
                        id = PLAYER_OPT_CLEAR_UPCOMING,
                        title = strings.get("player:queue.clearUpNext", fallback = "Clear Up Next"),
                    ),
                )
            }
        }
        listOf(
            BayaanMenuGroup(
                id = "player_options_primary",
                items = primaryItems,
            ),
            BayaanMenuGroup(
                id = "player_options_destructive",
                items = listOf(
                    BayaanMenuItem(
                        id = PLAYER_OPT_CLOSE_PLAYER,
                        title = strings.get("player:a11y.closePlayer", fallback = "Close player"),
                        destructive = true,
                    ),
                ),
            ),
        )
    }

    val handleSelectPlayerOption: (String) -> Unit = { optionId ->
        when (optionId) {
            PLAYER_OPT_OPEN_MUSHAF -> {
                overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
                if (surahId != null) actions.onJumpToMushaf(surahId, state.activeVerseKey?.ayah ?: 1)
            }
            PLAYER_OPT_REPEAT -> {
                repeatSeedAyah = null
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
            }
            PLAYER_OPT_SLEEP_TIMER -> {
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SLEEP_TIMER))
            }
            PLAYER_OPT_AMBIENT -> {
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.AMBIENT))
            }
            PLAYER_OPT_CLEAR_UPCOMING -> {
                actions.clearUpcoming(state)
                overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
            }
            PLAYER_OPT_CLOSE_PLAYER -> {
                overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
                actions.onDismiss()
                onDismiss()
            }
        }
    }

    // Hydrate favorite/loved state from Rust UserDb (`R1-MINOR-2`, `R2-MINOR-1`).
    LaunchedEffect(repository, track?.id, surahId, track?.reciterId, track?.rewayahId) {
        if (repository == null || surahId == null) {
            isLoved = false
            return@LaunchedEffect
        }
        isLoved = try {
            repository.listFavoriteSurahs().any { fav ->
                PlayerFormat.matchesFavoriteSurah(
                    favSurahNumber = fav.surahNumber.toInt(),
                    favReciterId = fav.reciterId,
                    favRewayatId = fav.rewayatId,
                    surahId = surahId,
                    reciterId = track?.reciterId,
                    rewayatId = track?.rewayahId,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            false
        }
    }

    val handleToggleLove: () -> Unit = {
        val nextLoved = !isLoved
        isLoved = nextLoved
        if (repository != null && surahId != null) {
            coroutineScope.launch {
                try {
                    isLoved = repository.toggleFavoriteSurah(
                        surahNumber = surahId,
                        reciterId = track?.reciterId,
                        rewayatId = track?.rewayahId,
                        userRecitationId = null,
                        nowMs = System.currentTimeMillis(),
                    )
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (_: Throwable) {
                    // Keep optimistic toggle if UserDb is unavailable in isolated previews.
                }
            }
        }
    }

    BackHandler {
        when {
            verseSheetTarget != null -> verseSheetTarget = null
            else -> {
                val next = overlay.backTarget()
                if (next != null) overlay = next else onDismiss()
            }
        }
    }

    val density = LocalDensity.current
    val topInset = with(density) { WindowInsets.statusBars.getTop(density).toDp() }
    val bottomInset = with(density) { WindowInsets.navigationBars.getBottom(density).toDp() }
    var controlsCardHeightDp by remember { mutableStateOf(256.dp) }
    val topScrimTotalHeight =
        topInset + BayaanDimens.PlayerHeaderTopInset + BayaanDimens.PlayerHeaderMinHeight + 20.dp
    val bottomFadeHeight = 28.dp
    val bottomSolidHeight = bottomInset + BayaanDimens.PlayerControlsBottom + controlsCardHeightDp
    val bottomScrimTotalHeight = bottomSolidHeight + bottomFadeHeight
    val canvasPadding = PaddingValues(
        top = topScrimTotalHeight,
        bottom = bottomSolidHeight + 24.dp,
        start = 12.dp,
        end = 12.dp,
    )

    val controlsCardContent: @Composable () -> Unit = {
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(BayaanDimens.PlayerOverlayRadius),
            color = colors.card,
            contentColor = colors.text,
            tonalElevation = 0.dp,
            shadowElevation = 0.dp,
            border = BorderStroke(1.dp, colors.text(0.10f)),
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(
                            start = BayaanDimens.PlayerControlsPaddingHorizontal,
                            end = BayaanDimens.PlayerControlsPaddingHorizontal,
                            top = BayaanDimens.PlayerControlsPaddingTop,
                        ),
                ) {
                    PlayerTrackInfo(
                        state = state,
                        isLoved = isLoved,
                        onToggleLove = handleToggleLove,
                    )
                }

                PlayerScrubber(
                    positionMs = state.positionMs,
                    durationMs = state.durationMs,
                    onSeekTo = actions.onSeekTo,
                    numbering = numbering,
                )

                Spacer(Modifier.height(4.dp))

                PlayerTransportControls(
                    state = state,
                    actions = actions,
                    numbering = numbering,
                )

                PlayerControlButtonsRow(
                    playbackRate = state.playbackRate,
                    repeatMode = state.repeatMode,
                    sleepTimerActive = state.sleepTimer.isActive,
                    ambientActive = ambientActive,
                    followAlongAvailable = followAlongAvailable,
                    followAlongActive = overlay.followAlongLocked,
                    showQueue = overlay.showQueue,
                    numbering = numbering,
                    language = language,
                    sleepTimerState = state.sleepTimer,
                    repeatStudioActive = repeatStudioActive,
                    onMushafLayoutPress = {
                        if (onMushafLayoutPress != null) {
                            onMushafLayoutPress()
                        } else if (surahId != null) {
                            actions.onJumpToMushaf(surahId, state.activeVerseKey?.ayah ?: 1)
                        }
                    },
                    onSpeedPress = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SPEED)) },
                    onSelectPlaybackRate = actions.onSetPlaybackRate,
                    onRepeatTap = actions.onCycleRepeatMode,
                    onRepeatStudioPress = {
                        repeatSeedAyah = null
                        overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
                    },
                    onSleepTimerPress = {
                        overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SLEEP_TIMER))
                    },
                    onSleepTimerChoice = { choice -> SleepTimerOptions.dispatch(actions, choice) },
                    onAmbientPress = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.AMBIENT)) },
                    onFollowAlongPress = {
                        overlay = overlay.reduce(PlayerOverlayEvent.ToggleFollowAlong)
                    },
                    onQueuePress = { overlay = overlay.reduce(PlayerOverlayEvent.ToggleQueue) },
                    modifier = Modifier.padding(horizontal = 6.dp),
                )
            }
        }
    }

    val readingOrQueuePane: @Composable (PaddingValues, Boolean) -> Unit = { panePadding, allowImmersive ->
        when {
            overlay.showQueue -> {
                PlayerQueueList(
                    state = state,
                    actions = actions,
                    contentPadding = PaddingValues(
                        top = panePadding.calculateTopPadding(),
                        bottom = panePadding.calculateBottomPadding(),
                    ),
                )
            }
            followAlongAvailable && surahId != null -> {
                val activeRepo = requireNotNull(repository)
                PlayerQuranView(
                    surahId = surahId,
                    activeVerse = state.activeVerseKey,
                    repository = activeRepo,
                    followAlongLocked = overlay.followAlongLocked,
                    isInBasmalaIntro = state.isInBasmalaIntro,
                    annotations = verseAnnotations,
                    onUserScrolled = { overlay = overlay.reduce(PlayerOverlayEvent.UserScrolled) },
                    onVerseTap = {
                        if (allowImmersive) {
                            overlay = overlay.reduce(PlayerOverlayEvent.ToggleImmersive)
                        }
                    },
                    onVerseSeek = { verseKey ->
                        actions.onSeekToAyah(verseKey.ayah)
                        overlay = overlay.reduce(PlayerOverlayEvent.LockFollowAlong)
                    },
                    onWordTap = { verseKey, wordPosition ->
                        verseSheetTarget = PlayerVerseSheetTarget(
                            verseKey = verseKey,
                            initialScreen = VerseSheetScreen.WORD_STUDY,
                            initialWordPosition = wordPosition,
                        )
                    },
                    onOpenVerseActions = { verseKey ->
                        verseSheetTarget = PlayerVerseSheetTarget(
                            verseKey = verseKey,
                            initialScreen = VerseSheetScreen.MENU,
                            initialWordPosition = null,
                        )
                    },
                    onRecenterFollowAlong = {
                        overlay = overlay.reduce(PlayerOverlayEvent.LockFollowAlong)
                    },
                    contentPadding = panePadding,
                )
            }
            else -> {
                PlayerArtworkPlaceholder(
                    title = track?.title.orEmpty(),
                    artist = track?.artist.orEmpty(),
                    artworkUrl = track?.artworkUrl,
                    contentPadding = panePadding,
                )
            }
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        val isTwoColumnTablet = maxWidth >= 840.dp
        val effectiveImmersive = overlay.immersive && !isTwoColumnTablet

        // Controls sit side-by-side in 2-column tablet layout (`TabletPlayerLayout.tsx:76-80`)
        // and never cover the Quran text, so immersive mode stays disabled and clears on resize.
        LaunchedEffect(isTwoColumnTablet, overlay.immersive) {
            if (isTwoColumnTablet && overlay.immersive) {
                overlay = overlay.copy(immersive = false)
            }
        }

        // Immersive Full Player status bar visibility & appearance parity (`ANDROID_SPEC.md:133`,
        // `develop-ref/components/player/v2/PlayerHost.tsx:67-73`, mirroring `MushafScreen.kt:175-200`).
        DisposableEffect(view, context, isDarkTheme, effectiveImmersive) {
            val window = context.findActivity()?.window
            if (window != null) {
                val controller = WindowCompat.getInsetsController(window, view)
                controller.systemBarsBehavior =
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.isAppearanceLightStatusBars = !isDarkTheme
                if (effectiveImmersive) {
                    controller.hide(WindowInsetsCompat.Type.statusBars())
                } else {
                    controller.show(WindowInsetsCompat.Type.statusBars())
                }
            }
            onDispose {
                val disposeWindow = context.findActivity()?.window
                if (disposeWindow != null) {
                    WindowCompat.getInsetsController(disposeWindow, view)
                        .show(WindowInsetsCompat.Type.statusBars())
                }
            }
        }

        if (isTwoColumnTablet) {
            // Responsive 2-column TabletPlayerLayout (`A-AU-02`, TabletPlayerLayout.tsx:50-52)
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                Column(
                    modifier = Modifier
                        .width(380.dp)
                        .fillMaxHeight(),
                    verticalArrangement = Arrangement.SpaceBetween,
                ) {
                    PlayerHeaderOverlay(
                        track = track,
                        showQueueTitle = overlay.showQueue,
                        onClose = onDismiss,
                        onOptions = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.OPTIONS)) },
                        optionsMenuExpanded = useTabletOptionsDropdown && overlay.sheet == PlayerSheet.OPTIONS,
                        optionsMenuEntries = playerOptionEntries,
                        onSelectOption = handleSelectPlayerOption,
                        onDismissOptionsMenu = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                    )
                    PlaybackFailureNotice(
                        state = state,
                        onRetry = actions.onTogglePlayPause,
                        onDismissFailure = actions.onDismissPlaybackFailure,
                        onDismissNotice = actions.onDismissActiveNotice,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    controlsCardContent()
                }
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight(),
                ) {
                    readingOrQueuePane(PaddingValues(horizontal = 12.dp, vertical = 12.dp), false)
                }
            }
        } else {
            // 1. Edge-to-edge Follow-Along QuranView or QueueList
            readingOrQueuePane(canvasPadding, true)

            // 1b. Top & bottom background fade scrims (`PlayerContent/index.tsx:218-228`, A4-V02):
            //     100% opaque across top/bottom gutters and ALL rounded overlay card corners, fading
            //     smoothly into transparent outside the cards so scrolled verses NEVER bleed sliced
            //     lines above Header or behind/below Controls card corners.
            AnimatedVisibility(
                visible = overlay.chromeVisible,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth(),
            ) {
                val topSolidStop = (
                    (topInset + BayaanDimens.PlayerHeaderTopInset + BayaanDimens.PlayerHeaderMinHeight).value /
                        topScrimTotalHeight.value.coerceAtLeast(1f)
                    ).coerceIn(0.45f, 0.90f)
                val topScrimBrush = remember(colors.background, topSolidStop) {
                    Brush.verticalGradient(
                        0.0f to colors.background,
                        topSolidStop to colors.background,
                        1.0f to colors.background.copy(alpha = 0f),
                    )
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(topScrimTotalHeight)
                        .background(topScrimBrush),
                )
            }
            AnimatedVisibility(
                visible = overlay.chromeVisible,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth(),
            ) {
                val bottomFadeStop = (
                    bottomFadeHeight.value / bottomScrimTotalHeight.value.coerceAtLeast(1f)
                    ).coerceIn(0.05f, 0.35f)
                val bottomScrimBrush = remember(colors.background, bottomFadeStop) {
                    Brush.verticalGradient(
                        0.0f to colors.background.copy(alpha = 0f),
                        bottomFadeStop to colors.background,
                        1.0f to colors.background,
                    )
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(bottomScrimTotalHeight)
                        .background(bottomScrimBrush),
                )
            }

            // 2. Top Floating Material 3 Header Card (`38dp` corners, `colors.card`, 300ms fade)
            AnimatedVisibility(
                visible = overlay.chromeVisible,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(
                        top = BayaanDimens.PlayerHeaderTopInset,
                        start = BayaanDimens.PlayerOverlayMargin,
                        end = BayaanDimens.PlayerOverlayMargin,
                    ),
            ) {
                PlayerHeaderOverlay(
                    track = track,
                    showQueueTitle = overlay.showQueue,
                    onClose = onDismiss,
                    onOptions = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.OPTIONS)) },
                    optionsMenuExpanded = useTabletOptionsDropdown && overlay.sheet == PlayerSheet.OPTIONS,
                    optionsMenuEntries = playerOptionEntries,
                    onSelectOption = handleSelectPlayerOption,
                    onDismissOptionsMenu = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }

            // 3. Playback Failure & Rust Audio Notice Pill (below top header, Android Toast + M3 pill)
            PlaybackFailureNotice(
                state = state,
                onRetry = actions.onTogglePlayPause,
                onDismissFailure = actions.onDismissPlaybackFailure,
                onDismissNotice = actions.onDismissActiveNotice,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(
                        top = BayaanDimens.PlayerHeaderTopInset + BayaanDimens.PlayerHeaderMinHeight + 10.dp,
                        start = 16.dp,
                        end = 16.dp,
                    ),
            )

            // 4. Bottom Floating Material 3 Controls Card (`38dp` corners, `colors.card`, NO fake blur)
            AnimatedVisibility(
                visible = overlay.chromeVisible,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(
                        start = BayaanDimens.PlayerOverlayMargin,
                        end = BayaanDimens.PlayerOverlayMargin,
                        bottom = BayaanDimens.PlayerControlsBottom,
                    ),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .onSizeChanged { measured ->
                            if (measured.height > 0) {
                                controlsCardHeightDp = with(density) { measured.height.toDp() }
                            }
                        },
                ) {
                    controlsCardContent()
                }
            }
        }
    }

    // 5. Audio Control Sheets (all 32dp Material 3 corners, 100% delegated to Rust via PlayerContract)
    when (overlay.sheet) {
        PlayerSheet.SPEED -> {
            SpeedPickerSheet(
                currentSpeed = state.playbackRate,
                onSpeedChange = actions.onSetPlaybackRate,
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
            )
        }
        PlayerSheet.SLEEP_TIMER -> {
            SleepTimerSheet(
                timer = state.sleepTimer,
                onChoice = { choice -> SleepTimerOptions.dispatch(actions, choice) },
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
            )
        }
        PlayerSheet.REPEAT_STUDIO -> {
            val currentAyah = repeatSeedAyah
                ?: state.activeVerseKey?.takeIf { it.surah == surahId }?.ayah
                ?: 1
            val effectiveRepeatState = if (state.activeChannel == FfiAudioChannel.MUSHAF && state.mushafState?.active == true) {
                val ms = state.mushafState
                RepeatStudioUiState(
                    isActive = ms.verseRepeatCount.toInt() != 1 || ms.rangeRepeatCount.toInt() != 1 || ms.rangeStartAyah != null,
                    source = AudioSourceKind.MUSHAF,
                    surah = ms.currentSurah.toInt(),
                    fromAyah = ms.rangeStartAyah?.toInt() ?: ms.currentAyah.toInt(),
                    toAyah = ms.rangeEndAyah?.toInt() ?: ms.currentAyah.toInt(),
                    verseRepeatCount = ms.verseRepeatCount.toInt(),
                    rangeRepeatCount = ms.rangeRepeatCount.toInt(),
                )
            } else {
                state.repeatStudio
            }
            RepeatStudioSheet(
                surahId = surahId ?: 1,
                currentAyah = currentAyah,
                currentRate = state.playbackRate,
                repeatStudio = effectiveRepeatState,
                activeSource = state.activeSource,
                rewayatId = track?.rewayahId,
                mushafRewayah = prefs.rewayah,
                onStart = { request, rate -> actions.onStartRepeatStudio(request, rate) },
                onStop = actions.onStopRepeatStudio,
                onDismiss = {
                    repeatSeedAyah = null
                    overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
                },
                language = language,
            )
        }
        PlayerSheet.AMBIENT -> {
            AmbientMixerSheet(
                ambient = state.ambient,
                isPrimaryActive = PlayerFormat.isPrimaryPlaybackActive(state.status),
                actions = actions,
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                language = language,
            )
        }
        PlayerSheet.OPTIONS -> {
            if (!useTabletOptionsDropdown) {
                PlayerOptionsSheet(
                    state = state,
                    hasSurah = surahId != null,
                    onJumpToMushaf = {
                        overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
                        if (surahId != null) actions.onJumpToMushaf(surahId, state.activeVerseKey?.ayah ?: 1)
                    },
                    onOpenRepeatStudio = {
                        repeatSeedAyah = null
                        overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
                    },
                    onOpenSleepTimer = {
                        overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SLEEP_TIMER))
                    },
                    onOpenAmbient = {
                        overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.AMBIENT))
                    },
                    onClearUpcoming = {
                        actions.clearUpcoming(state)
                        overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
                    },
                    onStopAndDismiss = {
                        overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
                        actions.onDismiss()
                        onDismiss()
                    },
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        null -> Unit
    }

    // 6. Word Study / Verse Actions Sheet opened from Follow-Along QuranView
    val target = verseSheetTarget
    if (target != null && repository != null) {
        val pageNumber by produceState(
            initialValue = surahMeta?.startPage ?: 1,
            target.verseKey,
            prefs.mushafScript,
            repository,
        ) {
            value = runCatching {
                repository.getPageForVerse(target.verseKey, prefs.mushafScript)
            }.getOrDefault(surahMeta?.startPage ?: 1)
        }
        VerseActionsSheet(
            verseKey = target.verseKey,
            pageNumber = pageNumber,
            isBookmarked = target.verseKey in bookmarkedVerseKeys,
            activeHighlight = highlightedByVerse[target.verseKey],
            repository = repository,
            onPlayVerse = {
                actions.onSeekToAyah(target.verseKey.ayah)
                verseSheetTarget = null
            },
            onJumpToVerse = { destination ->
                verseSheetTarget = null
                actions.onJumpToMushaf(destination.surah, destination.ayah)
            },
            onDismiss = { verseSheetTarget = null },
            initialWordPosition = target.initialWordPosition,
            initialScreen = target.initialScreen,
            rewayah = prefs.rewayah,
            selectedTranslationIds = prefs.activeTranslationIds,
            tajweedEnabled = prefs.tajweedEnabled,
            onRepeatVerse = { repeatKey ->
                verseSheetTarget = null
                repeatSeedAyah = repeatKey.ayah
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
            },
            onPlayWordAudio = { wordVerseKey, wordPos, url ->
                actions.onDispatch(
                    AudioCommand.PlayWord(
                        verseKey = wordVerseKey,
                        wordPosition = wordPos,
                        urlOverride = url.takeIf { it.isNotBlank() },
                    ),
                )
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PlayerOptionsSheet(
    state: PlayerUiState,
    hasSurah: Boolean,
    onJumpToMushaf: () -> Unit,
    onOpenRepeatStudio: () -> Unit,
    onOpenSleepTimer: () -> Unit,
    onOpenAmbient: () -> Unit,
    onClearUpcoming: () -> Unit,
    onStopAndDismiss: () -> Unit,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    PlayerModalSheet(
        onDismiss = onDismiss,
        title = strings.get("player:a11y.moreOptions", fallback = "More options"),
        bottomPadding = 28.dp,
    ) {
        Spacer(Modifier.height(14.dp))
        BayaanGroupedCard(horizontalMargin = 0.dp) {
            if (hasSurah) {
                BayaanGroupedRow(
                    title = strings.get("sheets:whichAyah.openMushaf", fallback = "Open in mushaf"),
                    leadingIcon = BayaanIcon.Quran,
                    onClick = onJumpToMushaf,
                )
                BayaanHairlineDivider(startInset = DividerInsetPastIcon)
                BayaanGroupedRow(
                    title = strings.get("sheets:repeat.title", fallback = "Repeat Settings"),
                    leadingIcon = BayaanIcon.Repeat,
                    onClick = onOpenRepeatStudio,
                )
                BayaanHairlineDivider(startInset = DividerInsetPastIcon)
            }
            BayaanGroupedRow(
                title = strings.get("sheets:sleepTimer.title", fallback = "Sleep Timer"),
                subtitle = PlayerFormat.sleepBadge(
                    remainingMs = state.sleepTimer.remainingMs,
                    stopAtEndOfSurah = state.sleepTimer.stopAtEndOfSurah,
                    isActive = state.sleepTimer.isActive,
                    numbering = strings.language.numberingSystem,
                ),
                leadingIcon = BayaanIcon.Timer,
                onClick = onOpenSleepTimer,
            )
            BayaanHairlineDivider(startInset = DividerInsetPastIcon)
            BayaanGroupedRow(
                title = strings.get("sheets:ambient.title", fallback = "Ambient Sounds"),
                leadingIcon = BayaanIcon.Ambient,
                onClick = onOpenAmbient,
            )
            if (QueueLogic.upcomingCount(state.queue.size, state.queueIndex) > 0) {
                BayaanHairlineDivider(startInset = DividerInsetPastIcon)
                BayaanGroupedRow(
                    title = strings.get("player:queue.clearUpNext", fallback = "Clear Up Next"),
                    leadingIcon = BayaanIcon.Queue,
                    showChevron = false,
                    onClick = onClearUpcoming,
                )
            }
            BayaanHairlineDivider(startInset = DividerInsetPastIcon)
            BayaanGroupedRow(
                title = strings.get("player:a11y.closePlayer", fallback = "Close player"),
                leadingIcon = BayaanIcon.Stop,
                destructive = true,
                showChevron = false,
                onClick = onStopAndDismiss,
            )
        }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
