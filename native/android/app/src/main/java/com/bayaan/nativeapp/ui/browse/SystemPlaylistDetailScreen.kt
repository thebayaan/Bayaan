package com.bayaan.nativeapp.ui.browse

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.core.ffi.FfiSystemPlaylistLocalizedMeta
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.collection.CollectionDestructiveDialog
import com.bayaan.nativeapp.ui.collection.CollectionTopBar
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.player.collectStateWithoutPlace
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.matchesSurahDownloadTask
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.surahs.SurahOptionsModalSheet
import com.bayaan.nativeapp.ui.surahs.formatPlaylistEstimatedDuration
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.random.Random
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A downloaded surah waiting for the user to confirm its removal. */
private data class PlaylistDownloadRemoval(
    val surahId: Int,
    val reciterId: String,
    val rewayahId: String,
)

/**
 * Authoritative System Playlist Detail screen matching
 * `develop-ref/components/system-playlist/SystemPlaylistDetail.tsx` & `SystemPlaylistHeader.tsx`
 * (`A5A-V02`, `A5A-V09`, `A5A-V11`, `B-01`, `M-01`, `M-04`, `M-06`):
 *
 * - Overlay auto-mirrored `24dp` `arrow-left` (`top = 10dp, start = 15dp`) so the curated badge
 *   starts at exact `40dp`, description uses `30dp` horizontal padding, and action row renders ONLY
 *   the end-aligned `42×42dp` rounded-12 Shuffle + Play (`padding(start = 4.dp)` optical centering)
 *   buttons — ZERO unauthorized white reciter switcher pill and ZERO divider under the header!
 * - Authentic `surah-only` track rows (`15sp SemiBold` `"{id}. {name}"`, `13sp Regular` English
 *   meaning, `11sp` `"with {reciter}"`, trailing `"Play"`/`"تشغيل"` pill, full-width `0.5dp`
 *   `border@10%` bottom hairline).
 * - Long-pressing any track opens `SurahOptionsModalSheet` (including Switch Reciter backed by
 *   Rust `browseReciters` search — ZERO Kotlin `.contains()` filtering, `M-01`).
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun SystemPlaylistDetailScreen(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    playlistId: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    onOpenSurahInMushaf: (SurahMeta) -> Unit = {},
    onOpenReciter: ((String) -> Unit)? = null,
    engine: BayaanEngine? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    newReciterSeed: () -> Long = System::currentTimeMillis,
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

    var playlist by remember(playlistId) { mutableStateOf<FfiSystemPlaylistLocalizedMeta?>(null) }
    var activeReciter by remember(playlistId) { mutableStateOf<FfiCatalogReciter?>(null) }
    var activeRewayah by remember(playlistId) { mutableStateOf<FfiCatalogRewayahStream?>(null) }
    var capableReciters by remember(playlistId) {
        mutableStateOf<List<Pair<FfiCatalogReciter, FfiCatalogRewayahStream>>>(emptyList())
    }
    var surahs by remember(playlistId) { mutableStateOf<List<SurahMeta>>(emptyList()) }
    var palettesBySurah by remember(playlistId) { mutableStateOf<Map<Int, List<String>>>(emptyMap()) }
    var lovedSurahIds by remember(playlistId) { mutableStateOf<Set<Int>>(emptySet()) }
    var downloadedSurahIds by remember(playlistId) { mutableStateOf<Set<Int>>(emptySet()) }
    var loaded by remember(playlistId) { mutableStateOf(false) }
    // Another featured reciter each time a playlist is opened (`getFeaturedReciters` in the RN app),
    // but the same one for as long as this screen lives.
    val reciterSeed = rememberSaveable(playlistId) { newReciterSeed() }
    // The reciter chosen with Switch Reciter; it outlives a reload, a return and a recreation.
    var pickedReciterId by rememberSaveable(playlistId) { mutableStateOf<String?>(null) }
    var pickedRewayahId by rememberSaveable(playlistId) { mutableStateOf<String?>(null) }
    var removeDownloadTarget by remember(playlistId) { mutableStateOf<PlaylistDownloadRemoval?>(null) }
    // Held above the loading state so a restored position is kept.
    val listState = rememberLazyListState()
    var downloadsRevision by remember(playlistId) { mutableIntStateOf(0) }
    var lovedRevision by remember(playlistId) { mutableIntStateOf(0) }

    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            if (event is FfiEngineEvent.UserDataChanged) {
                if (FfiUserDataDomain.DOWNLOADS in event.domains) downloadsRevision += 1
                // The player above this screen can love a surah while it stays composed.
                if (FfiUserDataDomain.LOVED_TRACKS in event.domains) lovedRevision += 1
            }
        }
    }

    val completedDownloadTaskIds = remember(activeDownloadTasks) {
        activeDownloadTasks.values
            .filter { it.state == DownloadState.COMPLETED }
            .map { it.taskId }
            .toSet()
    }

    var reciterPickerOpen by remember { mutableStateOf(false) }
    var optionsTarget by remember { mutableStateOf<SurahMeta?>(null) }
    var playlistPickerTarget by remember { mutableStateOf<SurahMeta?>(null) }

    LaunchedEffect(resolvedEngine, playlistId, isHydrated, strings.isRtl) {
        val eng = resolvedEngine
        if (eng == null) {
            loaded = true
            return@LaunchedEffect
        }
        withContext(ioDispatcher) {
            val pl = runCatching { eng.getSystemPlaylist(playlistId) }.getOrNull()
            if (pl == null) {
                withContext(Dispatchers.Main.immediate) {
                    playlist = null
                    loaded = true
                }
                return@withContext
            }

            val allSurahs = runCatching { eng.surahs().map { it.toAppSurahMeta() } }
                .getOrDefault(emptyList())
                .associateBy { it.id }
            val plSurahs = pl.surahIds.mapNotNull { allSurahs[it.toInt()] }
            val palettes = plSurahs.associate { s ->
                s.id to runCatching { eng.meshPaletteForSurah(s.id.toUShort()).colors }.getOrDefault(emptyList())
            }
            val resolvedDefault = runCatching { eng.resolveReciterForSystemPlaylistSeeded(playlistId, reciterSeed) }.getOrNull()

            // Find capable reciters who have every surah in the playlist
            val neededSet = pl.surahIds.map { it.toInt() }.toSet()
            val allReciters = runCatching {
                eng.browseReciters(
                    filter = FfiBrowseRecitersFilter(
                        surahId = null,
                        query = null,
                        teacher = null,
                        student = null,
                        styles = emptyList(),
                        rewayatChipKeys = emptyList(),
                        sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                    ),
                    arabic = strings.isRtl,
                    cancel = null,
                )
            }.getOrDefault(emptyList())

            val capable = allReciters.mapNotNull { rec ->
                val matchingStream = rec.rewayat.firstOrNull { stream ->
                    val available = stream.surahList.map { it.toInt() }.toSet()
                    neededSet.all { it in available }
                }
                if (matchingStream != null) rec to matchingStream else null
            }

            fun choose(): Pair<FfiCatalogReciter?, FfiCatalogRewayahStream?> {
                val picked = capable.firstOrNull {
                    it.first.id == pickedReciterId && it.second.id == pickedRewayahId
                } ?: capable.firstOrNull { it.first.id == pickedReciterId }
                return (picked?.first ?: resolvedDefault?.reciter ?: capable.firstOrNull()?.first) to
                    (picked?.second ?: resolvedDefault?.rewayah ?: capable.firstOrNull()?.second)
            }
            val (chosenReciter, chosenRewayah) = choose()

            // M-04: Strictly exclude user uploads and scope loved surahs to active rewayatId
            val loved = if (chosenReciter != null && chosenRewayah != null) {
                runCatching {
                    eng.listFavoriteSurahs()
                        .filter { fav ->
                            fav.userRecitationId.isNullOrBlank() &&
                                fav.reciterId == chosenReciter.id &&
                                (fav.rewayatId == chosenRewayah.id || fav.rewayatId.isNullOrBlank())
                        }
                        .map { it.surahNumber.toInt() }
                        .toSet()
                }.getOrDefault(emptySet())
            } else {
                emptySet()
            }
            val downloaded = if (chosenReciter != null && chosenRewayah != null) {
                runCatching {
                    eng.downloadsForReciterSorted(chosenReciter.id)
                        .filter { it.rewayatId == chosenRewayah.id }
                        .map { it.surahNumber.toInt() }
                        .toSet()
                }.getOrDefault(emptySet())
            } else {
                emptySet()
            }

            withContext(Dispatchers.Main.immediate) {
                playlist = pl
                surahs = plSurahs
                palettesBySurah = palettes
                // Read the pick again: one made while this load ran must not be overwritten.
                val (reciter, rewayah) = choose()
                activeReciter = reciter
                activeRewayah = rewayah
                capableReciters = capable
                if (reciter?.id == chosenReciter?.id && rewayah?.id == chosenRewayah?.id) {
                    lovedSurahIds = loved
                    downloadedSurahIds = downloaded
                }
                loaded = true
            }
        }
    }

    // Reload loved & authoritative downloaded badges on reciter/rewayah switch, completion, or a data event (M-04, R2-m3)
    LaunchedEffect(
        activeReciter?.id,
        activeRewayah?.id,
        resolvedEngine,
        lovedRevision,
        downloadsRevision,
        completedDownloadTaskIds,
    ) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        val rec = activeReciter ?: return@LaunchedEffect
        val stream = activeRewayah ?: return@LaunchedEffect
        withContext(ioDispatcher) {
            val loved = runCatching {
                eng.listFavoriteSurahs()
                    .filter { fav ->
                        fav.userRecitationId.isNullOrBlank() &&
                            fav.reciterId == rec.id &&
                            (fav.rewayatId == stream.id || fav.rewayatId.isNullOrBlank())
                    }
                    .map { it.surahNumber.toInt() }
                    .toSet()
            }.getOrDefault(emptySet())
            val downloaded = runCatching {
                eng.downloadsForReciterSorted(rec.id)
                    .filter { it.rewayatId == stream.id }
                    .map { it.surahNumber.toInt() }
                    .toSet()
            }.getOrDefault(emptySet())
            withContext(Dispatchers.Main.immediate) {
                lovedSurahIds = loved
                downloadedSurahIds = downloaded
            }
        }
    }

    suspend fun buildPlaylistTracks(
        targetReciter: FfiCatalogReciter,
        targetRewayah: FfiCatalogRewayahStream,
    ): List<AudioTrack> {
        val eng = resolvedEngine ?: return emptyList()
        val surahsSnapshot = surahs
        return withContext(ioDispatcher) {
            val artist = reciterLocalizedName(targetReciter, strings.isRtl)
            val localizedSubtitle = localizedRewayahShortName(targetRewayah, eng, strings)
            surahsSnapshot.mapNotNull { surah ->
                val localPath = repository.resolveLocalSurahPath(targetReciter.id, targetRewayah.id, surah.id)
                val url = localPath ?: runCatching {
                    eng.buildSurahAudioUrl(targetReciter.id, targetRewayah.id, surah.id.toUShort())
                }.getOrDefault("")
                if (url.isBlank()) return@mapNotNull null
                AudioTrack(
                    id = "${targetReciter.id}:${targetRewayah.id}:${surah.id}",
                    source = AudioSourceKind.MAIN,
                    title = surahDisplayName(surah, strings.isRtl),
                    subtitle = localizedSubtitle,
                    artist = artist,
                    url = url,
                    localPath = localPath,
                    artworkUrl = targetReciter.imageUrl,
                    surah = surah.id,
                    reciterId = targetReciter.id,
                    rewayahId = targetRewayah.id,
                )
            }
        }
    }

    fun playPlaylist(startIndex: Int = 0, shuffle: Boolean = false) {
        val rec = activeReciter ?: return
        val stream = activeRewayah ?: return
        scope.launch {
            val rawTracks = buildPlaylistTracks(rec, stream)
            if (rawTracks.isEmpty()) return@launch
            // R2-M3: Pass canonical unshuffled rawTracks with random startIndex so Rust
            // PlaybackQueue::shuffle snapshots canonical original_order for lossless Unshuffle.
            val queueStart = if (shuffle && rawTracks.size > 1) {
                Random.nextInt(rawTracks.size)
            } else {
                startIndex.coerceIn(0, rawTracks.lastIndex)
            }
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = rawTracks,
                    startIndex = queueStart,
                    autoPlay = true,
                ),
            )
            if (shuffle) {
                playerBridge.dispatch(AudioCommand.ShuffleQueue(source = AudioSourceKind.MAIN))
            }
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

    fun deleteDownload(target: PlaylistDownloadRemoval) {
        val eng = resolvedEngine ?: return
        scope.launch(Dispatchers.IO) {
            runCatching {
                eng.deleteDownloadedSurahAndFiles(
                    reciterId = target.reciterId,
                    rewayatId = target.rewayahId,
                    surahNumber = target.surahId.toUShort(),
                    documentsDir = context.filesDir.absolutePath,
                )
            }
            val updated = runCatching {
                eng.downloadsForReciterSorted(target.reciterId)
                    .filter { it.rewayatId == target.rewayahId }
                    .map { it.surahNumber.toInt() }
                    .toSet()
            }.getOrNull() ?: return@launch
            withContext(Dispatchers.Main.immediate) {
                if (activeReciter?.id == target.reciterId && activeRewayah?.id == target.rewayahId) {
                    downloadedSurahIds = updated
                }
            }
        }
    }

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

    val pl = playlist
    if (pl == null) {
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
                text = bayaanString("home:systemPlaylist.notFound"),
                style = type.style(18f, FontWeight.Bold),
                color = colors.text,
            )
            Spacer(modifier = Modifier.height(16.dp))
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

    val title = if (strings.isRtl) pl.titleAr else pl.titleEn
    val description = if (strings.isRtl) pl.descriptionAr else pl.descriptionEn
    val estimatedDuration = formatPlaylistEstimatedDuration(pl.estimatedDurationSecs.toLong(), strings)
    val subtitleText = listOfNotNull(
        bayaanPlural("common:counts.surahs", surahs.size.toLong()),
        estimatedDuration,
    ).joinToString(" • ")

    val canPlay = activeReciter != null && activeRewayah != null && surahs.isNotEmpty()
    val reciterDisplay = activeReciter?.let { reciterLocalizedName(it, strings.isRtl) }

    // `CollectionStickyHeader.tsx`: the bar fades in between 80 and 120dp of scroll.
    val density = LocalDensity.current.density
    val stickyAlpha by remember(listState, density) {
        derivedStateOf {
            if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset / density - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(bottom = bottomChromePadding + 24.dp),
        ) {
            // SystemPlaylistHeader matching SystemPlaylistHeader.tsx 1:1 (A5A-V02, A5A-V09, A5A-V11)
            item(key = "sp_header") {
                SystemPlaylistHeader(
                    title = title,
                    description = description,
                    subtitleText = subtitleText,
                    canPlay = canPlay,
                    onBack = onBack,
                    playPlaylist = ::playPlaylist,
                )
            }

            if (surahs.isEmpty()) {
                item(key = "sp_empty") {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 48.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = bayaanString("collection:playlistDetail.empty"),
                            style = type.style(15f, FontWeight.Medium),
                            color = colors.textSecondary,
                        )
                    }
                }
            } else {
                // Exact SystemPlaylistDetail.tsx surah-only rows (A5A-V09)
                items(surahs.indices.toList(), key = { idx -> "sp_surah_${surahs[idx].id}" }) { index ->
                    SystemPlaylistSurahRow(
                        index = index,
                        surahs = surahs,
                        playerState = playerState,
                        activeReciter = activeReciter,
                        activeRewayah = activeRewayah,
                        reciterDisplay = reciterDisplay,
                        palettesBySurah = palettesBySurah,
                        playPlaylist = ::playPlaylist,
                        onOptions = { optionsTarget = it },
                    )
                }
            }
        }

        // Composed only once visible, so the top of the page has a single back button.
        if (stickyAlpha > 0f) {
            CollectionTopBar(
                title = title,
                showBack = true,
                onBack = onBack,
                titleAlpha = 1f,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .alpha(stickyAlpha)
                    .background(colors.background)
                    // Touches on the bar must not reach the rows scrolled under it.
                    .pointerInput(Unit) {}
                    .testTag("system_playlist_sticky_bar"),
            )
        }
    }

    // Reciter switcher bottom sheet backed strictly by Rust browseReciters search (M-01, B-01)
    if (reciterPickerOpen) {
        SystemPlaylistReciterPickerSheet(
            capableReciters = capableReciters,
            activeReciter = activeReciter,
            resolvedEngine = resolvedEngine,
            onDismiss = { reciterPickerOpen = false },
            onSelect = { rec, stream ->
                pickedReciterId = rec.id
                pickedRewayahId = stream.id
                activeReciter = rec
                activeRewayah = stream
                reciterPickerOpen = false
            },
        )
    }

    // Surah Options Modal Sheet
    val optSurah = optionsTarget
    if (optSurah != null) {
        val rec = activeReciter
        val stream = activeRewayah
        val idx = surahs.indexOfFirst { it.id == optSurah.id }.coerceAtLeast(0)
        val shareText = if (rec != null) {
            bayaanString(
                "sheets:homeCardOptions.shareRecitation",
                mapOf(
                    "reciter" to reciterLocalizedName(rec, strings.isRtl),
                    "surah" to surahDisplayName(optSurah, strings.isRtl),
                    "appName" to "Bayaan",
                ),
            )
        } else {
            bayaanString(
                "sheets:options.shareListenSurah",
                mapOf("surah" to surahDisplayName(optSurah, strings.isRtl), "appName" to "Bayaan"),
            )
        }
        val shareUrl = remember(rec?.slug, optSurah.id, stream?.id, resolvedEngine) {
            resolvedEngine?.let { eng ->
                runCatching {
                    val route = if (rec != null) {
                        FfiDeepLinkRoute.ReciterRecitation(
                            slug = rec.slug,
                            surah = optSurah.id.toUShort(),
                            rewayahId = stream?.id,
                            startSeconds = null,
                        )
                    } else {
                        FfiDeepLinkRoute.QuranSurah(optSurah.id.toUShort(), null, null, null)
                    }
                    eng.buildUniversalLinkUrl(route)
                }.getOrNull()
            }
        }

        val optDownloadTask = if (rec != null && stream != null) {
            activeDownloadTasks.values.firstOrNull { task ->
                task.isActive && matchesSurahDownloadTask(task, rec.id, stream.id, optSurah.id)
            }
        } else {
            null
        }

        SurahOptionsModalSheet(
            surah = optSurah,
            onDismiss = { optionsTarget = null },
            onPlayNow = { playPlaylist(startIndex = idx, shuffle = false) },
            onOpenInMushaf = { onOpenSurahInMushaf(optSurah) },
            onPlayNext = if (rec != null && stream != null) {
                {
                    scope.launch {
                        val tracks = buildPlaylistTracks(rec, stream)
                        tracks.firstOrNull { it.surah == optSurah.id }?.let { track ->
                            playerBridge.dispatch(AudioCommand.PlayNext(track = track))
                        }
                    }
                }
            } else {
                null
            },
            onAddToQueue = if (rec != null && stream != null) {
                {
                    scope.launch {
                        val tracks = buildPlaylistTracks(rec, stream)
                        tracks.firstOrNull { it.surah == optSurah.id }?.let { track ->
                            playerBridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                        }
                    }
                }
            } else {
                null
            },
            isLoved = optSurah.id in lovedSurahIds,
            onToggleLove = if (rec != null && stream != null && resolvedEngine != null) {
                {
                    val fallbackLoved = lovedSurahIds
                    scope.launch {
                        val next = withContext(ioDispatcher) {
                            runCatching {
                                resolvedEngine.toggleLovedRecitation(
                                    surahNumber = optSurah.id.toUShort(),
                                    reciterId = rec.id,
                                    rewayatId = stream.id,
                                    userRecitationId = null,
                                    nowMs = System.currentTimeMillis(),
                                ).also { analyticsEvents?.favoriteToggled(optSurah.id, rec.id, isAdded = it) }
                                resolvedEngine.listFavoriteSurahs()
                                    .filter { fav ->
                                        fav.userRecitationId.isNullOrBlank() &&
                                            fav.reciterId == rec.id &&
                                            (fav.rewayatId == stream.id || fav.rewayatId.isNullOrBlank())
                                    }
                                    .map { it.surahNumber.toInt() }
                                    .toSet()
                            }.getOrDefault(fallbackLoved)
                        }
                        withContext(Dispatchers.Main.immediate) {
                            lovedSurahIds = next
                        }
                    }
                }
            } else {
                null
            },
            onAddToPlaylist = if (rec != null) {
                { playlistPickerTarget = optSurah }
            } else {
                null
            },
            isDownloaded = optSurah.id in downloadedSurahIds,
            isDownloading = optDownloadTask != null,
            downloadProgress = optDownloadTask?.progress,
            onDownloadOrRemove = if (rec != null && stream != null) {
                {
                    if (optSurah.id in downloadedSurahIds) {
                        removeDownloadTarget = PlaylistDownloadRemoval(optSurah.id, rec.id, stream.id)
                    } else {
                        enqueueDownload(optSurah, rec, stream)
                    }
                }
            } else {
                null
            },
            onSwitchReciter = if (capableReciters.size > 1) {
                { reciterPickerOpen = true }
            } else {
                null
            },
            onGoToReciter = rec?.let { reciter ->
                onOpenReciter?.let { open -> { open(reciter.id) } }
            },
            onShare = {
                val payload = if (!shareUrl.isNullOrBlank()) "$shareText\n$shareUrl" else shareText
                launchSystemShareText(context, payload)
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

    val plSurah = playlistPickerTarget
    val rec = activeReciter
    if (plSurah != null && rec != null) {
        PlaylistPickerDialog(
            surahId = plSurah.id,
            reciterId = rec.id,
            rewayatId = activeRewayah?.id,
            onDismiss = { playlistPickerTarget = null },
            engine = resolvedEngine,
        )
    }
}
