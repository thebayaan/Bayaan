package com.bayaan.nativeapp.ui.collection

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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.floor
import kotlin.math.max

/** Single resolved row/tile descriptor for the 7 canonical `origin/develop` Collection categories. */
@Immutable
data class CollectionCategoryItem(
    val id: CollectionCategoryId,
    val label: String,
    val count: Int,
    val emptyText: String,
    val isLoading: Boolean = false,
) {
    fun subtitle(strings: BayaanStrings): String =
        if (isLoading) {
            ""
        } else if (count > 0) {
            strings.plural(
                key = "collection:collectionScreen.itemsCount",
                count = count.toLong(),
                params = mapOf("count" to strings.formatNumber(count)),
            )
        } else {
            emptyText
        }
}

/** Builds the exact 7 ordered Collection categories from live Rust `collectionCounts()`. */
fun buildCollectionCategories(
    state: CollectionUiState,
    strings: BayaanStrings,
): List<CollectionCategoryItem> = listOf(
    CollectionCategoryItem(
        id = CollectionCategoryId.PLAYLISTS,
        label = strings.get("common:terms.playlists", "Playlists"),
        count = state.counts.playlists.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.playlists", "No playlists yet"),
        isLoading = state.isLoading,
    ),
    CollectionCategoryItem(
        id = CollectionCategoryId.RECITERS,
        label = strings.get("common:terms.reciters", "Reciters"),
        count = state.counts.favoriteReciters.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.reciters", "No favorite reciters yet"),
        isLoading = state.isLoading,
    ),
    CollectionCategoryItem(
        id = CollectionCategoryId.DOWNLOADS,
        label = strings.get("common:terms.downloads", "Downloads"),
        count = state.counts.downloads.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.downloads", "No downloaded surahs"),
        isLoading = state.isLoading,
    ),
    CollectionCategoryItem(
        id = CollectionCategoryId.LOVED,
        label = strings.get("collection:collectionScreen.loved", "Loved"),
        count = state.counts.lovedSurahs.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.loved", "No loved surahs yet"),
        isLoading = state.isLoading,
    ),
    CollectionCategoryItem(
        id = CollectionCategoryId.BOOKMARKS,
        label = strings.get("common:terms.bookmarks", "Bookmarks"),
        count = state.counts.bookmarks.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.bookmarks", "No bookmarks yet"),
        isLoading = state.isLoading,
    ),
    CollectionCategoryItem(
        id = CollectionCategoryId.NOTES,
        label = strings.get("collection:collectionScreen.notes", "Notes"),
        count = state.counts.notes.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.notes", "No notes yet"),
        isLoading = state.isLoading,
    ),
    CollectionCategoryItem(
        id = CollectionCategoryId.UPLOADS,
        label = strings.get("common:terms.uploads", "Uploads"),
        count = state.counts.uploads.toInt(),
        emptyText = strings.get("collection:collectionScreen.empty.uploads", "No uploaded recitations"),
        isLoading = state.isLoading,
    ),
)

/** Page margin & gutter matching `TabletCollectionHome.tsx:collectionSpacing`. */
internal fun tabletCollectionSpacing(windowWidthDp: Int): Pair<Dp, Dp> = when {
    windowWidthDp >= 1280 -> 40.dp to 24.dp
    windowWidthDp >= 900 -> 32.dp to 20.dp
    else -> 24.dp to 16.dp
}

private const val MIN_TILE_WIDTH_DP = 200f
private const val MIN_PLAYLIST_CARD_WIDTH_DP = 150f

/**
 * Adaptive Tablet Collection Home matching `develop-ref/components/collection/TabletCollectionHome.tsx`:
 * - `28sp` Bold header + `44.dp` circular `+` button
 * - Responsive tinted category tile grid (`minTileWidth = 200.dp`, `minColumns = 2`, `minHeight = 88.dp`)
 * - Horizontal Playlists shelf (`22sp` Bold header + `See All`, square tinted playlist cards)
 */
