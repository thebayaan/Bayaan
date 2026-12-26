package com.bayaan.nativeapp.ui.navigation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import com.bayaan.nativeapp.ui.collection.CollectionDestination

/**
 * The content of [BayaanRoutes.PLAYLIST_PATTERN]: a playlist pushed over the tab it was opened
 * from, as React Native pushes `/(tabs)/(a.home)/playlist/[id]`, so Back returns there.
 *
 * The [collection] slot draws it. When that screen backs out of the playlist to its hub (system
 * Back, its back button, or the playlist being deleted), the page leaves instead of showing the hub.
 */
@Composable
internal fun PlaylistPageDestination(
    scope: BayaanDestinationScope,
    playlistId: String,
    collection: @Composable (BayaanDestinationScope) -> Unit,
) {
    var left by remember { mutableStateOf(false) }
    val leaveAtHub: (CollectionDestination) -> Unit = remember(scope.actions) {
        { destination ->
            if (destination == CollectionDestination.Hub && !left) {
                left = true
                scope.actions.back()
            }
        }
    }
    val pageScope = remember(scope, playlistId) {
        BayaanDestinationScope(
            repository = scope.repository,
            playerBridge = scope.playerBridge,
            actions = scope.actions,
            onLanguageChanged = scope.onLanguageChanged,
            collectionDestination = CollectionDestination.PlaylistDetail(playlistId),
        )
    }
    // Hidden once left, so the hub does not show while the page slides out.
    Box(modifier = Modifier.fillMaxSize().graphicsLayer { alpha = if (left) 0f else 1f }) {
        CompositionLocalProvider(
            LocalCollectionDestinationObserver provides leaveAtHub,
            LocalCollectionSinglePane provides true,
        ) {
            collection(pageScope)
        }
    }
}
