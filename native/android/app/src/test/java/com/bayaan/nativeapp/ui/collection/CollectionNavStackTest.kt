// @ai-generated
package com.bayaan.nativeapp.ui.collection

import androidx.compose.runtime.saveable.SaverScope
import com.bayaan.nativeapp.i18n.BayaanStrings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CollectionNavStackTest {

    private val all = listOf(
        CollectionDestination.Hub,
        CollectionDestination.Playlists,
        CollectionDestination.PlaylistDetail("playlist_1:a:b"),
        CollectionDestination.FavoriteReciters,
        CollectionDestination.Downloads,
        CollectionDestination.ReciterDownloads("custom:42"),
        CollectionDestination.Loved,
        CollectionDestination.Bookmarks,
        CollectionDestination.Highlights,
        CollectionDestination.Notes,
    )

    @Test
    fun everyDestinationSurvivesEncodeAndDecode() {
        all.forEach { assertEquals(it, CollectionDestination.decode(it.encode())) }
        assertEquals(all.size, all.map { it.encode() }.toSet().size)
        assertNull(CollectionDestination.decode("unknown"))
        assertNull(CollectionDestination.decode("playlist:"))
    }

    @Test
    fun saverRestoresTheStackAndFallsBackToTheHub() {
        val scope = SaverScope { true }
        val saved = with(collectionNavStackSaver) { scope.save(all) }!!
        assertEquals(all, collectionNavStackSaver.restore(saved))
        assertEquals(listOf(CollectionDestination.Hub), collectionNavStackSaver.restore(arrayListOf("unknown")))
    }

    @Test
    fun categoriesShowNoEmptyTextWhileLoading() {
        val strings = BayaanStrings.unmountedDefault()
        val loading = buildCollectionCategories(CollectionUiState(isLoading = true), strings)
        val loaded = buildCollectionCategories(CollectionUiState(isLoading = false), strings)
        assertTrue(loading.all { it.subtitle(strings).isEmpty() })
        assertTrue(loaded.all { it.subtitle(strings) == it.emptyText && it.emptyText.isNotBlank() })
    }
}
