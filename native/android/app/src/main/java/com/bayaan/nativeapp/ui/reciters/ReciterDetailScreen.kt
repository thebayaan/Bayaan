package com.bayaan.nativeapp.ui.reciters

import android.content.ActivityNotFoundException
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animate
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.analytics.ReportPageOpened
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.ChoiceWrites
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.surahCardColumns
import com.bayaan.nativeapp.ui.components.tabletPageMarginDp
import com.bayaan.nativeapp.ui.player.collectStateWithoutPlace
import com.bayaan.nativeapp.ui.resilience.NetworkStatusMonitor
import com.bayaan.nativeapp.ui.surahs.JuzStickyHeader
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.ui.theme.currentUiScale
import com.bayaan.nativeapp.ui.theme.inWindowDp
import com.bayaan.nativeapp.ui.theme.windowDp
import com.bayaan.nativeapp.ui.uploads.ImportResult
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadImporter
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal const val PREF_RECITER_VIEW_MODE = "reciterProfileViewMode"
internal const val PREF_RECITER_SORT_OPTION = "reciterProfileSortOption"
private const val UNEXPECTED_ERROR_KEY = "content:errors.unexpected"
private const val PROFILE_TABLET_MIN_DP = 600
private const val PROFILE_TABLE_MIN_DP = 720
private const val PROFILE_PINNED_HERO_WIDTH_DP = 448
private const val PROFILE_SPLIT_MIN_DP = PROFILE_PINNED_HERO_WIDTH_DP + PROFILE_TABLE_MIN_DP // 1168dp

