package com.bayaan.nativeapp.ui.browse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBentoColumn
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiReciterCollectionKind
import com.bayaan.core.ffi.FfiSystemPlaylistLocalizedMeta
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.exploreColumns
import com.bayaan.nativeapp.ui.components.reciterCardColumns
import com.bayaan.nativeapp.ui.components.tabletPageMarginDp
import com.bayaan.nativeapp.ui.reciters.BrowseReciterCard
import com.bayaan.nativeapp.ui.reciters.RecitersScreen
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.parseHexColor
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.currentUiScale
import com.bayaan.nativeapp.ui.theme.inWindowDp
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private const val BENTO_ROW_UNIT_DP = 80f
private const val BENTO_CARD_GAP_DP = 8f
private const val BENTO_TABLET_MIN_DP = 600f
private const val BENTO_TABLET_GAP_DP = 12f
private const val BENTO_TABLET_FEATURE_HEIGHT_DP = 96f

/**
 * Full Browse All Reciters screen matching `develop-ref/app/(tabs)/(b.search)/browse-all.tsx`
 * and Home "See More" collection pages (`FfiReciterCollectionKind`).
 *
 * - When [collectionKind] is `null`, renders the complete Rust-backed [RecitersScreen] (224+ reciters,
 *   10 Qira'at teacher/student chips, FilterModal).
 * - When [collectionKind] is specified, renders the curated Rust collection via
 *   `BayaanEngine.getReciterCollections(collectionKind, null)`.
 */
