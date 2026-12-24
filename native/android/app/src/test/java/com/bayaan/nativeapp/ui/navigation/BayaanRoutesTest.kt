package com.bayaan.nativeapp.ui.navigation

import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BayaanRoutesTest {

    @Test
    fun mushafRouteRoundTrips() {
        val route = BayaanRoutes.mushaf(page = 255, verseKey = VerseKey(14, 1))
        assertEquals("mushaf/255?surah=14&ayah=1", route)
        val args = requireNotNull(BayaanRoutes.parseMushafRoute(route))
        assertEquals(255, args.page)
        assertEquals(VerseKey(14, 1), args.highlightedVerse)
    }

    @Test
    fun mushafRouteWithoutVerseHasNoHighlight() {
        val args = requireNotNull(BayaanRoutes.parseMushafRoute(BayaanRoutes.mushaf(7)))
        assertEquals(7, args.page)
        assertNull(args.highlightedVerse)
    }

    @Test
    fun mushafArgsCoercePageAndRejectInvalidVerse() {
        assertEquals(604, BayaanRoutes.parseMushafArgs(9999, 0, 0).page)
        assertEquals(1, BayaanRoutes.parseMushafArgs(-4, 0, 0).page)
        assertEquals(604, BayaanRoutes.parseMushafArgs(700, null, null, totalPages = 999).page)
        assertNull(BayaanRoutes.parseMushafArgs(1, 1, 99).highlightedVerse)
        assertNull(BayaanRoutes.parseMushafArgs(1, 115, 1).highlightedVerse)
        assertNotNull(BayaanRoutes.parseMushafArgs(1, 2, 255).highlightedVerse)
    }

    @Test
    fun shareCardRouteRoundTripsAndCoercesRange() {
        val route = BayaanRoutes.shareCard(VerseKey(2, 255), endAyah = 257)
        assertEquals("share/2/255?end=257", route)
        val args = requireNotNull(BayaanRoutes.parseShareCardRoute(route))
        assertEquals(VerseKey(2, 255), args.verseKey)
        assertEquals(257, args.endAyah)
        // end before start collapses to the single verse
        assertEquals("share/2/255?end=255", BayaanRoutes.shareCard(VerseKey(2, 255), endAyah = 10))
        assertNull(BayaanRoutes.parseShareCardRoute("share/200/1?end=1"))
    }

    @Test
    fun reciterAndAdhkarRoutesEncodeArguments() {
        assertEquals("reciters/alafasy", BayaanRoutes.reciterDetail("alafasy"))
        assertEquals("reciters/a%20b%2Fc", BayaanRoutes.reciterDetail("a b/c"))
        assertEquals("adhkar", BayaanRoutes.adhkar(null))
        assertEquals("adhkar", BayaanRoutes.adhkar(" "))
        assertEquals("adhkar?category=morning-adhkar", BayaanRoutes.adhkar("morning-adhkar"))
    }

    @Test
    fun routeBaseWorksOnPatternsAndConcreteRoutes() {
        assertEquals("mushaf", BayaanRoutes.routeBase(BayaanRoutes.MUSHAF_PATTERN))
        assertEquals("mushaf", BayaanRoutes.routeBase("mushaf/3?surah=0&ayah=0"))
        assertEquals("adhkar", BayaanRoutes.routeBase(BayaanRoutes.ADHKAR_PATTERN))
        assertEquals("reciters", BayaanRoutes.routeBase(BayaanRoutes.RECITER_DETAIL_PATTERN))
        assertEquals("share", BayaanRoutes.routeBase(BayaanRoutes.SHARE_CARD_PATTERN))
        assertNull(BayaanRoutes.routeBase(null))
    }

    @Test
    fun onlyFiveOriginDevelopTabRoutesAreTopLevel() {
        listOf("home", "surahs", "search", "collection", "settings")
            .forEach { assertTrue(it, BayaanRoutes.isTopLevel(it)) }
        listOf(
            "hifz", "khatmah", "onboarding", "reminders",
            BayaanRoutes.MUSHAF_PATTERN, BayaanRoutes.ADHKAR_PATTERN, BayaanRoutes.RECITERS,
            BayaanRoutes.RECITER_DETAIL_PATTERN, BayaanRoutes.UPLOADS,
            BayaanRoutes.SHARE_CARD_PATTERN,
        ).forEach { assertFalse(it, BayaanRoutes.isTopLevel(it)) }
        assertFalse(BayaanRoutes.isTopLevel(null))
    }

    @Test
    fun chromeShowsExactlyOneTabBarOnTabsAndHidesMiniOnMushaf() {
        val home = BayaanRoutes.chromeFor("home", isTablet = false)
        assertTrue(home.showTabBar)
        assertTrue(home.showMiniPlayer)

        val mushaf = BayaanRoutes.chromeFor(BayaanRoutes.MUSHAF_PATTERN, isTablet = false)
        assertFalse(mushaf.showTabBar)
        assertFalse(mushaf.showMiniPlayer)

        // @ai-start
        // The tab bar stays over the pages pushed from a tab, as in React Native.
        listOf(
            BayaanRoutes.ADHKAR_PATTERN,
            BayaanRoutes.RECITER_DETAIL_PATTERN,
            BayaanRoutes.UPLOADS_PATTERN,
        ).forEach { route ->
            val chrome = BayaanRoutes.chromeFor(route, isTablet = false)
            assertTrue(route, chrome.showTabBar)
            assertTrue(route, chrome.showMiniPlayer)
        }
        // The share card, the pages over the reader and an unknown destination have none.
        assertFalse(BayaanRoutes.chromeFor(BayaanRoutes.SHARE_CARD_PATTERN, isTablet = false).showTabBar)
        assertFalse(BayaanRoutes.chromeFor(BayaanRoutes.SETTINGS_PAGE_PATTERN, isTablet = false).showTabBar)
        assertFalse(BayaanRoutes.chromeFor(BayaanRoutes.SETTINGS_PAGE_PATTERN, isTablet = false).showMiniPlayer)
        assertFalse(BayaanRoutes.chromeFor(null, isTablet = false).showTabBar)
        assertFalse(BayaanRoutes.chromeFor(BayaanRoutes.ADHKAR_PATTERN, isTablet = true).showTabBar)
        // @ai-end

        val tablet = BayaanRoutes.chromeFor("home", isTablet = true)
        assertFalse(tablet.showTabBar)
        assertFalse(tablet.showMiniPlayer)
    }

    @Test
    fun tabsAreStrictlyFiveInOriginDevelopOrder() {
        assertEquals(
            listOf("home", "surahs", "search", "collection", "settings"),
            TopLevelTab.all.map { it.route },
        )
        assertEquals(5, TopLevelTab.all.size)
    }

    // @ai-start
    @Test
    fun settingsPageRouteIsAPushedScreenOverTheShell() {
        assertEquals("settings-page/translations", BayaanRoutes.settingsPage("translations"))
        assertEquals(
            BayaanRoutes.SETTINGS_PAGE,
            BayaanRoutes.routeBase(BayaanRoutes.SETTINGS_PAGE_PATTERN),
        )
        assertFalse(BayaanRoutes.isTopLevel(BayaanRoutes.SETTINGS_PAGE_PATTERN))
        assertTrue(BayaanRoutes.coversShell(BayaanRoutes.SETTINGS_PAGE_PATTERN))
        assertTrue(BayaanRoutes.coversShell(BayaanRoutes.MUSHAF_PATTERN))
        assertFalse(BayaanRoutes.coversShell(BayaanRoutes.SHARE_CARD_PATTERN))
        assertFalse(BayaanRoutes.coversShell(BayaanRoutes.SETTINGS))
    }
    // @ai-end

    // @ai-start
    @Test
    fun wordStudyPlayStartsAtTheVerseAndRepeatLoopsOnlyThatVerse() {
        val verse = VerseKey(2, 255)

        val play = mushafPlaybackFromVerseCommand(verse, repeatVerse = false)
        assertEquals(verse, play.start)
        assertNull(play.rangeStart)
        assertNull(play.rangeEnd)
        assertEquals(1, play.verseRepeat)
        assertEquals(1, play.rangeRepeat)

        val repeat = mushafPlaybackFromVerseCommand(verse, repeatVerse = true)
        assertEquals(verse, repeat.start)
        assertEquals(verse, repeat.rangeStart)
        assertEquals(verse, repeat.rangeEnd)
        assertEquals(0, repeat.verseRepeat)
        assertEquals(0, repeat.rangeRepeat)
    }
    // @ai-end

    // @ai-start
    @Test
    fun mushafRouteCarriesTheLinksRewayahOnlyWhenOneWasAsked() {
        RewayahId.entries.forEach { rewayah ->
            val route = BayaanRoutes.mushaf(page = 42, verseKey = VerseKey(2, 255), rewayah = rewayah)
            assertEquals(rewayah, requireNotNull(BayaanRoutes.parseMushafRoute(route)).rewayah)
        }
        assertEquals(
            "mushaf/42?surah=2&ayah=255&word=4&rewayah=warsh",
            BayaanRoutes.mushaf(42, VerseKey(2, 255), wordPosition = 4, rewayah = RewayahId.WARSH),
        )
        assertNull(requireNotNull(BayaanRoutes.parseMushafRoute(BayaanRoutes.mushaf(42))).rewayah)
        assertNull(BayaanRoutes.parseMushafArgs(1, 1, 1, rewayah = "{rewayah}").rewayah)
    }

    @Test
    fun adhkarRouteTellsAListLinkFromAReaderLink() {
        val list = BayaanRoutes.adhkar("morning-adhkar", "83", focusInList = true)
        assertEquals("adhkar?category=morning-adhkar&dhikrId=83&focus=true", list)
        assertTrue(requireNotNull(BayaanRoutes.parseAdhkarRoute(list)).focusInList)
        val reader = BayaanRoutes.adhkar("morning-adhkar", "83")
        assertFalse(requireNotNull(BayaanRoutes.parseAdhkarRoute(reader)).focusInList)
        // Without a dhikr there is nothing to focus.
        assertEquals("adhkar?category=morning-adhkar", BayaanRoutes.adhkar("morning-adhkar", focusInList = true))
        assertFalse(BayaanRoutes.parseAdhkarArgs("morning-adhkar", " ", focusInList = true).focusInList)
    }

    @Test
    fun aPlaylistPushedFromATabKeepsTheFloatingChrome() {
        val route = BayaanRoutes.playlist("mix 1/2")
        assertEquals("playlist/mix%201%2F2", route)
        assertEquals("playlist", BayaanRoutes.routeBase(BayaanRoutes.PLAYLIST_PATTERN))
        assertFalse(BayaanRoutes.isTopLevel(route))
        assertFalse(BayaanRoutes.coversShell(route))
        assertTrue(BayaanRoutes.chromeFor(route, isTablet = false).showTabBar)
    }

    @Test
    fun aHostWithoutAPlaylistPageOpensPlaylistsInCollection() {
        val opened = mutableListOf<CollectionDestination>()
        BayaanNavActions(openCollectionDestination = { opened += it }).openPlaylist("p1")
        assertEquals(listOf<CollectionDestination>(CollectionDestination.PlaylistDetail("p1")), opened)
    }
    // @ai-end
}