/**
 * Production Reciter Profile screen matching `develop-ref/components/reciter-profile/ReciterProfile.tsx`
 * (`B-01`, `B-02`, `M-04`, `M-06`, `m-01`, `m-03`, `A5B-V01`, `A5B-V03`, `A5B-V04`, `A5B-V07`,
 * `A5B-V08`, `A5B-V09`, `A5B-V12`):
 * - Top bar with auto-mirrored `24dp` `arrow-left`, trailing `Share` + `Search` (`16dp` gap) that
 *   toggles on-demand Surah search (hidden by default!).
 * - Phone flat solid `ReciterHeader` (`20dp` horizontal padding, `48dp` squircle portrait, `12sp`
 *   SemiBold meta, `32sp` ExtraBold title, `50dp` Play All CTA, `8dp` gap, `12dp`-radius secondary
 *   outlined buttons with `1dp text@16%` border & `13sp Bold` text).
 * - Tablet start-aligned `TabletReciterHero` (NO vertical split divider, `22dp` pill Play All &
 *   `1.5dp` Shuffle, borderless `44dp` `text@6%` circular Favorite/Download).
 * - Forced-LTR `RewayatTabBar` with localized `"<Rewayah> · <Style>"` labels, `80%` active indicator,
 *   and NO bottom divider.
 * - Text-only 3-button `SurahControlsBar` + bare filled Heart (`22dp`) + bare Grid/List (`16dp`).
 * - Full Card & List `UploadsTabSection` with NowPlayingBars, metadata tags, queue & delete actions.
 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
fun ReciterDetailScreen(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    reciterId: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    initialRewayatId: String? = null,
    initialSurahId: Int? = null,
    initialStartSeconds: Int? = null,
    onOpenSurah: (SurahMeta) -> Unit = {},
    engine: BayaanEngine? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
) {
    val context = LocalContext.current
    val analyticsEvents = currentAnalyticsEvents()
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val resolvedDownloads = remember(context, downloadExecutor) {
        resolveDownloadExecutor(context, downloadExecutor)
    }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val scope = rememberCoroutineScope()

    val playerState by playerBridge.collectStateWithoutPlace()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()
    val emptyTasksFlow = remember { MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap()) }
    val activeDownloadTasks by (resolvedDownloads?.tasks ?: emptyTasksFlow).collectAsStateWithLifecycle()

    var reciter by remember(reciterId) { mutableStateOf<FfiCatalogReciter?>(null) }
    var sortedRewayat by remember(reciterId) { mutableStateOf<List<FfiCatalogRewayahStream>>(emptyList()) }
    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var palettesBySurah by remember { mutableStateOf<Map<Int, List<String>>>(emptyMap()) }
    val uploadsState = remember(reciterId) { mutableStateOf<List<FfiUserUpload>>(emptyList()) }
    var uploads by uploadsState
    var loaded by remember(reciterId) { mutableStateOf(false) }

    var selectedTabIndex by rememberSaveable(reciterId) { mutableIntStateOf(1) }
    var tabInitialized by rememberSaveable(reciterId) { mutableStateOf(false) }
    // The rewayah tab chosen last. It stays in force while My Uploads is shown.
    var selectedRewayahIndex by rememberSaveable(reciterId) { mutableIntStateOf(1) }
    var built by remember(reciterId) { mutableStateOf<BuiltSurahs?>(null) }
    // Saved with the back-stack entry, so returning to the page keeps the scroll position.
    val listState = rememberLazyListState()
    var batchCodes by rememberSaveable(reciterId) { mutableStateOf(listOf<String>()) }
    val batchMessageState = rememberSaveable(reciterId) { mutableStateOf<Pair<String, String>?>(null) }
    var batchMessage by batchMessageState
    var enqueuingRewayat by remember(reciterId) { mutableStateOf(emptySet<String>()) }
    val removeDownloadTargetState = remember { mutableStateOf<Pair<SurahMeta, FfiCatalogRewayahStream>?>(null) }
    var removeDownloadTarget by removeDownloadTargetState
    val networkMonitor = remember(context) { NetworkStatusMonitor(context) }
    DisposableEffect(networkMonitor) {
        networkMonitor.start()
        onDispose { networkMonitor.close() }
    }

    var isListView by rememberSaveable { mutableStateOf(true) }
    var sortModeName by rememberSaveable { mutableStateOf(FfiSurahSortMode.ASC.name) }
    var lovedFilterOnly by rememberSaveable(reciterId) { mutableStateOf(false) }
    var showSearch by rememberSaveable(reciterId) { mutableStateOf(false) }
    var surahSearchQuery by rememberSaveable(reciterId) { mutableStateOf("") }
    var prefsHydrated by remember { mutableStateOf(false) }

    var isFavoriteReciter by remember(reciterId) { mutableStateOf(false) }
    var lovedSurahKeys by remember(reciterId) { mutableStateOf<Set<String>>(emptySet()) }
    var downloadedSurahKeys by remember(reciterId) { mutableStateOf<Set<String>>(emptySet()) }

    val optionsTargetState = remember { mutableStateOf<SurahMeta?>(null) }
    var optionsTarget by optionsTargetState
    val dropdownSurahIdState = remember { mutableStateOf<Int?>(null) }
    var dropdownSurahId by dropdownSurahIdState
    val uploadOptionsTargetState = remember { mutableStateOf<FfiUserUpload?>(null) }
    var uploadOptionsTarget by uploadOptionsTargetState
    val organizeUploadTargetState = remember { mutableStateOf<FfiUserUpload?>(null) }
    var organizeUploadTarget by organizeUploadTargetState
    val playlistPickerTargetState = remember { mutableStateOf<SurahMeta?>(null) }
    var playlistPickerTarget by playlistPickerTargetState
    val deleteUploadTargetState = remember { mutableStateOf<FfiUserUpload?>(null) }
    var deleteUploadTarget by deleteUploadTargetState
    val uploadPlaylistTargetState = remember { mutableStateOf<FfiUserUpload?>(null) }
    var uploadPlaylistTarget by uploadPlaylistTargetState
    // The loved state of the upload whose options are open, by upload id; null until it is read.
    val optionsUploadLovedState = remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    var optionsUploadLoved by optionsUploadLovedState
    val surahInfoIdState = rememberSaveable(reciterId) { mutableStateOf<Int?>(null) }
    var surahInfoId by surahInfoIdState
    var isImportingUpload by remember { mutableStateOf(false) }
    // Saved with the back-stack entry: returning to this page must not start the linked surah again.
    var deepLinkHandledKey by rememberSaveable(reciterId, initialSurahId, initialStartSeconds, initialRewayatId) {
        mutableStateOf(false)
    }
    var downloadsRevision by remember(reciterId) { mutableIntStateOf(0) }
    var uploadsRevision by remember(reciterId) { mutableIntStateOf(0) }
    var lovedRevision by remember(reciterId) { mutableIntStateOf(0) }
    var favoritesRevision by remember(reciterId) { mutableIntStateOf(0) }
    var catalogRevision by remember(reciterId) { mutableIntStateOf(0) }

    // R2-M1 & R2-m1: Observe Rust UserDataChanged push events so deletions from Collection -> Downloads
    // or upload mutations immediately refresh authoritative Rust UserDb state on this screen.
    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            // A downloaded catalogue changes rewayat and surah lists without changing isHydrated.
            if (event is FfiEngineEvent.CatalogUpdated) catalogRevision += 1
            if (event is FfiEngineEvent.UserDataChanged) {
                if (FfiUserDataDomain.DOWNLOADS in event.domains) {
                    downloadsRevision += 1
                }
                if (FfiUserDataDomain.UPLOADS in event.domains) {
                    uploadsRevision += 1
                }
                if (FfiUserDataDomain.LOVED_TRACKS in event.domains) {
                    lovedRevision += 1
                }
                if (FfiUserDataDomain.FAVORITE_RECITERS in event.domains) {
                    favoritesRevision += 1
                }
            }
        }
    }

    val sortMode = remember(sortModeName) {
        runCatching { FfiSurahSortMode.valueOf(sortModeName) }.getOrDefault(FfiSurahSortMode.ASC)
    }

    // Hydrate reciter (with RECITER_MERGES in Rust), sorted rewayat, surahs, favorites, downloads, uploads
    LaunchedEffect(resolvedEngine, repository, reciterId, isHydrated, catalogRevision) {
        val eng = resolvedEngine
        if (eng == null) {
            loaded = true
            return@LaunchedEffect
        }
        val shouldReadPrefs = !prefsHydrated
        val hydrated = loadReciterHydration(eng, reciterId, shouldReadPrefs, initialRewayatId, initialSurahId)

        withContext(Dispatchers.Main.immediate) {
            if (hydrated.resolved != null) {
                if (!prefsHydrated) {
                    hydrated.loadedListView?.let { isListView = it }
                    hydrated.loadedSortMode?.let { sortModeName = it }
                    prefsHydrated = true
                }
                reciter = hydrated.resolved
                val chosenStreamId = sortedRewayat.getOrNull(selectedRewayahIndex - 1)?.id
                sortedRewayat = hydrated.streams
                surahsById = hydrated.allSurahs
                palettesBySurah = hydrated.palettes
                isFavoriteReciter = hydrated.isFavorite
                lovedSurahKeys = hydrated.lovedKeys
                downloadedSurahKeys = hydrated.downloadedKeys
                uploads = hydrated.uploads
                if (!tabInitialized) {
                    selectedTabIndex = hydrated.initialTab
                    selectedRewayahIndex = hydrated.initialTab.coerceAtLeast(1)
                    tabInitialized = true
                } else if (chosenStreamId != null) {
                    // A new catalogue can move or drop rewayat: the choice follows its id.
                    selectedRewayahIndex = rewayahTabIndex(hydrated.streams, chosenStreamId)
                    if (selectedTabIndex > 0) {
                        selectedTabIndex = if (hydrated.streams.isEmpty()) 0 else selectedRewayahIndex
                    }
                }
                loaded = true
            } else {
                reciter = null
                sortedRewayat = emptyList()
                surahsById = hydrated.allSurahs
                palettesBySurah = hydrated.palettes
                loaded = true
            }
        }
    }

    val completedDownloadTaskIds = remember(activeDownloadTasks) {
        activeDownloadTasks.values
            .filter { it.state == DownloadState.COMPLETED }
            .map { it.taskId }
            .toSet()
    }

    // R2-M1: Refresh authoritative downloaded surah keys from Rust UserDb whenever download tasks
    // complete OR FfiUserDataDomain.DOWNLOADS mutates (e.g. deletion here or in Collection -> Downloads).
    LaunchedEffect(completedDownloadTaskIds, downloadsRevision, reciter?.id, resolvedEngine) {
        val currentRec = reciter ?: return@LaunchedEffect
        val eng = resolvedEngine ?: return@LaunchedEffect
        if (downloadsRevision == 0 && completedDownloadTaskIds.isEmpty()) return@LaunchedEffect
        val refreshed = withContext(Dispatchers.IO) {
            runCatching {
                eng.downloadsForReciterSorted(currentRec.id)
                    .map { "${it.surahNumber}:${it.rewayatId}" }
                    .toSet()
            }.getOrDefault(emptySet())
        }
        withContext(Dispatchers.Main.immediate) {
            downloadedSurahKeys = refreshed
        }
    }

    // Refresh reciter uploads when FfiUserDataDomain.UPLOADS mutates externally
    LaunchedEffect(uploadsRevision, reciter?.id, resolvedEngine) {
        if (uploadsRevision == 0) return@LaunchedEffect
        val currentRec = reciter ?: return@LaunchedEffect
        val eng = resolvedEngine ?: return@LaunchedEffect
        val refreshed = withContext(Dispatchers.IO) {
            runCatching { eng.listUserUploadsByReciter(currentRec.id) }.getOrNull()
        }
        if (refreshed != null) uploads = refreshed
    }

    // Hearts, the loved filter and the star also change from the player, which covers this page.
    LaunchedEffect(lovedRevision, reciter?.id, resolvedEngine) {
        if (lovedRevision == 0) return@LaunchedEffect
        val currentRec = reciter ?: return@LaunchedEffect
        val eng = resolvedEngine ?: return@LaunchedEffect
        readLovedSurahKeys(eng, currentRec.id)?.let { lovedSurahKeys = it }
    }
    LaunchedEffect(favoritesRevision, reciter?.id, resolvedEngine) {
        if (favoritesRevision == 0) return@LaunchedEffect
        val currentRec = reciter ?: return@LaunchedEffect
        val eng = resolvedEngine ?: return@LaunchedEffect
        withContext(Dispatchers.IO) { runCatching { eng.isFavoriteReciter(currentRec.id) }.getOrNull() }
            ?.let { isFavoriteReciter = it }
    }

    LaunchedEffect(uploadOptionsTarget?.id, resolvedEngine) {
        optionsUploadLoved = null
        val upload = uploadOptionsTarget ?: return@LaunchedEffect
        val eng = resolvedEngine ?: return@LaunchedEffect
        optionsUploadLoved = withContext(Dispatchers.IO) {
            upload.id to RustUploadsRepository(engine = eng, filesDir = context.filesDir)
                .isLovedUpload(UserUpload.fromFfi(upload))
        }
    }

    val currentReciter = reciter
    ReportPageOpened(currentReciter?.id) { currentReciter?.let { reciterSelected(it.id, it.name) } }
    val activeRewayah: FfiCatalogRewayahStream? =
        sortedRewayat.getOrNull(selectedRewayahIndex.coerceIn(1, sortedRewayat.size.coerceAtLeast(1)) - 1)

    // Null until the list of this stream is built.
    fun readyList(streamId: String): BuiltSurahs? = built?.takeIf { it.streamId == streamId }

    /** The surahs shown for this stream once its list is built; none when another tab is chosen first. */
    suspend fun awaitVisibleIds(streamId: String): List<Int> {
        val chosen = selectedRewayahIndex
        return snapshotFlow {
            if (selectedRewayahIndex == chosen) readyList(streamId)?.visibleIds else emptyList()
        }.filterNotNull().first()
    }

    suspend fun buildTracksForRewayah(
        targetReciter: FfiCatalogReciter,
        stream: FfiCatalogRewayahStream,
        surahIds: List<Int>,
    ): List<AudioTrack> {
        val eng = resolvedEngine ?: return emptyList()
        val surahLookup = surahsById
        return withContext(Dispatchers.IO) {
            val artistName = reciterLocalizedName(targetReciter, strings.isRtl)
            val localizedSubtitle = localizedRewayahShortName(stream, eng, strings)
            surahIds.mapNotNull { sid ->
                val meta = surahLookup[sid] ?: return@mapNotNull null
                val localPath = repository.resolveLocalSurahPath(targetReciter.id, stream.id, sid)
                val url = localPath ?: runCatching {
                    eng.buildSurahAudioUrl(targetReciter.id, stream.id, sid.toUShort())
                }.getOrDefault("")
                if (url.isBlank()) return@mapNotNull null
                AudioTrack(
                    id = "${targetReciter.id}:${stream.id}:$sid",
                    source = AudioSourceKind.MAIN,
                    title = surahDisplayName(meta, strings.isRtl),
                    subtitle = localizedSubtitle,
                    artist = artistName,
                    url = url,
                    localPath = localPath,
                    artworkUrl = targetReciter.imageUrl,
                    surah = sid,
                    reciterId = targetReciter.id,
                    rewayahId = stream.id,
                )
            }
        }
    }

    // ?t=<seconds> Deep-Link Auto-Play & Seek Handling
    LaunchedEffect(
        loaded,
        currentReciter?.id,
        sortedRewayat,
        surahsById.size,
        initialSurahId,
        initialStartSeconds,
    ) {
        val targetSurahId = initialSurahId ?: return@LaunchedEffect
        val targetReciter = currentReciter ?: return@LaunchedEffect
        if (!loaded || deepLinkHandledKey || sortedRewayat.isEmpty() || surahsById.isEmpty()) return@LaunchedEffect

        val stream = resolveLinkedStream(targetReciter.rewayat, initialRewayatId, targetSurahId)
        val tracks = stream?.let { buildTracksForRewayah(targetReciter, it, listOf(targetSurahId)) }.orEmpty()
        deepLinkHandledKey = true
        // Nothing playable behind the link: leave the player alone and just show the reciter.
        if (tracks.isNotEmpty()) {
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = tracks,
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            val startSec = initialStartSeconds
            if (startSec != null && startSec > 0) {
                playerBridge.dispatch(AudioCommand.SeekTo(startSec * 1000L))
            }
        }
    }

    fun isSurahLoved(surahId: Int, rewayatId: String?): Boolean {
        val key = "$surahId:${rewayatId.orEmpty()}"
        return key in lovedSurahKeys || "$surahId:" in lovedSurahKeys
    }

    // R2-M1: Rust UserDb (downloadedSurahKeys) is the single source of truth for downloaded state.
    // Never OR-fallback against historical DownloadState.COMPLETED tasks retained by DownloadCoordinator.
    fun isSurahDownloaded(surahId: Int, rewayatId: String): Boolean =
        "$surahId:$rewayatId" in downloadedSurahKeys

    /** The rewayah id of the download that playback would use, empty for one of an old app version; null without one. */
    fun downloadForPlayback(surahId: Int, rewayatId: String): String? = when {
        isSurahDownloaded(surahId, rewayatId) -> rewayatId
        currentReciter?.rewayat?.firstOrNull()?.id == rewayatId && isSurahDownloaded(surahId, "") -> ""
        else -> null
    }

    fun surahDownloadTask(surahId: Int, rewayatId: String): DownloadTaskProjection? {
        val recId = currentReciter?.id ?: return null
        return activeDownloadTasks.values.firstOrNull { task ->
            task.isActive && matchesSurahDownloadTask(task, recId, rewayatId, surahId)
        }
    }

    fun surahDownloadProgress(surahId: Int, rewayatId: String): Float? =
        surahDownloadTask(surahId, rewayatId)?.progress

    /** As the options show it: a surah that waits with its batch can still be chosen by itself. */
    fun surahOptionProgress(surahId: Int, rewayatId: String): Float? =
        surahDownloadTask(surahId, rewayatId)?.takeUnless { it.waitsInBatch }?.progress

    fun toggleFavorite() {
        val eng = resolvedEngine ?: return
        val targetReciter = currentReciter ?: return
        val activeRewayahId = activeRewayah?.id
        val fallbackFavorite = !isFavoriteReciter
        scope.launch {
            val next = withContext(Dispatchers.IO) {
                runCatching {
                    eng.toggleFavoriteReciter(
                        reciterId = targetReciter.id,
                        rewayatId = activeRewayahId,
                        nowMs = System.currentTimeMillis(),
                    )
                }.getOrDefault(fallbackFavorite)
            }
            withContext(Dispatchers.Main.immediate) {
                isFavoriteReciter = next
            }
        }
    }

    fun toggleLoveSurah(surahId: Int, stream: FfiCatalogRewayahStream) {
        val eng = resolvedEngine ?: return
        val targetReciter = currentReciter ?: return
        scope.launch {
            withContext(Dispatchers.IO) {
                runCatching {
                    eng.toggleLovedRecitation(
                        surahNumber = surahId.toUShort(),
                        reciterId = targetReciter.id,
                        rewayatId = stream.id,
                        userRecitationId = null,
                        nowMs = System.currentTimeMillis(),
                    ).also { analyticsEvents?.favoriteToggled(surahId, targetReciter.id, isAdded = it) }
                }
            }
            readLovedSurahKeys(eng, targetReciter.id)?.let { lovedSurahKeys = it }
        }
    }

    /**
     * Says why nothing moves when all of [taskIds] are downloads that go on waiting for a connection. Call it
     * before they are queued: a new one fails at once without a network, and the app says so by itself.
     */
    fun warnIfWaitingOffline(executor: BayaanDownloadExecutor, taskIds: List<String>) {
        val tasks = executor.tasks.value
        if (networkMonitor.status.value.hasNetwork || taskIds.any { tasks[it]?.isTerminal != false }) return
        Toast.makeText(context, strings.get("common:status.offline"), Toast.LENGTH_SHORT).show()
    }

    fun startDownload(surah: SurahMeta, stream: FfiCatalogRewayahStream) {
        val targetReciter = currentReciter ?: return
        val executor = resolvedDownloads ?: return
        // B-02: Snapshot Compose state on Main before entering Dispatchers.IO
        val surahTitle = surahDisplayName(surah, strings.isRtl)
        val reciterArtist = reciterLocalizedName(targetReciter, strings.isRtl)
        warnIfWaitingOffline(executor, listOf(canonicalSurahTaskId(targetReciter.id, stream.id, surah.id)))
        scope.launch(Dispatchers.IO) {
            // A paused download of this surah is resumed by the executor.
            runCatching {
                executor.enqueueSurah(
                    reciterId = targetReciter.id,
                    rewayatId = stream.id,
                    surah = surah.id,
                    title = surahTitle,
                    subtitle = reciterArtist,
                )
            }
        }
    }

    fun removeDownload(surah: SurahMeta, stream: FfiCatalogRewayahStream) {
        val targetReciter = currentReciter ?: return
        val eng = resolvedEngine ?: return
        val storedRewayatId = downloadForPlayback(surah.id, stream.id) ?: return
        scope.launch {
            // Confirmed by the user: leaving the page must not drop it.
            val updated = withContext(NonCancellable + Dispatchers.IO) {
                runCatching {
                    eng.deleteDownloadedSurahAndFiles(
                        reciterId = targetReciter.id,
                        rewayatId = storedRewayatId,
                        surahNumber = surah.id.toUShort(),
                        documentsDir = context.filesDir.absolutePath,
                    )
                }
                runCatching {
                    eng.downloadsForReciterSorted(targetReciter.id)
                        .map { "${it.surahNumber}:${it.rewayatId}" }
                        .toSet()
                }.getOrNull()
            }
            if (updated != null) downloadedSurahKeys = updated
        }
    }

    fun downloadOrRemove(surah: SurahMeta, stream: FfiCatalogRewayahStream) {
        if (downloadForPlayback(surah.id, stream.id) != null) {
            removeDownloadTarget = surah to stream
        } else {
            startDownload(surah, stream)
        }
    }

    fun batchFor(rewayatId: String): ReciterDownloadBatch? =
        batchCodes.firstNotNullOfOrNull { code ->
            ReciterDownloadBatch.decode(code)?.takeIf { it.rewayatId == rewayatId }
        }

    fun dropBatch(rewayatId: String) {
        batchCodes = batchCodes.filterNot { ReciterDownloadBatch.decode(it)?.rewayatId == rewayatId }
    }

    fun saveBatch(batch: ReciterDownloadBatch) {
        dropBatch(batch.rewayatId)
        batchCodes = batchCodes + batch.encode()
    }

    /** Task ids of the surahs the downloads list holds, for batches that outlived the process. */
    fun downloadedTaskIds(): Set<String> {
        val recId = currentReciter?.id ?: return emptySet()
        return downloadedSurahKeys.mapNotNullTo(HashSet()) { key ->
            key.substringBefore(':').toIntOrNull()
                ?.let { canonicalSurahTaskId(recId, key.substringAfter(':'), it) }
        }
    }

    // "Download all": a tap starts this rewayah's batch, a tap while it runs stops it.
    fun downloadAllVisible(stream: FfiCatalogRewayahStream) {
        val targetReciter = currentReciter ?: return
        val executor = resolvedDownloads ?: return
        if (stream.id in enqueuingRewayat) return
        val tasks = executor.tasks.value
        val running = batchFor(stream.id)?.takeIf { batchSummary(tasks, it).isRunning }
        if (running != null) {
            val stopped = running.stopped()
            saveBatch(stopped)
            val unfinished = stopped.taskIds.filter { tasks[it]?.isTerminal == false }
            scope.launch(Dispatchers.IO) { runCatching { executor.cancelAll(unfinished) } }
            return
        }
        val visibleIds = readyList(stream.id)?.visibleIds
        if (visibleIds == null) {
            scope.launch { if (awaitVisibleIds(stream.id).isNotEmpty()) downloadAllVisible(stream) }
            return
        }
        if (visibleIds.isEmpty()) return
        val missing = visibleIds.filterNot { isSurahDownloaded(it, stream.id) }
        if (missing.isEmpty()) {
            batchMessage = strings.get("player:reciterProfile.downloadAll.alreadyTitle") to
                strings.get("player:reciterProfile.downloadAll.alreadyMessage")
            return
        }
        fun taskId(surahId: Int) = canonicalSurahTaskId(targetReciter.id, stream.id, surahId)
        val (underWay, toEnqueue) = missing.partition { tasks[taskId(it)]?.isActive == true }
        val labelled = toEnqueue.map { sid ->
            val title = surahsById[sid]?.let { surahDisplayName(it, strings.isRtl) }
                ?: strings.format("common:labels.surahNumber", mapOf("number" to strings.formatNumber(sid)))
            sid to title
        }
        val artist = reciterLocalizedName(targetReciter, strings.isRtl)
        warnIfWaitingOffline(executor, missing.map { taskId(it) })
        enqueuingRewayat = enqueuingRewayat + stream.id
        // Saved before the queueing, which finishes even when the page is left during it. Ignored here
        // until then: the executor still lists how these ids ended last time.
        // With nothing left to add, these are the downloads of an earlier batch: it can be stopped again.
        val joined = if (toEnqueue.isEmpty()) emptySet() else underWay.mapTo(LinkedHashSet()) { taskId(it) }
        saveBatch(ReciterDownloadBatch(stream.id, missing.map { taskId(it) }, joined = joined))
        scope.launch {
            var unqueued = 0
            val queued = withContext(Dispatchers.IO) {
                labelled.flatMap { (sid, title) ->
                    runCatching {
                        executor.enqueueSurah(
                            reciterId = targetReciter.id,
                            rewayatId = stream.id,
                            surah = sid,
                            title = title,
                            subtitle = artist,
                            isBatch = labelled.size > 1,
                        ).map { it.taskId }
                    }.getOrElse {
                        unqueued += 1
                        emptyList()
                    }
                }
            }
            enqueuingRewayat = enqueuingRewayat - stream.id
            val taskIds = underWay.map { taskId(it) } + queued
            if (taskIds.isNotEmpty()) {
                saveBatch(ReciterDownloadBatch(stream.id, taskIds, unqueued = unqueued, joined = joined))
            } else if (unqueued > 0) {
                dropBatch(stream.id)
                batchMessage = strings.get("player:reciterProfile.downloadAll.errorTitle") to
                    strings.get("player:reciterProfile.downloadAll.errorMessage")
            }
        }
    }

    // Tell how a batch ended, one message at a time.
    LaunchedEffect(loaded, activeDownloadTasks, batchCodes, enqueuingRewayat, downloadedSurahKeys, batchMessage) {
        if (!loaded || batchMessage != null) return@LaunchedEffect
        val targetReciter = currentReciter ?: return@LaunchedEffect
        val executor = resolvedDownloads ?: return@LaunchedEffect
        val downloaded = downloadedTaskIds()
        for (batch in batchCodes.mapNotNull { ReciterDownloadBatch.decode(it) }) {
            if (batch.rewayatId in enqueuingRewayat) continue
            // The executor's own value: the collected one can lag behind an enqueue.
            val summary = batchSummary(executor.tasks.value, batch, downloaded)
            if (!summary.isFinished) continue
            dropBatch(batch.rewayatId)
            val message = batchNotice(summary, reciterLocalizedName(targetReciter, strings.isRtl), strings)
            if (message != null) {
                batchMessage = message
                break
            }
        }
    }

    fun playAll(shuffle: Boolean) {
        val targetReciter = currentReciter ?: return
        val stream = activeRewayah ?: return
        // M-06 & R2-M3: Honor visible/filtered surah list and pass canonical unshuffled tracks
        // with a random startIndex so Rust PlaybackQueue::shuffle snapshots canonical original_order
        // for lossless UnshuffleQueue.
        scope.launch {
            // A press right after the tab changed waits for its list.
            val ids = awaitVisibleIds(stream.id)
            if (ids.isEmpty()) return@launch
            val rawTracks = buildTracksForRewayah(targetReciter, stream, ids)
            if (rawTracks.isEmpty()) return@launch
            val startIdx = if (shuffle && rawTracks.size > 1) {
                Random.nextInt(rawTracks.size)
            } else {
                0
            }
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = rawTracks,
                    startIndex = startIdx,
                    autoPlay = true,
                ),
            )
            if (shuffle) {
                playerBridge.dispatch(AudioCommand.ShuffleQueue(source = AudioSourceKind.MAIN))
            }
        }
    }

    fun playFromSurah(surahId: Int, stream: FfiCatalogRewayahStream, orderedIds: List<Int>) {
        val targetReciter = currentReciter ?: return
        val ids = rotateFromSurah(orderedIds, surahId) ?: return
        scope.launch {
            val tracks = buildTracksForRewayah(targetReciter, stream, ids)
            // Never start another surah in place of a tapped one that has no audio.
            if (tracks.firstOrNull()?.surah != surahId) return@launch
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = tracks,
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
        }
    }

    fun uploadDisplayTitle(upload: FfiUserUpload): String =
        uploadDisplayTitle(upload, upload.surahNumber?.toInt()?.let { surahsById[it] }, strings.isRtl)

    fun buildUploadTrack(upload: FfiUserUpload, targetReciter: FfiCatalogReciter): AudioTrack {
        val rewayahSubtitle = upload.rewayah?.takeIf { it.isNotBlank() }?.let { raw ->
            localizedRewayahShortName(raw, null, raw, resolvedEngine, strings)
        } ?: strings.get("player:reciterProfile.myUploads")
        return UserUpload.fromFfi(upload)
            .toAudioTrack(
                filesDir = context.filesDir,
                resolvedTitle = uploadDisplayTitle(upload),
                resolvedSubtitle = rewayahSubtitle,
                resolvedArtist = reciterLocalizedName(targetReciter, strings.isRtl),
                rewayahId = resolveUploadRewayahId(upload, targetReciter.rewayat),
                artworkUrl = targetReciter.imageUrl,
            )
            .copy(reciterId = targetReciter.id)
    }

    fun playUpload(upload: FfiUserUpload, allUploads: List<FfiUserUpload>) {
        val targetReciter = currentReciter ?: return
        val tracks = allUploads.map { buildUploadTrack(it, targetReciter) }
        val idx = allUploads.indexOfFirst { it.id == upload.id }.coerceAtLeast(0)
        if (tracks.isNotEmpty()) {
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = tracks,
                    startIndex = idx,
                    autoPlay = true,
                ),
            )
        }
    }

    fun showErrorToast(reasonKey: String = UNEXPECTED_ERROR_KEY) {
        val message = strings.get(reasonKey, strings.get(UNEXPECTED_ERROR_KEY))
        Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
    }

    fun deleteUpload(upload: FfiUserUpload) {
        val eng = resolvedEngine ?: return
        val targetReciter = currentReciter ?: return
        scope.launch {
            // Confirmed by the user: leaving the page must not stop it between the file and the queue.
            val refreshed = withContext(NonCancellable) {
                val isDeleted = withContext(Dispatchers.IO) {
                    runCatching {
                        RustUploadsRepository(engine = eng, filesDir = context.filesDir)
                            .deleteUploadsCascade(listOf(upload.id))
                    }.isSuccess
                }
                if (!isDeleted) return@withContext null
                playerBridge.dispatch(AudioCommand.RemoveUploadsFromQueue(setOf(upload.id)))
                withContext(Dispatchers.IO) {
                    runCatching { eng.listUserUploadsByReciter(targetReciter.id) }.getOrNull()
                }
            }
            withContext(Dispatchers.Main.immediate) {
                if (refreshed != null) uploads = refreshed else showErrorToast()
            }
        }
    }

    fun toggleLoveUpload(upload: FfiUserUpload) {
        val eng = resolvedEngine ?: return
        scope.launch {
            val isToggled = withContext(NonCancellable + Dispatchers.IO) {
                runCatching {
                    RustUploadsRepository(engine = eng, filesDir = context.filesDir)
                        .toggleLovedUpload(UserUpload.fromFfi(upload))
                        .also {
                            analyticsEvents?.favoriteToggled(
                                surahId = upload.surahNumber?.toInt() ?: 0,
                                reciterId = upload.reciterId.orEmpty(),
                                isAdded = it,
                            )
                        }
                }.isSuccess
            }
            if (!isToggled) showErrorToast()
        }
    }

    val uploadPicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument(),
    ) { uri: Uri? ->
        val eng = resolvedEngine
        if (uri == null || eng == null || isImportingUpload) return@rememberLauncherForActivityResult
        isImportingUpload = true
        scope.launch {
            try {
                val (result, refreshed) = withContext(NonCancellable + Dispatchers.IO) {
                    // The result can arrive before this page has reloaded (process death behind the picker).
                    val targetReciterId = reciter?.id
                        ?: runCatching { eng.getReciter(reciterId) ?: eng.getReciterBySlug(reciterId) }
                            .getOrNull()?.id
                        ?: reciterId
                    val imported = runCatching {
                        UploadImporter(context, RustUploadsRepository(engine = eng, filesDir = context.filesDir))
                            .importUri(uri, reciterId = targetReciterId)
                    }.getOrElse { ImportResult.Failure(it.message.orEmpty()) }
                    imported to runCatching { eng.listUserUploadsByReciter(targetReciterId) }.getOrNull()
                }
                withContext(Dispatchers.Main.immediate) {
                    when (result) {
                        is ImportResult.Success -> {
                            refreshed?.let { uploads = it }
                            organizeUploadTarget = refreshed?.firstOrNull { it.id == result.upload.id }
                                ?: result.upload.toFfi()
                        }
                        is ImportResult.Failure -> showErrorToast(result.reasonKey)
                    }
                }
            } finally {
                isImportingUpload = false
            }
        }
    }

    fun pickUploadForReciter() {
        if (isImportingUpload) return
        try {
            uploadPicker.launch(arrayOf("audio/*"))
        } catch (_: ActivityNotFoundException) {
            showErrorToast()
        }
    }

    fun persistViewMode(listView: Boolean) {
        isListView = listView
        resolvedEngine?.let { eng ->
            ChoiceWrites.launch {
                eng.setPreference(PREF_RECITER_VIEW_MODE, if (listView) "list" else "card", System.currentTimeMillis())
            }
        }
    }

    fun selectSort(mode: FfiSurahSortMode) {
        if (sortMode == mode) return
        sortModeName = mode.name
        resolvedEngine?.let { eng ->
            ChoiceWrites.launch {
                val wire = when (mode) {
                    FfiSurahSortMode.ASC -> "asc"
                    FfiSurahSortMode.DESC -> "desc"
                    FfiSurahSortMode.REVELATION -> "revelation"
                }
                eng.setPreference(PREF_RECITER_SORT_OPTION, wire, System.currentTimeMillis())
            }
        }
    }

    fun shareReciterProfile(targetReciter: FfiCatalogReciter) {
        val displayName = reciterLocalizedName(targetReciter, strings.isRtl)
        val shareMsg = strings.format(
            key = "player:reciterProfile.shareMessage",
            params = mapOf("name" to displayName, "appName" to "Bayaan"),
        )
        val url = resolvedEngine?.let { eng ->
            runCatching {
                eng.buildUniversalLinkUrl(FfiDeepLinkRoute.ReciterProfile(slug = targetReciter.slug))
            }.getOrNull()
        }
        val payload = if (!url.isNullOrBlank()) "$shareMsg\n$url" else shareMsg
        launchSystemShareText(context, payload)
    }

    // Loading & Not Found states
    if (!loaded) {
        Box(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background),
            contentAlignment = Alignment.Center,
        ) {
            LoadingIndicator(color = colors.readablePrimary)
        }
        return
    }

    if (currentReciter == null) {
        Column(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background)
                .statusBarsPadding()
                .padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Text(
                text = bayaanString("player:reciterProfile.notFound"),
                style = type.style(20f, FontWeight.Bold),
                color = colors.text,
            )
            Spacer(modifier = Modifier.height(8.dp))
            Text(
                text = bayaanString("player:reciterProfile.notFoundHint"),
                style = type.style(14f),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
            )
            Spacer(modifier = Modifier.height(20.dp))
            Surface(
                onClick = onBack,
                shape = RoundedCornerShape(12.dp),
                color = colors.text,
            ) {
                Text(
                    text = bayaanString("common:actions.back"),
                    style = type.style(14.5f, FontWeight.SemiBold),
                    color = colors.background,
                    modifier = Modifier.padding(horizontal = 24.dp, vertical = 12.dp),
                )
            }
        }
        return
    }

    val displayName = reciterLocalizedName(currentReciter, strings.isRtl)
    val totalSurahsForHeader = activeRewayah?.surahTotal?.toInt()
        ?: sortedRewayat.maxOfOrNull { it.surahTotal.toInt() }
        ?: 0

    // Download button: "Downloaded" speaks for the surahs shown, the ring for this rewayah's batch.
    val shownIds = activeRewayah?.let { readyList(it.id) }?.visibleIds.orEmpty()
    val allShownDownloaded = activeRewayah != null && shownIds.isNotEmpty() &&
        shownIds.all { isSurahDownloaded(it, activeRewayah.id) }
    val batchDownloadProgress: Float? = activeRewayah
        ?.takeIf { it.id !in enqueuingRewayat }
        ?.let { batchFor(it.id) }
        ?.takeIf { batchSummary(activeDownloadTasks, it).isRunning }
        ?.let { batchProgress(activeDownloadTasks, it, downloadedTaskIds()) }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        val paneWidthDp = maxWidth.inWindowDp.value
        val isTablet = paneWidthDp >= PROFILE_TABLET_MIN_DP
        val useSplitLayout = paneWidthDp >= PROFILE_SPLIT_MIN_DP
        val listPaneWidthDp = if (useSplitLayout) paneWidthDp - PROFILE_PINNED_HERO_WIDTH_DP else paneWidthDp
        val useTableColumns = isListView && listPaneWidthDp >= PROFILE_TABLE_MIN_DP
        // A5B-R2-V02: Exact ReciterProfile.tsx pageMargin (`32dp` >= 900dp, `24dp` < 900dp tablet, `16dp` phone)
        val margin = tabletPageMarginDp(LocalConfiguration.current.screenWidthDp)
        val pageMargin = if (isTablet) windowDp(margin) else 16.dp
        val uiScale = currentUiScale
        val tableHorizontalInset = if (isTablet) (pageMargin - 12.dp).coerceAtLeast(0.dp) else 0.dp
        val rewayatTabHorizontalPadding = if (isTablet) (pageMargin - 12.dp).coerceAtLeast(0.dp) else 16.dp
        val cardColumns = remember(isTablet, listPaneWidthDp, margin, uiScale) {
            if (!isTablet) 2
            else surahCardColumns(listPaneWidthDp, padding = margin, scale = uiScale)
        }

        // Compute Rust-built Surah list for active Rewayah tab (with optional search & loved filter)
        LaunchedEffect(
            resolvedEngine,
            activeRewayah?.id,
            activeRewayah?.surahList,
            sortMode,
            isListView,
            cardColumns,
            surahSearchQuery,
            lovedFilterOnly,
            lovedSurahKeys,
        ) {
            val eng = resolvedEngine
            val stream = activeRewayah
            if (eng == null || stream == null) {
                built = null
                return@LaunchedEffect
            }
            val filterLoved = lovedFilterOnly
            val lovedSnapshot = lovedSurahKeys
            val trimmed = surahSearchQuery.trim()
            val listViewSnapshot = isListView
            val sortSnapshot = sortMode
            val cols = if (listViewSnapshot) 1u else cardColumns.toUInt()
            val (list, listedIds) = buildReciterSurahs(
                eng = eng,
                stream = stream,
                filterLoved = filterLoved,
                lovedSnapshot = lovedSnapshot,
                trimmed = trimmed,
                listViewSnapshot = listViewSnapshot,
                sortSnapshot = sortSnapshot,
                cols = cols,
            )
            withContext(Dispatchers.Main.immediate) {
                built = BuiltSurahs(stream.id, list, listedIds)
            }
        }

        val pinnedIndex = if (useSplitLayout) 0 else 1

        fun selectTab(index: Int) {
            selectedTabIndex = index
            if (index > 0) {
                selectedRewayahIndex = index
                val chosenStream = sortedRewayat.getOrNull(index - 1)
                if (chosenStream != null && resolvedEngine != null) {
                    ChoiceWrites.launch {
                        saveReciterRewayahPreference(resolvedEngine, currentReciter.id, chosenStream.id)
                    }
                }
            }
            // With rows scrolled under the pinned section, the new tab starts at its top.
            val scrolledPast = listState.firstVisibleItemIndex > pinnedIndex ||
                (listState.firstVisibleItemIndex == pinnedIndex && listState.firstVisibleItemScrollOffset > 0)
            if (scrolledPast) {
                scope.launch { listState.scrollToItem(pinnedIndex) }
            }
        }

        fun toggleSearch() {
            if (selectedTabIndex == 0) {
                // Search looks through surahs, so it opens on the rewayah in force.
                if (sortedRewayat.isEmpty()) return
                selectTab(selectedRewayahIndex.coerceIn(1, sortedRewayat.size))
                showSearch = true
            } else {
                showSearch = !showSearch
                if (!showSearch) surahSearchQuery = ""
            }
        }

        // A swipe over the rows changes tab; only the rows follow the finger.
        var swipeOffset by remember { mutableFloatStateOf(0f) }
        val swipeState = rememberDraggableState { delta -> swipeOffset += delta }
        val density = LocalDensity.current
        val listWidthPx = with(density) { listPaneWidthDp.dp.toPx() }
        val swipeModifier = Modifier.draggable(
            state = swipeState,
            orientation = Orientation.Horizontal,
            onDragStarted = { swipeOffset = 0f },
            onDragStopped = { velocity ->
                val target = swipeTargetTab(
                    current = selectedTabIndex,
                    tabCount = sortedRewayat.size + 1,
                    dragPx = swipeOffset,
                    velocityDpPerSecond = velocity / density.density,
                    widthPx = listWidthPx,
                )
                if (target != selectedTabIndex) {
                    selectTab(target)
                    swipeOffset = 0f
                } else {
                    animate(swipeOffset, 0f) { value, _ -> swipeOffset = value }
                }
            },
        )
        val rowModifier = Modifier.graphicsLayer { translationX = swipeOffset }

        // Until the first list is built a spinner stands in for the whole list, so that the restored
        // scroll position is not clamped against a list that has no rows yet.
        val isFirstListPending = activeRewayah != null && built == null

        val listContent: LazyListScope.() -> Unit = {
            stickyHeader(key = "reciter_pinned_section") {
                ReciterPinnedSection(
                    rewayat = sortedRewayat,
                    selectedTabIndex = selectedTabIndex,
                    onSelectTab = { selectTab(it) },
                    engine = resolvedEngine,
                    pageMargin = pageMargin,
                    tabHorizontalPadding = rewayatTabHorizontalPadding,
                    tableHorizontalInset = tableHorizontalInset,
                    sortMode = sortMode,
                    isListView = isListView,
                    onSelectSort = ::selectSort,
                    onToggleViewMode = { persistViewMode(!isListView) },
                    lovedFilterActive = lovedFilterOnly,
                    onToggleLovedFilter = { lovedFilterOnly = !lovedFilterOnly },
                    showSearch = showSearch,
                    searchQuery = surahSearchQuery,
                    onSearchQueryChange = { surahSearchQuery = it },
                    onCloseSearch = { showSearch = false },
                    showTableHeader = useTableColumns &&
                        activeRewayah?.let { readyList(it.id) }?.visibleIds?.isNotEmpty() == true,
                )
            }

            if (selectedTabIndex == 0) {
                item(key = "uploads_section") {
                    Column(modifier = rowModifier) {
                        UploadsTabSection(
                            uploads = uploads,
                            surahsById = surahsById,
                            isListView = isListView,
                            cardColumns = cardColumns,
                            horizontalPadding = pageMargin,
                            currentUploadId = playerState.currentTrack?.uploadId,
                            isActivelyPlaying = playerState.isActivelyPlaying,
                            engine = resolvedEngine,
                            onPlayUpload = { upload -> playUpload(upload, uploads) },
                            onShowUploadOptions = { upload -> uploadOptionsTarget = upload },
                            onRequestImportUpload = if (resolvedEngine != null) ::pickUploadForReciter else null,
                            isImportingUpload = isImportingUpload,
                        )
                    }
                }
            } else {
                val stream = activeRewayah
                val ready = stream?.let { readyList(it.id) }
                val rows = ready?.list?.items.orEmpty()
                val visibleIds = ready?.visibleIds.orEmpty()

                if (stream != null && ready == null) {
                    // Another rewayah's list is being built: neither the old rows nor "none".
                    item(key = "surahs_loading") {
                        Box(
                            modifier = Modifier
                                .fillParentMaxHeight()
                                .fillMaxWidth()
                                .padding(top = 48.dp),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            LoadingIndicator(color = colors.readablePrimary)
                        }
                    }
                } else if (stream == null || visibleIds.isEmpty()) {
                    item(key = "no_surahs") {
                        Box(
                            modifier = rowModifier
                                .fillMaxWidth()
                                .padding(vertical = 48.dp, horizontal = 24.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = bayaanString(
                                    if (surahSearchQuery.isNotBlank() || lovedFilterOnly) {
                                        "player:reciterProfile.noSurahsFound"
                                    } else {
                                        "player:reciterProfile.noSurahsAvailable"
                                    },
                                ),
                                style = type.style(15f, FontWeight.Medium),
                                color = colors.textSecondary,
                                textAlign = TextAlign.Center,
                            )
                        }
                    }
                } else {
                    rows.forEachIndexed { rowIdx, row ->
                        when (row) {
                            is FfiSurahListRow.JuzHeader -> {
                                // Scrolls with the rows, so that it does not push the pinned section away.
                                item(key = "rp_${row.key}") {
                                    JuzStickyHeader(
                                        header = row,
                                        modifier = rowModifier,
                                        horizontalPadding = pageMargin,
                                    )
                                }
                            }
                            is FfiSurahListRow.SurahRow -> {
                                item(key = "rp_${row.key}") {
                                    // RN's list keeps 4 between all its rows, its table only a hairline.
                                    val gap = if (isListView && !useTableColumns) 4.dp else 0.dp
                                    Column(modifier = rowModifier.padding(top = gap)) {
                                        if (isListView) {
                                            ReciterSurahTableRow(
                                                row = row,
                                                rowIdx = rowIdx,
                                                rows = rows,
                                                stream = stream,
                                                visibleIds = visibleIds,
                                                surahsById = surahsById,
                                                palettesBySurah = palettesBySurah,
                                                playerState = playerState,
                                                currentReciter = currentReciter,
                                                displayName = displayName,
                                                isTablet = isTablet,
                                                useTableColumns = useTableColumns,
                                                pageMargin = pageMargin,
                                                tableHorizontalInset = tableHorizontalInset,
                                                colors = colors,
                                                strings = strings,
                                                context = context,
                                                resolvedEngine = resolvedEngine,
                                                scope = scope,
                                                playerBridge = playerBridge,
                                                optionsTargetState = optionsTargetState,
                                                dropdownSurahIdState = dropdownSurahIdState,
                                                playlistPickerTargetState = playlistPickerTargetState,
                                                surahInfoIdState = surahInfoIdState,
                                                onOpenSurah = onOpenSurah,
                                                playFromSurah = ::playFromSurah,
                                                buildTracksForRewayah = ::buildTracksForRewayah,
                                                isSurahLoved = ::isSurahLoved,
                                                isSurahDownloaded = ::isSurahDownloaded,
                                                downloadForPlayback = ::downloadForPlayback,
                                                surahDownloadProgress = ::surahDownloadProgress,
                                                surahOptionProgress = ::surahOptionProgress,
                                                toggleLoveSurah = ::toggleLoveSurah,
                                                downloadOrRemove = ::downloadOrRemove,
                                            )
                                        } else {
                                            ReciterSurahCardRow(
                                                row = row,
                                                stream = stream,
                                                visibleIds = visibleIds,
                                                surahsById = surahsById,
                                                palettesBySurah = palettesBySurah,
                                                playerState = playerState,
                                                currentReciter = currentReciter,
                                                isTablet = isTablet,
                                                cardColumns = cardColumns,
                                                listPaneWidthDp = listPaneWidthDp,
                                                pageMargin = pageMargin,
                                                optionsTargetState = optionsTargetState,
                                                playFromSurah = ::playFromSurah,
                                                isSurahLoved = ::isSurahLoved,
                                                isSurahDownloaded = ::isSurahDownloaded,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        if (useSplitLayout) {
            // Wide tablet (>= 1168dp): pinned 448dp start-aligned TabletReciterHero + Surah table (NO vertical divider!)
            // A5B-R2-V02: Overlay ReciterProfileTopBar across the FULL window width (Back top-start, Share+Search top-end)
            // and align both columns with matching heroColumnTopInset (56dp below status bar) per heroColumn.ts:25-48.
            val heroColumnTopInset = windowDp(56f)
            Box(modifier = Modifier.fillMaxSize()) {
                Row(modifier = Modifier.fillMaxSize()) {
                    Column(
                        modifier = Modifier
                            .width(windowDp(PROFILE_PINNED_HERO_WIDTH_DP.toFloat()))
                            .fillMaxHeight()
                            .background(colors.background)
                            .statusBarsPadding()
                            .verticalScroll(rememberScrollState())
                            .padding(top = heroColumnTopInset, bottom = bottomChromePadding + 24.dp),
                    ) {
                        RealDensity {
                            TabletReciterHero(
                                reciter = currentReciter,
                                displayName = displayName,
                                surahCount = totalSurahsForHeader,
                                rewayatCount = sortedRewayat.size,
                                avatarSizeDp = 240,
                                isColumn = true,
                                horizontalMargin = margin.dp,
                                isFavorite = isFavoriteReciter,
                                allDownloaded = allShownDownloaded,
                                downloadProgress = batchDownloadProgress,
                                onPlayAll = { playAll(shuffle = false) },
                                onShuffle = { playAll(shuffle = true) },
                                onToggleFavorite = ::toggleFavorite,
                                onDownloadAll = { activeRewayah?.let { downloadAllVisible(it) } },
                            )
                        }
                    }
                    if (isFirstListPending) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight(),
                            contentAlignment = Alignment.Center,
                        ) {
                            LoadingIndicator(color = colors.readablePrimary)
                        }
                    } else {
                        // Padding, not content padding: rows must not show above the pinned section.
                        LazyColumn(
                            state = listState,
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .statusBarsPadding()
                                .padding(top = heroColumnTopInset)
                                .then(swipeModifier)
                                .testTag("reciter_profile_list"),
                            contentPadding = PaddingValues(bottom = bottomChromePadding + 24.dp),
                            content = listContent,
                        )
                    }
                }
                ReciterProfileTopBar(
                    onBack = onBack,
                    onShare = { shareReciterProfile(currentReciter) },
                    onToggleSearch = { toggleSearch() },
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .statusBarsPadding(),
                )
            }
        } else {
            // The bar stays put; the reciter's name fades into it as the hero scrolls out.
            val titleAlpha by remember(listState) {
                derivedStateOf {
                    val heroHeight = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.index == 0 }?.size
                    when {
                        listState.firstVisibleItemIndex > 0 -> 1f
                        heroHeight == null || heroHeight == 0 -> 0f
                        else -> {
                            val fadeStart = heroHeight * 0.6f
                            ((listState.firstVisibleItemScrollOffset - fadeStart) / (heroHeight - fadeStart))
                                .coerceIn(0f, 1f)
                        }
                    }
                }
            }
            Column(modifier = Modifier.fillMaxSize()) {
                ReciterProfileTopBar(
                    onBack = onBack,
                    onShare = { shareReciterProfile(currentReciter) },
                    onToggleSearch = { toggleSearch() },
                    modifier = Modifier.statusBarsPadding(),
                    title = displayName,
                    titleAlpha = { titleAlpha },
                    isPhone = !isTablet,
                )
                if (isFirstListPending) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth(),
                        contentAlignment = Alignment.Center,
                    ) {
                        LoadingIndicator(color = colors.readablePrimary)
                    }
                } else {
                    LazyColumn(
                        state = listState,
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .then(swipeModifier)
                            .testTag("reciter_profile_list"),
                        contentPadding = PaddingValues(bottom = bottomChromePadding + 24.dp),
                    ) {
                        item(key = "reciter_hero") {
                            if (isTablet) {
                                RealDensity {
                                    TabletReciterHero(
                                        reciter = currentReciter,
                                        displayName = displayName,
                                        surahCount = totalSurahsForHeader,
                                        rewayatCount = sortedRewayat.size,
                                        avatarSizeDp = if (paneWidthDp >= 900f) 240 else 200,
                                        isColumn = false,
                                        horizontalMargin = margin.dp,
                                        isFavorite = isFavoriteReciter,
                                        allDownloaded = allShownDownloaded,
                                        downloadProgress = batchDownloadProgress,
                                        onPlayAll = { playAll(shuffle = false) },
                                        onShuffle = { playAll(shuffle = true) },
                                        onToggleFavorite = ::toggleFavorite,
                                        onDownloadAll = { activeRewayah?.let { downloadAllVisible(it) } },
                                    )
                                }
                            } else {
                                // Phone: flat solid ReciterHeader (A5B-V12)
                                PhoneFlatReciterHeader(
                                    reciter = currentReciter,
                                    displayName = displayName,
                                    surahCount = totalSurahsForHeader,
                                    rewayatCount = sortedRewayat.size,
                                    isFavorite = isFavoriteReciter,
                                    allDownloaded = allShownDownloaded,
                                    downloadProgress = batchDownloadProgress,
                                    onPlayAll = { playAll(shuffle = false) },
                                    onShuffle = { playAll(shuffle = true) },
                                    onToggleFavorite = ::toggleFavorite,
                                    onDownloadAll = { activeRewayah?.let { downloadAllVisible(it) } },
                                )
                            }
                        }
                        listContent()
                    }
                }
            }
        }
    }

    ReciterDetailSheets(
        currentReciter = currentReciter,
        activeRewayah = activeRewayah,
        displayName = displayName,
        shownIds = shownIds,
        surahsById = surahsById,
        strings = strings,
        context = context,
        resolvedEngine = resolvedEngine,
        scope = scope,
        playerBridge = playerBridge,
        optionsTargetState = optionsTargetState,
        uploadOptionsTargetState = uploadOptionsTargetState,
        organizeUploadTargetState = organizeUploadTargetState,
        playlistPickerTargetState = playlistPickerTargetState,
        deleteUploadTargetState = deleteUploadTargetState,
        uploadPlaylistTargetState = uploadPlaylistTargetState,
        optionsUploadLovedState = optionsUploadLovedState,
        surahInfoIdState = surahInfoIdState,
        uploadsState = uploadsState,
        removeDownloadTargetState = removeDownloadTargetState,
        batchMessageState = batchMessageState,
        onOpenSurah = onOpenSurah,
        playFromSurah = ::playFromSurah,
        buildTracksForRewayah = ::buildTracksForRewayah,
        isSurahLoved = ::isSurahLoved,
        downloadForPlayback = ::downloadForPlayback,
        surahOptionProgress = ::surahOptionProgress,
        toggleLoveSurah = ::toggleLoveSurah,
        downloadOrRemove = ::downloadOrRemove,
        removeDownload = ::removeDownload,
        uploadDisplayTitle = { uploadDisplayTitle(it) },
        buildUploadTrack = ::buildUploadTrack,
        playUpload = ::playUpload,
        toggleLoveUpload = ::toggleLoveUpload,
        deleteUpload = ::deleteUpload,
    )
}
