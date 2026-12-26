package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import com.bayaan.nativeapp.ui.browse.ExploreBentoGrid
import com.bayaan.nativeapp.ui.browse.ExploreBentoPlaylistInput
import com.bayaan.nativeapp.ui.surahs.parseHexColor

/**
 * Thin Search-package adapter delegating directly to the single canonical [ExploreBentoGrid]
 * (`m-04`, `A5A-V10`, `A5B-V13`) so Browse and Search share one authoritative Bento implementation.
 */
@Composable
internal fun ExploreBentoView(
    playlists: List<SearchSystemPlaylistTile>,
    onOpenBrowseReciters: () -> Unit,
    onOpenBrowseSurahs: () -> Unit,
    onOpenSystemPlaylist: (String) -> Unit,
    bottomContentPadding: Dp,
    modifier: Modifier = Modifier,
    scrollState: ScrollState = rememberScrollState(),
) {
    val inputs = remember(playlists) {
        playlists.map { tile ->
            ExploreBentoPlaylistInput(
                id = tile.id,
                titleEn = tile.titleEn,
                titleAr = tile.titleAr,
                subtitleEn = tile.subtitleEn.orEmpty(),
                subtitleAr = tile.subtitleAr.orEmpty(),
                accentHex = tile.backgroundColorHex,
                heightMultiplier = tile.heightMultiplier.coerceAtLeast(1),
                isLeftColumn = tile.column == SearchBentoColumn.LEFT,
                order = tile.order,
            )
        }
    }

    ExploreBentoGrid(
        playlists = inputs,
        onOpenBrowseAllReciters = onOpenBrowseReciters,
        onOpenBrowseAllSurahs = onOpenBrowseSurahs,
        onOpenSystemPlaylist = onOpenSystemPlaylist,
        bottomContentPadding = bottomContentPadding,
        scrollable = true,
        containerTestTag = "search_explore_bento",
        modifier = modifier,
        scrollState = scrollState,
    )
}

internal fun parseSearchHexColor(hex: String, fallback: Color): Color =
    parseHexColor(hex, fallback)
