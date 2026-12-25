package com.bayaan.nativeapp.ui.reciters

import android.content.ActivityNotFoundException
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animate
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.core.ffi.FfiUploadRecordingType
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RecitationStyle
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.collection.CollectionDestructiveDialog
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.resilience.NetworkStatusMonitor
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.JuzStickyHeader
import com.bayaan.nativeapp.ui.surahs.NowPlayingBars
import com.bayaan.nativeapp.ui.surahs.SurahCard
import com.bayaan.nativeapp.ui.surahs.SurahInfoSheet
import com.bayaan.nativeapp.ui.surahs.SurahGlyphMap
import com.bayaan.nativeapp.ui.surahs.SurahListRow
import com.bayaan.nativeapp.ui.surahs.SurahOptionsDropdownMenu
import com.bayaan.nativeapp.ui.surahs.SurahOptionsModalSheet
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.uploads.ImportResult
import com.bayaan.nativeapp.ui.uploads.OrganizeRecitationSheet
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadImporter
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import java.util.Locale
import kotlin.math.roundToInt
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val PREF_RECITER_VIEW_MODE = "reciterProfileViewMode"
private const val PREF_RECITER_SORT_OPTION = "reciterProfileSortOption"
private const val UNEXPECTED_ERROR_KEY = "content:errors.unexpected"
private const val PROFILE_TABLET_MIN_DP = 600
private const val PROFILE_TABLE_MIN_DP = 720
private const val PROFILE_PINNED_HERO_WIDTH_DP = 448
private const val PROFILE_SPLIT_MIN_DP = PROFILE_PINNED_HERO_WIDTH_DP + PROFILE_TABLE_MIN_DP // 1168dp

/**
 * Canonical Rust `surah_task_id` matching `crates/bayaan-content/src/downloads.rs:1152-1153`
 * (`surah:{reciterId}:{rewayatId}:{%03d}` when non-blank, `surah:{reciterId}:{%03d}` when blank; `B-02`, `R2-m4`).
 */
internal fun canonicalSurahTaskId(
    reciterId: String,
    rewayatId: String,
    surahId: Int,
): String {
    val padded = String.format(Locale.US, "%03d", surahId)
    return if (rewayatId.isBlank()) {
        "surah:$reciterId:$padded"
    } else {
        "surah:$reciterId:$rewayatId:$padded"
    }
}

/**
 * Strictly scopes a [DownloadTaskProjection] to `(reciterId, rewayatId, surahId)` honoring Rust's
 * 3-digit zero-padded task IDs (`001`..`114`) and empty-`rewayatId` format so surahs 1–99 show
 * progress accurately and never bleed across Rewayat tabs (`B-02`, `R2-m4`).
 */
