// @ai-generated
package com.bayaan.nativeapp.ui.navigation

import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The marked tab, the sidebar and which player shows ([activeTabKey] and friends). */
class ShellChromeTest {

    private val calls = mutableListOf<String>()
    private val actions = BayaanNavActions(
        openAdhkarTarget = { category, dhikr, saved -> calls += "adhkar:$category:$dhikr:$saved" },
        openCollectionDestination = { calls += "collection:$it" },
        openUploadsWithOrganize = { calls += "uploads:$it" },
    )

    private fun press(key: String, route: String = BayaanRoutes.HOME, visible: CollectionDestination? = null) =
        onSidebarItem(key, route, visible, actions, showHomeRoot = { calls += "home" })

    @Test
    fun aPushedPageKeepsTheTabOfItsStackMarked() {
        assertEquals("surahs", activeTabKey(BayaanRoutes.SURAHS, ownerTab = "surahs"))
        assertEquals("surahs", activeTabKey(BayaanRoutes.RECITER_DETAIL_PATTERN, ownerTab = "surahs"))
        assertEquals("home", activeTabKey(BayaanRoutes.ADHKAR_PATTERN, ownerTab = "home"))
        assertEquals("home", activeTabKey(null, ownerTab = "home"))
    }

    @Test
    fun adhkarAudioIsNotTheQuranPlayer() {
        val track = AudioTrack(
            id = "t",
            source = AudioSourceKind.ADHKAR,
            title = "t",
            subtitle = "s",
            artist = "a",
            url = "https://example.com/t.mp3",
        )
        assertFalse(PlayerUiState(activeSource = AudioSourceKind.ADHKAR, currentTrack = track).hasQuranTrack)
        assertTrue(PlayerUiState(activeSource = AudioSourceKind.MAIN, currentTrack = track).hasQuranTrack)
        assertFalse(PlayerUiState(activeSource = AudioSourceKind.MAIN).hasQuranTrack)

        assertFalse(MiniPlayerState(isVisible = true, source = AudioSourceKind.ADHKAR).showsQuranPlayer)
        assertTrue(MiniPlayerState(isVisible = true, source = AudioSourceKind.MAIN).showsQuranPlayer)
        assertFalse(MiniPlayerState(isVisible = false, source = AudioSourceKind.MAIN).showsQuranPlayer)
    }

    @Test
    fun theSidebarMarksAdhkarAndTheCollectionSectionOnShow() {
        fun key(
            route: String,
            owner: String = "collection",
            labelled: Boolean = true,
            visible: CollectionDestination? = null,
            requested: CollectionDestination = CollectionDestination.Hub,
        ) = sidebarSelectedKey(route, owner, labelled, visible, requested)

        assertEquals(SIDEBAR_ADHKAR, key(BayaanRoutes.ADHKAR_PATTERN, owner = "home"))
        assertEquals("uploads", key(BayaanRoutes.UPLOADS_PATTERN))
        assertEquals("collection", key(BayaanRoutes.UPLOADS_PATTERN, labelled = false))
        assertEquals("home", key(BayaanRoutes.HOME, owner = "home"))
        assertEquals("search", key(BayaanRoutes.RECITER_DETAIL_PATTERN, owner = "search"))

        // The labelled sidebar marks the section, the rail the Collection item.
        val downloads = CollectionDestination.ReciterDownloads("r")
        assertEquals("downloads", key(BayaanRoutes.COLLECTION, visible = downloads))
        assertEquals("collection", key(BayaanRoutes.COLLECTION, labelled = false, visible = downloads))
        assertEquals(
            "playlists",
            key(BayaanRoutes.RECITER_DETAIL_PATTERN, visible = CollectionDestination.PlaylistDetail("p")),
        )
        assertEquals("bookmarks", key(BayaanRoutes.COLLECTION, requested = CollectionDestination.Highlights))
        assertEquals("reciters", key(BayaanRoutes.COLLECTION, visible = CollectionDestination.FavoriteReciters))
        assertNull(key(BayaanRoutes.COLLECTION, visible = CollectionDestination.Hub))
    }

    @Test
    fun adhkarOpensOverHomeAndSectionsOpenInCollection() {
        press(SIDEBAR_ADHKAR, route = BayaanRoutes.SEARCH)
        assertEquals(listOf("home", "adhkar:null:null:false"), calls)

        calls.clear()
        press(SIDEBAR_UPLOADS)
        assertEquals(listOf("collection:${CollectionDestination.Hub}", "uploads:null"), calls)

        calls.clear()
        listOf("loved", "downloads", "bookmarks", "notes", "playlists", "reciters").forEach { press(it) }
        assertEquals(
            listOf(
                CollectionDestination.Loved,
                CollectionDestination.Downloads,
                CollectionDestination.Bookmarks,
                CollectionDestination.Notes,
                CollectionDestination.Playlists,
                CollectionDestination.FavoriteReciters,
            ).map { "collection:$it" },
            calls,
        )
    }

    @Test
    fun theSectionAlreadyOnShowIsNotReloaded() {
        press("notes", route = BayaanRoutes.COLLECTION, visible = CollectionDestination.Notes)
        assertTrue(calls.isEmpty())

        // Over a page pushed from it, the press goes back to the section.
        press("notes", route = BayaanRoutes.RECITER_DETAIL_PATTERN, visible = CollectionDestination.Notes)
        assertEquals(listOf("collection:${CollectionDestination.Notes}"), calls)
    }
}
