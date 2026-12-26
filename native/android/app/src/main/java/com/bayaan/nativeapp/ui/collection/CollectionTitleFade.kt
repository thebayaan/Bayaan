package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalDensity

private const val TITLE_FADE_START_DP = 80f
private const val TITLE_FADE_RANGE_DP = 40f

/**
 * Opacity of the pinned title once the list is scrolled: `CollectionStickyHeader` fades it in between
 * 80 and 120 dp of scrolling. The offset of a Compose list is in pixels.
 */
internal fun collectionTitleAlpha(firstVisibleIndex: Int, offsetPx: Int, density: Float): Float =
    if (firstVisibleIndex > 0) {
        1f
    } else {
        ((offsetPx / density - TITLE_FADE_START_DP) / TITLE_FADE_RANGE_DP).coerceIn(0f, 1f)
    }

/** [collectionTitleAlpha] of [listState]; 1 when [alwaysShown], for a page with no large title. */
@Composable
internal fun rememberCollectionTitleAlpha(listState: LazyListState, alwaysShown: Boolean): State<Float> {
    val density = LocalDensity.current.density
    return remember(listState, alwaysShown, density) {
        derivedStateOf {
            if (alwaysShown) {
                1f
            } else {
                collectionTitleAlpha(
                    listState.firstVisibleItemIndex,
                    listState.firstVisibleItemScrollOffset,
                    density,
                )
            }
        }
    }
}
