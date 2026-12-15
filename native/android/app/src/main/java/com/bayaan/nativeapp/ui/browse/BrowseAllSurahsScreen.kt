package com.bayaan.nativeapp.ui.browse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiBuiltSurahList
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.core.ffi.FfiSurahSortMode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.InlineTabletJuzLabel
import com.bayaan.nativeapp.ui.surahs.JuzStickyHeader
import com.bayaan.nativeapp.ui.surahs.SurahCard
import com.bayaan.nativeapp.ui.surahs.SurahControlsBar
import com.bayaan.nativeapp.ui.surahs.SurahListRow
import com.bayaan.nativeapp.ui.surahs.SurahOptionsModalSheet
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val BROWSE_SURAHS_TABLET_MIN_DP = 600f
private const val PREF_BROWSE_VIEW_MODE = "browseViewMode"
private const val PREF_BROWSE_SORT_OPTION = "browseSortOption"

/**
 * Full Browse All Surahs screen matching `develop-ref/components/browse/BrowseSurahs.tsx`
 * (`A5A-V02`, `A5A-V04`, `A5A-V05`, `A5A-V06`, `A5A-V07`, `A5A-V08`, `B-01`, `B-03`, `M-05`):
 * - Android `Header.tsx`: `56dp` bar, auto-mirrored `24dp` `arrow-left`, centered `18sp SemiBold`.
 * - Android `SearchInput.tsx`: `40dp` height, `text@4%` fill, `text@6%` border, `16dp` search icon
 *   (`0.8` alpha), `16sp Medium` input & `text@60%` placeholder.
 * - Ranked Surah search strictly via Rust `BayaanEngine.searchSurahs(...)` +
 *   `buildSurahListItemsPreservingOrder(...)`.
 * - 3-button sort (`Asc` / `Desc` / `Rev`) + borderless Card / List toggle hydrated & persisted
 *   via Rust `UserDb` (`browseViewMode`, `browseSortOption`, `M-05`).
 * - Sticky 30 Juz headers (phone) & inline tablet Juz labels (`row.hasJuzStarts`, `B-03`).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun BrowseAllSurahsScreen(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    onOpenSurahInMushaf: (SurahMeta) -> Unit = {},
    onPickReciterForSurah: ((SurahMeta) -> Unit)? = null,
    @Suppress("UNUSED_PARAMETER") onOpenPage: ((Int) -> Unit)? = null,
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val scope = rememberCoroutineScope()

    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val playerState by playerBridge.uiState.collectAsStateWithLifecycle()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()

    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var palettesBySurah by remember { mutableStateOf<Map<Int, List<String>>>(emptyMap()) }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var isListView by rememberSaveable { mutableStateOf(true) }
    var sortModeName by rememberSaveable { mutableStateOf(FfiSurahSortMode.ASC.name) }
    var prefsHydrated by remember { mutableStateOf(false) }
    var optionsTarget by remember { mutableStateOf<SurahMeta?>(null) }

    val sortMode = remember(sortModeName) {
        runCatching { FfiSurahSortMode.valueOf(sortModeName) }.getOrDefault(FfiSurahSortMode.ASC)
    }

    LaunchedEffect(resolvedEngine, repository, isHydrated) {
        withContext(Dispatchers.Main.immediate) {
            var map: Map<Int, SurahMeta> = emptyMap()
            var palettes: Map<Int, List<String>> = emptyMap()
            var loadedListView: Boolean? = null
            var loadedSortMode: String? = null
            val shouldHydratePrefs = !prefsHydrated && resolvedEngine != null
            withContext(Dispatchers.IO) {
                val all = if (resolvedEngine != null) {
                    runCatching { resolvedEngine.surahs().map { it.toAppSurahMeta() } }
                        .getOrNull()
                        ?.takeIf { it.isNotEmpty() }
                        ?: repository.getSurahs()
                } else {
                    repository.getSurahs()
                }
                map = all.associateBy { it.id }
                palettes = if (resolvedEngine != null) {
                    all.associate { s ->
                        s.id to runCatching {
                            resolvedEngine.meshPaletteForSurah(s.id.toUShort()).colors
                        }.getOrDefault(emptyList())
                    }
                } else {
                    emptyMap()
                }

                // Hydrate shared view/sort preferences from Rust UserDb (M-05)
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
            }

            if (!prefsHydrated && resolvedEngine != null) {
                loadedListView?.let { isListView = it }
                loadedSortMode?.let { sortModeName = it }
                prefsHydrated = true
            }
            surahsById = map
            palettesBySurah = palettes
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

    suspend fun buildTrackForSurah(surah: SurahMeta): AudioTrack? = withContext(Dispatchers.IO) {
        val eng = resolvedEngine ?: return@withContext null
        val preferredId = prefs.reciterId.takeIf { it.isNotBlank() }
        val reciter = preferredId?.let { runCatching { eng.getReciter(it) }.getOrNull() }
            ?.takeIf { rec -> rec.rewayat.any { r -> r.surahList.any { it.toInt() == surah.id } } }
            ?: runCatching {
                eng.browseReciters(
                    filter = FfiBrowseRecitersFilter(
                        surahId = surah.id.toUShort(),
                        query = null,
                        teacher = null,
                        student = null,
                        styles = emptyList(),
                        rewayatChipKeys = emptyList(),
                        sortBy = FfiReciterBrowseSortMode.FEATURED,
                    ),
                    arabic = strings.isRtl,
                    cancel = null,
                ).firstOrNull()
            }.getOrNull()
            ?: return@withContext null

        val stream = reciter.rewayat.firstOrNull { r -> r.surahList.any { it.toInt() == surah.id } }
            ?: reciter.rewayat.firstOrNull()
            ?: return@withContext null
        val localPath = repository.resolveLocalSurahPath(reciter.id, stream.id, surah.id)
        val url = localPath ?: runCatching {
            eng.buildSurahAudioUrl(reciter.id, stream.id, surah.id.toUShort())
        }.getOrDefault("")
        if (url.isBlank()) return@withContext null
        AudioTrack(
            id = "${reciter.id}:${stream.id}:${surah.id}",
            source = AudioSourceKind.MAIN,
            title = surahDisplayName(surah, strings.isRtl),
            subtitle = localizedRewayahShortName(stream, eng, strings),
            artist = reciterLocalizedName(reciter, strings.isRtl),
            url = url,
            localPath = localPath,
            artworkUrl = reciter.imageUrl,
            surah = surah.id,
            reciterId = reciter.id,
            rewayahId = stream.id,
        )
    }

    fun playSurah(surah: SurahMeta) {
        scope.launch {
            val track = buildTrackForSurah(surah) ?: return@launch
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        val paneWidthDp = maxWidth.value
        val isTablet = paneWidthDp >= BROWSE_SURAHS_TABLET_MIN_DP
        val numColumns = remember(isTablet, isListView, paneWidthDp) {
            if (!isTablet) {
                if (isListView) 1 else 2
            } else if (isListView) {
                ((paneWidthDp - 16f) / 300f).toInt().coerceAtLeast(2)
            } else {
                ((paneWidthDp - 32f) / 162f).toInt().coerceAtLeast(3)
            }
        }

        var builtList by remember { mutableStateOf<FfiBuiltSurahList?>(null) }
        LaunchedEffect(resolvedEngine, searchQuery, sortMode, isListView, numColumns, surahsById.size) {
            val eng = resolvedEngine ?: return@LaunchedEffect
            if (surahsById.isEmpty()) return@LaunchedEffect
            val trimmed = searchQuery.trim()
            val built = withContext(Dispatchers.IO) {
                if (trimmed.isNotEmpty()) {
                    val hits = runCatching { eng.searchSurahs(trimmed, null, null) }
                        .getOrDefault(emptyList())
                        .map { it.surahId }
                    runCatching {
                        eng.buildSurahListItemsPreservingOrder(
                            surahIds = hits,
                            isListView = isListView,
                            numColumns = numColumns.toUInt(),
                            juzHeaders = false,
                        )
                    }.getOrNull()
                } else {
                    runCatching {
                        eng.buildSurahListItems(
                            mode = sortMode,
                            surahIdsOverride = null,
                            isListView = isListView,
                            numColumns = numColumns.toUInt(),
                            juzHeaders = isListView && sortMode != FfiSurahSortMode.REVELATION,
                        )
                    }.getOrNull()
                }
            }
            withContext(Dispatchers.Main.immediate) {
                builtList = built
            }
        }

        Column(modifier = Modifier.fillMaxSize()) {
            // Android Header.tsx: 56dp bar, 44dp start=16dp auto-mirrored 24dp arrow-left, centered 18sp SemiBold
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .height(56.dp),
            ) {
                IconButton(
                    onClick = onBack,
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .padding(start = 16.dp)
                        .size(44.dp),
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.ArrowLeft,
                        contentDescription = bayaanString("common:actions.back"),
                        tint = colors.text,
                        modifier = Modifier.size(24.dp),
                    )
                }
                Text(
                    text = bayaanString("home:browse.allSurahs"),
                    style = type.style(18f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(horizontal = 64.dp),
                )
            }

            // Android SearchInput.tsx: 40dp height, text@4% fill, 1dp text@6% border, 16dp search icon (+8dp h-pad)
            Surface(
                shape = RoundedCornerShape(12.dp),
                color = colors.text(0.04f),
                border = BorderStroke(1.dp, colors.text(0.06f)),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 4.dp)
                    .height(40.dp),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.Search,
                        contentDescription = null,
                        tint = colors.text(0.80f),
                        modifier = Modifier
                            .padding(horizontal = 8.dp)
                            .size(16.dp),
                    )
                    Box(
                        modifier = Modifier.weight(1f),
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        if (searchQuery.isEmpty()) {
                            Text(
                                text = bayaanString("home:browse.searchSurahs"),
                                style = type.style(16f, FontWeight.Medium),
                                color = colors.text(0.60f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        BasicTextField(
                            value = searchQuery,
                            onValueChange = { searchQuery = it },
                            singleLine = true,
                            textStyle = type.style(16f, FontWeight.Medium).copy(color = colors.text),
                            cursorBrush = SolidColor(colors.readablePrimary),
                            modifier = Modifier
                                .fillMaxWidth()
                                .testTag("browse_surahs_search_input"),
                        )
                    }
                    if (searchQuery.isNotEmpty()) {
                        Box(
                            modifier = Modifier
                                .padding(start = 8.dp)
                                .size(28.dp)
                                .clip(CircleShape)
                                .clickable { searchQuery = "" },
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = A5FeatherIcons.Close,
                                contentDescription = bayaanString("common:actions.clear"),
                                tint = colors.textSecondary,
                                modifier = Modifier.size(15.dp),
                            )
                        }
                    }
                }
            }

            // 3-Button Sort (Asc / Desc / Rev) + borderless Card / List toggle (BrowseSurahs.tsx:73-82)
            SurahControlsBar(
                sortMode = sortMode,
                isListView = isListView,
                onSelectSort = ::selectSortMode,
                onToggleViewMode = { persistViewMode(!isListView) },
                browseSurahsStyle = true,
                modifier = Modifier
                    .padding(start = 16.dp, end = 16.dp, bottom = 2.dp)
                    .padding(horizontal = 16.dp),
            )

            val rows = builtList?.items.orEmpty()
            if (surahsById.isEmpty()) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = colors.readablePrimary)
                }
            } else if (rows.isEmpty() && searchQuery.isNotBlank()) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        text = bayaanString("common:status.noResults"),
                        style = type.style(15f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                }
            } else {
                val listState = rememberLazyListState()
                LaunchedEffect(builtList) {
                    listState.scrollToItem(0)
                }
                LazyColumn(
                    state = listState,
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                    contentPadding = PaddingValues(bottom = bottomChromePadding + 24.dp),
                ) {
                    rows.forEach { row ->
                        when (row) {
                            is FfiSurahListRow.JuzHeader -> {
                                stickyHeader(key = "bs_${row.key}") {
                                    JuzStickyHeader(header = row)
                                }
                            }
                            is FfiSurahListRow.SurahRow -> {
                                item(key = "bs_${row.key}") {
                                    if (isListView && numColumns <= 1) {
                                        val sid = row.surahIds.firstOrNull()?.toInt()
                                        val surah = sid?.let { surahsById[it] }
                                        if (surah != null) {
                                            val isCurrent = playerState.currentTrack?.surah == surah.id
                                            SurahListRow(
                                                surah = surah,
                                                paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                onClick = {
                                                    if (onPickReciterForSurah != null) {
                                                        onPickReciterForSurah(surah)
                                                    } else {
                                                        playSurah(surah)
                                                    }
                                                },
                                                onLongClick = { optionsTarget = surah },
                                                isCurrentTrack = isCurrent,
                                                isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                            )
                                            Spacer(modifier = Modifier.height(4.dp))
                                        }
                                    } else if (isListView) {
                                        // Multi-column tablet list with inline Rust juzStarts (B-03)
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
                                                    val isCurrent = playerState.currentTrack?.surah == surah.id
                                                    Column(modifier = Modifier.weight(1f)) {
                                                        if (row.hasJuzStarts) {
                                                            InlineTabletJuzLabel(juz = cell?.juzStart?.toInt())
                                                        }
                                                        SurahListRow(
                                                            surah = surah,
                                                            paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                            onClick = {
                                                                if (onPickReciterForSurah != null) {
                                                                    onPickReciterForSurah(surah)
                                                                } else {
                                                                    playSurah(surah)
                                                                }
                                                            },
                                                            onLongClick = { optionsTarget = surah },
                                                            isCurrentTrack = isCurrent,
                                                            isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                                                        )
                                                    }
                                                } else {
                                                    Spacer(modifier = Modifier.weight(1f))
                                                }
                                            }
                                        }
                                    } else {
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
                                                    val isCurrent = playerState.currentTrack?.surah == surah.id
                                                    SurahCard(
                                                        surah = surah,
                                                        paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                                                        onClick = {
                                                            if (onPickReciterForSurah != null) {
                                                                onPickReciterForSurah(surah)
                                                            } else {
                                                                playSurah(surah)
                                                            }
                                                        },
                                                        onLongClick = { optionsTarget = surah },
                                                        isCurrentTrack = isCurrent,
                                                        isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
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

    val target = optionsTarget
    if (target != null) {
        val shareText = bayaanString(
            "sheets:options.shareListenSurah",
            mapOf("surah" to surahDisplayName(target, strings.isRtl), "appName" to "Bayaan"),
        )
        val shareUrl = remember(target.id, resolvedEngine) {
            resolvedEngine?.let { eng ->
                runCatching {
                    eng.buildUniversalLinkUrl(
                        FfiDeepLinkRoute.QuranSurah(target.id.toUShort(), null, null, null),
                    )
                }.getOrNull()
            }
        }
        SurahOptionsModalSheet(
            surah = target,
            onDismiss = { optionsTarget = null },
            onPlayNow = { playSurah(target) },
            onOpenInMushaf = { onOpenSurahInMushaf(target) },
            onPlayNext = {
                scope.launch {
                    val track = buildTrackForSurah(target) ?: return@launch
                    playerBridge.dispatch(AudioCommand.PlayNext(track = track))
                }
            },
            onAddToQueue = {
                scope.launch {
                    val track = buildTrackForSurah(target) ?: return@launch
                    playerBridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                }
            },
            onShare = {
                val payload = if (!shareUrl.isNullOrBlank()) "$shareText\n$shareUrl" else shareText
                launchSystemShareText(context, payload)
            },
        )
    }
}
