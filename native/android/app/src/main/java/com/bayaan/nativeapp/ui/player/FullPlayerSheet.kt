package com.bayaan.nativeapp.ui.player

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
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
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.TimingLoadStatus
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.AndroidOptionsSurfacePolicy
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.MenuTriggerKind
import com.bayaan.nativeapp.ui.components.OptionsSurfaceKind
import com.bayaan.nativeapp.ui.mushaf.shownIn
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.InterfaceDensity
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.ui.theme.inWindowDp
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** From this width the player shows two columns (`PLAYER_EXPANDED_MIN_WIDTH`). */

/** Widest the verses, the queue and the cards get (`READING_COLUMN_MAX`). */
internal val ReadingColumnMaxWidth = 680.dp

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
    /** The position, for a [state] that comes without it: only the scrubber follows it. */
    positionMs: () -> Long = { state.positionMs },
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
    val analyticsEvents = currentAnalyticsEvents()
    val view = LocalView.current
    val shell = LocalPlayerShell.current
    val engine = currentPlayerEngine()
    val trackRewayah = rememberTrackRewayah(repository, track)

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
    // Hafs has no verse for a mark made on a part of one; other rewayat read theirs by unit in PlayerQuranView.
    val textRewayah = trackRewayah ?: RewayahId.HAFS
    val bookmarkedVerseKeys = remember(bookmarks, textRewayah) {
        bookmarks.shownIn(textRewayah) { it.anchor }.mapTo(HashSet()) { it.verseKey }
    }
    val highlightedByVerse = remember(highlights, textRewayah) {
        highlights.shownIn(textRewayah) { it.anchor }.associateBy { it.verseKey }
    }
    val highlightedVerseColors = remember(highlightedByVerse) { highlightedByVerse.mapValues { it.value.colorHex } }
    val verseAnnotations = remember(bookmarkedVerseKeys, highlightedVerseColors) {
        PlayerVerseAnnotations(
            bookmarkedVerseKeys = bookmarkedVerseKeys,
            highlightedVerseColors = highlightedVerseColors,
        )
    }

    val coroutineScope = rememberCoroutineScope()
    // Not keyed on startWithQueue: the caller may set it from onQueueShownChange.
    val overlayState = remember {
        mutableStateOf(PlayerOverlayState(pane = if (startWithQueue) PlayerPane.QUEUE else PlayerPane.TEXT))
    }
    var overlay by overlayState
    // What the user has open stays when the queue moves on: a note may be half written.
    val verseSelectionState = remember { mutableStateOf<PlayerVerseSelection?>(null) }
    var verseSelection by verseSelectionState
    val repeatSeedState = remember(track.surah) { mutableStateOf<RepeatSeed?>(null) }
    var repeatSeed by repeatSeedState
    var playlistPick by remember { mutableStateOf<PlaylistPick?>(null) }
    var editedUpload by remember { mutableStateOf<UserUpload?>(null) }
    var detailsRevision by remember { mutableIntStateOf(0) }

    val surahId = track.surah
    val surahMeta = remember(surahId) { surahId?.let { id -> RustQuranMetadata.surahById(id) } }
    val uploadId = uploadIdOf(track.id)
    val details = rememberTrackDetails(track, detailsRevision)
    val trackText = rememberPlayerTrackText(track, details, strings)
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
    // A verse of the surah before must not be played or repeated in the next one.
    val isOfPlayingSurah: (PlayerVerseSelection) -> Boolean = { selection ->
        (selection.verseKey.surah == surahId).also { isPlaying ->
            if (!isPlaying) {
                Toast.makeText(context, strings.get("native:playFromHere.otherSurah"), Toast.LENGTH_SHORT).show()
            }
        }
    }
    val playFromVerse: (PlayerVerseSelection) -> Unit = { selection ->
        when {
            !isOfPlayingSurah(selection) -> Unit
            !followAlongSupported ->
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.FOLLOW_ALONG_INFO))
            !state.isFollowAlongAvailable -> {
                Toast.makeText(context, whyNotFromHere(state, strings), Toast.LENGTH_LONG).show()
                // Finds no timings, and so loads them again for the next try.
                if (state.verseTimingStatus == TimingLoadStatus.FAILED) actions.onSeekToAyah(selection.verseKey.ayah)
            }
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
                    )?.let {
                        isLoved = it
                        analyticsEvents?.favoriteToggled(surahId, reciterId.orEmpty(), isAdded = it)
                    }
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
            PlayerOption.EDIT_DETAILS -> editedUpload = details?.upload
            PlayerOption.DOWNLOAD -> handleDownload()
            PlayerOption.ADD_TO_COLLECTION ->
                if (surahId != null && reciterId != null) {
                    playlistPick = PlaylistPick(surahId, reciterId, track.rewayahId, uploadId != null, details?.upload)
                }
            PlayerOption.LOVE -> handleToggleLove()
            PlayerOption.SHARE -> shareRecording(context, strings, track, details, positionMs())
            PlayerOption.GO_TO_RECITER -> openReciter?.invoke()
            PlayerOption.ABOUT_SURAH ->
                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.ABOUT_SURAH))
            PlayerOption.OPEN_MUSHAF ->
                if (surahId != null) {
                    val ayah = state.activeVerseKey?.ayah
                    val openSurah = shell.openSurahInMushaf
                    if (ayah == null && openSurah != null) openSurah(surahId) else actions.onJumpToMushaf(surahId, ayah ?: 1)
                }
            PlayerOption.REPEAT -> {
                repeatSeed = null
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
    val controlsCardHeightState = remember { mutableStateOf(256.dp) }
    val controlsCardHeightDp by controlsCardHeightState
    val topScrimTotalHeight =
        topInset + BayaanDimens.PlayerHeaderTopInset + BayaanDimens.PlayerHeaderMinHeight + 20.dp
    val bottomFadeHeight = 28.dp
    val bottomSolidHeight = bottomInset + BayaanDimens.PlayerControlsBottom + controlsCardHeightDp
    val bottomScrimTotalHeight = bottomSolidHeight + bottomFadeHeight
    val dismissDrag = rememberPlayerDismissDrag(onDismiss)

    val controlsCardContent: @Composable () -> Unit = {
        PlayerControlsCard(
            state = state,
            positionMs = positionMs,
            actions = actions,
            isLoved = isLoved,
            handleToggleLove = handleToggleLove,
            canLove = canLove,
            openReciter = openReciter,
            numbering = numbering,
            ambientActive = ambientActive,
            followAlongSupported = followAlongSupported,
            prefs = prefs,
            overlayState = overlayState,
            pane = pane,
            language = language,
            repeatStudioActive = repeatStudioActive,
            repository = repository,
            repeatSeedState = repeatSeedState,
            handleFollowAlongPress = handleFollowAlongPress,
        )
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
                    onOpenInMushaf = { surah ->
                        shell.openSurahInMushaf?.invoke(surah) ?: actions.onJumpToMushaf(surah, 1)
                    },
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
                    onEditDetails = { editedUpload = details?.upload }.takeIf { details?.upload != null },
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
            // The text is scaled on a tablet too, unlike the cards around it.
            InterfaceDensity(panePadding) { currentPaneContent(it, allowImmersive) }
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
    val moreButton: @Composable () -> Unit = {
        PlayerMoreButton(
            onOptions = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.OPTIONS)) },
            menuExpanded = useTabletOptionsDropdown && overlay.sheet == PlayerSheet.OPTIONS,
            menuEntries = optionMenuEntries,
            onSelectOption = { id -> options.firstOrNull { it.id == id }?.let(handleSelectOption) },
            onDismissMenu = { overlay = overlay.reduce(PlayerOverlayEvent.CloseSheet) },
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

    // RN draws the player of a tablet in plain numbers, that of a phone scaled.
    val realTopInset = topInset.inWindowDp
    val realBottomInset = bottomInset.inWindowDp
    RealDensity(enabled = isTablet) {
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
            val isTwoColumn = maxWidth.inWindowDp >= TwoColumnMinWidth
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

            if (isTablet) {
                TabletPlayerLayout(
                    controls = TabletPlayerControls(
                        state = state,
                        positionMs = positionMs,
                        actions = actions,
                        track = track,
                        title = trackText.title,
                        artist = trackText.artist,
                        rewayah = rememberTrackRewayahLabel(track, details),
                        numbering = numbering,
                        language = language,
                        isLoved = isLoved,
                        onToggleLove = handleToggleLove.takeIf { canLove },
                        onOpenReciter = openReciter,
                        isRepeatStudioActive = repeatStudioActive,
                        isAmbientActive = ambientActive,
                        onSpeedPress = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SPEED)) },
                        onRepeatStudioPress = {
                            repeatSeed = null
                            overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.REPEAT_STUDIO))
                        },
                        onSleepTimerPress = {
                            overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SLEEP_TIMER))
                        },
                        onAmbientPress = { overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.AMBIENT)) },
                        isFollowAlongAvailable = followAlongSupported,
                        isFollowAlongActive = prefs.followAlongEnabled && overlay.followAlongLocked,
                        onFollowAlongPress = handleFollowAlongPress,
                        onDisplayOptionsPress = {
                            if (repository != null) {
                                overlay = overlay.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.DISPLAY_OPTIONS))
                            }
                        },
                        onClose = onDismiss,
                        moreButton = if (options.isEmpty()) null else moreButton,
                    ),
                    pane = pane,
                    dismissDrag = dismissDrag,
                    paneSwitcher = paneSwitcher,
                    noticePill = noticePill,
                    movablePane = movablePane,
                    topInset = realTopInset,
                    bottomInset = realBottomInset,
                )
            } else if (isTwoColumn) {
                PlayerTwoColumnLayout(
                    dismissDrag = dismissDrag,
                    headerCard = headerCard,
                    noticePill = noticePill,
                    controlsCardContent = controlsCardContent,
                    movablePane = movablePane,
                )
            } else {
                PlayerStackedLayout(
                    movablePane = movablePane,
                    topScrimTotalHeight = topScrimTotalHeight,
                    bottomSolidHeight = bottomSolidHeight,
                    allowImmersive = allowImmersive,
                    effectiveImmersive = effectiveImmersive,
                    bottomFadeHeight = bottomFadeHeight,
                    bottomScrimTotalHeight = bottomScrimTotalHeight,
                    headerCard = headerCard,
                    dismissDrag = dismissDrag,
                    noticePill = noticePill,
                    density = density,
                    controlsCardHeightState = controlsCardHeightState,
                    controlsCardContent = controlsCardContent,
                )
            }
        }
    }

    // 5. Audio Control Sheets (all 32dp Material 3 corners, 100% delegated to Rust via PlayerContract)
    PlayerControlSheets(
        overlayState = overlayState,
        state = state,
        actions = actions,
        language = language,
        surahId = surahId,
        repeatSeedState = repeatSeedState,
        track = track,
        prefs = prefs,
        useTabletOptionsDropdown = useTabletOptionsDropdown,
        uploadId = uploadId,
        trackText = trackText,
        surahMeta = surahMeta,
        strings = strings,
        options = options,
        download = download,
        isLoved = isLoved,
        handleSelectOption = handleSelectOption,
        repository = repository,
        isTablet = isTablet,
        shell = shell,
        onDismiss = onDismiss,
    )

    playlistPick?.let { pick ->
        if (!pick.isUpload) {
            PlaylistPickerDialog(
                surahId = pick.surahId,
                reciterId = pick.reciterId,
                rewayatId = pick.rewayatId,
                engine = engine,
                onDismiss = { playlistPick = null },
            )
        } else if (engine != null && pick.upload != null) {
            PlayerUploadPlaylistSheet(
                engine = engine,
                upload = pick.upload,
                onDismiss = { playlistPick = null },
            )
        }
    }
    editedUpload?.takeIf { engine != null }?.let { upload ->
        PlayerOrganizeUpload(
            engine = engine ?: return@let,
            upload = upload,
            onSaved = {
                editedUpload = null
                detailsRevision += 1
            },
            onDismiss = { editedUpload = null },
        )
    }

    // 6. Word Study / Verse Actions of the chosen row
    PlayerVerseSheet(
        verseSelectionState = verseSelectionState,
        overlayState = overlayState,
        repeatSeedState = repeatSeedState,
        repository = repository,
        trackRewayah = trackRewayah,
        surahMeta = surahMeta,
        prefs = prefs,
        bookmarkedVerseKeys = bookmarkedVerseKeys,
        highlightedByVerse = highlightedByVerse,
        playFromVerse = playFromVerse,
        isOfPlayingSurah = isOfPlayingSurah,
        actions = actions,
        followAlongSupported = followAlongSupported,
        shell = shell,
        onDismiss = onDismiss,
    )
}

/** The recording to add to a playlist, as it was when that was chosen. */
private data class PlaylistPick(
    val surahId: Int,
    val reciterId: String,
    val rewayatId: String?,
    val isUpload: Boolean,
    val upload: UserUpload?,
)

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

/** Why playback cannot start at a verse of this surah now (`getPlayFromHereTarget`). */
private fun whyNotFromHere(state: PlayerUiState, strings: BayaanStrings): String {
    val cannotStart = strings.get("native:playFromHere.unavailable")
    return when (state.verseTimingStatus) {
        TimingLoadStatus.LOADING ->
            "${strings.get("native:playFromHere.preparing")}: ${strings.get("reader:verseUnits.tryAgainShortly")}"
        TimingLoadStatus.FAILED -> "$cannotStart: ${strings.get("reader:playback.timestampsLoadFailed")}"
        TimingLoadStatus.NOT_COVERED -> "$cannotStart: ${strings.get("native:playFromHere.noTiming")}"
        TimingLoadStatus.READY -> "$cannotStart: ${strings.get("native:playFromHere.unmatched")}"
        TimingLoadStatus.IDLE -> strings.get("reader:playback.trackingUnavailable")
    }
}
