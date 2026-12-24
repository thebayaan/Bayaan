package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBuiltSurahList
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.collection.CollectionDestructiveDialog
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.canonicalSurahTaskId
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.reciters.rememberSurahPlaybackChooser
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale
import kotlin.math.floor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val PREF_BROWSE_VIEW_MODE = "browseViewMode"
private const val PREF_BROWSE_SORT_OPTION = "browseSortOption"
/** Columns of the Surahs tab: `computeGridLayout` with `components/SurahsView.tsx`'s tablet measures. */
internal fun surahGridColumns(isTablet: Boolean, isListView: Boolean, paneWidthDp: Float): Int {
    if (!isTablet) return if (isListView) 1 else 2
    fun fit(padding: Float, gap: Float, minWidth: Float) =
        floor((paneWidthDp - 2 * padding + gap) / (minWidth + gap)).toInt()
    return if (isListView) {
        fit(padding = 4f, gap = 24f, minWidth = 300f).coerceAtLeast(1)
    } else {
        fit(padding = 16f, gap = 12f, minWidth = 150f).coerceAtLeast(2)
    }
}

/** A downloaded surah waiting for the user to confirm its removal. */
private data class RemoveDownloadTarget(
    val surah: SurahMeta,
    val reciterId: String,
    val rewayatId: String,
)