@Composable
fun BrowseAllScreen(
    repository: BayaanRepository,
    onBack: () -> Unit,
    onOpenReciter: (String) -> Unit,
    modifier: Modifier = Modifier,
    surahId: Int? = null,
    initialTeacher: String? = null,
    initialStudent: String? = null,
    collectionKind: FfiReciterCollectionKind? = null,
    title: String? = null,
    onPickReciterForSurah: ((FfiCatalogReciter, FfiCatalogRewayahStream) -> Unit)? = null,
    onOpenReciterWithRewayah: ((reciterId: String, rewayatId: String?) -> Unit)? = null,
    engine: BayaanEngine? = null,
) {
    if (collectionKind == null) {
        RecitersScreen(
            repository = repository,
            onOpenReciter = onOpenReciter,
            modifier = modifier,
            surahId = surahId,
            title = title ?: if (surahId == null) bayaanString("home:browse.browseAll") else null,
            initialTeacher = initialTeacher,
            initialStudent = initialStudent,
            onBack = onBack,
            onPickReciterForSurah = onPickReciterForSurah,
            onOpenReciterWithRewayah = onOpenReciterWithRewayah,
            engine = engine,
        )
        return
    }

    // Curated Reciter Collection view strictly from Rust getReciterCollections(...)
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()

    var reciters by remember(collectionKind) { mutableStateOf<List<FfiCatalogReciter>>(emptyList()) }
    var favoriteIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var loaded by remember(collectionKind) { mutableStateOf(false) }
    var catalogRevision by remember { mutableIntStateOf(0) }

    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            if (event is FfiEngineEvent.CatalogUpdated) catalogRevision += 1
        }
    }

    LaunchedEffect(resolvedEngine, collectionKind, isHydrated, catalogRevision) {
        val eng = resolvedEngine
        if (eng == null) {
            loaded = true
            return@LaunchedEffect
        }
        withContext(Dispatchers.Main.immediate) {
            var items: List<FfiCatalogReciter> = emptyList()
            var favs: Set<String> = emptySet()
            withContext(Dispatchers.IO) {
                items = runCatching { eng.getReciterCollections(collectionKind, null) }
                    .getOrDefault(emptyList())
                favs = runCatching { eng.listFavoriteReciters().map { it.reciterId }.toSet() }
                    .getOrDefault(emptySet())
            }
            reciters = items
            favoriteIds = favs
            loaded = true
        }
    }

    val resolvedTitle = title ?: collectionKindTitle(collectionKind)

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        val paneWidthDp = maxWidth.inWindowDp.value
        val isTablet = paneWidthDp >= BENTO_TABLET_MIN_DP
        val margin = tabletPageMarginDp(LocalConfiguration.current.screenWidthDp)
        // Plain numbers in RN on a tablet, scaled ones on a phone.
        val pageMargin = if (isTablet) windowDp(margin) else 10.dp
        val numColumns = if (!isTablet) {
            3
        } else {
            reciterCardColumns(paneWidthDp, margin)
        }
        val gap = if (isTablet) windowDp(16f) else 10.dp

        Column(modifier = Modifier.fillMaxSize()) {
            // Android Header.tsx: 56dp bar, 44dp start=16dp auto-mirrored arrow-left, centered 18sp SemiBold title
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
                    text = resolvedTitle,
                    style = type.style(18f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(horizontal = 64.dp),
                )
            }

            if (!loaded) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    LoadingIndicator(color = colors.readablePrimary)
                }
            } else {
                LazyVerticalGrid(
                    columns = GridCells.Fixed(numColumns),
                    contentPadding = PaddingValues(
                        start = pageMargin,
                        end = pageMargin,
                        top = 8.dp,
                        bottom = bottomChromePadding + 24.dp,
                    ),
                    horizontalArrangement = Arrangement.spacedBy(gap),
                    verticalArrangement = Arrangement.spacedBy(if (isTablet) windowDp(20f) else 10.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    items(reciters, key = { it.id }) { reciter ->
                        BrowseReciterCard(
                            reciter = reciter,
                            isTablet = isTablet,
                            isFavorite = reciter.id in favoriteIds,
                            engine = resolvedEngine,
                            onClick = { onOpenReciter(reciter.id) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun collectionKindTitle(kind: FfiReciterCollectionKind): String = when (kind) {
    FfiReciterCollectionKind.FEATURED -> bayaanString("home:home.featuredReciters")
    FfiReciterCollectionKind.TRENDING -> bayaanString("home:home.featuredReciters")
    FfiReciterCollectionKind.BAYAAN_ORIGINALS -> bayaanString("home:home.exclusives")
    FfiReciterCollectionKind.TAJWEED -> bayaanString("home:home.bestForTajweed")
    FfiReciterCollectionKind.MEMORIZATION -> bayaanString("home:home.bestForMemorization")
    FfiReciterCollectionKind.BEGINNER_FRIENDLY -> bayaanString("home:home.newToQuran")
    FfiReciterCollectionKind.DIVERSE_REWAYAT -> bayaanString("home:home.exploreByRewayah")
}

/**
 * Shared Bento playlist tile model consumed by the single authoritative [ExploreBentoGrid]
 * (shared between `BrowseAllScreen.ExploreBentoSection` and `Search.ExploreBentoView`, `m-04`).
 */
@Immutable
data class ExploreBentoPlaylistInput(
    val id: String,
    val titleEn: String,
    val titleAr: String,
    val subtitleEn: String,
    val subtitleAr: String,
    val accentHex: String,
    val heightMultiplier: Int,
    val isLeftColumn: Boolean,
    val order: Int,
)

private data class BentoTileModel(
    val id: String,
    val title: String,
    val subtitle: String?,
    val accentHex: String,
    val heightMultiplier: Int,
    val isLeftColumn: Boolean,
    val order: Int,
    val testTag: String,
)

/**
 * Authoritative Android Explore Bento Grid matching `develop-ref/components/search/ExploreView.tsx`:
 * - Hydrates all 12 curated System Playlists strictly from Rust `listSystemPlaylistsLocalized()`.
 * - Delegates layout & rendering to the single shared [ExploreBentoGrid] (`m-04`, `A5A-V10`).
 */
@Composable
fun ExploreBentoSection(
    onOpenBrowseAllReciters: () -> Unit,
    onOpenBrowseAllSurahs: () -> Unit,
    onOpenSystemPlaylist: (playlistId: String) -> Unit,
    modifier: Modifier = Modifier,
    engine: BayaanEngine? = null,
    scrollable: Boolean = true,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current

    var playlists by remember { mutableStateOf<List<FfiSystemPlaylistLocalizedMeta>>(emptyList()) }

    LaunchedEffect(resolvedEngine) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        withContext(Dispatchers.Main.immediate) {
            val loadedPlaylists = withContext(Dispatchers.IO) {
                runCatching { eng.listSystemPlaylistsLocalized() }.getOrDefault(emptyList())
            }
            playlists = loadedPlaylists
        }
    }

    val inputs = remember(playlists) {
        playlists.map { pl ->
            ExploreBentoPlaylistInput(
                id = pl.id,
                titleEn = pl.titleEn,
                titleAr = pl.titleAr,
                subtitleEn = pl.subtitleEn.orEmpty(),
                subtitleAr = pl.subtitleAr.orEmpty(),
                accentHex = pl.backgroundColor,
                heightMultiplier = pl.heightMultiplier.toInt().coerceAtLeast(1),
                isLeftColumn = pl.column == FfiBentoColumn.LEFT,
                order = pl.order.toInt(),
            )
        }
    }

    ExploreBentoGrid(
        playlists = inputs,
        onOpenBrowseAllReciters = onOpenBrowseAllReciters,
        onOpenBrowseAllSurahs = onOpenBrowseAllSurahs,
        onOpenSystemPlaylist = onOpenSystemPlaylist,
        bottomContentPadding = bottomChromePadding + 24.dp,
        scrollable = scrollable,
        modifier = modifier,
    )
}

/**
 * Single canonical Android (`!USE_GLASS`) Explore Bento masonry/tablet grid shared by both
 * `ExploreBentoSection` and `ExploreBentoView` (`m-04`, `A5A-V10`, `A5B-V13`):
 * - Exact `paddingTop = 16dp`, `lineHeight = 22sp`, `80dp` unit height, `8dp` phone gap,
 *   `20dp` corner radius, and `1.5dp` hollow colored border at `0.55f` alpha on phone
 *   (`0.14f` fill + `1.5dp` `0.55f` border on tablet).
 */
@Composable
fun ExploreBentoGrid(
    playlists: List<ExploreBentoPlaylistInput>,
    onOpenBrowseAllReciters: () -> Unit,
    onOpenBrowseAllSurahs: () -> Unit,
    onOpenSystemPlaylist: (playlistId: String) -> Unit,
    bottomContentPadding: Dp,
    modifier: Modifier = Modifier,
    scrollable: Boolean = true,
    containerTestTag: String = "explore_bento_view",
    scrollState: ScrollState = rememberScrollState(),
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors

    // The window, not the pane: a tablet pane beside the sidebar can be under 600dp wide.
    val configuration = LocalConfiguration.current
    val isTablet = TabletLayout.usesSidebar(configuration.screenWidthDp, configuration.screenHeightDp)

    val browseAllLabel = strings.get("home:browse.browseAll", fallback = "Browse All")
    val recitersLabel = strings.get("common:terms.reciters", fallback = "Reciters")
    val surahsLabel = strings.get("common:terms.surahs", fallback = "Surahs")

    val browseTiles = remember(browseAllLabel, recitersLabel, surahsLabel) {
        listOf(
            BentoTileModel(
                id = "all-reciters",
                title = browseAllLabel,
                subtitle = recitersLabel,
                accentHex = "#1E40AF",
                heightMultiplier = 1,
                isLeftColumn = true,
                order = 1,
                testTag = "explore_tile_all_reciters",
            ),
            BentoTileModel(
                id = "all-surahs",
                title = browseAllLabel,
                subtitle = surahsLabel,
                accentHex = "#7C3AED",
                heightMultiplier = 1,
                isLeftColumn = false,
                order = 1,
                testTag = "explore_tile_all_surahs",
            ),
        )
    }

    val playlistTiles = remember(playlists, strings.isRtl) {
        playlists.map { pl ->
            BentoTileModel(
                id = pl.id,
                title = if (strings.isRtl) pl.titleAr else pl.titleEn,
                subtitle = (if (strings.isRtl) pl.subtitleAr else pl.subtitleEn).takeIf { it.isNotBlank() },
                accentHex = pl.accentHex,
                heightMultiplier = pl.heightMultiplier.coerceAtLeast(1),
                isLeftColumn = pl.isLeftColumn,
                order = pl.order + 1,
                testTag = "explore_tile_${pl.id}",
            )
        }
    }

    fun handleTileClick(tile: BentoTileModel) {
        when (tile.id) {
            "all-reciters" -> onOpenBrowseAllReciters()
            "all-surahs" -> onOpenBrowseAllSurahs()
            else -> onOpenSystemPlaylist(tile.id)
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.background)
            .testTag(containerTestTag),
    ) {
        val paneWidthDp = maxWidth.inWindowDp.value
        val horizontalPadding = if (paneWidthDp < 375f) 12.dp else 16.dp

        val containerModifier = if (scrollable) {
            Modifier
                .fillMaxSize()
                .verticalScroll(scrollState)
                .padding(horizontal = horizontalPadding)
                .padding(top = 16.dp, bottom = bottomContentPadding)
        } else {
            Modifier
                .fillMaxWidth()
                .padding(horizontal = horizontalPadding)
                .padding(top = 16.dp, bottom = 16.dp)
        }

        if (isTablet) {
            val cols = exploreColumns(paneWidthDp, padding = horizontalPadding.inWindowDp.value, scale = currentUiScale)
            val interleaved = remember(playlistTiles) {
                playlistTiles.sortedWith(
                    compareBy<BentoTileModel> { it.order }
                        .thenBy { if (it.isLeftColumn) 0 else 1 },
                )
            }

            Column(
                modifier = containerModifier,
                verticalArrangement = Arrangement.spacedBy(BENTO_TABLET_GAP_DP.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(BENTO_TABLET_GAP_DP.dp),
                ) {
                    browseTiles.forEach { tile ->
                        ExploreBentoTile(
                            tile = tile,
                            onClick = { handleTileClick(tile) },
                            isGridTile = true,
                            modifier = Modifier
                                .weight(1f)
                                .height(BENTO_TABLET_FEATURE_HEIGHT_DP.dp),
                        )
                    }
                }
                interleaved.chunked(cols).forEach { rowTiles ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(BENTO_TABLET_GAP_DP.dp),
                    ) {
                        for (c in 0 until cols) {
                            val tile = rowTiles.getOrNull(c)
                            if (tile != null) {
                                ExploreBentoTile(
                                    tile = tile,
                                    onClick = { handleTileClick(tile) },
                                    isGridTile = true,
                                    modifier = Modifier
                                        .weight(1f)
                                        .aspectRatio(1.6f),
                                )
                            } else {
                                Spacer(modifier = Modifier.weight(1f))
                            }
                        }
                    }
                }
            }
        } else {
            val allTiles = remember(browseTiles, playlistTiles) { browseTiles + playlistTiles }
            val leftCol = remember(allTiles) {
                allTiles.filter { it.isLeftColumn }.sortedBy { it.order }
            }
            val rightCol = remember(allTiles) {
                allTiles.filter { !it.isLeftColumn }.sortedBy { it.order }
            }

            Row(
                modifier = containerModifier,
                horizontalArrangement = Arrangement.spacedBy(BENTO_CARD_GAP_DP.dp),
            ) {
                BentoColumnView(
                    tiles = leftCol,
                    onClick = ::handleTileClick,
                    modifier = Modifier.weight(1f),
                )
                BentoColumnView(
                    tiles = rightCol,
                    onClick = ::handleTileClick,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

@Composable
private fun BentoColumnView(
    tiles: List<BentoTileModel>,
    onClick: (BentoTileModel) -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(BENTO_CARD_GAP_DP.dp),
    ) {
        tiles.forEach { tile ->
            val cardHeight: Dp = (BENTO_ROW_UNIT_DP * tile.heightMultiplier +
                BENTO_CARD_GAP_DP * (tile.heightMultiplier - 1)).dp
            ExploreBentoTile(
                tile = tile,
                onClick = { onClick(tile) },
                isGridTile = false,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(cardHeight),
            )
        }
    }
}

@Composable
private fun ExploreBentoTile(
    tile: BentoTileModel,
    onClick: () -> Unit,
    isGridTile: Boolean,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val baseColor = remember(tile.accentHex) { parseHexColor(tile.accentHex) }
    val borderColor = baseColor.copy(alpha = 0.55f)
    val fillColor = if (isGridTile) baseColor.copy(alpha = 0.14f) else Color.Transparent
    val shape = RoundedCornerShape(20.dp)
    val isLarge = isGridTile || tile.heightMultiplier >= 2

    Box(
        modifier = modifier
            .clip(shape)
            .background(fillColor)
            .border(BorderStroke(1.5.dp, borderColor), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(16.dp)
            .testTag(tile.testTag),
        contentAlignment = if (isLarge) Alignment.TopStart else Alignment.CenterStart,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = tile.title,
                style = type.style(
                    size = if (isLarge) 16f else 14f,
                    weight = FontWeight.Bold,
                    lineHeight = 22f,
                    letterSpacing = 0.2.sp,
                ),
                color = colors.text,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!tile.subtitle.isNullOrBlank()) {
                Text(
                    text = tile.subtitle,
                    style = type.style(
                        size = 12f,
                        weight = FontWeight.Medium,
                        lineHeight = 16f,
                        letterSpacing = 0.1.sp,
                    ),
                    color = colors.textSecondary(0.90f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
