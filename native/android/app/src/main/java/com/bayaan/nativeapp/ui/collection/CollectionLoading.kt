package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

/** Top bar title while a destination loads. Blank for the two whose title comes from the loaded data. */
internal fun destinationTitle(strings: BayaanStrings, destination: CollectionDestination): String =
    when (destination) {
        CollectionDestination.Hub -> strings.get("common:tabs.collection", "Collection")
        CollectionDestination.Playlists -> strings.get("common:terms.playlists", "Playlists")
        CollectionDestination.FavoriteReciters ->
            strings.get("collection:favoriteRecitersScreen.title", "Favorite Reciters")
        CollectionDestination.Downloads -> strings.get("common:terms.downloads", "Downloads")
        CollectionDestination.Loved -> strings.get("collection:collectionScreen.loved", "Loved")
        CollectionDestination.Bookmarks -> strings.get("common:terms.bookmarks", "Bookmarks")
        CollectionDestination.Highlights -> strings.get("sheets:verseActions.highlight", "Highlight")
        CollectionDestination.Notes -> strings.get("collection:collectionScreen.notes", "Notes")
        is CollectionDestination.PlaylistDetail, is CollectionDestination.ReciterDownloads -> ""
    }

/** Shown instead of a Collection list until its data is there, so no empty text flashes. */
@Composable
internal fun CollectionLoadingScaffold(
    title: String,
    showBack: Boolean,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        CollectionTopBar(title = title, showBack = showBack, onBack = onBack)
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text(
                text = LocalBayaanStrings.current.get("common:status.loading", "Loading…"),
                style = Bayaan.type.style(14f, FontWeight.Normal),
                color = colors.textSecondary,
            )
        }
    }
}
