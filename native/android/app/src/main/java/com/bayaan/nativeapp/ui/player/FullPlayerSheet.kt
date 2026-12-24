package com.bayaan.nativeapp.ui.player

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.calculateStartPadding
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
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.AndroidOptionsSurfacePolicy
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.MenuTriggerKind
import com.bayaan.nativeapp.ui.components.OptionsSurfaceKind
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.player.sheets.FollowAlongInfoSheet
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerOptions
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerSheet
import com.bayaan.nativeapp.ui.player.sheets.SpeedPickerSheet
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** From this width the player shows two columns (`PLAYER_EXPANDED_MIN_WIDTH`). */
private val TwoColumnMinWidth = 900.dp

/** Widest the verses, the queue and the cards get (`READING_COLUMN_MAX`). */
internal val ReadingColumnMaxWidth = 680.dp

private val PaneSwitcherHeight = 40.dp

/**
 * The full-screen player (`components/player/v2/PlayerContent/`, `tablet/TabletPlayerLayout.tsx`):
 *
 * - Edge-to-edge pane: the verses ([PlayerQuranView]), the queue ([PlayerQueueList]) or, on tablets, the
 *   reciter's surahs ([TabletReciterPane]). An upload without a surah shows how to tag it.
 * - Floating header and controls cards (`38.dp` corners, `colors.card`, `1.dp` `text @ 10%` border). On
 *   phones a tap on a verse hides them (immersive mode); on tablets they never cover the text.
 * - From [TwoColumnMinWidth] the cards sit in a leading column beside the pane.
 * - Dragging a card down, or a list that is at its top, moves the player and closes it.
 * - Every control sheet, the options of the track, and the verse sheet.
 *
 * What it needs from the app around it comes through [LocalPlayerShell].
 */
