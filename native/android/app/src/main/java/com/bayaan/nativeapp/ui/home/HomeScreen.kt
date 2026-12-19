package com.bayaan.nativeapp.ui.home

import androidx.activity.compose.ReportDrawnWhen
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiActiveAdhkarSessionSummary
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiHomeCardActionId
import com.bayaan.core.ffi.FfiHomeCardOptionsInput
import com.bayaan.core.ffi.FfiHomeCardVariant
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiHomeRichFeed
import com.bayaan.core.ffi.FfiHomeRichShelf
import com.bayaan.core.ffi.FfiHomeShelfKind
import com.bayaan.core.ffi.FfiHomeShelfVariant
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiSurahMeshPalette
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.adhkar.RustAdhkarBackend
import com.bayaan.nativeapp.ui.adhkar.localizedAdhkarListTitle
import com.bayaan.nativeapp.ui.adhkar.stripAdhkarTrackPrefix
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.time.LocalDateTime
import java.util.UUID
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val PREF_RECITERS_VIEW_OPEN_COUNT = "home.reciters_view_open_count"
private const val BAYAAN_APP_NAME = "Bayaan"
private const val DEFAULT_RECENT_LIMIT = 20u

@Immutable
private data class HomePlaybackSlice(
    val activeSource: AudioSourceKind? = null,
    val isActivelyPlaying: Boolean = false,
    val currentTrack: AudioTrack? = null,
    val adhkarSession: FfiAdhkarSessionState? = null,
)

private fun PlayerUiState.toHomePlaybackSlice(): HomePlaybackSlice = HomePlaybackSlice(
    activeSource = activeSource,
    isActivelyPlaying = isActivelyPlaying,
    currentTrack = currentTrack,
    adhkarSession = adhkarSession,
)

private fun isHistoryEntryCurrentlyLoaded(
    entry: FfiListeningHistoryEntry,
    playback: HomePlaybackSlice?,
): Boolean {
    if (playback == null || playback.activeSource != AudioSourceKind.MAIN) return false
    val current = playback.currentTrack ?: return false
    if (current.source != AudioSourceKind.MAIN) return false
    if (entry.isUserUpload) {
        return entry.userRecitationId != null && current.id == "upload:${entry.userRecitationId}"
    }
    val entrySurah = entry.surahNumber?.toInt() ?: return false
    val sameReciter = current.reciterId == entry.reciterId
    val sameSurah = current.surah == entrySurah
    val sameRewayah = entry.rewayatId == null || current.rewayahId == null || current.rewayahId == entry.rewayatId
    return sameReciter && sameSurah && sameRewayah
}

@Immutable
private data class HomeActiveAdhkarCardState(
    val listId: String,
    val displayTitle: String,
    val dhikrId: String?,
    val currentIndex: Int,
    val totalItems: Int,
    val isPlaying: Boolean,
    val fromCoordinator: Boolean,
)

@Immutable
private data class HomeHydratedState(
    val feed: FfiHomeRichFeed? = null,
    val recitersById: Map<String, FfiCatalogReciter> = emptyMap(),
    val surahsById: Map<Int, FfiSurahMeta> = emptyMap(),
    val favoriteReciterIds: Set<String> = emptySet(),
    val uploadsById: Map<String, FfiUserUpload> = emptyMap(),
    val adhkarIllustrations: Map<String, FfiAdhkarIllustrationSet> = emptyMap(),
    val adhkarCategoriesById: Map<String, FfiAdhkarSuperCategory> = emptyMap(),
    val uploadMeshPalettes: Map<String, FfiSurahMeshPalette> = emptyMap(),
)