internal fun matchesSurahDownloadTask(
    task: DownloadTaskProjection,
    reciterId: String,
    rewayatId: String,
    surahId: Int,
): Boolean {
    val padded = String.format(Locale.US, "%03d", surahId)
    val exact = canonicalSurahTaskId(reciterId, rewayatId, surahId)
    if (task.taskId == exact) return true
    val prefix = if (rewayatId.isBlank()) {
        "surah:$reciterId:"
    } else {
        "surah:$reciterId:$rewayatId:"
    }
    if (!task.taskId.startsWith(prefix)) return false
    val remainder = task.taskId.removePrefix(prefix)
    return remainder == padded || remainder == surahId.toString()
}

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
    onRequestImportUpload: (() -> Unit)? = null,
    onRequestImportUploadForReciter: ((reciterId: String) -> Unit)? = null,
    engine: BayaanEngine? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val resolvedDownloads = remember(context, downloadExecutor) {
        resolveDownloadExecutor(context, downloadExecutor)
    }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val scope = rememberCoroutineScope()

    val playerState by playerBridge.uiState.collectAsStateWithLifecycle()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()
    val emptyTasksFlow = remember { MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap()) }
    val activeDownloadTasks by (resolvedDownloads?.tasks ?: emptyTasksFlow).collectAsStateWithLifecycle()

    var reciter by remember(reciterId) { mutableStateOf<FfiCatalogReciter?>(null) }
    var sortedRewayat by remember(reciterId) { mutableStateOf<List<FfiCatalogRewayahStream>>(emptyList()) }
    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var palettesBySurah by remember { mutableStateOf<Map<Int, List<String>>>(emptyMap()) }
    var uploads by remember(reciterId) { mutableStateOf<List<FfiUserUpload>>(emptyList()) }
    var loaded by remember(reciterId) { mutableStateOf(false) }

    var selectedTabIndex by rememberSaveable(reciterId) { mutableIntStateOf(1) }
    var tabInitialized by rememberSaveable(reciterId) { mutableStateOf(false) }
    // The rewayah tab chosen last. It stays in force while My Uploads is shown.
    var selectedRewayahIndex by rememberSaveable(reciterId) { mutableIntStateOf(1) }
    var built by remember(reciterId) { mutableStateOf<BuiltSurahs?>(null) }
    // Saved with the back-stack entry, so returning to the page keeps the scroll position.
    val listState = rememberLazyListState()
    var batchCodes by rememberSaveable(reciterId) { mutableStateOf(listOf<String>()) }
    var batchMessage by rememberSaveable(reciterId) { mutableStateOf<Pair<String, String>?>(null) }
    var enqueuingRewayat by remember(reciterId) { mutableStateOf(emptySet<String>()) }
    var removeDownloadTarget by remember { mutableStateOf<Pair<SurahMeta, FfiCatalogRewayahStream>?>(null) }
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

    var optionsTarget by remember { mutableStateOf<SurahMeta?>(null) }
    var dropdownSurahId by remember { mutableStateOf<Int?>(null) }
    var uploadOptionsTarget by remember { mutableStateOf<FfiUserUpload?>(null) }
    var organizeUploadTarget by remember { mutableStateOf<FfiUserUpload?>(null) }
    var playlistPickerTarget by remember { mutableStateOf<SurahMeta?>(null) }
    var deleteUploadTarget by remember { mutableStateOf<FfiUserUpload?>(null) }
    var uploadPlaylistTarget by remember { mutableStateOf<FfiUserUpload?>(null) }
    // The loved state of the upload whose options are open, by upload id; null until it is read.
    var optionsUploadLoved by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    var surahInfoId by rememberSaveable(reciterId) { mutableStateOf<Int?>(null) }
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
        val hydrated = withContext(Dispatchers.IO) {
            val resolved = runCatching {
                eng.getReciter(reciterId) ?: eng.getReciterBySlug(reciterId)
            }.getOrNull()

            val allSurahs = runCatching { eng.surahs().map { it.toAppSurahMeta() } }
                .getOrDefault(emptyList())
                .associateBy { it.id }

            val palettes = allSurahs.keys.associateWith { id ->
                runCatching { eng.meshPaletteForSurah(id.toUShort()).colors }.getOrDefault(emptyList())
            }

            var loadedListView: Boolean? = null
            var loadedSortMode: String? = null
            if (shouldReadPrefs) {
                val savedView = runCatching { eng.getPreference(PREF_RECITER_VIEW_MODE) }.getOrNull()
                val savedSort = runCatching { eng.getPreference(PREF_RECITER_SORT_OPTION) }.getOrNull()
                if (savedView != null) loadedListView = savedView != "card"
                if (savedSort != null) {
                    loadedSortMode = when (savedSort.lowercase(Locale.ROOT)) {
                        "desc" -> FfiSurahSortMode.DESC.name
                        "revelation", "rev" -> FfiSurahSortMode.REVELATION.name
                        else -> FfiSurahSortMode.ASC.name
                    }
                }
            }

            if (resolved != null) {
                val streams = runCatching { eng.sortReciterRewayatForProfile(resolved.id) }
                    .getOrNull()
                    ?.takeIf { it.isNotEmpty() }
                    ?: resolved.rewayat
                val fav = runCatching { eng.isFavoriteReciter(resolved.id) }.getOrDefault(false)
                val loved = readLovedSurahKeys(eng, resolved.id).orEmpty()
                val downloaded = runCatching {
                    eng.downloadsForReciterSorted(resolved.id)
                        .map { "${it.surahNumber}:${it.rewayatId}" }
                        .toSet()
                }.getOrDefault(emptySet())
                val reciterUploads = runCatching {
                    eng.listUserUploadsByReciter(resolved.id)
                }.getOrDefault(emptyList())

                val savedRewayahPref = readReciterRewayahPreference(eng, resolved.id)

                val initialTab = computeInitialTabIndex(
                    streams = streams,
                    catalogRewayat = resolved.rewayat,
                    initialRewayatId = initialRewayatId,
                    initialSurahId = initialSurahId,
                    savedRewayahPref = savedRewayahPref,
                )

                ReciterHydrationPayload(
                    resolved = resolved,
                    streams = streams,
                    allSurahs = allSurahs,
                    palettes = palettes,
                    loadedListView = loadedListView,
                    loadedSortMode = loadedSortMode,
                    isFavorite = fav,
                    lovedKeys = loved,
                    downloadedKeys = downloaded,
                    uploads = reciterUploads,
                    initialTab = initialTab,
                )
            } else {
                ReciterHydrationPayload(
                    resolved = null,
                    streams = emptyList(),
                    allSurahs = allSurahs,
                    palettes = palettes,
                    loadedListView = loadedListView,
                    loadedSortMode = loadedSortMode,
                    isFavorite = false,
                    lovedKeys = emptySet(),
                    downloadedKeys = emptySet(),
                    uploads = emptyList(),
                    initialTab = 1,
                )
            }
        }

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
            runCatching { eng.listUserUploadsByReciter(currentRec.id) }.getOrDefault(emptyList())
        }
        withContext(Dispatchers.Main.immediate) {
            uploads = refreshed
        }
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
    val activeRewayah: FfiCatalogRewayahStream? =
        sortedRewayat.getOrNull(selectedRewayahIndex.coerceIn(1, sortedRewayat.size.coerceAtLeast(1)) - 1)

    // Null until the list of this stream is built.
    fun readyList(streamId: String): BuiltSurahs? = built?.takeIf { it.streamId == streamId }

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

    fun surahDownloadProgress(surahId: Int, rewayatId: String): Float? {
        val recId = currentReciter?.id ?: return null
        return activeDownloadTasks.values
            .firstOrNull { task ->
                task.isActive && matchesSurahDownloadTask(task, recId, rewayatId, surahId)
            }
            ?.progress
    }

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
                    )
                }
            }
            readLovedSurahKeys(eng, targetReciter.id)?.let { lovedSurahKeys = it }
        }
    }

    // A download waits in the queue for a connection; say why nothing moves.
    fun warnIfOffline() {
        if (!networkMonitor.status.value.isConnected) {
            Toast.makeText(context, strings.get("common:status.offline"), Toast.LENGTH_SHORT).show()
        }
    }

    fun startDownload(surah: SurahMeta, stream: FfiCatalogRewayahStream) {
        val targetReciter = currentReciter ?: return
        val executor = resolvedDownloads ?: return
        // B-02: Snapshot Compose state on Main before entering Dispatchers.IO
        val surahTitle = surahDisplayName(surah, strings.isRtl)
        val reciterArtist = reciterLocalizedName(targetReciter, strings.isRtl)
        warnIfOffline()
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
        scope.launch {
            // Confirmed by the user: leaving the page must not drop it.
            val updated = withContext(NonCancellable + Dispatchers.IO) {
                runCatching {
                    eng.deleteDownloadedSurahAndFiles(
                        reciterId = targetReciter.id,
                        rewayatId = stream.id,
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
        if (isSurahDownloaded(surah.id, stream.id)) {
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
            saveBatch(running.copy(cancelled = true))
            val unfinished = running.taskIds.filter { tasks[it]?.isTerminal == false }
            scope.launch(Dispatchers.IO) { runCatching { executor.cancelAll(unfinished) } }
            return
        }
        val visibleIds = readyList(stream.id)?.visibleIds.orEmpty()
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
        warnIfOffline()
        enqueuingRewayat = enqueuingRewayat + stream.id
        // Saved before the queueing, which finishes even when the page is left during it. Ignored here
        // until then: the executor still lists how these ids ended last time.
        saveBatch(ReciterDownloadBatch(stream.id, missing.map { taskId(it) }))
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
                saveBatch(ReciterDownloadBatch(stream.id, taskIds, unqueued = unqueued))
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
        val ids = readyList(stream.id)?.visibleIds.orEmpty()
        if (ids.isEmpty()) return
        scope.launch {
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
                artworkUrl = targetReciter.imageUrl,
            )
            .copy(
                reciterId = targetReciter.id,
                rewayahId = resolveUploadRewayahId(upload, targetReciter.rewayat),
            )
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
            val eng = resolvedEngine ?: return
            val startedTrack = tracks[idx]
            scope.launch(Dispatchers.IO) {
                RustUploadsRepository(engine = eng, filesDir = context.filesDir).recordUploadPlayback(
                    upload = UserUpload.fromFfi(upload),
                    resolvedTitle = startedTrack.title,
                    resolvedArtist = startedTrack.artist,
                )
            }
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
            scope.launch(Dispatchers.IO) {
                runCatching {
                    eng.setPreference(PREF_RECITER_VIEW_MODE, if (listView) "list" else "card", System.currentTimeMillis())
                }
            }
        }
    }

    fun selectSort(mode: FfiSurahSortMode) {
        if (sortMode == mode) return
        sortModeName = mode.name
        resolvedEngine?.let { eng ->
            scope.launch(Dispatchers.IO) {
                val wire = when (mode) {
                    FfiSurahSortMode.ASC -> "asc"
                    FfiSurahSortMode.DESC -> "desc"
                    FfiSurahSortMode.REVELATION -> "revelation"
                }
                runCatching {
                    eng.setPreference(PREF_RECITER_SORT_OPTION, wire, System.currentTimeMillis())
                }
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
            CircularProgressIndicator(color = colors.readablePrimary)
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
        val paneWidthDp = maxWidth.value
        val isTablet = paneWidthDp >= PROFILE_TABLET_MIN_DP
        val useSplitLayout = paneWidthDp >= PROFILE_SPLIT_MIN_DP
        val listPaneWidthDp = if (useSplitLayout) paneWidthDp - PROFILE_PINNED_HERO_WIDTH_DP else paneWidthDp
        val useTableColumns = isListView && listPaneWidthDp >= PROFILE_TABLE_MIN_DP
        // A5B-R2-V02: Exact ReciterProfile.tsx pageMargin (`32dp` >= 900dp, `24dp` < 900dp tablet, `16dp` phone)
        val pageMargin = when {
            paneWidthDp >= 900f -> 32.dp
            isTablet -> 24.dp
            else -> 16.dp
        }
        val tableHorizontalInset = if (isTablet) (pageMargin - 12.dp).coerceAtLeast(0.dp) else 0.dp
        val rewayatTabHorizontalPadding = if (isTablet) (pageMargin - 12.dp).coerceAtLeast(0.dp) else 16.dp
        val cardColumns = remember(isTablet, listPaneWidthDp) {
            if (!isTablet) 2
            else ((listPaneWidthDp - pageMargin.value * 2f) / 162f).toInt().coerceAtLeast(3)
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
            val (list, listedIds) = withContext(Dispatchers.IO) {
                val baseIds = stream.surahList.map { it.toInt() }.let { ids ->
                    if (filterLoved) {
                        ids.filter { sid ->
                            "$sid:${stream.id}" in lovedSnapshot || "$sid:" in lovedSnapshot
                        }
                    } else {
                        ids
                    }
                }
                val baseSet = baseIds.toSet()

                if (trimmed.isNotEmpty()) {
                    val rankedHits = runCatching { eng.searchSurahs(trimmed, null, null) }
                        .getOrDefault(emptyList())
                        .map { it.surahId.toInt() }
                        .filter { it in baseSet }
                    val builtSearch = runCatching {
                        eng.buildSurahListItemsPreservingOrder(
                            surahIds = rankedHits.map { it.toUShort() },
                            isListView = listViewSnapshot,
                            numColumns = cols,
                            juzHeaders = false,
                        )
                    }.getOrNull()
                    builtSearch to rankedHits
                } else {
                    val builtSorted = runCatching {
                        eng.buildSurahListItems(
                            mode = sortSnapshot,
                            surahIdsOverride = baseIds.map { it.toUShort() },
                            isListView = listViewSnapshot,
                            numColumns = cols,
                            juzHeaders = listViewSnapshot && sortSnapshot != FfiSurahSortMode.REVELATION && baseIds.size > 10,
                        )
                    }.getOrNull()
                    val flatIds = builtSorted?.items
                        ?.filterIsInstance<FfiSurahListRow.SurahRow>()
                        ?.flatMap { r -> r.surahIds.map { it.toInt() } }
                        ?: baseIds
                    builtSorted to flatIds
                }
            }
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
                    scope.launch(Dispatchers.IO) {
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
                            palettesBySurah = palettesBySurah,
                            isListView = isListView,
                            cardColumns = cardColumns,
                            horizontalPadding = pageMargin,
                            currentUploadId = playerState.currentTrack?.uploadId,
                            isActivelyPlaying = playerState.isActivelyPlaying,
                            engine = resolvedEngine,
                            onPlayUpload = { upload -> playUpload(upload, uploads) },
                            onShowUploadOptions = { upload -> uploadOptionsTarget = upload },
                            onRequestImportUpload = when {
                                onRequestImportUploadForReciter != null -> {
                                    { onRequestImportUploadForReciter(currentReciter.id) }
                                }
                                resolvedEngine != null -> ::pickUploadForReciter
                                else -> onRequestImportUpload
                            },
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
                            CircularProgressIndicator(color = colors.readablePrimary)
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
                                    Column(modifier = rowModifier) {
                                        if (isListView) {
                                            val sid = row.surahIds.firstOrNull()?.toInt()
                                            val surah = sid?.let { surahsById[it] }
                                            if (surah != null) {
                                                val isCurrent = playerState.currentTrack?.surah == surah.id &&
                                                    playerState.currentTrack?.reciterId == currentReciter.id &&
                                                    (playerState.currentTrack?.rewayahId == null ||
                                                        playerState.currentTrack?.rewayahId == stream.id)
                                                val nextIsSurahRow = rows.getOrNull(rowIdx + 1) is FfiSurahListRow.SurahRow
                                                SurahListRow(
                                                    surah = surah,
                                                    paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                    onClick = { playFromSurah(surah.id, stream, visibleIds) },
                                                    modifier = Modifier.padding(horizontal = tableHorizontalInset),
                                                    onLongClick = { optionsTarget = surah },
                                                    onOptionsClick = {
                                                        if (isTablet) {
                                                            dropdownSurahId = surah.id
                                                        } else {
                                                            optionsTarget = surah
                                                        }
                                                    },
                                                    isCurrentTrack = isCurrent,
                                                    isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                                    isLoved = isSurahLoved(surah.id, stream.id),
                                                    isDownloaded = isSurahDownloaded(surah.id, stream.id),
                                                    downloadProgress = surahDownloadProgress(surah.id, stream.id),
                                                    tableColumns = useTableColumns,
                                                    optionsDropdownContent = if (isTablet && dropdownSurahId == surah.id) {
                                                        {
                                                            SurahOptionsDropdownMenu(
                                                                expanded = true,
                                                                onDismiss = { dropdownSurahId = null },
                                                                onPlayNow = { playFromSurah(surah.id, stream, visibleIds) },
                                                                onOpenInMushaf = { onOpenSurah(surah) },
                                                                onPlayNext = {
                                                                    scope.launch {
                                                                        val track = buildTracksForRewayah(currentReciter, stream, listOf(surah.id)).firstOrNull()
                                                                            ?: return@launch
                                                                        playerBridge.dispatch(AudioCommand.PlayNext(track = track))
                                                                    }
                                                                },
                                                                onAddToQueue = {
                                                                    scope.launch {
                                                                        val track = buildTracksForRewayah(currentReciter, stream, listOf(surah.id)).firstOrNull()
                                                                            ?: return@launch
                                                                        playerBridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                                                                    }
                                                                },
                                                                isLoved = isSurahLoved(surah.id, stream.id),
                                                                onToggleLove = { toggleLoveSurah(surah.id, stream) },
                                                                onAddToPlaylist = { playlistPickerTarget = surah },
                                                                isDownloaded = isSurahDownloaded(surah.id, stream.id),
                                                                isDownloading = surahDownloadProgress(surah.id, stream.id) != null,
                                                                downloadProgress = surahDownloadProgress(surah.id, stream.id),
                                                                onDownloadOrRemove = { downloadOrRemove(surah, stream) },
                                                                onLearnAboutSurah = { surahInfoId = surah.id },
                                                                onShare = {
                                                                    val msg = strings.format(
                                                                        "sheets:homeCardOptions.shareRecitation",
                                                                        mapOf(
                                                                            "reciter" to displayName,
                                                                            "surah" to surahDisplayName(surah, strings.isRtl),
                                                                            "appName" to "Bayaan",
                                                                        ),
                                                                    )
                                                                    val link = resolvedEngine?.let { eng ->
                                                                        runCatching {
                                                                            eng.buildUniversalLinkUrl(
                                                                                FfiDeepLinkRoute.ReciterRecitation(
                                                                                    slug = currentReciter.slug,
                                                                                    surah = surah.id.toUShort(),
                                                                                    rewayahId = stream.id,
                                                                                    startSeconds = null,
                                                                                ),
                                                                            )
                                                                        }.getOrNull()
                                                                    }
                                                                    launchSystemShareText(
                                                                        context,
                                                                        if (!link.isNullOrBlank()) "$msg\n$link" else msg,
                                                                    )
                                                                },
                                                            )
                                                        }
                                                    } else {
                                                        null
                                                    },
                                                )
                                                // A5B-V08, A5B-V09 & A5B-R2-V02: No dividers on phone; table row
                                                // hairlines indented to the title column (`pageMargin + 68dp`) per SurahList/index.tsx:534-539.
                                                if (useTableColumns && nextIsSurahRow) {
                                                    HorizontalDivider(
                                                        thickness = 0.5.dp,
                                                        color = colors.text(0.10f),
                                                        modifier = Modifier.padding(
                                                            start = pageMargin + 68.dp,
                                                            end = pageMargin,
                                                        ),
                                                    )
                                                }
                                            }
                                        } else {
                                            val horizontalCardGap = if (!isTablet && cardColumns == 2) {
                                                ((listPaneWidthDp - pageMargin.value * 2f) * 0.04f).coerceAtLeast(12f).dp
                                            } else {
                                                12.dp
                                            }
                                            Row(
                                                modifier = Modifier
                                                    .fillMaxWidth()
                                                    .padding(start = pageMargin, end = pageMargin, bottom = 12.dp),
                                                horizontalArrangement = Arrangement.spacedBy(horizontalCardGap),
                                            ) {
                                                for (col in 0 until cardColumns) {
                                                    val sid = row.surahIds.getOrNull(col)?.toInt()
                                                    val surah = sid?.let { surahsById[it] }
                                                    if (surah != null) {
                                                        // M-04: Scope card-view isCurrent check by rewayahId too
                                                        val isCurrent = playerState.currentTrack?.surah == surah.id &&
                                                            playerState.currentTrack?.reciterId == currentReciter.id &&
                                                            (playerState.currentTrack?.rewayahId == null ||
                                                                playerState.currentTrack?.rewayahId == stream.id)
                                                        SurahCard(
                                                            surah = surah,
                                                            paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                            onClick = { playFromSurah(surah.id, stream, visibleIds) },
                                                            onLongClick = { optionsTarget = surah },
                                                            onOptionsClick = { optionsTarget = surah },
                                                            isCurrentTrack = isCurrent,
                                                            isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                                            isLoved = isSurahLoved(surah.id, stream.id),
                                                            isDownloaded = isSurahDownloaded(surah.id, stream.id),
                                                            modifier = Modifier.weight(1f),
                                                        )
                                                    } else {
                                                        Spacer(modifier = Modifier.weight(1f))
                                                    }
                                                }
                                            }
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
            val heroColumnTopInset = 56.dp
            Box(modifier = Modifier.fillMaxSize()) {
                Row(modifier = Modifier.fillMaxSize()) {
                    Column(
                        modifier = Modifier
                            .width(PROFILE_PINNED_HERO_WIDTH_DP.dp)
                            .fillMaxHeight()
                            .background(colors.background)
                            .statusBarsPadding()
                            .verticalScroll(rememberScrollState())
                            .padding(top = heroColumnTopInset, bottom = bottomChromePadding + 24.dp),
                    ) {
                        TabletReciterHero(
                            reciter = currentReciter,
                            displayName = displayName,
                            surahCount = totalSurahsForHeader,
                            rewayatCount = sortedRewayat.size,
                            avatarSizeDp = 240,
                            horizontalMargin = pageMargin,
                            isFavorite = isFavoriteReciter,
                            allDownloaded = allShownDownloaded,
                            downloadProgress = batchDownloadProgress,
                            onPlayAll = { playAll(shuffle = false) },
                            onShuffle = { playAll(shuffle = true) },
                            onToggleFavorite = ::toggleFavorite,
                            onDownloadAll = { activeRewayah?.let { downloadAllVisible(it) } },
                        )
                    }
                    if (isFirstListPending) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight(),
                            contentAlignment = Alignment.Center,
                        ) {
                            CircularProgressIndicator(color = colors.readablePrimary)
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
                )
                if (isFirstListPending) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth(),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(color = colors.readablePrimary)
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
                                TabletReciterHero(
                                    reciter = currentReciter,
                                    displayName = displayName,
                                    surahCount = totalSurahsForHeader,
                                    rewayatCount = sortedRewayat.size,
                                    avatarSizeDp = if (paneWidthDp >= 900f) 240 else 200,
                                    horizontalMargin = pageMargin,
                                    isFavorite = isFavoriteReciter,
                                    allDownloaded = allShownDownloaded,
                                    downloadProgress = batchDownloadProgress,
                                    onPlayAll = { playAll(shuffle = false) },
                                    onShuffle = { playAll(shuffle = true) },
                                    onToggleFavorite = ::toggleFavorite,
                                    onDownloadAll = { activeRewayah?.let { downloadAllVisible(it) } },
                                )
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

    // Surah Options Modal Sheet (phone tap/long-press & tablet long-press)
    val optSurah = optionsTarget
    val optStream = activeRewayah
    if (optSurah != null && optStream != null) {
        val loved = isSurahLoved(optSurah.id, optStream.id)
        val downloaded = isSurahDownloaded(optSurah.id, optStream.id)
        val downloading = surahDownloadProgress(optSurah.id, optStream.id) != null
        val shareText = bayaanString(
            "sheets:homeCardOptions.shareRecitation",
            mapOf(
                "reciter" to displayName,
                "surah" to surahDisplayName(optSurah, strings.isRtl),
                "appName" to "Bayaan",
            ),
        )
        val shareUrl = remember(currentReciter.slug, optSurah.id, optStream.id, resolvedEngine) {
            resolvedEngine?.let { eng ->
                runCatching {
                    eng.buildUniversalLinkUrl(
                        FfiDeepLinkRoute.ReciterRecitation(
                            slug = currentReciter.slug,
                            surah = optSurah.id.toUShort(),
                            rewayahId = optStream.id,
                            startSeconds = null,
                        ),
                    )
                }.getOrNull()
            }
        }

        SurahOptionsModalSheet(
            surah = optSurah,
            onDismiss = { optionsTarget = null },
            onPlayNow = { playFromSurah(optSurah.id, optStream, shownIds) },
            onOpenInMushaf = { onOpenSurah(optSurah) },
            onPlayNext = {
                scope.launch {
                    val track = buildTracksForRewayah(currentReciter, optStream, listOf(optSurah.id)).firstOrNull()
                        ?: return@launch
                    playerBridge.dispatch(AudioCommand.PlayNext(track = track))
                }
            },
            onAddToQueue = {
                scope.launch {
                    val track = buildTracksForRewayah(currentReciter, optStream, listOf(optSurah.id)).firstOrNull()
                        ?: return@launch
                    playerBridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                }
            },
            isLoved = loved,
            onToggleLove = { toggleLoveSurah(optSurah.id, optStream) },
            onAddToPlaylist = { playlistPickerTarget = optSurah },
            isDownloaded = downloaded,
            isDownloading = downloading,
            downloadProgress = surahDownloadProgress(optSurah.id, optStream.id),
            onDownloadOrRemove = { downloadOrRemove(optSurah, optStream) },
            onShare = {
                val payload = if (!shareUrl.isNullOrBlank()) "$shareText\n$shareUrl" else shareText
                launchSystemShareText(context, payload)
            },
        )
    }

    // Upload Options Sheet (m-01)
    val optUpload = uploadOptionsTarget
    if (optUpload != null) {
        val optUploadSurah = optUpload.surahNumber?.toInt()?.let { surahsById[it] }
        // Loved and playlist entries are stored by surah and reciter (`uploadOptions.tsx`).
        val canCollect = optUploadSurah != null && !optUpload.reciterId.isNullOrBlank()
        AdaptiveActionSheet(
            onDismiss = { uploadOptionsTarget = null },
            title = uploadDisplayTitle(optUpload),
            tabletPresentation = TabletSheetPresentation.MENU,
        ) {
            Column(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState()),
            ) {
                UploadOptionActionRow(
                    label = bayaanString("sheets:options.playNow"),
                    onClick = {
                        uploadOptionsTarget = null
                        playUpload(optUpload, uploads)
                    },
                )
                UploadOptionActionRow(
                    label = bayaanString("player:queue.playNext"),
                    onClick = {
                        uploadOptionsTarget = null
                        playerBridge.dispatch(AudioCommand.PlayNext(track = buildUploadTrack(optUpload, currentReciter)))
                    },
                )
                UploadOptionActionRow(
                    label = bayaanString("sheets:options.addToQueue"),
                    onClick = {
                        uploadOptionsTarget = null
                        playerBridge.dispatch(
                            AudioCommand.AddToQueue(tracks = listOf(buildUploadTrack(optUpload, currentReciter))),
                        )
                    },
                )
                if (canCollect && resolvedEngine != null) {
                    val isLoved = optionsUploadLoved?.takeIf { it.first == optUpload.id }?.second
                    if (isLoved != null) {
                        UploadOptionActionRow(
                            label = bayaanString(
                                if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved",
                            ),
                            onClick = {
                                uploadOptionsTarget = null
                                toggleLoveUpload(optUpload)
                            },
                        )
                    }
                    UploadOptionActionRow(
                        label = bayaanString("sheets:options.addToCollection"),
                        onClick = {
                            uploadOptionsTarget = null
                            uploadPlaylistTarget = optUpload
                        },
                    )
                }
                if (resolvedEngine != null) {
                    UploadOptionActionRow(
                        label = bayaanString("player:uploadPlaceholder.editDetails"),
                        onClick = {
                            uploadOptionsTarget = null
                            organizeUploadTarget = optUpload
                        },
                    )
                }
                if (optUploadSurah != null) {
                    UploadOptionActionRow(
                        label = bayaanString("sheets:options.learnAboutSurah"),
                        onClick = {
                            uploadOptionsTarget = null
                            surahInfoId = optUploadSurah.id
                        },
                    )
                }
                UploadOptionActionRow(
                    label = bayaanString("common:actions.delete"),
                    destructive = true,
                    onClick = {
                        uploadOptionsTarget = null
                        deleteUploadTarget = optUpload
                    },
                )
            }
        }
    }

    val playlistUpload = uploadPlaylistTarget
    val playlistUploadSurah = playlistUpload?.surahNumber?.toInt()
    val playlistUploadReciter = playlistUpload?.reciterId
    if (playlistUpload != null && playlistUploadSurah != null && playlistUploadReciter != null) {
        PlaylistPickerDialog(
            surahId = playlistUploadSurah,
            reciterId = playlistUploadReciter,
            // As in React Native, an upload is stored without a rewayah: its own id names it.
            rewayatId = null,
            onDismiss = { uploadPlaylistTarget = null },
            engine = resolvedEngine,
            userRecitationId = playlistUpload.id,
        )
    }

    surahInfoId?.let { surahsById[it] }?.let { surah ->
        SurahInfoSheet(surah = surah, onDismiss = { surahInfoId = null })
    }

    val uploadToDelete = deleteUploadTarget
    if (uploadToDelete != null) {
        CollectionDestructiveDialog(
            title = bayaanString("sheets:uploads.deleteTitle"),
            message = bayaanString(
                "sheets:uploads.deleteMessage",
                mapOf("title" to uploadDisplayTitle(uploadToDelete)),
            ),
            confirmLabel = bayaanString("common:actions.delete"),
            cancelLabel = bayaanString("common:actions.cancel"),
            onDismiss = { deleteUploadTarget = null },
            onConfirm = { deleteUpload(uploadToDelete) },
        )
    }

    removeDownloadTarget?.let { (surah, stream) ->
        CollectionDestructiveDialog(
            title = bayaanString("sheets:downloadOptions.removeTitle"),
            message = bayaanString("sheets:downloadOptions.removeMessage"),
            confirmLabel = bayaanString("common:actions.remove"),
            cancelLabel = bayaanString("common:actions.cancel"),
            onDismiss = { removeDownloadTarget = null },
            onConfirm = { removeDownload(surah, stream) },
        )
    }

    batchMessage?.let { (title, message) ->
        ReciterNoticeDialog(title = title, message = message, onDismiss = { batchMessage = null })
    }

    // Organize / Edit Recitation Sheet for Reciter Profile uploads (R2-m1)
    val editUpload = organizeUploadTarget
    if (editUpload != null && resolvedEngine != null) {
        val uploadsRepo = remember(resolvedEngine, context) {
            RustUploadsRepository(engine = resolvedEngine, filesDir = context.filesDir)
        }
        OrganizeRecitationSheet(
            upload = remember(editUpload) { UserUpload.fromFfi(editUpload) },
            repository = uploadsRepo,
            onDismiss = { organizeUploadTarget = null },
            onSave = { draft ->
                val targetId = editUpload.id
                val recId = currentReciter.id
                val fallbackUploads = uploads
                organizeUploadTarget = null
                scope.launch {
                    val refreshed = withContext(Dispatchers.IO) {
                        runCatching {
                            uploadsRepo.organizeUpload(targetId, draft)
                            resolvedEngine.listUserUploadsByReciter(recId)
                        }.getOrDefault(fallbackUploads)
                    }
                    withContext(Dispatchers.Main.immediate) {
                        uploads = refreshed
                    }
                }
            },
            onDelete = {
                organizeUploadTarget = null
                deleteUploadTarget = editUpload
            },
        )
    }

    // Rust UserDb Playlist Picker Dialog
    val plSurah = playlistPickerTarget
    if (plSurah != null) {
        PlaylistPickerDialog(
            surahId = plSurah.id,
            reciterId = currentReciter.id,
            rewayatId = activeRewayah?.id,
            onDismiss = { playlistPickerTarget = null },
            engine = resolvedEngine,
        )
    }
}

@Composable
private fun UploadOptionActionRow(
    label: String,
    onClick: () -> Unit,
    destructive: Boolean = false,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            style = type.style(15f, FontWeight.Medium),
            color = if (destructive) colors.error else colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/**
 * Top navigation row matching `develop-ref/components/reciter-profile/components/NavigationButtons/index.tsx`
 * (`A5B-V03`): auto-mirrored `24dp` `arrow-left` on start; `20dp` Feather `share` + `16dp` gap +
 * `20dp` Feather `search` on trailing end.
 */
@Composable
private fun ReciterProfileTopBar(
    onBack: () -> Unit,
    onShare: () -> Unit,
    onToggleSearch: () -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    titleAlpha: () -> Float = { 0f },
) {
    val colors = Bayaan.colors
    val isTitleShown by remember(titleAlpha) { derivedStateOf { titleAlpha() > 0f } }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.background)
            .padding(horizontal = 7.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(onClick = onBack, modifier = Modifier.size(40.dp)) {
            Icon(
                imageVector = A5FeatherIcons.ArrowLeft,
                contentDescription = bayaanString("common:actions.back"),
                tint = colors.text,
                modifier = Modifier.size(24.dp),
            )
        }
        if (title != null) {
            Text(
                text = title,
                style = Bayaan.type.style(16f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .weight(1f)
                    .padding(horizontal = 8.dp)
                    .graphicsLayer { alpha = titleAlpha() }
                    // Not read out while it cannot be seen.
                    .then(
                        if (!isTitleShown) {
                            Modifier.clearAndSetSemantics {}
                        } else {
                            Modifier.testTag("reciter_profile_top_title")
                        },
                    ),
            )
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.padding(end = 1.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(
                        role = Role.Button,
                        onClickLabel = bayaanString("common:actions.share"),
                        onClick = onShare,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Share,
                    contentDescription = bayaanString("common:actions.share"),
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .clickable(
                        role = Role.Button,
                        onClickLabel = bayaanString("common:actions.search"),
                        onClick = onToggleSearch,
                    )
                    .testTag("reciter_profile_search_button"),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Search,
                    contentDescription = bayaanString("common:actions.search"),
                    tint = colors.text,
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}

/**
 * Authoritative flat solid Phone `ReciterHeader` + `ActionButtons` matching
 * `develop-ref/components/reciter-profile/components/ReciterHeader/index.tsx` & `ActionButtons/index.tsx`
 * (`A5B-V12`).
 */
@Composable
private fun PhoneFlatReciterHeader(
    reciter: FfiCatalogReciter,
    displayName: String,
    surahCount: Int,
    rewayatCount: Int,
    isFavorite: Boolean,
    allDownloaded: Boolean,
    downloadProgress: Float?,
    onPlayAll: () -> Unit,
    onShuffle: () -> Unit,
    onToggleFavorite: () -> Unit,
    onDownloadAll: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val surahsText = bayaanPlural("player:reciterProfile.surahCount", surahCount.toLong())
    val rewayatText = bayaanPlural("player:reciterProfile.rewayatCount", rewayatCount.toLong())
    val cancelDownloadLabel = "${bayaanString("common:actions.cancel")} ${bayaanString("common:actions.download")}"

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.background)
            .padding(horizontal = 20.dp)
            .padding(top = 6.dp, bottom = 14.dp),
    ) {
        // 48dp squircle portrait + inline 12sp SemiBold metadata (ReciterHeader/index.tsx:93-116, A5B-R2-V05)
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            ReciterPortrait(
                imageUrl = reciter.imageUrl,
                reciterName = reciter.name,
                displayName = displayName,
                shape = RoundedCornerShape(12.dp),
                iconSize = 24.dp,
                modifier = Modifier.size(48.dp),
            )
            Text(
                text = "$surahsText · $rewayatText",
                style = type.style(12f, FontWeight.SemiBold),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        Spacer(modifier = Modifier.height(14.dp))

        // 32sp ExtraBold reciter title (38sp lineHeight, -0.5sp LTR letterSpacing via BayaanType)
        Text(
            text = displayName,
            style = type.style(32f, FontWeight.ExtraBold, lineHeight = 38f, letterSpacing = (-0.5).sp),
            color = colors.text,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
        )

        Spacer(modifier = Modifier.height(20.dp))

        // Full-width 50dp solid Play All CTA (15sp ExtraBold)
        Surface(
            onClick = onPlayAll,
            shape = RoundedCornerShape(12.dp),
            color = colors.text,
            modifier = Modifier
                .fillMaxWidth()
                .height(50.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxSize(),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Play,
                    contentDescription = null,
                    tint = colors.background,
                    modifier = Modifier.size(15.dp),
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = bayaanString("player:reciterProfile.playAll"),
                    style = type.style(15f, FontWeight.ExtraBold),
                    color = colors.background,
                )
            }
        }

        Spacer(modifier = Modifier.height(8.dp))

        // 3 equal 44dp outlined action buttons: 12dp radius, 1dp text@16% border, 13sp Bold
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            OutlinedActionButton(
                label = bayaanString("common:actions.shuffle"),
                onClick = onShuffle,
                modifier = Modifier.weight(1f),
                leading = {
                    BayaanIconImage(
                        icon = BayaanIcon.Shuffle,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                },
            )
            OutlinedActionButton(
                label = bayaanString(
                    if (isFavorite) "player:reciterProfile.favorited" else "player:reciterProfile.favorite",
                ),
                onClick = onToggleFavorite,
                modifier = Modifier.weight(1f),
                leading = {
                    BayaanIconImage(
                        icon = BayaanIcon.Star,
                        contentDescription = null,
                        filled = isFavorite,
                        tint = if (isFavorite) FavoriteGoldColor else colors.text,
                        modifier = Modifier.size(16.dp),
                    )
                },
            )
            OutlinedActionButton(
                label = if (downloadProgress != null) {
                    strings.format(
                        "sheets:percent",
                        mapOf("value" to strings.formatNumber((downloadProgress * 100).roundToInt())),
                    )
                } else {
                    bayaanString(
                        if (allDownloaded) "player:reciterProfile.downloaded" else "common:actions.download",
                    )
                },
                onClick = onDownloadAll,
                modifier = Modifier
                    .weight(1f)
                    .then(
                        if (downloadProgress != null) {
                            Modifier.semantics { contentDescription = cancelDownloadLabel }
                        } else {
                            Modifier
                        },
                    ),
                leading = {
                    if (downloadProgress != null) {
                        CircularProgressIndicator(
                            progress = { downloadProgress.coerceIn(0f, 1f) },
                            modifier = Modifier.size(15.dp),
                            strokeWidth = 2.dp,
                            color = colors.text,
                            trackColor = colors.text(0.18f),
                        )
                    } else {
                        BayaanIconImage(
                            icon = if (allDownloaded) BayaanIcon.Check else BayaanIcon.Download,
                            contentDescription = null,
                            tint = colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                },
            )
        }
    }
}

@Composable
private fun OutlinedActionButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leading: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(12.dp),
        color = Color.Transparent,
        border = BorderStroke(1.dp, colors.text(0.16f)),
        modifier = modifier.height(44.dp),
    ) {
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 8.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            leading()
            Spacer(modifier = Modifier.width(5.dp))
            Text(
                text = label,
                style = type.style(13f, FontWeight.Bold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Authoritative start-aligned Tablet Reciter Hero matching
 * `develop-ref/components/reciter-profile/components/TabletReciterHero.tsx` (`A5B-V09`):
 * Start-aligned `200dp`/`240dp` circular avatar, `RECITER` overline, `34sp` ExtraBold title,
 * `22dp`-radius Play All (`minWidth = 140dp`) + `1.5dp text@16%` Shuffle + borderless `44dp`
 * `text@6%` circular Favorite & Download buttons.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TabletReciterHero(
    reciter: FfiCatalogReciter,
    displayName: String,
    surahCount: Int,
    rewayatCount: Int,
    avatarSizeDp: Int,
    horizontalMargin: Dp,
    isFavorite: Boolean,
    allDownloaded: Boolean,
    downloadProgress: Float?,
    onPlayAll: () -> Unit,
    onShuffle: () -> Unit,
    onToggleFavorite: () -> Unit,
    onDownloadAll: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val surahsText = bayaanPlural("player:reciterProfile.surahCount", surahCount.toLong())
    val rewayatText = bayaanPlural("player:reciterProfile.rewayatCount", rewayatCount.toLong())
    val cancelDownloadLabel = "${bayaanString("common:actions.cancel")} ${bayaanString("common:actions.download")}"
    val reciterOverline = bayaanString("common:terms.reciter").let { raw ->
        if (strings.isRtl) raw else raw.uppercase(Locale.getDefault())
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.background)
            .padding(start = horizontalMargin, end = horizontalMargin, bottom = 20.dp),
        horizontalAlignment = Alignment.Start,
    ) {
        ReciterPortrait(
            imageUrl = reciter.imageUrl,
            reciterName = reciter.name,
            displayName = displayName,
            shape = CircleShape,
            iconSize = (avatarSizeDp * 0.30f).dp,
            modifier = Modifier.size(avatarSizeDp.dp),
        )
        Spacer(modifier = Modifier.height(20.dp))
        Text(
            text = reciterOverline,
            style = type.style(12f, FontWeight.Bold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            textAlign = TextAlign.Start,
        )
        Spacer(modifier = Modifier.height(6.dp))
        Text(
            text = displayName,
            style = type.style(34f, FontWeight.ExtraBold, lineHeight = 40f, letterSpacing = (-0.5).sp),
            color = colors.text,
            textAlign = TextAlign.Start,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        Spacer(modifier = Modifier.height(6.dp))
        Text(
            text = "$surahsText · $rewayatText",
            style = type.style(13f, FontWeight.SemiBold),
            color = colors.textSecondary,
            textAlign = TextAlign.Start,
        )
        Spacer(modifier = Modifier.height(18.dp))

        // Wraps in a narrow column or with large text (`TabletReciterHero.tsx` `actions`).
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // Pill Play All (minWidth = 140dp, 22dp radius, 15sp Bold, 20dp h-pad, 8dp gap)
            Surface(
                onClick = onPlayAll,
                shape = RoundedCornerShape(22.dp),
                color = colors.text,
                modifier = Modifier
                    .widthIn(min = 140.dp)
                    .height(44.dp),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Play,
                        contentDescription = null,
                        tint = colors.background,
                        modifier = Modifier.size(15.dp),
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = bayaanString("player:reciterProfile.playAll"),
                        style = type.style(15f, FontWeight.Bold),
                        color = colors.background,
                    )
                }
            }

            // Pill Outlined Shuffle (1.5dp text@16% border, 22dp radius, 15sp Bold, 20dp h-pad, 8dp gap)
            Surface(
                onClick = onShuffle,
                shape = RoundedCornerShape(22.dp),
                color = Color.Transparent,
                border = BorderStroke(1.5.dp, colors.text(0.16f)),
                modifier = Modifier.height(44.dp),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Shuffle,
                        contentDescription = null,
                        tint = colors.text,
                        modifier = Modifier.size(15.dp),
                    )
                    Text(
                        text = bayaanString("common:actions.shuffle"),
                        style = type.style(15f, FontWeight.Bold),
                        color = colors.text,
                    )
                }
            }

            // Borderless 44dp circular Favorite (text@6% fill, #FFD700 active, 20dp icon)
            Surface(
                onClick = onToggleFavorite,
                shape = CircleShape,
                color = colors.text(0.06f),
                modifier = Modifier.size(44.dp),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    BayaanIconImage(
                        icon = BayaanIcon.Star,
                        contentDescription = bayaanString("player:reciterProfile.favorite"),
                        filled = isFavorite,
                        tint = if (isFavorite) FavoriteGoldColor else colors.text,
                        modifier = Modifier.size(20.dp),
                    )
                }
            }

            // Borderless 44dp circular Download (text@6% fill, 20dp progress / 21dp downloaded / 19dp icon)
            Surface(
                onClick = onDownloadAll,
                shape = CircleShape,
                color = colors.text(0.06f),
                modifier = Modifier.size(44.dp),
            ) {
                Box(contentAlignment = Alignment.Center) {
                    if (downloadProgress != null) {
                        CircularProgressIndicator(
                            progress = { downloadProgress.coerceIn(0f, 1f) },
                            modifier = Modifier
                                .size(20.dp)
                                .semantics { contentDescription = cancelDownloadLabel },
                            strokeWidth = 2.dp,
                            color = colors.text,
                            trackColor = colors.text(0.18f),
                        )
                    } else if (allDownloaded) {
                        Icon(
                            imageVector = A5FeatherIcons.ArrowDownCircle,
                            contentDescription = bayaanString("player:reciterProfile.downloaded"),
                            tint = colors.text,
                            modifier = Modifier.size(21.dp),
                        )
                    } else {
                        BayaanIconImage(
                            icon = BayaanIcon.Download,
                            contentDescription = bayaanString("common:actions.download"),
                            tint = colors.text,
                            modifier = Modifier.size(19.dp),
                        )
                    }
                }
            }
        }
    }
}

/**
 * Tab 0 (`My Uploads`) matching `develop-ref/components/reciter-profile/components/UploadsTabContent.tsx`
 * & `UploadCard.tsx` (`m-01`): Card + List modes, active `NowPlayingBars`, `rewayah · style · duration`
 * metadata subtitle, verse/recordingType/category tag chips, and `•••` / long-press options.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun UploadsTabSection(
    uploads: List<FfiUserUpload>,
    surahsById: Map<Int, SurahMeta>,
    palettesBySurah: Map<Int, List<String>>,
    isListView: Boolean,
    cardColumns: Int,
    horizontalPadding: Dp,
    currentUploadId: String?,
    isActivelyPlaying: Boolean,
    engine: BayaanEngine?,
    onPlayUpload: (FfiUserUpload) -> Unit,
    onShowUploadOptions: (FfiUserUpload) -> Unit,
    onRequestImportUpload: (() -> Unit)?,
    isImportingUpload: Boolean = false,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()

    fun formatUploadSubtitle(upload: FfiUserUpload): String {
        val parts = mutableListOf<String>()
        if (upload.surahNumber == null && upload.title.isNullOrBlank()) {
            parts += strings.get("player:uploads.untagged")
        } else {
            upload.rewayah?.takeIf { it.isNotBlank() }?.let { raw ->
                parts += localizedRewayahShortName(raw, null, raw, engine, strings)
            }
            upload.style?.takeIf { it.isNotBlank() }?.let { rawStyle ->
                val locStyle = localizedRecitationStyle(RecitationStyle.UNKNOWN, rawStyle, strings)
                    ?: rawStyle.replaceFirstChar { it.uppercaseChar() }
                parts += locStyle
            }
        }
        upload.durationMs?.takeIf { it > 0uL }?.let { ms ->
            val totalSecs = ms.toLong() / 1000L
            val mins = totalSecs / 60L
            val secs = totalSecs % 60L
            val minStr = strings.formatNumber(mins)
            val secStr = if (secs < 10L) {
                strings.formatNumber(0L) + strings.formatNumber(secs)
            } else {
                strings.formatNumber(secs)
            }
            parts += "$minStr:$secStr"
        }
        return parts.joinToString(" · ")
    }

    fun buildUploadTags(upload: FfiUserUpload): List<String> = buildList {
        if (upload.startVerse != null) {
            val s = upload.startVerse!!.toInt()
            val e = upload.endVerse?.toInt()
            add(
                if (e != null) {
                    "${strings.formatNumber(s)}-${strings.formatNumber(e)}"
                } else {
                    strings.format("player:queue.verseShort", mapOf("verse" to strings.formatNumber(s)))
                },
            )
        }
        when (upload.recordingType) {
            FfiUploadRecordingType.SALAH -> add(strings.get("player:uploads.recordingType.salah"))
            FfiUploadRecordingType.STUDIO -> add(strings.get("player:uploads.recordingType.studio"))
            null -> Unit
        }
        when (upload.category) {
            FfiUserUploadCategory.DUA -> add(strings.get("collection:uploadsScreen.category.dua"))
            FfiUserUploadCategory.LECTURE -> add(strings.get("collection:uploadsScreen.category.lecture"))
            FfiUserUploadCategory.TAFSIR -> add(strings.get("collection:uploadsScreen.category.tafsir"))
            FfiUserUploadCategory.OTHER -> add(strings.get("collection:uploadsScreen.category.other"))
            null -> Unit
        }
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (onRequestImportUpload != null) {
            Surface(
                onClick = onRequestImportUpload,
                enabled = !isImportingUpload,
                shape = RoundedCornerShape(12.dp),
                color = colors.text(0.06f),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.Center,
                ) {
                    if (isImportingUpload) {
                        CircularProgressIndicator(
                            color = colors.textSecondary,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(16.dp),
                        )
                    } else {
                        BayaanIconImage(
                            icon = BayaanIcon.Plus,
                            contentDescription = null,
                            tint = colors.textSecondary,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = bayaanString("player:uploads.addRecitation"),
                        style = type.style(13f, FontWeight.SemiBold),
                        color = colors.textSecondary,
                    )
                }
            }
        }

        if (uploads.isEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 40.dp, horizontal = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = A5FeatherIcons.Mic,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(40.dp),
                )
                Text(
                    text = bayaanString("player:uploads.emptyTitle"),
                    style = type.style(16f, FontWeight.Bold),
                    color = colors.text,
                )
                Text(
                    text = bayaanString("player:uploads.emptySubtitle"),
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
        } else if (!isListView) {
            // Card View matching UploadCard.tsx (m-01)
            val cols = cardColumns.coerceAtLeast(2)
            uploads.chunked(cols).forEach { rowUploads ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    for (c in 0 until cols) {
                        val upload = rowUploads.getOrNull(c)
                        if (upload != null) {
                            val surah = upload.surahNumber?.toInt()?.let { surahsById[it] }
                            val primaryTitle = uploadDisplayTitle(upload, surah, strings.isRtl)
                            val subtitle = formatUploadSubtitle(upload)
                            val tags = buildUploadTags(upload)
                            val isCurrent = currentUploadId == upload.id
                            val cardShape = RoundedCornerShape(12.dp)
                            val titleStyle = type.style(12f, FontWeight.Bold)
                            val activeTitleStyle = remember(titleStyle, surah?.id) {
                                activeSurahTitleStyle(titleStyle, surah?.id ?: 1)
                            }
                            val gradient = Brush.linearGradient(
                                listOf(
                                    colors.textSecondary.copy(alpha = 0.08f),
                                    colors.textSecondary.copy(alpha = 0.03f),
                                ),
                            )

                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .heightIn(min = 130.dp)
                                    .clip(cardShape)
                                    .background(gradient)
                                    .combinedClickable(
                                        onClick = { onPlayUpload(upload) },
                                        onLongClick = {
                                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                            onShowUploadOptions(upload)
                                        },
                                    )
                                    .padding(10.dp),
                            ) {
                                Column(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(4.dp),
                                ) {
                                    Icon(
                                        imageVector = A5FeatherIcons.Music,
                                        contentDescription = null,
                                        tint = colors.textSecondary,
                                        modifier = Modifier.size(22.dp),
                                    )
                                    Text(
                                        text = primaryTitle,
                                        style = if (isCurrent) activeTitleStyle else titleStyle,
                                        color = if (isCurrent) Color.Unspecified else colors.text,
                                        textAlign = TextAlign.Center,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    val glyph = surah?.let { SurahGlyphMap.glyphFor(it.id) }.orEmpty()
                                    if (glyph.isNotEmpty()) {
                                        Text(
                                            text = glyph,
                                            fontFamily = glyphFont,
                                            fontSize = 14.sp,
                                            color = colors.textSecondary,
                                            maxLines = 1,
                                        )
                                    } else if (subtitle.isNotBlank()) {
                                        Text(
                                            text = subtitle,
                                            style = type.style(9f, FontWeight.Medium),
                                            color = colors.textSecondary,
                                            textAlign = TextAlign.Center,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                    if (tags.isNotEmpty()) {
                                        Row(
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            tags.take(2).forEach { tag ->
                                                Box(
                                                    modifier = Modifier
                                                        .clip(RoundedCornerShape(4.dp))
                                                        .background(colors.text(0.06f))
                                                        .padding(horizontal = 5.dp, vertical = 2.dp),
                                                ) {
                                                    Text(
                                                        text = tag,
                                                        style = type.style(8f, FontWeight.SemiBold),
                                                        color = colors.textSecondary,
                                                        maxLines = 1,
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                                if (isCurrent) {
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.BottomEnd)
                                            .padding(2.dp),
                                    ) {
                                        NowPlayingBars(
                                            isPlaying = isActivelyPlaying,
                                            paletteHexColors = surah?.let { palettesBySurah[it.id] }.orEmpty(),
                                        )
                                    }
                                }
                            }
                        } else {
                            Spacer(modifier = Modifier.weight(1f))
                        }
                    }
                }
            }
        } else {
            // List View matching UploadsTabContent.tsx (m-01)
            uploads.forEach { upload ->
                val surah = upload.surahNumber?.toInt()?.let { surahsById[it] }
                val primaryTitle = when {
                    surah != null -> "${bayaanNumber(surah.id)}. ${surahDisplayName(surah, strings.isRtl)}"
                    !upload.title.isNullOrBlank() -> upload.title!!
                    else -> File(upload.originalFilename).nameWithoutExtension
                }
                val subtitle = formatUploadSubtitle(upload)
                val tags = buildUploadTags(upload)
                val isCurrent = currentUploadId == upload.id
                val titleStyle = type.style(13f, FontWeight.Bold)
                val activeTitleStyle = remember(titleStyle, surah?.id) {
                    activeSurahTitleStyle(titleStyle, surah?.id ?: 1)
                }
                val moreOptionsLabel = bayaanString("home:surahItem.moreOptions")

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(10.dp))
                            .combinedClickable(
                                onClick = { onPlayUpload(upload) },
                                onLongClick = {
                                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                    onShowUploadOptions(upload)
                                },
                            )
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .background(colors.text(0.06f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = A5FeatherIcons.Music,
                                contentDescription = null,
                                tint = colors.textSecondary,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Text(
                                    text = primaryTitle,
                                    style = if (isCurrent) activeTitleStyle else titleStyle,
                                    color = if (isCurrent) Color.Unspecified else colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f, fill = false),
                                )
                                tags.take(2).forEach { tag ->
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(4.dp))
                                            .background(colors.text(0.06f))
                                            .padding(horizontal = 6.dp, vertical = 1.dp),
                                    ) {
                                        Text(
                                            text = tag,
                                            style = type.style(9f, FontWeight.SemiBold),
                                            color = colors.textSecondary,
                                            maxLines = 1,
                                        )
                                    }
                                }
                            }
                            if (subtitle.isNotBlank()) {
                                Text(
                                    text = subtitle,
                                    style = type.style(11f, FontWeight.Medium),
                                    color = colors.textSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.padding(top = 1.dp),
                                )
                            }
                        }
                    }

                    Box(
                        modifier = Modifier
                            .width(50.dp)
                            .height(40.dp)
                            .clip(CircleShape)
                            .clickable(
                                role = Role.Button,
                                onClickLabel = moreOptionsLabel,
                                onClick = { onShowUploadOptions(upload) },
                            )
                            // Named on the button: the playing bars that replace the icon have no text.
                            .semantics { contentDescription = moreOptionsLabel },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (isCurrent) {
                            NowPlayingBars(
                                isPlaying = isActivelyPlaying,
                                paletteHexColors = surah?.let { palettesBySurah[it.id] }.orEmpty(),
                                modifier = Modifier.testTag("upload_now_playing"),
                            )
                        } else {
                            Icon(
                                imageVector = A5FeatherIcons.MoreHorizontal,
                                contentDescription = null,
                                tint = colors.text,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

/** "surah:rewayat" keys of this reciter's loved surahs, or null when they cannot be read. */
private suspend fun readLovedSurahKeys(engine: BayaanEngine, reciterId: String): Set<String>? =
    withContext(Dispatchers.IO) {
        runCatching {
            // M-04: Exclude userRecitationId upload favorites so catalog surahs stay isolated
            engine.listFavoriteSurahs()
                .filter { it.userRecitationId.isNullOrBlank() && it.reciterId == reciterId }
                .map { "${it.surahNumber}:${it.rewayatId.orEmpty()}" }
                .toSet()
        }.getOrNull()
    }

private data class ReciterHydrationPayload(
    val resolved: FfiCatalogReciter?,
    val streams: List<FfiCatalogRewayahStream>,
    val allSurahs: Map<Int, SurahMeta>,
    val palettes: Map<Int, List<String>>,
    val loadedListView: Boolean?,
    val loadedSortMode: String?,
    val isFavorite: Boolean,
    val lovedKeys: Set<String>,
    val downloadedKeys: Set<String>,
    val uploads: List<FfiUserUpload>,
    val initialTab: Int,
)