@Composable
fun FullPlayerSheet(
    state: PlayerUiState,
    actions: PlayerActions,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    startWithQueue: Boolean = false,
    onQueueShownChange: (Boolean) -> Unit = {},
) {
    val track = state.currentTrack
    if (track == null) {
        // Playback was stopped, or the app was restored without its queue: there is nothing to show.
        LaunchedEffect(Unit) { onDismiss() }
        return
    }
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
    val context = LocalContext.current
    val view = LocalView.current
    val shell = LocalPlayerShell.current
    val engine = currentPlayerEngine()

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
    // Not keyed on startWithQueue: the caller may set it from onQueueShownChange.
    var overlay by remember {
        mutableStateOf(PlayerOverlayState(pane = if (startWithQueue) PlayerPane.QUEUE else PlayerPane.TEXT))
    }
    // A verse of the surah before must not be played or repeated in the next one.
    var verseSelection by remember(track.surah) { mutableStateOf<PlayerVerseSelection?>(null) }
    var repeatSeedAyah by remember(track.surah) { mutableStateOf<Int?>(null) }
    var isPickingPlaylist by remember(track.id) { mutableStateOf(false) }
    var isEditingUpload by remember(track.id) { mutableStateOf(false) }
    var detailsRevision by remember { mutableIntStateOf(0) }

    val surahId = track.surah
    val surahMeta = remember(surahId) { surahId?.let { id -> RustQuranMetadata.surahById(id) } }
    val uploadId = uploadIdOf(track.id)
    val details = rememberTrackDetails(track, detailsRevision)
    val trackText = rememberPlayerTrackText(track, details, strings)
    val trackRewayah = rememberTrackRewayah(repository, track)
    val showsVerses = PlayerFormat.canFollowAlong(state) && repository != null
    val followAlongSupported = details?.recording?.hasTimestamps == true || state.isFollowAlongAvailable
    // Without timings the state keeps the verse the track started at, which is not one being recited.
    val recited = remember(
        state.isFollowAlongAvailable,
        state.activeMappedAyah,
        state.activeVerseKey,
        state.timingNumberingMode,
        state.mushafState,
        state.activeChannel,
    ) {
        if (state.isFollowAlongAvailable) state.recitedVerse() else null
    }
    val reciterId = track.reciterId?.takeIf { it.isNotBlank() }
    // An upload can name a reciter of the user's own, who has no profile.
    val hasReciterProfile = reciterId != null && (uploadId == null || details?.reciter != null)
    val openReciter: (() -> Unit)? = shell.openReciter?.takeIf { hasReciterProfile }?.let { open ->
        {
            onDismiss()
            open(reciterId.orEmpty())
        }
    }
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
    val isDarkTheme = colors.isDark
    val hasReciterPane = isTablet && hasReciterProfile
    val pane = if (overlay.pane == PlayerPane.RECITERS && !hasReciterPane) PlayerPane.TEXT else overlay.pane

    // The choice is held in memory by the repository, so it is put back when the player opens.
    LaunchedEffect(repository) {
        if (repository != null && repository.getPreference(KEY_FOLLOW_ALONG_ENABLED) == "false") {
            repository.updatePreferences { it.copy(followAlongEnabled = false) }
        }
    }
    LaunchedEffect(surahId) { overlay = overlay.reduce(PlayerOverlayEvent.LockFollowAlong) }
    LaunchedEffect(startWithQueue) {
        if (startWithQueue && !overlay.showQueue) {
            overlay = overlay.reduce(PlayerOverlayEvent.SelectPane(PlayerPane.QUEUE))
        }
    }
    val latestOnQueueShownChange by rememberUpdatedState(onQueueShownChange)
    LaunchedEffect(overlay.showQueue) { latestOnQueueShownChange(overlay.showQueue) }

    val handleFollowAlongPress: () -> Unit = {
        val press = FollowAlongPress.of(followAlongSupported, prefs.followAlongEnabled, overlay.followAlongLocked)
        when (press) {
            FollowAlongPress.EXPLAIN ->
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.FOLLOW_ALONG_INFO))
            FollowAlongPress.LOCK -> overlay = overlay.reduce(PlayerOverlayEvent.LockFollowAlong)
            FollowAlongPress.TURN_ON, FollowAlongPress.TURN_OFF -> {
                val enabled = press == FollowAlongPress.TURN_ON
                if (enabled) overlay = overlay.reduce(PlayerOverlayEvent.LockFollowAlong)
                coroutineScope.launch {
                    repository?.updatePreferences { it.copy(followAlongEnabled = enabled) }
                    repository?.setPreference(KEY_FOLLOW_ALONG_ENABLED, enabled.toString())
                }
            }
        }
    }

    val latestState by rememberUpdatedState(state)
    val playFromVerse: (PlayerVerseSelection) -> Unit = { selection ->
        when {
            !followAlongSupported ->
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.FOLLOW_ALONG_INFO))
            !state.isFollowAlongAvailable -> Toast.makeText(
                context,
                strings.get("reader:playback.trackingUnavailable", fallback = "Verse tracking unavailable"),
                Toast.LENGTH_SHORT,
            ).show()
            else -> {
                val rewayatId = state.mushafState?.rewayatId?.takeIf { state.activeChannel == FfiAudioChannel.MUSHAF }
                    ?: track.rewayahId
                val unitKey = selection.unitKeys.firstOrNull()
                coroutineScope.launch {
                    val ownStartMs = if (
                        repository != null && rewayatId != null && unitKey != null && trackRewayah != null
                    ) {
                        repository.rewayahVerseStartMs(rewayatId, selection.verseKey.surah, unitKey, trackRewayah)
                    } else {
                        null
                    }
                    if (latestState.currentTrack?.id != track.id) return@launch
                    if (ownStartMs != null) {
                        actions.onSeekTo(ownStartMs)
                        if (!PlayerFormat.isPrimaryPlaybackActive(latestState.status)) {
                            actions.onDispatch(AudioCommand.Play)
                        }
                    } else {
                        // Starts a paused player too, but not from somewhere else when the verse has no timing.
                        actions.onPlayFromAyah(selection.verseKey.ayah)
                    }
                }
            }
        }
    }

    // Loving needs a surah and a reciter: Loved cannot show anything else.
    val canLove = surahId != null && reciterId != null
    var isLoved by remember(track.id) { mutableStateOf(false) }
    val lovedRevision = rememberUserDataRevision(repository, FfiUserDataDomain.LOVED_TRACKS)
    LaunchedEffect(repository, track.id, surahId, reciterId, track.rewayahId, lovedRevision) {
        if (repository == null || surahId == null || !canLove) {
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
                    reciterId = reciterId,
                    rewayatId = track.rewayahId,
                    favUserRecitationId = fav.userRecitationId,
                    uploadId = uploadId,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            false
        }
    }

    val handleToggleLove: () -> Unit = {
        if (surahId != null && canLove) {
            isLoved = !isLoved
            coroutineScope.launch {
                try {
                    // An upload is loved as itself: by its own id and without a rewayah (`toggleTrackLoved`).
                    repository?.toggleFavoriteSurah(
                        surahNumber = surahId,
                        reciterId = reciterId,
                        rewayatId = track.rewayahId.takeIf { uploadId == null },
                        userRecitationId = uploadId,
                        nowMs = System.currentTimeMillis(),
                    )?.let { isLoved = it }
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (_: Throwable) {
                    // Keep optimistic toggle if UserDb is unavailable in isolated previews.
                }
            }
        }
    }

    val download = rememberTrackDownload(repository, track)
    var requestedDownload by remember { mutableStateOf<String?>(null) }
    val showDownloadFailure: () -> Unit = {
        requestedDownload = null
        val title = strings.format(
            "sheets:options.downloadFailedTitle",
            mapOf("surah" to trackText.title),
            fallback = "Couldn't download ${trackText.title}",
        )
        val hint = strings.get(
            "sheets:options.downloadFailedHint",
            fallback = "Check your internet connection and try again.",
        )
        Toast.makeText(context, "$title: $hint", Toast.LENGTH_LONG).show()
    }
    LaunchedEffect(download.hasFailed) {
        if (download.hasFailed && requestedDownload == track.id) showDownloadFailure()
    }
    val handleDownload: () -> Unit = {
        val downloads = resolveDownloadExecutor(context, null)
        if (downloads != null && surahId != null && reciterId != null) {
            requestedDownload = track.id
            coroutineScope.launch {
                val queued = withContext(Dispatchers.IO) {
                    runCatching {
                        downloads.enqueueSurah(
                            reciterId = reciterId,
                            rewayatId = track.rewayahId,
                            surah = surahId,
                            title = trackText.title,
                            subtitle = trackText.artist,
                        )
                    }
                }
                if (queued.isFailure) showDownloadFailure()
            }
        }
    }

    val options = playerOptionsFor(track, canOpenReciter = openReciter != null)
    val handleSelectOption: (PlayerOption) -> Unit = { option ->
        // The love and download rows show their result in place.
        if (option != PlayerOption.LOVE && option != PlayerOption.DOWNLOAD) {
            overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet)
        }
        when (option) {
            PlayerOption.EDIT_DETAILS -> isEditingUpload = true
            PlayerOption.DOWNLOAD -> handleDownload()
            PlayerOption.ADD_TO_COLLECTION -> isPickingPlaylist = true
            PlayerOption.LOVE -> handleToggleLove()
            PlayerOption.SHARE -> shareRecording(context, strings, track, details, state.positionMs)
            PlayerOption.GO_TO_RECITER -> openReciter?.invoke()
            PlayerOption.ABOUT_SURAH ->
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.ABOUT_SURAH))
            PlayerOption.OPEN_MUSHAF ->
                if (surahId != null) actions.onJumpToMushaf(surahId, state.activeVerseKey?.ayah ?: 1)
            PlayerOption.REPEAT -> {
                repeatSeedAyah = null
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
            }
        }
    }
    val optionMenuEntries: List<BayaanMenuEntry> = options
        .partition { it != PlayerOption.OPEN_MUSHAF && it != PlayerOption.REPEAT }
        .let { (trackOptions, playbackOptions) ->
            listOf("player_options_track" to trackOptions, "player_options_playback" to playbackOptions)
        }
        .filter { (_, group) -> group.isNotEmpty() }
        .map { (id, group) ->
            BayaanMenuGroup(
                id = id,
                items = group.map { option ->
                    BayaanMenuItem(
                        id = option.id,
                        title = playerOptionTitle(option, strings, download, isLoved),
                        checked = option == PlayerOption.REPEAT && repeatStudioActive,
                        enabled = option != PlayerOption.DOWNLOAD ||
                            (!download.isDownloaded && download.progress == null),
                    )
                },
            )
        }

    BackHandler {
        when {
            verseSelection != null -> verseSelection = null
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
    val dismissDrag = rememberPlayerDismissDrag(onDismiss)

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
                        onToggleLove = handleToggleLove.takeIf { canLove },
                        onReciterPress = openReciter,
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
                    followAlongAvailable = followAlongSupported,
                    followAlongActive = prefs.followAlongEnabled && overlay.followAlongLocked,
                    showQueue = pane == PlayerPane.QUEUE,
                    language = language,
                    sleepTimerState = state.sleepTimer,
                    repeatStudioActive = repeatStudioActive,
                    onMushafLayoutPress = {
                        if (repository != null) {
                            overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.DISPLAY_OPTIONS))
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
                    onFollowAlongPress = handleFollowAlongPress,
                    onQueuePress = { overlay = overlay.reduce(PlayerOverlayEvent.ToggleQueue) },
                    modifier = Modifier.padding(horizontal = 6.dp),
                )
            }
        }
    }

    val paneSwitcher: @Composable (Modifier) -> Unit = { switcherModifier ->
        PlayerPaneSwitcher(
            selected = pane,
            showReciters = hasReciterPane,
            onSelect = { overlay = overlay.reduce(PlayerOverlayEvent.SelectPane(it)) },
            modifier = switcherModifier,
        )
    }

    val paneContent: @Composable (PaddingValues, Boolean) -> Unit = { panePadding, allowImmersive ->
        // The rows of these lists have their own side padding.
        val listMargin = (panePadding.calculateStartPadding(LocalLayoutDirection.current) - 12.dp).coerceAtLeast(0.dp)
        val listPadding = PaddingValues(
            start = listMargin,
            end = listMargin,
            top = panePadding.calculateTopPadding(),
            bottom = panePadding.calculateBottomPadding(),
        )
        when {
            pane == PlayerPane.QUEUE -> {
                PlayerQueueList(
                    state = state,
                    actions = actions,
                    contentPadding = listPadding,
                    isTablet = isTablet,
                    onOpenReciter = shell.openReciter?.let { open ->
                        { id: String ->
                            onDismiss()
                            open(id)
                        }
                    },
                )
            }
            pane == PlayerPane.RECITERS && reciterId != null -> {
                TabletReciterPane(
                    reciterId = reciterId,
                    playingRewayatId = track.rewayahId,
                    state = state,
                    actions = actions,
                    repository = repository,
                    contentPadding = listPadding,
                    onOpenProfile = openReciter,
                )
            }
            showsVerses && surahId != null && repository != null -> {
                PlayerQuranView(
                    surahId = surahId,
                    activeVerse = state.activeVerseKey.takeIf { state.isFollowAlongAvailable },
                    recited = recited,
                    repository = repository,
                    rewayah = trackRewayah,
                    followAlongLocked = overlay.followAlongLocked,
                    isInBasmalaIntro = state.isInBasmalaIntro && state.isFollowAlongAvailable,
                    annotations = verseAnnotations,
                    selection = verseSelection,
                    onUserScrolled = { overlay = overlay.reduce(PlayerOverlayEvent.UserScrolled) },
                    onVerseTap = {
                        if (allowImmersive) overlay = overlay.reduce(PlayerOverlayEvent.ToggleImmersive)
                    },
                    onOpenVerseRow = { verseSelection = it },
                    onRecenterFollowAlong = {
                        overlay = overlay.reduce(PlayerOverlayEvent.LockFollowAlong)
                    },
                    contentPadding = panePadding,
                    trackingUnavailable = state.isVerseTrackingUnavailable,
                )
            }
            uploadId != null -> {
                PlayerUploadPlaceholder(
                    onEditDetails = { isEditingUpload = true }.takeIf { details?.upload != null },
                    contentPadding = panePadding,
                )
            }
            else -> {
                PlayerArtworkPlaceholder(
                    title = track.title,
                    artist = track.artist,
                    artworkUrl = track.artworkUrl,
                    contentPadding = panePadding,
                )
            }
        }
    }
    // One pane for both layouts, so that turning a tablet keeps its scroll position.
    val currentPaneContent by rememberUpdatedState(paneContent)
    val movablePane = remember {
        movableContentOf<PaddingValues, Boolean> { panePadding, allowImmersive ->
            currentPaneContent(panePadding, allowImmersive)
        }
    }
    val headerCard: @Composable (Modifier) -> Unit = { cardModifier ->
        PlayerHeaderOverlay(
            track = track,
            title = details?.upload?.category?.let { strings.get(it.sheetLabelKey) },
            onClose = onDismiss,
            onOptions = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.OPTIONS)) },
            showOptions = options.isNotEmpty(),
            optionsMenuExpanded = useTabletOptionsDropdown && overlay.sheet == PlayerSheet.OPTIONS,
            optionsMenuEntries = optionMenuEntries,
            onSelectOption = { id -> options.firstOrNull { it.id == id }?.let(handleSelectOption) },
            onDismissOptionsMenu = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
            modifier = cardModifier.playerDismissHandle(dismissDrag).testTag("player_header"),
        )
    }
    val noticePill: @Composable (Modifier) -> Unit = { pillModifier ->
        PlaybackFailureNotice(
            state = state,
            onRetry = { actions.onDispatch(AudioCommand.Play) },
            onDismissFailure = actions.onDismissPlaybackFailure,
            onDismissNotice = actions.onDismissActiveNotice,
            modifier = pillModifier,
            emitNativeToastOnFailure = false,
        )
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .testTag("player_surface")
            .onSizeChanged { dismissDrag.height = it.height.toFloat() }
            .graphicsLayer { translationY = dismissDrag.offset }
            .background(colors.background)
            // Without a pointer node, touches on empty areas reach the screen behind the player.
            .pointerInput(Unit) {}
            .nestedScroll(dismissDrag.listConnection),
    ) {
        val isTwoColumn = maxWidth >= TwoColumnMinWidth
        val allowImmersive = !isTwoColumn && !isTablet
        val effectiveImmersive = overlay.immersive && allowImmersive

        // Where the cards never cover the text there is nothing to hide.
        LaunchedEffect(allowImmersive, overlay.immersive) {
            if (!allowImmersive && overlay.immersive) overlay = overlay.copy(immersive = false)
        }

        // The screen under the player keeps its own status bar, so leaving puts back what was there.
        val latestIsDark by rememberUpdatedState(isDarkTheme)
        DisposableEffect(view, context) {
            val controller = context.findActivity()?.window?.let { WindowCompat.getInsetsController(it, view) }
            val wasVisible = ViewCompat.getRootWindowInsets(view)
                ?.isVisible(WindowInsetsCompat.Type.statusBars()) ?: true
            val wasLight = controller?.isAppearanceLightStatusBars
            val wasDark = isDarkTheme
            onDispose {
                if (controller == null) return@onDispose
                if (wasVisible) {
                    controller.show(WindowInsetsCompat.Type.statusBars())
                } else {
                    controller.hide(WindowInsetsCompat.Type.statusBars())
                }
                if (wasLight != null && wasDark == latestIsDark) controller.isAppearanceLightStatusBars = wasLight
            }
        }
        LaunchedEffect(view, context, isDarkTheme, effectiveImmersive) {
            val window = context.findActivity()?.window ?: return@LaunchedEffect
            val controller = WindowCompat.getInsetsController(window, view)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.isAppearanceLightStatusBars = !isDarkTheme
            if (effectiveImmersive) {
                controller.hide(WindowInsetsCompat.Type.statusBars())
            } else {
                controller.show(WindowInsetsCompat.Type.statusBars())
            }
        }

        if (isTwoColumn) {
            val leadingWidth = (maxWidth * 0.4f).coerceIn(380.dp, 520.dp)
            val paneWidth = maxWidth - leadingWidth - 60.dp
            val paneMargin = ((paneWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(0.dp)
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
                        .width(leadingWidth)
                        .fillMaxHeight(),
                    verticalArrangement = Arrangement.SpaceBetween,
                ) {
                    headerCard(Modifier)
                    noticePill(Modifier.fillMaxWidth())
                    Box(modifier = Modifier.playerDismissHandle(dismissDrag)) { controlsCardContent() }
                }
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    if (isTablet) paneSwitcher(Modifier.playerDismissHandle(dismissDrag))
                    Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                        movablePane(PaddingValues(horizontal = 12.dp + paneMargin, vertical = 12.dp), false)
                    }
                }
            }
        } else {
            val cardMargin = if (isTablet) {
                ((maxWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(BayaanDimens.PlayerOverlayMargin)
            } else {
                BayaanDimens.PlayerOverlayMargin
            }
            val paneMargin = if (isTablet) ((maxWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(0.dp) else 0.dp
            val switcherSpace = if (isTablet) PaneSwitcherHeight + 10.dp else 0.dp

            // 1. Edge-to-edge pane under the cards
            movablePane(
                PaddingValues(
                    top = topScrimTotalHeight + switcherSpace,
                    bottom = bottomSolidHeight + 24.dp,
                    start = 12.dp + paneMargin,
                    end = 12.dp + paneMargin,
                ),
                allowImmersive,
            )

            // 1b. Top & bottom background fade scrims (`PlayerContent/index.tsx:218-228`, A4-V02):
            //     100% opaque across top/bottom gutters and ALL rounded overlay card corners, fading
            //     smoothly into transparent outside the cards so scrolled verses NEVER bleed sliced
            //     lines above Header or behind/below Controls card corners.
            AnimatedVisibility(
                visible = !effectiveImmersive,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .fillMaxWidth(),
            ) {
                val topSolidStop = (
                    (topScrimTotalHeight + switcherSpace - 20.dp).value /
                        (topScrimTotalHeight + switcherSpace).value.coerceAtLeast(1f)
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
                        .height(topScrimTotalHeight + switcherSpace)
                        .background(topScrimBrush),
                )
            }
            AnimatedVisibility(
                visible = !effectiveImmersive,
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
                visible = !effectiveImmersive,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(
                        top = BayaanDimens.PlayerHeaderTopInset,
                        start = cardMargin,
                        end = cardMargin,
                    ),
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    headerCard(Modifier)
                    if (isTablet) paneSwitcher(Modifier.padding(top = 10.dp).playerDismissHandle(dismissDrag))
                }
            }

            // 3. Playback failure and rewayah notices (below the header)
            noticePill(
                Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(
                        top = BayaanDimens.PlayerHeaderTopInset + BayaanDimens.PlayerHeaderMinHeight +
                            switcherSpace + 10.dp,
                        start = 16.dp,
                        end = 16.dp,
                    ),
            )

            // 4. Bottom Floating Material 3 Controls Card (`38dp` corners, `colors.card`, NO fake blur)
            AnimatedVisibility(
                visible = !effectiveImmersive,
                enter = fadeIn(animationSpec = tween(IMMERSIVE_FADE_MS)),
                exit = fadeOut(animationSpec = tween(IMMERSIVE_FADE_MS)),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(
                        start = cardMargin,
                        end = cardMargin,
                        bottom = BayaanDimens.PlayerControlsBottom,
                    ),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .playerDismissHandle(dismissDrag)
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
            val currentAyah = state.activeVerseKey?.takeIf { it.surah == surahId }?.ayah ?: 1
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
                seedAyah = repeatSeedAyah,
                currentRate = state.playbackRate,
                repeatStudio = effectiveRepeatState,
                activeSource = state.activeSource,
                rewayatId = track.rewayahId,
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
                    title = if (surahId == null && uploadId != null) track.title else trackText.title,
                    subtitle = when {
                        uploadId == null -> trackText.artist
                        surahMeta != null -> surahMeaningOrNull(surahMeta, strings.isRtl).orEmpty()
                        else -> strings.get("sheets:uploads.upload", fallback = "Upload")
                    },
                    options = options,
                    download = download,
                    isLoved = isLoved,
                    onSelect = handleSelectOption,
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        PlayerSheet.DISPLAY_OPTIONS -> {
            if (repository != null) {
                PlayerDisplayOptionsSheet(
                    repository = repository,
                    isTablet = isTablet,
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        PlayerSheet.FOLLOW_ALONG_INFO -> {
            FollowAlongInfoSheet(
                onOpenReciter = shell.openReciter?.let { open ->
                    { id: String ->
                        onDismiss()
                        open(id)
                    }
                },
                onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
            )
        }
        PlayerSheet.ABOUT_SURAH -> {
            if (surahMeta != null) {
                AboutSurahSheet(
                    surah = surahMeta,
                    onDismiss = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
                )
            }
        }
        null -> Unit
    }

    val playingUpload = details?.upload
    if (isPickingPlaylist && surahId != null && reciterId != null) {
        if (uploadId == null) {
            PlaylistPickerDialog(
                surahId = surahId,
                reciterId = reciterId,
                rewayatId = track.rewayahId,
                engine = engine,
                onDismiss = { isPickingPlaylist = false },
            )
        } else if (engine != null && playingUpload != null) {
            PlayerUploadPlaylistSheet(
                engine = engine,
                upload = playingUpload,
                onDismiss = { isPickingPlaylist = false },
            )
        }
    }
    if (isEditingUpload && engine != null && playingUpload != null) {
        PlayerOrganizeUpload(
            engine = engine,
            upload = playingUpload,
            onSaved = {
                isEditingUpload = false
                detailsRevision += 1
            },
            onDismiss = { isEditingUpload = false },
        )
    }

    // 6. Word Study / Verse Actions of the chosen row
    val selected = verseSelection
    if (selected != null && repository != null) {
        val sheetVerse = selected.wordVerseKey ?: selected.verseKey
        val sheetRewayah = trackRewayah ?: RewayahId.HAFS
        val pageNumber by produceState(
            initialValue = surahMeta?.startPage ?: 1,
            sheetVerse,
            prefs.mushafScript,
            repository,
        ) {
            value = runCatching {
                repository.getPageForVerse(sheetVerse, prefs.mushafScript)
            }.getOrDefault(surahMeta?.startPage ?: 1)
        }
        VerseActionsSheet(
            verseKey = sheetVerse,
            pageNumber = pageNumber,
            isBookmarked = sheetVerse in bookmarkedVerseKeys,
            activeHighlight = highlightedByVerse[sheetVerse],
            repository = repository,
            onPlayVerse = {
                verseSelection = null
                playFromVerse(selected)
            },
            onJumpToVerse = { destination ->
                verseSelection = null
                actions.onJumpToMushaf(destination.surah, destination.ayah)
            },
            onDismiss = { verseSelection = null },
            initialWordPosition = selected.wordPosition,
            initialScreen = if (selected.wordPosition != null) VerseSheetScreen.WORD_STUDY else VerseSheetScreen.MENU,
            wordStudyOnly = selected.isWordStudyOnly,
            selectionVerseKeys = selected.hafsKeys,
            selectionUnitKeys = selected.unitKeys,
            rewayah = sheetRewayah,
            selectedTranslationIds = prefs.activeTranslationIds,
            tajweedEnabled = prefs.tajweedEnabled && sheetRewayah == RewayahId.HAFS,
            onRepeatVerse = { repeatKey ->
                verseSelection = null
                if (followAlongSupported) {
                    repeatSeedAyah = repeatKey.ayah
                    overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
                } else {
                    overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.FOLLOW_ALONG_INFO))
                }
            },
            onOpenContentSettings = shell.openContentSettings?.let { open ->
                {
                    verseSelection = null
                    onDismiss()
                    open()
                }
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

/** Picks what the pane shows on tablets (`PaneSwitcher`). */
@Composable
private fun PlayerPaneSwitcher(
    selected: PlayerPane,
    showReciters: Boolean,
    onSelect: (PlayerPane) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = modifier
            .height(PaneSwitcherHeight)
            .clip(CircleShape)
            .background(colors.card)
            .border(1.dp, colors.text(0.10f), CircleShape)
            .padding(3.dp)
            .testTag("player_pane_switcher"),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        PlayerPane.entries.filter { it != PlayerPane.RECITERS || showReciters }.forEach { pane ->
            val isSelected = pane == selected
            val label = when (pane) {
                PlayerPane.TEXT -> strings.get("player:panes.text", fallback = "Text")
                PlayerPane.QUEUE -> strings.get("player:panes.queue", fallback = "Queue")
                PlayerPane.RECITERS -> strings.get("player:panes.reciters", fallback = "Reciters")
            }
            Box(
                modifier = Modifier
                    .fillMaxHeight()
                    .clip(CircleShape)
                    .background(if (isSelected) colors.text(0.10f) else Color.Transparent)
                    .selectable(selected = isSelected, role = Role.Tab) { onSelect(pane) }
                    .testTag("player_pane_${pane.name.lowercase()}")
                    .padding(horizontal = 18.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = label,
                    style = Bayaan.type.style(13f, FontWeight.SemiBold),
                    color = if (isSelected) colors.text else colors.textSecondary,
                    maxLines = 1,
                )
            }
        }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