/**
 * Production Android Home Screen (`origin/develop` `app/(tabs)/(a.home)/index.tsx` +
 * `components/RecitersView.tsx` + `config/branding.js`):
 * - Hydrated 100% from shared Rust `BayaanEngine.buildRichHomeFeed(FfiLocalTimeContext, FfiHomeFeedOptions)`.
 * - Top `HomeHeroSection` (`BrowseAllHero` 150dp animated mosaic + `RandomRecitationHero`
 *   75dp `fw-ribbon` Bezier card via Rust `pickRandomRecitations`; stacked on phone, **2:1 hero
 *   row** on tablets `min(w, h) >= 600dp`).
 * - Renders **ALL 12 `branding.js` shelves** in exact Rust order (`continue-listening`,
 *   `new-to-quran`, `favorites`, `featured`, `adhkar`, `follow-along`, `playlists`, `exclusives`,
 *   `tajweed`, `memorization`, `rewayat`, `collection`) — ZERO Khatmah, ZERO Reminders, ZERO
 *   Onboarding banners, ZERO `SharedPreferences` domain stores!
 * - Shares the app-scoped [AdhkarSessionRuntime] coordinator with `AdhkarScreen` so persisted
 *   `"adhkar-session-v1"` sessions restore cleanly on cold launch, localize across EN/AR, and never
 *   collide with active Quran (`MAIN` / `MUSHAF`) playback.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun HomeScreen(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    @Suppress("UNUSED_PARAMETER") onOpenMushafPage: (Int) -> Unit,
    @Suppress("UNUSED_PARAMETER") onOpenVerse: (VerseKey) -> Unit,
    onOpenAdhkar: () -> Unit,
    onOpenSurahs: () -> Unit,
    modifier: Modifier = Modifier,
    onOpenReciters: () -> Unit = onOpenSurahs,
    onOpenCollection: () -> Unit = {},
    @Suppress("UNUSED_PARAMETER") onOpenSettings: (() -> Unit)? = null,
    onOpenReciter: (String) -> Unit = { _ -> onOpenReciters() },
    onOpenAdhkarCategory: (String?) -> Unit = { _ -> onOpenAdhkar() },
    onOpenAdhkarSession: ((listId: String, dhikrId: String?) -> Unit)? = null,
    onOpenPlaylist: (String) -> Unit = { _ -> onOpenCollection() },
    onOpenRewayah: (canonicalName: String) -> Unit = { _ -> onOpenReciters() },
    onOpenBrowseAll: () -> Unit = onOpenReciters,
    homeEngine: HomeFeedEngine? = null,
    clock: () -> LocalDateTime = { LocalDateTime.now() },
    sessionSeedOverride: Long? = null,
    animateHeroMosaic: Boolean = true,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val config = LocalConfiguration.current
    val lifecycleOwner = LocalLifecycleOwner.current

    var isScreenActive by remember(lifecycleOwner) {
        mutableStateOf(lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED))
    }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START, Lifecycle.Event.ON_RESUME -> isScreenActive = true
                Lifecycle.Event.ON_STOP -> isScreenActive = false
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    val engine = homeEngine ?: remember(context) { resolveHomeFeedEngine(context) }
    // Collect a narrow non-ticking playback slice so ~250ms positionMs ticks NEVER recompose
    // HomeScreen, HomeHeroSection, or the 11 non-recent shelves (`MAJOR-CS-03`).
    val playbackSliceFlow = remember(playerBridge) {
        playerBridge.uiState
            .map { it.toHomePlaybackSlice() }
            .distinctUntilChanged()
    }
    val initialPlaybackSlice = remember(playerBridge) {
        playerBridge.currentHomePlaybackSlice()
    }
    val playbackSlice by playbackSliceFlow.collectAsStateWithLifecycle(
        initialValue = initialPlaybackSlice,
    )
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()

    // Bind the shared app-scoped Adhkar playback coordinator so Home restores `"adhkar-session-v1"`
    // on cold launch and coordinates Play/Pause/Stop strictly on the Adhkar audio channel.
    val adhkarBackend = remember(engine) {
        (engine as? UniFfiHomeFeedEngine)?.let { RustAdhkarBackend { it.engine } }
    }
    val adhkarCoordinator = remember(adhkarBackend, playerBridge, ioDispatcher) {
        adhkarBackend?.let { backend ->
            AdhkarSessionRuntime.forBridge(
                playerBridge = playerBridge,
                backend = backend,
                ioDispatcher = ioDispatcher,
            )
        }
    }
    LaunchedEffect(adhkarCoordinator, isHydrated) {
        adhkarCoordinator?.hydrateSessionIfNeeded()
    }
    val coordinatorSessionFlow = remember(adhkarCoordinator) {
        adhkarCoordinator?.session ?: MutableStateFlow<FfiAdhkarPlaybackSession?>(null)
    }
    val coordinatorCategoriesFlow = remember(adhkarCoordinator) {
        adhkarCoordinator?.categoriesById ?: MutableStateFlow<Map<String, FfiAdhkarSuperCategory>>(emptyMap())
    }
    val coordinatorSession by coordinatorSessionFlow.collectAsStateWithLifecycle()
    val coordinatorCategories by coordinatorCategoriesFlow.collectAsStateWithLifecycle()

    val sessionSeed = remember(sessionSeedOverride) {
        sessionSeedOverride ?: (System.currentTimeMillis() / 1_000L)
    }

    var openCountLoaded by remember(engine) { mutableStateOf(false) }
    var openCount by remember(engine) { mutableIntStateOf(0) }
    var refreshRevision by remember { mutableIntStateOf(0) }
    var hydrated by remember { mutableStateOf(HomeHydratedState()) }
    var isRandomLoading by remember { mutableStateOf(false) }

    var activeCardOptions by remember { mutableStateOf<HomeCardOptionsRequest?>(null) }
    var showAdhkarSessionOptions by remember { mutableStateOf(false) }
    var addToPlaylistRequest by remember { mutableStateOf<HomeAddToPlaylistRequest?>(null) }
    var playlistPickerItems by remember { mutableStateOf<List<FfiUserPlaylist>>(emptyList()) }

    val allKnownAdhkarCategories = remember(coordinatorCategories, hydrated.adhkarCategoriesById) {
        if (coordinatorCategories.isNotEmpty()) {
            coordinatorCategories.values
        } else {
            hydrated.adhkarCategoriesById.values
        }
    }
    val savedAdhkarLabel = strings.get("home:adhkar.saved", fallback = "Saved")
    val isAdhkarSourceActive = playbackSlice.activeSource == AudioSourceKind.ADHKAR

    val activeAdhkarCard = remember(
        coordinatorSession,
        playbackSlice.adhkarSession,
        playbackSlice.activeSource,
        playbackSlice.isActivelyPlaying,
        allKnownAdhkarCategories,
        strings.isRtl,
        savedAdhkarLabel,
    ) {
        val coord = coordinatorSession
        if (coord != null && coord.items.isNotEmpty()) {
            val safeIdx = coord.index.toInt().coerceIn(0, coord.items.lastIndex)
            val cleanDhikrId = stripAdhkarTrackPrefix(coord.items[safeIdx].dhikrId)
            val localizedTitle = localizedAdhkarListTitle(
                listId = coord.listId,
                fallbackTitle = coord.listTitle,
                categories = allKnownAdhkarCategories,
                isRtl = strings.isRtl,
                savedLabel = savedAdhkarLabel,
            )
            val playing = isAdhkarSourceActive && (
                coord.status == FfiAdhkarPlaybackStatus.PLAYING ||
                    coord.status == FfiAdhkarPlaybackStatus.LOADING ||
                    playbackSlice.isActivelyPlaying
                )
            HomeActiveAdhkarCardState(
                listId = coord.listId,
                displayTitle = localizedTitle,
                dhikrId = cleanDhikrId,
                currentIndex = safeIdx,
                totalItems = coord.items.size,
                isPlaying = playing,
                fromCoordinator = true,
            )
        } else {
            val playerAdhkar = playbackSlice.adhkarSession
            playerAdhkar?.let { sess ->
                val cleanDhikrId = stripAdhkarTrackPrefix(sess.currentTrack?.id)
                val localizedTitle = localizedAdhkarListTitle(
                    listId = sess.categoryId,
                    fallbackTitle = sess.categoryTitle,
                    categories = allKnownAdhkarCategories,
                    isRtl = strings.isRtl,
                    savedLabel = savedAdhkarLabel,
                )
                HomeActiveAdhkarCardState(
                    listId = sess.categoryId,
                    displayTitle = localizedTitle,
                    dhikrId = cleanDhikrId,
                    currentIndex = sess.currentIndex.toInt(),
                    totalItems = sess.totalItems.toInt().coerceAtLeast(1),
                    isPlaying = isAdhkarSourceActive && playbackSlice.isActivelyPlaying,
                    fromCoordinator = false,
                )
            }
        }
    }

    val activeAdhkarSummary = remember(activeAdhkarCard) {
        activeAdhkarCard?.let { card ->
            FfiActiveAdhkarSessionSummary(
                listId = card.listId,
                listTitle = card.displayTitle,
                dhikrId = card.dhikrId.orEmpty(),
                currentIndex = card.currentIndex.coerceAtLeast(0).toUInt(),
                totalItems = card.totalItems.coerceAtLeast(1).toUInt(),
                isPlaying = card.isPlaying,
            )
        }
    }

    // Increment and persist `home.reciters_view_open_count` in Rust UserDb once per session.
    LaunchedEffect(engine) {
        if (engine == null) {
            openCountLoaded = true
            return@LaunchedEffect
        }
        val current = withContext(ioDispatcher) {
            val raw = runCatching { engine.getPreference(PREF_RECITERS_VIEW_OPEN_COUNT) }
                .getOrNull()
                ?.toIntOrNull()
                ?.coerceAtLeast(0)
                ?: 0
            if (sessionSeedOverride == null) {
                runCatching {
                    engine.setPreference(
                        key = PREF_RECITERS_VIEW_OPEN_COUNT,
                        value = (raw + 1).toString(),
                        updatedAtMs = System.currentTimeMillis(),
                    )
                }
            }
            raw
        }
        openCount = current
        openCountLoaded = true
    }

    // Refresh feed whenever Rust emits asset-hydration or user-data mutations.
    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            if (event is FfiEngineEvent.AssetsHydrated || event is FfiEngineEvent.UserDataChanged) {
                refreshRevision += 1
            }
        }
    }

    // Hydrate the complete Home feed strictly from Rust `buildRichHomeFeed`.
    LaunchedEffect(
        engine,
        openCountLoaded,
        openCount,
        isHydrated,
        refreshRevision,
        activeAdhkarSummary,
        playbackSlice.currentTrack?.id,
    ) {
        if (engine == null || !openCountLoaded) return@LaunchedEffect
        val timeCtx = localTimeContextOf(clock())
        val options = FfiHomeFeedOptions(
            sessionSeed = sessionSeed,
            recitersViewOpenCount = openCount.toUInt(),
            timestampsRegistryLoaded = true,
            activeAdhkarSession = activeAdhkarSummary,
            isAudioPlaying = playbackSlice.isActivelyPlaying,
            rowConfig = null,
            lastCompletedRecitation = null,
            customPinnedItems = emptyList(),
            recentLimit = DEFAULT_RECENT_LIMIT,
        )
        hydrated = withContext(ioDispatcher) {
            hydrateHomeStateFromRust(
                engine = engine,
                timeCtx = timeCtx,
                options = options,
                activeAdhkarCategoryId = activeAdhkarSummary?.listId,
            )
        }
    }

    val isTablet = TabletLayout.usesSidebar(config.screenWidthDp, config.screenHeightDp)
    val floatingChromeBottom = LocalFloatingChromeBottomPadding.current
    val navBarBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val bottomClearance = floatingChromeBottom + navBarBottom + 24.dp

    fun buildTrackForSurah(
        entry: FfiListeningHistoryEntry,
        reciter: FfiCatalogReciter?,
        surahNumber: Int,
        rewayahId: String?,
        durationMs: Long?,
    ): AudioTrack? {
        if (engine == null) return null
        val surahMeta = hydrated.surahsById[surahNumber]
        val surahTitle = localizedSurahTitle(surahMeta, surahNumber, strings)
        val reciterDisplay = when {
            reciter != null -> localizedReciterName(reciter, strings.isRtl)
            else -> entry.artistOverride?.takeIf { it.isNotBlank() } ?: entry.reciterId
        }
        val audioUrl = runCatching {
            engine.buildSurahAudioUrl(
                reciterId = entry.reciterId,
                rewayahId = rewayahId,
                surah = surahNumber.toUShort(),
            )
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: return null

        val stream = reciter?.rewayat?.firstOrNull { it.id == rewayahId }
            ?: reciter?.rewayat?.firstOrNull()
        val rewayahDisplay = stream?.let {
            localizedRewayahDisplayName(it.slug, it.displayName.ifBlank { it.rawName }, strings)
        }.orEmpty()

        return AudioTrack(
            id = "main:${entry.reciterId}:${rewayahId.orEmpty()}:$surahNumber",
            source = AudioSourceKind.MAIN,
            title = surahTitle,
            subtitle = rewayahDisplay,
            artist = reciterDisplay,
            url = audioUrl,
            artworkUrl = reciter?.imageUrl,
            durationMs = durationMs,
            surah = surahNumber,
            ayah = null,
            reciterId = entry.reciterId,
            rewayahId = rewayahId,
        )
    }

    fun buildTrackForRecent(
        entry: FfiListeningHistoryEntry,
        reciter: FfiCatalogReciter?,
    ): AudioTrack? {
        if (engine == null) return null
        val surahNum = entry.surahNumber?.toInt()
        val reciterDisplay = when {
            entry.isUserUpload -> entry.artistOverride?.takeIf { it.isNotBlank() }
                ?: strings.get("home:home.myRecitations", fallback = "My Recitations")
            reciter != null -> localizedReciterName(reciter, strings.isRtl)
            else -> entry.artistOverride?.takeIf { it.isNotBlank() } ?: entry.reciterId
        }

        if (entry.isUserUpload) {
            val upload = entry.userRecitationId?.let { hydrated.uploadsById[it] } ?: return null
            return AudioTrack(
                id = "upload:${upload.id}",
                source = AudioSourceKind.MAIN,
                title = entry.titleOverride?.takeIf { it.isNotBlank() }
                    ?: upload.title?.takeIf { it.isNotBlank() }
                    ?: upload.originalFilename,
                subtitle = reciterDisplay,
                artist = reciterDisplay,
                url = upload.localPath,
                localPath = upload.localPath,
                artworkUrl = null,
                durationMs = upload.durationMs?.toLong() ?: entry.durationMs.toLong().takeIf { it > 0L },
                surah = upload.surahNumber?.toInt() ?: surahNum,
                ayah = null,
                reciterId = upload.reciterId ?: entry.reciterId,
                rewayahId = entry.rewayatId,
            )
        }

        val resolvedSurah = surahNum ?: return null
        val resolvedRewayahId = entry.rewayatId ?: reciter?.rewayat?.firstOrNull()?.id
        return buildTrackForSurah(
            entry = entry,
            reciter = reciter,
            surahNumber = resolvedSurah,
            rewayahId = resolvedRewayahId,
            durationMs = entry.durationMs.toLong().takeIf { it > 0L },
        )
    }

    /**
     * Resumes a recently played entry matching `develop-ref/services/player/utils/resumeRecent.ts`:
     * for non-upload Quran recitations, builds the reciter's full rewayah surah queue rotated
     * starting at `entry.surahNumber` off-main, then seeks to the saved position.
     */
    fun resumeRecentEntry(entry: FfiListeningHistoryEntry, reciter: FfiCatalogReciter?) {
        if (engine == null) return
        scope.launch {
            val tracks = withContext(ioDispatcher) {
                if (entry.isUserUpload) {
                    listOfNotNull(buildTrackForRecent(entry, reciter))
                } else {
                    val resolvedSurah = entry.surahNumber?.toInt() ?: return@withContext emptyList()
                    val resolvedReciter = reciter ?: runCatching { engine.getReciter(entry.reciterId) }.getOrNull()
                    val stream = resolvedReciter?.rewayat?.firstOrNull { it.id == entry.rewayatId }
                        ?: resolvedReciter?.rewayat?.firstOrNull()
                    val resolvedRewayahId = entry.rewayatId ?: stream?.id
                    val availableSurahs = stream?.surahList
                        ?.map { it.toInt() }
                        ?.distinct()
                        ?.sorted()
                        .orEmpty()
                    val startIdx = availableSurahs.indexOf(resolvedSurah)
                    val orderedSurahs = if (startIdx >= 0 && availableSurahs.size > 1) {
                        availableSurahs.drop(startIdx) + availableSurahs.take(startIdx)
                    } else {
                        listOf(resolvedSurah)
                    }
                    orderedSurahs.mapNotNull { surahNum ->
                        buildTrackForSurah(
                            entry = entry,
                            reciter = resolvedReciter,
                            surahNumber = surahNum,
                            rewayahId = resolvedRewayahId,
                            durationMs = if (surahNum == resolvedSurah) {
                                entry.durationMs.toLong().takeIf { it > 0L }
                            } else {
                                null
                            },
                        )
                    }
                }
            }
            if (tracks.isEmpty()) return@launch
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = tracks,
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            val posMs = entry.positionMs.toLong()
            val durMs = entry.durationMs.toLong()
            if (posMs > 0L && (durMs <= 0L || posMs < durMs - 5_000L)) {
                playerBridge.dispatch(AudioCommand.SeekTo(posMs))
            }
        }
    }

    /** Strictly requires `AudioSourceKind.MAIN` so Mushaf/Adhkar playback never hijacks Continue Listening cards. */
    fun isEntryCurrentlyLoaded(entry: FfiListeningHistoryEntry): Boolean =
        isHistoryEntryCurrentlyLoaded(entry, playerBridge.uiState.value.toHomePlaybackSlice())

    fun openOptionsForRecent(entry: FfiListeningHistoryEntry, reciter: FfiCatalogReciter?) {
        if (engine == null) return
        scope.launch {
            val request = withContext(ioDispatcher) {
                val upload = entry.userRecitationId?.let { hydrated.uploadsById[it] }
                val effectiveReciterId = if (entry.isUserUpload) {
                    upload?.reciterId ?: entry.reciterId
                } else {
                    entry.reciterId
                }
                val effectiveSurah = if (entry.isUserUpload) {
                    upload?.surahNumber ?: entry.surahNumber
                } else {
                    entry.surahNumber
                }
                val surahMeta = effectiveSurah?.toInt()?.let { hydrated.surahsById[it] }
                val displaySurah = if (entry.isUserUpload) {
                    entry.titleOverride?.takeIf { it.isNotBlank() }
                        ?: upload?.title?.takeIf { it.isNotBlank() }
                        ?: localizedSurahTitle(surahMeta, effectiveSurah?.toInt(), strings)
                } else {
                    localizedSurahTitle(surahMeta, effectiveSurah?.toInt(), strings)
                }
                val displayReciter = when {
                    entry.isUserUpload -> entry.artistOverride?.takeIf { it.isNotBlank() }
                        ?: strings.get("home:home.myRecitations", fallback = "My Recitations")
                    reciter != null -> localizedReciterName(reciter, strings.isRtl)
                    else -> entry.artistOverride?.takeIf { it.isNotBlank() } ?: entry.reciterId
                }
                val isFav = effectiveReciterId in hydrated.favoriteReciterIds
                val isLoved = effectiveSurah?.let { s ->
                    runCatching {
                        engine.isLovedRecitation(
                            surahNumber = s,
                            reciterId = effectiveReciterId.takeIf { it.isNotBlank() },
                            rewayatId = entry.rewayatId,
                            userRecitationId = entry.userRecitationId,
                        )
                    }.getOrDefault(false)
                } ?: false

                HomeCardOptionsRequest(
                    input = FfiHomeCardOptionsInput(
                        reciterId = entry.reciterId,
                        reciterName = displayReciter,
                        surahId = entry.surahNumber,
                        surahName = displaySurah,
                        rewayatId = entry.rewayatId,
                        userRecitationId = entry.userRecitationId,
                        uploadResolved = upload != null,
                        uploadReciterId = upload?.reciterId,
                        uploadSurahId = upload?.surahNumber,
                        isFavoriteReciter = isFav,
                        isLoved = isLoved,
                        variant = FfiHomeCardVariant.RECENT,
                    ),
                    reciter = reciter,
                    historyEntry = entry,
                    displayReciterName = displayReciter,
                    displaySurahName = displaySurah,
                )
            }
            activeCardOptions = request
        }
    }

    fun openOptionsForReciter(reciter: FfiCatalogReciter) {
        val displayName = localizedReciterName(reciter, strings.isRtl)
        val isFav = reciter.id in hydrated.favoriteReciterIds
        activeCardOptions = HomeCardOptionsRequest(
            input = FfiHomeCardOptionsInput(
                reciterId = reciter.id,
                reciterName = displayName,
                surahId = null,
                surahName = null,
                rewayatId = reciter.rewayat.firstOrNull()?.id,
                userRecitationId = null,
                uploadResolved = false,
                uploadReciterId = null,
                uploadSurahId = null,
                isFavoriteReciter = isFav,
                isLoved = false,
                variant = FfiHomeCardVariant.RECITER,
            ),
            reciter = reciter,
            historyEntry = null,
            displayReciterName = displayName,
            displaySurahName = null,
        )
    }

    fun handleCardOptionAction(actionId: FfiHomeCardActionId, request: HomeCardOptionsRequest) {
        if (engine == null) return
        val entry = request.historyEntry
        val effectiveReciterId = request.input.uploadReciterId ?: request.input.reciterId
        val effectiveSurah = request.input.uploadSurahId ?: request.input.surahId
        when (actionId) {
            FfiHomeCardActionId.CONTINUE -> {
                if (entry != null) {
                    if (isEntryCurrentlyLoaded(entry)) {
                        if (!playerBridge.uiState.value.isActivelyPlaying) {
                            playerBridge.dispatch(AudioCommand.Play)
                        }
                    } else {
                        resumeRecentEntry(entry, request.reciter)
                    }
                }
            }
            FfiHomeCardActionId.QUEUE -> {
                if (entry != null) {
                    scope.launch {
                        val track = withContext(ioDispatcher) {
                            buildTrackForRecent(entry, request.reciter)
                        }
                        if (track != null) {
                            playerBridge.dispatch(
                                AudioCommand.AddToQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = listOf(track),
                                ),
                            )
                        }
                    }
                }
            }
            FfiHomeCardActionId.RECITER -> {
                if (effectiveReciterId.isNotBlank()) {
                    onOpenReciter(effectiveReciterId)
                }
            }
            FfiHomeCardActionId.FAVORITE -> {
                scope.launch {
                    withContext(ioDispatcher) {
                        runCatching {
                            engine.toggleFavoriteReciter(
                                reciterId = effectiveReciterId,
                                rewayatId = request.input.rewayatId,
                                nowMs = System.currentTimeMillis(),
                            )
                        }
                    }
                    refreshRevision += 1
                }
            }
            FfiHomeCardActionId.LOVE -> {
                val surahNum = effectiveSurah ?: return
                scope.launch {
                    withContext(ioDispatcher) {
                        runCatching {
                            engine.toggleLovedRecitation(
                                surahNumber = surahNum,
                                reciterId = effectiveReciterId.takeIf { it.isNotBlank() },
                                rewayatId = request.input.rewayatId,
                                userRecitationId = request.input.userRecitationId,
                                nowMs = System.currentTimeMillis(),
                            )
                        }
                    }
                    refreshRevision += 1
                }
            }
            FfiHomeCardActionId.COLLECTION -> {
                val surahNum = effectiveSurah?.toInt() ?: return
                scope.launch {
                    playlistPickerItems = withContext(ioDispatcher) {
                        runCatching { engine.listPlaylists() }.getOrDefault(emptyList())
                    }
                    addToPlaylistRequest = HomeAddToPlaylistRequest(
                        surahNumber = surahNum,
                        reciterId = effectiveReciterId,
                        rewayatId = request.input.rewayatId,
                        userRecitationId = request.input.userRecitationId,
                        displayTitle = request.displaySurahName ?: request.displayReciterName,
                    )
                }
            }
            FfiHomeCardActionId.SHARE -> {
                val slug = request.reciter?.slug?.takeIf { it.isNotBlank() } ?: effectiveReciterId
                val surahNum = effectiveSurah
                val (message, url) = if (surahNum != null && request.displaySurahName != null) {
                    val msg = strings.format(
                        key = "sheets:homeCardOptions.shareRecitation",
                        params = mapOf(
                            "reciter" to request.displayReciterName,
                            "surah" to request.displaySurahName,
                            "appName" to BAYAAN_APP_NAME,
                        ),
                        fallback = "Listen to ${request.displayReciterName} reciting ${request.displaySurahName} on $BAYAAN_APP_NAME",
                    )
                    val shareUrl = engine.shareRecitationUrl(
                        reciterSlug = slug,
                        surahNum = surahNum,
                        rewayahId = request.input.rewayatId,
                        timestampSec = null,
                    )
                    msg to shareUrl
                } else {
                    val msg = strings.format(
                        key = "sheets:homeCardOptions.shareReciter",
                        params = mapOf(
                            "reciter" to request.displayReciterName,
                            "appName" to BAYAAN_APP_NAME,
                        ),
                        fallback = "Listen to ${request.displayReciterName} on $BAYAAN_APP_NAME",
                    )
                    msg to engine.shareReciterUrl(slug)
                }
                shareHomeItemViaAndroidIntent(context = context, message = message, url = url)
            }
            FfiHomeCardActionId.REMOVE -> {
                val entryId = entry?.id ?: return
                scope.launch {
                    withContext(ioDispatcher) {
                        runCatching { engine.removeListeningHistoryEntry(entryId) }
                    }
                    refreshRevision += 1
                }
            }
        }
    }

    fun triggerRandomRecitation(picksCount: UInt) {
        if (engine == null || isRandomLoading) return
        scope.launch {
            isRandomLoading = true
            try {
                val tracks = withContext(ioDispatcher) {
                    val picks = runCatching {
                        engine.pickRandomRecitations(
                            count = picksCount.coerceAtLeast(15u),
                            seed = System.currentTimeMillis(),
                        )
                    }.getOrDefault(emptyList())

                    picks.mapNotNull { pick ->
                        val url = runCatching {
                            engine.buildSurahAudioUrl(
                                reciterId = pick.reciterId,
                                rewayahId = pick.rewayatId,
                                surah = pick.surahId,
                            )
                        }.getOrNull()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null

                        val reciter = hydrated.recitersById[pick.reciterId]
                            ?: runCatching { engine.getReciter(pick.reciterId) }.getOrNull()
                        val surahMeta = hydrated.surahsById[pick.surahId.toInt()]
                        val surahTitle = localizedSurahTitle(surahMeta, pick.surahId.toInt(), strings)
                        val reciterDisplay = reciter?.let { localizedReciterName(it, strings.isRtl) }
                            ?: pick.reciterName
                        val rewayahStream = reciter?.rewayat?.firstOrNull { it.id == pick.rewayatId }
                        val rewayahDisplay = rewayahStream?.let {
                            localizedRewayahDisplayName(it.slug, it.displayName.ifBlank { it.rawName }, strings)
                        }.orEmpty()

                        AudioTrack(
                            id = "random:${pick.reciterId}:${pick.rewayatId}:${pick.surahId}",
                            source = AudioSourceKind.MAIN,
                            title = surahTitle,
                            subtitle = rewayahDisplay,
                            artist = reciterDisplay,
                            url = url,
                            artworkUrl = reciter?.imageUrl,
                            surah = pick.surahId.toInt(),
                            reciterId = pick.reciterId,
                            rewayahId = pick.rewayatId,
                        )
                    }
                }

                if (tracks.isNotEmpty()) {
                    playerBridge.dispatch(
                        AudioCommand.LoadQueue(
                            source = AudioSourceKind.MAIN,
                            tracks = tracks,
                            startIndex = 0,
                            autoPlay = true,
                        ),
                    )
                }
            } finally {
                isRandomLoading = false
            }
        }
    }

    // Signal Android TTFD (`StartupTimingMetric.timeToFullDisplayMs`) once Rust feed hydrates.
    ReportDrawnWhen { hydrated.feed != null }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding()
            .semantics { testTagsAsResourceId = true }
            .testTag("home_screen_root"),
    ) {
        val paneWidthDp = maxWidth.value.toInt().coerceAtLeast(320)
        val spacing = HomePageSpacing.forWidth(paneWidthDp)
        val tabletLayout = remember(isTablet, paneWidthDp, engine) {
            if (isTablet && engine != null) {
                engine.computeIpadShelfLayout(paneWidthDp.toDouble())
            } else {
                null
            }
        }
        val itemGap = if (isTablet) 12.dp else 8.dp
        val feed = hydrated.feed
        val visibleShelves = remember(feed) {
            feed?.shelves?.filter { it.isVisible }.orEmpty()
        }

        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .testTag("home_shelf_list"),
            contentPadding = PaddingValues(
                top = spacing.topPadding,
                bottom = bottomClearance,
            ),
        ) {
            if (feed != null) {
                item(key = "home_hero_section") {
                    HomeHeroSection(
                        browseAllHero = feed.heroCards.browseAllHero,
                        randomHero = feed.heroCards.randomRecitationHero,
                        sessionSeed = feed.sessionSeed,
                        isTablet = isTablet,
                        isScreenActive = isScreenActive,
                        isRandomLoading = isRandomLoading,
                        horizontalPadding = spacing.horizontalPadding,
                        animateMosaic = animateHeroMosaic,
                        onBrowseAllPress = onOpenBrowseAll,
                        onRandomRecitationPress = {
                            triggerRandomRecitation(feed.heroCards.randomRecitationHero.picksCount)
                        },
                    )
                }

                items(
                    items = visibleShelves,
                    key = { shelf -> shelf.id },
                ) { shelf ->
                    val isRecentShelf = shelf.variant == FfiHomeShelfVariant.RECENT
                    HomeShelfRow(
                        shelf = shelf,
                        engine = engine,
                        hydrated = hydrated,
                        recentPlayerBridge = if (isRecentShelf) playerBridge else null,
                        recentPlaybackSlice = if (isRecentShelf) playbackSlice else null,
                        strings = strings,
                        isTablet = isTablet,
                        isScreenActive = isScreenActive,
                        horizontalPadding = spacing.horizontalPadding,
                        itemGap = itemGap,
                        tabletLayout = tabletLayout,
                        animate = animateHeroMosaic,
                        activeAdhkarCard = if (isRecentShelf && shelf.showAdhkarSessionTile) activeAdhkarCard else null,
                        onClearRecents = {
                            if (engine != null) {
                                scope.launch {
                                    withContext(ioDispatcher) {
                                        runCatching { engine.clearListeningHistory() }
                                    }
                                    refreshRevision += 1
                                }
                            }
                        },
                        onSeeMoreAdhkar = { onOpenAdhkarCategory(null) },
                        onOpenAdhkarSession = {
                            val card = activeAdhkarCard
                            if (card != null) {
                                if (onOpenAdhkarSession != null) {
                                    onOpenAdhkarSession(card.listId, card.dhikrId)
                                } else {
                                    onOpenAdhkarCategory(card.listId)
                                }
                            }
                        },
                        onToggleAdhkarPlayPause = {
                            val card = activeAdhkarCard
                            if (card != null) {
                                if (card.fromCoordinator && adhkarCoordinator != null) {
                                    adhkarCoordinator.toggleSessionPlayback(
                                        artistLabel = strings.termAdhkar,
                                        localizedListTitle = card.displayTitle,
                                    )
                                } else if (playerBridge.uiState.value.activeSource == AudioSourceKind.ADHKAR) {
                                    playerBridge.dispatch(AudioCommand.TogglePlayPause)
                                }
                            }
                        },
                        onLongPressAdhkarSession = { showAdhkarSessionOptions = true },
                        onRecentPlayToggle = { entry, reciter ->
                            if (isEntryCurrentlyLoaded(entry)) {
                                playerBridge.dispatch(AudioCommand.TogglePlayPause)
                            } else {
                                resumeRecentEntry(entry, reciter)
                            }
                        },
                        onRecentOpenReciter = { entry -> onOpenReciter(entry.reciterId) },
                        onRecentLongPress = ::openOptionsForRecent,
                        onReciterPress = { reciter -> onOpenReciter(reciter.id) },
                        onReciterLongPress = ::openOptionsForReciter,
                        onAdhkarCategoryPress = { category -> onOpenAdhkarCategory(category.id) },
                        onPlaylistPress = { playlist -> onOpenPlaylist(playlist.id) },
                        onRewayahPress = { rewayah -> onOpenRewayah(rewayah.canonicalName) },
                    )
                }
            }
        }
    }

    // ── Modals & Sheets ──────────────────────────────────────────────────────

    val pendingCardOptions = activeCardOptions
    if (pendingCardOptions != null && engine != null) {
        val plan = remember(pendingCardOptions, engine) {
            engine.resolveHomeCardOptions(pendingCardOptions.input)
        }
        HomeCardOptionsSheet(
            plan = plan,
            request = pendingCardOptions,
            isTablet = isTablet,
            onAction = { actionId -> handleCardOptionAction(actionId, pendingCardOptions) },
            onDismiss = { activeCardOptions = null },
        )
    }

    val currentAdhkarCard = activeAdhkarCard
    if (showAdhkarSessionOptions && currentAdhkarCard != null) {
        val positionSubtitle = strings.format(
            key = "home:adhkar.dhikrPosition",
            params = mapOf(
                "current" to strings.formatNumber((currentAdhkarCard.currentIndex + 1).coerceIn(1, currentAdhkarCard.totalItems)),
                "total" to strings.formatNumber(currentAdhkarCard.totalItems.coerceAtLeast(1)),
            ),
            fallback = "Dhikr ${currentAdhkarCard.currentIndex + 1} of ${currentAdhkarCard.totalItems}",
        )
        AdhkarSessionOptionsSheet(
            displayTitle = currentAdhkarCard.displayTitle,
            positionSubtitle = positionSubtitle,
            isTablet = isTablet,
            onStopSession = {
                if (currentAdhkarCard.fromCoordinator && adhkarCoordinator != null) {
                    adhkarCoordinator.stopSession()
                } else if (playerBridge.uiState.value.activeSource == AudioSourceKind.ADHKAR) {
                    playerBridge.dispatch(AudioCommand.Stop)
                }
                refreshRevision += 1
            },
            onDismiss = { showAdhkarSessionOptions = false },
        )
    }

    val pendingPlaylistReq = addToPlaylistRequest
    if (pendingPlaylistReq != null && engine != null) {
        HomeAddToPlaylistSheet(
            request = pendingPlaylistReq,
            playlists = playlistPickerItems,
            isTablet = isTablet,
            onSelectPlaylist = { playlist ->
                scope.launch {
                    withContext(ioDispatcher) {
                        val existingCount = runCatching {
                            engine.listPlaylistTracks(playlist.id).size
                        }.getOrDefault(playlist.itemCount.toInt())
                        val nowMs = System.currentTimeMillis()
                        runCatching {
                            engine.addPlaylistTrackDedup(
                                track = FfiPlaylistTrack(
                                    id = UUID.randomUUID().toString(),
                                    playlistId = playlist.id,
                                    surahNumber = pendingPlaylistReq.surahNumber.toUShort(),
                                    reciterId = pendingPlaylistReq.reciterId,
                                    rewayatId = pendingPlaylistReq.rewayatId,
                                    userRecitationId = pendingPlaylistReq.userRecitationId,
                                    orderIndex = existingCount.toUInt(),
                                    addedAtMs = nowMs,
                                ),
                                nowMs = nowMs,
                            )
                        }
                    }
                    refreshRevision += 1
                }
            },
            onCreatePlaylist = { rawName ->
                val result = withContext(ioDispatcher) {
                    val validated = runCatching { engine.validatePlaylistName(rawName) }
                    validated.fold(
                        onSuccess = { cleanName ->
                            val nowMs = System.currentTimeMillis()
                            val color = engine.pickNextPlaylistColor(playlistPickerItems.map { it.color })
                            val created = FfiUserPlaylist(
                                id = UUID.randomUUID().toString(),
                                name = cleanName,
                                description = null,
                                color = color,
                                createdAtMs = nowMs,
                                updatedAtMs = nowMs,
                                itemCount = 0u,
                            )
                            runCatching { engine.createPlaylist(created) }
                                .fold(
                                    onSuccess = {
                                        val refreshed = runCatching { engine.listPlaylists() }
                                            .getOrDefault(playlistPickerItems + created)
                                        refreshed to null
                                    },
                                    onFailure = {
                                        null to strings.get(
                                            "sheets:selectPlaylist.createFailed",
                                            fallback = "Failed to create playlist",
                                        )
                                    },
                                )
                        },
                        onFailure = {
                            null to strings.get(
                                "sheets:selectPlaylist.createFailed",
                                fallback = "Failed to create playlist",
                            )
                        },
                    )
                }
                result.first?.let { refreshedList ->
                    playlistPickerItems = refreshedList
                    refreshRevision += 1
                }
                result.second
            },
            onDismiss = { addToPlaylistRequest = null },
        )
    }
}