@Composable
fun TabletCollectionHome(
    categories: List<CollectionCategoryItem>,
    playlists: List<ResolvedPlaylist>,
    onAddClick: () -> Unit,
    onSelectCategory: (CollectionCategoryId) -> Unit,
    onSeeAllPlaylists: () -> Unit,
    onSelectPlaylist: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val windowWidthDp = LocalConfiguration.current.screenWidthDp
    val (margin, gap) = tabletCollectionSpacing(windowWidthDp)

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        val paneWidthDp = maxWidth.value
        val availableGridWidth = (paneWidthDp - margin.value * 2f).coerceAtLeast(MIN_TILE_WIDTH_DP)
        val columns = max(
            2,
            floor(((availableGridWidth + gap.value) / (MIN_TILE_WIDTH_DP + gap.value)).toDouble()).toInt(),
        )
        val shelfVisibleSlots = max(
            2,
            floor(
                ((paneWidthDp - margin.value - 0.3f * MIN_PLAYLIST_CARD_WIDTH_DP) /
                    (MIN_PLAYLIST_CARD_WIDTH_DP + gap.value)).toDouble(),
            ).toInt(),
        )
        val shelfCardWidth = (
            (paneWidthDp - margin.value - gap.value * shelfVisibleSlots) /
                (shelfVisibleSlots + 0.3f)
            ).coerceAtLeast(MIN_PLAYLIST_CARD_WIDTH_DP).dp

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .statusBarsPadding()
                .padding(top = 16.dp, bottom = bottomChrome + 32.dp),
        ) {
            // Header: "Collection" + circular "+" button
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = margin)
                    .padding(bottom = 20.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = strings.get("common:tabs.collection", "Collection"),
                    style = Bayaan.type.style(28f, FontWeight.Bold),
                    color = colors.text,
                )
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(colors.text(0.06f))
                        .clickable(role = Role.Button, onClick = onAddClick),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Plus,
                        contentDescription = strings.get(
                            "collection:collectionScreen.addToCollection",
                            "Add to Collection",
                        ),
                        tint = colors.text,
                        modifier = Modifier.size(22.dp),
                    )
                }
            }

            // Responsive tinted category tile grid
            val rows = categories.chunked(columns)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = margin),
                verticalArrangement = Arrangement.spacedBy(gap),
            ) {
                rows.forEach { rowItems ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(gap),
                    ) {
                        rowItems.forEach { item ->
                            TabletCategoryTile(
                                item = item,
                                subtitle = item.subtitle(strings),
                                onClick = { onSelectCategory(item.id) },
                                modifier = Modifier.weight(1f),
                            )
                        }
                        repeat(columns - rowItems.size) {
                            Spacer(Modifier.weight(1f))
                        }
                    }
                }
            }

            // Horizontal Playlists Shelf
            if (playlists.isNotEmpty()) {
                Spacer(Modifier.height(32.dp))
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = margin)
                        .padding(bottom = 12.dp),
                    verticalAlignment = Alignment.Bottom,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = strings.get("common:terms.playlists", "Playlists"),
                        style = Bayaan.type.style(22f, FontWeight.Bold),
                        color = colors.text,
                        modifier = Modifier.alignByBaseline(),
                    )
                    Text(
                        text = strings.get("common:actions.seeAll", "See All"),
                        style = Bayaan.type.style(15f, FontWeight.SemiBold),
                        color = colors.textSecondary,
                        modifier = Modifier
                            .alignByBaseline()
                            .clip(RoundedCornerShape(8.dp))
                            .clickable(role = Role.Button, onClick = onSeeAllPlaylists)
                            .padding(start = 8.dp, top = 2.dp, bottom = 2.dp),
                    )
                }
                LazyRow(
                    contentPadding = PaddingValues(horizontal = margin),
                    horizontalArrangement = Arrangement.spacedBy(gap),
                ) {
                    items(playlists, key = { it.id }) { playlist ->
                        TabletPlaylistShelfCard(
                            playlist = playlist,
                            size = shelfCardWidth,
                            onClick = { onSelectPlaylist(playlist.id) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TabletCategoryTile(
    item: CollectionCategoryItem,
    subtitle: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val tint = item.id.tintColor
    val shape = RoundedCornerShape(14.dp)

    Row(
        modifier = modifier
            .heightIn(min = 88.dp)
            .clip(shape)
            .background(tint.copy(alpha = 0.12f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(44.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(tint.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            CollectionCategoryIcon(category = item.id, tint = tint, size = 22.dp)
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = item.label,
                style = Bayaan.type.style(17f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textSecondary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun TabletPlaylistShelfCard(
    playlist: ResolvedPlaylist,
    size: Dp,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val accent = parseHexColor(playlist.colorHex, CollectionCategoryId.PLAYLISTS.tintColor)
    val shape = RoundedCornerShape(14.dp)
    val countLabel = strings.plural(
        key = "common:counts.surahs",
        count = playlist.itemCount.toLong(),
        params = mapOf("count" to strings.formatNumber(playlist.itemCount)),
    )

    val iconSize = (size.value * 0.28f).dp
    Box(
        modifier = Modifier
            .size(size)
            .clip(shape)
            .background(accent.copy(alpha = 0.06f), shape)
            .border(1.dp, accent.copy(alpha = 0.10f), shape)
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        Box(
            modifier = Modifier.fillMaxSize(),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .background(accent.copy(alpha = 0.10f), CircleShape),
            )
            BayaanIconImage(
                icon = BayaanIcon.Playlist,
                contentDescription = null,
                tint = accent,
                modifier = Modifier.size(iconSize),
            )
        }

        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        colors = listOf(Color.Transparent, accent.copy(alpha = 0.08f)),
                    ),
                )
                .padding(start = 8.dp, end = 8.dp, top = 20.dp, bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(1.dp),
        ) {
            Text(
                text = playlist.name,
                style = Bayaan.type.style(11f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = countLabel,
                style = Bayaan.type.style(9.5f, FontWeight.Normal),
                color = colors.textTertiary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * Wide-tablet two-pane wrapper (`widthDp >= 960`) displaying a compact tinted Collection
 * category rail alongside the active detail screen when drilled into a category.
 */
@Composable
fun TabletCollectionTwoPane(
    categories: List<CollectionCategoryItem>,
    activeDestination: CollectionDestination,
    onAddClick: () -> Unit,
    onSelectCategory: (CollectionCategoryId) -> Unit,
    onReturnToHub: () -> Unit,
    detailContent: @Composable () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current

    val selectedCategory = when (activeDestination) {
        CollectionDestination.Hub -> null
        CollectionDestination.Playlists, is CollectionDestination.PlaylistDetail -> CollectionCategoryId.PLAYLISTS
        CollectionDestination.FavoriteReciters -> CollectionCategoryId.RECITERS
        CollectionDestination.Downloads, is CollectionDestination.ReciterDownloads -> CollectionCategoryId.DOWNLOADS
        CollectionDestination.Loved -> CollectionCategoryId.LOVED
        CollectionDestination.Bookmarks, CollectionDestination.Highlights -> CollectionCategoryId.BOOKMARKS
        CollectionDestination.Notes -> CollectionCategoryId.NOTES
    }

    Row(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        Column(
            modifier = Modifier
                .width(280.dp)
                .fillMaxHeight()
                .statusBarsPadding()
                .padding(top = 12.dp),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = strings.get("common:tabs.collection", "Collection"),
                    style = Bayaan.type.style(22f, FontWeight.Bold),
                    color = colors.text,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button, onClick = onReturnToHub)
                        .padding(vertical = 2.dp),
                )
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(CircleShape)
                        .background(colors.text(0.06f))
                        .clickable(role = Role.Button, onClick = onAddClick),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Plus,
                        contentDescription = strings.get(
                            "collection:collectionScreen.addToCollection",
                            "Add to Collection",
                        ),
                        tint = colors.text,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }

            LazyColumn(
                modifier = Modifier
                    .fillMaxSize()
                    .selectableGroup(),
                contentPadding = PaddingValues(
                    start = 12.dp,
                    end = 12.dp,
                    top = 4.dp,
                    bottom = bottomChrome + 24.dp,
                ),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                items(categories, key = { it.id.name }) { item ->
                    val isSelected = selectedCategory == item.id
                    val tint = item.id.tintColor
                    val shape = RoundedCornerShape(12.dp)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(shape)
                            .background(
                                if (isSelected) tint.copy(alpha = 0.16f) else Color.Transparent,
                                shape,
                            )
                            .selectable(
                                selected = isSelected,
                                role = Role.Tab,
                                onClick = { onSelectCategory(item.id) },
                            )
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(34.dp)
                                .clip(RoundedCornerShape(9.dp))
                                .background(tint.copy(alpha = 0.14f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            CollectionCategoryIcon(category = item.id, tint = tint, size = 18.dp)
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = item.label,
                                style = Bayaan.type.style(14.5f, FontWeight.SemiBold),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = item.subtitle(strings),
                                style = Bayaan.type.style(12f, FontWeight.Normal),
                                color = colors.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        }

        Box(
            modifier = Modifier
                .width(1.dp)
                .fillMaxHeight()
                .background(colors.text(0.08f)),
        )

        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight(),
        ) {
            detailContent()
        }
    }
}