/**
 * Production Surahs tab matching `develop-ref/components/SurahsView.tsx` + `ContinueReadingHero.tsx`:
 *
 * - Strictly powered by Rust `BayaanEngine`: `surahs()`, `buildSurahListItems(...)`,
 *   `meshPaletteForSurah(...)`, `pickHeroTheme(...)`, `surahOfTheDay(...)`,
 *   `lastReadSurahForPage(...)`, and Rust `UserDb` preferences (`browseViewMode`, `browseSortOption`).
 * - Starts directly with `ContinueReadingHero` (NO unauthorized screen header) under status bar.
 * - Exact 3-button Sort (`Asc` / `Desc` / `Rev`) + borderless Card/List toggle bar.
 * - Sticky 30 Juz headers (single-column) AND inline tablet Juz labels (multi-column via Rust
 *   `row.hasJuzStarts` & `row.cells`).
 * - Authentic `surah_names.ttf` calligraphic glyphs, compact stacked `Makkah`/`Madinah` badges,
 *   transparent `120dp` landscape `SurahCard`s, and full `SurahOptionsModalSheet` (including
 *   Loved, Playlist, and Download wiring).
 * - "Play now" follows the "Reciter choice" setting; [onBrowseRecitersForSurah] opens the reciter
 *   browser for a surah.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SurahsScreen(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onOpenSurah: (SurahMeta) -> Unit,
    modifier: Modifier = Modifier,
    onOpenPage: (Int) -> Unit = {},
    engine: BayaanEngine? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
    heroSeed: Long = 0L,
    onBrowseRecitersForSurah: (SurahMeta) -> Unit = {},
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val resolvedDownloads = remember(context, downloadExecutor) {
        resolveDownloadExecutor(context, downloadExecutor)
    }
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val scope = rememberCoroutineScope()
    val chooser = rememberSurahPlaybackChooser(
        repository = repository,
        playerBridge = playerBridge,
        onBrowseRecitersForSurah = onBrowseRecitersForSurah,
        engine = resolvedEngine,
    )

    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val playerState by playerBridge.uiState.collectAsStateWithLifecycle()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()
    val emptyTasksFlow = remember { MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap()) }
    val activeDownloadTasks by (resolvedDownloads?.tasks ?: emptyTasksFlow).collectAsStateWithLifecycle()

    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var palettesBySurah by remember { mutableStateOf<Map<Int, List<String>>>(emptyMap()) }
    var heroMeshPalette by remember { mutableStateOf<List<String>>(emptyList()) }
    var heroTheme by remember { mutableStateOf<FfiHeroColorTheme?>(null) }
    var isListView by rememberSaveable { mutableStateOf(true) }
    var sortModeName by rememberSaveable { mutableStateOf(FfiSurahSortMode.ASC.name) }
    var prefsHydrated by remember { mutableStateOf(false) }
    var downloadsRevision by remember { mutableIntStateOf(0) }

    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            if (event is FfiEngineEvent.UserDataChanged &&
                FfiUserDataDomain.DOWNLOADS in event.domains
            ) {
                downloadsRevision += 1
            }
        }
    }

    val completedDownloadTaskIds = remember(activeDownloadTasks) {
        activeDownloadTasks.values
            .filter { it.state == DownloadState.COMPLETED }
            .map { it.taskId }
            .toSet()
    }

    // Continue Reading / Surah of the Day + Tablet Continue Listening state
    var heroSurah by remember { mutableStateOf<SurahMeta?>(null) }
    var isContinueReading by remember { mutableStateOf(false) }
    var resumePage by remember { mutableStateOf<Int?>(null) }
    var recentListening by remember { mutableStateOf<FfiListeningHistoryEntry?>(null) }
    var recentListeningReciterDisplay by remember { mutableStateOf<String?>(null) }
    var recentListeningReciterCanonical by remember { mutableStateOf<String?>(null) }
    var recentListeningReciterImageUrl by remember { mutableStateOf<String?>(null) }

    // Default reciter/stream + user library state for SurahOptionsModalSheet (m-05)
    var optionsTarget by remember { mutableStateOf<SurahMeta?>(null) }
    var optionsTargetReciter by remember { mutableStateOf<FfiCatalogReciter?>(null) }
    var optionsTargetStream by remember { mutableStateOf<FfiCatalogRewayahStream?>(null) }
    var optionsTargetLoved by remember { mutableStateOf(false) }
    var optionsTargetDownloaded by remember { mutableStateOf(false) }
    var playlistPickerTarget by remember { mutableStateOf<Triple<Int, String, String?>?>(null) }
    var removeDownloadTarget by remember { mutableStateOf<RemoveDownloadTarget?>(null) }

    val sortMode = remember(sortModeName) {
        runCatching { FfiSurahSortMode.valueOf(sortModeName) }.getOrDefault(FfiSurahSortMode.ASC)
    }

    // Hydrate persisted view/sort prefs, 114 surahs, mesh palettes, hero theme & state from Rust
    LaunchedEffect(resolvedEngine, repository, isHydrated, strings.isRtl, heroSeed) {
        withContext(Dispatchers.Main.immediate) {
            var map: Map<Int, SurahMeta> = emptyMap()
            var palettes: Map<Int, List<String>> = emptyMap()
            var loadedHeroTheme: FfiHeroColorTheme? = null
            var loadedHeroMeshPalette: List<String> = emptyList()
            var loadedListView: Boolean? = null
            var loadedSortMode: String? = null
            var computedHero: SurahMeta? = null
            var continueFlag = false
            var savedPage: Int? = null
            var latestListening: FfiListeningHistoryEntry? = null
            var latestReciterDisplay: String? = null
            var latestReciterCanonical: String? = null
            var latestReciterImg: String? = null
            val shouldHydratePrefs = !prefsHydrated && resolvedEngine != null

            withContext(Dispatchers.IO) {
                val loadedSurahs: List<SurahMeta> = if (resolvedEngine != null) {
                    runCatching { resolvedEngine.surahs().map { it.toAppSurahMeta() } }
                        .getOrNull()
                        ?.takeIf { it.isNotEmpty() }
                        ?: repository.getSurahs()
                } else {
                    repository.getSurahs()
                }
                map = loadedSurahs.associateBy { it.id }

                palettes = if (resolvedEngine != null) {
                    loadedSurahs.associate { s ->
                        val cols = runCatching {
                            resolvedEngine.meshPaletteForSurah(s.id.toUShort()).colors
                        }.getOrDefault(emptyList())
                        s.id to cols
                    }
                } else {
                    emptyMap()
                }

                loadedHeroTheme = resolvedEngine?.let { eng ->
                    runCatching { eng.pickHeroTheme(heroSeed) }.getOrNull()
                }
                // A5A-R2-V01: Match SurahsHero.tsx:66-69 MESH_PALETTES[Math.abs(SESSION_SEED + 2) % 6] via Rust
                val heroMeshIdx = ((heroSeed + 2L).let { if (it == Long.MIN_VALUE) 0L else kotlin.math.abs(it) } % 6L).toInt()
                loadedHeroMeshPalette = resolvedEngine?.let { eng ->
                    runCatching { eng.meshPaletteForSurah((heroMeshIdx + 1).toUShort()).colors }
                        .getOrDefault(emptyList())
                }.orEmpty()

                if (shouldHydratePrefs && resolvedEngine != null) {
                    val savedView = runCatching { resolvedEngine.getPreference(PREF_BROWSE_VIEW_MODE) }.getOrNull()
                    val savedSort = runCatching { resolvedEngine.getPreference(PREF_BROWSE_SORT_OPTION) }.getOrNull()
                    if (savedView != null) {
                        loadedListView = savedView != "card"
                    }
                    if (savedSort != null) {
                        loadedSortMode = when (savedSort.lowercase(Locale.ROOT)) {
                            "desc" -> FfiSurahSortMode.DESC.name
                            "revelation", "rev" -> FfiSurahSortMode.REVELATION.name
                            else -> FfiSurahSortMode.ASC.name
                        }
                    }
                }

                if (resolvedEngine != null) {
                    val mushafSession = runCatching { resolvedEngine.getMushafSessionState() }.getOrNull()
                    val readingProgress = runCatching { resolvedEngine.getReadingProgress("default") }.getOrNull()
                    val pageFromRust = mushafSession?.page?.toInt()?.takeIf { it in 1..604 }
                        ?: readingProgress?.lastPage?.toInt()?.takeIf { it in 1..604 }
                    val savedSurahFromRust = mushafSession?.lastVerseKey?.surah
                        ?: readingProgress?.lastVerseKey?.surah

                    if (pageFromRust != null) {
                        val lastSurahId = runCatching {
                            resolvedEngine.lastReadSurahForPage(pageFromRust.toUShort(), savedSurahFromRust).toInt()
                        }.getOrNull()
                        if (lastSurahId != null && map.containsKey(lastSurahId)) {
                            computedHero = map[lastSurahId]
                            continueFlag = true
                            savedPage = pageFromRust
                        }
                    }
                    if (computedHero == null) {
                        val sotdId = runCatching {
                            resolvedEngine.surahOfTheDay(buildLocalTimeContext()).toInt()
                        }.getOrDefault(1)
                        computedHero = map[sotdId] ?: map[1]
                        continueFlag = false
                        savedPage = null
                    }

                    val history = runCatching { resolvedEngine.listListeningHistory(5u) }.getOrDefault(emptyList())
                    latestListening = history.firstOrNull { !it.isUserUpload && it.surahNumber != null }
                    val latest = latestListening
                    if (latest != null) {
                        val rec = runCatching { resolvedEngine.getReciter(latest.reciterId) }.getOrNull()
                        latestReciterDisplay = rec?.let { reciterLocalizedName(it, strings.isRtl) }
                            ?: runCatching {
                                resolvedEngine.reciterDisplayName(latest.reciterId, strings.isRtl)
                            }.getOrNull()
                            ?: latest.artistOverride
                        latestReciterCanonical = rec?.name ?: latest.artistOverride ?: latestReciterDisplay
                        latestReciterImg = rec?.imageUrl
                    }
                } else {
                    computedHero = map[1]
                }
            }

            if (!prefsHydrated && resolvedEngine != null) {
                loadedListView?.let { isListView = it }
                loadedSortMode?.let { sortModeName = it }
                prefsHydrated = true
            }
            surahsById = map
            palettesBySurah = palettes
            heroMeshPalette = loadedHeroMeshPalette
            heroTheme = loadedHeroTheme
            heroSurah = computedHero
            isContinueReading = continueFlag
            resumePage = savedPage
            recentListening = latestListening
            recentListeningReciterDisplay = latestReciterDisplay
            recentListeningReciterCanonical = latestReciterCanonical
            recentListeningReciterImageUrl = latestReciterImg
        }
    }

    fun persistViewMode(listView: Boolean) {
        isListView = listView
        resolvedEngine?.let { eng ->
            scope.launch(Dispatchers.IO) {
                runCatching {
                    eng.setPreference(
                        key = PREF_BROWSE_VIEW_MODE,
                        value = if (listView) "list" else "card",
                        updatedAtMs = System.currentTimeMillis(),
                    )
                }
            }
        }
    }

    fun selectSortMode(mode: FfiSurahSortMode) {
        if (sortMode == mode) return
        sortModeName = mode.name
        resolvedEngine?.let { eng ->
            scope.launch(Dispatchers.IO) {
                runCatching {
                    val wireValue = when (mode) {
                        FfiSurahSortMode.ASC -> "asc"
                        FfiSurahSortMode.DESC -> "desc"
                        FfiSurahSortMode.REVELATION -> "revelation"
                    }
                    eng.setPreference(
                        key = PREF_BROWSE_SORT_OPTION,
                        value = wireValue,
                        updatedAtMs = System.currentTimeMillis(),
                    )
                }
            }
        }
    }

    // Hydrate options sheet metadata (loved/downloaded/reciter/stream) from authoritative Rust UserDb (m-05, R2-M1)
    LaunchedEffect(optionsTarget, resolvedEngine, prefs.reciterId, downloadsRevision, completedDownloadTaskIds) {
        val target = optionsTarget
        if (target == null || resolvedEngine == null) {
            optionsTargetReciter = null
            optionsTargetStream = null
            optionsTargetLoved = false
            optionsTargetDownloaded = false
            return@LaunchedEffect
        }
        // Love, Add to collection and Download act on what Play would use, so they are not offered
        // when the default reciter has not recorded the surah.
        val playback = withContext(Dispatchers.IO) {
            resolveDefaultReciterPlayback(resolvedEngine, prefs.reciterId, target.id)
        } as? SurahPlaybackTarget.Play
        val rec = playback?.reciter
        val stream = playback?.stream
        val (loved, downloaded) = withContext(Dispatchers.IO) {
            if (rec != null && stream != null) {
                val isLoved = runCatching {
                    resolvedEngine.listFavoriteSurahs().any { fav ->
                        fav.userRecitationId.isNullOrBlank() &&
                            fav.surahNumber.toInt() == target.id &&
                            fav.reciterId == rec.id &&
                            (fav.rewayatId == stream.id || fav.rewayatId.isNullOrBlank())
                    }
                }.getOrDefault(false)
                val isDl = runCatching {
                    resolvedEngine.downloadsForReciterSorted(rec.id).any { dl ->
                        dl.surahNumber.toInt() == target.id && dl.rewayatId == stream.id
                    }
                }.getOrDefault(false)
                isLoved to isDl
            } else {
                false to false
            }
        }
        withContext(Dispatchers.Main.immediate) {
            optionsTargetReciter = rec
            optionsTargetStream = stream
            optionsTargetLoved = loved
            optionsTargetDownloaded = downloaded
        }
    }

    var resumeJob by remember { mutableStateOf<Job?>(null) }

    fun resumeListening(entry: FfiListeningHistoryEntry) {
        val eng = resolvedEngine ?: return
        if (resumeJob?.isActive == true) return
        resumeJob = scope.launch(Dispatchers.Main.immediate) {
            resumeListeningEntry(entry, eng, repository, playerBridge, strings)
        }
    }

    fun enqueueDownload(surah: SurahMeta, reciter: FfiCatalogReciter, stream: FfiCatalogRewayahStream) {
        val executor = resolvedDownloads ?: return
        val surahTitle = surahDisplayName(surah, strings.isRtl)
        val reciterSubtitle = reciterLocalizedName(reciter, strings.isRtl)
        scope.launch(Dispatchers.IO) {
            runCatching {
                executor.enqueueSurah(
                    reciterId = reciter.id,
                    rewayatId = stream.id,
                    surah = surah.id,
                    title = surahTitle,
                    subtitle = reciterSubtitle,
                )
            }
        }
    }

    fun deleteDownload(target: RemoveDownloadTarget) {
        val eng = resolvedEngine ?: return
        scope.launch(Dispatchers.IO) {
            runCatching {
                eng.deleteDownloadedSurahAndFiles(
                    reciterId = target.reciterId,
                    rewayatId = target.rewayatId,
                    surahNumber = target.surah.id.toUShort(),
                    documentsDir = context.filesDir.absolutePath,
                )
            }
            val stillDownloaded = runCatching {
                eng.downloadsForReciterSorted(target.reciterId).any { dl ->
                    dl.surahNumber.toInt() == target.surah.id && dl.rewayatId == target.rewayatId
                }
            }.getOrDefault(false)
            withContext(Dispatchers.Main.immediate) {
                if (optionsTarget?.id == target.surah.id &&
                    optionsTargetReciter?.id == target.reciterId &&
                    optionsTargetStream?.id == target.rewayatId
                ) {
                    optionsTargetDownloaded = stillDownloaded
                }
            }
        }
    }

    /** Play next and Add to queue use the default reciter. */
    fun queueWithDefaultReciter(surah: SurahMeta, command: (AudioTrack) -> AudioCommand) {
        val eng = resolvedEngine ?: return
        scope.launch(Dispatchers.Main.immediate) {
            val track = buildDefaultReciterTrack(
                context = context,
                surah = surah,
                pickedReciterId = prefs.reciterId,
                engine = eng,
                repository = repository,
                strings = strings,
                onBrowseRecitersForSurah = onBrowseRecitersForSurah,
            ) ?: return@launch
            playerBridge.dispatch(command(track))
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        // A tablet is a window whose shortest side is large; the pane beside the sidebar only
        // decides the number of columns.
        val paneWidthDp = maxWidth.value
        val configuration = LocalConfiguration.current
        val isTablet = TabletLayout.usesSidebar(configuration.screenWidthDp, configuration.screenHeightDp)
        val numColumns = surahGridColumns(isTablet, isListView, paneWidthDp)
        // Only the main player's surah is marked, not one heard in the Mushaf or in adhkar.
        val mainTrack = playerState.currentTrack?.takeIf { it.source == AudioSourceKind.MAIN }

        // Build flat list rows & sticky Juz header indices strictly in Rust
        var builtList by remember { mutableStateOf<FfiBuiltSurahList?>(null) }
        var rowsBuilt by remember { mutableStateOf(false) }
        LaunchedEffect(resolvedEngine, sortMode, isListView, numColumns, surahsById.size) {
            if (resolvedEngine != null && surahsById.isNotEmpty()) {
                val built = withContext(Dispatchers.IO) {
                    runCatching {
                        resolvedEngine.buildSurahListItems(
                            mode = sortMode,
                            surahIdsOverride = null,
                            isListView = isListView,
                            numColumns = numColumns.toUInt(),
                            juzHeaders = sortMode != FfiSurahSortMode.REVELATION,
                        )
                    }.getOrNull()
                }
                withContext(Dispatchers.Main.immediate) {
                    builtList = built
                    rowsBuilt = true
                }
            }
        }

        val listState = rememberLazyListState()
        val rows = builtList?.items.orEmpty()

        // The list is composed only once it has all its rows: a shorter first pass would clamp the
        // scroll position restored on return from the mushaf or another tab.
        if (surahsById.isEmpty() || (resolvedEngine != null && !rowsBuilt)) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = colors.readablePrimary)
            }
        } else {
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding(),
                contentPadding = PaddingValues(top = 0.dp, bottom = bottomChromePadding + 24.dp),
            ) {
                // Continue Reading / Surah of the Day (+ Tablet Continue Listening) — NO screen title header!
                val activeHero = heroSurah
                if (activeHero != null) {
                    item(key = "continue_reading_hero") {
                        val listeningEntry = recentListening
                        val listeningSurah = listeningEntry?.surahNumber?.toInt()?.let { surahsById[it] }
                        val isListeningCurrent = listeningEntry != null &&
                            isListeningEntryLoaded(listeningEntry, playerState)
                        val isListeningPlaying = isListeningCurrent && playerState.isActivelyPlaying

                        ContinueReadingHeroSection(
                            surah = activeHero,
                            isContinueReading = isContinueReading,
                            resumePage = resumePage,
                            heroTheme = heroTheme,
                            paletteHexColors = heroMeshPalette.ifEmpty {
                                palettesBySurah[activeHero.id].orEmpty()
                            },
                            onOpenReading = {
                                val targetPage = resumePage
                                if (isContinueReading && targetPage != null) {
                                    onOpenPage(targetPage)
                                } else {
                                    onOpenSurah(activeHero)
                                }
                            },
                            onLongPressReading = { optionsTarget = activeHero },
                            isTablet = isTablet,
                            recentListening = listeningEntry,
                            recentListeningSurah = listeningSurah,
                            recentListeningReciterName = recentListeningReciterDisplay,
                            recentListeningReciterCanonicalName = recentListeningReciterCanonical,
                            recentListeningReciterImageUrl = recentListeningReciterImageUrl,
                            isListeningPlaying = isListeningPlaying,
                            onResumeListening = if (listeningEntry != null && listeningSurah != null) {
                                {
                                    if (isListeningCurrent) {
                                        playerBridge.dispatch(
                                            if (isListeningPlaying) AudioCommand.Pause else AudioCommand.Play,
                                        )
                                    } else {
                                        resumeListening(listeningEntry)
                                    }
                                }
                            } else {
                                null
                            },
                        )
                    }
                }

                // 3-Button Sort (Asc / Desc / Rev) + borderless Card / List toggle
                item(key = "surahs_controls") {
                    SurahControlsBar(
                        sortMode = sortMode,
                        isListView = isListView,
                        onSelectSort = ::selectSortMode,
                        onToggleViewMode = { persistViewMode(!isListView) },
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                    )
                }

                // Rust-built rows with sticky Juz headers (phone) or inline Juz labels (tablet multi-col)
                rows.forEach { row ->
                    when (row) {
                        is FfiSurahListRow.JuzHeader -> {
                            stickyHeader(key = row.key) {
                                JuzStickyHeader(header = row)
                            }
                        }

                        is FfiSurahListRow.SurahRow -> {
                            item(key = row.key) {
                                if (isListView) {
                                    if (numColumns <= 1) {
                                        val sid = row.surahIds.firstOrNull()?.toInt()
                                        val surah = sid?.let { surahsById[it] }
                                        if (surah != null) {
                                            val isCurrent = mainTrack?.surah == surah.id
                                            SurahListRow(
                                                surah = surah,
                                                paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                onClick = { onOpenSurah(surah) },
                                                onLongClick = { optionsTarget = surah },
                                                isCurrentTrack = isCurrent,
                                                isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                                pressAction = SurahRowPressAction.READ,
                                            )
                                        }
                                    } else {
                                        // Multi-column tablet list with inline Rust juzStarts (B-03, A5A-V01)
                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .padding(horizontal = 4.dp),
                                            horizontalArrangement = Arrangement.spacedBy(24.dp),
                                        ) {
                                            for (col in 0 until numColumns) {
                                                val cell = row.cells.getOrNull(col)
                                                val sid = cell?.surahId?.toInt()
                                                    ?: row.surahIds.getOrNull(col)?.toInt()
                                                val surah = sid?.let { surahsById[it] }
                                                if (surah != null) {
                                                    val isCurrent = mainTrack?.surah == surah.id
                                                    Column(modifier = Modifier.weight(1f)) {
                                                        if (row.hasJuzStarts) {
                                                            InlineTabletJuzLabel(juz = cell?.juzStart?.toInt())
                                                        }
                                                        SurahListRow(
                                                            surah = surah,
                                                            paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                            onClick = { onOpenSurah(surah) },
                                                            onLongClick = { optionsTarget = surah },
                                                            isCurrentTrack = isCurrent,
                                                            isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                                            pressAction = SurahRowPressAction.READ,
                                                        )
                                                    }
                                                } else {
                                                    Spacer(modifier = Modifier.weight(1f))
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    // Transparent landscape SurahGradientMesh Card Grid (120dp height, NO ••• pill)
                                    // Phone 2-column matches SurahsView.tsx:401-409 width='48%' (~4% gap, 12dp row gap)
                                    val horizontalCardGap = if (!isTablet && numColumns == 2) {
                                        ((paneWidthDp - 32f) * 0.04f).coerceAtLeast(12f).dp
                                    } else {
                                        12.dp
                                    }
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                                        horizontalArrangement = Arrangement.spacedBy(horizontalCardGap),
                                    ) {
                                        for (col in 0 until numColumns) {
                                            val sid = row.surahIds.getOrNull(col)?.toInt()
                                            val surah = sid?.let { surahsById[it] }
                                            if (surah != null) {
                                                val isCurrent = mainTrack?.surah == surah.id
                                                SurahCard(
                                                    surah = surah,
                                                    paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                    onClick = { onOpenSurah(surah) },
                                                    onLongClick = { optionsTarget = surah },
                                                    isCurrentTrack = isCurrent,
                                                    isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                                    pressAction = SurahRowPressAction.READ,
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

    // Surah Options Modal Sheet (m-05: complete Play/Mushaf/Queue/Loved/Playlist/Download/Share)
    val target = optionsTarget
    if (target != null) {
        val shareUrl = remember(target.id, resolvedEngine) {
            resolvedEngine?.let { eng ->
                runCatching {
                    eng.buildUniversalLinkUrl(
                        FfiDeepLinkRoute.QuranSurah(
                            surah = target.id.toUShort(),
                            ayah = null,
                            rewayah = null,
                            theme = null,
                        ),
                    )
                }.getOrNull()
            }
        }
        val shareText = bayaanString(
            "sheets:options.shareListenSurah",
            mapOf(
                "surah" to surahDisplayName(target, strings.isRtl),
                "appName" to "Bayaan",
            ),
        )
        val optRec = optionsTargetReciter
        val optStream = optionsTargetStream
        val canonicalTaskId = if (optRec != null && optStream != null) {
            canonicalSurahTaskId(optRec.id, optStream.id, target.id)
        } else {
            null
        }
        val targetDownloadTask = canonicalTaskId
            ?.let { activeDownloadTasks[it] }
            ?.takeIf { it.isActive }
        // R2-M1: Rust UserDb (optionsTargetDownloaded) is the single source of truth;
        // never override with stale historical DownloadState.COMPLETED executor entries.
        val isTargetDownloadedNow = optionsTargetDownloaded

        SurahOptionsModalSheet(
            surah = target,
            onDismiss = { optionsTarget = null },
            onPlayNow = { chooser.play(target) },
            onOpenInMushaf = { onOpenSurah(target) },
            onPlayNext = {
                queueWithDefaultReciter(target) { track -> AudioCommand.PlayNext(track = track) }
            },
            onAddToQueue = {
                queueWithDefaultReciter(target) { track -> AudioCommand.AddToQueue(tracks = listOf(track)) }
            },
            isLoved = optionsTargetLoved,
            onToggleLove = if (optRec != null && optStream != null && resolvedEngine != null) {
                {
                    val eng = resolvedEngine
                    scope.launch(Dispatchers.IO) {
                        val nextLoved = runCatching {
                            eng.toggleLovedRecitation(
                                surahNumber = target.id.toUShort(),
                                reciterId = optRec.id,
                                rewayatId = optStream.id,
                                userRecitationId = null,
                                nowMs = System.currentTimeMillis(),
                            )
                        }.getOrNull()
                        if (nextLoved != null) {
                            withContext(Dispatchers.Main.immediate) {
                                optionsTargetLoved = nextLoved
                            }
                        }
                    }
                }
            } else {
                null
            },
            onAddToPlaylist = if (optRec != null && optStream != null) {
                { playlistPickerTarget = Triple(target.id, optRec.id, optStream.id) }
            } else {
                null
            },
            isDownloaded = isTargetDownloadedNow,
            isDownloading = targetDownloadTask != null,
            downloadProgress = targetDownloadTask?.progress,
            onDownloadOrRemove = if (optRec != null && optStream != null && (resolvedDownloads != null || isTargetDownloadedNow)) {
                {
                    if (isTargetDownloadedNow) {
                        removeDownloadTarget = RemoveDownloadTarget(target, optRec.id, optStream.id)
                    } else {
                        enqueueDownload(target, optRec, optStream)
                    }
                }
            } else {
                null
            },
            onShare = {
                val message = if (!shareUrl.isNullOrBlank()) "$shareText\n$shareUrl" else shareText
                launchSystemShareText(context, message)
            },
        )
    }

    val removal = removeDownloadTarget
    if (removal != null) {
        CollectionDestructiveDialog(
            title = bayaanString("sheets:downloadOptions.removeTitle"),
            message = bayaanString("sheets:downloadOptions.removeMessage"),
            confirmLabel = bayaanString("common:actions.remove"),
            cancelLabel = bayaanString("common:actions.cancel"),
            onDismiss = { removeDownloadTarget = null },
            onConfirm = { deleteDownload(removal) },
        )
    }

    val picker = playlistPickerTarget
    if (picker != null) {
        PlaylistPickerDialog(
            surahId = picker.first,
            reciterId = picker.second,
            rewayatId = picker.third,
            onDismiss = { playlistPickerTarget = null },
            engine = resolvedEngine,
        )
    }
}