@Composable
private fun HomeShelfRow(
    shelf: FfiHomeRichShelf,
    engine: HomeFeedEngine?,
    hydrated: HomeHydratedState,
    recentPlayerBridge: PlayerBridge?,
    recentPlaybackSlice: HomePlaybackSlice?,
    strings: BayaanStrings,
    isTablet: Boolean,
    isScreenActive: Boolean,
    horizontalPadding: androidx.compose.ui.unit.Dp,
    itemGap: androidx.compose.ui.unit.Dp,
    tabletLayout: com.bayaan.core.ffi.FfiIpadShelfLayout?,
    animate: Boolean,
    activeAdhkarCard: HomeActiveAdhkarCardState?,
    onClearRecents: () -> Unit,
    onSeeMoreAdhkar: () -> Unit,
    onOpenAdhkarSession: () -> Unit,
    onToggleAdhkarPlayPause: () -> Unit,
    onLongPressAdhkarSession: () -> Unit,
    onRecentPlayToggle: (FfiListeningHistoryEntry, FfiCatalogReciter?) -> Unit,
    onRecentOpenReciter: (FfiListeningHistoryEntry) -> Unit,
    onRecentLongPress: (FfiListeningHistoryEntry, FfiCatalogReciter?) -> Unit,
    onReciterPress: (FfiCatalogReciter) -> Unit,
    onReciterLongPress: (FfiCatalogReciter) -> Unit,
    onAdhkarCategoryPress: (FfiAdhkarSuperCategory) -> Unit,
    onPlaylistPress: (FfiUserPlaylist) -> Unit,
    onRewayahPress: (com.bayaan.core.ffi.FfiHomeRewayahCard) -> Unit,
) {
    val shelfTitle = resolveHomeI18nKey(shelf.titleI18nKey, strings, shelf.titleEn)
    val action = shelf.headerAction
    val actionLabel = action?.let { resolveHomeI18nKey(it.labelI18nKey, strings, it.labelEn) }
    val onActionClick: (() -> Unit)? = when {
        action == null -> null
        shelf.kind == FfiHomeShelfKind.CONTINUE_LISTENING -> onClearRecents
        shelf.kind == FfiHomeShelfKind.ADHKAR -> onSeeMoreAdhkar
        else -> null
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("home_shelf_${shelf.id}"),
    ) {
        HomeShelfHeader(
            title = shelfTitle,
            isTablet = isTablet,
            horizontalPadding = horizontalPadding,
            actionLabel = actionLabel,
            onActionClick = onActionClick,
        )

        LazyRow(
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(horizontal = horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(itemGap),
        ) {
            when (shelf.variant) {
                FfiHomeShelfVariant.RECENT -> {
                    if (shelf.showAdhkarSessionTile && activeAdhkarCard != null) {
                        item(key = "adhkar_session_${activeAdhkarCard.listId}") {
                            HomeAdhkarSessionCard(
                                listId = activeAdhkarCard.listId,
                                displayTitle = activeAdhkarCard.displayTitle,
                                currentIndex = activeAdhkarCard.currentIndex,
                                totalItems = activeAdhkarCard.totalItems,
                                illustration = hydrated.adhkarIllustrations[activeAdhkarCard.listId],
                                isPlaying = activeAdhkarCard.isPlaying,
                                isScreenActive = isScreenActive,
                                animate = animate,
                                tabletLayout = tabletLayout,
                                onOpenSession = onOpenAdhkarSession,
                                onTogglePlayPause = onToggleAdhkarPlayPause,
                                onLongPress = onLongPressAdhkarSession,
                            )
                        }
                    }

                    items(
                        items = shelf.listeningHistory,
                        key = { it.id },
                    ) { entry ->
                        val reciter = hydrated.recitersById[entry.reciterId]
                        val surahMeta = entry.surahNumber?.toInt()?.let { hydrated.surahsById[it] }
                        val surahTitle = localizedSurahTitle(surahMeta, entry.surahNumber?.toInt(), strings)
                        val isCurrent = isHistoryEntryCurrentlyLoaded(entry, recentPlaybackSlice)
                        val isPlaying = isCurrent && (recentPlaybackSlice?.isActivelyPlaying == true)
                        val meshPalette = if (entry.isUserUpload) {
                            hydrated.uploadMeshPalettes[entry.userRecitationId ?: entry.id]
                        } else {
                            null
                        }

                        HomeRecentReciterShelfItem(
                            entry = entry,
                            reciter = reciter,
                            uploadMeshPalette = meshPalette,
                            surahTitle = surahTitle,
                            engine = engine,
                            strings = strings,
                            isCurrent = isCurrent,
                            isPlaying = isPlaying,
                            playerBridge = if (isCurrent) recentPlayerBridge else null,
                            isScreenActive = isScreenActive,
                            animate = animate,
                            tabletLayout = tabletLayout,
                            onPress = { onRecentPlayToggle(entry, reciter) },
                            onArtworkPress = if (!entry.isUserUpload) {
                                { onRecentOpenReciter(entry) }
                            } else {
                                null
                            },
                            onLongPress = { onRecentLongPress(entry, reciter) },
                        )
                    }
                }

                FfiHomeShelfVariant.DEFAULT,
                FfiHomeShelfVariant.FEATURED,
                -> {
                    val isFeatured = shelf.variant == FfiHomeShelfVariant.FEATURED
                    val showFollowAlong = shelf.kind == FfiHomeShelfKind.FOLLOW_ALONG
                    items(
                        items = shelf.reciters,
                        key = { "${shelf.id}_${it.id}" },
                    ) { reciter ->
                        HomeBrowseReciterCard(
                            reciter = reciter,
                            isFeatured = isFeatured,
                            tabletLayout = tabletLayout,
                            onPress = { onReciterPress(reciter) },
                            onLongPress = { onReciterLongPress(reciter) },
                            showFollowAlong = showFollowAlong,
                        )
                    }
                }

                FfiHomeShelfVariant.CIRCULAR -> {
                    items(
                        items = shelf.reciters,
                        key = { "${shelf.id}_${it.id}" },
                    ) { reciter ->
                        HomeCircularReciterCard(
                            reciter = reciter,
                            tabletLayout = tabletLayout,
                            onPress = { onReciterPress(reciter) },
                            onLongPress = { onReciterLongPress(reciter) },
                        )
                    }
                }

                FfiHomeShelfVariant.ADHKAR_HORIZONTAL -> {
                    items(
                        items = shelf.adhkarCategories,
                        key = { it.id },
                    ) { category ->
                        HomeAdhkarBentoCard(
                            category = category,
                            illustration = hydrated.adhkarIllustrations[category.id],
                            tabletLayout = tabletLayout,
                            onPress = { onAdhkarCategoryPress(category) },
                        )
                    }
                }

                FfiHomeShelfVariant.PLAYLIST -> {
                    items(
                        items = shelf.userPlaylists,
                        key = { it.id },
                    ) { playlist ->
                        HomePlaylistCard(
                            playlist = playlist,
                            tabletLayout = tabletLayout,
                            onPress = { onPlaylistPress(playlist) },
                        )
                    }
                }

                FfiHomeShelfVariant.REWAYAT -> {
                    items(
                        items = shelf.rewayat,
                        key = { it.slug },
                    ) { rewayah ->
                        HomeRewayatCard(
                            rewayah = rewayah,
                            tabletLayout = tabletLayout,
                            onPress = { onRewayahPress(rewayah) },
                        )
                    }
                }
            }
        }

        Spacer(modifier = Modifier.height(24.dp))
    }
}

/**
 * Isolates live ~250 ms `positionMs`/`durationMs` progress collection strictly to the single
 * currently-playing Continue Listening card so neither `HomeScreen` nor any sibling shelf/card
 * recomposes on playback ticks (`MAJOR-CS-03`).
 */
@Composable
private fun HomeRecentReciterShelfItem(
    entry: FfiListeningHistoryEntry,
    reciter: FfiCatalogReciter?,
    uploadMeshPalette: FfiSurahMeshPalette?,
    surahTitle: String,
    engine: HomeFeedEngine?,
    strings: BayaanStrings,
    isCurrent: Boolean,
    isPlaying: Boolean,
    playerBridge: PlayerBridge?,
    isScreenActive: Boolean,
    animate: Boolean,
    tabletLayout: com.bayaan.core.ffi.FfiIpadShelfLayout?,
    onPress: () -> Unit,
    onArtworkPress: (() -> Unit)?,
    onLongPress: () -> Unit,
) {
    val liveTiming = if (isCurrent && playerBridge != null) {
        val timingFlow = remember(playerBridge) {
            playerBridge.uiState
                .map { it.positionMs to it.durationMs }
                .distinctUntilChanged()
        }
        val initial = remember(playerBridge) {
            playerBridge.currentPlaybackTiming()
        }
        timingFlow.collectAsStateWithLifecycle(initialValue = initial).value
    } else {
        null
    }

    val liveDurationMs = if (liveTiming != null && liveTiming.second > 0L) {
        liveTiming.second
    } else {
        entry.durationMs.toLong()
    }
    val livePositionMs = if (liveTiming != null && liveTiming.second > 0L) {
        liveTiming.first.coerceIn(0L, liveDurationMs)
    } else {
        entry.positionMs.toLong()
    }
    val durSec = liveDurationMs.toDouble() / 1_000.0
    val posSec = livePositionMs.toDouble() / 1_000.0
    val remSec = (durSec - posSec).coerceAtLeast(0.0)
    val rustRemaining = engine?.formatRemainingTime(remSec, durSec) ?: "—"
    val remainingLabel = localizeRemainingTime(rustRemaining, strings)
    val progress = if (durSec > 0.0) (posSec / durSec).toFloat().coerceIn(0f, 1f) else 0f

    HomeRecentReciterCard(
        entry = entry,
        reciter = reciter,
        uploadMeshPalette = uploadMeshPalette,
        surahName = surahTitle,
        remainingLabel = remainingLabel,
        progressFraction = progress,
        isCurrentTrack = isCurrent,
        isPlaying = isPlaying,
        isScreenActive = isScreenActive,
        animate = animate,
        tabletLayout = tabletLayout,
        onPress = onPress,
        onArtworkPress = onArtworkPress,
        onLongPress = onLongPress,
    )
}

private fun hydrateHomeStateFromRust(
    engine: HomeFeedEngine,
    timeCtx: com.bayaan.core.ffi.FfiLocalTimeContext,
    options: FfiHomeFeedOptions,
    activeAdhkarCategoryId: String?,
): HomeHydratedState {
    val feed = runCatching { engine.buildRichHomeFeed(timeCtx, options) }.getOrNull()
        ?: return HomeHydratedState()

    val reciters = HashMap<String, FfiCatalogReciter>()
    val illustrations = HashMap<String, FfiAdhkarIllustrationSet>()
    val adhkarCategories = HashMap<String, FfiAdhkarSuperCategory>()
    val uploadPalettes = HashMap<String, FfiSurahMeshPalette>()

    for (shelf in feed.shelves) {
        for (r in shelf.reciters) {
            reciters[r.id] = r
        }
        for (hist in shelf.listeningHistory) {
            if (!hist.isUserUpload && !reciters.containsKey(hist.reciterId)) {
                runCatching { engine.getReciter(hist.reciterId) }.getOrNull()?.let { reciters[it.id] = it }
            }
            if (hist.isUserUpload) {
                val key = hist.userRecitationId ?: hist.id
                uploadPalettes[key] = engine.meshPaletteForKey(key)
            }
        }
        for (cat in shelf.adhkarCategories) {
            adhkarCategories[cat.id] = cat
            engine.adhkarIllustrationForSuperCategory(cat.id)?.let { illustrations[cat.id] = it }
        }
    }

    if (!activeAdhkarCategoryId.isNullOrBlank() && !illustrations.containsKey(activeAdhkarCategoryId)) {
        engine.adhkarIllustrationForSuperCategory(activeAdhkarCategoryId)
            ?.let { illustrations[activeAdhkarCategoryId] = it }
    }

    val surahs = runCatching { engine.surahs() }
        .getOrDefault(emptyList())
        .associateBy { it.id.toInt() }
    val favIds = runCatching { engine.listFavoriteReciters() }
        .getOrDefault(emptyList())
        .map { it.reciterId }
        .toSet()
    val uploads = runCatching { engine.listUserUploads() }
        .getOrDefault(emptyList())
        .associateBy { it.id }

    return HomeHydratedState(
        feed = feed,
        recitersById = reciters,
        surahsById = surahs,
        favoriteReciterIds = favIds,
        uploadsById = uploads,
        adhkarIllustrations = illustrations,
        adhkarCategoriesById = adhkarCategories,
        uploadMeshPalettes = uploadPalettes,
    )
}

private fun PlayerBridge.currentHomePlaybackSlice(): HomePlaybackSlice =
    uiState.value.toHomePlaybackSlice()

private fun PlayerBridge.currentPlaybackTiming(): Pair<Long, Long> {
    val s = uiState.value
    return s.positionMs to s.durationMs
}

private fun localizedSurahTitle(
    surah: FfiSurahMeta?,
    surahId: Int?,
    strings: BayaanStrings,
): String = when {
    surah != null -> if (strings.isRtl && surah.nameArabic.isNotBlank()) surah.nameArabic else surah.name
    surahId != null -> strings.format(
        key = "common:labels.surahNumber",
        params = mapOf("number" to strings.formatNumber(surahId)),
        fallback = "Surah $surahId",
    )
    else -> ""
}
