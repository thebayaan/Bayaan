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
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.home.HomeSession
import com.bayaan.nativeapp.ui.player.collectStateWithoutPlace
import com.bayaan.nativeapp.ui.player.collectSteppedTiming
import com.bayaan.nativeapp.ui.reciters.rememberSurahPlaybackChooser
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.inWindowDp
import java.util.Locale
import kotlin.math.floor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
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
 *   transparent `120dp` landscape `SurahCard`s, without an options menu.
 * - A tap opens the surah. A long press plays it as the "Reciter choice" setting says
 *   (`(b.surahs)/index.tsx`); [onBrowseRecitersForSurah] opens the reciter browser for a surah.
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
    heroSeed: Long = HomeSession.seed,
    onBrowseRecitersForSurah: (SurahMeta) -> Unit = {},
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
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

    val playerState by playerBridge.collectStateWithoutPlace()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()

    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var palettesBySurah by remember { mutableStateOf<Map<Int, List<String>>>(emptyMap()) }
    var heroMeshPalette by remember { mutableStateOf<List<String>>(emptyList()) }
    var heroTheme by remember { mutableStateOf<FfiHeroColorTheme?>(null) }
    var isListView by rememberSaveable { mutableStateOf(false) }
    var sortModeName by rememberSaveable { mutableStateOf(FfiSurahSortMode.ASC.name) }
    var prefsHydrated by remember { mutableStateOf(false) }
    var historyRevision by remember { mutableIntStateOf(0) }

    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            if (event is FfiEngineEvent.UserDataChanged && FfiUserDataDomain.RECENTLY_PLAYED in event.domains) {
                historyRevision += 1
            }
        }
    }

    // Continue Reading / Surah of the Day + Tablet Continue Listening state
    var heroSurah by remember { mutableStateOf<SurahMeta?>(null) }
    var isContinueReading by remember { mutableStateOf(false) }
    var resumePage by remember { mutableStateOf<Int?>(null) }
    var latestListening by remember { mutableStateOf<LatestListening?>(null) }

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
                        loadedListView = savedView == "list"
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
        }
    }

    // Read again whenever a play is recorded: the card follows what is heard while the tab is open.
    LaunchedEffect(resolvedEngine, isHydrated, strings.isRtl, historyRevision) {
        latestListening = resolvedEngine?.let { loadLatestListening(it, strings.isRtl) }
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

    var resumeJob by remember { mutableStateOf<Job?>(null) }

    fun resumeListening(entry: FfiListeningHistoryEntry) {
        val eng = resolvedEngine ?: return
        if (resumeJob?.isActive == true) return
        resumeJob = scope.launch(Dispatchers.Main.immediate) {
            resumeListeningEntry(entry, eng, repository, playerBridge, strings)
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        // A tablet is a window whose shortest side is large; the pane beside the sidebar only
        // decides the number of columns.
        val paneWidth = maxWidth
        val paneWidthDp = paneWidth.inWindowDp.value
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
                LoadingIndicator(color = colors.readablePrimary)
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
                        val listeningEntry = latestListening?.entry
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
                            onLongPressReading = { chooser.play(activeHero) },
                            isTablet = isTablet,
                            recentListening = listeningEntry?.let {
                                // Only the tablet's card has a progress line.
                                if (isTablet && isListeningCurrent) {
                                    val (positionMs, _) = playerBridge.collectSteppedTiming().value
                                    liveListeningEntry(it, playerState.copy(positionMs = positionMs))
                                } else {
                                    it
                                }
                            },
                            recentListeningSurah = listeningSurah,
                            recentListeningReciterName = latestListening?.reciterName,
                            recentListeningReciterCanonicalName = latestListening?.reciterCanonicalName,
                            recentListeningReciterImageUrl = latestListening?.reciterImageUrl,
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
                                                onLongClick = { chooser.play(surah) },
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
                                                            onLongClick = { chooser.play(surah) },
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
                                        ((paneWidth - 32.dp) * 0.04f).coerceAtLeast(12.dp)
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
                                                    onLongClick = { chooser.play(surah) },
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
}
